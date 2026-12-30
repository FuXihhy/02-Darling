using Microsoft.Win32.SafeHandles;
using System.Buffers;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Threading;

namespace Darling;

// Track IDs and cursors only. Request arguments and answer bodies never become model context.
internal sealed class QuestionMarkers
{
    [StructLayout(LayoutKind.Sequential)]
    struct FileInfoNative
    {
        public uint Attributes;
        public System.Runtime.InteropServices.ComTypes.FILETIME Created, Accessed, Modified;
        public uint Volume, SizeHigh, SizeLow, Links, IndexHigh, IndexLow;
    }
    [DllImport("kernel32.dll")] static extern bool GetFileInformationByHandle(SafeFileHandle file, out FileInfoNative info);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
    static extern uint GetFinalPathNameByHandleW(SafeFileHandle file, StringBuilder path, uint size, uint flags);

    sealed class Cursor(string turn, FileInfoNative info)
    {
        public string Turn = turn;
        public FileInfoNative Info = info;
        public long Offset;
        public bool Current;
        public HashSet<string> Pending = [];
    }
    readonly Dictionary<string, Cursor> cursors = new();
    internal void Prune(HashSet<string> paths)
    {
        foreach (var key in cursors.Keys.Where(k => !paths.Contains(k)).ToArray()) cursors.Remove(key);
    }
    internal int Count(string home, string path, string owner, string? alias, string turn, CancellationToken token)
    {
        try
        {
            string local = path.Replace('/', '\\');
            if (local.StartsWith(@"\\?\")) local = local[4..];
            string prefix = Path.Combine(Path.GetFullPath(home), "sessions") + "\\";
            if (!local.StartsWith(prefix, StringComparison.OrdinalIgnoreCase) || !Regex.IsMatch(local[prefix.Length..],
                @"^[0-9]{4}\\[0-9]{2}\\[0-9]{2}\\" + JobIndex.RolloutPrefix + Regex.Escape(owner + (alias == null ? "" : "_" + alias)) + @"\.jsonl\z"))
                return 0;
            string component = home;
            foreach (string leaf in ("sessions\\" + local[prefix.Length..]).Split('\\'))
            {
                component = Path.Combine(component, leaf);
                if (File.GetAttributes(component).HasFlag(FileAttributes.ReparsePoint)) return 0;
            }
            using var file = File.Open(local, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
            var actual = new StringBuilder(4096);
            if (!GetFileInformationByHandle(file.SafeFileHandle, out var info) || info.Links != 1 ||
                GetFinalPathNameByHandleW(file.SafeFileHandle, actual, 4096, 0) is 0 or >= 4096 ||
                !actual.ToString().Equals(@"\\?\" + local, StringComparison.OrdinalIgnoreCase)) return 0;
            long size = file.Length;
            var cursor = new Cursor(turn, info);
            const int limit = 8 * 1024 * 1024;
            if (cursors.TryGetValue(path, out var prev) && prev.Turn == turn &&
                prev.Info.Volume == info.Volume && prev.Info.IndexHigh == info.IndexHigh && prev.Info.IndexLow == info.IndexLow)
            {
                long old = ((long)prev.Info.SizeHigh << 32) + prev.Info.SizeLow;
                if (size == old && prev.Info.Modified.Equals(info.Modified)) return prev.Pending.Count;
                if (size > old && size - prev.Offset <= limit) cursor = prev;
            }
            long start = Math.Max(cursor.Offset, size - limit);
            int count = (int)(size - start);
            byte[] bytes = ArrayPool<byte>.Shared.Rent(count);
            try
            {
                file.Position = start;
                file.ReadExactly(bytes, 0, count);
                int offset = 0;
                while (Array.IndexOf(bytes, (byte)10, offset, count - offset) is int end && end >= offset)
                {
                    token.ThrowIfCancellationRequested();
                    if ((offset > 0 || start == cursor.Offset) && end - offset <= 128 * 1024)
                        Consume(bytes.AsMemory(offset, end - offset), cursor);
                    offset = end + 1;
                }
                cursor.Offset = start + offset;
                cursor.Info = info;
                cursors[path] = cursor;
                return cursor.Pending.Count;
            }
            finally { ArrayPool<byte>.Shared.Return(bytes, true); }
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or ArgumentException) { return 0; }
    }

    static void Consume(ReadOnlyMemory<byte> line, Cursor cursor)
    {
        if (line.Span.IndexOf("task_started"u8) < 0 && line.Span.IndexOf("task_complete"u8) < 0 &&
            line.Span.IndexOf("turn_aborted"u8) < 0 && line.Span.IndexOf("request_user_input_async"u8) < 0) return;
        try
        {
            using var doc = JsonDocument.Parse(line);
            var root = doc.RootElement;
            if (root.ValueKind != JsonValueKind.Object || !root.TryGetProperty("payload", out var body)) return;
            string? type = body.Field("type");
            if (root.Field("type") == "event_msg" && type is "task_started" or "task_complete" or "turn_aborted")
            {
                if (type == "task_started" || body.Field("turn_id") is not string key || key == cursor.Turn)
                {
                    cursor.Current = type == "task_started" && body.Field("turn_id") == cursor.Turn;
                    cursor.Pending.Clear();
                }
                return;
            }
            if (root.Field("type") != "response_item") return;
            if (type == "function_call" && body.Field("name") == "request_user_input_async" &&
                body.Field("call_id") is string id && Regex.IsMatch(id, @"^call_[A-Za-z0-9_-]{1,123}\z"))
            {
                var turn = body.Field("turn_id") ?? (body.TryGetProperty("internal_chat_message_metadata_passthrough", out var metadata)
                    ? metadata.Field("turn_id") : null);
                if (turn == null ? !cursor.Current : turn != cursor.Turn) return;
                if (body.Field("status") is "failed" or "aborted" or "cancelled" or "canceled") cursor.Pending.Remove(id);
                else if (cursor.Pending.Count < 64) cursor.Pending.Add(id);
            }
            else if (cursor.Pending.Count != 0 && type == "message" && body.Field("role") == "user" &&
                body.TryGetProperty("content", out var content) && content.ValueKind == JsonValueKind.Array &&
                content.GetArrayLength() > 0 && content[0].Field("type") == "input_text" &&
                content[0].TryGetProperty("text", out var value) && value.ValueKind == JsonValueKind.String)
            {
                // Inspect only the encoded marker prefix. Ignore assistant quotations and tool receipts.
                var reader = new Utf8JsonReader(line.Span);
                while (reader.Read())
                {
                    if (reader.TokenType != JsonTokenType.PropertyName || reader.CurrentDepth != 4 ||
                        !reader.ValueTextEquals("text") || !reader.Read() || reader.TokenType != JsonTokenType.String) continue;
                    var header = reader.ValueSpan[..Math.Min(reader.ValueSpan.Length, 640)];
                    if (!header.StartsWith("<send_user_message_question_"u8)) return;
                    int tag = header.IndexOf((byte)'>');
                    if (tag is <= 0 or > 64 || !Regex.IsMatch(Encoding.UTF8.GetString(header[..tag]),
                        @"^<send_user_message_question_(reply|dismiss|dismissed|cancel|cancelled)$")) return;
                    var marker = "\\\"questionItemId\\\":\\\"[\\\\\\\"request_user_input_async\\\\\\\",\\\\\\\""u8;
                    int pos = header.IndexOf(marker);
                    if (pos < 0) return;
                    var suffix = header[(pos + marker.Length)..];
                    int end = suffix.IndexOf((byte)'\\');
                    if (end is > 0 and <= 128) cursor.Pending.Remove(Encoding.ASCII.GetString(suffix[..end]));
                    return;
                }
            }
        }
        catch (JsonException) { }
    }
}
