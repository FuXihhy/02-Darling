using System.Windows.Automation;
using System.Windows.Input;
using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;
using System.Windows.Controls.Primitives;

namespace Darling;

internal static partial class Hub
{
    internal static IEnumerable<T> ViewParts<T>(DependencyObject root) where T : DependencyObject
    {
        if (root is T component) yield return component;
        for (int i = 0; i < VisualTreeHelper.GetChildrenCount(root); i++)
            foreach (var child in ViewParts<T>(VisualTreeHelper.GetChild(root, i))) yield return child;
    }
    static async Task CheckClicks()
    {
        Play(""); handoff.Reset(); Frame();
        Point face = actor.HeadTransform().Transform(new Point(480, 240));
        void Click(int count)
        {
            pressed = new Point(10, 10);
            pressCount = count;
            ReleasePet(face);
        }
        int settle = System.Windows.Forms.SystemInformation.DoubleClickTime + 120;
        lastTap = double.NegativeInfinity;
        Click(1);
        await Task.Delay(settle);
        Assert(action == "shy", "delayed single click");
        Play(""); Frame();
        Click(1); Click(2);
        await Task.Delay(settle);
        var sticky = Application.Current.Windows.Cast<Window>().Single(w => w.IsVisible && w.Title.Contains("桌面便签"));
        Assert(action == "", "double click cancels single click");
        const ModifierKeys ctrl = ModifierKeys.Control;
        Assert(WorkspaceKey(ctrl | ModifierKeys.Shift, Key.N) && Application.Current.Windows.Cast<Window>()
            .Single(w => w.IsVisible && w.Title.Contains("桌面便签")) == sticky, "one blank sticky");
        sticky.Close();
        Assert(!WorkspaceKey(ModifierKeys.None, Key.W) && Main.IsVisible, "plain W");
        Assert(WorkspaceKey(ctrl, Key.OemComma) && current == "设置", "Ctrl+,");
        Assert(WorkspaceKey(ctrl, Key.W) && !Main.IsVisible && pet.IsVisible, "Ctrl+W");
        Go("我的 02"); Present(true);
        Assert(WorkspaceKey(ctrl, Key.J) && !Presenting && Cargo.Popup?.IsVisible == true, "Ctrl+J exits presentation");
        Cargo.Hide();
        Console.WriteLine("PASS desktop clicks · single / double / same draft / Ctrl+Shift+N / Ctrl+, / Ctrl+W / Ctrl+J");
    }
    static void ExerciseWorkspace()
    {
        void Click(Button b)
        {
            Assert(b.IsEnabled, "disabled " + AutomationProperties.GetName(b));
            b.RaiseEvent(new RoutedEventArgs(ButtonBase.ClickEvent)); Pump();
        }
        void Press(string name)
        {
            var found = ViewParts<Button>(pageHost).FirstOrDefault(b => AutomationProperties.GetName(b) == name ||
                b.Content as string == name || ViewParts<TextBlock>(b).Any(t => t.Text == name));
            Assert(found != null, "missing button " + name);
            Click(found!);
        }
        void Toggle(string name)
        {
            var b = ViewParts<CheckBox>(pageHost).First(c => c.Content as string == name);
            ((IToggleProvider)new CheckBoxAutomationPeer(b)).Toggle();
            Pump();
        }
        void Choice(string item)
        {
            var box = ViewParts<ComboBox>(pageHost).First(b => b.Items.Contains(item));
            box.SelectedIndex = box.Items.IndexOf(item); Pump();
        }
        foreach (string key in pages)
        {
            Click(nav[key]); Assert(current == key && pageHost.Child!.IsVisible, "navigation " + key);
        }
        Click(nav["我的 02"]);
        foreach (var item in gallery)
        {
            Press(item.Value.Label); Frame();
            Assert(action == item.Key && preview?.Action == action && actor.Action == action, "gallery " + item.Key);
            Click(stopButton!); Assert(action == "" && !playlist, "stop " + item.Key);
        }
        Press("收藏摸摸头"); Press("收藏向右跑"); Press("收藏");
        Assert(onlyFavorites && cells.Count == 2 && cells.ContainsKey("pat") && cells.ContainsKey("run"), "favorites only");
        Click(playButton!); Assert(playlist && action == "run" && next.SequenceEqual(new[] { "pat" }), "favorite order");
        began = Time - Duration(action); Frame();
        Assert(action == "pat" && playlist, "advance favorites");
        Click(playButton!); Assert(!playlist && action == "" && next.Count == 0, "stop sequence");
        Press("取消收藏摸摸头"); Press("取消收藏向右跑");
        Assert(cells.Count == 0 && !playButton!.IsEnabled, "empty favorite gallery");
        Press("查看全部动作");
        Click(playButton!);
        foreach (var key in gallery.Keys)
        {
            Assert(playlist && action == key, "playlist " + key);
            began = Time - Duration(key) - .001; Frame();
        }
        Assert(!playlist && action == "", "playlist completion");
        foreach (var (label, index) in new[] { ("静态", 0), ("安静", 1), ("自然", 2) })
        {
            Press(label);
            Assert(O.Pace == index && (index != 0 || Breath(1) == 0), "idle " + label);
            Play("wink", true);
            Assert((action == "wink") == (index == 2 && SystemParameters.ClientAreaAnimation), "automatic " + label);
            Play("");
        }
        Toggle("视线跟随"); Toggle("待机呼吸");
        Assert(!O.Track && !O.Breathing && Breath(1) == 0, "gaze and breath");
        Toggle("视线跟随"); Toggle("待机呼吸");
        heightSlider!.Value = 360; Assert(O.Height == 360, "slider result");
        Press("恢复默认大小（242 pt）"); Assert(O.Height == 242, "default size");
        Pinch(-1, true); Assert(O.Height == 232, "Alt resize");
        Pinch(1, true); Assert(O.Height == 242, "increase height");
        Console.WriteLine("PASS gallery controls · 7 navigation buttons / play and stop 18 / favorites and empty filter / full queue / 3 idle modes / gaze / breath / resize");

        Click(nav["设置"]);
        Press("本地陪伴版"); Assert(O.Mode == 1 && ShareWork, "local companion");
        var nameBox = ViewParts<TextBox>(pageHost).First(b => b.ToolTip as string == "Darling");
        nameBox.Text = "糖果"; Assert(PetName == "糖果", "nickname"); nameBox.Clear();
        foreach (string temperament in tempers.Skip(1).Append(tempers[0])) { Press(temperament); Assert(Personality == temperament, "temperament"); }
        foreach (var (label, lo, hi) in new[] { ("偶尔", 90, 120), ("经常", 15, 25), ("适中", 30, 60) })
        {
            Choice(label);
            double wait = nextAside - Time;
            Assert(wait >= lo * 60 - 2 && wait <= hi * 60, label);
        }
        Toggle("主动找我说话"); Assert(!O.Proactive, "proactive off"); Toggle("主动找我说话");
        Toggle("停在头顶时，02 会和你说话"); Assert(!O.Hover, "hover off"); Toggle("停在头顶时，02 会和你说话");
        foreach (var (item, value) in new[] { ("不提日程", 0), ("时间和标题", 2), ("只说时间", 1) })
        {
            Choice(item); Assert(ShareAgenda == value, "agenda " + value);
        }
        Toggle("感知工作动态"); Assert(!ShareWork, "work opt-out"); Toggle("感知工作动态");
        foreach (var (label, value) in new[] { ("1 天", 1), ("7 天", 7), ("关闭", 0), ("3 天", 3) })
        {
            Choice(label); Assert(O.Days == value, "retention " + label);
        }
        Press("模型对话版"); Assert(ChatEnabled, "model chat mode");
        Press("经典版"); Assert(!ShareWork && !ChatEnabled && MemorySummary == null, "return to classic");
        Press("预览效果"); Press("收起预览");
        var scale = ViewParts<Slider>(pageHost).Single(b => b.Minimum == .55);
        scale.Value = 1.2; Assert(O.Orbit == 1.2, "orbit size"); Press("恢复默认圆环大小（70%）");
        Assert(Math.Abs(O.Orbit - .7) < .001, "orbit default");
        var interval = ViewParts<Slider>(pageHost).First(b => b.Maximum == 180 && b.Minimum == 15);
        interval.Value = 120; Assert(O.Idle == 120, "idle interval"); interval.Value = 35;
        Toggle("锁定位置"); Toggle("靠近屏幕边缘时吸附"); Toggle("拖到屏幕边缘时探头"); Toggle("全屏时隐藏桌宠"); Toggle("跟随虚拟桌面");
        Assert(O.Frozen && !O.Snap && !O.Peek && !O.FullScreen && !O.Desktops, "desktop preferences");
        Toggle("锁定位置"); Toggle("靠近屏幕边缘时吸附"); Toggle("拖到屏幕边缘时探头"); Toggle("全屏时隐藏桌宠"); Toggle("跟随虚拟桌面");
        Toggle("双指张开打开，捏合收起"); Press("诊断手势 30 分钟");
        Assert(!O.Pinch && traceUntil > DateTime.UtcNow.AddMinutes(29), "diagnostic time");
        Pinch(1, false); Assert(O.Height == 252 && File.ReadAllText(Path.Combine(Root, "gesture.log")).Contains("resize"), "diagnostic log");
        Press("停止诊断"); Toggle("双指张开打开，捏合收起");
        Resize(242); Assert(O.Pinch && traceUntil < DateTime.UtcNow, "stop diagnostic log");
        Toggle("鼠标穿透"); Assert(pass && NonInteractive(pet), "pass-through actual window");
        Press("找回桌宠并恢复交互"); Assert(!pass && !NonInteractive(pet) && current == "我的 02", "recall restores interactivity");
        Go("设置"); Pump(); Toggle("演示隐藏"); Assert(Presenting && !pet.IsVisible, "present");
        Click(resumeButton); Assert(!Presenting && pet.IsVisible, "resume desktop");
        Go("我的 02"); Pump(); handoff.Reset(); Frame();
        Console.WriteLine("PASS controls · modes / nickname / 4 personalities / 3 frequencies / hover / privacy / 4 retention periods / orbit / positioning / pinch / diagnostic log / pass-through and recall / presentation");
    }
}
