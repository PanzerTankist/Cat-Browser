using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Text;
using System.Windows.Forms;

internal static class CatWelcome
{
    private sealed class BrowserProfile
    {
        public string Name;
        public string ProfileDir;
        public override string ToString() { return Name; }
    }

    [STAThread]
    private static int Main(string[] args)
    {
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);

        string baseDir = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\');
        string userDataDir = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "CatBrowser", "User Data");
        Directory.CreateDirectory(userDataDir);

        List<BrowserProfile> browsers = DetectBrowsers();

        using (Form form = new Form())
        {
            form.Text = "Cat Browser — Welcome";
            form.Size = new Size(490, 515);
            form.StartPosition = FormStartPosition.CenterScreen;
            form.FormBorderStyle = FormBorderStyle.FixedDialog;
            form.MaximizeBox = false;
            form.MinimizeBox = false;
            form.BackColor = Color.FromArgb(250, 250, 250);
            form.Font = new Font("Segoe UI", 9.5f);

            Label titleLbl = new Label();
            titleLbl.Font = new Font("Segoe UI Semibold", 16f);
            titleLbl.ForeColor = Color.FromArgb(17, 17, 17);
            titleLbl.Location = new Point(28, 22);
            titleLbl.Size = new Size(420, 32);
            form.Controls.Add(titleLbl);

            Label subLbl = new Label();
            subLbl.Font = new Font("Segoe UI", 9.5f);
            subLbl.ForeColor = Color.FromArgb(100, 100, 105);
            subLbl.Location = new Point(28, 56);
            subLbl.Size = new Size(420, 22);
            form.Controls.Add(subLbl);

            // Language section
            Label langLbl = new Label();
            langLbl.Font = new Font("Segoe UI Semibold", 9.5f);
            langLbl.ForeColor = Color.FromArgb(30, 30, 35);
            langLbl.Location = new Point(28, 94);
            langLbl.Size = new Size(420, 20);
            form.Controls.Add(langLbl);

            ComboBox langBox = new ComboBox();
            langBox.DropDownStyle = ComboBoxStyle.DropDownList;
            langBox.Location = new Point(28, 118);
            langBox.Size = new Size(420, 28);
            langBox.Items.Add("English (Default)");
            langBox.Items.Add("Русский");
            langBox.SelectedIndex = 0;
            form.Controls.Add(langBox);

            // Import section
            Label impLbl = new Label();
            impLbl.Font = new Font("Segoe UI Semibold", 9.5f);
            impLbl.ForeColor = Color.FromArgb(30, 30, 35);
            impLbl.Location = new Point(28, 160);
            impLbl.Size = new Size(420, 20);
            form.Controls.Add(impLbl);

            ComboBox browserBox = new ComboBox();
            browserBox.DropDownStyle = ComboBoxStyle.DropDownList;
            browserBox.Location = new Point(28, 184);
            browserBox.Size = new Size(420, 28);
            foreach (BrowserProfile bp in browsers)
            {
                browserBox.Items.Add(bp);
            }
            browserBox.SelectedIndex = 0;
            form.Controls.Add(browserBox);

            CheckBox chkBookmarks = new CheckBox();
            chkBookmarks.Location = new Point(32, 224);
            chkBookmarks.Size = new Size(200, 24);
            chkBookmarks.Checked = true;
            form.Controls.Add(chkBookmarks);

            CheckBox chkHistory = new CheckBox();
            chkHistory.Location = new Point(242, 224);
            chkHistory.Size = new Size(205, 24);
            chkHistory.Checked = true;
            form.Controls.Add(chkHistory);

            CheckBox chkCookies = new CheckBox();
            chkCookies.Location = new Point(32, 252);
            chkCookies.Size = new Size(200, 24);
            chkCookies.Checked = true;
            form.Controls.Add(chkCookies);

            CheckBox chkPasswords = new CheckBox();
            chkPasswords.Location = new Point(242, 252);
            chkPasswords.Size = new Size(205, 24);
            chkPasswords.Checked = true;
            form.Controls.Add(chkPasswords);

            // Privacy / Tor section
            Label netLbl = new Label();
            netLbl.Font = new Font("Segoe UI Semibold", 9.5f);
            netLbl.ForeColor = Color.FromArgb(30, 30, 35);
            netLbl.Location = new Point(28, 294);
            netLbl.Size = new Size(420, 20);
            form.Controls.Add(netLbl);

            RadioButton rbTor = new RadioButton();
            rbTor.Location = new Point(32, 318);
            rbTor.Size = new Size(415, 24);
            rbTor.Checked = true;
            form.Controls.Add(rbTor);

            RadioButton rbDirect = new RadioButton();
            rbDirect.Location = new Point(32, 344);
            rbDirect.Size = new Size(415, 24);
            form.Controls.Add(rbDirect);

            Label statusLbl = new Label();
            statusLbl.Font = new Font("Segoe UI", 8.5f);
            statusLbl.ForeColor = Color.FromArgb(110, 110, 115);
            statusLbl.Location = new Point(28, 382);
            statusLbl.Size = new Size(420, 22);
            form.Controls.Add(statusLbl);

            Button btnStart = new Button();
            btnStart.Location = new Point(28, 412);
            btnStart.Size = new Size(420, 42);
            btnStart.FlatStyle = FlatStyle.Flat;
            btnStart.FlatAppearance.BorderSize = 0;
            btnStart.BackColor = Color.FromArgb(17, 17, 17);
            btnStart.ForeColor = Color.White;
            btnStart.Font = new Font("Segoe UI Semibold", 10.5f);
            btnStart.Cursor = Cursors.Hand;
            form.Controls.Add(btnStart);

            Action applyLocale = () =>
            {
                bool ru = (langBox.SelectedIndex == 1);
                form.Text = ru ? "Cat Browser — Первая настройка" : "Cat Browser — Welcome";
                titleLbl.Text = ru ? "Добро пожаловать в Cat Browser" : "Welcome to Cat Browser";
                subLbl.Text = ru ? "Быстрая настройка языка, импорта данных и приватности" : "Quick setup for language, browser import, and privacy";
                langLbl.Text = ru ? "Язык интерфейса" : "Interface language";
                impLbl.Text = ru ? "Импорт данных из другого браузера" : "Import data from another browser";
                chkBookmarks.Text = ru ? "Закладки" : "Bookmarks";
                chkHistory.Text = ru ? "История и сайты" : "Browsing history";
                chkCookies.Text = ru ? "Cookies и сессии" : "Cookies & sessions";
                chkPasswords.Text = ru ? "Пароли и автозаполнение" : "Passwords & autofill";
                netLbl.Text = ru ? "Режим анонимности (IP)" : "Privacy & IP protection";
                rbTor.Text = ru ? "Встроенный Tor (скрывает IP и страну)" : "Built-in Tor (hides your IP & location)";
                rbDirect.Text = ru ? "Прямое подключение (макс. скорость, без Tor)" : "Direct connection (max speed, no Tor)";
                btnStart.Text = ru ? "Запустить Cat Browser" : "Start Cat Browser";
                if (browsers.Count > 0 && browsers[0].ProfileDir == null)
                {
                    browsers[0].Name = ru ? "Не импортировать (чистый старт)" : "Don't import (clean start)";
                    int idx = browserBox.SelectedIndex;
                    browserBox.Items[0] = browsers[0];
                    browserBox.SelectedIndex = idx;
                }
            };

            Action updateCheckboxes = () =>
            {
                BrowserProfile sel = browserBox.SelectedItem as BrowserProfile;
                bool hasSource = (sel != null && !string.IsNullOrEmpty(sel.ProfileDir));
                chkBookmarks.Enabled = hasSource;
                chkHistory.Enabled = hasSource;
                chkCookies.Enabled = hasSource;
                chkPasswords.Enabled = hasSource;
            };

            langBox.SelectedIndexChanged += (s, e) => applyLocale();
            browserBox.SelectedIndexChanged += (s, e) => updateCheckboxes();

            applyLocale();
            if (browsers.Count > 1)
            {
                browserBox.SelectedIndex = 1; // Автовыбор первого найденного браузера
            }
            updateCheckboxes();

            int exitCode = 1;
            btnStart.Click += (s, e) =>
            {
                bool ru = (langBox.SelectedIndex == 1);
                btnStart.Enabled = false;
                statusLbl.Text = ru ? "Применение настроек и импорт..." : "Applying settings and importing...";
                Application.DoEvents();

                try
                {
                    // 1. Сохраняем язык
                    string langCode = ru ? "ru" : "en-US";
                    File.WriteAllText(Path.Combine(userDataDir, "cat_lang.txt"), langCode + "\r\n", new UTF8Encoding(false));

                    // 2. Настраиваем режим Tor / Direct
                    string proxyFile = Path.Combine(baseDir, "cat_proxy.txt");
                    if (rbDirect.Checked)
                    {
                        File.WriteAllText(proxyFile, "# Direct mode (Tor disabled)\r\nDIRECT\r\n", new UTF8Encoding(false));
                    }
                    else if (File.Exists(proxyFile))
                    {
                        try { File.Delete(proxyFile); } catch { }
                    }

                    // 3. Импорт данных из выбранного браузера
                    BrowserProfile sel = browserBox.SelectedItem as BrowserProfile;
                    if (sel != null && !string.IsNullOrEmpty(sel.ProfileDir))
                    {
                        string dstDefault = Path.Combine(userDataDir, "Default");
                        Directory.CreateDirectory(dstDefault);

                        if (chkBookmarks.Checked)
                        {
                            SafeCopy(Path.Combine(sel.ProfileDir, "Bookmarks"), Path.Combine(dstDefault, "Bookmarks"));
                        }
                        if (chkHistory.Checked)
                        {
                            SafeCopy(Path.Combine(sel.ProfileDir, "History"), Path.Combine(dstDefault, "History"));
                            SafeCopy(Path.Combine(sel.ProfileDir, "Top Sites"), Path.Combine(dstDefault, "Top Sites"));
                            SafeCopy(Path.Combine(sel.ProfileDir, "Favicons"), Path.Combine(dstDefault, "Favicons"));
                        }
                        if (chkCookies.Checked)
                        {
                            string dstNet = Path.Combine(dstDefault, "Network");
                            Directory.CreateDirectory(dstNet);
                            SafeCopy(Path.Combine(sel.ProfileDir, "Network", "Cookies"), Path.Combine(dstNet, "Cookies"));
                            SafeCopy(Path.Combine(sel.ProfileDir, "Cookies"), Path.Combine(dstNet, "Cookies"));
                        }
                        if (chkPasswords.Checked)
                        {
                            SafeCopy(Path.Combine(sel.ProfileDir, "Login Data"), Path.Combine(dstDefault, "Login Data"));
                            SafeCopy(Path.Combine(sel.ProfileDir, "Web Data"), Path.Combine(dstDefault, "Web Data"));
                        }
                    }

                    // 4. Отмечаем, что первичная настройка завершена
                    File.WriteAllText(Path.Combine(userDataDir, "cat_setup_done"), "1\r\n", new UTF8Encoding(false));
                    exitCode = 0;
                    form.Close();
                }
                catch (Exception ex)
                {
                    btnStart.Enabled = true;
                    statusLbl.Text = ex.Message;
                }
            };

            form.ShowDialog();
            return exitCode;
        }
    }

    private static List<BrowserProfile> DetectBrowsers()
    {
        List<BrowserProfile> list = new List<BrowserProfile>();
        list.Add(new BrowserProfile { Name = "Don't import (clean start)", ProfileDir = null });

        string local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
        string roaming = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);

        string[,] candidates = new string[,]
        {
            { "Google Chrome", Path.Combine(local, @"Google\Chrome\User Data\Default") },
            { "Microsoft Edge", Path.Combine(local, @"Microsoft\Edge\User Data\Default") },
            { "Brave Browser", Path.Combine(local, @"BraveSoftware\Brave-Browser\User Data\Default") },
            { "Opera GX", Path.Combine(roaming, @"Opera Software\Opera GX Stable") },
            { "Opera", Path.Combine(roaming, @"Opera Software\Opera Stable") },
            { "Vivaldi", Path.Combine(local, @"Vivaldi\User Data\Default") },
            { "Yandex Browser", Path.Combine(local, @"Yandex\YandexBrowser\User Data\Default") }
        };

        for (int i = 0; i < candidates.GetLength(0); i++)
        {
            string name = candidates[i, 0];
            string dir = candidates[i, 1];
            if (Directory.Exists(dir) &&
                (File.Exists(Path.Combine(dir, "History")) || File.Exists(Path.Combine(dir, "Bookmarks"))))
            {
                list.Add(new BrowserProfile { Name = name, ProfileDir = dir });
            }
        }
        return list;
    }

    private static void SafeCopy(string src, string dst)
    {
        if (!File.Exists(src)) return;
        try
        {
            using (FileStream inStream = new FileStream(src, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
            using (FileStream outStream = new FileStream(dst, FileMode.Create, FileAccess.Write, FileShare.None))
            {
                inStream.CopyTo(outStream);
            }
        }
        catch { }
    }
}
