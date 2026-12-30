namespace Darling;

internal static partial class Hub
{
    // Round-trip the existing anonymous Windows file format. No real diary,
    // project provider, credentials or network are used in this check.
    internal static void WithRecentDiary(Job[] observed, Action test)
    {
        if (!Testing) throw new InvalidOperationException();
        var prior = (O, memory, memoryBlocked);
        try
        {
            O = new Options { Mode = 2, Days = 3, Schedule = 1, Work = true };
            memoryBlocked = false;
            var sample = new Diary();
            sample.Done[Today - 1] = [sample.Token("first-check"), sample.Token("second-check")];
            foreach (var job in observed)
            {
                int day = DateOnly.FromDateTime(job.Start!.Value.ToLocalTime()).DayNumber;
                if (!sample.Work.TryGetValue(day, out var bucket)) sample.Work.Add(day, bucket = []);
                bucket.Add(sample.Token(job.Source + ":" + job.Project.Normalize()));
            }
            const string file = "qa-recent.json";
            Save(file, sample);
            memory = Load(file, new Diary());
            var raw = File.ReadAllText(Path.Combine(Root, file));
            Assert(!observed.Any(j => raw.Contains(j.Project) || raw.Contains(j.Id)) &&
                !raw.Contains("first-check") && !raw.Contains("second-check"), "no names or IDs in recent diary");
            test();
        }
        finally { (O, memory, memoryBlocked) = prior; }
    }
}

internal static partial class Connect
{
    static void CheckRecentPreview(Action<bool, string> check)
    {
        if (!Hub.Testing || previewWindow != null || attachment != null) throw new InvalidOperationException();
        static IEnumerable<T> Find<T>(DependencyObject root)
        {
            if (root is T node) yield return node;
            foreach (var child in LogicalTreeHelper.GetChildren(root).OfType<DependencyObject>())
                foreach (var item in Find<T>(child)) yield return item;
        }
        static void Click(Window owner, string label)
        {
            var button = Find<Button>(owner).Single(b => b.Content as string == label);
            if (!button.IsEnabled) throw new InvalidOperationException(label + " 未启用");
            button.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        }
        DateTime now = DateTime.UtcNow;
        Job Sample(string project, int age, bool agy = false)
        {
            var stamp = age == 0 ? now : DateTime.Today.AddDays(-age).AddHours(12).ToUniversalTime();
            return new Job((agy ? "antigravity:" : "thr_") + Guid.NewGuid().ToString("N"), "turn", project,
                "保密会话正文", JobState.本轮结束, stamp, stamp, stamp);
        }
        var today = Sample("星图", 0);
        var yesterday = Sample("资料整理", 1, true);
        var old = Sample("历史记录", 2);
        var outside = Sample("超过保留期", 3);
        var unsafeName = Sample("项目／路径", 0);
        var more = Enumerable.Range(0, 10).Select(i => Sample("项目 " + i, 0)).ToArray();
        var previous = (prefs, current, sources[0].Last, sources[1].Last, hidden);
        try
        {
            prefs = new Preferences { Names = true, Codex = true, Agy = true };
            hidden = false;
            sources[0].Last = sources[1].Last = now;
            Hub.WithRecentDiary([today, yesterday, old, outside, unsafeName, .. more], () =>
            {
                const string done = "昨天勾选过日程";
                current = [];
                check(ExcerptFor(2, true) == done, "不可见项目不进入最近几天，昨日勾选只列一次");
                current = [Sample("未观测的历史", 1),
                    Sample(today.Project, 1),
                    Sample(today.Project, 0, true),
                    today with { Estimated = true },
                    today with { IncompleteName = true },
                    today with { State = JobState.失败 },
                    today with { State = JobState.中断 },
                    today with { State = JobState.运行中 },
                    today with { Start = null },
                    today with { Start = now.AddDays(1) },
                    outside,
                    Sample("未分组", 0)];
                check(ExcerptFor(2, true) == done, "排除错日期、错来源、估算、截断、非正常结束、未来及过期项目");
                current = [today, today, yesterday, old, unsafeName];
                const string anonymous = done + "\n今天 · Codex 有一轮工作\n昨天 · Antigravity 有一轮工作\n2 天前 · Codex 有一轮工作";
                const string named = done + "\n今天 · Codex 有一轮工作 · 星图\n昨天 · Antigravity 有一轮工作 · 资料整理\n2 天前 · Codex 有一轮工作 · 历史记录\n今天 · Codex 有一轮工作";
                check(ExcerptFor(2, false) == anonymous && ExcerptFor(2, true) == named,
                    "逐日项目核对、去重和完整标签脱敏");
                var sheet = PreviewSheet(new Button());
                Click(sheet, "最近几天");
                var names = Find<CheckBox>(sheet).Single();
                check(names.IsChecked != true && Find<TextBlock>(sheet).Any(t => t.Text == anonymous), "默认不含名称");
                var peer = new System.Windows.Automation.Peers.CheckBoxAutomationPeer(names);
                ((System.Windows.Automation.Provider.IToggleProvider)peer).Toggle();
                check(Find<TextBlock>(sheet).Any(t => t.Text == named), "勾选名称后更新预览");
                Click(sheet, "附上摘要");
                current = more;
                check(attachment?.Content == named && Messages("问候").Last().content.Contains(named), "只附上已经核对的预览");
                PrivacyChanged();
                check(attachment == null && ExcerptFor(2, true)!.Split('\n').Length == 8, "撤销清空摘要，预览不超过八行");
                prefs.Names = false;
                check(ExcerptFor(2, false) == done && ExcerptFor(2, true) == done, "关闭项目名称后不透露工作记录");
                prefs.Names = true;
                Hub.O.Schedule = 0;
                Hub.O.Work = false;
                check(ExcerptFor(2, true) == null, "日程和工作分别受控");
                Hub.O.Work = true;
                prefs.Codex = false;
                check(ExcerptFor(2, true) == null, "来源已停用");
                prefs.Codex = true;
                check(RecentExcerpt(true, now.AddMinutes(1)) == null, "过期索引不参与回忆");
                Hub.O.Schedule = 1; Hub.O.Days = 1;
                current = [yesterday, old];
                check(ExcerptFor(2, true) == null, "一天保留期不包含昨天");
                current = [today];
                Hub.O.Days = 0;
                check(ExcerptFor(2, false) == null, "关闭记忆不分享");
                Hub.O.Days = 3;
                hidden = true;
                check(ExcerptFor(2, true) == null, "演示隐藏不分享");
                hidden = false;
                Hub.O.Mode = 1;
                check(ExcerptFor(2, true) == null, "本地陪伴模式不附带聊天摘要");
            });
        }
        finally
        {
            previewWindow?.Close();
            attachment = null;
            (prefs, current, sources[0].Last, sources[1].Last, hidden) = previous;
        }
        Console.WriteLine("PASS recent · anonymous diary / yesterday / visible completed jobs / source consent / eight lines / WPF opt-in and freeze");
    }
}
