// VideoToolkitHost — native messaging host для расширения Video Toolkit.
// Собирается компилятором .NET Framework:
//   csc.exe /nologo /target:exe /out:VideoToolkitHost.exe /r:System.Web.Extensions.dll VideoToolkitHost.cs
//
// Протокол Chrome Native Messaging: [4 байта длины LE][UTF-8 JSON].
// Команды: ping, probe, download, reveal, cancel.

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;

namespace VideoToolkit
{
    internal sealed class HostError : Exception
    {
        public string LogPath;
        public string LogTail;
        public HostError(string message, string logPath, string logTail) : base(message)
        {
            LogPath = logPath;
            LogTail = logTail;
        }
    }

    internal static class Program
    {
        private const string HostVersion = "1.3.1";
        private static readonly JavaScriptSerializer Json = new JavaScriptSerializer { MaxJsonLength = int.MaxValue };
        private static readonly object OutLock = new object();
        private static readonly object LogLock = new object();
        private static readonly object LinesLock = new object();
        private static readonly List<string> OutLines = new List<string>();
        private static readonly List<string> ErrLines = new List<string>();
        private static readonly Regex PercentRe = new Regex(@"^\[download\]\s+(\d+(?:[.,]\d+)?)%", RegexOptions.Compiled);

        private static Stream _stdin;
        private static Stream _stdout;
        private static string _root, _ytdlp, _ffDir, _denoDir, _pwsh, _cacheDir, _tmpDir, _logsDir, _downloadsDir, _scriptsDir;
        private static string _logPath;
        private static StreamWriter _logWriter;
        private static Process _child;
        private static volatile bool _cancelled;
        private static volatile bool _timedOut;
        private static string _revealDetail = "";

        // Показ файла в Проводнике через штатный Shell API (без запуска нового explorer.exe:
        // из процесса native host на Helium запуск explorer.exe падал с 0xc0000142).
        [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
        private static extern int SHParseDisplayName(string pszName, IntPtr pbc, out IntPtr ppidl, uint sfgaoIn, out uint psfgaoOut);

        [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
        private static extern int SHOpenFolderAndSelectItems(IntPtr pidlFolder, uint cidl, [MarshalAs(UnmanagedType.LPArray)] IntPtr[] apidl, uint dwFlags);

        // STA обязателен для Shell API (SHOpenFolderAndSelectItems): в MTA-потоке без COM-инициализации
        // вызов возвращает E_ACCESSDENIED (0x80070005).
        [STAThread]
        private static int Main(string[] args)
        {
            try { Console.OutputEncoding = new UTF8Encoding(false); } catch { }
            _stdin = Console.OpenStandardInput();
            _stdout = Console.OpenStandardOutput();
            try
            {
                InitPaths();
            }
            catch (Exception ex)
            {
                // Ответить на первое сообщение всё равно попробуем.
                string first = ReadMessage();
                long id = 0;
                try { if (first != null) id = ToLong(Json.Deserialize<Dictionary<string, object>>(first)["id"], 0); } catch { }
                SendError(id, "Не удалось инициализировать host: " + ex.Message, "", "");
                return 0;
            }

            string raw;
            while ((raw = ReadMessage()) != null)
            {
                long id = 0;
                try
                {
                    Dictionary<string, object> msg = Json.Deserialize<Dictionary<string, object>>(raw);
                    object idObj;
                    if (msg.TryGetValue("id", out idObj)) id = ToLong(idObj, 0);
                    string cmd = GetStr(msg, "cmd");
                    if (cmd == "download")
                    {
                        RunDownload(id, msg);
                        break; // после загрузки хост больше не читает stdin (его читает watcher отмены)
                    }
                    HandleCommand(id, cmd, msg);
                }
                catch (HostError he)
                {
                    SendError(id, he.Message, he.LogPath, he.LogTail);
                }
                catch (Exception ex)
                {
                    SendError(id, ex.GetType().Name + ": " + ex.Message, _logPath ?? "", ReadTail(OutLines, ErrLines, 2000));
                }
            }
            return 0;
        }

        private static void InitPaths()
        {
            string exeDir = AppDomain.CurrentDomain.BaseDirectory.TrimEnd(Path.DirectorySeparatorChar);
            _root = Path.GetFullPath(Path.Combine(exeDir, @"..\..\.."));
            _ytdlp = Path.Combine(_root, @"bin\yt-dlp.exe");
            _denoDir = Path.Combine(_root, @"bin\deno");
            _tmpDir = Path.Combine(_root, @"bin\tmp");
            _cacheDir = Path.Combine(_tmpDir, "cache");
            _scriptsDir = Path.Combine(_root, "video-toolkit");
            _downloadsDir = Path.Combine(_root, "downloads");
            _logsDir = Path.Combine(_scriptsDir, @"extension\logs");
            Directory.CreateDirectory(_tmpDir);
            Directory.CreateDirectory(_downloadsDir);
            Directory.CreateDirectory(_logsDir);

            if (!File.Exists(_ytdlp)) throw new Exception("Не найден yt-dlp: " + _ytdlp);
            if (!File.Exists(Path.Combine(_denoDir, "deno.exe"))) throw new Exception("Не найден Deno: " + _denoDir);
            if (!File.Exists(Path.Combine(_scriptsDir, "dl.ps1"))) throw new Exception("Не найден dl.ps1 в " + _scriptsDir);

            string ffRoot = Path.Combine(_root, @"bin\ff");
            string[] ffm = Directory.Exists(ffRoot) ? Directory.GetFiles(ffRoot, "ffmpeg.exe", SearchOption.AllDirectories) : new string[0];
            if (ffm.Length == 0) throw new Exception("Не найден ffmpeg в " + ffRoot);
            _ffDir = Path.GetDirectoryName(ffm[0]);
            _pwsh = FindPwsh();
        }

        private static string FindPwsh()
        {
            string local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            string[] candidates = new string[]
            {
                @"C:\Program Files\PowerShell\7\pwsh.exe",
                @"C:\Program Files\PowerShell\7-preview\pwsh.exe",
                Path.Combine(local, @"Microsoft\WindowsApps\pwsh.exe")
            };
            foreach (string c in candidates) { if (File.Exists(c)) return c; }
            string path = Environment.GetEnvironmentVariable("PATH") ?? "";
            foreach (string dir in path.Split(';'))
            {
                try
                {
                    if (dir.Trim().Length == 0) continue;
                    string p = Path.Combine(dir.Trim(), "pwsh.exe");
                    if (File.Exists(p)) return p;
                }
                catch { }
            }
            string sys = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), @"WindowsPowerShell\v1.0\powershell.exe");
            if (File.Exists(sys)) return sys;
            throw new Exception("Не найден PowerShell (pwsh.exe / powershell.exe)");
        }

        // ---------- протокол ----------

        private static string ReadMessage()
        {
            byte[] lenBuf = ReadExact(4);
            if (lenBuf == null) return null;
            int len = BitConverter.ToInt32(lenBuf, 0);
            if (len <= 0 || len > 200 * 1024 * 1024) return null;
            byte[] buf = ReadExact(len);
            if (buf == null) return null;
            return Encoding.UTF8.GetString(buf);
        }

        private static byte[] ReadExact(int n)
        {
            byte[] buf = new byte[n];
            int off = 0;
            while (off < n)
            {
                int r;
                try { r = _stdin.Read(buf, off, n - off); } catch { return null; }
                if (r <= 0) return null;
                off += r;
            }
            return buf;
        }

        private static void Send(object obj)
        {
            string s = obj as string;
            if (s == null) s = Json.Serialize(obj);
            byte[] b = Encoding.UTF8.GetBytes(s);
            byte[] l = BitConverter.GetBytes(b.Length);
            lock (OutLock)
            {
                try
                {
                    _stdout.Write(l, 0, 4);
                    _stdout.Write(b, 0, b.Length);
                    _stdout.Flush();
                }
                catch { }
            }
        }

        private static Dictionary<string, object> ReplyData(long id, object data)
        {
            Dictionary<string, object> d = new Dictionary<string, object>();
            d["type"] = "reply";
            d["id"] = id;
            d["ok"] = true;
            d["data"] = data;
            return d;
        }

        private static void SendError(long id, string error, string logPath, string logTail)
        {
            Dictionary<string, object> d = new Dictionary<string, object>();
            d["type"] = "error";
            d["id"] = id;
            d["ok"] = false;
            d["error"] = error ?? "Неизвестная ошибка";
            d["logPath"] = logPath ?? "";
            d["logTail"] = logTail ?? "";
            d["hostVersion"] = HostVersion;
            Send(d);
        }

        private static void SendProgress(long id, double percent, string phase, string text)
        {
            Dictionary<string, object> d = new Dictionary<string, object>();
            d["type"] = "progress";
            d["id"] = id;
            d["percent"] = Math.Round(percent, 1);
            d["phase"] = phase;
            if (text != null) d["text"] = text;
            Send(d);
        }

        // ---------- команды ----------

        private static void HandleCommand(long id, string cmd, Dictionary<string, object> msg)
        {
            if (cmd == "ping")
            {
                Dictionary<string, object> info = new Dictionary<string, object>();
                info["host"] = "VideoToolkitHost";
                info["version"] = HostVersion;
                info["root"] = _root;
                info["pwsh"] = _pwsh;
                info["ytdlp"] = _ytdlp;
                Send(ReplyData(id, info));
                return;
            }
            if (cmd == "probe")
            {
                string url = GetStr(msg, "url");
                if (url.Length == 0) { SendError(id, "Не передан url", "", ""); return; }
                string cookiesPath = WriteCookiesFile(msg);
                if (cookiesPath != null) Log("PROBE: using YouTube cookies from browser");
                try
                {
                HostError firstError = null;
                try
                {
                    object info = Probe(id, url, null, cookiesPath);
                    Send(ReplyData(id, info));
                    return;
                }
                catch (HostError he)
                {
                    firstError = he;
                }
                // YouTube периодически включает новые проверки «Sign in to confirm you're not a bot».
                // 1) пробуем обновить yt-dlp и повторить; 2) если не помогло — запасные player clients.
                if (IsBotError(firstError))
                {
                    Log("PROBE: bot-check detected, trying yt-dlp -U");
                    Dictionary<string, object> upd = null;
                    try { upd = UpdateYtdlp(); }
                    catch (Exception uex) { Log("PROBE: auto-update failed: " + uex.Message); }
                    if (upd != null && Convert.ToBoolean(upd["updated"]))
                    {
                        Log("PROBE: yt-dlp updated to " + Convert.ToString(upd["after"]) + ", retrying probe");
                        try
                        {
                            object info2 = Probe(id, url, null, cookiesPath);
                            Send(ReplyData(id, info2));
                            return;
                        }
                        catch (HostError he2) { firstError = he2; Log("PROBE: retry after update failed: " + he2.Message); }
                    }
                    // Запасные клиенты: web_embedded даёт muxed HLS до 1080p, mweb — 360p progressive.
                    foreach (string client in new string[] { "web_embedded", "mweb" })
                    {
                        try
                        {
                            object infoF = Probe(id, url, client, cookiesPath);
                            Log("PROBE: fallback client " + client + " succeeded");
                            Send(ReplyData(id, infoF));
                            return;
                        }
                        catch (HostError heF) { Log("PROBE: fallback " + client + " failed: " + heF.Message); }
                    }
                }
                throw firstError;
                }
                finally { DeleteCookiesFile(cookiesPath); }
            }
            if (cmd == "update")
            {
                Dictionary<string, object> upd = UpdateYtdlp();
                Send(ReplyData(id, upd));
                return;
            }
            if (cmd == "reveal")
            {
                string path = GetStr(msg, "path");
                if (path.Length == 0 || !File.Exists(path)) { SendError(id, "Файл не найден: " + path, "", ""); return; }
                if (!Reveal(path)) { SendError(id, "Не удалось открыть проводник с файлом (" + _revealDetail + "). Файл на месте: " + path, "", ""); return; }
                Send(ReplyData(id, new Dictionary<string, object> { { "shown", true } }));
                return;
            }
            if (cmd == "cancel")
            {
                CancelChild();
                Send(ReplyData(id, new Dictionary<string, object> { { "cancelled", true } }));
                return;
            }
            SendError(id, "Неизвестная команда: " + cmd, "", "");
        }

        private static void ApplyEnvironment(ProcessStartInfo psi)
        {
            string oldPath = Environment.GetEnvironmentVariable("PATH") ?? "";
            psi.EnvironmentVariables["PATH"] = _denoDir + ";" + oldPath;
            psi.EnvironmentVariables["TMP"] = _tmpDir;
            psi.EnvironmentVariables["TEMP"] = _tmpDir;
        }

        // ---------- обновление yt-dlp ----------

        private static bool IsBotError(HostError he)
        {
            string s = ((he.Message ?? "") + "\n" + (he.LogTail ?? "")).ToLowerInvariant();
            return s.Contains("not a bot") || s.Contains("sign in to confirm") || s.Contains("please sign in");
        }

        private static string GetYtdlpVersion()
        {
            try
            {
                ProcessStartInfo psi = new ProcessStartInfo(_ytdlp, "--version");
                psi.UseShellExecute = false;
                psi.CreateNoWindow = true;
                psi.RedirectStandardOutput = true;
                psi.RedirectStandardError = true;
                psi.RedirectStandardInput = true;
                psi.StandardOutputEncoding = Encoding.UTF8;
                psi.StandardErrorEncoding = Encoding.UTF8;
                psi.WorkingDirectory = _root;
                ApplyEnvironment(psi);
                using (Process p = Process.Start(psi))
                {
                    try { p.StandardInput.Close(); } catch { }
                    string o = p.StandardOutput.ReadToEnd();
                    p.StandardError.ReadToEnd();
                    if (!p.WaitForExit(20000)) { KillTree(p); return ""; }
                    if (p.ExitCode != 0) return "";
                    string[] lines = o.Split(new char[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries);
                    return lines.Length > 0 ? lines[lines.Length - 1].Trim() : "";
                }
            }
            catch { return ""; }
        }

        // Запускает встроенный самообновлятор yt-dlp -U (он сам скачивает свежий exe с GitHub).
        private static Dictionary<string, object> UpdateYtdlp()
        {
            string before = GetYtdlpVersion();
            string logPath = NewLogPath("update");
            StringBuilder logBuf = new StringBuilder();
            string args = "-U";
            logBuf.AppendLine("CMD: " + _ytdlp + " " + args + "  (before: " + before + ")");

            ProcessStartInfo psi = new ProcessStartInfo(_ytdlp, args);
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            psi.RedirectStandardOutput = true;
            psi.RedirectStandardError = true;
            psi.RedirectStandardInput = true;
            psi.StandardOutputEncoding = Encoding.UTF8;
            psi.StandardErrorEncoding = Encoding.UTF8;
            psi.WorkingDirectory = _root;
            ApplyEnvironment(psi);

            string stdout, stderr;
            int exitCode;
            using (Process p = new Process())
            {
                p.StartInfo = psi;
                p.Start();
                try { p.StandardInput.Close(); } catch { }
                System.Threading.Tasks.Task<string> outTask = p.StandardOutput.ReadToEndAsync();
                System.Threading.Tasks.Task<string> errTask = p.StandardError.ReadToEndAsync();
                if (!p.WaitForExit(240000))
                {
                    KillTree(p);
                    logBuf.AppendLine("TIMEOUT");
                    File.WriteAllText(logPath, logBuf.ToString(), new UTF8Encoding(false));
                    throw new HostError("yt-dlp -U не завершился за 4 минуты (медленная сеть или GitHub недоступен)", logPath, "");
                }
                exitCode = p.ExitCode;
                stdout = outTask.Result;
                stderr = errTask.Result;
            }
            logBuf.AppendLine("EXIT: " + exitCode);
            if (stdout.Length > 0) logBuf.AppendLine(stdout);
            if (stderr.Length > 0) logBuf.AppendLine(stderr);
            File.WriteAllText(logPath, logBuf.ToString(), new UTF8Encoding(false));

            if (exitCode != 0)
            {
                string errLine = LastErrorLine(stderr, stdout);
                throw new HostError("Не удалось обновить yt-dlp" + (errLine.Length > 0 ? ": " + errLine : " (код " + exitCode + ")"), logPath, Tail(stdout + "\n" + stderr, 1500));
            }
            string after = GetYtdlpVersion();
            bool updated = after.Length > 0 && after != before;
            Log("UPDATE: yt-dlp " + before + " -> " + after + " updated=" + updated);

            Dictionary<string, object> res = new Dictionary<string, object>();
            res["ok"] = true;
            res["before"] = before;
            res["after"] = after;
            res["updated"] = updated;
            res["current"] = after;
            res["message"] = updated
                ? ("yt-dlp обновлён: " + before + " → " + after)
                : ("Установлена последняя версия yt-dlp: " + after);
            res["logPath"] = logPath;
            return res;
        }

        // ---------- cookies для возрастных видео ----------

        // Превращает массив cookies из chrome.cookies.getAll({domain:'youtube.com'}) в Netscape cookie file.
        // Содержимое файла никогда не пишется в логи; файл удаляется после завершения команды.
        private static string WriteCookiesFile(Dictionary<string, object> msg)
        {
            try
            {
                object obj;
                if (msg == null || !msg.TryGetValue("cookies", out obj) || obj == null || obj is string) return null;
                System.Collections.IEnumerable list = obj as System.Collections.IEnumerable;
                if (list == null) return null;
                StringBuilder sb = new StringBuilder();
                sb.AppendLine("# Netscape HTTP Cookie File");
                sb.AppendLine("# Generated by Video Toolkit from the current browser session (temporary).");
                int count = 0;
                foreach (object item in list)
                {
                    Dictionary<string, object> c = item as Dictionary<string, object>;
                    if (c == null) continue;
                    string name = GetStr(c, "name");
                    string value = GetStr(c, "value");
                    string domain = GetStr(c, "domain");
                    string path = GetStr(c, "path");
                    if (name.Length == 0 || domain.Length == 0) continue;
                    if (domain.IndexOf("youtube.com", StringComparison.OrdinalIgnoreCase) < 0) continue;
                    if (path.Length == 0) path = "/";
                    if (HasCtl(name) || HasCtl(value) || HasCtl(domain) || HasCtl(path)) continue;
                    long exp = 0;
                    object expObj;
                    if (c.TryGetValue("expirationDate", out expObj) && expObj != null)
                    {
                        double d = ToDouble(expObj, 0);
                        if (d > 0 && d < 9e15) exp = (long)d;
                    }
                    bool secure = false;
                    object secObj;
                    if (c.TryGetValue("secure", out secObj) && secObj != null)
                    {
                        try { secure = Convert.ToBoolean(secObj, CultureInfo.InvariantCulture); } catch { }
                    }
                    sb.Append(domain).Append('\t');
                    sb.Append(domain.StartsWith(".") ? "TRUE" : "FALSE").Append('\t');
                    sb.Append(path).Append('\t');
                    sb.Append(secure ? "TRUE" : "FALSE").Append('\t');
                    sb.Append(exp.ToString(CultureInfo.InvariantCulture)).Append('\t');
                    sb.Append(name).Append('\t');
                    sb.Append(value).Append('\n');
                    count++;
                }
                if (count == 0) return null;
                string file = Path.Combine(_tmpDir, "yt-cookies.txt");
                File.WriteAllText(file, sb.ToString(), new UTF8Encoding(false));
                Log("COOKIES: temporary file written (" + count.ToString(CultureInfo.InvariantCulture) + " youtube.com cookies)");
                return file;
            }
            catch (Exception ex)
            {
                Log("COOKIES: failed to prepare cookie file: " + ex.GetType().Name);
                return null;
            }
        }

        private static bool HasCtl(string s)
        {
            for (int i = 0; i < s.Length; i++) { char ch = s[i]; if (ch == '\t' || ch == '\r' || ch == '\n' || ch == '\0') return true; }
            return false;
        }

        private static void DeleteCookiesFile(string path)
        {
            if (string.IsNullOrEmpty(path)) return;
            try { if (File.Exists(path)) File.Delete(path); } catch { }
        }

        // ---------- probe ----------

        private static object Probe(long id, string url, string playerClient = null, string cookiesPath = null)
        {
            string logPath = NewLogPath("probe");
            StringBuilder logBuf = new StringBuilder();
            string args = "--no-playlist --no-warnings --skip-download --dump-single-json --ffmpeg-location " + Quote(_ffDir) + " --cache-dir " + Quote(_cacheDir);
            if (!string.IsNullOrEmpty(cookiesPath)) args += " --cookies " + Quote(cookiesPath);
            if (!string.IsNullOrEmpty(playerClient))
            {
                args += " --extractor-args " + Quote("youtube:player_client=" + playerClient);
            }
            args += " " + Quote(url);
            logBuf.AppendLine("CMD: " + _ytdlp + " " + args);
            ProcessStartInfo psi = new ProcessStartInfo(_ytdlp, args);
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            psi.RedirectStandardOutput = true;
            psi.RedirectStandardError = true;
            psi.StandardOutputEncoding = Encoding.UTF8;
            psi.StandardErrorEncoding = Encoding.UTF8;
            psi.WorkingDirectory = _root;
            ApplyEnvironment(psi);

            string stdout, stderr;
            int exitCode;
            using (Process p = new Process())
            {
                p.StartInfo = psi;
                p.Start();
                System.Threading.Tasks.Task<string> outTask = p.StandardOutput.ReadToEndAsync();
                System.Threading.Tasks.Task<string> errTask = p.StandardError.ReadToEndAsync();
                if (!p.WaitForExit(300000))
                {
                    KillTree(p);
                    logBuf.AppendLine(errTask.Result);
                    File.WriteAllText(logPath, logBuf.ToString(), new UTF8Encoding(false));
                    throw new HostError("yt-dlp не успел получить список форматов за 5 минут", logPath, "");
                }
                exitCode = p.ExitCode;
                stdout = outTask.Result;
                stderr = errTask.Result;
            }
            logBuf.AppendLine("EXIT: " + exitCode);
            if (stderr.Length > 0) logBuf.AppendLine(stderr);
            File.WriteAllText(logPath, logBuf.ToString(), new UTF8Encoding(false));

            if (exitCode != 0 || string.IsNullOrWhiteSpace(stdout))
            {
                string tail = Tail(stderr, 2000);
                string errLine = LastErrorLine(stderr, stdout);
                throw new HostError("yt-dlp не смог получить форматы" + (errLine.Length > 0 ? ": " + errLine : " (код " + exitCode + ")"), logPath, tail);
            }

            Dictionary<string, object> src;
            try { src = Json.Deserialize<Dictionary<string, object>>(stdout); }
            catch (Exception ex)
            {
                string tail = Tail(stdout, 1000);
                File.AppendAllText(logPath, "\nJSON PARSE ERROR: " + ex.Message + "\n" + tail);
                throw new HostError("Не удалось разобрать ответ yt-dlp: " + ex.Message, logPath, tail);
            }

            Dictionary<string, object> info = new Dictionary<string, object>();
            string[] metaKeys = new string[] { "id", "title", "uploader", "channel", "duration", "view_count", "upload_date", "webpage_url", "thumbnail", "live_status", "is_live", "is_private", "availability", "channel_id", "channel_url" };
            foreach (string k in metaKeys) { if (src.ContainsKey(k) && src[k] != null) info[k] = src[k]; }

            List<object> formatsOut = new List<object>();
            object formatsObj;
            System.Collections.IEnumerable formatsEnum = null;
            if (src.TryGetValue("formats", out formatsObj) && formatsObj != null && !(formatsObj is string)) formatsEnum = formatsObj as System.Collections.IEnumerable;
            if (formatsEnum != null)
            {
                foreach (object fo in formatsEnum)
                {
                    Dictionary<string, object> f = fo as Dictionary<string, object>;
                    if (f == null) continue;
                    // storyboard-картинки не нужны
                    string ext = GetStr(f, "ext");
                    string vcodec = GetStr(f, "vcodec");
                    string acodec = GetStr(f, "acodec");
                    if (ext == "mhtml" || (vcodec == "none" && acodec == "none")) continue;

                    Dictionary<string, object> o = new Dictionary<string, object>();
                    o["format_id"] = GetStr(f, "format_id");
                    o["ext"] = ext;
                    o["vcodec"] = vcodec.Length > 0 ? vcodec : "none";
                    o["acodec"] = acodec.Length > 0 ? acodec : "none";
                    CopyNum(f, o, "width");
                    CopyNum(f, o, "height");
                    CopyNum(f, o, "fps");
                    CopyNum(f, o, "tbr");
                    CopyNum(f, o, "filesize");
                    CopyNum(f, o, "filesize_approx");
                    CopyNum(f, o, "source_preference");
                    if (f.ContainsKey("format_note") && f["format_note"] != null) o["format_note"] = Convert.ToString(f["format_note"], CultureInfo.InvariantCulture);
                    if (f.ContainsKey("protocol") && f["protocol"] != null) o["protocol"] = Convert.ToString(f["protocol"], CultureInfo.InvariantCulture);
                    if (f.ContainsKey("quality") && f["quality"] != null) o["quality"] = Convert.ToString(f["quality"], CultureInfo.InvariantCulture);
                    formatsOut.Add(o);
                }
            }
            info["formats"] = formatsOut;
            info["probedAt"] = DateTime.Now.ToString("o", CultureInfo.InvariantCulture);
            return info;
        }

        private static void CopyNum(Dictionary<string, object> from, Dictionary<string, object> to, string key)
        {
            object v;
            if (from.TryGetValue(key, out v) && v != null)
            {
                double d = ToDouble(v, double.NaN);
                if (!double.IsNaN(d)) to[key] = d;
            }
        }

        // ---------- download ----------

        private static void RunDownload(long id, Dictionary<string, object> msg)
        {
            _logPath = NewLogPath("download");
            _logWriter = new StreamWriter(_logPath, false, new UTF8Encoding(false));
            _logWriter.AutoFlush = true;
            _cancelled = false;
            _timedOut = false;
            lock (LinesLock) { OutLines.Clear(); ErrLines.Clear(); }
            string cookiesPath = null;

            try
            {
                string url = GetStr(msg, "url");
                if (url.Length == 0) { SendError(id, "Не передан url", _logPath, ""); return; }
                string mode = GetStr(msg, "mode").ToLowerInvariant();
                if (mode != "video" && mode != "mp3" && mode != "m4a") mode = "video";
                int maxRes = ToInt(msg.ContainsKey("maxRes") ? msg["maxRes"] : null, 1080);
                if (maxRes < 144) maxRes = 144;
                if (maxRes > 4320) maxRes = 4320;
                string codec = GetStr(msg, "codec").ToLowerInvariant();
                if (codec != "h264" && codec != "av1" && codec != "vp9" && codec != "best") codec = mode == "video" ? (maxRes > 1080 ? "best" : "h264") : "h264";
                int bitrateK = ToInt(msg.ContainsKey("bitrateK") ? msg["bitrateK"] : null, 192);
                if (bitrateK < 32) bitrateK = 32;
                if (bitrateK > 320) bitrateK = 320;
                cookiesPath = WriteCookiesFile(msg);

                string dlScript = Path.Combine(_scriptsDir, "dl.ps1");
                string args = "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File " + Quote(dlScript)
                    + " " + Quote(url)
                    + " -OutDir " + Quote(_downloadsDir)
                    + " -NoPreview -Mode " + mode
                    + " -MaxRes " + maxRes.ToString(CultureInfo.InvariantCulture)
                    + " -Codec " + codec
                    + " -BitrateK " + bitrateK.ToString(CultureInfo.InvariantCulture)
                    + " -Force";
                if (!string.IsNullOrEmpty(cookiesPath)) args += " -CookiesPath " + Quote(cookiesPath);
                Log("CMD: " + _pwsh + " " + args);

                ProcessStartInfo psi = new ProcessStartInfo(_pwsh, args);
                psi.UseShellExecute = false;
                psi.CreateNoWindow = true;
                psi.RedirectStandardOutput = true;
                psi.RedirectStandardError = true;
                // stdin обязательно перенаправляем и сразу закрываем: иначе дочерний pwsh/yt-dlp
                // наследует нативный канал Chrome и может зависнуть, ничего не выводя.
                psi.RedirectStandardInput = true;
                psi.StandardOutputEncoding = Encoding.UTF8;
                psi.StandardErrorEncoding = Encoding.UTF8;
                psi.WorkingDirectory = _root;
                ApplyEnvironment(psi);

                double lastSent = -1000;
                long lastTick = 0;
                object progLock = new object();

                Process p = new Process();
                p.StartInfo = psi;
                p.OutputDataReceived += delegate(object s, DataReceivedEventArgs e)
                {
                    if (e.Data == null) return;
                    lock (LinesLock) { OutLines.Add(e.Data); if (OutLines.Count > 4000) OutLines.RemoveRange(0, 1000); }
                    Log("OUT: " + e.Data);
                    Match m = PercentRe.Match(e.Data);
                    if (m.Success)
                    {
                        double pct;
                        double.TryParse(m.Groups[1].Value.Replace(',', '.'), NumberStyles.Float, CultureInfo.InvariantCulture, out pct);
                        bool send = false;
                        lock (progLock)
                        {
                            long now = Environment.TickCount;
                            if (Math.Abs(pct - lastSent) >= 0.5 || now - lastTick > 700) { lastSent = pct; lastTick = now; send = true; }
                        }
                        if (send) SendProgress(id, pct, "download", null);
                    }
                    else if (e.Data.IndexOf("[Merger]", StringComparison.Ordinal) >= 0)
                    {
                        SendProgress(id, 100, "merge", null);
                    }
                    else if (e.Data.IndexOf("[ExtractAudio]", StringComparison.Ordinal) >= 0 || e.Data.IndexOf("[ffmpeg]", StringComparison.Ordinal) >= 0)
                    {
                        SendProgress(id, 100, "convert", null);
                    }
                };
                p.ErrorDataReceived += delegate(object s, DataReceivedEventArgs e)
                {
                    if (e.Data == null) return;
                    lock (LinesLock) { ErrLines.Add(e.Data); if (ErrLines.Count > 4000) ErrLines.RemoveRange(0, 1000); }
                    Log("ERR: " + e.Data);
                };

                p.Start();
                try { p.StandardInput.Close(); } catch { }
                _child = p;
                Thread watcher = new Thread(delegate()
                {
                    while (true)
                    {
                        string m = ReadMessage();
                        if (m == null) { CancelChild(); break; }
                        try
                        {
                            Dictionary<string, object> cm = Json.Deserialize<Dictionary<string, object>>(m);
                            if (GetStr(cm, "cmd") == "cancel") { CancelChild(); }
                        }
                        catch { }
                    }
                });
                watcher.IsBackground = true;
                watcher.Start();

                p.BeginOutputReadLine();
                p.BeginErrorReadLine();
                bool exited = p.WaitForExit(4 * 60 * 60 * 1000);
                if (!exited)
                {
                    _timedOut = true;
                    CancelChild();
                    p.WaitForExit(5000);
                }
                p.WaitForExit();
                int exitCode = -1;
                try { exitCode = p.ExitCode; } catch { }
                _child = null;

                if (_cancelled || _timedOut)
                {
                    Log("END: cancelled=" + _cancelled + " timedOut=" + _timedOut);
                    SendError(id, _timedOut ? "Превышено время ожидания загрузки (4 часа)" : "Загрузка отменена", _logPath, ReadTail(OutLines, ErrLines, 2000));
                    return;
                }

                if (exitCode != 0)
                {
                    string tail = ReadTail(OutLines, ErrLines, 2500);
                    string errLine = LastErrorLineFromLines(ErrLines, OutLines);
                    Log("END: exit=" + exitCode);
                    SendError(id, "yt-dlp завершился с кодом " + exitCode + (errLine.Length > 0 ? ": " + errLine : ""), _logPath, tail);
                    return;
                }

                string file = null;
                lock (LinesLock)
                {
                    for (int i = OutLines.Count - 1; i >= 0; i--)
                    {
                        string line = OutLines[i].Trim();
                        if (line.StartsWith("FILE=", StringComparison.Ordinal)) { file = line.Substring(5).Trim(); break; }
                    }
                }
                if (string.IsNullOrEmpty(file) || !File.Exists(file))
                {
                    Log("END: FILE= not found");
                    SendError(id, "Загрузка завершилась, но не удалось определить путь к файлу", _logPath, ReadTail(OutLines, ErrLines, 2500));
                    return;
                }

                Log("END: done " + file);
                bool revealed = false;
                string noReveal = Environment.GetEnvironmentVariable("VT_NO_REVEAL");
                if (noReveal != "1") revealed = Reveal(file);
                Dictionary<string, object> done = new Dictionary<string, object>();
                done["type"] = "done";
                done["id"] = id;
                done["file"] = file;
                done["name"] = Path.GetFileName(file);
                done["size"] = new FileInfo(file).Length;
                done["logPath"] = _logPath;
                done["revealed"] = revealed;
                Send(done);
            }
            catch (Exception ex)
            {
                Log("FATAL: " + ex);
                SendError(id, ex.GetType().Name + ": " + ex.Message, _logPath ?? "", ReadTail(OutLines, ErrLines, 2000));
            }
            finally
            {
                DeleteCookiesFile(cookiesPath);
                try { if (_logWriter != null) { _logWriter.Flush(); _logWriter.Close(); } } catch { }
                _logWriter = null;
            }
        }

        private static void CancelChild()
        {
            _cancelled = true;
            KillTree(_child);
        }

        private static void KillTree(Process p)
        {
            if (p == null) return;
            try
            {
                if (!p.HasExited)
                {
                    ProcessStartInfo k = new ProcessStartInfo("taskkill", "/PID " + p.Id.ToString(CultureInfo.InvariantCulture) + " /T /F");
                    k.CreateNoWindow = true;
                    k.UseShellExecute = false;
                    k.RedirectStandardOutput = true;
                    k.RedirectStandardError = true;
                    using (Process kp = Process.Start(k))
                    {
                        if (kp != null) kp.WaitForExit(5000);
                    }
                }
            }
            catch { }
            try { if (!p.HasExited) p.Kill(); } catch { }
        }

        private static bool Reveal(string file)
        {
            _revealDetail = "";
            IntPtr pidl = IntPtr.Zero;
            IntPtr parent = IntPtr.Zero;
            try
            {
                uint attrs;
                int hr = SHParseDisplayName(file, IntPtr.Zero, out pidl, 0, out attrs);
                if (hr != 0 || pidl == IntPtr.Zero)
                {
                    _revealDetail = "SHParseDisplayName hr=0x" + hr.ToString("X8");
                    Log("REVEAL FAILED: SHParseDisplayName hr=0x" + hr.ToString("X8"));
                    return false;
                }
                // Абсолютный PIDL = [родительские SHITEMID...][последний SHITEMID (файл)][0x0000].
                // Для SHOpenFolderAndSelectItems нужны PIDL папки и PIDL файла относительно неё.
                int last = 0, off = 0;
                while (true)
                {
                    ushort cb = (ushort)Marshal.ReadInt16(pidl, off);
                    if (cb == 0) break;
                    last = off;
                    off += cb;
                }
                parent = Marshal.AllocHGlobal(last + 2);
                for (int i = 0; i < last; i++) Marshal.WriteByte(parent, i, Marshal.ReadByte(pidl, i));
                Marshal.WriteInt16(parent, last, 0);
                IntPtr child = new IntPtr(pidl.ToInt64() + last);
                int hr2 = SHOpenFolderAndSelectItems(parent, 1, new IntPtr[] { child }, 0);
                if (hr2 != 0)
                {
                    _revealDetail = "SHOpenFolderAndSelectItems hr=0x" + hr2.ToString("X8") + ", parentBytes=" + last + ", apt=" + Thread.CurrentThread.GetApartmentState() + ", user=" + Environment.UserName;
                    Log("REVEAL FAILED: SHOpenFolderAndSelectItems hr=0x" + hr2.ToString("X8"));
                    // Рабочий путь: фоновый помощник VideoToolkitRevealWatcher (запущен Планировщиком в обычной
                    // интерактивной сессии пользователя) — общается через файлы reveal-request/reveal-result.
                    if (RevealViaTask(file)) { _revealDetail = ""; return true; }
                    _revealDetail += "; фоновый помощник показа (VideoToolkitRevealWatcher) не ответил";
                    return false;
                }
                Log("REVEAL OK: " + file);
                return true;
            }
            catch (Exception ex)
            {
                Log("REVEAL FAILED: " + ex.Message);
                return false;
            }
            finally
            {
                if (parent != IntPtr.Zero) Marshal.FreeHGlobal(parent);
                if (pidl != IntPtr.Zero) Marshal.FreeCoTaskMem(pidl);
            }
        }

        private static bool RevealViaTask(string file)
        {
            try
            {
                string hostDir = Path.Combine(_scriptsDir, @"extension\host");
                string req = Path.Combine(hostDir, "reveal-request.txt");
                string res = Path.Combine(hostDir, "reveal-result.txt");
                string token = Guid.NewGuid().ToString("N");
                try { if (File.Exists(res)) File.Delete(res); } catch { }

                // Атомарно кладём запрос: <токен>\r\n<путь>. Watcher увидит новый токен и откроет Проводник.
                string tmp = req + ".tmp";
                File.WriteAllText(tmp, token + "\r\n" + file, new UTF8Encoding(false));
                try { if (File.Exists(req)) File.Delete(req); } catch { }
                File.Move(tmp, req);

                // Ждём результат с нашим токеном (обычно 0.2–0.8 с).
                Stopwatch sw = Stopwatch.StartNew();
                while (sw.ElapsedMilliseconds < 8000)
                {
                    Thread.Sleep(90);
                    if (!File.Exists(res)) continue;
                    string text = "";
                    try { text = File.ReadAllText(res, Encoding.UTF8).Trim(); } catch { continue; }
                    if (text.Length == 0) continue;
                    if (text.StartsWith("OK " + token, StringComparison.Ordinal)) { Log("REVEAL OK (watcher)"); return true; }
                    if (text.StartsWith("ERR " + token, StringComparison.Ordinal)) { Log("REVEAL FAILED: watcher " + Tail(text, 300)); return false; }
                }
                Log("REVEAL FAILED: watcher timeout (запущен ли фоновый помощник VideoToolkitRevealWatcher?)");
                return false;
            }
            catch (Exception ex)
            {
                Log("REVEAL FAILED: watcher " + ex.Message);
                return false;
            }
        }

        // ---------- утилиты ----------

        private static string NewLogPath(string kind)
        {
            string stamp = DateTime.Now.ToString("yyyyMMdd-HHmmss", CultureInfo.InvariantCulture);
            string p = Path.Combine(_logsDir, stamp + "-" + kind + ".log");
            int n = 2;
            while (File.Exists(p)) { p = Path.Combine(_logsDir, stamp + "-" + kind + "-" + n.ToString(CultureInfo.InvariantCulture) + ".log"); n++; }
            return p;
        }

        private static void Log(string line)
        {
            try
            {
                lock (LogLock)
                {
                    string stamp = DateTime.Now.ToString("HH:mm:ss.fff", CultureInfo.InvariantCulture);
                    if (_logWriter != null) _logWriter.WriteLine(stamp + " " + line);
                    else if (_logsDir != null)
                    {
                        // reveal/ping-вызовы идут без открытого download-лога — пишем в общий host.log
                        File.AppendAllText(Path.Combine(_logsDir, "host.log"), stamp + " " + line + "\r\n", new UTF8Encoding(false));
                    }
                }
            }
            catch { }
        }

        private static string ReadTail(List<string> outL, List<string> errL, int maxChars)
        {
            string s;
            lock (LinesLock)
            {
                List<string> src = errL.Count > 0 ? errL : outL;
                s = string.Join("\n", src.ToArray());
            }
            return Tail(s, maxChars);
        }

        private static string Tail(string s, int maxChars)
        {
            if (string.IsNullOrEmpty(s)) return "";
            s = s.Trim();
            if (s.Length <= maxChars) return s;
            return "…" + s.Substring(s.Length - maxChars);
        }

        private static string LastErrorLine(string stderr, string stdout)
        {
            string all = (stderr ?? "") + "\n" + (stdout ?? "");
            string[] lines = all.Split(new char[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries);
            for (int i = lines.Length - 1; i >= 0; i--)
            {
                string l = lines[i].Trim();
                if (l.IndexOf("ERROR", StringComparison.OrdinalIgnoreCase) >= 0) return l.Length > 400 ? l.Substring(0, 400) : l;
            }
            for (int i = lines.Length - 1; i >= 0; i--)
            {
                string l = lines[i].Trim();
                if (l.Length > 0) return l.Length > 400 ? l.Substring(0, 400) : l;
            }
            return "";
        }

        private static string LastErrorLineFromLines(List<string> errL, List<string> outL)
        {
            string a;
            lock (LinesLock) { a = string.Join("\n", errL.ToArray()) + "\n" + string.Join("\n", outL.ToArray()); }
            return LastErrorLine(a, "");
        }

        private static string GetStr(Dictionary<string, object> d, string key)
        {
            object v;
            if (d != null && d.TryGetValue(key, out v) && v != null) return Convert.ToString(v, CultureInfo.InvariantCulture);
            return "";
        }

        private static double ToDouble(object v, double def)
        {
            if (v == null) return def;
            try { return Convert.ToDouble(v, CultureInfo.InvariantCulture); } catch { return def; }
        }

        private static long ToLong(object v, long def)
        {
            if (v == null) return def;
            try { return Convert.ToInt64(v, CultureInfo.InvariantCulture); } catch { return def; }
        }

        private static int ToInt(object v, int def)
        {
            if (v == null) return def;
            try { return Convert.ToInt32(Convert.ToDouble(v, CultureInfo.InvariantCulture)); } catch { return def; }
        }

        private static string Quote(string a)
        {
            if (a == null) a = "";
            if (a.Length > 0 && a.IndexOfAny(new char[] { ' ', '\t', '\n', '\v', '"' }) < 0) return a;
            StringBuilder sb = new StringBuilder();
            sb.Append('"');
            int bs = 0;
            foreach (char c in a)
            {
                if (c == '\\') { bs++; }
                else if (c == '"')
                {
                    sb.Append('\\', bs * 2 + 1);
                    sb.Append('"');
                    bs = 0;
                }
                else
                {
                    if (bs > 0) { sb.Append('\\', bs); bs = 0; }
                    sb.Append(c);
                }
            }
            if (bs > 0) sb.Append('\\', bs * 2);
            sb.Append('"');
            return sb.ToString();
        }
    }
}
