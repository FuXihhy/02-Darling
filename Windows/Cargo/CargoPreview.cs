using System.Threading;
using System.Windows.Input;
using System.Windows.Media.Imaging;
using UglyToad.PdfPig.DocumentLayoutAnalysis.TextExtractor;

namespace Darling;

internal static partial class Cargo
{
    private static readonly SemaphoreSlim DecodeSlots = new(2);
    private static readonly Dictionary<Guid, WeakReference<BitmapSource>> Thumbnails = [];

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
    private static Border TileImage(Item item, bool list)
    {
        var (color, shade, icon) = item.Kind switch
        {
            Kind.Link => ("#EBF7F7", "#098F97", "\uE774"),
            Kind.Folder => ("#EBF2FB", "#488BE3", ""),
            Kind.Text => ("#FDF5EC", "#7D5D45", "\uE8D2"),
            Kind.Image => ("#F4EDF7", "#9266A5", "\uEB9F"),
            Kind.Pdf => ("#FFEEEC", "#C9394E", "PDF"),
            _ => ("#F0F2F6", "#64718C", "\uE8A5")
        };
        var tile = new Border { Background = Ui.Brush(color), CornerRadius = new CornerRadius(8), ClipToBounds = true };
        if (item.Kind == Kind.Folder)
        {
            var folder = new Grid { Width = 30, Height = 24 };
            folder.Children.Add(new System.Windows.Shapes.Path
            {
                Data = Geometry.Parse("M0,4 Q0,1 3,1 L10,1 Q11,1 13,3 L15,5 L27,5 Q30,5 30,8 L30,20 Q30,23 27,23 L3,23 Q0,23 0,20 Z"),
                Fill = Ui.Brush("#3475CE")
            });
            folder.Children.Add(new Border
            {
                Margin = new Thickness(2, 7, 2, 3),
                Background = Brushes.White,
                CornerRadius = new CornerRadius(1.5)
            });
            folder.Children.Add(new Border
            {
                Margin = new Thickness(0, 9, 0, 1),
                Background = Ui.Brush(shade),
                CornerRadius = new CornerRadius(2.5)
            });
            tile.Child = folder;
            return tile;
        }
        if (item.Kind == Kind.Text && !list)
        {
            string raw = item.Text ?? "";
            var label = Ui.Text(raw[..Math.Min(160, raw.Length)].Trim(), 11, Ui.Brush(shade));
            label.VerticalAlignment = VerticalAlignment.Top;
            label.TextTrimming = TextTrimming.CharacterEllipsis;
            label.Margin = new Thickness(6, 5, 6, 4);
            tile.Child = label;
            return tile;
        }
        var symbol = Ui.Text(icon, item.Kind == Kind.Pdf ? 14 : 24, Ui.Brush(shade), item.Kind == Kind.Pdf);
        if (item.Kind != Kind.Pdf) symbol.FontFamily = new FontFamily("Segoe MDL2 Assets");
        symbol.HorizontalAlignment = HorizontalAlignment.Center;
        tile.Child = symbol;
        if (item.Kind != Kind.Image) return tile;
        void Apply(BitmapSource picture)
        {
            tile.Background = new ImageBrush(picture) { Stretch = Stretch.UniformToFill };
            tile.Child = null;
        }
        if (Thumbnails.TryGetValue(item.Id, out var cached) && cached.TryGetTarget(out var image)) Apply(image);
        else tile.Loaded += async (_, _) =>
        {
            await DecodeSlots.WaitAsync();
            try
            {
                if (!tile.IsVisible) return;
                var picture = await Task.Run(() => ReadImage(Data.Local(item), 260));
                if (tile.IsLoaded)
                {
                    Thumbnails[item.Id] = new WeakReference<BitmapSource>(picture);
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
            var layout = new DockPanel { Margin = new Thickness(15) };
            var content = Ui.Card(Ui.Text("正在载入预览…"), 8);
            var navigate = Ui.Row();
            var controls = Ui.Wrap(Ui.Btn("打开", () => Open(item.Id)),
                Ui.Btn("显示副本", () => Guard(() => SelectFile(path))), navigate);
            DockPanel.SetDock(controls, Dock.Bottom);
            layout.Children.Add(controls);
            layout.Children.Add(content);
            preview.Content = layout;
            preview.PreviewKeyDown += (_, e) =>
            {
                if (e.Key == Key.Escape || e.Key == Key.Space && Keyboard.FocusedElement is not Button)
                {
                    e.Handled = true;
                    preview.Close();
                }
            };
            async Task Draw(int index)
            {
                try
                {
                    navigate.IsEnabled = false;
                    if (item.Kind == Kind.Image)
                    {
                        var picture = await Task.Run(() => ReadImage(path, 2400));
                        content.Child = new Image { Source = picture, Stretch = Stretch.Uniform };
                    }
                    else if (item.Kind == Kind.Pdf)
                    {
                        var (text, photo, count) = await Task.Run(() => PdfPreview(path, index));
                        var panel = new DockPanel();
                        var caption = Ui.Text("本页文字与首张插图 · 完整排版请点「打开」", 12, Ui.Muted);
                        DockPanel.SetDock(caption, Dock.Top);
                        panel.Children.Add(caption);
                        if (photo != null)
                        {
                            var picture = new Image { Source = photo, Stretch = Stretch.Uniform, MaxHeight = text.Length == 0 ? 360 : 190 };
                            DockPanel.SetDock(picture, Dock.Top);
                            panel.Children.Add(picture);
                        }
                        if (text.Length != 0 || photo == null)
                            panel.Children.Add(Reader(text.Length == 0 ? "未能提取可预览的文字或插图。" : text));
                        content.Child = panel;
                        navigate.Children.Clear();
                        if (index > 0) navigate.Children.Add(Ui.Btn("上一页", () => _ = Draw(index - 1)));
                        navigate.Children.Add(Ui.Text($"  {index + 1} / {count}  ", 13, Ui.Muted));
                        if (index + 1 < count) navigate.Children.Add(Ui.Btn("下一页", () => _ = Draw(index + 1)));
                    }
                    else if (item.Kind == Kind.Folder)
                        content.Child = Reader(string.Join(Environment.NewLine,
                            Directory.EnumerateFileSystemEntries(path).Take(1000).Select(Path.GetFileName)));
                    else if (item.Text != null) content.Child = Reader(item.Text);
                    else if (TextFile(path) && new FileInfo(path).Length < 2_000_000)
                        content.Child = Reader(await File.ReadAllTextAsync(path));
                    else content.Child = Ui.Text($"{item.Name}\n\n{new FileInfo(path).Length:N0} 字节\n\n可在文件资源管理器中查看。");
                }
                catch (Exception) { content.Child = Ui.Text("无法预览这份资料，请确认副本可用且格式受支持。"); }
                finally { navigate.IsEnabled = true; }
            }
            preview.Loaded += (_, _) => _ = Draw(0);
            preview.ShowDialog();
        });
    }
}
