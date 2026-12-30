using System.Windows.Input;
using System.Windows.Markup;

namespace Darling;

internal static partial class Planner
{
    private static readonly Dictionary<Guid, Window> pins = [];
    private static readonly Dictionary<TextBox, (Note Note, Action Sync)> editors = [];
    private static readonly string[] Papers = ["角", "糖", "羽毛", "鹤望兰"];
    private static readonly string[] PaperColors = ["#FFF3F1", "#FFF9DE", "#EBF8F6", "#F5F0FF"];
    private static Action? refreshNotes;
    private static Note? selectedNote, draftPin;
    private static string noteQuery = "";
    private static int scope;
    private static (int Scope, string Query, Note? Note)? previousSearch;
    private static readonly List<(Note Note, int Index, Entry? Event, Item? Task)> removed = [];

    public static FrameworkElement Settings()
    {
        var section = Ui.Col(Ui.Heading("备忘录"),
            Ui.Check("检查英文拼写", book.Spell, value =>
            {
                book.Spell = value;
                foreach (var editor in editors.Keys.ToArray()) editor.SpellCheck.IsEnabled = value;
                Save();
            }),
            Ui.Text("使用 Windows 的英语词典，右键查看建议。仅标记疑似错词，保留原文。", 13, Ui.Muted),
            Ui.Check("删除或清空备忘时确认", book.ConfirmDeletion, value => { book.ConfirmDeletion = value; Save(); }));
        if (error != null)
        {
            section.Children.Add(Ui.Text(error, 13, Ui.Red));
            if (!blocked) section.Children.Add(Small("重试保存", () => { if (Save()) Hub.Go("设置"); }));
        }
        section.IsEnabled = !blocked;
        return Ui.Card(section);
    }
    private static void GoNote(Guid id)
    {
        if (book.Notes.FirstOrDefault(n => n.Id == id) is not Note note) return;
        if (!ShowNote(note))
        {
            previousSearch = (scope, noteQuery, selectedNote);
            scope = 0;
            noteQuery = "";
        }
        selectedNote = note;
        Hub.Go("备忘录");
    }
    private static bool ShowNote(Note n) => (scope == 0 || (scope == 1 ? n.Star : n.Pinned)) &&
        (Matches(n.Text, noteQuery) || Matches(n.Link, noteQuery));
    private static void UpdateNote(Note n, TextBox? origin = null, bool content = true)
    {
        if (content) n.Edited = DateTime.Now;
        if (n.HasContent && !book.Notes.Contains(n))
        {
            book.Notes.Insert(0, n);
            if (draftPin == n) draftPin = null;
            selectedNote ??= n;
        }
        if (n.Event is Entry e)
        {
            e.Title = n.Title;
            e.Link = n.Link;
            if (Linked(e) is Item task) task.Title = e.Title;
            refreshCalendar?.Invoke();
            refreshTasks?.Invoke();
            DrawReminders();
        }
        if (book.Notes.Contains(n)) Changed();
        foreach (var (box, editor) in editors.ToList())
            if (editor.Note == n && box != origin) editor.Sync();
        refreshNotes?.Invoke();
    }
    private static void RemoveNote(Note n)
    {
        if (!book.Notes.Contains(n)) return;
        var e = n.Event;
        removed.Add((n, book.Notes.IndexOf(n), e, e != null ? Linked(e) : null));
        if (removed.Count > 10) removed.RemoveAt(0);
        if (e != null) Detach(e);
        book.Notes.Remove(n);
        if (selectedNote == n) selectedNote = book.Notes.FirstOrDefault(ShowNote);
        Save();
    }
    private static bool DeleteNote(Note n)
    {
        if (!book.Notes.Contains(n)) return false;
        var before = (n.Text, n.Link);
        if (book.ConfirmDeletion && !Ui.Confirm("确定删除「" + Shorten(n.Title, 32) + "」？" +
            (n.Event == null ? "" : "关联的日程和提醒也会删除。") + (n.Link == null ? "" : "原始附件会保留。")))
            return false;
        if ((n.Text, n.Link) != before) return false;
        RemoveNote(n);
        if (pins.TryGetValue(n.Id, out var pin)) pin.Dispatcher.BeginInvoke(() => { if (pins.ContainsKey(n.Id)) pin.Close(); });
        DrawReminders();
        refreshNotes?.Invoke();
        refreshCalendar?.Invoke();
        refreshTasks?.Invoke();
        return true;
    }
    private static void UndoNote()
    {
        if (removed.Count == 0 || blocked) return;
        var (note, index, e, task) = removed[^1];
        removed.RemoveAt(removed.Count - 1);
        book.Notes.Insert(Math.Min(index, book.Notes.Count), note);
        if (e != null)
        {
            // Reuse the detached checklist (and its cargo) if still available.
            if (task?.EventId != null || task == null || !book.Tasks.Contains(task)) task = null;
            Attach(e, task);
        }
        Save();
        if (note.Pinned) Pin(note, false);
        DrawReminders();
        if (!Hub.Testing) GoNote(note.Id);
    }
    public static void Sticky()
    {
        if (blocked) { Ui.Info(error!); return; }
        draftPin ??= new Note();
        Pin(draftPin);
    }
    private static void Pin(Note n, bool focus = true)
    {
        if (pins.TryGetValue(n.Id, out var old))
        {
            if (focus && !hidden)
            {
                Hub.FollowDesktop(old, true);
                if (old.WindowState == WindowState.Minimized) old.WindowState = WindowState.Normal;
                old.Activate();
            }
            return;
        }
        if (!n.HasContent)
        {
            if (draftPin != null && draftPin != n) { Pin(draftPin); return; }
            draftPin = n;
        }
        var pet = Hub.PetBounds;
        var place = n.Left.HasValue && n.Top.HasValue ? new Rect(n.Left.Value, n.Top.Value, n.Width, n.Height) : pet;
        var area = Hub.WorkArea(place);
        var pin = new Window
        {
            Title = "02  ·  桌面便签",
            Width = Math.Clamp(n.Width, 302, Math.Max(302, area.Width)),
            Height = Math.Clamp(n.Height, 214, Math.Max(214, area.Height)),
            MinWidth = 302,
            MinHeight = 214,
            Topmost = false,
            ShowActivated = focus,
            ShowInTaskbar = false,
            WindowStyle = WindowStyle.ToolWindow,
            ResizeMode = ResizeMode.CanResizeWithGrip,
            FontFamily = new FontFamily("Microsoft YaHei UI")
        };
        double shift = (pins.Count % 6) * 22;
        double nearPet = pet.Left - pin.Width - 10 > area.Left ? pet.Left - pin.Width - 10 : pet.Right + 10;
        pin.Left = Math.Clamp(n.Left ?? nearPet + shift, area.Left, Math.Max(area.Left, area.Right - pin.Width));
        pin.Top = Math.Clamp(n.Top ?? pet.Top + shift, area.Top, Math.Max(area.Top, area.Bottom - pin.Height));
        pins.Add(n.Id, pin);
        n.Pinned = true;
        var paper = Paper(n, pin, focus);
        pin.Content = paper;
        pin.Background = paper.Background;
        void Position()
        {
            if (!pin.IsLoaded || pin.WindowState != WindowState.Normal) return;
            n.Left = pin.Left;
            n.Top = pin.Top;
            n.Width = pin.ActualWidth;
            n.Height = pin.ActualHeight;
            if (n.HasContent) Changed();
        }
        pin.LocationChanged += (_, _) => Position();
        pin.SizeChanged += (_, _) => Position();
        pin.Closing += (_, args) =>
        {
            if (quitting || !book.Notes.Contains(n)) return;
            if (paper.Tag is Func<bool> finish && !finish()) { args.Cancel = true; return; }
            if (!book.Notes.Contains(n)) return;
            Position();
            n.Pinned = false;
            if (!Save()) { n.Pinned = true; args.Cancel = true; Ui.Info(error!); }
        };
        pin.Closed += (_, _) =>
        {
            pins.Remove(n.Id);
            if (quitting) return;
            if (draftPin == n) { draftPin = null; n.Pinned = false; }
            if (book.Notes.Contains(n)) UpdateNote(n, content: false);
        };
        if (!hidden) pin.Show();
        UpdateNote(n, content: false);
    }

    private static Border Paper(Note n, Window? pin, bool focus)
    {
        var box = Ui.Input(n.Text);
        box.Language = XmlLanguage.GetLanguage("en-US");
        box.SpellCheck.IsEnabled = book.Spell;
        box.AcceptsReturn = true;
        box.TextWrapping = TextWrapping.Wrap;
        box.VerticalScrollBarVisibility = ScrollBarVisibility.Auto;
        box.VerticalContentAlignment = VerticalAlignment.Top;
        box.FontSize = pin == null ? 16 : 15;
        box.Background = Brushes.Transparent;
        box.BorderThickness = new Thickness(0);
        box.Padding = new Thickness(6);
        box.AllowDrop = true;
        var actions = Ui.Wrap();
        var tools = Ui.Wrap();
        var attachment = Small("", () => { if (n.Link != null) Open(n.Link); });
        attachment.HorizontalContentAlignment = HorizontalAlignment.Left;
        var counter = Line("", color: Ui.Muted, size: 11);
        var bottom = Dock(counter, right: pin == null ? null : Line("Ctrl + Enter 保存并关闭", color: Ui.Muted, size: 11));
        var footer = Ui.Col(attachment, tools, bottom);
        var hint = Line("点击这里，写下你的想法…", color: Ui.Muted, size: 14);
        hint.Margin = new Thickness(10, 11, 0, 0);
        hint.VerticalAlignment = VerticalAlignment.Top;
        hint.IsHitTestVisible = false;
        var writing = new Grid();
        writing.Children.Add(box);
        writing.Children.Add(hint);
        var panel = Ui.Card(Dock(writing, top: actions, bottom: footer), pin == null ? 12 : 3);
        if (pin != null) { panel.Margin = new Thickness(0); panel.CornerRadius = new CornerRadius(0); }
        bool syncing = false, composing = false, pending = false, confirming = false;
        string prior = n.Text;

        void SetLink(string? value)
        {
            var target = value == null ? null : Link(value);
            if (!string.IsNullOrWhiteSpace(value) && target == null) { Ui.Info("请选择本地文件或填写完整网址。"); return; }
            if (target == null && string.IsNullOrWhiteSpace(box.Text) && n.Link != null)
            {
                DeleteNote(n);
                return;
            }
            n.Link = target;
            if (!string.IsNullOrWhiteSpace(box.Text) || target != null) n.Text = box.Text;
            UpdateNote(n);
        }
        void ScheduleNote()
        {
            if (string.IsNullOrWhiteSpace(n.Text) && n.Event == null) { Ui.Info("请先在备忘中写下标题。"); return; }
            Edit(n.Event ?? new Entry { NoteId = n.Id, Start = DateTime.Now.AddMinutes(30), Title = n.Title, Link = n.Link });
            Sync();
        }
        var star = Small("", () => { n.Star = !n.Star; UpdateNote(n, content: false); }, "收藏");
        var style = Small("", () => { n.Paper = (n.Paper + 1) % 4; UpdateNote(n, content: false); }, "切换纸张样式");
        var pinButton = Small("", () => { if (pins.TryGetValue(n.Id, out var p)) p.Close(); else Pin(n); });
        var remove = Small("删除", () => DeleteNote(n));
        var reminderBtn = Small("", () => { });
        reminderBtn.Click += (_, _) => ScheduleNote();
        actions.Children.Add(style);
        actions.Children.Add(star);
        actions.Children.Add(pinButton);
        actions.Children.Add(remove);
        if (pin != null) actions.Children.Add(Small("备忘录", () => { if (n.HasContent) GoNote(n.Id); else Hub.Go("备忘录"); }));
        var fileButton = Small("文件", () => { if (ChooseFile() is string f) SetLink(f); }, "右键可选文件夹");
        Menu(fileButton, Option("关联文件夹", () => { if (ChooseFolder() is string f) SetLink(f); }));
        tools.Children.Add(fileButton);
        tools.Children.Add(Small("链接", () =>
        {
            if (Ui.Prompt("关联资料", "网页地址或文件路径，清空可取消关联", n.Link ?? "") is string link) SetLink(link);
        }));
        tools.Children.Add(reminderBtn);
        if (Connect.DraftEnabled) tools.Children.Add(Small("日程草稿", () => Connect.Draft(n.Text)));
        Menu(attachment, Option("取消关联", () => SetLink(null)));
        void UpdateTools()
        {
            WordCount();
            style.Content = new[] { "◆  ", "●  ", "◇  ", "✿  " }[n.Paper] + Papers[n.Paper];
            star.Content = n.Star ? "★" : "☆";
            pinButton.Content = n.Pinned ? "收回" : "钉到桌面";
            remove.IsEnabled = n.HasContent;
            reminderBtn.Content = n.Event == null ? "关联日历" : "编辑日程";
            if (n.Event is Entry e)
            {
                var when = e.Next(DateTime.Today);
                reminderBtn.Content = $"{when:M/d} " + (e.AllDay ? "全天" : when.ToString("HH:mm")) +
                    (e.IsDone(when) ? " ✓" : e.Offsets.Count == 0 ? " 不提醒" : "");
                reminderBtn.ToolTip = "编辑日程，右键在日历中查看";
                Menu(reminderBtn, Option("在日历中查看", () => GoDay(when)));
            }
            else { reminderBtn.ContextMenu = null; reminderBtn.ToolTip = null; }
            panel.Background = Ui.Brush(PaperColors[n.Paper]);
            if (pin != null) pin.Background = panel.Background;
            attachment.Visibility = n.Link == null ? Visibility.Collapsed : Visibility.Visible;
            attachment.Content = Line("↗  " + n.Link, color: Ui.Red, size: 12);
            attachment.ToolTip = n.Link;
        }
        void Sync()
        {
            if (!composing && box.Text != n.Text)
            {
                syncing = true;
                pending = false;
                box.Text = prior = n.Text;
                syncing = false;
            }
            UpdateTools();
        }
        void Commit()
        {
            if (syncing || composing) return;
            if (string.IsNullOrWhiteSpace(box.Text) && n.Link == null)
            {
                if (book.Notes.Contains(n))
                {
                    if (prior.StartsWith(n.Text, StringComparison.Ordinal) && prior.Length > n.Text.Length)
                    {
                        n.Text = prior;
                        UpdateNote(n, box);
                    }
                    pending = true;
                }
                return;
            }
            pending = false;
            if (n.Text == box.Text) return;
            if (!prior.StartsWith(box.Text, StringComparison.Ordinal)) prior = box.Text;
            bool first = !n.HasContent;
            n.Text = box.Text;
            UpdateNote(n, box);
            if (first) UpdateTools();
        }
        bool Finish()
        {
            if (composing || confirming) return false;
            if (!pending) return true;
            confirming = true;
            bool removed = DeleteNote(n);
            confirming = false;
            if (!removed) Sync();
            return removed;
        }
        panel.Tag = (Func<bool>)Finish;
        void WordCount()
        {
            hint.Visibility = box.Text.Length == 0 && !box.IsKeyboardFocused ? Visibility.Visible : Visibility.Collapsed;
            counter.Text = pending ? "已清空 · Esc 确认" : !n.HasContent ? "新备忘" :
                $"{new System.Globalization.StringInfo(box.Text).LengthInTextElements} 字";
        }
        box.TextChanged += (_, _) => { Commit(); WordCount(); };
        box.GotKeyboardFocus += (_, _) => WordCount();
        TextCompositionManager.AddPreviewTextInputStartHandler(box, (_, _) => composing = true);
        TextCompositionManager.AddPreviewTextInputHandler(box, (_, _) =>
        {
            composing = false;
            box.Dispatcher.BeginInvoke(Commit);
        });
        box.LostKeyboardFocus += (_, _) =>
        {
            composing = false;
            if (!pending) Commit();
            else if (!quitting && !confirming) Finish();
            WordCount();
        };
        box.PreviewDragOver += (_, e) =>
        {
            if (e.Data.GetDataPresent(DataFormats.FileDrop)) { e.Effects = DragDropEffects.Link; e.Handled = true; }
        };
        box.PreviewDrop += (_, e) =>
        {
            if (e.Data.GetData(DataFormats.FileDrop) is string[] { Length: > 0 } files) { e.Handled = true; SetLink(files[0]); }
        };
        panel.PreviewKeyDown += (_, e) =>
        {
            if (composing || e.IsRepeat || e.Key == Key.ImeProcessed) return;
            bool submit = e.Key == Key.Enter && Keyboard.Modifiers == ModifierKeys.Control;
            bool escape = e.Key == Key.Escape && Keyboard.Modifiers == ModifierKeys.None;
            if (!submit && !escape) return;
            if (pin != null && escape && pending) { e.Handled = true; Finish(); }
            else if (pin != null && (submit || !n.HasContent)) { e.Handled = true; pin.Close(); }
            else if (pin == null && Finish()) { e.Handled = true; Keyboard.ClearFocus(); }
        };
        box.Loaded += (_, _) => { editors[box] = (n, Sync); if (focus) box.Focus(); };
        box.Unloaded += (_, _) => editors.Remove(box);
        UpdateTools();
        return panel;
    }

    public static FrameworkElement Notes()
    {
        var input = Ui.Input(noteQuery);
        input.ToolTip = "搜索正文、文件或链接  ·  Ctrl + F";
        var filters = Choice(["全部", "收藏", "已固定"], scope, 82);
        var list = Ui.Col();
        var paper = new ContentControl
        {
            HorizontalContentAlignment = HorizontalAlignment.Stretch,
            VerticalContentAlignment = VerticalAlignment.Stretch
        };
        var undo = Small("撤销删除", UndoNote, "Ctrl + Alt + Z");
        var back = Small("返回筛选", () =>
        {
            if (previousSearch is not { } old) return;
            (scope, noteQuery, selectedNote) = old;
            previousSearch = null;
            Hub.Go("备忘录");
        });
        Note? showing = null;
        void Refresh(bool focus = false)
        {
            list.Children.Clear();
            back.Visibility = previousSearch == null ? Visibility.Collapsed : Visibility.Visible;
            undo.IsEnabled = removed.Count > 0;
            var rows = book.Notes.Where(ShowNote).OrderByDescending(n => n.Star).ThenByDescending(n => n.Edited).ToList();
            foreach (var n in rows)
            {
                string prefix = (n.Star ? "★ " : "") + (n.Pinned ? "◆ " : "") + (n.Event != null ? "◷ " : "");
                string detail = n.Text.Trim().ReplaceLineEndings(" ");
                int hit = detail.IndexOf(noteQuery.Trim(), StringComparison.CurrentCultureIgnoreCase);
                if (hit > 0) detail = "…" + detail[Math.Max(0, hit - 6)..];
                else if (n.Link != null && (hit < 0 || string.IsNullOrWhiteSpace(detail))) detail = n.Link;
                else detail = n.Text.Split(['\r', '\n'], StringSplitOptions.RemoveEmptyEntries |
                    StringSplitOptions.TrimEntries).Skip(1).FirstOrDefault() ?? n.Link ?? n.Edited.ToString("M月d日  HH:mm");
                var row = Small("", () => { selectedNote = n; Refresh(true); });
                row.Content = Ui.Col(Line(prefix + n.Title, true), Line(detail, color: Ui.Muted, size: 12));
                row.Background = selectedNote == n ? Ui.Pale : Brushes.Transparent;
                row.HorizontalContentAlignment = HorizontalAlignment.Stretch;
                Menu(row, Option(n.Star ? "取消收藏" : "收藏", () => { n.Star = !n.Star; UpdateNote(n, content: false); }),
                    Option(n.Pinned ? "从桌面收回" : "钉到桌面", () => { if (pins.TryGetValue(n.Id, out var p)) p.Close(); else Pin(n); }),
                    Option("删除", () => DeleteNote(n)));
                list.Children.Add(row);
            }
            if (rows.Count == 0) list.Children.Add(Label(book.Notes.Count == 0 ? "还没有备忘" : "没有匹配的备忘"));
            if (showing == selectedNote && paper.Content != null) return;
            showing = selectedNote;
            paper.Content = showing == null ? Ui.Card(Ui.Text("新建备忘，或选择左侧的记录。", 14, Ui.Muted)) : Paper(showing, null, focus);
        }
        void NewNote() { selectedNote = new Note(); Refresh(true); }
        void Search()
        {
            previousSearch = null;
            scope = filters.SelectedIndex;
            noteQuery = input.Text;
            selectedNote = book.Notes.Where(ShowNote).OrderByDescending(n => n.Star).ThenByDescending(n => n.Edited).FirstOrDefault();
            Refresh();
        }
        filters.SelectionChanged += (_, _) => Search();
        input.TextChanged += (_, _) => Search();
        var sidebar = Ui.Card(Dock(Ui.Scroll(list), top: Ui.Col(Label("搜索  ·  Ctrl + F"), Dock(input, right: filters))), 6);
        var page = Page("备忘录", Ui.Row(back, undo, Small("新建便签", Sticky), Ui.Btn("＋ 新建备忘", NewNote, true)),
            Split(sidebar, paper, .36));
        page.PreviewKeyDown += (_, e) =>
        {
            if (Keyboard.Modifiers == (ModifierKeys.Control | ModifierKeys.Alt) && e.Key == Key.Z) UndoNote();
            else if (Keyboard.Modifiers == ModifierKeys.Control && e.Key == Key.F) { input.Focus(); input.SelectAll(); }
            else if (Keyboard.Modifiers == ModifierKeys.Control && e.Key == Key.N) NewNote();
            else return;
            e.Handled = true;
        };
        void Draw() => Refresh();
        refreshNotes = Draw;
        page.Unloaded += (_, _) => { if (refreshNotes == Draw) refreshNotes = null; };
        selectedNote ??= book.Notes.FirstOrDefault(ShowNote) ?? new Note();
        Refresh();
        return page;
    }
}
