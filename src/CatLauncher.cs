using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Net.Sockets;
using System.Text;
using System.Threading;

internal static class CatLauncher
{
    [STAThread]
    private static int Main(string[] args)
    {
        try
        {
            string baseDir = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\');
            string engineExe = Path.Combine(baseDir, "cat.exe");
            if (!File.Exists(engineExe))
            {
                return 2;
            }

            // 0. Первый запуск (или флаг --setup): показываем окно выбора языка, импорта и приватности
            string userDataDir = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "CatBrowser", "User Data");
            string setupFlag = Path.Combine(userDataDir, "cat_setup_done");
            string welcomeExe = Path.Combine(baseDir, "CatWelcome.exe");
            bool forceSetup = false;
            foreach (string a in args)
            {
                if (string.Equals(a, "--setup", StringComparison.OrdinalIgnoreCase)) forceSetup = true;
            }
            if ((forceSetup || !File.Exists(setupFlag)) && File.Exists(welcomeExe))
            {
                ProcessStartInfo wpsi = new ProcessStartInfo();
                wpsi.FileName = welcomeExe;
                wpsi.WorkingDirectory = baseDir;
                wpsi.UseShellExecute = false;
                Process wp = Process.Start(wpsi);
                if (wp != null)
                {
                    wp.WaitForExit();
                    if (wp.ExitCode != 0 && !File.Exists(setupFlag))
                    {
                        return 0; // Пользователь закрыл окно первой настройки
                    }
                }
            }

            // Читаем выбранный язык (по умолчанию en-US)
            string selectedLang = "en-US";
            string langFile = Path.Combine(userDataDir, "cat_lang.txt");
            if (File.Exists(langFile))
            {
                string lf = File.ReadAllText(langFile, Encoding.UTF8).Trim();
                if (lf.Length > 0) selectedLang = lf;
            }

            // Определяем сетевой режим:
            // По умолчанию, если рядом есть tor\tor.exe и в cat_proxy.txt не указано DIRECT или свой прокси,
            // обычный Cat Browser автоматически работает через встроенный Tor (без баннеров и без тёмного инкогнито).
            string customProxy = null;
            bool forceDirect = false;

            string proxyFile = Path.Combine(baseDir, "cat_proxy.txt");
            if (File.Exists(proxyFile))
            {
                string[] proxyLines = File.ReadAllLines(proxyFile, Encoding.UTF8);
                foreach (string rawProxy in proxyLines)
                {
                    string p = rawProxy.Trim();
                    if (p.Length == 0 || p.StartsWith("#")) continue;
                    if (string.Equals(p, "DIRECT", StringComparison.OrdinalIgnoreCase))
                    {
                        forceDirect = true;
                    }
                    else
                    {
                        customProxy = p;
                    }
                    break;
                }
            }

            List<string> passThroughArgs = new List<string>();
            foreach (string a in args)
            {
                if (string.Equals(a, "--direct", StringComparison.OrdinalIgnoreCase))
                {
                    forceDirect = true;
                }
                else if (string.Equals(a, "--tor", StringComparison.OrdinalIgnoreCase))
                {
                    forceDirect = false;
                    customProxy = null;
                }
                else if (string.Equals(a, "--setup", StringComparison.OrdinalIgnoreCase))
                {
                    // уже обработан выше
                }
                else
                {
                    passThroughArgs.Add(a);
                }
            }

            string torExePath = Path.Combine(baseDir, "tor", "tor.exe");
            bool useBuiltInTor = !forceDirect && string.IsNullOrEmpty(customProxy) && File.Exists(torExePath);

            Process torProc = null;
            if (useBuiltInTor)
            {
                torProc = EnsureTorRunning(baseDir);
                if (torProc == null && !IsPortOpen("127.0.0.1", 9050))
                {
                    return 3;
                }
            }

            List<string> finalArgs = new List<string>();

            // 1. Читаем флаги из cat_flags.txt (одна строка = один флаг, без лимита 260 символов)
            string flagsFile = Path.Combine(baseDir, "cat_flags.txt");
            if (File.Exists(flagsFile))
            {
                string[] lines = File.ReadAllLines(flagsFile, Encoding.UTF8);
                foreach (string rawLine in lines)
                {
                    string line = rawLine.Trim();
                    if (line.Length == 0 || line.StartsWith("#"))
                    {
                        continue;
                    }
                    if (line.StartsWith("--lang=", StringComparison.OrdinalIgnoreCase))
                    {
                        continue;
                    }
                    string expanded = Environment.ExpandEnvironmentVariables(line);
                    finalArgs.Add(QuoteArgIfNeeded(expanded));
                }
            }
            finalArgs.Add("--lang=" + selectedLang);

            // 1.5. Пользовательский прокси из cat_proxy.txt (если задан вручную).
            // Встроенный Tor (127.0.0.1:9050) управляется динамически через Cat Privacy Shield,
            // чтобы его можно было включать/выключать на лету без перезапуска браузера!
            if (!string.IsNullOrEmpty(customProxy))
            {
                finalArgs.Add(QuoteArgIfNeeded("--proxy-server=" + customProxy));
            }

            // 2. Автоматически подключаем рабочие расширения из extensions\ (кроме theme-only пакетов)
            string extRoot = Path.Combine(baseDir, "extensions");
            if (Directory.Exists(extRoot))
            {
                string[] dirs = Directory.GetDirectories(extRoot);
                Array.Sort(dirs, StringComparer.OrdinalIgnoreCase);

                List<string> extPaths = new List<string>();
                foreach (string dir in dirs)
                {
                    if (string.Equals(Path.GetFileName(dir), "cat_identity", StringComparison.OrdinalIgnoreCase))
                    {
                        continue;
                    }
                    string manifestPath = Path.Combine(dir, "manifest.json");
                    if (!File.Exists(manifestPath)) continue;
                    string manifestText = File.ReadAllText(manifestPath, Encoding.UTF8);
                    if (manifestText.IndexOf("\"theme\"", StringComparison.OrdinalIgnoreCase) >= 0 &&
                        manifestText.IndexOf("chrome_url_overrides", StringComparison.OrdinalIgnoreCase) < 0 &&
                        manifestText.IndexOf("declarative_net_request", StringComparison.OrdinalIgnoreCase) < 0)
                    {
                        continue;
                    }
                    extPaths.Add(dir);
                }

                if (extPaths.Count > 0)
                {
                    string joined = string.Join(",", extPaths.ToArray());
                    finalArgs.Add("--load-extension=\"" + joined + "\"");
                }
            }

            // 2.5. Показываем минималистичный экран приветствия один раз при первом запуске
            if (passThroughArgs.Count == 0)
            {
                try
                {
                    string welcomeUserDir = Path.Combine(
                        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                        "CatBrowser", "User Data");
                    string welcomeMarker = Path.Combine(welcomeUserDir, ".cat_welcome_done");
                    string welcomeHtml = Path.Combine(baseDir, "welcome", "index.html");
                    if (!File.Exists(welcomeMarker) && File.Exists(welcomeHtml))
                    {
                        Directory.CreateDirectory(welcomeUserDir);
                        File.WriteAllText(welcomeMarker, "1", Encoding.UTF8);
                        string fileUrl = "file:///" + welcomeHtml.Replace("\\", "/");
                        finalArgs.Add(QuoteRawArg(fileUrl));
                    }
                }
                catch { }
            }

            // 3. Пробрасываем внешние аргументы (URL, локальные файлы)
            foreach (string userArg in passThroughArgs)
            {
                finalArgs.Add(QuoteRawArg(userArg));
            }

            ProcessStartInfo psi = new ProcessStartInfo();
            psi.FileName = engineExe;
            psi.Arguments = string.Join(" ", finalArgs.ToArray());
            psi.WorkingDirectory = baseDir;
            psi.UseShellExecute = false;

            Process browserProc = Process.Start(psi);

            // Тихая фоновая проверка обновлений через GitHub Releases (не чаще раза в 12ч, 0ms задержки старта)
            try
            {
                string updaterExe = Path.Combine(baseDir, "CatUpdater.exe");
                if (File.Exists(updaterExe))
                {
                    ProcessStartInfo upsi = new ProcessStartInfo();
                    upsi.FileName = updaterExe;
                    upsi.Arguments = "--silent";
                    upsi.WorkingDirectory = baseDir;
                    upsi.UseShellExecute = false;
                    upsi.CreateNoWindow = true;
                    Process.Start(upsi);
                }
            }
            catch { }

            // tor.exe остаётся тёплым в фоне (~15 МБ ОЗУ, 0% CPU) —
            // благодаря этому все следующие запуски Cat Browser мгновенные (0 сек ожидания).
            return 0;
        }
        catch
        {
            return 1;
        }
    }

    private static bool IsPortOpen(string host, int port)
    {
        try
        {
            using (TcpClient client = new TcpClient())
            {
                IAsyncResult ar = client.BeginConnect(host, port, null, null);
                bool ok = ar.AsyncWaitHandle.WaitOne(250, false);
                if (ok && client.Connected)
                {
                    client.EndConnect(ar);
                    return true;
                }
            }
        }
        catch { }
        return false;
    }

    private static Process EnsureTorRunning(string baseDir)
    {
        if (IsPortOpen("127.0.0.1", 9050))
        {
            return null;
        }

        string torDir = Path.Combine(baseDir, "tor");
        string torExe = Path.Combine(torDir, "tor.exe");
        if (!File.Exists(torExe))
        {
            return null;
        }

        string torDataDir = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "CatBrowser", "TorData");
        Directory.CreateDirectory(torDataDir);

        StringBuilder torArgs = new StringBuilder();
        torArgs.Append("--SocksPort \"127.0.0.1:9050 PreferSOCKSNoAuth\" ");
        torArgs.Append("--DataDirectory \"").Append(torDataDir).Append("\" ");
        torArgs.Append("--ClientUseIPv6 0 ");
        torArgs.Append("--ConnectionPadding 0 ");
        torArgs.Append("--ReducedConnectionPadding 1 ");
        torArgs.Append("--CircuitBuildTimeout 10 ");
        torArgs.Append("--LearnCircuitBuildTimeout 0 ");
        torArgs.Append("--KeepalivePeriod 60 ");
        torArgs.Append("--NewCircuitPeriod 60 ");
        string geoip = Path.Combine(torDir, "geoip");
        string geoip6 = Path.Combine(torDir, "geoip6");
        if (File.Exists(geoip)) torArgs.Append("--GeoIPFile \"").Append(geoip).Append("\" ");
        if (File.Exists(geoip6)) torArgs.Append("--GeoIPv6File \"").Append(geoip6).Append("\" ");

        ProcessStartInfo tpsi = new ProcessStartInfo();
        tpsi.FileName = torExe;
        tpsi.Arguments = torArgs.ToString().Trim();
        tpsi.WorkingDirectory = torDir;
        tpsi.UseShellExecute = false;
        tpsi.CreateNoWindow = true;

        Process proc = Process.Start(tpsi);

        // Ждём только открытия локального SOCKS5 порта (обычно ~200-400 мс) —
        // окно браузера открывается мгновенно без блокирующего splash-окна,
        // а Tor заканчивает bootstrap параллельно за 2-3 сек с кэшированным консенсусом.
        Stopwatch sw = Stopwatch.StartNew();
        while (sw.ElapsedMilliseconds < 4000)
        {
            if (IsPortOpen("127.0.0.1", 9050))
            {
                break;
            }
            if (proc != null && proc.HasExited)
            {
                break;
            }
            Thread.Sleep(50);
        }

        return proc;
    }

    private static string QuoteArgIfNeeded(string flag)
    {
        int eq = flag.IndexOf('=');
        if (eq > 0 && flag.StartsWith("--"))
        {
            string key = flag.Substring(0, eq + 1);
            string val = flag.Substring(eq + 1);
            if (val.StartsWith("\"") && val.EndsWith("\""))
            {
                return flag;
            }
            if (val.IndexOf(' ') >= 0 || val.IndexOf('\t') >= 0)
            {
                return key + "\"" + val.Replace("\"", "\\\"") + "\"";
            }
            return flag;
        }
        return QuoteRawArg(flag);
    }

    private static string QuoteRawArg(string arg)
    {
        if (string.IsNullOrEmpty(arg))
        {
            return "\"\"";
        }
        if (arg.IndexOf(' ') < 0 && arg.IndexOf('\t') < 0 && arg.IndexOf('"') < 0)
        {
            return arg;
        }
        return "\"" + arg.Replace("\"", "\\\"") + "\"";
    }
}
