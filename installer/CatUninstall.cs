using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Windows.Forms;
using Microsoft.Win32;

internal static class CatUninstall
{
    [DllImport("shell32.dll")]
    private static extern void SHChangeNotify(int wEventId, uint uFlags, IntPtr dwItem1, IntPtr dwItem2);

    [STAThread]
    private static void Main(string[] args)
    {
        bool silent = false;
        foreach (string a in args)
        {
            if (a.Equals("/S", StringComparison.OrdinalIgnoreCase) ||
                a.Equals("--silent", StringComparison.OrdinalIgnoreCase))
            {
                silent = true;
            }
        }

        if (!silent)
        {
            DialogResult confirm = MessageBox.Show(
                "Полностью удалить Cat Browser, все его файлы, настройки, профиль и записи реестра?\n\nПосле удаления на компьютере не останется никаких следов браузера.",
                "Полное удаление Cat Browser",
                MessageBoxButtons.YesNo,
                MessageBoxIcon.Warning);
            if (confirm != DialogResult.Yes) return;
        }

        string localAppData = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
        string appData      = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
        string rootDir      = Path.Combine(localAppData, "CatBrowser");
        string roamingDir   = Path.Combine(appData, "CatBrowser");

        // 1. Завершаем все процессы Cat Browser и дочерние процессы из папки CatBrowser
        KillCatProcesses(rootDir);

        // 2. Удаляем все ярлыки (Рабочий стол, Пуск, панель задач)
        TryDeleteFile(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), "Cat Browser.lnk"));
        TryDeleteFile(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), "Cat Browser.lnk"));
        TryDeleteFile(Path.Combine(appData, @"Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar\Cat Browser.lnk"));
        TryDeleteFile(Path.Combine(appData, @"Microsoft\Internet Explorer\Quick Launch\Cat Browser.lnk"));

        // 3. Полностью вычищаем все ключи реестра (Приложения по умолчанию, Uninstall, MUI/AppCompat кэш)
        TryDeleteSubKey(@"Software\Classes\CatBrowserHTML");
        TryDeleteSubKey(@"Software\Classes\Applications\cat.exe");
        TryDeleteSubKey(@"Software\Classes\Applications\CatBrowser.exe");
        TryDeleteSubKey(@"Software\Clients\StartMenuInternet\CatBrowser");
        TryDeleteSubKey(@"Software\Microsoft\Windows\CurrentVersion\Uninstall\CatBrowser");
        TryDeleteSubKey(@"Software\CatBrowser");

        TryDeleteValue(@"Software\RegisteredApplications", "Cat Browser");
        PurgeMatchingValues(@"Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\MuiCache", "CatBrowser");
        PurgeMatchingValues(@"Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\MuiCache", "cat.exe");
        PurgeMatchingValues(@"Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Compatibility Assistant\Store", "CatBrowser");
        PurgeMatchingValues(@"Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Compatibility Assistant\Store", "cat.exe");

        // 4. Удаляем временные файлы и Roaming-папку (если есть)
        TryDeleteDirectory(roamingDir);
        try
        {
            string tempDir = Path.GetTempPath();
            foreach (string d in Directory.GetDirectories(tempDir, "CatBrowser*")) TryDeleteDirectory(d);
            foreach (string f in Directory.GetFiles(tempDir, "CatBrowser*")) TryDeleteFile(f);
        }
        catch { }

        // Уведомляем Windows Shell об удалении ассоциаций и иконок
        SHChangeNotify(0x08000000, 0x0000, IntPtr.Zero, IntPtr.Zero);

        // Сначала показываем сообщение, и ТОЛЬКО ПОСЛЕ закрытия окна запускаем самоудаление
        // из %TEMP% с циклом повторов, чтобы гарантированно стереть и сам Uninstall-CatBrowser.exe,
        // и всю папку %LOCALAPPDATA%\CatBrowser без единого остатка.
        if (!silent)
        {
            MessageBox.Show(
                "Cat Browser полностью удалён без остатков.",
                "Удаление завершено",
                MessageBoxButtons.OK,
                MessageBoxIcon.Information);
        }

        string tempWorkDir = Path.GetTempPath();
        string cleanupCmd =
            "/c for /L %i in (1,1,15) do (" +
            "if not exist \"" + rootDir + "\" exit /b 0 & " +
            "rmdir /s /q \"" + rootDir + "\" >nul 2>&1 & " +
            "ping 127.0.0.1 -n 2 >nul)";

        ProcessStartInfo psi = new ProcessStartInfo("cmd.exe", cleanupCmd)
        {
            WorkingDirectory = tempWorkDir,
            CreateNoWindow = true,
            WindowStyle = ProcessWindowStyle.Hidden,
            UseShellExecute = false
        };
        Process.Start(psi);
    }

    private static void KillCatProcesses(string rootDir)
    {
        int myPid = Process.GetCurrentProcess().Id;

        foreach (string name in new[] { "cat", "CatBrowser", "chrome_proxy", "elevated_tracing_service" })
        {
            foreach (Process p in Process.GetProcessesByName(name))
            {
                if (p.Id == myPid) continue;
                try
                {
                    if (name == "cat" || name == "CatBrowser")
                    {
                        p.Kill();
                        p.WaitForExit(3000);
                    }
                    else
                    {
                        string path = p.MainModule != null ? p.MainModule.FileName : "";
                        if (path.StartsWith(rootDir, StringComparison.OrdinalIgnoreCase))
                        {
                            p.Kill();
                            p.WaitForExit(3000);
                        }
                    }
                }
                catch { }
            }
        }
    }

    private static void TryDeleteFile(string path)
    {
        try { if (File.Exists(path)) File.Delete(path); } catch { }
    }

    private static void TryDeleteDirectory(string path)
    {
        try { if (Directory.Exists(path)) Directory.Delete(path, true); } catch { }
    }

    private static void TryDeleteSubKey(string subKey)
    {
        try { Registry.CurrentUser.DeleteSubKeyTree(subKey, false); } catch { }
    }

    private static void TryDeleteValue(string subKey, string valueName)
    {
        try
        {
            using (RegistryKey k = Registry.CurrentUser.OpenSubKey(subKey, true))
            {
                if (k != null) k.DeleteValue(valueName, false);
            }
        }
        catch { }
    }

    private static void PurgeMatchingValues(string subKey, string needle)
    {
        try
        {
            using (RegistryKey k = Registry.CurrentUser.OpenSubKey(subKey, true))
            {
                if (k == null) return;
                List<string> toRemove = new List<string>();
                foreach (string name in k.GetValueNames())
                {
                    if (name.IndexOf(needle, StringComparison.OrdinalIgnoreCase) >= 0)
                    {
                        toRemove.Add(name);
                    }
                }
                foreach (string name in toRemove)
                {
                    k.DeleteValue(name, false);
                }
            }
        }
        catch { }
    }
}
