using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Text;

internal static class NullLauncher
{
    [STAThread]
    private static int Main(string[] args)
    {
        try
        {
            string baseDir = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\');
            string engineExe = Path.Combine(baseDir, "null.exe");
            if (!File.Exists(engineExe))
            {
                return 2;
            }

            List<string> finalArgs = new List<string>();

            // 1. Читаем флаги из null_flags.txt (одна строка = один флаг, без лимита 260 символов)
            string flagsFile = Path.Combine(baseDir, "null_flags.txt");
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

                    string expanded = Environment.ExpandEnvironmentVariables(line);
                    finalArgs.Add(QuoteArgIfNeeded(expanded));
                }
            }

            // 2. Автоматически подключаем рабочие расширения из extensions\ (кроме theme-only пакетов,
            //    т.к. Chromium ThemeService не активирует темы через --load-extension)
            string extRoot = Path.Combine(baseDir, "extensions");
            if (Directory.Exists(extRoot))
            {
                string[] dirs = Directory.GetDirectories(extRoot);
                Array.Sort(dirs, StringComparer.OrdinalIgnoreCase);

                List<string> extPaths = new List<string>();
                foreach (string dir in dirs)
                {
                    string manifestPath = Path.Combine(dir, "manifest.json");
                    if (!File.Exists(manifestPath))
                    {
                        continue;
                    }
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

            // 3. Пробрасываем внешние аргументы (кликнутые URL, локальные HTML и т.д.)
            foreach (string userArg in args)
            {
                finalArgs.Add(QuoteRawArg(userArg));
            }

            ProcessStartInfo psi = new ProcessStartInfo();
            psi.FileName = engineExe;
            psi.Arguments = string.Join(" ", finalArgs.ToArray());
            psi.WorkingDirectory = baseDir;
            psi.UseShellExecute = false;

            Process.Start(psi);
            return 0;
        }
        catch
        {
            return 1;
        }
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
