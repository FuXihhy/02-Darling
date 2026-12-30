using System.Text.RegularExpressions;
using System.Windows.Input;

namespace Darling;

internal static partial class Cargo
{
    private static string[] TaskLines(string text, bool stripMarkers)
    {
        var lines = text.ReplaceLineEndings("\n").Split('\n', StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries);
        if (!stripMarkers) return lines;
        // Strip bullets only for the preview. A decimal, date or version number must survive confirmation.
        return lines.Select(line => Regex.Replace(line, @"^(?:[-*•·]\s+|\d+(?:[、)]|\.(?!\d))\s*|☐\s*)?(?:\[ \]\s*)?", ""))
            .Where(line => line.Length > 0).ToArray();
    }

    private sealed partial class Board
    {
        private static MenuItem Add(ItemsControl menu, string title, Action click, string? key = null)
        {
            var item = new MenuItem { Header = title, InputGestureText = key ?? "", Padding = new Thickness(10, 5, 10, 5) };
            item.Click += (_, _) => Guard(click);
            menu.Items.Add(item);
            return item;
        }

        private ContextMenu Groups()
        {
            var menu = new ContextMenu();
            void Filter(string group) { groupName = group; Refresh(); }
            Add(menu, "所有资料组", () => Filter("")).IsChecked = groupName.Length == 0;
            foreach (var g in Data.Entries.Select(i => i.Group).Where(g => g.Length > 0).Distinct().Order())
                Add(menu, g, () => Filter(g)).IsChecked = groupName == g;
            menu.Items.Add(new Separator());
            Add(menu, "将已选资料存为一组…", Group).IsEnabled = selected.Count > 0;
            return menu;
        }

        private ContextMenu Options(bool emptyArea = false)
        {
            var menu = new ContextMenu();
            var items = Picked;
            if (!emptyArea && items.Count > 0)
            {
                if (items.Count == 1)
                {
                    var item = items[0];
                    Add(menu, "快速查看", () => Preview(item), "Space");
                    Add(menu, "打开", () => Open(item.Id), "Enter");
                    Add(menu, "在文件资源管理器中显示", () => SelectFile(Data.Local(item)));
                    if (item.Kind is Kind.Text or Kind.Link) Add(menu, "编辑内容…", () => Edit(item));
                    if (item.Source != null && Web(item.Source)) Add(menu, "打开来源网页", () => Start(item.Source));
                }
                Add(menu, "复制", Copy, "Ctrl + C");
                Add(menu, "重命名…", Rename, "F2");
                var pin = !items.All(i => i.Pinned);
                Add(menu, pin ? "固定资料" : "取消固定", () =>
                    Change(() => Data.Update(Ids.ToHashSet(), i => i with { Pinned = pin }), pin ? "已固定" : "已取消固定"));
                Add(menu, "存为资料组…", Group);
                menu.Items.Add(new Separator());
                Add(menu, "创建待办", MakeTodo);
                if (items.Any(i => i.Kind == Kind.Text)) Add(menu, "从文字提取待办…", Extract);
                Add(menu, "交给 Codex", () => Handoff(Ids, ""));
                Add(menu, "移出暂存舱", Remove, "Delete");
                menu.Items.Add(new Separator());
            }
            Add(menu, "粘贴", Paste, "Ctrl + V");
            Add(menu, "添加文件…", ChooseFiles, "Ctrl + O");
            Add(menu, "添加文件夹…", ChooseFolders);
            if (rows.Count > 0) Add(menu, "全选", SelectAll, "Ctrl + A");
            if (Data.State.Bin.Count > 0) Add(menu, "撤销移出", Undo, "Ctrl + Z");
            menu.Items.Add(new Separator());
            Add(menu, "检查全部重复文件", () => Compare(false)).IsEnabled = Data.Entries.Count > 1 && !Busy;
            if (Data.Duplicates.Count > 0) Add(menu, $"选中重复副本（{Data.Duplicates.Count}）", () =>
            {
                ResetFilter();
                selected = [.. Data.Duplicates];
                lead = rows.FirstOrDefault(i => selected.Contains(i.Id))?.Id;
                MarkSelection();
                RevealSelection();
            });
            var cleanup = new MenuItem { Header = "自动清理未固定的资料", IsEnabled = !Data.Locked };
            foreach (var days in new[] { 0, 1, 3, 7, 30 })
                Add(cleanup, days == 0 ? "不自动清理" : $"保留 {days} 天",
                    () => Data.Save(Data.State with { Days = days })).IsChecked = Data.State.Days == days;
            menu.Items.Add(cleanup);
            if (small) Add(menu, listMode ? "切换到网格" : "切换到列表", () => { listMode = !listMode; Refresh(); });
            return menu;
        }

        private ContextMenu Organize()
        {
            var menu = new ContextMenu();
            var items = Picked;
            void Output(string label, ExportKind mode, ItemsControl? parent = null) => Add(parent ?? menu, label + "…", () =>
            {
                if (ChooseDestination("选择导出位置") is not { } directory) return;
                Queue(async () =>
                {
                    if (!items.All(Data.Entries.Contains)) throw new IOException("资料已变更，请重新选择。");
                    Notify($"正在处理 {items.Count} 件资料…");
                    var result = await Task.Run(() => Export(Data, items, mode, directory));
                    Message("已导出「" + Path.GetFileName(result) + "」");
                });
            });
            Output("按类型整理到文件夹", ExportKind.Organized);
            Output("导出副本", ExportKind.Copies);
            Output("压缩为 ZIP", ExportKind.Zip);
            Output("导出为 Markdown 清单", ExportKind.Markdown);
            if (items.All(i => i.Kind is Kind.Image or Kind.Pdf))
            {
                menu.Items.Add(new Separator());
                Output("按当前顺序合并为 PDF", ExportKind.Pdf);
                if (items.All(i => i.Kind == Kind.Pdf)) Output("逐页拆分 PDF", ExportKind.Split);
                if (items.All(i => i.Kind == Kind.Image))
                {
                    var image = new MenuItem { Header = "图片处理" };
                    menu.Items.Add(image);
                    if (items.Count > 1)
                    {
                        Output("横向拼接", ExportKind.Horizontal, image);
                        Output("纵向拼接", ExportKind.Vertical, image);
                        image.Items.Add(new Separator());
                    }
                    Output("缩小至最长边 1600 像素", ExportKind.Smaller, image);
                    Output("转换为 PNG", ExportKind.Png, image);
                    Output("转换为 JPEG", ExportKind.Jpeg, image);
                    Output("识别图片文字", ExportKind.Ocr);
                }
            }
            menu.Items.Add(new Separator());
            Add(menu, "重命名…", Rename, "F2");
            Add(menu, "存为资料组…", Group);
            if (items.Count > 1) Add(menu, "检查所选重复文件", () => Compare(true));
            return menu;
        }

        private void Compare(bool onlyChosen)
        {
            var entries = onlyChosen ? Picked : Data.Entries;
            Queue(async () =>
            {
                Message("正在比对文件内容…");
                var (found, skipped) = await Task.Run(() => Data.FindDuplicates(entries));
                Data.Duplicates = found;
                Message((found.Count > 0 ? $"发现 {found.Count} 件重复副本，请在 ••• 菜单中选择。" : "没有发现重复文件。")
                    + (skipped > 0 ? $"已跳过 {skipped} 件目录或不可读资料。" : ""));
            });
        }

        private void Copy()
        {
            if (selected.Count == 0 || Hub.Testing) return;
            Guard(() => { Clipboard.SetDataObject(Outgoing(Data, Picked), true); Notify($"已复制 {selected.Count} 件资料。"); });
        }

        private void Rename()
        {
            var ids = Ids.ToHashSet();
            if (ids.Count == 0) return;
            var first = Picked[0];
            var initial = ids.Count > 1 ? "" : first.Kind == Kind.Folder ? first.Name : Path.GetFileNameWithoutExtension(first.Name);
            var stem = Editor(ids.Count == 1 ? "重命名" : "批量重命名", ids.Count == 1
                ? "保留文件扩展名，原文件不受影响。" : "按当前顺序追加编号 01、02…，保留文件扩展名。", initial, "保存", false);
            if (stem != null) Change(() => Data.Rename(ids, stem), $"已重命名 {ids.Count} 件资料。", ids);
        }

        private void Group()
        {
            var ids = Ids.ToHashSet();
            if (ids.Count == 0) return;
            if (Editor("存为资料组", "同一组的资料可以在「资料组」里一起取用。", Picked[0].Group, "保存", false, true)?.Trim() is not { } name) return;
            if (name.Length > 80) { Notify("组名最多 80 个字符。"); return; }
            Change(() => Data.Update(ids, i => i with { Group = name }), name.Length > 0 ? $"已保存到「{name}」" : "已移出资料组");
        }

        private void Remove()
        {
            var ids = Ids.ToHashSet();
            if (ids.Count == 0) return;
            Change(() =>
            {
                var total = Data.Remove(ids, Protected(), DateTime.UtcNow);
                Notify(total == 0 ? "待办或任务预览正在使用这些资料，请先解除关联或关闭预览。" :
                    $"已移除 {total} 件，7 天内可以撤销。" + (total < ids.Count ? "已保留正在使用的资料。" : ""));
            });
        }

        private static void Undo()
        {
            if (Data.State.Bin.Count > 0) Change(() => Data.Undo(DateTime.UtcNow), "已恢复资料。");
        }

        private string? Editor(string title, string detail, string text, string confirm, bool multiline = true, bool groups = false)
        {
            bool tasks = title == "从文字提取待办";
            var editor = Ui.Input(text);
            editor.AcceptsReturn = multiline;
            editor.TextWrapping = multiline ? TextWrapping.Wrap : TextWrapping.NoWrap;
            editor.VerticalScrollBarVisibility = multiline ? ScrollBarVisibility.Auto : ScrollBarVisibility.Hidden;
            editor.VerticalContentAlignment = multiline ? VerticalAlignment.Top : VerticalAlignment.Center;
            editor.Margin = new Thickness(0);
            editor.Padding = new Thickness(multiline ? 6 : 5, multiline ? 6 : 2, 5, multiline ? 6 : 2);
            editor.Height = tasks ? double.NaN : multiline ? 166 : 24;
            editor.BorderThickness = new Thickness(1);
            var dialog = new Window
            {
                Title = title,
                Width = tasks ? 420 : 350,
                Height = tasks ? 356 : double.NaN,
                SizeToContent = tasks ? SizeToContent.Manual : SizeToContent.Height,
                ResizeMode = ResizeMode.NoResize,
                Owner = Window.GetWindow(this),
                WindowStartupLocation = WindowStartupLocation.CenterOwner,
                ShowInTaskbar = false,
                Background = Ui.Tone("#F6F5F5", "#282828")
            };
            var layout = new DockPanel { Margin = new Thickness(20) };
            FrameworkElement caption = tasks ? Line(detail, 13, Label, true) :
                Caption(groups ? "stack" : "pencil", title, 13, Rose, 15, true, 6);
            caption.Margin = new Thickness(0, 0, 0, 15);
            DockPanel.SetDock(caption, Dock.Top);
            layout.Children.Add(caption);
            var ok = Ui.Btn(confirm, () => dialog.DialogResult = true, true);
            ok.IsDefault = !multiline;
            ok.IsEnabled = !string.IsNullOrWhiteSpace(editor.Text);
            editor.TextChanged += (_, _) => ok.IsEnabled = !string.IsNullOrWhiteSpace(editor.Text);
            var cancel = Ui.Btn("取消", () => dialog.DialogResult = false);
            cancel.IsCancel = true;
            var buttons = new DockPanel { Margin = new Thickness(-3, 12, -3, -3) };
            var actions = Ui.Row(cancel, ok);
            actions.HorizontalAlignment = HorizontalAlignment.Right;
            DockPanel.SetDock(actions, Dock.Right);
            buttons.Children.Add(actions);
            if (groups)
            {
                var unlink = Ui.Btn("移出资料组", () => { editor.Clear(); dialog.DialogResult = true; });
                unlink.HorizontalAlignment = HorizontalAlignment.Left;
                buttons.Children.Add(unlink);
            }
            DockPanel.SetDock(buttons, Dock.Bottom);
            layout.Children.Add(buttons);
            if (multiline) layout.Children.Add(editor);
            else
            {
                var field = new DockPanel();
                var names = Data.Entries.Select(i => i.Group).Where(s => s.Length != 0).Distinct().Order().ToList();
                if (groups && names.Count > 0)
                {
                    Button prior = null!;
                    prior = Ui.Btn("已有分组", () =>
                    {
                        var menu = new ContextMenu();
                        foreach (string name in names) Add(menu, name, () => { editor.Text = name; editor.Focus(); });
                        OpenMenu(prior, menu);
                    });
                    prior.Content = Spaced(6, Line("已有分组", 12), Glyph("chevron.down", 10, Secondary));
                    prior.Margin = new Thickness(7, 0, 0, 0);
                    DockPanel.SetDock(prior, Dock.Right);
                    field.Children.Add(prior);
                }
                field.Children.Add(editor);
                var note = Ui.Text(detail, 11, Secondary);
                note.Margin = new Thickness(0, 14, 0, 0);
                layout.Children.Add(Ui.Col(field, note));
            }
            if (tasks) dialog.Content = layout;
            else
            {
                dialog.WindowStyle = WindowStyle.None;
                dialog.AllowsTransparency = true;
                dialog.Background = Brushes.Transparent;
                dialog.Content = new Border
                {
                    Child = layout,
                    Background = Ui.Tone("#F7F6F6", "#303030"),
                    BorderBrush = Ui.Tone("#D6D4D4", "#525151"),
                    BorderThickness = new Thickness(1),
                    CornerRadius = new CornerRadius(12)
                };
                caption.MouseLeftButtonDown += (_, e) =>
                {
                    if (e.LeftButton == MouseButtonState.Pressed) dialog.DragMove();
                };
            }
            dialog.Loaded += (_, _) => { editor.Focus(); if (!multiline) editor.SelectAll(); };
            dialog.PreviewKeyDown += (_, e) =>
            {
                if (ok.IsEnabled && e.Key == Key.Enter && Keyboard.Modifiers == ModifierKeys.Control)
                {
                    e.Handled = true;
                    dialog.DialogResult = true;
                }
            };
            return dialog.ShowDialog() == true ? editor.Text : null;
        }

        private void Edit(Item item)
        {
            if (PreviewIds.Contains(item.Id)) { Notify("请先关闭正在使用这份资料的任务预览。"); return; }
            if (Editor(item.Kind == Kind.Link ? "编辑链接" : "编辑文字", item.Name, item.Text ?? "", "保存") is { } text)
                Change(() => Data.Edit(item, text), "已保存。", [item.Id]);
        }

        private void Extract()
        {
            var sources = Picked.Where(i => i.Kind == Kind.Text).ToList();
            if (sources.Count == 0) return;
            var lines = TaskLines(string.Join("\n", sources.Select(i => i.Text)), true);
            if (lines.Length == 0) { Notify("请先选择包含待办的文字。"); return; }
            if (Editor("从文字提取待办", "每行一件事，确认后加入待办清单。", string.Join("\n", lines), "添加待办") is not { } text) return;
            if (!pinned) Hide();
            Planner.AddTasks(TaskLines(text, false), sources.Select(i => i.Id));
        }

        private void MakeTodo()
        {
            var ids = Ids;
            if (ids.Length == 0) return;
            if (!pinned) Hide();
            Planner.AddTask(ids);
        }

        private void SelectAll()
        {
            selected = rows.Select(i => i.Id).ToHashSet();
            MarkSelection();
        }

        private void MoveSelection(bool up)
        {
            var first = rows.FindIndex(i => selected.Contains(i.Id));
            var last = rows.FindLastIndex(i => selected.Contains(i.Id));
            if (first < 0) return;
            var n = up ? first - 1 : last + 2;
            if (n < 0 || n > rows.Count) return;
            Change(() => Data.Reorder(selected, n == rows.Count ? null : rows[n].Id));
            Dispatcher.BeginInvoke(() => RevealSelection(), System.Windows.Threading.DispatcherPriority.Loaded);
        }

        private void KeyAction(object sender, KeyEventArgs e)
        {
            if (Keyboard.FocusedElement is TextBox or ComboBox) return;
            var modifiers = Keyboard.Modifiers;
            if (modifiers == ModifierKeys.Control)
            {
                switch (e.Key)
                {
                    case Key.V: if (!e.IsRepeat) Paste(); break;
                    case Key.A: SelectAll(); break;
                    case Key.C: Copy(); break;
                    case Key.Z: if (!e.IsRepeat) Undo(); break;
                    case Key.O: ChooseFiles(); break;
                    case Key.F when !small: search.Focus(); search.SelectAll(); break;
                    case Key.Up: MoveSelection(true); break;
                    case Key.Down: MoveSelection(false); break;
                    default: return;
                }
            }
            else if (modifiers is ModifierKeys.None or ModifierKeys.Shift)
            {
                if (rows.Count > 0 && e.Key is Key.Left or Key.Right or Key.Up or Key.Down)
                {
                    var step = e.Key switch { Key.Left => -1, Key.Right => 1, Key.Up => -columns, _ => columns };
                    var n = rows.FindIndex(i => i.Id == lead);
                    if (n < 0) n = rows.FindIndex(i => selected.Contains(i.Id));
                    Pick(n < 0 ? 0 : Math.Clamp(n + step, 0, rows.Count - 1), modifiers);
                    RevealSelection();
                }
                else if (e.Key == Key.Escape && !small) { selected.Clear(); MarkSelection(); }
                else if (Picked.FirstOrDefault() is { } item)
                {
                    switch (e.Key)
                    {
                        case Key.Space: if (!e.IsRepeat) Preview(item); break;
                        case Key.Enter: if (!e.IsRepeat) Open(item.Id); break;
                        case Key.Delete: if (!e.IsRepeat) Remove(); break;
                        case Key.F2: Rename(); break;
                        default: return;
                    }
                }
                else return;
            }
            else return;
            e.Handled = true;
        }
    }
}
