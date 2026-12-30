using System.Windows.Shapes;

namespace Darling;

internal static partial class Planner
{
    private static readonly string[] PaperColors = Ui.Dark
        ? ["#35232A", "#1D2A38", "#1B302D", "#35291F"]
        : ["#FFF2ED", "#EDF7FF", "#EBFAF3", "#FFF3D9"];
    private static readonly string[] InkColors = Ui.Dark
        ? ["#FFA5AC", "#8BCFFF", "#86E1C3", "#FFC480"]
        : ["#922A41", "#185A8B", "#136450", "#904009"];
    private static readonly string[] RimColors = ["#BC3D55", "#3285BC", "#26836D", "#C97425"];
    private static SolidColorBrush Rim(int index, string alpha = "FF") => Ui.Brush("#" + alpha + RimColors[index][1..]);
    private static FrameworkElement Motif(int index, double size)
    {
        if (index == 3) return Cargo.Mark(size);
        var c = new Canvas { Width = 100, Height = 100 };
        bool small = size < 25;
        void Paint(string geometry, string color, string? edge = null, double width = 3, bool flip = false)
        {
            var shape = Art(geometry, Ui.Brush("#" + color), edge == null ? null : Ui.Brush("#" + edge), width);
            if (flip) shape.RenderTransform = new MatrixTransform(-1, 0, 0, 1, 100, 0);
            c.Children.Add(shape);
        }
        switch (index)
        {
            case 1:
                Paint("M51 47L60 54L23 95L16 89Z", "FEF6EC", "54536A", 3.8);
                var gradient = new LinearGradientBrush { StartPoint = new Point(.34, .03), EndPoint = new Point(.63, .99) };
                string[] colors = ["73FFF0", "00B7BA", "146699", "243765"];
                for (int i = 0; i < colors.Length; i++) gradient.GradientStops.Add(new GradientStop(Ui.Brush("#" + colors[i]).Color, i / 3d));
                var candy = new Ellipse { Width = 67, Height = 67, Fill = gradient, Stroke = Ui.Brush("#163D5B"), StrokeThickness = 3.5 };
                Canvas.SetLeft(candy, 25);
                Canvas.SetTop(candy, 6);
                c.Children.Add(candy);
                c.Children.Add(Art("M26 35Q50 61 91 45", null, Ui.Brush("#D696F7ED"), small ? 4 : 2));
                Paint("M40 23.5A10.5 6.5 0 1 1 61 23.5A10.5 6.5 0 1 1 40 23.5Z", "F6FFFF");
                if (!small) Paint("M34 35A3 3 0 1 1 40 35A3 3 0 1 1 34 35Z", "FFFFFF");
                break;
            case 2:
                Paint("M24 75Q20 59 29 41L34 49Q39 15 90 6Q92 31 75 49L62 52L70 57Q52 77 24 75Z", "D8FFF6", "20645C", 3.5);
                Paint("M26 74L86 12L72 43L53 54L63 57L47 67Z", "47BBA9");
                Paint("M9 90L43 51L75 24L51 53L14 95Z", "1B6A6A");
                Paint("M29 64L37 68L31 76L23 71Z", "F5B147", "704029", 2);
                break;
            default:
                Paint("M4 71Q50 20 96 71L97 88L82 76L72 87L64 67Q50 62 36 67L28 87L18 76L3 88Z", "FFFDFC", "492635", small ? 5 : 3.8);
                foreach (bool mirror in new[] { false, true })
                {
                    Paint("M6 78L21 67L28 80L18 73L5 84Z", "BEC4CF", flip: mirror);
                    Paint("M11 9Q32 31 37 53L27 71L15 59Q9 45 11 9Z", "E52239", "562435", small ? 4 : 3.3, mirror);
                    Paint("M15 18L35 53L27 67L26 52Z", "A3092A", flip: mirror);
                    Paint("M14 20L20 48L16 53Z", "FF9987", flip: mirror);
                    if (!small) Paint("M9 66L12 63L15 68L12 70Z", "CC923C", flip: mirror);
                }
                break;
        }
        return VectorArt(c, size, size);
    }
    private static FrameworkElement PaperStyles(int index, Action<int> select)
    {
        var body = Ui.Row();
        for (int i = 0; i < Papers.Length; i++)
        {
            int number = i;
            var name = Caption(Papers[i], 12, Ui.Brush(InkColors[i]), true);
            name.HorizontalAlignment = HorizontalAlignment.Center;
            var group = Ui.Col(Motif(i, 35), Space(name, 0, 4));
            group.VerticalAlignment = VerticalAlignment.Center;
            var paper = Tile(group, Ui.Brush(PaperColors[i]), 11);
            paper.Width = 62;
            paper.Height = 76;
            paper.BorderThickness = new Thickness(i == index ? 2 : 1);
            paper.BorderBrush = Rim(i, i == index ? "FF" : "33");
            var layer = new Grid();
            layer.Children.Add(paper);
            if (i == index)
            {
                var check = Icon("done", 15, Rim(i));
                check.HorizontalAlignment = HorizontalAlignment.Right;
                check.VerticalAlignment = VerticalAlignment.Top;
                layer.Children.Add(Space(check, 0, -3, -3));
            }
            body.Children.Add(Space(Plain(layer, () => select(number), Papers[i]), i == 0 ? 0 : 8));
        }
        return body;
    }
}
