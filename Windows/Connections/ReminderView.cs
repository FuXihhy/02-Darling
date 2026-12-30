using System.Windows.Controls.Primitives;
using System.Windows.Threading;
using static Darling.Ui;

namespace Darling;

internal static partial class Connect
{
    static Window? reminderWindow;
    static (string Thread, DateTime When, DateTime Added)? recentReminder;

    static void Remind(FrameworkElement source, Job job)
    {
        if (Hub.Presenting || !sources[job.Agy ? 1 : 0].Enabled || reminderWindow != null) return;
        var host = new Border { Padding = new(14), Width = 310 };
        var viewport = Scroll(host);
        viewport.MaxHeight = Math.Max(150, Hub.WorkArea(Hub.PetBounds).Height - 28);
        var sheet = reminderWindow = Sheet("添加日历提醒", source, viewport);
        var start = DateTime.Now.AddMinutes(30);
        host.Child = ReminderEditor(sheet, new("", start, [0]), job);
        sheet.Closed += (_, _) => reminderWindow = null;
        sheet.ShowDialog();
    }

    static FrameworkElement ReminderEditor(Window window, Schedule initial, Job? job)
    {
        bool review = job == null;
        DateTime when = initial.Date.Date.AddHours(initial.Date.Hour).AddMinutes(initial.Date.Minute);
        var offsets = initial.Offsets.ToHashSet();
        bool timeValid = true;
        var calendar = new Border();
        var clock = new Border();
        var warning = Text("", 11.5, amber);
        var title = Input(initial.Title);
        var choices = new Border();
        var confirm = Btn(review ? "存入本地日历" : "添加提醒", () => { }, true);
        confirm.IsDefault = true;
        var cancel = Btn("取消", window.Close);
        cancel.IsCancel = true;
        var tonight = Small("今晚 20:00", () => { });
        tonight.Click += (_, _) => Set(DateTime.Today.AddHours(20));
        confirm.Click += (_, _) => Add();
        bool Expired(int m) => Planner.Trigger(when, m) <= DateTime.UtcNow;
        void RefreshTime()
        {
            tonight.IsEnabled = DateTime.Today.AddHours(20) > DateTime.Now;
            int remaining = offsets.Count(m => !Expired(m));
            string? problem = !timeValid || TimeZoneInfo.Local.IsInvalidTime(when) ? "请输入有效的本地时间。" :
                Expired(0) ? "这个时间已经过去，请选择以后的时间。" :
                offsets.Count == 0 ? "请至少选择一个提醒时间。" :
                remaining == 0 ? "提醒时间已过，请改选时间。" :
                review && title.Text.Trim().Length is < 1 or > 160 ? "请填好标题（最多 160 字）。" : null;
            warning.Text = problem ?? (remaining < offsets.Count ? "部分提醒时间已过，只保存其余提醒。" : "");
            warning.Foreground = problem == null ? secondary : amber;
            warning.Visibility = warning.Text.Length == 0 ? Visibility.Collapsed : Visibility.Visible;
            confirm.IsEnabled = problem == null;
        }
        void Add()
        {
            RefreshTime();
            if (!confirm.IsEnabled || Hub.Presenting) return;
            var name = title.Text;
            if (job != null)
            {
                if (!sources[job.Agy ? 1 : 0].Enabled) { window.Close(); return; }
                if (recentReminder is { } old && old.Thread == job.Id && Math.Abs((when - old.When).TotalSeconds) < 5
                    && (DateTime.UtcNow - old.Added).TotalSeconds < 5)
                {
                    warning.Text = "刚刚已添加这条提醒。";
                    warning.Visibility = Visibility.Visible;
                    return;
                }
                var label = job.Label(CanName);
                if (label.Length > 155) label = label[..(char.IsHighSurrogate(label[153]) ? 153 : 154)] + "…";
                name = CanName ? $"查看「{label}」" : $"查看 {job.Source} 对话";
            }
            if (!Planner.AddReminder(name, job?.Link, when, offsets.Where(m => !Expired(m)).ToArray()))
            {
                warning.Text = "日历暂不可写，提醒未添加。";
                warning.Visibility = Visibility.Visible;
                return;
            }
            if (job != null) recentReminder = (job.Id, when, DateTime.UtcNow);
            window.Close();
            Hub.Say("已添加提醒 · " + when.ToString("M 月 d 日 HH:mm"));
        }
        void UpdateChoices()
        {
            // Keep the editor alive so a date change doesn't discard muted selections.
            if (choices.Child is FrameworkElement { Tag: Action update }) update();
            else choices.Child = Planner.ReminderChoices(offsets, values => { offsets = values; RefreshTime(); }, Expired);
            RefreshTime();
        }
        void UpdateDate()
        {
            if (!review)
                calendar.Child = Planner.DateChooser(when, day => { when = day.Date + when.TimeOfDay; UpdateChoices(); }, shortcuts: false);
            else
            {
                var date = Small(when.ToString("yyyy 年 M 月 d 日") + "   ⌄", () => { });
                date.Click += (_, _) =>
                {
                    var host = new Border { Padding = new(14) };
                    var sheet = Sheet("选择日期", date, host);
                    host.Child = Planner.DateChooser(when, d =>
                    {
                        when = d.Date + when.TimeOfDay;
                        UpdateDate();
                        UpdateChoices();
                        sheet.Close();
                    });
                    sheet.ShowDialog();
                };
                calendar.Child = Row(Label("开始时间"), Gap(12), date);
            }
        }
        void Set(DateTime next)
        {
            when = next.Date.AddHours(next.Hour).AddMinutes(next.Minute);
            timeValid = true;
            UpdateDate();
            clock.Child = Planner.TimeChooser(when, d =>
            {
                timeValid = d != null;
                if (d != null)
                {
                    bool changedDay = when.Date != d.Value.Date;
                    when = d.Value;
                    if (changedDay) UpdateDate();
                }
                UpdateChoices();
            }, () => when.Date);
            UpdateChoices();
        }
        var body = Col();
        if (job != null)
        {
            var caption = Label(job.Label(CanName), 11, secondary);
            caption.TextAlignment = TextAlignment.Right;
            caption.ToolTip = caption.Text;
            var head = Row(Icon("calendar.badge.plus", 16, rose), Gap(6), Label("添加日历提醒", 13, charcoal, true), Gap(8));
            var presets = new UniformGrid { Rows = 1 };
            presets.Children.Add(Small("半小时后", () => Set(DateTime.Now.AddMinutes(30))));
            presets.Children.Add(tonight);
            presets.Children.Add(Small("明早 09:00", () => Set(DateTime.Today.AddDays(1).AddHours(9))));
            body.Children.Add(Col(Edge(caption, head, Dock.Left), Gap(0, 8), calendar, Gap(0, 8), Rule(), Gap(0, 5), presets, Gap(0, 5), clock));
        }
        else
        {
            title.TextChanged += (_, _) => RefreshTime();
            body.Children.Add(Col(Label("核对提醒", 18, charcoal, true), Gap(0, 12), Text("请核对日程开始时间和提醒。修改只保留在本机。", 13, secondary),
                Gap(0, 9), Placeholder(title, "日程标题"), Gap(0, 10), calendar, Gap(0, 8), clock, Gap(0, 12), Rule()));
        }
        var footer = Edge(new Border(), Row(confirm));
        footer = Edge(footer, cancel, Dock.Left);
        body.Children.Add(Col(Gap(0, 10), choices, Gap(0, 7), warning, Gap(0, 5), footer));
        Set(when);
        var timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(10) };
        timer.Tick += (_, _) => RefreshTime();
        body.Loaded += (_, _) => timer.Start();
        body.Unloaded += (_, _) => timer.Stop();
        return body;
    }
}
