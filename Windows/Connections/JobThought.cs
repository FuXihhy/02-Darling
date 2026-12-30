using System.Windows.Media.Animation;
using static Darling.Ui;

namespace Darling;

internal static partial class Connect
{
    // Score candidate positions after clipping, so even at a screen edge the bubble
    // leaves the eyes and any open work cards as unobscured as possible.
    static (Rect Box, bool Left, bool Above) ThoughtLayout(bool includeWork = true)
    {
        var pet = Hub.PetBounds;
        var screen = Hub.WorkArea(pet);
        bool side = pet.Width < pet.Height * .69;
        bool top = pet.Width > pet.Height * 1.1 && pet.Top < screen.Top + 4;
        double center = pet.Left + pet.Width / 2;
        double head = pet.Top + pet.Height * (side ? .10 : .135);
        bool peek = side || pet.Width > pet.Height;
        var eyes = new Rect(pet.Left + .15 * pet.Width, pet.Top + pet.Height * (peek ? .14 : .20),
            .70 * pet.Width, pet.Height * (peek ? .77 : .26));
        var work = includeWork && floatWindow != null && CardHeight(floatWindow) > 0 && double.IsFinite(floatWindow.Left + floatWindow.Top)
            ? new Rect(floatWindow.Left, floatWindow.Top, floatWindow.Width, CardHeight(floatWindow)) : Rect.Empty;
        Rect Fit(double x, double y) => new(
            Math.Clamp(Math.Round(x), screen.Left, Math.Max(screen.Left, screen.Right - 64)),
            Math.Clamp(Math.Round(y), screen.Top, Math.Max(screen.Top, screen.Bottom - 49)), 64, 49);
        double Area(Rect a, Rect b)
        {
            var r = Rect.Intersect(a, b);
            return r.IsEmpty ? 0 : r.Width * r.Height;
        }
        bool right = !side || center < screen.Left + screen.Width / 2;
        double dx = Math.Min(pet.Width * .31, pet.Width * .235 + 9) * (right ? 1 : -1);
        var choices = new List<Rect>();
        if (head - 49 >= screen.Top || top || side)
        {
            double y = top || head - 49 < screen.Top ? pet.Bottom - (top ? pet.Height * .1 : 0) : head - 49;
            choices.Add(Fit(center + dx - 32, y));
            choices.Add(Fit(center - dx - 32, y));
        }
        double west = pet.Left + pet.Width * .08 - 64, east = pet.Right - pet.Width * .08;
        choices.Add(Fit(right ? east : west, head - .36 * 49));
        choices.Add(Fit(right ? west : east, head - .36 * 49));
        var box = choices.MinBy(rect => 4 * Area(rect, eyes) + Area(rect, work));
        return (box, box.Left + 32 >= center, box.Top + 24.5 > eyes.Top + eyes.Height / 2);
    }
    public static Rect ThoughtBounds() => ThoughtLayout().Box;
    public static string ThoughtKey
    {
        get
        {
            var (_, left, above) = ThoughtLayout();
            return $"{Badge}|{left}|{above}|{prefs.Collapsed}|{cards.Sum(j => j.Waiting)}|{cards.Count(j => j.State == JobState.失败)}|{cards.FirstOrDefault()?.State}";
        }
    }

    static FrameworkElement ThinkingDots(bool compact, double? diameter = null)
    {
        double d = diameter ?? (compact ? 3.25 : 4.4);
        var dots = Row();
        for (int i = 0; i < 3; i++)
        {
            var shift = new TranslateTransform();
            var dot = Round(new Border(), Brush(i == 0 ? "#993049" : i == 1 ? "#C03258" : "#EB6278"), d);
            dot.Width = dot.Height = d;
            double spacing = compact ? .625 : 1.25;
            dot.Margin = new(i == 0 ? 0 : spacing, 0, i == 2 ? 0 : spacing, 0);
            dot.RenderTransform = shift;
            if (SystemParameters.ClientAreaAnimation)
            {
                var motion = new DoubleAnimationUsingKeyFrames
                {
                    BeginTime = TimeSpan.FromSeconds(i * .16),
                    Duration = TimeSpan.FromSeconds(1.9),
                    RepeatBehavior = RepeatBehavior.Forever
                };
                motion.KeyFrames.Add(new SplineDoubleKeyFrame(compact ? -2.7 : -3.3, KeyTime.FromTimeSpan(TimeSpan.FromSeconds(.29)), new(.3, .1, .4, 1)));
                motion.KeyFrames.Add(new SplineDoubleKeyFrame(0, KeyTime.FromTimeSpan(TimeSpan.FromSeconds(.58)), new(.4, 0, .6, 1)));
                dot.Loaded += (_, _) => shift.BeginAnimation(TranslateTransform.YProperty, motion);
                dot.Unloaded += (_, _) => shift.BeginAnimation(TranslateTransform.YProperty, null);
            }
            dots.Children.Add(dot);
        }
        return dots;
    }
    public static FrameworkElement Thought()
    {
        var (_, left, above) = ThoughtLayout();
        var bubble = new Canvas { Width = 64, Height = 49, Background = Brushes.Transparent, Effect = Shade(.19, 2.5, 1) };
        var ink = Brush("#713746");
        int active = cards.Count(j => j.Active), done = cards.Count(j => j.State == JobState.本轮结束);
        int waiting = cards.Sum(j => j.Waiting), questions = cards.Sum(j => j.Questions);
        int failed = cards.Count(j => j.State == JobState.失败), paused = cards.Count(j => j.State == JobState.中断);
        var first = cards.FirstOrDefault()?.State;
        bool compact = done > 0 && (active > 0 || waiting > 0 || first is JobState.失败 or JobState.中断);
        int leading = active > 0 ? active : waiting > 0 ? waiting : first == JobState.失败 ? failed : first == JobState.中断 ? paused : done;
        int extra = (leading > 9 ? 1 : 0) + (compact && done > 9 ? 1 : 0);
        bool hundreds = Math.Max(leading, done) >= 100;
        (double type, double glyph, double dots) = hundreds ? compact ? (9d, 8d, 2.3) : (11d, 13d, 3.6)
            : !compact ? (13d, 15d, 4.4) : extra == 0 ? (12d, 12d, 3.25) : extra == 1 ? (11.5, 11d, 3.1) : (10.5, 9.5, 2.65);
        double mid = above ? 28 : 20.5;
        var ivory = new LinearGradientBrush(Colors.White, Color.FromRgb(255, 248, 237), 90);
        void Place(UIElement child, double x, double y, double w, double h, Brush fill, Brush? outline = null, double stroke = 1.1)
        {
            var badge = Round(child, fill, h / 2);
            badge.Width = w;
            badge.Height = h;
            badge.BorderBrush = outline;
            badge.BorderThickness = new(outline == null ? 0 : stroke);
            Canvas.SetLeft(badge, x - w / 2);
            Canvas.SetTop(badge, y - h / 2);
            bubble.Children.Add(badge);
        }
        Place(new Border(), left ? 17 : 47, mid + (above ? -24 : 24), 4, 4, ivory, ink);
        Place(new Border(), left ? 22 : 42, mid + (above ? -18 : 18), 7, 7, ivory, ink);
        var main = Row();
        main.HorizontalAlignment = HorizontalAlignment.Center;
        var live = Brush("#C03258");
        var finish = Brush("#16725E");
        // WorkThought uses a fixed ivory ground even in dark mode. Keep its
        // counters dark, independently of the adaptive Jobs page foreground.
        var waitInk = Tone("#AD5908", "#A9540A");
        var color = active > 0 ? live : waiting > 0 ? waitInk : first == JobState.失败 ? Tone("#C82F4D", "#A92143") :
            first == JobState.中断 ? Brush("#604964") : finish;
        var accent = Brush(color == waitInk ? "#FFEDBA" : color == finish ? "#D9FFF0" : "#FFE0E6");
        bubble.MouseEnter += (_, _) => ivory.GradientStops[1].Color = accent.Color;
        bubble.MouseLeave += (_, _) => ivory.GradientStops[1].Color = Color.FromRgb(255, 248, 237);
        void Add(FrameworkElement symbol, int count, Brush color)
        {
            if (main.Children.Count != 0) main.Children.Add(Gap(extra == 0 ? 5 : 3));
            main.Children.Add(symbol);
            main.Children.Add(Gap(compact ? (extra == 2 ? 1 : 1.5) : 4));
            main.Children.Add(Label(count.ToString(), type, color, true));
        }
        if (active > 0) Add(ThinkingDots(compact, dots), active, color);
        else if (waiting > 0) Add(Label("!", glyph, color, true), waiting, color);
        else if (first == JobState.失败) Add(Mark("xmark", glyph, color), failed, color);
        else if (first == JobState.中断) Add(Mark("pause", glyph, color), paused, color);
        if (done > 0)
        {
            var stamp = Round(Mark("check", glyph * .82, finish), Brush("#C8F1DD"), 9);
            stamp.Width = stamp.Height = glyph;
            Add(stamp, done, finish);
        }
        Place(new Viewbox { StretchDirection = StretchDirection.DownOnly, Child = main, Margin = new(5, 0, 5, 0) },
            32, mid, compact ? 59 : 51, 29, ivory, ink, 1.2);
        if (active > 0 && waiting > 0)
        {
            double w = waiting < 10 ? 18 : waiting < 100 ? 24 : 29;
            var tag = Label((questions > 0 ? "?" : "!") + (waiting > 99 ? "99+" : waiting.ToString()), 9, Brushes.White, true);
            tag.HorizontalAlignment = HorizontalAlignment.Center;
            Place(tag, left ? 62 - w / 2 : 2 + w / 2, mid - 13.1, w, 13, Brush("#C35C07"), Brushes.White);
        }
        else Place(Mark("spark", 11, color), left ? 53 : 11, mid - (compact ? 11.8 : 11), 13, 13, Brushes.White);
        var menu = Menu();
        Option(menu, prefs.Collapsed ? "展开工作浮窗" : "收进气泡", ToggleFloat);
        Option(menu, "打开项目动态", () => Hub.Go("项目动态"));
        Option(menu, "关闭弹幕浮窗", () => Floating(false));
        bubble.ContextMenu = menu;
        bubble.ToolTip = $"运行中 {active} · 待操作 {waiting} · 已结束 {done + failed + paused}\n点击展开或收起工作浮窗";
        return bubble;
    }
}
