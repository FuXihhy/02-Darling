using System.Diagnostics;
using System.Text;
using System.Text.Json;
using System.Threading;

namespace Darling;

internal static class ChatCLI
{
    // Ask for the current user's registered package. A WindowsApps directory can
    // also contain versions awaiting registration and is usually not listable.
    internal static string? PackagedCodex()
    {
        try
        {
            var manager = new Windows.Management.Deployment.PackageManager();
            foreach (var package in manager.FindPackagesForUser("", "OpenAI.Codex_2p2nqsd0c76g0"))
            {
                string path = Path.Combine(package.InstalledLocation.Path, "app", "resources", "codex.exe");
                if (File.Exists(path)) return path;
            }
        }
        catch (Exception ex) when (ex is UnauthorizedAccessException or IOException or
            System.Runtime.InteropServices.COMException or InvalidOperationException or NotSupportedException)
        { }
        return null;
    }

    // Use native binaries, including npm's bundled executable. Never invoke a shell or .cmd shim.
    public static string? Executable(string name = "codex", string? custom = null)
    {
        if (name is not ("codex" or "agy")) return null;
        string file = name + ".exe";
        static bool Local(string path) => Path.IsPathFullyQualified(path) && !path.StartsWith(@"\\");
        if (!string.IsNullOrWhiteSpace(custom))
        {
            string path = custom.Trim();
            return Local(path) && Path.GetFileName(path).Equals(file, StringComparison.OrdinalIgnoreCase)
                && File.Exists(path) ? path : null;
        }
        if (name == "codex" && PackagedCodex() is string bundled) return bundled;
        var home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        var programs = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Programs");
        var dirs = new List<string> {
            Path.Combine(home, ".local", "bin"), Path.Combine(home, ".antigravity", "bin"),
            Path.Combine(home, ".codex", "bin"), Path.Combine(programs, "Codex", "resources"),
            Path.Combine(programs, "Codex", "app", "resources"),
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "npm"),
            Path.Combine(programs, "Antigravity", "bin")
        };
        dirs.AddRange((Environment.GetEnvironmentVariable("PATH") ?? "").Split(';').Select(dir => dir.Trim().Trim('"')).Where(Local));
        foreach (var dir in dirs.Distinct(StringComparer.OrdinalIgnoreCase))
        {
            string path = Path.Combine(dir, file);
            if (File.Exists(path)) return path;
            if (name != "codex") continue;
            string package = Path.Combine(dir, "node_modules", "@openai", "codex");
            foreach (string root in new[] { Path.Combine(package, "node_modules", "@openai", "codex-win32-x64"), package })
            {
                string vendor = Path.Combine(root, "vendor", "x86_64-pc-windows-msvc");
                foreach (var folder in new[] { "bin", "codex" })
                {
                    string candidate = Path.Combine(vendor, folder, file);
                    if (File.Exists(candidate)) return candidate;
                }
            }
        }
        return null;
    }

    // Build 42 uses one restricted prefix for temporary dialogue and resumable
    // Cargo threads. Config overrides also work without newer dedicated switches.
    static List<string> CodexOptions(bool ephemeral)
    {
        List<string> args = ["--no-daemon", "-a", "never", "exec", "--skip-git-repo-check"];
        if (ephemeral) args.Add("--ephemeral");
        args.AddRange(["--ignore-user-config", "--sandbox", "read-only", "--color", "never", "--json"]);
        foreach (string config in new[] { "web_search=\"disabled\"", "project_doc_max_bytes=0",
            "skills.bundled.enabled=false", "skills.include_instructions=false", "mcp_servers={}" })
            args.AddRange(["-c", config]);
        foreach (string feature in new[] { "shell_tool", "apps", "plugins", "hooks", "memories",
            "multi_agent", "multi_agent_v2", "browser_use", "computer_use", "image_generation" })
            args.AddRange(["-c", "features." + feature + "=false"]);
        return args;
    }
    public static string[] CodexArgs(string[] images)
    {
        var args = CodexOptions(ephemeral: false);
        foreach (var image in images) args.AddRange(["--image", image]);
        args.AddRange(["--", "-"]);
        return args.ToArray();
    }
    internal static string[] ChatArgs(string model)
    {
        var args = CodexOptions(ephemeral: true);
        if (model.Length > 0) args.AddRange(["--model", model]);
        args.Add("-");
        return args.ToArray();
    }

    internal static Task<string> Reply(bool agy, ModelProfile profile, Message[] messages, CancellationToken token)
    {
        string name = agy ? "agy" : "codex";
        string tool = Executable(name, profile.Tool) ?? throw new ChatFailure($"未找到 {name}.exe，请检查安装和路径。");
        string model = profile.Model.Trim();
        if (model.StartsWith('-') || model.Any(char.IsControl) || Encoding.UTF8.GetByteCount(model) > 180)
            throw new ChatFailure("请检查模型名称。");
        var json = new JsonSerializerOptions { Encoder = System.Text.Encodings.Web.JavaScriptEncoder.UnsafeRelaxedJsonEscaping };
        string prompt = "你只负责文字对话，依据 JSON 中的 system 和历史消息回答最后一条 user 消息。只输出对白，" +
            "不执行命令，不读取文件，不访问网络，不调用工具。\n" + JsonSerializer.Serialize(messages, json);
        string[] args;
        if (agy)
        {
            var settings = JsonSerializer.Serialize(new
            {
                toolPermission = "strict",
                permissions = new
                {
                    deny = new[] { "command(*)", "read_file(*)", "write_file(*)", "read_url(*)", "execute_url(*)", "mcp(*)" }
                }
            });
            args = ["--input-format",
                "stream-json",
                "--output-format",
                "stream-json",
                "--no-server",
                "--disable-slash-commands",
                "--sandbox",
                "--mode",
                "plan",
                "--log-file",
                "NUL",
                "--settings",
                settings];
            if (model.Length > 0) args = [.. args, "--model", model];
            prompt = JsonSerializer.Serialize(new { @event = "user", message = new { content = prompt } }, json) + "\n";
        }
        else
        {
            args = ChatArgs(model);
            prompt += "\n";
        }
        return RunAsync(tool, args, prompt, TimeSpan.FromSeconds(90), token, agy: agy);
    }

    internal sealed class ReplyReader(bool agy, Action<string>? onThread)
    {
        bool announced, success;
        string? result;
        public void Consume(ReadOnlyMemory<byte> line)
        {
            try
            {
                using var doc = JsonDocument.Parse(line);
                var obj = doc.RootElement;
                if (agy)
                {
                    if (obj.Field("event") == "result" && obj.TryGetProperty("result", out var item))
                    {
                        success = item.Field("status") == "SUCCESS";
                        result = item.Field("response");
                    }
                    return;
                }
                switch (obj.Field("type"))
                {
                    case "thread.started" when !announced && obj.Field("thread_id") is string id && Job.Valid(id):
                        announced = true;
                        onThread?.Invoke(id);
                        break;
                    case "item.completed" when obj.TryGetProperty("item", out var item) && item.Field("type") == "agent_message":
                        result = item.Field("text");
                        break;
                    case "turn.completed": success = true; break;
                    case "turn.failed": success = false; break;
                }
            }
            catch (JsonException) { /* Ignore non-event diagnostics. */ }
        }
        public string Finish() => success && !string.IsNullOrWhiteSpace(result)
            ? result.Trim() : throw new ChatFailure("命令行没有返回完整答复，请检查登录和模型。");
    }

    public static async Task<string> RunAsync(string tool, string[] args, string input, TimeSpan timeout,
        CancellationToken token, string? workingRoot = null, Action<string>? onThread = null, bool agy = false)
    {
        token.ThrowIfCancellationRequested();
        if (Hub.Testing) throw new ChatFailure("隔离测试禁止启动真实模型。");
        if (string.IsNullOrWhiteSpace(input) || Encoding.UTF8.GetByteCount(input) > 256 * 1024)
            throw new ChatFailure("内容过长或为空，请调整后再发送。");
        if (Executable(agy ? "agy" : "codex", tool) == null) throw new ChatFailure("找不到指定命令行工具。");
        string work = Path.Combine(Path.GetTempPath(), "02-chat-" + Guid.NewGuid().ToString("N"));
        var start = new ProcessStartInfo(tool)
        {
            WorkingDirectory = workingRoot ?? work,
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardInput = true,
            RedirectStandardOutput = true,
            RedirectStandardError = true
        };
        foreach (string arg in args) start.ArgumentList.Add(arg);
        start.Environment.Clear();
        foreach (var k in new[] { "SystemRoot", "SystemDrive", "WINDIR", "USERPROFILE", "LOCALAPPDATA", "APPDATA",
            "ProgramData", "ProgramFiles", "COMSPEC", "HOMEDRIVE", "HOMEPATH", "USERNAME", "CODEX_HOME" })
            if (Environment.GetEnvironmentVariable(k) is string v) start.Environment[k] = v;
        start.Environment["PATH"] = Path.GetDirectoryName(tool) + ";" + Environment.SystemDirectory;
        start.Environment["TEMP"] = start.Environment["TMP"] = work;
        start.Environment["NO_COLOR"] = "1";
        using var process = new Process { StartInfo = start };
        using var deadline = CancellationTokenSource.CreateLinkedTokenSource(token);
        deadline.CancelAfter(timeout);
        bool started = false;
        try
        {
            Directory.CreateDirectory(work);
            started = process.Start();
            void Kill()
            {
                try { if (started && !process.HasExited) process.Kill(true); } catch { /* Already exited. */ }
            }
            using var stop = deadline.Token.Register(Kill);
            var reader = new ReplyReader(agy, onThread);
            bool sent = false;
            async Task Input()
            {
                try
                {
                    await process.StandardInput.BaseStream.WriteAsync(Encoding.UTF8.GetBytes(input), deadline.Token).ConfigureAwait(false);
                    process.StandardInput.Close();
                    sent = true;
                }
                catch (IOException) { /* The reader may already have rejected a response. */ }
            }
            async Task Output()
            {
                byte[] buffer = new byte[1024 * 1024 + 1];
                int total = 0, line = 0;
                while (true)
                {
                    int count = await process.StandardOutput.BaseStream.ReadAsync(buffer.AsMemory(total), deadline.Token).ConfigureAwait(false);
                    if (count == 0) break;
                    if (count + total >= buffer.Length)
                    {
                        Kill();
                        throw new ChatFailure("命令行回复过长，请简化消息。");
                    }
                    int end = total + count;
                    for (; total < end; ++total)
                        if (buffer[total] == 10)
                        {
                            reader.Consume(buffer.AsMemory(line, total - line));
                            line = total + 1;
                        }
                }
                if (total > line) reader.Consume(buffer.AsMemory(line, total - line));
            }
            // Windows redirected pipes may use synchronous handles. Keep blocked writes off the UI thread.
            await Task.WhenAll(Task.Run(Input), Task.Run(Output),
                Task.Run(() => process.StandardError.BaseStream.CopyToAsync(Stream.Null, deadline.Token)),
                process.WaitForExitAsync(deadline.Token)).WaitAsync(deadline.Token).ConfigureAwait(false);
            deadline.Token.ThrowIfCancellationRequested();
            if (!sent || process.ExitCode != 0) throw new ChatFailure("请检查命令行版本、登录、模型和可用额度。");
            return reader.Finish();
        }
        catch (Exception) when (token.IsCancellationRequested) { throw new OperationCanceledException(token); }
        catch (Exception) when (deadline.IsCancellationRequested) { throw new ChatFailure("等待回复超时。"); }
        catch (ChatFailure) { throw; }
        catch { throw new ChatFailure("命令行调用未完成，请检查安装、登录和访问权限。"); }
        finally
        {
            try { if (started && !process.HasExited) process.Kill(true); } catch { }
            try { Directory.Delete(work, true); } catch (IOException) { } catch (UnauthorizedAccessException) { }
        }
    }
}
