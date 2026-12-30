using System.Text;
using System.Text.RegularExpressions;
using System.Security.Cryptography;

namespace Darling;

internal static partial class Cargo
{
    private enum Kind { Image, Pdf, Folder, File, Link, Text }
    private sealed record Item(Guid Id, string Name, Kind Kind, string? Text = null, bool Pinned = false,
        string Group = "", string? Source = null)
    {
        public DateTime Created { get; init; } = DateTime.UtcNow;
        public string Label => Kind switch
        {
            Kind.Image => "图片",
            Kind.Pdf => "PDF",
            Kind.Folder => "文件夹",
            Kind.Link => "网页",
            Kind.Text => "文字",
            _ => "文件"
        };
    }
    private sealed record Removed(Item Item, int Index, DateTime When, Guid Batch);
    private sealed record Shelf(List<Item> Items, List<Removed> Bin, int Days = 0, bool Edge = false);
    private sealed record Input(string? File = null, string? Text = null, byte[]? Bytes = null,
        string? Name = null, string? From = null, bool Attachment = false);

    private static Kind FileKind(string name) => Path.GetExtension(name).ToLowerInvariant() switch
    {
        ".png" or ".jpg" or ".jpeg" or ".gif" or ".bmp" or ".tif" or ".tiff" or ".webp" or ".heic" or ".ico" => Kind.Image,
        ".pdf" => Kind.Pdf,
        _ => Kind.File
    };

    private static bool Web(string? text) =>
        !string.IsNullOrWhiteSpace(text) && !text.Any(c => char.IsWhiteSpace(c) || char.IsControl(c))
        && Uri.TryCreate(text, UriKind.Absolute, out var url) && url.Scheme is "http" or "https" && url.Host.Length > 0;

    private static bool ValidName(string? name) =>
        !string.IsNullOrWhiteSpace(name) && name.Length <= 255 && name.TrimEnd(' ', '.') == name
        && name.IndexOfAny(Path.GetInvalidFileNameChars()) < 0
        && !Regex.IsMatch(name, @"^(CON|PRN|AUX|NUL|COM[1-9¹²³]|LPT[1-9¹²³]) *(?:\.|$)", RegexOptions.IgnoreCase);

    // Check every component, including junctions. A source tree containing the shelf would recurse forever.
    private static void PlainPath(string path)
    {
        for (string? p = Path.GetFullPath(path); p != null; p = Path.GetDirectoryName(p))
        {
            if ((File.GetAttributes(p) & FileAttributes.ReparsePoint) != 0)
                throw new IOException("暂不支持符号链接、目录联接或未下载的云文件。");
        }
    }

    private static bool Within(string path, string root)
    {
        var relative = Path.GetRelativePath(root, path);
        return relative != ".." && !relative.StartsWith(@"..\", StringComparison.Ordinal) && !Path.IsPathRooted(relative);
    }

    private static void CopyTree(string source, string dest)
    {
        var attrs = File.GetAttributes(source);
        if ((attrs & (FileAttributes.ReparsePoint | FileAttributes.Device)) != 0)
            throw new IOException("请移除目录中的链接或特殊文件后再试。");
        if ((attrs & FileAttributes.Directory) == 0)
        {
            File.Copy(source, dest);
            if ((attrs & FileAttributes.ReadOnly) != 0) File.SetAttributes(dest, attrs & ~FileAttributes.ReadOnly);
            return;
        }
        Directory.CreateDirectory(dest);
        foreach (var child in Directory.EnumerateFileSystemEntries(source))
            CopyTree(child, Path.Combine(dest, Path.GetFileName(child)));
    }

    // Only used for our own randomly named children. A junction swapped in later is never followed.
    private static void Discard(string parent, Guid id, string prefix = "")
    {
        try
        {
            var child = Path.Combine(parent, prefix + id.ToString("N"));
            if (!Directory.Exists(child)) return;
            PlainPath(child);
            Directory.Delete(child, true);
        }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
    }

    private static string Payload(Item item)
    {
        if (string.IsNullOrWhiteSpace(item.Text)) throw new IOException("文字不能为空。");
        if (item.Kind == Kind.Text) return item.Text;
        if (item.Kind != Kind.Link || !Web(item.Text)) throw new IOException("请填写完整的网页地址。");
        return "[InternetShortcut]\r\nURL=" + new Uri(item.Text).AbsoluteUri + "\r\n";
    }

    private sealed class Store
    {
        public string Root { get; }
        private string Manifest => Path.Combine(Root, "index.json");
        public Shelf State { get; private set; } = new([], []);
        public List<Item> Entries => State.Items;
        public bool Locked { get; }
        public HashSet<Guid> Duplicates { get; set; } = [];

        public Store(string directory)
        {
            Root = Path.Combine(directory, "DropSpace");
            try
            {
                Directory.CreateDirectory(Root);
                PlainPath(Root);
                if (File.Exists(Manifest)) PlainPath(Manifest);
                var saved = Hub.Load(Manifest, State);
                var ids = new HashSet<Guid>();
                foreach (var i in saved.Items.Concat(saved.Bin.Select(x => x.Item)))
                {
                    if (!ids.Add(i.Id) || i.Id == Guid.Empty || !ValidName(i.Name) || !Enum.IsDefined(i.Kind)
                        || i.Group == null || (i.Kind == Kind.Link && !Web(i.Text))
                        || (i.Kind == Kind.Text && string.IsNullOrWhiteSpace(i.Text)) || (i.Source != null && !Web(i.Source)))
                        throw new InvalidDataException();
                }
                if (saved.Days is not (0 or 1 or 3 or 7 or 30)) throw new InvalidDataException();
                State = saved;
            }
            catch { Locked = true; }
        }

        public void Save(Shelf next)
        {
            if (Locked) throw new IOException("暂存舱只读，原有资料已保留。请检查数据目录。");
            PlainPath(Root);
            Hub.Save(Manifest, next);
            State = next;
            Duplicates.Clear();
        }

        public string Local(Item item, bool check = true)
        {
            if (!ValidName(item.Name)) throw new IOException("无效文件名。");
            var path = Path.Combine(Root, item.Id.ToString("N"), item.Name);
            if (check) PlainPath(path);
            return path;
        }

        public Item Collect(Input input)
        {
            if (Locked) throw new IOException("无法读取暂存舱，原有资料已保留。");
            var id = Guid.NewGuid();
            var folder = Path.Combine(Root, id.ToString("N"));
            PlainPath(Root);
            Directory.CreateDirectory(folder);
            try
            {
                if (input.File != null)
                {
                    var file = Path.TrimEndingDirectorySeparator(Path.GetFullPath(input.File));
                    PlainPath(file);
                    if (!ValidName(Path.GetFileName(file)) || Within(Root, file))
                        throw new IOException("不支持磁盘根目录，也不能将文件夹复制到自身。");
                    var kind = Directory.Exists(file) ? Kind.Folder : FileKind(file);
                    var item = new Item(id, Path.GetFileName(file), kind);
                    CopyTree(file, Local(item, false));
                    return item;
                }
                if (input.Bytes != null)
                {
                    var name = input.Name ?? "图片.png";
                    var kind = FileKind(name);
                    string? source = null;
                    if (Web(input.From))
                        source = new UriBuilder(input.From!) { UserName = "", Password = "", Query = "", Fragment = "" }.Uri.AbsoluteUri;
                    var item = new Item(id, name, kind, Source: source);
                    File.WriteAllBytes(Local(item, false), input.Bytes);
                    if (input.Attachment)
                    {
                        // Virtual attachments do not carry the source file's zone metadata.
                        // Mark them as network-originated on NTFS, just like a downloaded attachment.
                        File.WriteAllText(Local(item) + ":Zone.Identifier", "[ZoneTransfer]\r\nZoneId=3\r\n");
                    }
                    else if (item.Kind == Kind.Image) _ = ImageSize(Local(item));
                    return item;
                }
                var text = input.Text ?? "";
                var link = Web(text.Trim());
                var title = link ? new Uri(text.Trim()).Host : text.Trim();
                title = string.Concat(title.EnumerateRunes().Take(36).Select(c => c.ToString()));
                title = string.Concat(title.Select(c => Path.GetInvalidFileNameChars().Contains(c) ? ' ' : c)).Trim(' ', '.');
                if (!ValidName(title)) title = link ? "网页" : "文字";
                var entry = new Item(id, title + (link ? ".url" : ".txt"), link ? Kind.Link : Kind.Text, link ? text.Trim() : text);
                File.WriteAllText(Local(entry, false), Payload(entry));
                return entry;
            }
            catch { Discard(Root, id); throw; }
        }

        public void Commit(List<Item> items)
        {
            try { Save(State with { Items = [.. items, .. Entries] }); }
            catch
            {
                foreach (var i in items) Discard(Root, i.Id);
                throw;
            }
        }

        public void Update(HashSet<Guid> ids, Func<Item, Item> change) =>
            Save(State with { Items = Entries.Select(i => ids.Contains(i.Id) ? change(i) : i).ToList() });

        public void Reorder(HashSet<Guid> ids, Guid? before)
        {
            if (ids.Count == 0 || before.HasValue && ids.Contains(before.Value)) return;
            var list = Entries.Where(i => !ids.Contains(i.Id)).ToList();
            var target = list.FindIndex(i => i.Id == before);
            list.InsertRange(target < 0 ? list.Count : target, Entries.Where(i => ids.Contains(i.Id)));
            Save(State with { Items = list });
        }

        public void Edit(Item item, string text)
        {
            var latest = Entries.FirstOrDefault(candidate => candidate.Id == item.Id);
            if (latest == null || latest.Text != item.Text) throw new IOException("资料已变更，请重新打开后再编辑。");
            item = latest; // Keep a group, pin or new name assigned in the other shelf window.
            var next = item with { Text = item.Kind == Kind.Link ? text.Trim() : text };
            var payload = Payload(next);
            var path = Local(item);
            var staging = Path.Combine(Path.GetDirectoryName(path)!, Guid.NewGuid().ToString("N"));
            var backup = staging + ".backup";
            try
            {
                File.WriteAllText(staging, payload);
                File.Replace(staging, path, backup);
                try { Update([item.Id], _ => next); }
                catch { File.Move(backup, path, true); throw; }
                File.Delete(backup);
            }
            finally { File.Delete(staging); }
        }

        public void Rename(HashSet<Guid> ids, string stem)
        {
            stem = stem.Trim();
            if (!ValidName(stem)) throw new IOException("请检查名称长度、保留字和特殊字符。");
            var moves = new Stack<(string From, string To, bool Folder)>();
            var ordinal = 0;
            static void Move(string src, string dst, bool folder)
            {
                if (folder) Directory.Move(src, dst);
                else File.Move(src, dst);
            }
            try
            {
                Update(ids, item =>
                {
                    var ext = item.Kind == Kind.Folder ? "" : Path.GetExtension(item.Name);
                    var title = ext.Length > 0 && stem.Length > ext.Length && stem.EndsWith(ext, StringComparison.OrdinalIgnoreCase)
                        ? stem[..^ext.Length] : stem;
                    var next = item with { Name = title + (ids.Count == 1 ? "" : $" {++ordinal:00}") + ext };
                    var from = Local(item);
                    var to = Local(next, false);
                    var isFolder = item.Kind == Kind.Folder;
                    if (from == to) return next;
                    if (string.Equals(from, to, StringComparison.OrdinalIgnoreCase))
                    {
                        var temp = from[..^item.Name.Length] + Guid.NewGuid().ToString("N");
                        Move(from, temp, isFolder);
                        moves.Push((from, temp, isFolder));
                        from = temp;
                    }
                    Move(from, to, isFolder);
                    moves.Push((from, to, isFolder));
                    return next;
                });
            }
            catch
            {
                foreach (var pair in moves) Move(pair.To, pair.From, pair.Folder);
                throw;
            }
        }

        public int Remove(HashSet<Guid> ids, HashSet<Guid> keep, DateTime now)
        {
            var batch = Guid.NewGuid();
            var moved = Entries.Select((i, n) => new Removed(i, n, now, batch))
                .Where(x => ids.Contains(x.Item.Id) && !keep.Contains(x.Item.Id)).ToList();
            if (moved.Count > 0)
                Save(State with
                {
                    Items = Entries.Where(x => !ids.Contains(x.Id) || keep.Contains(x.Id)).ToList(),
                    Bin = [.. State.Bin, .. moved]
                });
            return moved.Count;
        }

        public void Undo(DateTime now)
        {
            if (State.Bin.LastOrDefault() is not { } last) return;
            var list = Entries.ToList();
            foreach (var removed in State.Bin.Where(x => x.Batch == last.Batch))
            {
                var item = removed.Item;
                _ = Local(item);
                if (State.Days > 0 && (now - item.Created).TotalDays >= State.Days)
                    item = item with { Created = now };
                list.Insert(Math.Clamp(removed.Index, 0, list.Count), item);
            }
            Save(State with { Items = list, Bin = State.Bin.Where(x => x.Batch != last.Batch).ToList() });
        }

        public void Clean(DateTime now, HashSet<Guid> keep)
        {
            var old = State.Bin.Where(x => (now - x.When).TotalDays >= 7 && !keep.Contains(x.Item.Id)).ToList();
            if (old.Count > 0)
            {
                Save(State with { Bin = State.Bin.Except(old).ToList() });
                foreach (var item in old) Discard(Root, item.Item.Id);
            }
            if (State.Days > 0)
                Remove(Entries.Where(i => !i.Pinned && i.Group.Length == 0 && (now - i.Created).TotalDays >= State.Days)
                    .Select(i => i.Id).ToHashSet(), keep, now);
        }

        public (HashSet<Guid> Matches, int Skipped) FindDuplicates(List<Item> entries)
        {
            var groups = new Dictionary<long, List<Item>>();
            var skipped = 0;
            foreach (var i in entries)
            {
                if (i.Kind == Kind.Folder) { skipped++; continue; }
                try
                {
                    var length = new FileInfo(Local(i)).Length;
                    if (!groups.TryGetValue(length, out var group)) groups[length] = group = [];
                    group.Add(i);
                }
                catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { skipped++; }
            }
            var found = new HashSet<Guid>();
            foreach (var group in groups.Values.Where(items => items.Count > 1))
            {
                var first = new Dictionary<string, string>();
                foreach (var item in group)
                {
                    try
                    {
                        var path = Local(item);
                        using var stream = File.OpenRead(path);
                        var key = Convert.ToHexString(SHA256.HashData(stream));
                        if (first.TryGetValue(key, out var previous) && EqualBytes(previous, stream)) found.Add(item.Id);
                        else first[key] = path;
                    }
                    catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { skipped++; }
                }
            }
            return (found, skipped);
        }

        private static bool EqualBytes(string original, FileStream candidate)
        {
            using var stream = File.OpenRead(original);
            if (stream.Length != candidate.Length) return false;
            var a = new byte[65536];
            var b = new byte[a.Length];
            candidate.Position = 0;
            int n;
            while ((n = stream.Read(a)) > 0)
            {
                candidate.ReadExactly(b, 0, n);
                if (!a.AsSpan(0, n).SequenceEqual(b.AsSpan(0, n))) return false;
            }
            return true;
        }
    }
}
