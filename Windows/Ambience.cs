using Microsoft.Win32;
using System.Text;
using static System.Math;
using static Darling.Ui;

namespace Darling;

// A direct port of AmbientDSP.swift. Two independently seeded noise channels,
// a one-second equal-power overlap at each loop and gentle stereo crossfeed.
internal static class Ambience
{
    public static readonly string[] Names = ["白噪音", "粉红噪音", "棕色噪音", "细雨", "流星海岸", "初遇森林", "鸟笼树影", "樱花微风", "星际舷窗", "壁炉", "咖啡厅", "绘本之夜"];
    const int rate = 24000;
    static float[] Channel(int scene, int frames, ulong seed, System.Threading.CancellationToken token)
    {
        var samples = new float[frames];
        double Next()
        {
            seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17;
            return (seed >> 32) / 2147483648d - 1;
        }
        double p0 = 0, p1 = 0, p2 = 0, brown = 0, low = 0, soft = 0, tide = 0, drift = 0, pulse = 0, phase = 0, start = -2, frequency = 0, eventTime = .8;
        for (int i = 0; i < frames; i++)
        {
            if ((i & 8191) == 0) token.ThrowIfCancellationRequested();
            double t = i / (double)rate, white = Next();
            p0 = .99765 * p0 + white * .099046; p1 = .963 * p1 + white * .2965164; p2 = .57 * p2 + white * 1.0526913;
            double pink = (p0 + p1 + p2 + white * .1848) * .27;
            brown = .995 * brown + white * .061; low += .067 * (white - low); soft += .009 * (pink - soft);
            if (i % 48 == 0)
            {
                tide = .52 + .32 * Sin(.73 * t + Sin(.52 * t)) + .16 * Sin(1.44 * t);
                drift = .55 + .32 * Sin(.58 * t) + .13 * Sin(2.9 * t);
            }
            double signal;
            switch (scene)
            {
                case 0: signal = .135 * white; break;
                case 1: signal = .14 * pink; break;
                case 2: signal = .24 * brown; break;
                case 4: signal = (.15 + tide * tide * .34) * brown + (pink - soft) * (.02 + tide * tide * .16); break;
                case 3:
                case 11:
                    {
                        if (white > .9994) { pulse = .05 + Abs(Next()) * .055; frequency = 1050 + Next() * 630; }
                        phase += 2 * PI * frequency / rate; pulse *= .992;
                        signal = white * .046 + pink * .065 + low * .13 + pulse * Sin(phase);
                        if (scene == 11)
                        {
                            if (t >= eventTime) { start = t; eventTime += 7 + 3 * Next(); }
                            double u = (t - start) * 1.7;
                            signal = signal * .59 + (u < 1 ? Sin(PI * u) * (.65 + .25 * Cos(16 * u)) : 0) * (white * .14 + pink * .18);
                        }
                        break;
                    }
                case 5:
                case 6:
                    {
                        if (t >= eventTime) { start = t; eventTime += 5.5 + Next() * 3.3; frequency = 1950 + Next() * 590; }
                        bool forest = scene == 5;
                        signal = (forest ? .31 : .19) * low + pink * (.025 + .048 * drift) + (forest ? .09 : .18) * drift * brown;
                        if (t - start < .56)
                        {
                            double part = (t - start) % .28 / .28, hz = frequency * (1 + .2 * Sin(PI * part) + .12 * part + .04 * Sin(48 * part));
                            phase += 2 * PI * hz / rate;
                            signal += .041 * Sin(phase) * Pow(Sin(PI * part), 2);
                        }
                        break;
                    }
                case 7: signal = (soft * .63 + low * .22) * (.32 + .68 * drift); break;
                case 8: signal = brown * .145 + (Sin(2 * PI * 74 * t) + .45 * Sin(2 * PI * 111 * t + drift)) * (.036 + .015 * drift) + low * .055; break;
                case 9:
                    if (white > .99977) pulse = .12 + .20 * Abs(Next());
                    pulse *= .989; signal = brown * (.13 + drift * .11) + low * .15 + white * pulse; break;
                case 10:
                    {
                        if (t >= eventTime) { start = t; eventTime += 3.8 + Next() * 2; frequency = 1240 + Next() * 680; }
                        signal = low * .32 + brown * .095 + white * .045 * tide;
                        var u = t - start;
                        if (u < .53) { double ph = 2 * PI * frequency * u; signal += .05 * Exp(-15 * u) * (Sin(ph) + .45 * Sin(1.55 * ph)); }
                        break;
                    }
                default: throw new InvalidDataException();
            }
            samples[i] = (float)signal;
        }
        return samples;
    }
    public static byte[] Wave(int scene, int seconds = 36, System.Threading.CancellationToken token = default)
    {
        int count = Clamp(seconds, 2, 90) * rate;
        var left = Channel(scene, count + rate, 0x12341AFF412, token); var right = Channel(scene, count + rate, 0x9DD3252C634, token);
        using var bytes = new MemoryStream(44 + count * 4);
        using var output = new BinaryWriter(bytes);
        output.Write("RIFF"u8); output.Write(count * 4 + 36); output.Write("WAVEfmt "u8); output.Write(16);
        output.Write((short)1); output.Write((short)2); output.Write(rate); output.Write(rate * 4);
        output.Write((short)4); output.Write((short)16); output.Write("data"u8); output.Write(count * 4);
        for (int i = 0; i < count; i++)
        {
            double l = left[i], r = right[i];
            if (i < rate)
            {
                var x = i * PI / (2 * rate);
                l = left[count + i] * Cos(x) + l * Sin(x); r = right[count + i] * Cos(x) + r * Sin(x);
            }
            output.Write((short)Clamp((l * .8 + r * .2) * 32767, -32768, 32767));
            output.Write((short)Clamp((r * .8 + l * .2) * 32767, -32768, 32767));
        }
        return bytes.ToArray();
    }
}

internal static class Sound
{
    sealed class Settings
    {
        public int Scene { get; set; } = 3;
        public double Noise { get; set; } = .30;
        public double Music { get; set; } = .24;
        public List<string> Tracks { get; set; } = new();
        public int Track { get; set; }
        public bool One { get; set; }
        public int Sleep { get; set; }
        public int Minutes { get; set; } = 25;
        public bool Fade { get; set; }
        public DateTime? Until { get; set; }
        public int? Paused { get; set; }
    }
    static Settings s = new();
    static readonly int[] times = [0, 10, 15, 30, 45, 60, 90, 120];
    static MediaPlayer? noise, music;
    static System.Threading.CancellationTokenSource? preparing;
    static Window? mixer, timer;
    static TextBlock? remaining, sleep;
    static bool blocked, complete;
    static DateTime? stopAt;
    static double gain = 1;
    static string? generated;
    static string issue = "";
    static bool deviceWatch;
    static void WatchOutput()
    {
        if (deviceWatch || Hub.Testing) return;
        try
        {
            global::Windows.Media.Devices.MediaDevice.DefaultAudioRenderDeviceChanged += (_, _) =>
            {
                Hub.Main.Dispatcher.BeginInvoke(() =>
                {
                    if (Playing) { issue = "输出设备已切换，声音已停止。"; Stop(); }
                });
            };
            deviceWatch = true;
        }
        catch (Exception ex) when (ex is System.Runtime.InteropServices.COMException or UnauthorizedAccessException or NotSupportedException)
        {
            issue = "当前系统无法监听音频设备切换。";
        }
    }
    const string file = "ambience.json";
    public static bool Playing => noise != null || music != null || preparing != null;
    public static bool Focusing => s.Until.HasValue;
    public static string Label => complete ? "已完成" : s.Paused != null || Focusing ? Clock(Seconds) : "专注";
    static int Seconds => complete ? 0 : s.Until != null
        ? (int)Ceiling(Clamp((s.Until.Value - DateTime.UtcNow).TotalSeconds, 0, s.Minutes * 60))
        : s.Paused ?? s.Minutes * 60;
    static string Clock(int seconds) => TimeSpan.FromSeconds(Max(0, seconds)).ToString(seconds >= 3600 ? @"h\:mm\:ss" : @"mm\:ss");
    public static void Restore()
    {
        try
        {
            var x = Hub.Load(file, new Settings());
            if (x.Scene < 0 || x.Scene >= Ambience.Names.Length || x.Tracks == null || x.Track < 0 || x.Track >= Max(1, x.Tracks.Count)
               || x.Tracks.Any(p => !Path.IsPathFullyQualified(p) || p.StartsWith(@"\\"))
               || !times.Contains(x.Sleep) || x.Minutes is < 1 or > 240 || x.Paused is <= 0 || x.Paused > x.Minutes * 60
               || x.Paused != null && x.Until != null || x.Noise is < 0 or > 1 || x.Music is < 0 or > 1) throw new InvalidDataException();
            s = x; if (s.Until <= DateTime.UtcNow) { s.Until = null; Save(); }
        }
        catch { blocked = true; issue = "无法读取原声音设置，本次设置仅临时生效。"; }
    }
    static void Save()
    {
        if (blocked) return;
        try { Hub.Save(file, s); }
        catch (IOException) { issue = "无法保存声音与专注设置。"; }
        catch (UnauthorizedAccessException) { issue = "声音设置目录不可写。"; }
    }
    static void Volume()
    {
        if (noise != null) noise.Volume = s.Noise * gain;
        if (music != null) music.Volume = s.Music * gain;
    }
    static void SleepFromNow(bool reset = false)
    {
        if (reset || stopAt == null)
        {
            gain = 1;
            stopAt = Playing && s.Sleep > 0 ? DateTime.UtcNow.AddMinutes(s.Sleep) : null;
        }
        Volume();
    }
    static void Idle()
    {
        if (!Playing) { stopAt = null; gain = 1; }
    }
    static void StopNoise()
    {
        preparing?.Cancel(); preparing = null;
        noise?.Close(); noise = null;
        if (generated != null)
        {
            try { File.Delete(generated); } catch (IOException) { }
            generated = null;
        }
    }
    static void StopMusic() { music?.Close(); music = null; }
    public static void Stop() { StopNoise(); StopMusic(); stopAt = null; gain = 1; Refresh(); }
    static void PlayFile(MediaPlayer player, string path)
    {
        // In isolated checks the controls still own real players and volumes,
        // but never connect a file or start an audio stream.
        if (Hub.Testing) return;
        player.Open(new Uri(path)); player.Play();
    }
    static async void StartNoise()
    {
        WatchOutput(); StopNoise(); using var c = new System.Threading.CancellationTokenSource(); preparing = c; var scene = s.Scene;
        Refresh();
        try
        {
            byte[] bytes = Hub.Testing ? Ambience.Wave(scene, 2) : await Task.Run(() => Ambience.Wave(scene, 36, c.Token));
            if (c.IsCancellationRequested) return;
            generated = Path.Combine(Hub.Root, "noise-" + Guid.NewGuid().ToString("N") + ".wav");
            File.WriteAllBytes(generated, bytes);
            var p = noise = new MediaPlayer(); p.Volume = s.Noise;
            p.MediaEnded += (_, _) => { if (noise == p) { p.Position = TimeSpan.Zero; p.Play(); } };
            p.MediaFailed += (_, _) => { if (noise == p) { StopNoise(); issue = "无法播放环境声，请检查输出设备。"; Refresh(); } };
            PlayFile(p, generated); SleepFromNow();
        }
        catch (OperationCanceledException) { }
        catch (Exception) { StopNoise(); issue = "环境声准备失败，请检查本地数据目录和输出设备。"; }
        finally { if (preparing == c) preparing = null; Refresh(); }
    }
    static void Track(int index, bool play)
    {
        bool continuing = music != null; StopMusic();
        if (s.Tracks.Count == 0) return;
        s.Track = (index + s.Tracks.Count) % s.Tracks.Count; Save();
        if (play)
        {
            WatchOutput();
            if (!File.Exists(s.Tracks[s.Track])) { issue = "本地音频已移动或无法读取。"; Refresh(); return; }
            var p = music = new MediaPlayer(); p.Volume = s.Music * gain;
            p.MediaEnded += (_, _) => { if (music == p) Track(s.Track + (s.One ? 0 : 1), true); };
            p.MediaFailed += (_, _) => { if (music == p) { StopMusic(); issue = "无法播放，请检查文件或系统解码器。"; Refresh(); } };
            PlayFile(p, s.Tracks[s.Track]);
            if (!continuing) SleepFromNow();
        }
        Refresh();
    }
    static void Choose(bool append, bool folder = false)
    {
        List<string> paths;
        if (folder)
        {
            var pick = new OpenFolderDialog { Title = "选择本地音乐文件夹" };
            if (pick.ShowDialog() != true || pick.FolderName.StartsWith(@"\\")) return;
            var types = new HashSet<string>(StringComparer.OrdinalIgnoreCase) { ".mp3", ".wav", ".aac", ".m4a", ".flac", ".wma", ".aif", ".aiff" };
            paths = Directory.EnumerateFiles(pick.FolderName, "*", new EnumerationOptions { IgnoreInaccessible = true, AttributesToSkip = FileAttributes.ReparsePoint | FileAttributes.Hidden | FileAttributes.System })
                .Where(p => types.Contains(Path.GetExtension(p))).OrderBy(p => p).ToList();
        }
        else
        {
            var picker = new OpenFileDialog { Title = "选择本地音乐", Multiselect = true, Filter = "音频文件|*.mp3;*.wav;*.aac;*.m4a;*.flac;*.wma;*.aif;*.aiff" };
            if (picker.ShowDialog() != true) return;
            paths = picker.FileNames.Where(p => !p.StartsWith(@"\\") && File.Exists(p)).ToList();
        }
        if (paths.Count == 0) { Info("请选择保存在本地的音频文件。"); return; }
        if (!append) { StopMusic(); s.Track = 0; s.Tracks.Clear(); }
        s.Tracks = s.Tracks.Concat(paths).Distinct(StringComparer.OrdinalIgnoreCase).ToList(); Save(); Refresh();
    }
    static bool custom;
    static TextBox? customBox;
    static Border? focusProgress;
    static Window Tool(string title, bool focus)
    {
        var w = new Window
        {
            Title = title,
            Owner = Hub.Main,
            WindowStyle = WindowStyle.None,
            AllowsTransparency = true,
            Background = Brushes.Transparent,
            ResizeMode = ResizeMode.NoResize,
            ShowInTaskbar = false,
            SizeToContent = SizeToContent.WidthAndHeight,
            ShowActivated = !Hub.Testing,
            Opacity = Hub.Testing ? 0 : 1
        };
        void Reposition()
        {
            var anchor = Hub.SoundAnchor(focus);
            if (!anchor.IsLoaded || Hub.Testing) return;
            var p = anchor.PointToScreen(new Point(anchor.ActualWidth, anchor.ActualHeight / 2));
            var scale = VisualTreeHelper.GetDpi(anchor);
            var work = Hub.WorkArea(new Rect(Hub.Main.Left, Hub.Main.Top, Hub.Main.ActualWidth, Hub.Main.ActualHeight));
            w.Left = Clamp(p.X / scale.DpiScaleX + 4, work.Left, Max(work.Left, work.Right - w.ActualWidth));
            w.Top = Clamp(p.Y / scale.DpiScaleY - w.ActualHeight / 2, work.Top, Max(work.Top, work.Bottom - w.ActualHeight));
        }
        w.Loaded += (_, _) => Reposition(); w.SizeChanged += (_, _) => Reposition();
        w.Deactivated += (_, _) => { if (!Hub.Testing && !choosing && w.IsVisible) w.Close(); };
        w.PreviewKeyDown += (_, e) => { if (e.Key == System.Windows.Input.Key.Escape) w.Close(); };
        return w;
    }
    static bool choosing;
    static Border PopupBody(StackPanel content)
    {
        var shell = new Border
        {
            Padding = new Thickness(18),
            Width = 350,
            CornerRadius = new CornerRadius(17),
            Background = Paper,
            BorderThickness = new Thickness(1),
            BorderBrush = Tone("#25000000", "#31FFFFFF"),
            Margin = new Thickness(12),
            Effect = Shadow(16, 3, .24),
            MaxHeight = SystemParameters.WorkArea.Height - 30,
            Child = Scroll(content)
        };
        return shell;
    }
    static DockPanel Apart(UIElement first, UIElement last)
    {
        var row = new DockPanel();
        DockPanel.SetDock(last, Dock.Right); row.Children.Add(last); row.Children.Add(first); return row;
    }
    static Border Separator() => new() { Height = 1, Margin = new Thickness(0, 13, 0, 13), Background = Tone("#21000000", "#29FFFFFF") };
    static StackPanel SoundHeading(string key, string text)
    {
        var icon = Icon(key, 18, Red); icon.Margin = new Thickness(0, 0, 7, 0);
        return Row(icon, Text(text, 16, Ink, true));
    }
    public static void CloseTools() { mixer?.Close(); timer?.Close(); }
    internal static FrameworkElement? View(bool focus) => (focus ? timer : mixer)?.Content as FrameworkElement;
    public static void Open()
    {
        if (mixer != null) { mixer.Close(); return; }
        timer?.Close();
        mixer = Tool("声音", false); mixer.Closed += (_, _) => { mixer = null; sleep = null; }; Refresh(); mixer.Show();
    }
    static void Refresh()
    {
        Idle(); if (mixer == null) return;
        var stop = Link("全部停止", Stop); stop.IsEnabled = Playing;
        var body = Col(Apart(SoundHeading("headphones", "背景声音"), stop), Separator());
        FrameworkElement VolumeRow(double value, Action<double> apply)
        {
            var label = Text(value.ToString("0%"), 12, Muted); label.Width = 35; label.TextAlignment = TextAlignment.Right;
            var row = new DockPanel();
            DockPanel.SetDock(label, Dock.Right); row.Children.Add(label); row.Children.Add(Icon("speaker", 16, Muted));
            row.Children.Add(Scale(0, 1, value, .01, v => { apply(v); Volume(); Save(); label.Text = v.ToString("0%"); })); return row;
        }
        Button Playback(bool playing, string title, Action click)
        {
            var b = Symbol(playing ? "stop.fill" : "play.fill", title, click, 14, Brushes.White);
            b.Content = new Border { Background = AccentFill, CornerRadius = new CornerRadius(15), Width = 29, Height = 29, Child = Icon(playing ? "stop.fill" : "play.fill", 14, Brushes.White) };
            b.Margin = new Thickness(7, 0, 0, 0); return b;
        }
        var scene = Choice(Ambience.Names, s.Scene, i => { s.Scene = i; Save(); if (noise != null || preparing != null) StartNoise(); });
        scene.Margin = new Thickness(0, 6, 0, 6);
        body.Children.Add(Text("环境音", 13, Ink, true));
        body.Children.Add(Apart(scene, Playback(noise != null || preparing != null, "播放或停止环境音", () =>
        {
            if (noise != null || preparing != null) { StopNoise(); Refresh(); } else StartNoise();
        })));
        body.Children.Add(VolumeRow(s.Noise, v => s.Noise = v)); body.Children.Add(Separator());
        void Select(bool append, bool folder = false)
        {
            choosing = true;
            try { Choose(append, folder); } finally { choosing = false; mixer?.Activate(); }
        }
        int count = s.Tracks.Count;
        var more = Symbol("ellipsis", "管理播放列表", () => { }, 16, Muted); more.Margin = new Thickness(10, 0, 0, 0);
        var menu = new ContextMenu { PlacementTarget = more, Placement = System.Windows.Controls.Primitives.PlacementMode.Bottom };
        void Item(string label, Action click) { var item = new MenuItem { Header = label }; item.Click += (_, _) => click(); menu.Items.Add(item); }
        Item(count > 0 ? "替换播放列表…" : "选择本地音乐…", () => Select(false)); Item("选择文件夹…", () => Select(false, true)); Item("追加文件夹…", () => Select(true, true));
        if (count > 0) Item("清空播放列表", () => { StopMusic(); s.Tracks.Clear(); s.Track = 0; Save(); Refresh(); });
        more.Click += (_, _) => menu.IsOpen = true;
        body.Children.Add(Apart(Text("本地音乐", 13, Ink, true), Row(Link("＋ 添加", () => Select(true)), more)));
        if (count == 0)
        {
            var select = Link("", () => Select(false)); select.Content = Caption("folder", "选择本地音乐或文件夹", 15, Red);
            select.Margin = new Thickness(0, 12, 0, 6); select.HorizontalAlignment = HorizontalAlignment.Left; body.Children.Add(select);
        }
        else
        {
            var list = Choice(s.Tracks.Select(p => Path.GetFileName(p)).ToArray(), s.Track, i => Track(i, music != null));
            list.Margin = new Thickness(0, 8, 0, 8); body.Children.Add(list);
            var buttons = Row(Symbol("chevron.left", "上一首", () => Track(s.Track - 1, music != null)), Playback(music != null, "播放或停止音乐", () =>
            {
                if (music != null) { StopMusic(); Refresh(); } else Track(s.Track, true);
            }), Symbol("chevron.right", "下一首", () => Track(s.Track + 1, music != null)));
            buttons.Children[2].SetValue(FrameworkElement.MarginProperty, new Thickness(7, 0, 0, 0));
            body.Children.Add(Apart(buttons, Switch("单曲循环", s.One, v => { s.One = v; Save(); })));
        }
        body.Children.Add(VolumeRow(s.Music, v => s.Music = v)); body.Children.Add(Separator());
        sleep = Text(SleepLabel(), 12, Muted); sleep.Margin = new Thickness(9, 0, 0, 0);
        body.Children.Add(Apart(Row(Caption("moon.zzz", "定时关闭"), sleep), Choice(times.Select(v => v == 0 ? "不定时" : v + " 分钟").ToArray(), Array.IndexOf(times, s.Sleep),
            i => { s.Sleep = times[i]; Save(); SleepFromNow(true); sleep.Text = SleepLabel(); })));
        if (issue != "") body.Children.Add(Text(issue, 12, Red));
        mixer.Content = PopupBody(body);
    }
    static string SleepLabel() => stopAt.HasValue ? Clock((int)Ceiling((stopAt.Value - DateTime.UtcNow).TotalSeconds)) : "";
    static readonly int[] presets = [25, 45, 60];
    public static void Focus()
    {
        if (timer != null) { timer.Close(); return; }
        mixer?.Close();
        custom = !presets.Contains(s.Minutes);
        timer = Tool("专注", true); timer.Closed += (_, _) => { timer = null; remaining = null; customBox = null; focusProgress = null; }; FocusBody(); timer.Show();
    }
    static void FocusBody()
    {
        if (timer == null) return;
        bool underway = Focusing || s.Paused != null;
        var title = Apart(SoundHeading("timer", "专注时间"), Text(s.Until.HasValue ? s.Until.Value.ToLocalTime().ToString("HH:mm") + " 结束" : "", 12, Muted));
        remaining = Text(Clock(Seconds), 45, Ink, true); remaining.HorizontalAlignment = HorizontalAlignment.Center;
        remaining.Margin = new Thickness(0, 9, 0, 0);
        var hint = Text(Focusing ? "专注中" : s.Paused.HasValue ? "已暂停" : complete ? $"已完成 {s.Minutes} 分钟，休息一下吧" : "选择专注时长", 13, Muted);
        hint.HorizontalAlignment = HorizontalAlignment.Center; hint.Margin = new Thickness(0, 0, 0, 15);
        var body = Col(title, remaining, hint);
        focusProgress = null; customBox = null;
        int InputValue() => customBox == null ? s.Minutes : int.TryParse(customBox.Text.Normalize(NormalizationForm.FormKC), out int n) ? n : 0;
        var start = Btn(Focusing ? "暂停" : s.Paused != null ? "继续专注" : complete ? $"再来 {s.Minutes} 分钟" : "开始专注", () =>
        {
            if (Focusing)
            {
                int left = Seconds;
                if (left == 0) { Tick(); return; }
                s.Paused = left; s.Until = null;
            }
            else
            {
                int n = InputValue(); if (n is < 1 or > 240) return;
                s.Minutes = n; s.Until = DateTime.UtcNow.AddSeconds(s.Paused ?? n * 60); s.Paused = null; complete = false;
            }
            Save(); FocusBody();
        }, true);
        start.IsDefault = true; start.Height = 32;
        if (underway)
        {
            focusProgress = new Border { Height = 4, Background = AccentFill, CornerRadius = new CornerRadius(2), HorizontalAlignment = HorizontalAlignment.Left, Width = Clamp(1 - Seconds / (60d * s.Minutes), 0, 1) * 310 };
            body.Children.Add(new Border { Background = Tone("#E5E4E3", "#57545D"), CornerRadius = new CornerRadius(2), Child = focusProgress });
        }
        else if (!complete)
        {
            body.Children.Add(Segments(["25 分", "45 分", "60 分", "自定义"], custom ? 3 : Array.IndexOf(presets, s.Minutes), i =>
            {
                custom = i == 3; if (!custom) { s.Minutes = presets[i]; Save(); }
                FocusBody();
            }));
            if (custom)
            {
                var field = customBox = Input(s.Minutes.ToString(), 58); field.TextAlignment = TextAlignment.Center;
                var message = Text("1–240 分钟", 12, Muted);
                field.TextChanged += (_, _) =>
                {
                    int n = InputValue(); bool ok = n is >= 1 and <= 240; start.IsEnabled = ok;
                    remaining!.Text = ok ? Clock(n * 60) : "--:--"; message.Text = ok ? "1–240 分钟" : "请输入 1–240 的整数"; message.Foreground = ok ? Muted : Red;
                };
                void Step(int delta)
                {
                    int n = InputValue();
                    field.Text = Clamp((n is >= 1 and <= 240 ? n : s.Minutes) + delta, 1, 240).ToString();
                }
                var adjust = Row(field, Text("分钟"), Btn("−", () => Step(-1)), Btn("＋", () => Step(1)));
                body.Children.Add(Apart(message, adjust));
                field.Loaded += (_, _) => { field.Focus(); field.SelectAll(); };
            }
        }
        if (!complete)
        {
            var fade = Switch("到时淡出背景声音", s.Fade, v => { s.Fade = v; Save(); });
            fade.Margin = new Thickness(0, 16, 0, 0); body.Children.Add(fade);
        }
        var row = new DockPanel { Margin = new Thickness(-3, 13, -3, -3) };
        if (underway || complete) row.Children.Add(Btn(complete ? "更换时长" : "结束", () => { s.Until = null; s.Paused = null; complete = false; Save(); FocusBody(); }));
        row.Children.Add(start); body.Children.Add(row); timer.Content = PopupBody(body);
    }
    public static void Tick()
    {
        if (s.Until <= DateTime.UtcNow)
        {
            s.Until = null; complete = true; Save(); Hub.Complete("专注"); Hub.Say("专注完成，休息一下吧。");
            if (s.Fade && Playing && !(stopAt <= DateTime.UtcNow.AddSeconds(5))) stopAt = DateTime.UtcNow.AddSeconds(5);
            FocusBody();
        }
        Idle();
        if (stopAt is DateTime until)
        {
            double left = (until - DateTime.UtcNow).TotalSeconds;
            if (left <= 0) Stop(); else if (left < 5) { gain = left / 5; Volume(); }
        }
        if (sleep != null) sleep.Text = SleepLabel();
        if (remaining != null && !complete && customBox == null) remaining.Text = Clock(Seconds);
        if (focusProgress != null) focusProgress.Width = Clamp(1 - Seconds / (60d * s.Minutes), 0, 1) * 310;
    }
    internal static void CheckControls()
    {
        if (!Hub.Testing || Playing) throw new InvalidOperationException("Sound checks require an isolated, idle session.");
        static void Check(bool ok, string name)
        {
            if (!ok) throw new InvalidOperationException("Sound controls: " + name);
        }
        static IEnumerable<T> Find<T>(DependencyObject root) where T : DependencyObject
        {
            if (root is T control) yield return control;
            foreach (var child in LogicalTreeHelper.GetChildren(root).OfType<DependencyObject>())
                foreach (var match in Find<T>(child)) yield return match;
        }
        static IEnumerable<T> Controls<T>() where T : DependencyObject => Find<T>((timer ?? mixer)!);
        static Button ButtonNamed(string label) => Controls<Button>().Single(b =>
            b.Content as string == label || System.Windows.Automation.AutomationProperties.GetName(b) == label);
        static void Click(string name)
        {
            var button = ButtonNamed(name);
            Check(button.IsEnabled, "disabled button " + name);
            button.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        }
        static void Toggle(string name)
        {
            var box = Controls<CheckBox>().Single(b => b.Content as string == name);
            var peer = new System.Windows.Automation.Peers.CheckBoxAutomationPeer(box);
            ((System.Windows.Automation.Provider.IToggleProvider)peer).Toggle();
        }
        static void Anchor(bool focus) => Hub.SoundAnchor(focus).RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        var saved = (s, complete, issue, custom);
        var a = Path.Combine(Hub.Root, "qa-a.wav");
        var b = Path.Combine(Hub.Root, "qa-b.wav");
        try
        {
            CloseTools(); complete = false; s = new Settings();
            Anchor(true);
            Check(timer is { IsVisible: true, WindowStyle: WindowStyle.None } && mixer == null, "open timer from sidebar");
            foreach (int minutes in new[] { 45, 60, 25 })
            {
                Click(minutes + " 分");
                Check(s.Minutes == minutes && remaining!.Text == Clock(minutes * 60), "preset " + minutes);
                Click("开始专注");
                Check(Focusing && Seconds <= minutes * 60 && Seconds > minutes * 60 - 4, "start " + minutes);
                Click("暂停"); int left = Seconds;
                Check(!Focusing && s.Paused == left && Label == Clock(left), "pause");
                Restore();
                Check(s.Paused == left, "reload pause");
                Click("继续专注");
                Check(Focusing && s.Paused == null && Seconds <= left, "resume");
                Click("结束");
                Check(!Focusing && Label == "专注" && focusProgress == null, "end");
            }
            Click("自定义");
            foreach (var input in new[] { "", "0", "-1", "241", "1.2", "abc", "2147483647" })
            {
                customBox!.Text = input; Tick();
                Check(!ButtonNamed("开始专注").IsEnabled && remaining!.Text == "--:--", "invalid input " + input);
            }
            Click("＋"); Check(customBox!.Text == "26", "step after invalid input");
            customBox.Text = " ２４０ "; Click("＋");
            Check(customBox.Text == "240" && remaining!.Text == "4:00:00", "upper limit");
            Click("开始专注"); Check(s.Minutes == 240 && Focusing, "custom maximum");
            s.Until = DateTime.UtcNow.AddDays(1); Click("暂停");
            Check(s.Paused == 14400, "clock rollback capped at duration");
            Click("结束");
            customBox!.Text = "１"; Click("−");
            Check(customBox.Text == "1" && remaining!.Text == "01:00", "lower limit");
            Toggle("到时淡出背景声音"); Click("开始专注");
            s.Until = DateTime.UtcNow.AddSeconds(30); Tick();
            Check(focusProgress?.Width is >= 150 and <= 170 && s.Fade, "progress and fade");

            Anchor(false);
            Check(timer == null && mixer is { IsVisible: true, WindowStyle: WindowStyle.None } && Focusing, "switch popovers without stopping focus");
            Check(!Playing && !ButtonNamed("全部停止").IsEnabled, "initial silence");
            var scene = Controls<ComboBox>().First();
            Check(scene.Items.Count == 12, "scene count");
            for (int i = 0; i < 12; i++) { scene.SelectedIndex = i; Check(s.Scene == i, "select " + i); }
            Click("播放或停止环境音");
            Check(Playing && noise != null && File.Exists(generated) && ButtonNamed("全部停止").IsEnabled, "prepare ambient sound");
            var duration = Controls<ComboBox>().Last();
            for (int i = times.Length - 1; i >= 0; i--)
            {
                duration.SelectedIndex = i;
                Check(s.Sleep == times[i] && (i == 0 ? stopAt == null && sleep!.Text == "" :
                    stopAt != null && Math.Abs((stopAt.Value - DateTime.UtcNow).TotalMinutes - times[i]) < .05), "sleep timer " + i);
            }
            duration.SelectedIndex = 1;
            var deadline = stopAt; var old = generated;
            Controls<ComboBox>().First().SelectedIndex = 0;
            Check(deadline == stopAt && !File.Exists(old) && File.Exists(generated), "scene switch preserves deadline");
            File.Copy(generated!, a); File.Copy(generated!, b);
            s.Tracks = [a, b]; Refresh();
            Click("上一首"); Check(s.Track == 1 && music == null, "previous wraps");
            Click("播放或停止音乐"); Click("下一首");
            Check(music != null && s.Track == 0 && noise != null && stopAt == deadline, "independent players and next wraps");
            Toggle("单曲循环");
            var sliders = Controls<Slider>().ToArray();
            sliders[0].Value = .42; sliders[1].Value = .17;
            Check(s.One && Math.Abs(noise!.Volume - .42) < .001 && Math.Abs(music!.Volume - .17) < .001, "independent channel levels");
            Click("播放或停止音乐"); Check(noise != null && music == null, "music stops alone");
            Click("播放或停止音乐"); Click("播放或停止环境音");
            Check(music != null && noise == null && generated == null, "noise stops alone");
            Click("全部停止");
            Check(!Playing && stopAt == null && Focusing && gain == 1, "stop leaves focus active");
            Click("播放或停止环境音"); Anchor(true);
            s.Until = DateTime.UtcNow.AddSeconds(-1); Click("暂停");
            Check(complete && !Focusing && s.Paused == null && remaining!.Text == "00:00" && Label == "已完成", "pause at expiry");
            Check(stopAt != null && (stopAt.Value - DateTime.UtcNow).TotalSeconds is > 0 and <= 5, "focus fade deadline");
            stopAt = DateTime.UtcNow.AddSeconds(2.5); Tick();
            Check(gain is > .35 and <= .51 && Math.Abs(noise!.Volume - .42 * gain) < .001, "fade gain");
            stopAt = DateTime.UtcNow.AddSeconds(-1); Tick();
            Check(!Playing && gain == 1 && generated == null && stopAt == null, "fade ends in silence");
            Click("再来 1 分钟"); Check(Focusing && !complete, "repeat completed session");
            s.Until = DateTime.UtcNow.AddSeconds(-1); Tick(); Click("更换时长");
            Check(!complete && !Focusing && customBox?.Text == "1", "change duration after completion");
            Anchor(true); Check(timer == null && mixer == null, "close timer from sidebar");
            Console.WriteLine("PASS focus and sound controls · 3 presets / custom 1–240 / pause, resume, expiry and repeat / 12 scenes / 8 sleep settings / silent two-channel levels, stop and fade");
        }
        finally
        {
            CloseTools(); Stop(); File.Delete(a); File.Delete(b);
            (s, complete, issue, custom) = saved; Save();
        }
    }
    public static void Test()
    {
        for (int i = 0; i < Ambience.Names.Length; i++)
        {
            var wav = Ambience.Wave(i, 2);
            if (wav.Length != 192044 || !wav.AsSpan(0, 4).SequenceEqual("RIFF"u8) || !wav.Skip(44).Any(x => x != 0)) throw new Exception("WAV " + i);
        }
        preparing = new System.Threading.CancellationTokenSource(); s.Sleep = 10; SleepFromNow();
        var end = stopAt; SleepFromNow(); if (stopAt == null || end != stopAt) throw new Exception("Timer reset on scene change");
        preparing.Dispose(); preparing = null; s.Sleep = 0; Idle();
        s.Until = DateTime.UtcNow.AddSeconds(-1); Save(); Restore();
        if (Focusing || complete) throw new Exception("Expired focus restored");
        s.Paused = 123; Save(); Restore();
        if (Label != "02:03") throw new Exception("Paused timer");
        s.Paused = null; s.Until = DateTime.UtcNow.AddSeconds(-1); Tick();
        if (!complete || Focusing) throw new Exception("Focus completion");
        complete = false;
    }
}
