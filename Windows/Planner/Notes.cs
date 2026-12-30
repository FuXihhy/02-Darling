using System.Windows.Input;
using System.Windows.Markup;

namespace Darling;

internal static partial class Planner
{
    private static readonly Dictionary<Guid, Window> pins = [];
    private static readonly Dictionary<TextBox, (Note Note, Action Sync)> editors = [];
    private static readonly string[] Papers = ["角", "糖", "羽毛", "鹤望兰"];
    private static Action? refreshNotes;
    private static Note? selectedNote, draftPin;
    private static string noteQuery = "";
    private static int scope;
    private static (int Scope, string Query, Note? Note)? previousSearch;
    private static readonly List<(Note Note, int Index, Entry? Event, Guid? TaskId)> removed = [];
    private static void RefreshLinkedNote(Entry entry)
    {
        if (entry.NoteId is not Guid id) return;
        foreach (var editor in editors.Values.ToArray())
            if (editor.Note.Id == id) editor.Sync();
        refreshNotes?.Invoke();
    }

    public static FrameworkElement Settings()
    {
        var section = Ui.Col(Ui.Heading("备忘录"),
            Ui.Switch("检查英文拼写", book.Spell, value =>
            {
                book.Spell = value;
                foreach (var editor in editors.Keys.ToArray()) editor.SpellCheck.IsEnabled = value;
                Save();
            }),
            Ui.Text("使用 Windows 的英语词典，右键查看建议。仅标记疑似错词，保留原文。", 13, Ui.Muted),
            Ui.Switch("删除或清空备忘时确认", book.ConfirmDeletion, value => { book.ConfirmDeletion = value; Save(); }));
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
        removed.Add((n, book.Notes.IndexOf(n), e, e?.Task == true ? Linked(e)?.Id : null));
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
        var (note, index, e, taskId) = removed[^1];
        removed.RemoveAt(removed.Count - 1);
        book.Notes.Insert(Math.Min(index, book.Notes.Count), note);
        if (e != null)
        {
            // The event and task IDs survive a save/reload even when the detached
            // checklist has a new object instance. Never displace a newer link.
            var task = taskId.HasValue ? book.Tasks.FirstOrDefault(t => t.Id == taskId && t.EventId == null) : null;
            if (task != null) task.Done = e.IsDone(e.Next(DateTime.Today));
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
            WindowStyle = WindowStyle.None,
            ResizeMode = ResizeMode.CanResize,
            FontFamily = new FontFamily("Microsoft YaHei UI")
        };
        System.Windows.Shell.WindowChrome.SetWindowChrome(pin, new System.Windows.Shell.WindowChrome
        {
            CaptionHeight = 0,
            ResizeBorderThickness = new Thickness(4),
            CornerRadius = new CornerRadius(),
            GlassFrameThickness = new Thickness(),
            UseAeroCaptionButtons = false
        });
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

    private static Border Paper(Note n, Window? pin, bool focus, Action? cancelDraft = null)
    {
        var box = Ui.Input(n.Text);
        box.Language = XmlLanguage.GetLanguage("en-US");
        box.SpellCheck.IsEnabled = book.Spell;
        box.AcceptsReturn = true;
        box.TextWrapping = TextWrapping.Wrap;
        box.VerticalScrollBarVisibility = ScrollBarVisibility.Auto;
        var floating = pin != null;
        var editor = Field(box, "", floating ? 15 : 16);
        box.AllowDrop = true;
        box.VerticalContentAlignment = VerticalAlignment.Top;
        box.Padding = new Thickness(0);
        var attachment = Plain(new Border(), () => { if (n.Link != null) Open(n.Link); }, "打开关联资料");
        attachment.HorizontalContentAlignment = HorizontalAlignment.Stretch;
        var unlink = Symbol("remove", () => { }, "移除关联", Secondary, 13, 21);
        var attached = Dock(attachment, right: unlink);
        var caption = Caption("", 11, Secondary);
        var counter = Caption("", 10.5, Secondary);
        var warn = ActionText("", () => { }, Accent, 10.5);
        var hint = Caption("点击这里，写下你的想法…", floating ? 15 : 16, Secondary);
        hint.Margin = new Thickness(5, 2, 0, 0);
        hint.VerticalAlignment = VerticalAlignment.Top;
        hint.IsHitTestVisible = false;
        var writing = new Grid();
        var water = new Border
        {
            HorizontalAlignment = HorizontalAlignment.Right,
            VerticalAlignment = VerticalAlignment.Bottom,
            Opacity = Ui.Dark ? .12 : .09,
            IsHitTestVisible = false,
            RenderTransformOrigin = new Point(.5, .5),
            RenderTransform = new RotateTransform(-11),
            Margin = new Thickness(0, 0, 5, 7)
        };
        writing.SizeChanged += (_, args) => water.Height = water.Width = Math.Min(floating ? 61 : 104, args.NewSize.Height * .48);
        writing.Children.Add(water);
        writing.Children.Add(Space((FrameworkElement)editor, 3, 0, 1));
        writing.Children.Add(hint);
        var top = Ui.Row();
        var actions = Ui.Row();
        var tools = Ui.Row();
        var header = Dock(new Border(), left: top, right: actions);
        header.Background = Brushes.Transparent;
        if (pin != null) header.MouseLeftButtonDown += (_, args) =>
        {
            if (args.ButtonState == MouseButtonState.Pressed && !args.Handled) { args.Handled = true; pin.DragMove(); }
        };
        var foot = Ui.Col();
        var show = Symbol("link", () => GoNote(n.Id), "打开备忘录", BodyInk, 15, 19);
        if (floating)
        {
            var shortcut = Caption("Ctrl  Return 保存并关闭", 11, Ui.Tone("#93908F", "#A4A3A7"));
            foot.Children.Add(Space(Dock(warn, right: shortcut), 0, 5, 0, 2));
        }
        foot.Children.Add(attached);
        int gap = floating ? 6 : 9;
        var hair = Ui.Tone("#22111111", "#29FFFFFF");
        var topLine = Rule();
        var bottomLine = Rule();
        topLine.Background = bottomLine.Background = hair;
        foot.Children.Add(Space(bottomLine, 0, gap, 0, gap));
        foot.Children.Add(Dock(new Border(), left: tools, right: floating ? show : counter));
        var paper = Dock(writing, top: Ui.Col(header, Space(topLine, 0, gap, 0, gap)), bottom: foot);
        paper.Margin = floating ? new Thickness(14, 8, 12, 7) : new Thickness(23, 16, 16, 16);
        var rim = new Border
        {
            Width = floating ? 4 : 7,
            HorizontalAlignment = HorizontalAlignment.Left,
            CornerRadius = floating ? new CornerRadius(0) : new CornerRadius(10, 0, 0, 10),
            Margin = new Thickness(-1)
        };
        var frame = new Grid();
        frame.Children.Add(paper);
        frame.Children.Add(rim);
        var panel = Tile(frame, null, floating ? 0 : 13);
        panel.AllowDrop = true;
        panel.BorderThickness = new Thickness(1);
        panel.MouseLeftButtonDown += (_, args) => { if (!args.Handled) box.Focus(); };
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
            Edit(n.Event ?? new Entry { NoteId = n.Id, Start = DateTime.Now.AddMinutes(30), Title = n.Title, Link = n.Link }, compact: true);
            Sync();
        }
        unlink.Click += (_, _) => SetLink(null);
        var style = Plain(new Border(), () => { }, "纸张样式");

        top.Children.Add(style);
        if (!floating) top.Children.Add(Space(caption, 12));
        var star = Symbol("bookmark", () => { n.Star = !n.Star; UpdateNote(n, content: false); }, "收藏", BodyInk, 15, 23);
        var pinButton = Symbol("pin", () => { if (pins.TryGetValue(n.Id, out var w)) w.Close(); else Pin(n); }, "钉到桌面", BodyInk, 15, 23);
        var remove = Symbol("trash", () => DeleteNote(n), "删除备忘", BodyInk, 15, 23);
        var reminderBtn = Plain(new Border(), () => { }, "设置日历提醒");
        actions.Children.Add(star);
        actions.Children.Add(Space(pinButton, 4));
        if (!floating) actions.Children.Add(Space(remove, 4));
        var clip = Symbol("paperclip", () => { }, "关联文件或链接，也可拖到纸页边缘", BodyInk, 15, 20);
        clip.Click += (_, _) => Popover(clip, close =>
        {
            var input = Ui.Input(n.Link ?? "");
            input.ToolTip = "https://";
            var message = Caption("", 11, Accent);
            void Apply()
            {
                if (Link(input.Text) == null) { message.Text = "请填写含域名的完整网址，或选择本地文件。"; return; }
                close();
                SetLink(input.Text);
            }
            var file = Ui.Btn("选取文件…", () => { close(); if (ChooseFile() is string filePath) SetLink(filePath); });
            var folder = ActionText("文件夹…", () => { close(); if (ChooseFolder() is string path) SetLink(path); });
            var save = Ui.Btn("保存链接", Apply, true);
            save.IsEnabled = !string.IsNullOrWhiteSpace(input.Text);
            input.TextChanged += (_, _) => { message.Text = ""; save.IsEnabled = !string.IsNullOrWhiteSpace(input.Text); };
            input.PreviewKeyDown += (_, args) => { if (args.Key == Key.Enter) { args.Handled = true; Apply(); } };
            var form = Ui.Col(Caption("关联资料", 13, BodyInk, true), Space(input, 0, 9, 0, 3), message,
                Dock(new Border(), left: Ui.Row(file, folder), right: save));
            form.Width = 270;
            input.Loaded += (_, _) => { input.Focus(); input.SelectAll(); };
            return form;
        });
        tools.Children.Add(clip);
        tools.Children.Add(Space(reminderBtn, 11));
        if (Connect.DraftEnabled) tools.Children.Add(Space(Plain(Ui.Icon("sparkles", 14, BodyInk), () => Connect.Draft(n.Text), "生成日程草稿"), 10));
        Menu(attachment, Option("取消关联", () => SetLink(null)));
        int lastStyle = -1;
        style.Click += (_, _) => Popover(style, close => PaperStyles(n.Paper, i =>
        {
            close(); n.Paper = i;
            UpdateNote(n, content: false);
            UpdateTools();
        }));
        reminderBtn.Click += (_, _) => ScheduleNote();
        warn.Click += (_, _) => { if (!blocked) Save(); UpdateTools(); };
        void UpdateTools()
        {
            WordCount();
            var ink = Ui.Brush(InkColors[n.Paper]);
            if (lastStyle != n.Paper)
            {
                panel.Background = Ui.Brush(PaperColors[n.Paper]);
                rim.Background = Rim(n.Paper);
                panel.BorderBrush = Rim(n.Paper, "36");
                if (pin != null) pin.Background = panel.Background;
                style.Content = Tile(Ui.Row(Motif(n.Paper, 21), Space(Caption(Papers[n.Paper], 12, ink, true), 5, 0, 5),
                    Icon("down", 10, ink)), Rim(n.Paper, "1F"), 14, new Thickness(9, 3, 9, 3));
                water.Child = new Viewbox { Child = Motif(n.Paper, floating ? 61 : 104) };
                lastStyle = n.Paper;
            }
            warn.Visibility = error == null ? Visibility.Collapsed : Visibility.Visible;
            warn.ToolTip = error;
            warn.Content = Caption(blocked ? "无法保存" : "保存失败 · 重试", 10, ink);
            star.Content = Icon(n.Star ? "bookmark.fill" : "bookmark", 15, n.Star ? ink : BodyInk);
            star.ToolTip = n.Star ? "取消收藏" : "收藏";
            pinButton.Content = Icon(n.Pinned ? "unpin" : "pin", 15, BodyInk);
            pinButton.ToolTip = n.Pinned ? "收回便签，保留备忘" : "钉到桌面";
            show.IsEnabled = n.HasContent;
            remove.Visibility = n.HasContent ? Visibility.Visible : Visibility.Collapsed;
            bool needsTitle = n.Event == null && string.IsNullOrWhiteSpace(n.Text);
            reminderBtn.IsEnabled = !needsTitle;
            reminderBtn.Content = Ui.Row(Icon("bell", 14, BodyInk), Space(Caption(needsTitle ? "写下标题后可提醒" : "提醒", 12), 7));
            if (n.Event is Entry e)
            {
                var when = e.Next(DateTime.Today);
                bool finished = e.IsDone(when);
                string text = $"{when:M月d日} " + (e.AllDay ? "全天" : when.ToString("HH:mm")) +
                    (finished ? " 已完成" : e.Offsets.Count == 0 ? " 不提醒" : "");
                reminderBtn.Content = Ui.Row(Icon(finished ? "done" : e.Offsets.Count > 0 ? "bell.fill" : "calendar", 14,
                    finished ? Ui.Tone("#30B75E", "#30D158") : e.Offsets.Count > 0 ? ink : Secondary), Space(Caption(text, 12), 6));
                reminderBtn.ToolTip = "编辑日程，右键在日历中查看";
                Menu(reminderBtn, Option("在日历中查看", () => GoDay(when)));
            }
            else { reminderBtn.ContextMenu = null; reminderBtn.ToolTip = needsTitle ? "首个非空行是标题，写下后可设置提醒" : "设置日历提醒"; }
            attached.Visibility = n.Link == null ? Visibility.Collapsed : Visibility.Visible;
            attachment.Content = Dock(Caption(n.Link ?? "", 12, Blue), left: Space(Icon("link", 12, Blue), 0, 0, 6));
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
            if (first || n.Event != null || !reminderBtn.IsEnabled) UpdateTools();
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
            caption.Text = n.HasContent ? n.Edited.ToString("M月d日 HH:mm") : "新备忘";
            hint.Text = book.Notes.Contains(n) ? "写点什么…" : "点击这里，写下你的想法…";
            counter.Text = pending ? "已清空 · Esc 确认" : !n.HasContent ? (box.IsKeyboardFocused ? "Esc 取消" : "0 字") :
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
        panel.PreviewDragOver += (_, e) =>
        {
            if (e.Data.GetDataPresent(DataFormats.FileDrop)) { e.Effects = DragDropEffects.Link; e.Handled = true; }
        };
        panel.PreviewDrop += (_, e) =>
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
            else if (pin == null && Finish()) { e.Handled = true; if (!n.HasContent) cancelDraft?.Invoke(); Keyboard.ClearFocus(); }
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
        var count = Caption("", 12, Secondary);
        var list = Ui.Col();
        var paper = new ContentControl
        {
            HorizontalContentAlignment = HorizontalAlignment.Stretch,
            VerticalContentAlignment = VerticalAlignment.Stretch
        };
        var undo = Symbol("redo", UndoNote, "撤销删除备忘  ·  Ctrl + Alt + Z", BodyInk, 15);
        var back = ActionText("返回筛选", () =>
        {
            if (previousSearch is not { } old) return;
            (scope, noteQuery, selectedNote) = old;
            if (selectedNote == null || !book.Notes.Contains(selectedNote) || !ShowNote(selectedNote))
                selectedNote = book.Notes.FirstOrDefault(ShowNote);
            previousSearch = null;
            Hub.Go("备忘录");
        });
        Note? showing = null, beforeDraft = null;
        var segments = new Border();
        bool changing = false;
        void Clear()
        {
            scope = 0;
            noteQuery = "";
            previousSearch = null;
            Hub.Go("备忘录");
        }
        void CancelDraft()
        {
            selectedNote = beforeDraft != null && book.Notes.Contains(beforeDraft) ? beforeDraft : book.Notes.FirstOrDefault(ShowNote);
            beforeDraft = null;
            Refresh();
        }
        void UpdatePicker() => segments.Child = Ui.Segments(["全部", "收藏", "已固定"], scope, i => { scope = i; Find(); });
        void Refresh(bool focus = false)
        {
            list.Children.Clear();
            if (selectedNote is Note current && book.Notes.Contains(current) && !ShowNote(current))
            {
                if (!Matches(current.Text, noteQuery) && !Matches(current.Link, noteQuery) || beforeDraft != null)
                {
                    previousSearch = (scope, noteQuery, beforeDraft ?? current);
                    changing = true;
                    noteQuery = "";
                    scope = 0;
                    input.Clear();
                    UpdatePicker();
                    changing = false;
                }
                else selectedNote = book.Notes.FirstOrDefault(ShowNote);
            }
            back.Visibility = previousSearch == null ? Visibility.Collapsed : Visibility.Visible;
            undo.Visibility = removed.Count == 0 ? Visibility.Collapsed : Visibility.Visible;
            var rows = book.Notes.Where(ShowNote).OrderByDescending(n => n.Star).ThenByDescending(n => n.Edited).ToList();
            count.Text = rows.Count.ToString();
            foreach (var n in rows)
            {
                string detail = n.Text.Trim().ReplaceLineEndings(" ");
                int hit = detail.IndexOf(noteQuery.Trim(), StringComparison.CurrentCultureIgnoreCase);
                if (hit > 0) detail = "…" + detail[Math.Max(0, hit - 6)..];
                else if (n.Link != null && (hit < 0 || string.IsNullOrWhiteSpace(detail))) detail = n.Link;
                else detail = n.Text.Split(['\r', '\n'], StringSplitOptions.RemoveEmptyEntries |
                    StringSplitOptions.TrimEntries).Skip(1).FirstOrDefault() ?? n.Link ?? "";
                var icons = Ui.Row();
                if (n.Pinned) icons.Children.Add(Space(Icon("pin", 11), 4));
                if (n.Link != null) icons.Children.Add(Space(Icon("paperclip", 11), 4));
                if (n.Event is Entry e)
                {
                    bool done = e.IsDone(e.Next(DateTime.Today));
                    icons.Children.Add(Space(Icon(done ? "done" : e.Offsets.Count > 0 ? "bell" : "calendar", 11, done ? Ui.Tone("#30B75E", "#30D158") : Secondary), 4));
                }
                var title = Dock(Caption(n.Title, 13, BodyInk, true), left: Space(Motif(n.Paper, 18), 0, 0, 5),
                    right: n.Star ? Icon("bookmark.fill", 11, Rim(n.Paper)) : null);
                var body = Ui.Col(title);
                if (detail.Length > 0) body.Children.Add(Space(Caption(detail, 12, Secondary), 0, 5));
                body.Children.Add(Space(Dock(Caption(n.Edited.ToString("M月d日  HH:mm"), 10.5, Secondary), right: icons), 0, 5));
                var line = Tile(body, selectedNote == n ? Rim(n.Paper, "24") : null, 9, new Thickness(10));
                var row = Plain(line, () => { beforeDraft = null; selectedNote = n; Refresh(); }, n.Title);
                row.HorizontalContentAlignment = HorizontalAlignment.Stretch;
                var options = new List<MenuItem>
                {
                    Option(n.Star ? "取消收藏" : "收藏", () => { n.Star = !n.Star; UpdateNote(n, content: false); }),
                    Option(n.Pinned ? "从桌面收回" : "钉到桌面", () => { if (pins.TryGetValue(n.Id, out var p)) p.Close(); else Pin(n); })
                };
                if (n.Event is Entry scheduled) options.Add(Option("在日历中查看", () => GoDay(scheduled.Next(DateTime.Today))));
                options.Add(Option("删除备忘…", () => DeleteNote(n)));
                Menu(row, options.ToArray());
                list.Children.Add(Space(row, 0, 0, 0, 5));
            }
            if (rows.Count == 0)
            {
                bool active = scope != 0 || noteQuery.Length > 0;
                var detail = !active ? "还没有备忘" : noteQuery.Length > 0 ? "没有匹配的备忘" : scope == 1 ? "还没有收藏" : "桌面上还没有便签";
                var blank = Ui.Col(active ? Icon("search", 23) : Ui.Icon("book.closed", 23, Secondary), Space(Caption(detail, 12, Secondary), 0, 10));
                if (active) blank.Children.Add(Space(ActionText("查看全部备忘", Clear), 0, 7));
                blank.HorizontalAlignment = HorizontalAlignment.Center;
                list.Children.Add(Space(blank, 0, 42));
            }
            if (showing == selectedNote && paper.Content != null) return;
            showing = selectedNote ??= new Note();
            paper.Content = Paper(showing, null, focus, CancelDraft);
        }
        void NewNote()
        {
            if (selectedNote?.HasContent == true) beforeDraft = selectedNote;
            selectedNote = new Note(); Refresh(true);
        }
        void Find()
        {
            if (changing) return;
            previousSearch = null;
            beforeDraft = null;
            noteQuery = input.Text;
            selectedNote = book.Notes.Where(ShowNote).OrderByDescending(n => n.Star).ThenByDescending(n => n.Edited).FirstOrDefault();
            Refresh();
        }
        UpdatePicker();
        input.TextChanged += (_, _) => Find();
        input.PreviewKeyDown += (_, args) =>
        {
            if (args.Key == Key.Escape) { args.Handled = true; input.Clear(); }
            if (args.Key == Key.Enter)
            {
                args.Handled = true;
                editors.Keys.FirstOrDefault(box => paper.IsAncestorOf(box))?.Focus();
            }
        };
        var search = Search(input, "搜索内容或链接", 192);
        search.Height = 35;
        var scroll = Ui.Scroll(list);
        var strip = Plain(new Border { Height = 22 }, NewNote, "收起当前备忘");
        var sidebar = Dock(scroll, top: Ui.Col(search, Space(segments, 0, 10, 0, 10)), bottom: strip);
        sidebar.Width = 192;
        var sticky = Ui.Btn("新建便签", Sticky);
        sticky.Content = Ui.Row(Icon("pin", 14, BodyInk), Space(Caption("新建便签"), 7));
        var create = Ui.Btn("新建备忘", NewNote, true);
        create.Tag = "＋ 新建备忘";
        create.Content = Ui.Row(Icon("edit", 14, Brushes.White), Space(Caption("新建备忘", 13, Brushes.White), 7));
        var page = Page("备忘录", Ui.Row(sticky, Space(create, 7)), Dock(paper, left: Space(sidebar, 0, 0, 16)), badge: Ui.Row(count, Space(back, 8), undo));
        page.PreviewKeyDown += (_, e) =>
        {
            if (Keyboard.Modifiers == (ModifierKeys.Control | ModifierKeys.Alt) && (e.Key == Key.System ? e.SystemKey : e.Key) == Key.Z) UndoNote();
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
