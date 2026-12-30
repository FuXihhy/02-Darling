using System.Windows.Input;
using static System.Math;
using static Darling.Ui;
using ShapePath = System.Windows.Shapes.Path;

namespace Darling;

internal static partial class Hub
{
    enum SpeechSide { Above, Below, Left, Right }
    readonly record struct SpeechPlacement(Rect Bounds, SpeechSide Side, double Tail);

    // Use desktop coordinates (Y increases downwards). Compare each candidate
    // after clamping, since a screen edge can push a card back over the face.
    static SpeechPlacement PlaceSpeech(Rect petBox, string edge, Size size, Rect work, Rect[] blockers)
    {
        Rect head = edge == "" ? new Rect(petBox.Left + .16 * petBox.Width, petBox.Top + .125 * petBox.Height,
            petBox.Width * .68, petBox.Height * .33) : Rect.Inflate(petBox, -2, -2);
        double cx = head.Left + head.Width / 2, cy = head.Top + head.Height / 2;
        double floor = edge == "" ? petBox.Bottom : head.Bottom;
        SpeechSide[] order = edge switch
        {
            "left" => [SpeechSide.Right, SpeechSide.Above, SpeechSide.Below, SpeechSide.Left],
            "right" => [SpeechSide.Left, SpeechSide.Above, SpeechSide.Below, SpeechSide.Right],
            "top" => [SpeechSide.Below, SpeechSide.Right, SpeechSide.Left, SpeechSide.Above],
            _ => [SpeechSide.Above, SpeechSide.Left, SpeechSide.Right, SpeechSide.Below]
        };
        double best = double.PositiveInfinity;
        SpeechPlacement result = default;
        double width = Min(size.Width, work.Width), height = Min(size.Height, work.Height);
        static double Intersection(Rect rect, Rect obstruction)
        {
            var cut = Rect.Intersect(rect, obstruction);
            return cut.IsEmpty ? 0 : cut.Width * cut.Height;
        }
        for (int index = 0; index < order.Length; index++)
        {
            var side = order[index];
            bool vertical = side is SpeechSide.Above or SpeechSide.Below;
            void Try(double along)
            {
                double x = vertical ? along : side == SpeechSide.Left ? head.Left - width : head.Right;
                double y = !vertical ? along : side == SpeechSide.Above ? head.Top - height : floor;
                var box = new Rect(Clamp(Round(x), work.Left, work.Right - width),
                    Clamp(Round(y), work.Top, work.Bottom - height), width, height);
                double gap = side switch
                {
                    SpeechSide.Above => head.Top - box.Bottom,
                    SpeechSide.Below => box.Top - floor,
                    SpeechSide.Left => head.Left - box.Right,
                    _ => box.Left - head.Right
                };
                var inside = Rect.Inflate(box, -1, -1);
                double overlap = Intersection(inside, head);
                foreach (var blocker in blockers) overlap += Intersection(inside, blocker);
                double target = vertical ? cx - box.Left : cy - box.Top;
                double span = vertical ? width : height;
                double score = overlap * 100 + Max(0, -gap - 1) * 20 + Abs(target - span / 2) + index * 26;
                if (score >= best) return;
                best = score;
                double inset = Min(vertical ? 32 : 30, span / 2);
                result = new(box, side, Clamp(target, inset, span - inset));
            }
            Try(vertical ? cx - width / 2 : cy - height / 2);
            foreach (var other in blockers)
            {
                if (other.IsEmpty) continue;
                Try(vertical ? other.Left - width : other.Top - height);
                Try(vertical ? other.Right : other.Bottom);
            }
        }
        return result;
    }

    sealed class SpeechCard : Grid
    {
        const double Gap = 10;
        readonly ShapePath tail;
        public bool Linked { get; }
        public SpeechSide Side { get; private set; } = SpeechSide.Above;
        public SpeechCard(string message, bool link)
        {
            Linked = link;
            var lines = message.Split('\n', 2);
            var body = Col(Text(lines[0], 14, Tone("#542C38", "#FFEDF3"), true));
            body.MaxWidth = link ? 227 : 247;
            if (lines.Length > 1) body.Children.Add(Text(lines[1], 12, Muted));
            var dot = new Border
            {
                Background = Pale,
                Width = 25,
                Height = 25,
                CornerRadius = new CornerRadius(13),
                Child = Icon("heart.fill", 14, Red),
                Margin = new Thickness(0, 0, 8, 0),
                VerticalAlignment = VerticalAlignment.Center
            };
            var contents = Row(dot, body);
            if (link)
            {
                var arrow = Icon("chevron.right", 12, Red);
                arrow.Margin = new Thickness(8, 0, 0, 0);
                contents.Children.Add(arrow);
                Cursor = Cursors.Hand;
            }
            var ivory = Tone("#FFFCF9", "#312831");
            var line = Tone("#F1A4A6", "#A75D72");
            Children.Add(new Border
            {
                Background = ivory,
                BorderBrush = line,
                BorderThickness = new Thickness(1),
                Padding = new Thickness(10, 8, 13, 8),
                CornerRadius = new CornerRadius(15),
                Child = contents,
                Margin = new Thickness(Gap),
                ClipToBounds = true
            });
            tail = new ShapePath
            {
                Data = Geometry.Parse("M-8,0 Q-5,0 -2,6 Q0,9 2,6 Q5,0 8,0"),
                Stroke = line,
                Fill = ivory,
                StrokeThickness = 1
            };
            var overlay = new Canvas { IsHitTestVisible = false };
            overlay.Children.Add(tail);
            Children.Add(overlay);
            Effect = Shadow(4, 1.7, .16);
            MaxWidth = 330;
            MaxHeight = 350;
        }
        public void PointAt(SpeechPlacement slot)
        {
            Side = slot.Side;
            double inset = Gap + .65;
            var (x, y, angle) = Side switch
            {
                SpeechSide.Above => (slot.Tail, slot.Bounds.Height - inset, 0),
                SpeechSide.Below => (slot.Tail, inset, 180),
                SpeechSide.Left => (slot.Bounds.Width - inset, slot.Tail, -90),
                _ => (inset, slot.Tail, 90)
            };
            Canvas.SetLeft(tail, x);
            Canvas.SetTop(tail, y);
            tail.RenderTransform = new RotateTransform(angle);
        }
    }

    static SpeechCard Speech(string message, bool link)
    {
        var card = new SpeechCard(message, link);
        card.Measure(new Size(card.MaxWidth, card.MaxHeight));
        var size = card.DesiredSize;
        card.PointAt(new(new Rect(size), SpeechSide.Above, size.Width / 2));
        return card;
    }

    static Window? speechOwner;
    static void AdjustSpeech(object? sender, EventArgs args)
    {
        if (bubble is { IsVisible: true, Content: SpeechCard card } && speechFade.Opening)
            PositionSpeech(bubble, card);
    }
    static void PositionSpeech(Window window, SpeechCard card)
    {
        if (speechOwner != pet)
        {
            if (speechOwner != null)
            {
                speechOwner.LocationChanged -= AdjustSpeech;
                speechOwner.SizeChanged -= AdjustSpeech;
            }
            speechOwner = pet;
            pet.LocationChanged += AdjustSpeech;
            pet.SizeChanged += AdjustSpeech;
        }
        var box = PetBounds;
        var area = WorkArea(box);
        card.MaxWidth = Min(330, area.Width);
        card.MaxHeight = Min(350, area.Height);
        card.Measure(new Size(card.MaxWidth, card.MaxHeight));
        var slot = PlaceSpeech(box, O.Edge, card.DesiredSize, area, OrbitObstacles());
        card.PointAt(slot);
        window.Left = slot.Bounds.Left;
        window.Top = slot.Bounds.Top;
    }
}
