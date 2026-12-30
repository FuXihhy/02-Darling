using Microsoft.Win32;
using System.Threading;
using System.Windows.Markup;
using static Darling.Ui;

namespace Darling;

internal static partial class Connect
{
    static readonly Lazy<ControlTemplate> passwordTemplate = new(() => (ControlTemplate)XamlReader.Parse("""
        <ControlTemplate xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" TargetType="PasswordBox">
          <Border Name="rim" CornerRadius="6" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1">
            <ScrollViewer x:Name="PART_ContentHost" Focusable="False"/>
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="rim" Property="BorderBrush" Value="#D45068"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
        """));
    static PasswordBox Secret() => new()
    {
        Padding = new(7, 4, 7, 4),
        Margin = new(3),
        Background = Tone("#FFFFFF", "#242326"),
        BorderBrush = Tone("#DAD9D7", "#565458"),
        Foreground = Ink,
        CaretBrush = Ink,
        Template = passwordTemplate.Value,
        VerticalContentAlignment = VerticalAlignment.Center
    };
    static bool HasPassword(PasswordBox input)
    {
        using var value = input.SecurePassword;
        return value.Length > 0;
    }
    static FrameworkElement SecureField(PasswordBox input, string title)
    {
        var hint = Label(title, 12.5, placeholder);
        hint.IsHitTestVisible = false;
        hint.Margin = new(13, 0, 7, 0);
        void Sync() => hint.Visibility = HasPassword(input) ? Visibility.Collapsed : Visibility.Visible;
        input.PasswordChanged += (_, _) => Sync();
        Sync();
        return new Grid { Children = { input, hint } };
    }

    public static FrameworkElement Settings()
    {
        var codex = Switch("本机 Codex 项目动态", prefs.Codex, on => ChangeSource(0, on));
        var agy = Switch("本机 Antigravity 项目动态", prefs.Agy, on => ChangeSource(1, on));
        var draft = Switch("DeepSeek 日程草稿", prefs.Draft, on => { prefs.Draft = on; Save(); });
        return Col(codex, Gap(0, 9), agy, Gap(0, 5),
            Hint("两个来源可同时开启。Codex 还会在本机活动记录中匹配提问和回复标记，用于待答计数。不会保存或转发问答正文。名称与弹幕浮窗可在「项目动态」关闭。"),
            Gap(0, 8), draft, Gap(0, 3), Hint("在日历和备忘录中用一句话安排提醒，预览并确认后才会发送。"));
    }
    public static FrameworkElement ModelSettings()
    {
        var model = Col();
        model.Margin = new(0, 6, 0, 6);
        void Render()
        {
            var kind = prefs.Source;
            var profile = prefs.Profile(kind);
            bool cli = kind is Provider.Codex or Provider.Agy;
            bool custom = kind is Provider.Compatible or Provider.Ollama;
            string tool = kind == Provider.Agy ? "agy" : "codex";
            var fields = Col();
            var status = Hint("");
            status.Visibility = Visibility.Collapsed;
            void Status(string message, bool success = false)
            {
                status.Text = message;
                status.Foreground = success ? teal : rose;
                status.Visibility = message == "" ? Visibility.Collapsed : Visibility.Visible;
            }
            var input = Input(profile.Model);
            var path = Input(profile.Tool);
            var endpoint = Input(profile.Endpoint);
            var secret = Secret();
            var picker = Choice(providers, (int)kind, index =>
            {
                if (kind == (Provider)index) return;
                secret.Clear();
                ResetChat();
                prefs.Source = (Provider)index;
                Save();
                Render();
            });
            var found = new Border { VerticalAlignment = VerticalAlignment.Center };
            var test = Btn("测试连接", () => { });
            test.ToolTip = "只发一条要求回复「收到」的消息，可能消耗额度。";
            var chat = Btn("和 02 聊天", () => { if (Apply()) Chat(); }, true);
            chat.Content = Row(Mark("chat", 15, Brushes.White), Gap(6), Label("和 02 聊天", 13, Brushes.White));
            static FrameworkElement Field(string name, FrameworkElement editor)
            {
                var label = Label(name);
                label.Width = 64;
                return Edge(editor, label, Dock.Left);
            }
            var source = Field("模型来源", picker);
            source.Width = 232;
            source.HorizontalAlignment = HorizontalAlignment.Left;
            var head = Edge(source, Row(test, Gap(6), chat));
            if (custom) fields.Children.Add(Col(Gap(0, 6), Field("接口地址", Placeholder(endpoint,
                kind == Provider.Ollama ? "http://127.0.0.1:11434/v1" : "https://example.com/v1"))));
            fields.Children.Add(Col(Gap(0, 6), Field("模型", Placeholder(input, cli ? "留空跟随命令行默认模型" : "服务提供的模型名称"))));
            void Locate()
            {
                string? executable = Hub.Testing ? null : ChatCLI.Executable(tool, profile.Tool);
                bool installed = executable != null;
                var color = installed ? teal : amber;
                found.Child = Row(Mark(installed ? "checkmark.circle" : "alert", 15, color), Gap(5),
                    Label((installed ? "已找到 " : "未找到 ") + tool, 13, color), Gap(11), Label("使用命令行的登录状态", 13, secondary));
                found.ToolTip = executable ?? "请安装并登录命令行工具，或指定可执行文件。";
            }
            if (cli)
            {
                var browse = Small("选择…", () =>
                {
                    var dialog = new OpenFileDialog { Filter = tool + ".exe|" + tool + ".exe", Title = "选择可信的命令行工具" };
                    if (dialog.ShowDialog() == true) { path.Text = dialog.FileName; Apply(); }
                });
                Locate();
                var editor = Field("命令路径", Edge(Placeholder(path, "可选 · 选择可信的 " + tool + ".exe 文件"), browse));
                editor.Visibility = Visibility.Collapsed;
                var expand = Btn("指定路径", () => { });
                expand.Click += (_, _) =>
                {
                    bool show = editor.Visibility != Visibility.Visible;
                    editor.Visibility = show ? Visibility.Visible : Visibility.Collapsed;
                    expand.Content = show ? "收起路径" : "指定路径";
                    if (show) path.Focus();
                };
                fields.Children.Add(Col(Gap(0, 6), Edge(found, expand), editor));
            }
            bool Apply(bool allowKey = false)
            {
                if (kind != prefs.Source) return false;
                if (!allowKey && HasPassword(secret)) { Status("请先保存新密钥，或清空输入框。"); return false; }
                var next = new ModelProfile(input.Text.Trim(), custom ? endpoint.Text.Trim() : "", cli ? path.Text.Trim() : "");
                try
                {
                    if (!cli) ChatHttp.Target(kind, next.Endpoint);
                    else if (next.Tool.Length != 0 && ChatCLI.Executable(tool, next.Tool) == null)
                        throw new ChatFailure("请选择可信的 " + tool + ".exe 文件，或留空。");
                    if (profile != next)
                    {
                        ResetChat();
                        prefs.Profiles[kind] = profile = next;
                        Save();
                        if (cli) Locate();
                    }
                    Status("");
                    return true;
                }
                catch (Exception ex) { Status(Error(ex)); return false; }
            }
            foreach (var box in new[] { input, endpoint, path })
                box.LostKeyboardFocus += (_, _) => { if (!HasPassword(secret)) Apply(); };

            void ChangeKey(bool remove)
            {
                try
                {
                    // A rejected replacement must leave the previous credential,
                    // dialogue and unsent draft intact, including pending field edits.
                    string? token = remove ? null : Credentials.Validate(secret.Password);
                    Uri uri = ChatHttp.Target(kind, custom ? endpoint.Text.Trim() : "");
                    if (!Confirm((remove ? "移除" : "保存或替换") + "此对话接口的 Windows 凭据？\n" + uri.AbsoluteUri +
                        "\n日程草稿密钥独立保存。")) return;
                    if (!Apply(true)) return;
                    Credentials.Change(Credentials.Scope(kind, uri), token);
                    secret.Clear();
                    ResetChat();
                    Status(remove ? "已移除当前接口密钥。" : "密钥已存入 Windows 凭据管理器。", true);
                }
                catch (Exception ex) { Status(Error(ex)); }
            }
            if (!cli && kind != Provider.Ollama)
            {
                var save = Btn("保存", () => ChangeKey(false));
                save.IsEnabled = false;
                secret.PasswordChanged += (_, _) => { save.IsEnabled = HasPassword(secret); test.IsEnabled = !save.IsEnabled; };
                var buttons = Row(save, Btn("移除", () => ChangeKey(true)));
                var password = SecureField(secret, "留空沿用 Windows 凭据管理器中已保存的密钥");
                fields.Children.Add(Col(Gap(0, 6), Field("API 密钥", Edge(password, buttons))));
            }
            CancellationTokenSource? ownedProbe = null;
            test.Click += (_, _) => Probe();
            async void Probe()
            {
                if (probe != null) { probe.Cancel(); return; }
                if (!Apply() || session != null) { if (session != null) Status("请先等本轮对话结束。"); return; }
                using var request = ownedProbe = probe = new CancellationTokenSource();
                fields.IsEnabled = chat.IsEnabled = picker.IsEnabled = false;
                test.Content = "停止测试";
                Status("正在发送测试消息…", true);
                try
                {
                    await Reply([new("user", "只回复「收到」。")], request.Token);
                    Status(request.IsCancellationRequested ? "已取消。" : "连接成功，已收到服务回复。", true);
                }
                catch (Exception ex) { Status(request.IsCancellationRequested ? "已取消。" : Error(ex)); }
                finally
                {
                    fields.IsEnabled = chat.IsEnabled = picker.IsEnabled = true;
                    test.Content = "测试连接";
                    ownedProbe = probe = null;
                }
            }
            test.Unloaded += (_, _) => { ownedProbe?.Cancel(); secret.Clear(); };
            string help = kind switch
            {
                Provider.Codex => "从独立临时目录调用 codex exec。可在终端用 codex login 登录。",
                Provider.Agy => "需安装并登录 agy。Antigravity 可能保留会话并在项目动态中显示。",
                Provider.DeepSeek => "使用 api.deepseek.com。模型对话密钥与日程草稿分开保存。",
                Provider.OpenAI => "使用 api.openai.com 的 Responses API，单独使用 API 密钥。",
                Provider.Ollama => "仅连接本机。填写已安装的模型名，模型是否使用云端取决于 Ollama 配置。",
                _ => "支持 Chat Completions 基址或完整地址。仅本机允许 HTTP 或免密钥。更换地址后需单独保存密钥。"
            };
            model.Children.Clear();
            model.Children.Add(Col(head, fields, status, Gap(0, 6), Hint(help + "测试连接只发送一条测试消息，可能消耗额度。切换模型或来源会清空对话。")));
        }
        Render();
        return model;
    }
}
