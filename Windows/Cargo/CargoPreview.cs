using System.Threading;
using System.Windows.Input;
using System.Windows.Media.Imaging;
using UglyToad.PdfPig.DocumentLayoutAnalysis.TextExtractor;

namespace Darling;

internal static partial class Cargo
{
    private static readonly SemaphoreSlim DecodeSlots = new(2);
    private static readonly Dictionary<Guid, WeakReference<ImageSource>> Thumbnails = [];

    // Use the same parser as export. Avoid loading the Windows PDF renderer into the pet process.
    private static (string Text, BitmapSource? Photo, int Count) PdfPreview(string file, int index)
    {
        using var pdf = ReadPdf(file);
        var page = pdf.GetPage(index + 1);
        var text = ContentOrderTextExtractor.GetText(page);
        BitmapSource? photo = null;
        foreach (var image in page.GetImages())
        {
            if ((long)image.WidthInSamples * image.HeightInSamples > 40_000_000) continue;
            try
            {
                var bytes = image.TryGetPng(out var png) ? png : image.RawBytes.ToArray();
                using var stream = new MemoryStream(bytes);
                var bitmap = new BitmapImage();
                bitmap.BeginInit();
                bitmap.CacheOption = BitmapCacheOption.OnLoad;
                bitmap.StreamSource = stream;
                if (image.WidthInSamples > 1400) bitmap.DecodePixelWidth = 1400;
                bitmap.EndInit();
                bitmap.Freeze();
                photo = bitmap;
                break;
            }
            catch (Exception) { /* A PDF may contain a non-raster stream. */ }
        }
        return (text, photo, pdf.NumberOfPages);
    }
    private static DrawingImage PdfThumbnail(string file, int index = 0)
    {
        using var pdf = ReadPdf(file);
        var page = pdf.GetPage(index + 1);
        var canvas = new DrawingGroup();
        using (var g = canvas.Open())
        {
            double w = page.Width, h = page.Height;
            if (w <= 0 || h <= 0 || Math.Max(w, h) > 36000) throw new InvalidDataException();
            g.DrawRectangle(Brushes.White, null, new Rect(0, 0, w, h));
            g.PushClip(new RectangleGeometry(new Rect(0, 0, w, h)));
            foreach (var image in page.GetImages().Take(5))
            {
                if ((long)image.WidthInSamples * image.HeightInSamples > 16_000_000) continue;
                try
                {
                    var box = image.BoundingBox;
                    var data = image.TryGetPng(out var bytes) ? bytes : image.RawBytes.ToArray();
                    using var stream = new MemoryStream(data);
                    var photo = new BitmapImage();
                    photo.BeginInit();
                    photo.CacheOption = BitmapCacheOption.OnLoad;
                    photo.StreamSource = stream;
                    photo.DecodePixelWidth = Math.Min(260, image.WidthInSamples);
                    photo.EndInit();
                    photo.Freeze();
                    g.DrawImage(photo, new Rect(box.Left, h - box.Top, box.Width, box.Height));
                }
                catch (Exception) { /* Text remains available when the image codec is not installed. */ }
            }
            var font = new Typeface("Arial, Microsoft YaHei UI");
            foreach (var letter in page.Letters.Take(2000))
            {
                if (string.IsNullOrWhiteSpace(letter.Value)) continue;
                var origin = letter.StartBaseLine;
                var label = new FormattedText(letter.Value, System.Globalization.CultureInfo.InvariantCulture,
                    FlowDirection.LeftToRight, font, Math.Clamp(letter.PointSize, 1, 180), Brushes.Black, 1);
                g.DrawText(label, new Point(origin.X, h - origin.Y - label.Baseline));
            }
            g.Pop();
        }
        var result = new DrawingImage(canvas);
        result.Freeze();
        return result;
    }

    private static Image FileSymbol(Kind kind, double side)
    {
        return Vector(side, side, 32, 32, g =>
        {
            void Fill(string path, Brush color) => g.DrawGeometry(color, null, Geometry.Parse(path));
            switch (kind)
            {
                case Kind.Folder:
                    var blue = Ui.Tone("#1485FF", "#0A84FF");
                    Fill("M3 6 Q3 4 5 4 H10 Q12 4 13 5 L16 8 H27 Q29 8 29 10 V11 H3 Z", blue);
                    Fill("M3 12 H29 V23 Q29 25 27 25 H5 Q3 25 3 23 Z", blue);
                    break;
                case Kind.Link:
                    g.DrawEllipse(Ui.Tone("#00BFC9", "#6AC4DC"), null, new Point(16, 16), 13, 13);
                    Fill("M21.5 6 A11.5 11.5 0 0 1 27 18.5 L26 19 25 18 23 18 22 17.5 " +
                        "Q19.5 17.3 19 20 L17 21 Q15 25 19 25 L21 26 A11.5 11.5 0 0 1 6.5 22 " +
                        "Q8 21 8 18 L9 17.5 12 20 Q15 20.5 14 17 L16 18 Q18 17 17 15 " +
                        "L16 14 18 15 Q19 14 18 13 L16 12 17 12 Q19.5 14 19.5 12 L22 11 " +
                        "Q24 10 23.5 8 L21 7 Z M20 15 Q22 14 22 12 Q20 12 19 14 Z " +
                        "M14 21 Q16 22 16 19 L15 19 Z M10 21 L11 23 13 23 Z", Brushes.White);
                    break;
                default:
                    var gray = Ui.Tone("#898989", "#A9A9A9");
                    Fill("M7 5 Q7 3 9 3 H18 V10 Q18 12 20 12 H26 V27 Q26 29 24 29 H9 Q7 29 7 27 Z M20 3 L26 10 H20 Z", gray);
                    g.DrawGeometry(null, RoundPen(Brushes.White, 1.5), Geometry.Parse("M11 16 H22 M11 20 H22 M11 24 H18"));
                    break;
            }
        });
    }

    private static Border TileImage(Item item, bool list, bool compact)
    {
        var tile = new Border
        {
            CornerRadius = new CornerRadius(list ? 6 : 7),
            Background = item.Kind switch
            {
                Kind.Folder => Ui.Tone("#EFF6FF", "#2E353D"),
                Kind.Link => Ui.Tone("#EFFAFB", "#343A3B"),
                Kind.Text => Ui.Tone("#FDF6EF", "#3E382D"),
                Kind.Image => Ui.Tone("#F1FAF3", "#303B32"),
                Kind.Pdf => Ui.Tone("#FFF6F7", "#3D3536"),
                _ => Ui.Tone("#F5F5F5", "#383838")
            }
        };
        double side = list ? 21 : compact ? 31 : 41;
        if (item.Kind == Kind.Text && !list)
        {
            string raw = item.Text ?? "";
            var label = Ui.Text(raw[..Math.Min(120, raw.Length)].Trim(), compact ? 10 : 11, Ui.Tone("#59544D", "#D6D9CC"));
            label.VerticalAlignment = VerticalAlignment.Top;
            label.TextTrimming = TextTrimming.CharacterEllipsis;
            label.Margin = new Thickness(7, 6, 7, 6);
            label.LineHeight = compact ? 12.8 : 14.5;
            label.LineStackingStrategy = LineStackingStrategy.BlockLineHeight;
            tile.Child = label;
            return tile;
        }
        var region = new Grid();
        var symbol = item.Kind switch
        {
            Kind.Text => Glyph("text", side, Ui.Tone("#FC9322", "#FF9F0A")),
            Kind.Image => Glyph("photo", side, Ui.Tone("#34B754", "#30D158")),
            _ => FileSymbol(item.Kind, side)
        };
        region.Children.Add(symbol);
        if (item.Kind == Kind.Pdf && !list)
        {
            var text = Line("PDF", 9, Brushes.White, true);
            text.FontWeight = FontWeights.Bold;
            text.TextAlignment = TextAlignment.Center;
            text.FontFamily = new FontFamily("Segoe UI");
            region.Children.Add(new Border
            {
                Width = 27,
                Height = 14,
                VerticalAlignment = VerticalAlignment.Bottom,
                HorizontalAlignment = HorizontalAlignment.Left,
                Background = Ui.Brush("#CA3340"),
                CornerRadius = new CornerRadius(4),
                Margin = new Thickness(2),
                Child = text
            });
        }
        tile.Child = region;
        if (item.Kind is not (Kind.Image or Kind.Pdf)) return tile;
        void Apply(ImageSource picture)
        {
            tile.Background = new ImageBrush(picture) { Stretch = Stretch.Uniform };
            symbol.Visibility = Visibility.Collapsed;
        }
        if (Thumbnails.TryGetValue(item.Id, out var cached) && cached.TryGetTarget(out var image)) Apply(image);
        else tile.Loaded += async (_, _) =>
        {
            await DecodeSlots.WaitAsync();
            try
            {
                if (!tile.IsVisible) return;
                var picture = await Task.Run<ImageSource>(() => item.Kind == Kind.Pdf
                    ? PdfThumbnail(Data.Local(item)) : ReadImage(Data.Local(item), 300));
                if (tile.IsLoaded)
                {
                    if (Thumbnails.Count >= 160) Thumbnails.Remove(Thumbnails.Keys.First());
                    Thumbnails[item.Id] = new WeakReference<ImageSource>(picture);
                    Apply(picture);
                }
            }
            catch { /* A missing codec or unavailable preview leaves the type icon in place. */ }
            finally { DecodeSlots.Release(); }
        };
        return tile;
    }

    private static bool TextFile(string path) => Path.GetExtension(path).ToLowerInvariant() is
        ".txt" or ".tex" or ".md" or ".bib" or ".csv" or ".json" or ".yml" or ".yaml" or ".py" or ".swift"
        or ".js" or ".ts" or ".jsx" or ".tsx" or ".c" or ".h" or ".cpp" or ".hpp" or ".cs" or ".java" or ".sql"
        or ".r" or ".rs" or ".go" or ".html" or ".css" or ".xml" or ".log" or ".ini" or ".toml" or ".srt";

    private static TextBox Reader(string text)
    {
        var box = Ui.Input(text);
        box.IsReadOnly = true;
        box.TextWrapping = TextWrapping.Wrap;
        box.VerticalContentAlignment = VerticalAlignment.Top;
        box.VerticalScrollBarVisibility = ScrollBarVisibility.Auto;
        return box;
    }

    private static void Preview(Item item)
    {
        Guard(() =>
        {
            var path = Data.Local(item);
            var preview = new Window
            {
                Title = item.Name,
                Width = 630,
                Height = 520,
                MinWidth = 350,
                MinHeight = 260,
                Owner = Ui.Active,
                WindowStartupLocation = WindowStartupLocation.CenterOwner,
                ShowInTaskbar = false
            };
            var layout = new DockPanel { Background = Ui.Tone("#F1F0EF", "#212121") };
            var content = new Border
            {
                Child = Line("正在载入预览…", 13, Secondary),
                Background = Ui.Surface,
                Margin = new Thickness(16),
                CornerRadius = new CornerRadius(6),
                Effect = Ui.Shadow(6, 1, .12)
            };
            var controls = new DockPanel { Margin = new Thickness(12, 5, 12, 5) };
            var show = Ui.Btn("显示副本", () => Guard(() => SelectFile(path)));
            var open = Ui.Btn("打开", () => Open(item.Id));
            var right = Ui.Row(show, open);
            DockPanel.SetDock(right, Dock.Right);
            controls.Children.Add(right);
            var navigate = Ui.Row();
            controls.Children.Add(navigate);
            var footer = new Border
            {
                Background = Ui.Tone("#F8F7F6", "#2C2C2C"),
                BorderBrush = Ui.Tone("#1E000000", "#1EFFFFFF"),
                BorderThickness = new Thickness(0, 1, 0, 0),
                Child = controls
            };
            DockPanel.SetDock(footer, Dock.Bottom);
            layout.Children.Add(footer);
            layout.Children.Add(content);
            preview.Content = layout;
            int currentPage = 0, pages = 1;
            bool busy = false;
            int pdfMode = 0;
            preview.PreviewKeyDown += (_, e) =>
            {
                if (e.Key == Key.Escape || e.Key == Key.Space && Keyboard.FocusedElement is not Button)
                {
                    e.Handled = true;
                    preview.Close();
                }
                else if (item.Kind == Kind.Pdf && e.Key is Key.Left or Key.Right)
                {
                    var next = currentPage + (e.Key == Key.Left ? -1 : 1);
                    if (!busy && next >= 0 && next < pages) _ = Draw(next);
                    e.Handled = true;
                }
            };
            async Task Draw(int index)
            {
                try
                {
                    busy = true;
                    navigate.IsEnabled = false;
                    if (item.Kind == Kind.Image)
                    {
                        var picture = await Task.Run(() => ReadImage(path, 2400));
                        content.Background = Brushes.Transparent;
                        content.Child = new Image { Source = picture, Stretch = Stretch.Uniform };
                        var (w, h, _) = ImageSize(path);
                        navigate.Children.Add(Line($"{w} × {h} 像素", 12, Secondary));
                    }
                    else if (item.Kind == Kind.Pdf)
                    {
                        var (text, photo, count) = await Task.Run(() => PdfPreview(path, index));
                        pages = count;
                        currentPage = index;
                        var pageLayout = new DockPanel { Margin = new Thickness(10) };
                        var tools = new DockPanel { Margin = new Thickness(0, 0, 0, 8) };
                        var stack = new Grid();
                        var textBlock = Reader(text.Length == 0 ? "未提取到文字。" : text);
                        textBlock.BorderThickness = new Thickness(0);
                        var picture = new Image { Source = photo, Stretch = Stretch.Uniform };
                        var art = await Task.Run(() => PdfThumbnail(path, index));
                        var page = new Image { Source = art, Stretch = Stretch.Uniform };
                        stack.Children.Add(page);
                        stack.Children.Add(textBlock);
                        stack.Children.Add(picture);
                        void Select(int mode)
                        {
                            pdfMode = mode;
                            page.Visibility = mode == 0 ? Visibility.Visible : Visibility.Collapsed;
                            textBlock.Visibility = mode == 1 ? Visibility.Visible : Visibility.Collapsed;
                            picture.Visibility = mode == 2 ? Visibility.Visible : Visibility.Collapsed;
                        }
                        if (pdfMode == 2 && photo == null) pdfMode = 0;
                        Select(pdfMode);
                        var picker = Ui.Segments(photo == null ? ["概览", "文字"] : ["概览", "文字", "插图"], pdfMode, Select);
                        tools.Children.Add(picker);
                        var note = Line("完整排版请点「打开」", 11, Secondary);
                        note.HorizontalAlignment = HorizontalAlignment.Right;
                        tools.Children.Add(note);
                        DockPanel.SetDock(tools, Dock.Top);
                        pageLayout.Children.Add(tools);
                        pageLayout.Children.Add(stack);
                        content.Child = pageLayout;
                        navigate.Children.Clear();
                        var prior = IconButton("chevron.left", "上一页", () => _ = Draw(index - 1), 24, Secondary);
                        prior.IsEnabled = index > 0;
                        var next = IconButton("chevron.right", "下一页", () => _ = Draw(index + 1), 24, Secondary);
                        next.IsEnabled = index + 1 < count;
                        navigate.Children.Add(prior);
                        navigate.Children.Add(Line($"   {index + 1} / {count}   ", 12, Secondary));
                        navigate.Children.Add(next);
                    }
                    else if (item.Kind == Kind.Folder)
                    {
                        var entries = Directory.EnumerateFileSystemEntries(path).Take(1001).ToList();
                        navigate.Children.Add(Line(entries.Count > 1000 ? "仅显示前 1000 项" : $"{entries.Count} 项", 12, Secondary));
                        var names = Ui.Col();
                        foreach (var entry in entries.Take(1000))
                        {
                            var row = new DockPanel { Margin = new Thickness(12, 4, 12, 4) };
                            var icon = FileSymbol(Directory.Exists(entry) ? Kind.Folder : Kind.File, 19);
                            icon.Margin = new Thickness(0, 0, 8, 0);
                            row.Children.Add(icon);
                            row.Children.Add(Line(Path.GetFileName(entry), 13));
                            names.Children.Add(new Border
                            {
                                Background = names.Children.Count % 2 == 0 ? Brushes.Transparent : Ui.Tone("#08000000", "#08FFFFFF"),
                                Child = row,
                                CornerRadius = new CornerRadius(4)
                            });
                        }
                        content.Child = Ui.Scroll(names);
                    }
                    else if (item.Text != null || TextFile(path) && new FileInfo(path).Length < 2_000_000)
                    {
                        var body = Reader(item.Text ?? await File.ReadAllTextAsync(path));
                        body.Padding = new Thickness(14);
                        body.FontSize = 15;
                        body.BorderThickness = new Thickness(0);
                        content.Child = body;
                        navigate.Children.Add(Line($"{body.Text.Length} 字符", 12, Secondary));
                    }
                    else
                    {
                        var name = Middle(item.Name, 15, Label, FontWeights.SemiBold);
                        name.TextAlignment = TextAlignment.Center;
                        var size = Line($"{new FileInfo(path).Length:N0} 字节", 12, Secondary);
                        size.TextAlignment = TextAlignment.Center;
                        var center = Ui.Col(FileSymbol(item.Kind, 65), name, size);
                        center.Margin = new Thickness(20);
                        center.VerticalAlignment = VerticalAlignment.Center;
                        content.Child = center;
                    }
                }
                catch (Exception) { content.Child = Ui.Text("无法预览这份资料，请确认副本可用且格式受支持。"); }
                finally { busy = false; navigate.IsEnabled = true; }
            }

            preview.Loaded += (_, _) => _ = Draw(0);
            preview.ShowDialog();
        });
    }
}
