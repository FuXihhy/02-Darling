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
    static int Seconds => s.Until != null ? Max(0, (int)Ceiling((s.Until.Value - DateTime.UtcNow).TotalSeconds)) : s.Paused ?? s.Minutes * 60;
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
    static async void StartNoise()
    {
        WatchOutput(); StopNoise(); using var c = new System.Threading.CancellationTokenSource(); preparing = c; var scene = s.Scene;
        Refresh();
        try
        {
            byte[] bytes = await Task.Run(() => Ambience.Wave(scene, 36, c.Token));
            if (c.IsCancellationRequested) return;
            generated = Path.Combine(Hub.Root, "noise-" + Guid.NewGuid().ToString("N") + ".wav");
            File.WriteAllBytes(generated, bytes);
            var p = noise = new MediaPlayer(); p.Volume = s.Noise;
            p.MediaEnded += (_, _) => { if (noise == p) { p.Position = TimeSpan.Zero; p.Play(); } };
            p.MediaFailed += (_, _) => { if (noise == p) { StopNoise(); issue = "无法播放环境声，请检查输出设备。"; Refresh(); } };
            p.Open(new Uri(generated)); p.Play(); SleepFromNow();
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
            p.Open(new Uri(s.Tracks[s.Track])); p.Play();
            if (!continuing) SleepFromNow();
        }
        Refresh();
    }
    static void Choose(bool append)
    {
        var picker = new OpenFileDialog { Title = "选择本地音乐", Multiselect = true, Filter = "音频文件|*.mp3;*.wav;*.aac;*.m4a;*.flac;*.wma;*.aif;*.aiff" };
        if (picker.ShowDialog() != true) return;
        var paths = picker.FileNames.Where(p => !p.StartsWith(@"\\") && File.Exists(p)).ToList();
        if (paths.Count == 0) { Info("请选择保存在本地的音频文件。"); return; }
        if (!append) { StopMusic(); s.Track = 0; s.Tracks.Clear(); }
        s.Tracks = s.Tracks.Concat(paths).Distinct(StringComparer.OrdinalIgnoreCase).ToList(); Save(); Refresh();
    }
    static Window Tool(string title, double width) => new()
    {
        Title = title,
        Width = width,
        SizeToContent = SizeToContent.Height,
        MaxHeight = SystemParameters.WorkArea.Height * .9,
        ResizeMode = ResizeMode.NoResize,
        Owner = Hub.Main,
        ShowInTaskbar = false,
        WindowStartupLocation = WindowStartupLocation.CenterOwner
    };
    public static void CloseTools() { mixer?.Close(); timer?.Close(); }
    public static void Open()
    {
        if (mixer == null)
        {
            mixer = Tool("声音", 470); mixer.Closed += (_, _) => { mixer = null; sleep = null; }; Refresh(); mixer.Show();
        }
        else mixer.Activate();
    }
    static void Refresh()
    {
        Idle(); if (mixer == null) return;
        var scenes = new System.Windows.Controls.Primitives.UniformGrid { Columns = 3 };
        foreach (var (name, index) in Ambience.Names.Select((label, i) => (label, i)))
            scenes.Children.Add(Btn(name, () => { s.Scene = index; Save(); if (noise != null || preparing != null) StartNoise(); else Refresh(); }, index == s.Scene));
        var list = new ComboBox { ItemsSource = s.Tracks.Select(Path.GetFileName).ToArray(), SelectedIndex = s.Tracks.Count == 0 ? -1 : s.Track, Padding = new Thickness(8), Margin = new Thickness(4) };
        list.SelectionChanged += (_, _) => { if (list.SelectedIndex >= 0) Track(list.SelectedIndex, music != null); };
        sleep = Text("", 13, Muted);
        var body = Col(Heading("环境声"), scenes, Btn(preparing != null ? "取消准备" : noise != null ? "停止环境声" : "播放环境声", () =>
        {
            if (noise != null || preparing != null) { StopNoise(); Refresh(); } else StartNoise();
        }), Scale(0, 1, s.Noise, .01, v => { s.Noise = v; Volume(); Save(); }), Heading("本地音乐"),
            Wrap(Btn("选择", () => Choose(false)), Btn("追加", () => Choose(true)), Btn("清空列表", () => { StopMusic(); s.Tracks.Clear(); s.Track = 0; Save(); Refresh(); }),
                Check("单曲循环", s.One, v => { s.One = v; Save(); })), list,
            Wrap(Btn("上一首", () => Track(s.Track - 1, music != null)), Btn(music == null ? "播放" : "停止音乐", () =>
            {
                if (music != null) { StopMusic(); Refresh(); } else if (s.Tracks.Count == 0) Choose(false); else Track(s.Track, true);
            }), Btn("下一首", () => Track(s.Track + 1, music != null))),
            Scale(0, 1, s.Music, .01, v => { s.Music = v; Volume(); Save(); }),
            Wrap(Text("定时停止"), Choice(times.Select(v => v == 0 ? "关闭" : v + " 分钟").ToArray(), Array.IndexOf(times, s.Sleep), i => { s.Sleep = times[i]; Save(); SleepFromNow(true); }), sleep),
            Text(issue, 12, Red), Btn("停止所有声音", Stop));
        body.Margin = new Thickness(18); mixer.Content = Scroll(body);
    }
    public static void Focus()
    {
        if (timer != null) { timer.Activate(); return; }
        timer = Tool("专注", 370); timer.Closed += (_, _) => { timer = null; remaining = null; }; FocusBody(); timer.Show();
    }
    static void FocusBody()
    {
        if (timer == null) return;
        var minutes = Input(s.Minutes.ToString(), 84); minutes.IsEnabled = !Focusing && s.Paused == null;
        remaining = Text(complete ? "已完成" : Clock(Seconds), 42, Red, true); remaining.HorizontalAlignment = HorizontalAlignment.Center;
        var start = Btn(Focusing ? "暂停" : s.Paused != null ? "继续" : "开始专注", () =>
        {
            if (Focusing) { s.Paused = Max(1, Seconds); s.Until = null; }
            else
            {
                if (!int.TryParse(minutes.Text.Normalize(NormalizationForm.FormKC), out var n) || n < 1 || n > 240) { Info("请输入 1 到 240 的整数分钟。"); return; }
                s.Minutes = n; s.Until = DateTime.UtcNow.AddSeconds(s.Paused ?? n * 60); s.Paused = null; complete = false;
            }
            Save(); FocusBody();
        }, true);
        var row = Row(start, Btn("结束", () => { s.Until = null; s.Paused = null; complete = false; Save(); FocusBody(); }));
        row.HorizontalAlignment = HorizontalAlignment.Center;
        var presets = Wrap();
        foreach (int n in new[] { 15, 25, 45, 60, 90 })
        {
            var b = Btn(n.ToString(), () => { s.Minutes = n; complete = false; Save(); FocusBody(); }); b.IsEnabled = minutes.IsEnabled; presets.Children.Add(b);
        }
        var body = Col(remaining, presets, Row(Text("时长"), minutes, Text("分钟   ·   1 – 240", 13, Muted)), Check("专注结束后淡出声音", s.Fade, v => { s.Fade = v; Save(); }), row);
        body.Margin = new Thickness(20); timer.Content = body;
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
        if (sleep != null) sleep.Text = stopAt.HasValue ? Clock((int)(stopAt.Value - DateTime.UtcNow).TotalSeconds) : "";
        if (remaining != null && !complete) remaining.Text = Clock(Seconds);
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
