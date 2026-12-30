using System.Windows.Input;
using System.Windows.Media.Imaging;
using static Darling.Ui;
using static Darling.JobState;

namespace Darling;

internal static partial class Connect
{
    static Window? floatWindow;
    static bool positioned;
    static Job[] displayed = [];
    static bool displayedNames;
    static string? displayedBadge;
    static readonly List<Action> floatClocks = [];
    static readonly FontFamily rounded = new("Segoe UI Variable Display, Segoe UI, Microsoft YaHei UI");
    static TextBlock Strong(string text, double size, Brush color)
    {
        var label = Label(text, size, color, true);
        label.FontFamily = rounded;
        label.FontWeight = FontWeights.Bold;
        return label;
    }

    static FrameworkElement Headline(Job[] jobs)
    {
        var ivory = Brush("#FFF3EB");
        int active = jobs.Count(j => j.Active), waiting = jobs.Sum(j => j.Waiting);
        int ended = jobs.Count(j => j.Finished), done = jobs.Count(j => j.State == 本轮结束);
        var counts = new List<string>();
        if (active > 0) counts.Add(active + " 运行");
        if (waiting > 0) counts.Add(waiting + " 待操作");
        if (ended > 0) counts.Add(ended + (ended == done ? " 结束" : " 已停"));
        string summary = string.Join(" · ", counts);
        var tag = Strong(summary, 11.5, Brush("#C6F5E4"));
        tag.Measure(new(double.PositiveInfinity, 22));
        if (tag.DesiredSize.Width > 112) tag.Text = jobs.Length + " 项";
        var count = Round(tag, Brush("#3F534F"), 14, 8, 3);
        count.ToolTip = summary;
        var two = Strong("02", 17.2, Brush("#FFB8BF"));
        two.FontWeight = FontWeights.Black;
        two.FontFamily = new FontFamily("Segoe UI Black, Segoe UI");
        var work = Strong("の仕事", 16, ivory);
        work.FontWeight = FontWeights.Black;
        var avatar = Avatar(34, true);
        avatar.Cursor = Cursors.Hand;
        avatar.ToolTip = "打开「我的 02」 · 拖动可移动浮窗";
        var label = Edge(Row(two, work, Gap(7), count), Row(avatar, Gap(6)), Dock.Left);
        label.Background = Brushes.Transparent;
        label.Cursor = Cursors.SizeAll;
        Point? press = null;
        bool goHome = false;
        label.MouseLeftButtonDown += (_, e) =>
        {
            press = e.GetPosition(label);
            goHome = avatar.IsMouseOver;
            label.CaptureMouse();
        };
        label.MouseMove += (_, e) =>
        {
            if (press is not Point origin || floatWindow == null || (e.GetPosition(label) - origin).Length < 4) return;
            press = null;
            label.ReleaseMouseCapture();
            if (e.LeftButton != MouseButtonState.Pressed) return;
            positioned = true;
            floatWindow.DragMove();
        };
        label.MouseLeftButtonUp += (_, _) =>
        {
            bool home = goHome && press != null;
            press = null;
            label.ReleaseMouseCapture();
            if (home) Hub.Go("我的 02");
        };
        var menu = Menu();
        Option(menu, "打开项目动态", () => Hub.Go("项目动态"));
        Option(menu, CanName ? "隐藏对话和项目名称" : "显示对话和项目名称", () => Names(!prefs.Names));
        Option(menu, "移回桌宠旁", () => { positioned = false; FollowPet(); });
        menu.Items.Add(new Separator());
        Option(menu, "关闭弹幕浮窗", () => Floating(false));
        var fold = Plain(Mark("fold", 12, ivory), "收进气泡", ToggleFloat);
        var more = Plain(Mark("dots", 16, ivory), "弹幕设置");
        more.Click += (_, _) => Pop(menu, more);
        fold.Width = 22; more.Width = 25;
        fold.Height = more.Height = 30;
        var content = Edge(label, Row(fold, Gap(5), more));
        content.Margin = new(7, 0, 11, 0);
        var stripes = new Canvas { Clip = new RectangleGeometry(new Rect(0, 0, 308, 46), 23, 23), IsHitTestVisible = false };
        for (int i = -42; i <= 372; i += 28)
            stripes.Children.Add(new System.Windows.Shapes.Line
            {
                X1 = i,
                Y1 = 0,
                X2 = i - 37,
                Y2 = 46,
                Stroke = Brush("#0AFFFFFF"),
                StrokeThickness = 9
            });
        var gradient = new LinearGradientBrush { StartPoint = new(0, .5), EndPoint = new(1, .5) };
        gradient.GradientStops.Add(new(Brush("#5D3043").Color, 0));
        gradient.GradientStops.Add(new(Brush("#382535").Color, .5));
        gradient.GradientStops.Add(new(Brush("#352332").Color, 1));
        return new Grid
        {
            Height = 46,
            Children = {
            new Border { CornerRadius = new(23), Background = gradient },
            stripes, content, new Border { CornerRadius = new(23), BorderThickness = new(.85), BorderBrush = Brush("#DCFFD8BA"), IsHitTestVisible = false }
        }
        };
    }

    static FrameworkElement FloatCard(Job job, bool featured, List<Action> clocks)
    {
        // JobFloat.swift uses fixed swatches for the illustrated cards and
        // ribbon in both appearances. The surrounding menus follow the theme.
        bool warm = job.Waiting > 0 || job.State == 本轮结束 && !featured;
        var ink = Brush(job.State == 失败 ? "#952344" : warm ? "#724209" : job.Finished ? "#902640" : "#185D55");
        var paper = Brush(warm ? "#FFF4D8" : job.Finished ? "#FFE8E7" : job.State == 思考中 ? "#FFFAF2" : "#E0F6EE");
        var tone = Brush(warm ? "#F2AC33" : job.Finished ? "#DB4459" : "#419F92");
        var title = Label(job.Label(CanName), 14, Brush("#36262C"), true);
        var arrow = Mark("arrow", 11, ink);
        arrow.Opacity = .68;
        var right = Row();
        if (job.Questions > 0) { right.Children.Add(Questions(job.Questions)); right.Children.Add(Gap(6)); }
        right.Children.Add(arrow);
        var top = Edge(title, right);
        var source = Round(Strong(job.Source, 11, ink), Tint(tone, .15), 9, 6, 1.5);
        FrameworkElement state;
        if (job.State == 本轮结束)
        {
            state = Round(Mark("check", 7.6, paper), ink, 6);
            state.Width = state.Height = 11;
        }
        else state = job.Finished ? Mark(JobSymbol(job, true), 11, ink) : Label(job.State.ToString(), 11, ink, true);
        var elapsed = Strong("", 12, ink);
        elapsed.ToolTip = job.Estimated ? "未确认本轮开始时间，从桌宠发现运行时开始计时。" : "本轮耗时";
        var project = Label(Project(job) is { Length: > 0 } name ? "  ·  " + name : "", 11, ink);
        project.FontWeight = FontWeights.SemiBold;
        var summary = Label("", 11, ink, true);
        var details = Edge(Edge(project, Row(source, Gap(6), state, Gap(6), elapsed), Dock.Left), summary);
        var labels = Col(top, Gap(0, 3), details);
        labels.VerticalAlignment = VerticalAlignment.Center;
        FrameworkElement inner = labels;
        if (!job.Finished)
        {
            var icon = Round(Mark(JobSymbol(job, true), 17, ink), Tint(tone, .17), 12);
            icon.Width = icon.Height = 35;
            inner = Edge(labels, Row(icon, Gap(10)), Dock.Left);
        }
        var content = new Border { Child = inner, Padding = new(12, 0, 14, 0), Height = 58 };
        var edge = new Border { BorderBrush = Tint(tone, .56), BorderThickness = new(.8), CornerRadius = new(15), IsHitTestVisible = false };
        var grid = new Grid();
        var banner = Strong("", 12, warm ? Brush("#573005") : Brushes.White);
        if (job.Finished)
        {
            var fg = banner.Foreground;
            var titleRow = Row(Mark("pin", 13, fg), Gap(6), Strong(job.State.ToString(), 13, fg));
            titleRow.HorizontalAlignment = HorizontalAlignment.Left;
            var stars = Row(Mark("spark", 6, fg), Gap(7), Mark("spark", 10, fg), Gap(7), Mark("spark", 6, fg));
            stars.Opacity = .72;
            stars.HorizontalAlignment = HorizontalAlignment.Center;
            var remaining = Round(banner, Brush(warm ? "#12000000" : "#21000000"), 10, 7, 2);
            remaining.HorizontalAlignment = HorizontalAlignment.Right;
            var ribbon = new Border
            {
                Height = 28,
                Padding = new(12, 0, 12, 0),
                CornerRadius = new(15, 15, 0, 0),
                Child = new Grid { Children = { titleRow, stars, remaining } },
                Background = new LinearGradientBrush(Brush(warm ? "#FFDF7C" : "#DF425B").Color, Brush(warm ? "#FFCA51" : "#B42345").Color, 0)
            };
            grid.Children.Add(Round(Col(ribbon, content), paper, 15));
        }
        else
        {
            grid.Children.Add(new System.Windows.Shapes.Path
            {
                Data = Geometry.Parse("M296 40 Q296 52 301 56 Q293 58 282 54 Z"),
                Fill = paper,
                IsHitTestVisible = false
            });
            grid.Children.Add(Round(content, paper, 15));
        }
        grid.Children.Add(edge);
        void Update()
        {
            var now = DateTime.UtcNow;
            elapsed.Text = job.Elapsed(now);
            if (!job.Finished) return;
            int age = (int)Math.Clamp((now - (job.End ?? job.Updated)).TotalSeconds, 0, int.MaxValue);
            summary.Text = age < 60 ? "刚刚" : age < 3600 ? age / 60 + " 分前" : age / 3600 + " 小时前";
            var left = TimeSpan.FromSeconds(Math.Max(0, 60 * prefs.Retain - age));
            banner.Text = "置顶  " + left.ToString(@"mm\:ss");
        }
        Update();
        clocks.Add(Update);
        var card = Plain(grid, JobHelp(job), () => OpenJob(job.Id));
        card.Margin = new(5, 6, 5, 0);
        card.MouseEnter += (_, _) => { edge.BorderBrush = tone; edge.BorderThickness = new(1.5); arrow.Opacity = 1; };
        card.MouseLeave += (_, _) => { edge.BorderBrush = Tint(tone, .56); edge.BorderThickness = new(.8); arrow.Opacity = .68; };
        OpenActions(card, job, true);
        return card;
    }
    static FrameworkElement FloatContent(Job[] all, int limit, List<Action> clocks)
    {
        var latest = all.Take(limit).ToArray();
        var body = Col(Headline(all));
        var first = latest.FirstOrDefault(j => j.State == 本轮结束);
        foreach (var job in latest) body.Children.Add(FloatCard(job, job == first, clocks));
        if (all.Length > latest.Length)
        {
            var open = Plain(Round(Label($"查看全部 {all.Length} 项", 11, Brushes.White, true), Brush("#423042"), 11, 14, 4),
                "打开项目动态", () => Hub.Go("项目动态"));
            open.HorizontalAlignment = HorizontalAlignment.Center;
            open.Margin = new(0, 6, 0, 0);
            body.Children.Add(open);
        }
        body.Width = 308;
        body.Effect = Shade(.16, 3.5, 1);
        return new Border { Padding = new(4), Child = body };
    }
    // Only this detached snapshot travels. WS_EX_TRANSPARENT keeps the area
    // between the thought and live cards clickable throughout the transition.
    static Window? flying;
    static readonly PanelAnimator fold = new(.305, .265, DrawFold, FinishFold);
    static Rect foldArea, foldStack, foldBubble;
    static bool testingFloat;
    static readonly FoldSurface film = new();
    sealed class FoldSurface : FrameworkElement
    {
        public BitmapSource? Source;
        public Rect Box;
        public double Alpha;
        public event Action? Painted;
        protected override void OnRender(DrawingContext dc)
        {
            if (Source == null) return;
            dc.PushOpacity(Alpha);
            dc.DrawImage(Source, Box);
            dc.Pop();
            Painted?.Invoke();
        }
    }
    static (Rect Bounds, double Opacity) FoldFrame(Rect stack, Rect bubble, double fraction)
    {
        double t = Math.Clamp(fraction, 0, 1);
        double u = t * t * (3 - 2 * t);
        double scale = Math.Min(bubble.Width * .68 / stack.Width, bubble.Height * .54 / stack.Height);
        scale += (1 - scale) * u;
        double width = Math.Max(1, scale * stack.Width), height = Math.Max(1, scale * stack.Height);
        double x = (bubble.Left + bubble.Width / 2) * (1 - u) + (stack.Left + stack.Width / 2) * u - width / 2;
        double y = (bubble.Top + bubble.Height / 2) * (1 - u) + (stack.Top + stack.Height / 2) * u
            - Math.Sin(Math.PI * u) * 10 - height / 2;
        double alpha = Math.Min(1, u / .6);
        return (new(x, y, width, height), alpha * alpha * (3 - 2 * alpha));
    }
    static void DrawFold(double progress)
    {
        var (box, opacity) = FoldFrame(foldStack, foldBubble, progress);
        box.Offset(-foldArea.X, -foldArea.Y);
        film.Box = box;
        film.Alpha = opacity;
        film.InvalidateVisual();
    }
    static void RetireFilm()
    {
        flying?.Hide();
        film.Source = null;
        FlushFoldPreference();
        if (stopped) { flying?.Close(); flying = null; }
    }
    static void EndFold()
    {
        fold.Cancel();
        preparedFrame = null;
        RetireFilm();
    }
    static void FinishFold(bool open)
    {
        if (open)
        {
            // Reveal the native interactive cards before retiring their last
            // painted frame. A second click can reverse during this handoff.
            ShowFloat();
            Application.Current.Dispatcher.BeginInvoke(System.Windows.Threading.DispatcherPriority.Loaded, () =>
            {
                if (!fold.Running) RetireFilm();
            });
        }
        else RetireFilm();
    }
    static Window FilmWindow()
    {
        if (flying == null)
        {
            flying = new Window
            {
                Title = "02の仕事",
                ShowInTaskbar = false,
                WindowStyle = WindowStyle.None,
                ResizeMode = ResizeMode.NoResize,
                AllowsTransparency = true,
                Background = Brushes.Transparent,
                ShowActivated = false,
                Topmost = true,
                Content = film,
                IsHitTestVisible = false
            };
            flying.SourceInitialized += (sender, _) => Hub.PassMouse((Window)sender!, true);
            RenderOptions.SetBitmapScalingMode(film, BitmapScalingMode.Linear);
        }
        return flying;
    }
    static bool preparingCards;
    static BitmapSource? preparedFrame;
    static long preparedAt;
    static BitmapSource CaptureCards(FrameworkElement body)
    {
        body.UpdateLayout();
        double scale = Hub.DisplayScale(positioned ? CardArea() : Hub.PetBounds);
        var dpi = new DpiScale(scale, scale);
        var snapshot = new RenderTargetBitmap((int)Math.Ceiling(body.ActualWidth * dpi.DpiScaleX),
            (int)Math.Ceiling(body.ActualHeight * dpi.DpiScaleY), dpi.PixelsPerInchX, dpi.PixelsPerInchY, PixelFormats.Pbgra32);
        snapshot.Render(body);
        snapshot.Freeze();
        return snapshot;
    }
    static bool SameCards() => CanName == displayedNames && displayedBadge == Badge && displayed.SequenceEqual(cards.Take(CardLimit()));
    // The first click must not pay for font discovery, layout and creation of
    // two layered windows. Prepare them once at idle when the bubble appears.
    static void WarmFold()
    {
        if (preparingCards || floatWindow?.Content != null || !SystemParameters.ClientAreaAnimation) return;
        preparingCards = true;
        Application.Current.Dispatcher.BeginInvoke(System.Windows.Threading.DispatcherPriority.ContextIdle, () =>
        {
            try
            {
                if (!prefs.Collapsed || fold.Running || hidden || stopped || Hub.Presenting || !Hub.PetVisible ||
                    !prefs.Float || cards.Length == 0 || !SystemParameters.ClientAreaAnimation) return;
                ShowFloat(true);
                if (floatWindow is { Content: FrameworkElement content })
                {
                    new System.Windows.Interop.WindowInteropHelper(FilmWindow()).EnsureHandle();
                    preparedFrame = CaptureCards(content);
                    preparedAt = Environment.TickCount64;
                }
            }
            catch (Exception e) when (e is InvalidOperationException or ArgumentException or System.Runtime.InteropServices.COMException)
            {
                EndFold();
            }
            finally
            {
                preparingCards = false;
            }
        });
    }
    static bool TryFold()
    {
        if (Hub.Testing && !testingFloat || stopped || !SystemParameters.ClientAreaAnimation || !Hub.PetVisible ||
            hidden || Hub.Presenting || !prefs.Float || cards.Length == 0 || Hub.Fullscreen()) return false;
        if (fold.Running)
        {
            fold.Start(!prefs.Collapsed, fold.Position);
            return true;
        }
        try
        {
            // A saved collapsed preference may have no live card window yet.
            // Lay out its content without showing a native window, including
            // after the pet moved or new jobs arrived while collapsed.
            // A fresh idle capture may be used exactly once. Clocks change
            // every second, and any row or privacy change invalidates the capture.
            var cached = !prefs.Collapsed && preparedFrame != null && Environment.TickCount64 - preparedAt < 950 &&
                SameCards() && floatWindow?.Content != null ? preparedFrame : null;
            preparedFrame = null;
            if (!prefs.Collapsed)
            {
                if (cached != null) FollowPet();
                else ShowFloat(true);
            }
            if (floatWindow is not { Content: FrameworkElement body } live || prefs.Collapsed && !live.IsVisible ||
                !double.IsFinite(live.Left + live.Top) || body.ActualHeight < 1 || body.ActualWidth < 1) return false;
            var snapshot = cached ?? CaptureCards(body);
            foldStack = new Rect(live.Left, live.Top, body.ActualWidth, body.ActualHeight);
            foldBubble = ThoughtBounds();
            foldArea = Rect.Union(foldStack, foldBubble);
            foldArea.Inflate(2, 12);
            var preview = FilmWindow();
            // A single fixed-size native surface for the whole curve. Never
            // resize or reposition a layered HWND for each animation sample.
            preview.Left = foldArea.Left; preview.Top = foldArea.Top;
            preview.Width = foldArea.Width; preview.Height = foldArea.Height;
            film.Source = snapshot;
            double start = prefs.Collapsed ? 1 : 0;
            DrawFold(start);
            preview.Show();
            Hub.FollowDesktop(preview);
            live.Hide();
            fold.Start(!prefs.Collapsed, start);
            return true;
        }
        catch (Exception e) when (e is InvalidOperationException or ArgumentException or System.Runtime.InteropServices.COMException)
        {
            EndFold();
            return false;
        }
    }
    static void ShowFloat(bool preparing = false)
    {
        bool unavailable = Hub.Testing && !testingFloat || stopped || hidden || Hub.Presenting || !prefs.Float || cards.Length == 0 || Hub.Fullscreen();
        if (unavailable || CanName != displayedNames || !Hub.PetVisible) EndFold();
        if (preparedFrame != null && (unavailable || !prefs.Collapsed || Environment.TickCount64 - preparedAt >= 950 || !SameCards()))
            preparedFrame = null;
        if (fold.Running)
        {
            // Timestamps from the live index change throughout a turn. Even
            // the order can change. Keep one continuous moving surface until
            // handoff, where ShowFloat reads the newest ordering and status.
            // Never keep a removed or renamed row, or a previous turn, on it.
            if (displayed.All(row => cards.Any(latest => latest.Id == row.Id &&
                latest.Turn == row.Turn && latest.Project == row.Project &&
                latest.Title == row.Title && latest.IncompleteName == row.IncompleteName))) return;
            EndFold();
        }
        if (unavailable || prefs.Collapsed && !preparing)
        {
            floatWindow?.Hide();
            if (cards.Length == 0 || CanName != displayedNames || displayed.Any(j => !sources[j.Agy ? 1 : 0].Enabled))
            {
                displayed = [];
                floatClocks.Clear();
                if (floatWindow != null) floatWindow.Content = null;
            }
            if (!unavailable && Hub.PetVisible) WarmFold();
            return;
        }
        if (floatWindow == null)
        {
            var window = floatWindow = new Window
            {
                Title = "02の仕事",
                ShowInTaskbar = false,
                Width = 316,
                WindowStyle = WindowStyle.None,
                ResizeMode = ResizeMode.NoResize,
                AllowsTransparency = true,
                Background = Brushes.Transparent,
                ShowActivated = false,
                Topmost = true,
                SizeToContent = SizeToContent.Height
            };
            window.Closing += (_, e) =>
            {
                if (!stopped && !Application.Current.Dispatcher.HasShutdownStarted) { e.Cancel = true; ToggleFloat(); }
            };
            window.Closed += (_, _) => floatWindow = null;
        }
        int limit = CardLimit();
        var latest = cards.Take(limit).ToArray();
        // The independently draggable work panel floats even when the pet
        // and its thought bubble are set to the normal window level.
        floatWindow.Topmost = true;
        if (floatWindow.Content == null || !displayed.SequenceEqual(latest) || CanName != displayedNames || displayedBadge != Badge)
        {
            displayed = latest;
            displayedBadge = Badge;
            displayedNames = CanName;
            floatClocks.Clear();
            floatWindow.Content = FloatContent(cards, limit, floatClocks);
            floatWindow.UpdateLayout();
        }
        else foreach (var draw in floatClocks) draw();
        if (!floatWindow.IsVisible)
        {
            if (preparing)
            {
                var card = (FrameworkElement)floatWindow.Content;
                var area = CardArea();
                double width = Math.Min(area.Width, floatWindow.Width);
                card.Measure(new Size(width, area.Height));
                card.Arrange(new Rect(0, 0, width, Math.Min(area.Height, card.DesiredSize.Height)));
                card.UpdateLayout();
                FollowPet();
                return;
            }
            FollowPet();
            floatWindow.Show();
            floatWindow.UpdateLayout();
        }
        FollowPet();
    }
    // Hidden and visible cards must agree on the monitor. When a user moved
    // the window independently, it can be on a different screen from the pet.
    static double CardHeight(Window w) => !w.IsVisible && w.Content is FrameworkElement { ActualHeight: > 0 } content
        ? content.ActualHeight : w.ActualHeight;
    static Rect CardArea() => positioned && floatWindow is Window w && double.IsFinite(w.Left + w.Top)
        ? Hub.WorkArea(new Rect(w.Left, w.Top, w.Width, CardHeight(w))) : Hub.WorkArea(Hub.PetBounds);
    static int CardLimit() => Math.Clamp((int)((CardArea().Height - 52) / 112), 1, 4);
    public static void FollowPet()
    {
        if (floatWindow is not Window window || hidden) return;
        if (fold.Running && foldBubble != ThoughtBounds())
        {
            EndFold();
            ShowFloat();
            return;
        }
        if (prefs.Collapsed && !preparingCards) return;
        Rect pet = Hub.PetBounds;
        Rect area = CardArea();
        window.MaxHeight = area.Height; window.MaxWidth = area.Width;
        var height = CardHeight(window);
        double left = pet.Left - area.Left, right = area.Right - pet.Right;
        double x = positioned ? window.Left : right >= window.Width + 8 || right > left ? pet.Right + 8 : pet.Left - window.Width - 8;
        double y = positioned ? window.Top : pet.Top;
        if (!positioned && !Hub.PetVisible)
        {
            x = area.Right - window.Width - 24;
            y = area.Top + 32;
        }
        else if (!positioned && Math.Max(left, right) < window.Width + 8)
        {
            if (pet.Top - area.Top >= height + 8) y = pet.Top - height - 8;
            else if (area.Bottom - pet.Bottom >= height + 8) y = pet.Bottom + 8;
        }
        if (!positioned && Hub.PetVisible)
        {
            var dot = ThoughtLayout(false).Box;
            var box = new Rect(x, Math.Clamp(y, area.Top, Math.Max(area.Top, area.Bottom - height)), window.Width, height);
            if (dot.IntersectsWith(box))
            {
                if (box.Bottom <= pet.Top) y = dot.Top - box.Height - 4;
                else if (box.Top >= pet.Bottom) y = dot.Bottom + 4;
                else if (box.Left + box.Width / 2 >= pet.Left + pet.Width / 2) x = dot.Right + 4;
                else x = dot.Left - box.Width - 4;
            }
        }
        window.Left = Math.Clamp(x, area.Left, Math.Max(area.Left, area.Right - window.Width));
        window.Top = Math.Clamp(y, area.Top, Math.Max(area.Top, area.Bottom - height));
        if (window.IsVisible) Hub.FollowDesktop(window, false);
    }
}
