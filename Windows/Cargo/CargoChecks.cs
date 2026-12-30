using System.Globalization;
using System.IO.Compression;
using System.Windows.Input;
using System.Windows.Media.Imaging;
using UglyToad.PdfPig.Core;
using UglyToad.PdfPig.Fonts.Standard14Fonts;
using UglyToad.PdfPig.Writer;
using Windows.Media.Ocr;

namespace Darling;

internal static partial class Cargo
{
    private static void Require(bool pass, string what)
    {
        if (!pass) throw new InvalidOperationException("暂存舱回归失败 · " + what);
    }

    private static void Reject(Action action, string what)
    {
        try { action(); }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { return; }
        throw new InvalidOperationException("暂存舱应拒绝 · " + what);
    }

    private static byte[] Sample(int width, int height, bool letters = false)
    {
        var visual = new DrawingVisual();
        using (var g = visual.RenderOpen())
        {
            g.DrawRectangle(letters ? Brushes.White : Ui.Brush("#F7D6C8"), null, new Rect(0, 0, width, height));
            if (letters)
            {
                g.DrawText(new FormattedText("WELCOME HOME", CultureInfo.InvariantCulture, FlowDirection.LeftToRight,
                    new Typeface("Arial"), 90, Brushes.Black, 1), new Point(48, 45));
            }
            else
            {
                g.DrawEllipse(Ui.Brush("#FFF2DC"), null, new Point(.72 * width, .36 * height), .13 * width, .13 * width);
                g.DrawEllipse(Ui.Brush("#D68187"), null, new Point(.3 * width, 1.25 * height), width, .7 * height);
                g.DrawEllipse(Ui.Brush("#974C72"), null, new Point(.52 * width, 1.42 * height), width, .7 * height);
            }
        }
        var bitmap = new RenderTargetBitmap(width, height, 96, 96, PixelFormats.Pbgra32);
        bitmap.Render(visual);
        return Encode(bitmap);
    }

    // Synthetic fixtures only. No access to the system clipboard, user documents or real model providers.
    public static void Test()
    {
        if (!Hub.Testing) throw new InvalidOperationException("仅可在隔离环境运行。");
        var root = Directory.CreateDirectory(Path.Combine(Hub.Root, "cargo-samples")).FullName;
        var src = Directory.CreateDirectory(Path.Combine(root, "设计参考")).FullName;
        var dest = Directory.CreateDirectory(Path.Combine(root, "exports")).FullName;
        var file = Path.Combine(src, "说明.md");
        File.WriteAllText(file, "Original");
        var doc = Path.Combine(root, "研究计划.pdf");
        using (var b = new PdfDocumentBuilder())
        {
            var font = b.AddStandard14Font(Standard14Font.Helvetica);
            b.AddPage(275, 360).AddText("RESEARCH PLAN", 16, new PdfPoint(30, 300), font);
            File.WriteAllBytes(doc, b.Build());
        }

        var local = new Store(root);
        var dropped = new DataObject();
        dropped.SetData(DataFormats.FileDrop, new[] { file, src });
        dropped.SetText("shadow");
        Require(ReadInput(dropped).Select(i => i.File).SequenceEqual([file, src]), "OLE drop preference");
        var virtualFile = new DataObject();
        var descriptor = new byte[596];
        descriptor[0] = 1;
        System.Text.Encoding.Unicode.GetBytes("附件.md").CopyTo(descriptor, 76);
        virtualFile.SetData("FileGroupDescriptorW", new MemoryStream(descriptor));
        virtualFile.SetData("FileContents", new MemoryStream("fixture"u8.ToArray()));
        var attachment = local.Collect(ReadInput(virtualFile).Single());
        Require(attachment.Kind == Kind.File && attachment.Name == "附件.md" &&
            File.ReadAllText(local.Local(attachment)) == "fixture", "virtual attachment");
        var note = local.Collect(new Input(Text: "  第一行\n第二行\n"));
        var link = local.Collect(new Input(Text: "https://example.invalid/help"));
        var folder = local.Collect(new Input(File: src));
        var original = local.Collect(new Input(File: file));
        var extra = local.Collect(new Input(File: file));
        var picture = local.Collect(new Input(Bytes: Sample(240, 160), Name: "樱色海岸.png",
            From: "https://sample:password@example.invalid/image?temporary=1#details"));
        var second = local.Collect(new Input(Bytes: Sample(27, 18)));
        var pdf = local.Collect(new Input(File: doc));
        local.Commit([note, link, folder, original, extra, picture, second, pdf]);
        Require(File.ReadAllText(local.Local(note)) == note.Text && File.ReadAllText(local.Local(link)).Contains("URL=" + link.Text), "text and link");
        Require(File.ReadAllText(Path.Combine(local.Local(folder), "说明.md")) == "Original", "nested directory");
        Require(picture.Source == "https://example.invalid/image", "image source sanitization");
        var outbound = Outgoing(local, [picture, note]);
        Require(outbound.GetData(DataFormats.FileDrop) is string[] batch && batch.Length == 2 &&
            (string)outbound.GetData(IdFormat) == $"{picture.Id},{note.Id}", "drag payload");
        Require(Outgoing(local, [note]).GetText() == note.Text, "outbound text");
        var urlBytes = Outgoing(local, [link]).GetData("UniformResourceLocatorW", false);
        Require(System.Text.Encoding.Unicode.GetString(Bytes(urlBytes)!).TrimEnd('\0') == link.Text, "outbound web URL");
        Reject(() => local.Collect(new Input(File: root)), "recursive import");
        Reject(() => local.Edit(link, "file:///C:/bad"), "unsafe URL");
        Reject(() => local.Rename([note.Id], "..\\bad"), "directory traversal");
        Reject(() => local.Rename([note.Id], "NUL.txt"), "Windows device name");
        var stale = note;
        local.Update([note.Id], i => i with { Group = "临时组", Pinned = true });
        local.Edit(stale, "请核对第 3 张图的坐标轴。");
        Require(local.Entries.Single(i => i.Id == note.Id) is { Group: "临时组", Pinned: true }, "edit preserves newer pin and group");
        Reject(() => local.Edit(stale, "旧编辑器覆盖"), "stale text editor");
        local.Update([note.Id], i => i with { Group = "", Pinned = false });
        note = local.Entries.Single(i => i.Id == note.Id);
        Require(File.ReadAllText(local.Local(note)) == note.Text, "atomic edit");
        var (duplicates, skipped) = local.FindDuplicates(local.Entries);
        Require(duplicates.SetEquals([extra.Id]) && skipped == 1, "content duplicate selection");
        local.Reorder([picture.Id, folder.Id], note.Id);
        Require(local.Entries[0] == folder && local.Entries[1] == picture, "stable selection order");
        string Output(ExportKind mode, params Item[] selected) =>
            Task.Run(() => Export(local, [.. selected], mode, dest, "整理成笔记")).GetAwaiter().GetResult();

        var copies = Output(ExportKind.Copies, original, extra);
        Require(File.Exists(Path.Combine(copies, "说明 (2).md")) && Output(ExportKind.Copies, original) != copies, "collision handling");
        var grouped = Output(ExportKind.Organized, original, note, folder, picture, link);
        Require(Directory.GetDirectories(grouped).Length == 5, "organized export");
        using (var zip = ZipFile.OpenRead(Output(ExportKind.Zip, original, folder)))
            Require(zip.Entries.Count == 2, "ZIP");
        Require(File.ReadAllText(Output(ExportKind.Markdown, link, note)).Contains(note.Text!), "Markdown");
        File.WriteAllText(local.Local(note), "external change");
        File.WriteAllText(local.Local(link), "different url");
        var package = Output(ExportKind.Task, folder, link, note);
        Require(File.ReadAllText(Path.Combine(package, "资料", "003", note.Name)) == Payload(note)
            && File.ReadAllText(Path.Combine(package, "资料", "002", link.Name)) == Payload(link), "preview payload equals attachments");
        File.WriteAllText(local.Local(note), Payload(note));
        File.WriteAllText(local.Local(link), Payload(link));
        Require(File.Exists(Path.Combine(package, "资料", "001", folder.Name, "说明.md")) &&
            !File.ReadAllText(Path.Combine(package, "任务说明.md")).Contains(root), "portable task package");
        Reject(() => Export(local, [folder], ExportKind.Task, local.Root), "export to self");
        local.Rename([original.Id, extra.Id], "资料");
        Require(local.Entries.Where(i => i.Kind == Kind.File).Select(i => i.Name).SequenceEqual(["资料 01.md", "资料 02.md"]), "batch rename");
        var horizontal = ImageSize(Output(ExportKind.Horizontal, picture, second));
        var vertical = ImageSize(Output(ExportKind.Vertical, picture, second));
        Require(horizontal.Width == 267 && horizontal.Height == 160 && vertical.Width == 240 && vertical.Height == 178, "image stitching");
        foreach (var mode in new[] { ExportKind.Png, ExportKind.Jpeg })
            Require(ImageSize(Directory.GetFiles(Output(mode, picture)).Single()).Width == 240, "image conversion");
        var large = local.Collect(new Input(Bytes: Sample(3200, 120)));
        Require(ImageSize(Directory.GetFiles(Output(ExportKind.Smaller, large)).Single()).Width == 1600, "image resize");
        var combined = Output(ExportKind.Pdf, second, pdf, picture);
        using (var input = ReadPdf(combined))
            Require(input.NumberOfPages == 3 && input.GetPage(1).Width == 27 && input.GetPage(2).Text.Contains("RESEARCH"), "PDF merge");
        Require(PdfPreview(combined, 0).Photo?.PixelWidth == 27 && PdfPreview(combined, 1).Text.Contains("RESEARCH"),
            "PDF photo and text preview");
        var combinedItem = local.Collect(new Input(File: combined));
        Require(Directory.GetFiles(Output(ExportKind.Split, combinedItem)).Length == 3, "PDF split");
        var prior = Directory.GetFileSystemEntries(dest).Length;
        Reject(() => Output(ExportKind.Pdf, picture, link), "non-PDF merge");
        Require(Directory.GetFileSystemEntries(dest).Length == prior, "failed export rollback");

        if (OcrEngine.AvailableRecognizerLanguages.Count > 0)
        {
            var sample = local.Collect(new Input(Bytes: Sample(1024, 210, true)));
            var result = File.ReadAllText(Output(ExportKind.Ocr, sample)).Replace(" ", "");
            Require(result.Contains("WELCOME", StringComparison.OrdinalIgnoreCase), "Windows OCR");
            Console.WriteLine("PASS Cargo Windows OCR · WELCOME");
        }
        else Console.WriteLine("SKIP Windows OCR · no installed language");
        var preview = Brief.Read(local, [large, pdf, link], default);
        using (var stream = new MemoryStream(preview.Parts[0].Image!))
            Require(BitmapFrame.Create(stream).PixelWidth == 2048, "Codex image limit");
        Require(!preview.Blocked && preview.Prompt("总结").Contains("RESEARCH PLAN") && preview.Prompt("总结").Contains(link.Text!), "Codex preview");
        Require(Brief.Read(local, [folder], default).Blocked && Sensitive(@"C:\Users\Sample\test.md")
            && Sensitive("access_token=example") && !Sensitive(link.Text!), "Codex private data guard");
        var scan = local.Collect(new Input(File: Output(ExportKind.Pdf, picture)));
        Require(Brief.Read(local, [scan], default).Blocked, "image-only PDF cannot be sent as empty text");
        var immutable = local.Collect(new Input(Text: "确认的文字"));
        var snapshot = Brief.Read(local, [immutable], default);
        File.WriteAllText(local.Local(immutable), "预览后改变的副本");
        Require(snapshot.Prompt("复核").Contains("确认的文字") && !snapshot.Prompt("复核").Contains("预览后改变"), "immutable preview");
        var lines = TaskLines("1. 3.14 复核\n- [ ] 校对\n☐ 整理图片\n2026.12.30 例会", true);
        Require(TaskLines(string.Join("\n", lines), false).SequenceEqual(["3.14 复核", "校对", "整理图片", "2026.12.30 例会"]), "decimal retention");
        var imports = TaskLines("1. 3.14 复核\r\n2026.12.30 例会\n2.0.1 发布\u20283、检查\n4)测试\n5. 6. 保留", true);
        Require(TaskLines(string.Join("\n", imports) + "\n   \n  7. 手动输入  \n- 手动标题", false).SequenceEqual(
            ["3.14 复核", "2026.12.30 例会", "2.0.1 发布", "检查", "测试", "6. 保留", "7. 手动输入", "- 手动标题"]),
            "M01 single stripping pass and user-edited line prefixes");
        var saved = local.Entries.ToList();
        var now = DateTime.UtcNow;
        Require(local.Remove([link.Id, note.Id, pdf.Id], [pdf.Id], now) == 2, "protected references");
        local = new Store(root);
        local.Undo(now);
        Require(local.Entries.SequenceEqual(saved), "persistent undo");
        local.Update([folder.Id], i => i with { Pinned = true });
        local.Update([picture.Id], i => i with { Group = "样例" });
        local.Save(local.State with { Days = 1 });
        local.Clean(now.AddDays(2), [pdf.Id]);
        Require(local.Entries.Select(i => i.Id).ToHashSet().SetEquals([folder.Id, picture.Id, pdf.Id]), "expiry exceptions");
        local.Clean(now.AddDays(10), [pdf.Id]);
        Require(local.State.Bin.Count == 0 && !File.Exists(local.Local(note, false)) && File.ReadAllText(file) == "Original", "7-day bin");
        var manifest = Path.Combine(local.Root, "index.json");
        File.WriteAllText(manifest, "broken");
        var broken = new Store(root);
        Reject(() => broken.Save(broken.State), "corrupt index");
        Require(broken.Locked && File.ReadAllText(manifest) == "broken", "preserve corrupt data");

        Data.Commit([Data.Collect(new Input(Bytes: Sample(240, 160), Name: picture.Name)),
            Data.Collect(new Input(File: src)),
            Data.Collect(new Input(File: doc)),
            Data.Collect(new Input(Text: note.Text)),
            Data.Collect(new Input(Text: "https://example.org/course")),
            Data.Collect(new Input(Text: "最后一页要补上实验误差和参考文献。"))]);
        Board.TestSelection();
        Transfer.CheckBackground();
        Console.WriteLine("PASS Cargo · copies / reorder / protected undo / 12 exports / Codex preview / task parser");
    }

    private sealed partial class Transfer
    {
        public static void CheckBackground()
        {
            var note = Data.Entries.First(i => i.Kind == Kind.Text);
            var t = new Transfer([note], "检查预览", null);
            Require(PreviewIds.Contains(note.Id), "foreground preview protected");
            bool mutated = false;
            Change(() => mutated = true, mutating: [note.Id]);
            Require(!mutated && Data.Remove([note.Id], Protected(), DateTime.UtcNow) == 0, "preview blocks changes and removal");
            t.prompt.Text = "修改过的任务";
            t.Window.Close();
            t = new Transfer([note], "原始标题", null);
            Require(t.prompt.Text == "修改过的任务", "task preview draft survives close");
            t.background = true;
            t.ReleasePreview();
            Require(!PreviewIds.Contains(note.Id) && t.items.Count == 0, "finished preview released");
            Data.Edit(note, "newly edited");
            Require(t.RestoreItems() && t.items.Single().Text == "newly edited" && PreviewIds.Contains(note.Id), "retry reloads edited copy");
            t.background = true; t.ReleasePreview();
            var now = DateTime.UtcNow;
            Data.Remove([note.Id], [], now);
            Require(!t.RestoreItems() && !t.send.IsEnabled && !t.pack.IsEnabled, "missing attachment blocks retry");
            Data.Undo(now);
            Require(t.RestoreItems(), "restored copy permits retry");
            t.Window.Close();
            Require(!PreviewIds.Contains(note.Id), "closed preview released");
            Data.Edit(Data.Entries.Single(i => i.Id == note.Id), note.Text!);
            Drafts.Clear();
        }
    }

    private sealed partial class Board
    {
        public static void TestSelection()
        {
            var b = new Board(true, []);
            b.Refresh();
            b.Measure(new Size(406, 362));
            b.Arrange(new Rect(0, 0, 406, 362));
            b.UpdateLayout();
            b.Fit();
            Require(b.columns == 4 && b.tiles.ItemHeight == 99, "compact four-column grid");
            b.UpdateLayout();
            b.Pick(4, ModifierKeys.None);
            b.StartMarquee(ModifierKeys.Shift);
            Rect span = b.Box(0);
            span.Union(b.Box(1));
            b.Sweep(span);
            Require(b.Ids.SequenceEqual(new[] { 0, 1, 4 }.Select(i => b.rows[i].Id)) && b.marker.Visibility == Visibility.Visible,
                "add a two-card marquee to the previous selection");
            b.Sweep(b.Box(1));
            Require(b.selected.SetEquals([b.rows[1].Id, b.rows[4].Id]), "marquee contraction retains only base and current rectangle");
            b.EndPress();
            b.Pick(0, ModifierKeys.None);
            b.Pick(3, ModifierKeys.Control);
            b.Pick(5, ModifierKeys.Control | ModifierKeys.Shift);
            Require(b.Ids.SequenceEqual(new[] { 0, 3, 4, 5 }.Select(i => b.rows[i].Id)), "Ctrl+Shift adds range without clearing other items");
            Console.WriteLine("PASS Cargo · marquee expansion and contraction / Ctrl+Shift / stale editor / image-only PDF / Unicode lists");
            b.ShowDropState(true);
            Require(b.dropTarget.Visibility == Visibility.Visible, "external drop overlay");
            b.ShowDropState(false);
            b.Pick(0, ModifierKeys.None);
            b.Pick(1, ModifierKeys.Control);
            Require(b.selected.Count == 2 && b.chosen.Visibility == Visibility.Visible &&
                b.initial.Visibility == Visibility.Collapsed, "Ctrl selection and contextual tools");
            b.Pick(3, ModifierKeys.Shift);
            Require(b.Ids.SequenceEqual(Data.Entries.Skip(1).Take(3).Select(i => i.Id)), "Shift selection");
            var full = new Board(false, b.Ids);
            full.Refresh();
            Require(full.Ids.SequenceEqual(b.Ids), "spotlight");
            full.search.Text = "实验误差";
            Require(full.rows.Count == 1 && full.rows[0].Text!.Contains("参考文献") && full.clearSearch.Visibility == Visibility.Visible,
                "search by body");
            full.clearSearch.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            Require(full.rows.Count == Data.Entries.Count && full.search.Text == "", "clear search");
            full.search.Text = "研究计划.pdf";
            Require(full.rows.Single().Name == "研究计划.pdf", "search by file name");
            full.search.Clear();
            full.Pick(3, ModifierKeys.None);
            full.filter = 1;
            full.Refresh();
            Require(full.rows.Count == 1 && full.selected.Count == 0, "hide filtered items from actions");
            b.listMode = true;
            b.Refresh();
            Require(b.columns == 1 && b.tiles.ItemHeight == 53 && b.selected.Count == 3, "list preserves selection");
        }
    }
}
