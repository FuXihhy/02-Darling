using System.IO.Compression;
using System.Text;
using System.Threading;
using System.Windows.Media.Imaging;
using UglyToad.PdfPig;
using UglyToad.PdfPig.Core;
using UglyToad.PdfPig.Writer;
using Windows.Media.Ocr;
using WinDecoder = Windows.Graphics.Imaging.BitmapDecoder;

namespace Darling;

internal static partial class Cargo
{
    private enum ExportKind { Copies, Organized, Zip, Markdown, Pdf, Split, Png, Jpeg, Smaller, Horizontal, Vertical, Ocr, Task }

    private static string Unique(string parent, string name)
    {
        var path = Path.Combine(parent, name);
        var stem = Path.GetFileNameWithoutExtension(name);
        var ext = Path.GetExtension(name);
        for (int i = 2; Path.Exists(path); i++)
        {
            var suffix = $" ({i})";
            path = Path.Combine(parent, stem[..Math.Min(stem.Length, Math.Max(1, 255 - ext.Length - suffix.Length))] + suffix + ext);
        }
        return path;
    }

    // Keep intermediate products in the chosen volume. The final rename cannot replace user files.
    private static string Export(Store store, List<Item> selection, ExportKind mode, string directory,
        string instruction = "", CancellationToken token = default)
    {
        if (selection.Count == 0) throw new IOException("请先选择资料。");
        PlainPath(directory);
        if (Within(directory, store.Root)) throw new IOException("请在暂存舱之外选择导出位置。");
        var id = Guid.NewGuid();
        var stage = Directory.CreateDirectory(Path.Combine(directory, ".02-" + id.ToString("N"))).FullName;
        string Make(string name) => Directory.CreateDirectory(Path.Combine(stage, name)).FullName;
        try
        {
            foreach (var item in selection) _ = store.Local(item);
            string result;
            switch (mode)
            {
                case ExportKind.Copies:
                case ExportKind.Organized:
                case ExportKind.Zip:
                    result = Make(mode == ExportKind.Organized ? "已整理资料" : "暂存资料");
                    foreach (var item in selection)
                    {
                        var dest = mode == ExportKind.Organized
                            ? Directory.CreateDirectory(Path.Combine(result, item.Label)).FullName : result;
                        CopyTree(store.Local(item), Unique(dest, item.Name));
                    }
                    if (mode == ExportKind.Zip)
                    {
                        var archive = Path.Combine(stage, "暂存资料.zip");
                        ZipFile.CreateFromDirectory(result, archive, CompressionLevel.Optimal, false, Encoding.UTF8);
                        result = archive;
                    }
                    break;

                case ExportKind.Task:
                    result = Make("02 任务包");
                    var manifest = new StringBuilder("# 任务说明\n\n").Append(instruction).Append("\n\n## 资料清单\n\n");
                    for (var index = 0; index < selection.Count; index++)
                    {
                        token.ThrowIfCancellationRequested();
                        var item = selection[index];
                        var relative = $"资料/{index + 1:000}/{item.Name}";
                        var dest = Path.Combine(result, relative);
                        Directory.CreateDirectory(Path.GetDirectoryName(dest)!);
                        // Text and URL attachments must describe exactly what
                        // was confirmed, even if a second editor touched the file.
                        if (item.Kind is Kind.Text or Kind.Link) File.WriteAllText(dest, Payload(item));
                        else CopyTree(store.Local(item), dest);
                        manifest.Append("- ").AppendLine(relative);
                        if (item.Text != null) manifest.AppendLine().AppendLine(item.Text).AppendLine();
                    }
                    File.WriteAllText(Path.Combine(result, "任务说明.md"), manifest.ToString());
                    break;

                case ExportKind.Markdown:
                    result = Path.Combine(stage, "资料清单.md");
                    File.WriteAllText(result, string.Join("\n\n", selection.Select((i, index) =>
                        $"## {index + 1}. {i.Name}" + (i.Text == null ? "" : "\n\n" + i.Text))));
                    break;

                case ExportKind.Pdf:
                    result = Path.Combine(stage, "合并资料.pdf");
                    using (var builder = new PdfDocumentBuilder())
                    {
                        foreach (var item in selection)
                        {
                            var path = store.Local(item);
                            if (item.Kind == Kind.Image)
                            {
                                var bitmap = ReadImage(path);
                                var w = bitmap.PixelWidth;
                                var h = bitmap.PixelHeight;
                                builder.AddPage(w, h).AddPng(Encode(bitmap), new PdfRectangle(0, 0, w, h));
                            }
                            else if (item.Kind == Kind.Pdf)
                            {
                                using var input = ReadPdf(path);
                                for (int page = 1; page <= input.NumberOfPages; page++) builder.AddPage(input, page);
                            }
                            else throw new IOException("仅支持合并图片和 PDF。");
                        }
                        File.WriteAllBytes(result, builder.Build());
                        using var check = ReadPdf(result);
                        if (check.NumberOfPages != builder.Pages.Count) throw new IOException("PDF 页面数量不符。");
                    }
                    break;

                case ExportKind.Split:
                    result = Make("拆分页");
                    foreach (var item in selection)
                    {
                        if (item.Kind != Kind.Pdf) throw new IOException("请选择 PDF。");
                        using var input = ReadPdf(store.Local(item));
                        for (int page = 1; page <= input.NumberOfPages; page++)
                        {
                            using var part = new PdfDocumentBuilder();
                            part.AddPage(input, page);
                            var name = $"{Path.GetFileNameWithoutExtension(item.Name)}-{page:000}.pdf";
                            File.WriteAllBytes(Unique(result, name), part.Build());
                        }
                    }
                    break;

                case ExportKind.Horizontal:
                case ExportKind.Vertical:
                    bool across = mode == ExportKind.Horizontal;
                    result = Path.Combine(stage, across ? "横向拼接.png" : "纵向拼接.png");
                    File.WriteAllBytes(result, Encode(Stitch(selection.Select(i => store.Local(i)).ToList(), across)));
                    break;

                case ExportKind.Ocr:
                    result = Path.Combine(stage, "图片文字.txt");
                    var sections = new List<string>();
                    foreach (var item in selection)
                    {
                        var text = Recognize(store.Local(item)).GetAwaiter().GetResult();
                        sections.Add(item.Name + "\n" + (text.Length == 0 ? "未识别到文字" : text));
                    }
                    File.WriteAllText(result, string.Join("\n\n", sections));
                    break;

                default:
                    bool png = mode != ExportKind.Jpeg;
                    result = Make(mode == ExportKind.Smaller ? "缩小图片" : png ? "PNG 图片" : "JPEG 图片");
                    foreach (var item in selection)
                    {
                        var image = ReadImage(store.Local(item), mode == ExportKind.Smaller ? 1600 : int.MaxValue);
                        var file = Unique(result, Path.GetFileNameWithoutExtension(item.Name) + (png ? ".png" : ".jpg"));
                        File.WriteAllBytes(file, Encode(image, png));
                    }
                    break;
            }
            token.ThrowIfCancellationRequested();
            var output = Unique(directory, Path.GetFileName(result));
            if (Directory.Exists(result)) Directory.Move(result, output);
            else File.Move(result, output);
            return output;
        }
        finally { Discard(directory, id, ".02-"); }
    }

    private static PdfDocument ReadPdf(string path)
    {
        var doc = PdfDocument.Open(path);
        if (!doc.IsEncrypted && doc.NumberOfPages > 0) return doc;
        doc.Dispose();
        throw new IOException("PDF 加密或没有可读取的页面。");
    }

    private static (int Width, int Height, int Orientation) ImageSize(string file)
    {
        using var source = File.OpenRead(file);
        var picture = BitmapFrame.Create(source, BitmapCreateOptions.DelayCreation, BitmapCacheOption.None);
        var w = picture.PixelWidth;
        var h = picture.PixelHeight;
        if (Math.Max(w, h) > 32768 || (long)w * h > 80_000_000 || Math.Min(w, h) <= 0)
            throw new IOException("图像过大，请先缩小后重试。");
        int orientation = 1;
        try
        {
            if (picture.Metadata is BitmapMetadata meta)
            {
                if (meta.GetQuery("/app1/ifd/{ushort=274}") is ushort exif) orientation = exif;
                else if (meta.GetQuery("/ifd/{ushort=274}") is ushort tiff) orientation = tiff;
            }
        }
        catch (Exception ex) when (ex is NotSupportedException or ArgumentException) { }
        return orientation is >= 5 and <= 8 ? (h, w, orientation) : (w, h, orientation);
    }

    private static BitmapSource ReadImage(string file, int limit = int.MaxValue)
    {
        var (w, h, orientation) = ImageSize(file);
        using var stream = File.OpenRead(file);
        var image = new BitmapImage();
        image.BeginInit();
        image.CacheOption = BitmapCacheOption.OnLoad;
        image.StreamSource = stream;
        if (Math.Max(w, h) > limit)
        {
            if (w >= h ^ orientation is >= 5 and <= 8) image.DecodePixelWidth = limit;
            else image.DecodePixelHeight = limit;
        }
        image.Rotation = orientation switch
        {
            3 or 4 => Rotation.Rotate180,
            5 or 6 => Rotation.Rotate90,
            7 or 8 => Rotation.Rotate270,
            _ => Rotation.Rotate0
        };
        image.EndInit();
        image.Freeze();
        BitmapSource pixels = orientation is 2 or 4 or 5 or 7
            ? new TransformedBitmap(image, new ScaleTransform(-1, 1)) : image;
        pixels.Freeze();
        return pixels;
    }

    // Rebuild from pixels to strip EXIF, GPS and other source metadata from converted/sent images.
    private static byte[] Encode(BitmapSource image, bool png = true)
    {
        var width = image.PixelWidth;
        var height = image.PixelHeight;
        var stride = checked(width * 4);
        var buffer = new byte[checked(stride * height)];
        var converted = new FormatConvertedBitmap(image, PixelFormats.Bgra32, null, 0);
        converted.CopyPixels(buffer, stride, 0);
        if (!png)
        {
            for (var p = 0; p < buffer.Length; p += 4)
            {
                int a = buffer[p + 3];
                for (var i = 0; i < 3; i++) buffer[p + i] = (byte)(255 - a + (buffer[p + i] * a + 127) / 255);
                buffer[p + 3] = 255;
            }
        }
        var pixels = BitmapSource.Create(width, height, 96, 96, PixelFormats.Bgra32, null, buffer, stride);
        BitmapEncoder encoder = png ? new PngBitmapEncoder() : new JpegBitmapEncoder { QualityLevel = 90 };
        encoder.Frames.Add(BitmapFrame.Create(pixels));
        using var stream = new MemoryStream();
        encoder.Save(stream);
        return stream.ToArray();
    }

    private static BitmapSource Stitch(List<string> files, bool across)
    {
        int w = 0, h = 0;
        foreach (var file in files)
        {
            var (width, height, _) = ImageSize(file);
            w = across ? w + width : Math.Max(w, width);
            h = across ? Math.Max(h, height) : h + height;
            if (Math.Max(w, h) > 32768 || (long)w * h > 40_000_000)
                throw new IOException("拼图过大，请减少图片或先缩小。");
        }
        var output = new byte[w * h * 4];
        var offset = 0;
        foreach (var file in files)
        {
            var source = new FormatConvertedBitmap(ReadImage(file), PixelFormats.Bgra32, null, 0);
            var x = across ? offset : (w - source.PixelWidth) / 2;
            var y = across ? (h - source.PixelHeight) / 2 : offset;
            source.CopyPixels(Int32Rect.Empty, output, 4 * w, 4 * (y * w + x));
            offset += across ? source.PixelWidth : source.PixelHeight;
        }
        return BitmapSource.Create(w, h, 96, 96, PixelFormats.Bgra32, null, output, w * 4);
    }

    private static async Task<string> Recognize(string path)
    {
        var engine = OcrEngine.TryCreateFromUserProfileLanguages()
            ?? OcrEngine.AvailableRecognizerLanguages.Select(OcrEngine.TryCreateFromLanguage).FirstOrDefault(x => x != null)
            ?? throw new IOException("Windows 没有可用的文字识别语言包，请在系统语言设置中安装。");
        var data = Encode(ReadImage(path, (int)OcrEngine.MaxImageDimension), false);
        using var stream = new MemoryStream(data).AsRandomAccessStream();
        var decoder = await WinDecoder.CreateAsync(stream);
        using var image = await decoder.GetSoftwareBitmapAsync(Windows.Graphics.Imaging.BitmapPixelFormat.Bgra8,
            Windows.Graphics.Imaging.BitmapAlphaMode.Premultiplied);
        var result = await engine.RecognizeAsync(image);
        return string.Join("\n", result.Lines.Select(line => line.Text));
    }
}
