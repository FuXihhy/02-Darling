using System.Diagnostics;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Threading;

namespace Darling;

internal sealed class ChatFailure(string message) : Exception(message);

internal enum Provider { Codex, Agy, DeepSeek, OpenAI, Compatible, Ollama }
internal sealed record ModelProfile(string Model = "", string Endpoint = "", string Tool = "")
{
    internal static ModelProfile Default(Provider kind) => kind switch
    {
        Provider.DeepSeek => new("deepseek-flash"),
        Provider.OpenAI => new("gpt-5.4-mini"),
        Provider.Ollama => new("qwen2.5:3b", "http://127.0.0.1:11434/v1"),
        _ => new()
    };
}
internal sealed record Message(string role, string content);

// A credential is scoped to the exact normalized endpoint and feature. No keys in settings or logs.
internal static class Credentials
{
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct Credential
    {
        public int Flags, Type;
        public string Target;
        public IntPtr Comment;
        public long Written;
        public int Size;
        public IntPtr Blob;
        public int Persist, Count;
        public IntPtr Attributes, Alias;
        public string User;
    }
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool CredWriteW(ref Credential value, int flags);
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool CredReadW(string name, int type, int flags, out IntPtr result);
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool CredDeleteW(string name, int type, int flags);
    [DllImport("advapi32.dll")]
    static extern void CredFree(IntPtr credential);

    const int Generic = 1, LocalMachine = 2, NotFound = 1168, ChatLimit = 2048, DraftLimit = 512;
    static readonly Dictionary<string, string> Isolated = new();
    internal static string Scope(Provider provider, Uri uri, bool draft = false) =>
        "02-Darling/" + (draft ? "schedule" : "chat") + "/" + provider + "/" +
        Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(uri.AbsoluteUri)));

    internal static string Validate(string key, bool draft = false)
    {
        key = key.Trim();
        int limit = draft ? DraftLimit : ChatLimit;
        if (Encoding.UTF8.GetByteCount(key) > limit) throw TooLong(limit);
        if (key.Length == 0 || key.Any(c => c < 33 || c > 126))
            throw new ChatFailure("请输入有效的 API 密钥，检查是否含有空格或换行。");
        return key;
    }
    static ChatFailure TooLong(int limit) => new($"API 密钥过长，请使用不超过 {limit} 个可见 ASCII 字符的密钥。");
    static ChatFailure Unavailable() => new("无法访问 Windows 凭据管理器，请检查权限后重试。");
    internal static string Read(string scope, bool draft = false)
    {
        if (Hub.Testing) return Isolated.TryGetValue(scope, out string? stored) ? Validate(stored, draft) : "";
        if (!CredReadW(scope, Generic, 0, out var result))
        {
            if (Marshal.GetLastWin32Error() == NotFound) return "";
            throw Unavailable();
        }
        try
        {
            var value = Marshal.PtrToStructure<Credential>(result);
            if (value.Size < 1 || value.Blob == IntPtr.Zero) throw Unavailable();
            int limit = draft ? DraftLimit : ChatLimit;
            if (value.Size > limit) throw TooLong(limit);
            return Validate(Marshal.PtrToStringUTF8(value.Blob, value.Size) ?? "", draft);
        }
        finally { CredFree(result); }
    }
    internal static void Change(string scope, string? key, bool draft = false)
    {
        if (key != null) key = Validate(key, draft);
        if (Hub.Testing)
        {
            if (key == null) Isolated.Remove(scope); else Isolated[scope] = key;
            return;
        }
        if (key == null)
        {
            if (!CredDeleteW(scope, Generic, 0) && Marshal.GetLastWin32Error() != NotFound) throw Unavailable();
            return;
        }
        var credential = new Credential
        {
            Type = Generic,
            Target = scope,
            User = draft ? "DeepSeek · 日程草稿" : "02 · 模型对话",
            Blob = Marshal.StringToCoTaskMemUTF8(key),
            Size = key.Length,
            Persist = LocalMachine
        };
        try { if (!CredWriteW(ref credential, 0)) throw Unavailable(); }
        finally { Marshal.ZeroFreeCoTaskMemUTF8(credential.Blob); }
    }
}

internal static class ChatHttp
{
    const int MaxBytes = 512 * 1024;
    static bool Local(Uri uri) => uri.Host is "localhost" or "127.0.0.1" or "[::1]";
    internal static Uri Target(Provider provider, string endpoint = "")
    {
        if (provider == Provider.DeepSeek) return new("https://api.deepseek.com/chat/completions");
        if (provider == Provider.OpenAI) return new("https://api.openai.com/v1/responses");
        if (provider is not (Provider.Compatible or Provider.Ollama)) throw new ChatFailure("请选择 API 服务。");
        string raw = endpoint.Trim();
        if (raw.Length == 0 && provider == Provider.Ollama) raw = ModelProfile.Default(provider).Endpoint;
        if (Encoding.UTF8.GetByteCount(raw) > 2048 || raw.Any(c => char.IsWhiteSpace(c) || char.IsControl(c) || "\\@?#".Contains(c)) ||
            !Uri.TryCreate(raw, UriKind.Absolute, out var uri) || uri.Scheme is not ("http" or "https") ||
            uri.Host.Length == 0 || uri.Port < 1 || uri.UserInfo.Length > 0 ||
            raw[(raw.IndexOf("://", StringComparison.Ordinal) + 3)..].Split('/')[0].Contains('%'))
            throw new ChatFailure("请填写有效的 API 地址，去掉用户名、密码、查询参数和片段。");
        if (provider == Provider.Ollama && !Local(uri)) throw new ChatFailure("Ollama 只连接本机，请检查接口地址。");
        if (uri.Scheme == "http" && !Local(uri)) throw new ChatFailure("远程连接请使用 HTTPS。");
        string path = uri.AbsolutePath.TrimEnd('/');
        if (path.Length == 0) path = "/v1";
        if (!path.EndsWith("/chat/completions", StringComparison.Ordinal)) path += "/chat/completions";
        return new(uri.GetLeftPart(UriPartial.Authority) + path);
    }

    internal static HttpRequestMessage Request(Provider kind, ModelProfile profile, Message[] messages, string key, bool draft = false)
    {
        Uri url = Target(kind, profile.Endpoint);
        string model = profile.Model.Trim();
        if (model.Length == 0 || Encoding.UTF8.GetByteCount(model) > 256 || model.Any(char.IsControl))
            throw new ChatFailure("请检查模型名称。");
        key = kind == Provider.Ollama ? "" : key.Trim();
        if (key.Length > 0) key = Credentials.Validate(key, draft);
        else if (!Local(url)) throw new ChatFailure("请先为这个接口保存 API 密钥。");
        var body = new Dictionary<string, object> { ["model"] = model, ["stream"] = false };
        if (kind == Provider.OpenAI)
        {
            body["input"] = messages;
            body["max_output_tokens"] = 1024;
        }
        else
        {
            body["messages"] = messages;
            body["max_tokens"] = draft ? 320 : 1024;
            if (kind == Provider.DeepSeek) body["thinking"] = new { type = "disabled" };
            if (draft) body["response_format"] = new { type = "json_object" };
        }
        if (url.Host == "api.openai.com") body["store"] = false;
        var request = new HttpRequestMessage(HttpMethod.Post, url)
        {
            Content = new StringContent(JsonSerializer.Serialize(body), Encoding.UTF8, "application/json")
        };
        if (key.Length > 0) request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", key);
        request.Headers.CacheControl = new CacheControlHeaderValue { NoStore = true };
        request.Headers.Accept.Add(new MediaTypeWithQualityHeaderValue("application/json"));
        return request;
    }

    internal static string? Field(this JsonElement element, string key) =>
        element.ValueKind == JsonValueKind.Object && element.TryGetProperty(key, out var value) &&
        value.ValueKind == JsonValueKind.String ? value.GetString() : null;

    internal static string Parse(byte[] bytes, Provider kind, bool draft = false)
    {
        var empty = new ChatFailure("未收到可用的文字，请检查接口与模型。");
        var incomplete = new ChatFailure("回复未完成，请简化内容后重试。");
        if (bytes.Length > (draft ? MaxBytes / 2 : MaxBytes)) throw incomplete;
        try
        {
            using var doc = JsonDocument.Parse(bytes);
            var obj = doc.RootElement;
            if (obj.TryGetProperty("error", out var error) && error.ValueKind != JsonValueKind.Null) throw empty;
            var text = new StringBuilder();
            if (kind == Provider.OpenAI)
            {
                if (obj.Field("status") is not (null or "completed")) throw incomplete;
                foreach (var item in obj.GetProperty("output").EnumerateArray())
                    if (item.Field("type") == "message" && item.Field("role") == "assistant")
                        foreach (var part in item.GetProperty("content").EnumerateArray())
                            if (part.Field("type") == "output_text") text.AppendLine(part.Field("text"));
            }
            else
            {
                var choice = obj.GetProperty("choices")[0];
                if (choice.Field("finish_reason") is not (null or "stop") || draft && choice.Field("finish_reason") != "stop")
                    throw incomplete;
                var message = choice.GetProperty("message");
                if (message.Field("role") is not (null or "assistant")) throw empty;
                if (message.Field("content") is string plain) text.Append(plain);
                else foreach (var part in message.GetProperty("content").EnumerateArray())
                        if (part.Field("type") == "text") text.AppendLine(part.Field("text"));
            }
            string answer = text.ToString().Trim();
            int last = answer.LastIndexOf("</think>", StringComparison.OrdinalIgnoreCase);
            if (last >= 0) answer = answer[(last + 8)..].Trim();
            if (answer.Length == 0 || answer.Contains("<think>", StringComparison.OrdinalIgnoreCase)) throw empty;
            if (answer.Length > 8000) throw incomplete;
            return answer;
        }
        catch (Exception e) when (e is JsonException or KeyNotFoundException or InvalidOperationException or IndexOutOfRangeException)
        { throw empty; }
    }

    internal static async Task<string> Reply(Provider kind, ModelProfile profile, Message[] messages,
        string key, CancellationToken token, bool draft = false)
    {
        if (Hub.Testing) throw new ChatFailure("隔离测试禁止使用真实模型。");
        using var request = Request(kind, profile, messages, key, draft);
        using var client = new HttpClient(new HttpClientHandler
        {
            AllowAutoRedirect = false,
            UseCookies = false,
            UseProxy = !Local(request.RequestUri!)
        });
        return await Exchange(client, request, kind, token, draft).ConfigureAwait(false);
    }

    internal static async Task<string> Exchange(HttpClient client, HttpRequestMessage request, Provider kind,
        CancellationToken token, bool draft = false)
    {
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(token);
        timeout.CancelAfter(TimeSpan.FromSeconds(draft ? 40 : 90));
        using var response = await client.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, timeout.Token).ConfigureAwait(false);
        if (!response.IsSuccessStatusCode) throw new ChatFailure((int)response.StatusCode switch
        {
            >= 300 and < 400 => "服务要求跳转，已停止发送。请填写最终的接口地址。",
            401 or 403 => "请检查密钥及模型权限。",
            402 => "服务账户余额不足。",
            429 => "请求过于频繁或额度不足。",
            404 when kind == Provider.Ollama => "未找到本机模型。",
            _ => $"请求未完成（HTTP {(int)response.StatusCode}），请检查接口地址和模型。"
        });
        int limit = draft ? MaxBytes / 2 : MaxBytes;
        var oversized = new ChatFailure("回复超出大小限制，请缩短问题再试。");
        if (response.Content.Headers.ContentLength > limit) throw oversized;
        await using var stream = await response.Content.ReadAsStreamAsync(timeout.Token).ConfigureAwait(false);
        using var buffer = new MemoryStream();
        byte[] chunk = new byte[16384];
        int count;
        while ((count = await stream.ReadAsync(chunk, timeout.Token).ConfigureAwait(false)) != 0)
        {
            if (buffer.Length + count > limit) throw oversized;
            buffer.Write(chunk, 0, count);
        }
        return Parse(buffer.ToArray(), kind, draft);
    }
}
