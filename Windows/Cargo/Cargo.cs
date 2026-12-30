using Microsoft.Win32;
using System.Diagnostics;
using System.Text;
using System.Windows.Input;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

namespace Darling;

internal static partial class Cargo
{
    private static Store? current;
    private static Store Data => current ??= new Store(Hub.Root);
    private static readonly HashSet<Board> Boards = [];
    private static readonly HashSet<Guid> PreviewIds = [];
    private static IEnumerable<Guid> spotlight = [];
    private static bool hidden;
    private static Task work = Task.CompletedTask;
    private static int pending;
    private static bool Busy => pending != 0;
    private static bool Unavailable => hidden || Hub.Presenting;
    private static bool pinned;
    public static Window? Popup { get; private set; }
    private const string IdFormat = "Darling.Cargo";

    public static List<(Guid Id, string Name)> Items() => Data.Entries.Select(i => (i.Id, i.Name)).ToList();
    private static HashSet<Guid> Protected() => [.. Planner.ProtectedIds(), .. PreviewIds];
    private static void Refresh()
    {
        foreach (var board in Boards.ToArray()) board.Refresh();
    }

    private static void Message(string text)
    {
        foreach (var board in Boards.ToArray()) board.Notify(text);
        if (!Hub.Testing && !Unavailable && !Boards.Any(b => b.IsVisible)) Hub.Say(text);
    }

    private static void Guard(Action action)
    {
        try { action(); }
        catch (Exception ex) { Message(ex.Message); }
    }

    private static void Change(Action action, string? success = null, IEnumerable<Guid>? mutating = null)
    {
        Guard(() =>
        {
            if (Busy) throw new IOException("请等暂存舱完成当前操作。");
            if (mutating != null && PreviewIds.Overlaps(mutating))
                throw new IOException("任务预览正在使用资料，请先关闭预览。");
            action();
            Refresh();
            if (!string.IsNullOrEmpty(success)) Message(success);
        });
    }

    // The queue accepts another drop during a large copy. All manifest commits happen on the UI thread.
    private static void Queue(Func<Task> job)
    {
        if (Data.Locked) { Message("暂存舱无法写入，原有资料已保留。"); return; }
        static async Task Run(Task previous, Func<Task> action)
        {
            await Task.Yield();
            try { await previous; await action(); }
            catch (Exception ex) { Message("暂存舱操作未完成 · " + ex.Message); }
            finally
            {
                pending--;
                foreach (var board in Boards) board.ShowProgress();
            }
        }
        pending++;
        foreach (var board in Boards) board.ShowProgress();
        work = Run(work, job);
    }

    public static async Task Flush()
    {
        edgePoll?.Stop();
        edgeWindow?.Hide();
        await FinishTransfer();
        while (Busy) await work;
    }

    public static void Cleanup()
    {
        SetEdge();
        if (!Busy && !Data.Locked && (Data.State.Bin.Count > 0 || Data.State.Days != 0))
            Change(() => Data.Clean(DateTime.UtcNow, Protected()));
    }

    private static void Receive(List<Input> inputs)
    {
        if (Unavailable) return;
        if (inputs.Count == 0) { Message("请放入文件、图片、网页或文字。"); return; }
        var store = Data;
        Queue(async () =>
        {
            if (Boards.Count > 0) Message($"正在收取 {inputs.Count} 件资料…");
            var added = new List<Item>();
            var problem = "";
            await Task.Run(() =>
            {
                foreach (var input in inputs)
                {
                    try { added.Add(store.Collect(input)); }
                    catch (Exception ex) { problem = ex.Message; }
                }
            });
            if (added.Count == 0) throw new IOException(problem);
            store.Commit(added);
            Refresh();
            var skipped = inputs.Count - added.Count;
            Message($"已收好 {added.Count} 件" +
                (skipped > 0 ? $"，另有 {skipped} 件无法收取 · {problem}" : ""));
        });
    }

    private static byte[]? Bytes(object? value)
    {
        if (value is byte[] bytes) return bytes;
        if (value is not Stream stream) return null;
        if (stream.CanSeek) stream.Position = 0;
        using var output = new MemoryStream();
        stream.CopyTo(output);
        return output.ToArray();
    }

    private static string? ReadUrl(IDataObject data)
    {
        foreach (var format in new[] { "UniformResourceLocatorW", "UniformResourceLocator" })
        {
            if (!data.GetDataPresent(format, false)) continue;
            var raw = data.GetData(format, false);
            var value = raw as string;
            if (value == null && Bytes(raw) is { } bytes)
                value = (format.EndsWith('W') ? Encoding.Unicode : Encoding.UTF8).GetString(bytes);
            value = value?.TrimEnd('\0').Trim();
            if (Web(value)) return value;
        }
        return null;
    }

    // Materialize clipboard data before returning to OLE, preferring the native file over its shadow text.
    private static List<Input> ReadInput(IDataObject data)
    {
        if (data.GetDataPresent(DataFormats.FileDrop) && data.GetData(DataFormats.FileDrop) is string[] files && files.Length != 0)
            return files.Select(file => new Input(File: file)).ToList();
        var url = ReadUrl(data);
        foreach (var (format, name) in new[] { ("PNG", "图片.png"), ("image/png", "图片.png"),
            ("image/jpeg", "图片.jpg"), ("JFIF", "图片.jpg"), ("image/gif", "图片.gif"), ("application/pdf", "文档.pdf") })
        {
            if (data.GetDataPresent(format, false) && Bytes(data.GetData(format, false)) is { Length: > 0 } bytes)
                return [new Input(Bytes: bytes, Name: name, From: url)];
        }
        if (data.GetDataPresent(DataFormats.Bitmap) && data.GetData(DataFormats.Bitmap) is BitmapSource bitmap)
            return [new Input(Bytes: Encode(bitmap), From: url)];
        if (url != null) return [new Input(Text: url)];
        if (data.GetDataPresent("FileGroupDescriptorW", false) && data.GetDataPresent("FileContents", false))
            return ReadAttachments(data);
        if (data.GetData(DataFormats.UnicodeText) is string text && !string.IsNullOrWhiteSpace(text))
            return [new Input(Text: text)];
        if (data.GetData(DataFormats.Rtf) is string rtf)
        {
            var doc = new System.Windows.Documents.FlowDocument();
            var range = new System.Windows.Documents.TextRange(doc.ContentStart, doc.ContentEnd);
            using var stream = new MemoryStream(Encoding.ASCII.GetBytes(rtf));
            range.Load(stream, DataFormats.Rtf);
            if (!string.IsNullOrWhiteSpace(range.Text)) return [new Input(Text: range.Text)];
        }
        return [];
    }

    private static DataObject Outgoing(Store store, List<Item> items)
    {
        var data = new DataObject();
        data.SetData(IdFormat, string.Join(",", items.Select(i => i.Id)));
        data.SetData(DataFormats.FileDrop, items.Select(i => store.Local(i)).ToArray());
        if (items.All(i => i.Text != null))
            data.SetText(string.Join(Environment.NewLine, items.Select(i => i.Text)));
        if (items.Count == 1)
        {
            var item = items[0];
            if (item.Kind == Kind.Link)
                data.SetData("UniformResourceLocatorW", new MemoryStream(Encoding.Unicode.GetBytes(item.Text + "\0")));
            if (item.Kind == Kind.Image)
            {
                try
                {
                    var path = store.Local(item);
                    var (width, height, _) = ImageSize(path);
                    if ((long)width * height <= 16_000_000) data.SetImage(ReadImage(path));
                }
                catch { /* Explorer can still copy the original file. */ }
            }
        }
        return data;
    }

    public static void Drop(IDataObject data)
    {
        if (Unavailable) return;
        Guard(() =>
        {
            if (data.GetDataPresent(IdFormat, false) && data.GetData(IdFormat, false) is string ids)
            {
                var known = ids.Split(',').Select(s => Guid.TryParse(s, out var id) ? id : Guid.Empty)
                    .Where(id => id != Guid.Empty).ToHashSet();
                var originals = Data.Entries.Where(i => known.Contains(i.Id)).ToList();
                if (originals.Count > 0 && originals.Count == known.Count)
                {
                    Receive(originals.Select(i => i.Text == null ? new Input(File: Data.Local(i)) : new Input(Text: i.Text)).ToList());
                    return;
                }
            }
            Receive(ReadInput(data));
        });
    }

    public static void Paste()
    {
        if (Unavailable || Hub.Testing) return;
        Guard(() =>
        {
            if (Clipboard.GetDataObject() is { } data) Drop(data);
            else Message("剪贴板中没有可暂存的内容。");
        });
    }

    private static void ChooseFiles()
    {
        var dialog = new OpenFileDialog { Title = "添加文件到暂存舱", Multiselect = true };
        if (dialog.ShowDialog() == true) Receive(dialog.FileNames.Select(f => new Input(File: f)).ToList());
    }

    private static void ChooseFolders()
    {
        var dialog = new OpenFolderDialog { Title = "添加文件夹到暂存舱", Multiselect = true };
        if (dialog.ShowDialog() == true) Receive(dialog.FolderNames.Select(f => new Input(File: f)).ToList());
    }

    private static string? ChooseDestination(string title)
    {
        var dialog = new OpenFolderDialog { Title = title };
        return dialog.ShowDialog() == true ? dialog.FolderName : null;
    }

    private static void Start(string path)
    {
        if (!Hub.Testing) Process.Start(new ProcessStartInfo(path) { UseShellExecute = true });
    }

    private static void SelectFile(string path)
    {
        if (Hub.Testing) return;
        Process.Start(new ProcessStartInfo(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "explorer.exe"),
            "/select,\"" + path + "\"")
        { UseShellExecute = false });
    }

    public static void Open(Guid id)
    {
        Guard(() =>
        {
            var item = Data.Entries.FirstOrDefault(i => i.Id == id) ?? throw new IOException("资料已移出暂存舱。");
            if (item.Kind == Kind.Link && Web(item.Text)) { Start(item.Text!); return; }
            var path = Data.Local(item);
            // Only recognised document and media types open directly. Reveal scripts and shell shortcuts without executing.
            var ext = Path.GetExtension(path).ToLowerInvariant();
            if (Directory.Exists(path) || ext is ".png" or ".jpg" or ".jpeg" or ".bmp" or ".gif" or ".tif" or ".tiff"
                    or ".webp" or ".heic" or ".ico" or ".pdf" or ".docx" or ".xlsx" or ".pptx" or ".odt" or ".ods"
                    or ".rtf" or ".txt" or ".md" or ".csv"
                    or ".mp3" or ".wav" or ".flac" or ".m4a" or ".mp4" or ".mkv" or ".mov" or ".avi" or ".zip")
                Start(path);
            else SelectFile(path);
        });
    }

    public static FrameworkElement Page()
    {
        var board = new Board(false, spotlight);
        spotlight = [];
        return board;
    }

    public static void Reveal(IEnumerable<Guid> ids)
    {
        spotlight = ids.ToArray();
        if (!pinned) Hide();
        Hub.Go("暂存舱");
    }

    public static void Show() => OpenPopup(false);
    private static void OpenPopup(bool edge)
    {
        if (Unavailable) return;
        if (Popup == null)
        {
            var board = new Board(true, []);
            Popup = new Window
            {
                Title = "暂存舱",
                Width = 408,
                Height = 364,
                MinWidth = 360,
                MinHeight = 310,
                ShowInTaskbar = false,
                WindowStyle = WindowStyle.None,
                ResizeMode = ResizeMode.CanResize,
                AllowsTransparency = true,
                Topmost = pinned,
                Background = Brushes.Transparent,
                Content = new Border
                {
                    BorderBrush = Ui.Tone("#F4CFD4", "#36FF7A8A"),
                    BorderThickness = new Thickness(1),
                    CornerRadius = new CornerRadius(19),
                    Background = Ui.Tone("#FFFCFB", "#222222"),
                    Child = board
                }
            };
            Popup.Closed += (_, _) => Popup = null;
            Popup.PreviewKeyDown += (_, e) =>
            {
                if (e.Key == Key.Escape || e.Key == Key.W && Keyboard.Modifiers == ModifierKeys.Control)
                {
                    e.Handled = true;
                    Hide();
                }
            };
            Hub.HookPinch(Popup);
        }
        var anchor = Hub.PetBounds;
        var area = Hub.WorkArea(anchor);
        var w = Popup.Width;
        var h = Popup.Height;
        if (!Popup.IsVisible || edge)
        {
            var x = anchor.Left - w - 12;
            if (x < area.Left) x = anchor.Right + 12;
            var y = anchor.Top + (anchor.Height - h) / 2;
            if (edge && edgeWindow != null)
            {
                x = area.Right - w;
                var mouse = System.Windows.Forms.Cursor.Position;
                y = edgeWindow.PointFromScreen(new Point(mouse.X, mouse.Y)).Y + edgeWindow.Top - h / 2;
            }
            Popup.Left = Math.Clamp(x, area.Left, Math.Max(area.Left, area.Right - w));
            Popup.Top = Math.Clamp(y, area.Top, Math.Max(area.Top, area.Bottom - h));
        }
        Popup.ShowActivated = !edge;
        Popup.Show();
        Hub.FollowDesktop(Popup);
        if (!edge) { Popup.Activate(); Keyboard.Focus((Board)((Border)Popup.Content).Child); }
        else if (!pinned)
        {
            Popup.Topmost = true;
            Ui.Later(450, () => { if (Popup != null) Popup.Topmost = pinned; });
        }
        edgeWindow?.Hide();
    }

    public static void Hide() => Popup?.Hide();
    public static void SetHidden(bool value)
    {
        hidden = value;
        if (hidden)
        {
            Hide();
            edgeWindow?.Hide();
            transfer?.Window.Hide();
        }
        SetEdge();
    }

    private static DispatcherTimer? edgePoll;
    private static Window? edgeWindow;
    private static void SetEdge()
    {
        if (Hub.Testing || Unavailable || !Data.State.Edge)
        {
            edgePoll?.Stop();
            edgeWindow?.Hide();
            return;
        }
        edgePoll ??= Ui.Every(100, TrackEdge);
        edgePoll.Start();
    }

    // Create the narrow OLE target only during a drag. It neither hooks input nor samples the clipboard.
    private static void TrackEdge()
    {
        if (Unavailable || Popup?.IsVisible == true || System.Windows.Forms.Control.MouseButtons != System.Windows.Forms.MouseButtons.Left)
        {
            edgeWindow?.Hide();
            return;
        }
        if (edgeWindow == null)
        {
            var target = new Window
            {
                WindowStyle = WindowStyle.None,
                AllowsTransparency = true,
                Background = Ui.Tone("#10BF364F", "#10FF7A8A"),
                Width = 7,
                Topmost = true,
                ShowActivated = false,
                ShowInTaskbar = false,
                AllowDrop = true,
                ResizeMode = ResizeMode.NoResize
            };
            edgeWindow = target;
            var dwell = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(220) };
            dwell.Tick += (_, _) =>
            {
                dwell.Stop();
                if (target.IsVisible && System.Windows.Forms.Control.MouseButtons == System.Windows.Forms.MouseButtons.Left)
                    OpenPopup(true);
            };
            target.DragEnter += (_, e) =>
            {
                if (!e.Data.GetDataPresent(IdFormat) && (e.AllowedEffects & DragDropEffects.Copy) != 0) dwell.Start();
            };
            target.DragLeave += (_, _) => dwell.Stop();
            target.Drop += (_, e) =>
            {
                dwell.Stop();
                e.Effects = e.AllowedEffects & DragDropEffects.Copy;
                if (e.Effects != DragDropEffects.None) Drop(e.Data);
                e.Handled = true;
            };
        }
        var area = Hub.WorkArea(Hub.PetBounds);
        edgeWindow.Height = area.Height * .64;
        edgeWindow.Top = area.Top + area.Height * .18;
        edgeWindow.Left = area.Right - edgeWindow.Width;
        if (!edgeWindow.IsVisible) edgeWindow.Show();
    }

    public static FrameworkElement Settings()
    {
        int[] days = [0, 1, 3, 7, 30];
        var retention = Ui.Choice(["不自动清理", "保留 1 天", "保留 3 天", "保留 7 天", "保留 30 天"],
            Array.IndexOf(days, Data.State.Days), n => Guard(() => Data.Save(Data.State with { Days = days[n] })));
        var edge = Ui.Switch("拖着资料停在屏幕右侧边缘时展开", Data.State.Edge, enabled =>
            Guard(() => { Data.Save(Data.State with { Edge = enabled }); SetEdge(); }));
        edge.IsEnabled = retention.IsEnabled = !Data.Locked;
        return Ui.Col(edge, Ui.Row(Ui.Text("自动清理"), retention),
            Ui.Text(Data.Locked ? "无法载入暂存舱，原有资料已保留。请检查数据目录。" :
                "只清理本地副本，保留已固定、已分组以及待办或任务预览中的资料。移除后 7 天内可按 Ctrl + Z 撤销。",
                12, Data.Locked ? Ui.Red : Ui.Muted));
    }
}
