using System;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

internal sealed class SubStream : Stream
{
    private readonly Stream _base;
    private readonly long _offset;
    private readonly long _length;
    private long _pos;

    public SubStream(Stream baseStream, long offset, long length)
    {
        _base = baseStream;
        _offset = offset;
        _length = length;
        _pos = 0;
        _base.Seek(_offset, SeekOrigin.Begin);
    }

    public override bool CanRead { get { return true; } }
    public override bool CanSeek { get { return true; } }
    public override bool CanWrite { get { return false; } }
    public override long Length { get { return _length; } }
    public override long Position
    {
        get { return _pos; }
        set { Seek(value, SeekOrigin.Begin); }
    }

    public override int Read(byte[] buffer, int offset, int count)
    {
        long rem = _length - _pos;
        if (rem <= 0) return 0;
        if (count > rem) count = (int)rem;
        _base.Seek(_offset + _pos, SeekOrigin.Begin);
        int read = _base.Read(buffer, offset, count);
        _pos += read;
        return read;
    }

    public override long Seek(long offset, SeekOrigin origin)
    {
        long target = _pos;
        if (origin == SeekOrigin.Begin) target = offset;
        else if (origin == SeekOrigin.Current) target = _pos + offset;
        else if (origin == SeekOrigin.End) target = _length + offset;
        if (target < 0) target = 0;
        if (target > _length) target = _length;
        _pos = target;
        return _pos;
    }

    public override void Flush() { }
    public override void SetLength(long value) { throw new NotSupportedException(); }
    public override void Write(byte[] buffer, int offset, int count) { throw new NotSupportedException(); }
}

internal static class CatSetup
{
    private const string MagicFooter = "CATSFX01";
    private const string AppVersion = "1.2.0";

    [DllImport("shell32.dll")]
    private static extern void SHChangeNotify(int wEventId, uint uFlags, IntPtr dwItem1, IntPtr dwItem2);

    [DllImport("user32.dll")]
    private static extern bool SetProcessDpiAwarenessContext(IntPtr dpiFlag);

    [DllImport("user32.dll")]
    private static extern bool SetProcessDPIAware();

    [DllImport("user32.dll")]
    private static extern uint GetDpiForWindow(IntPtr hwnd);

    [DllImport("dwmapi.dll")]
    private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);

    [StructLayout(LayoutKind.Sequential)]
    private struct MARGINS { public int left, right, top, bottom; }

    [DllImport("dwmapi.dll")]
    private static extern int DwmExtendFrameIntoClientArea(IntPtr hwnd, ref MARGINS margins);

    [DllImport("user32.dll")]
    private static extern bool ReleaseCapture();

    [DllImport("user32.dll")]
    private static extern IntPtr SendMessage(IntPtr hWnd, int msg, IntPtr wParam, IntPtr lParam);

    private static void EnableHighDpi()
    {
        try
        {
            // DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2 = -4
            if (!SetProcessDpiAwarenessContext(new IntPtr(-4)))
            {
                SetProcessDPIAware();
            }
        }
        catch
        {
            try { SetProcessDPIAware(); } catch { }
        }
    }

    [STAThread]
    private static void Main(string[] args)
    {
        EnableHighDpi();

        bool silent = false;
        bool relaunch = false;
        foreach (string a in args)
        {
            if (a.Equals("/S", StringComparison.OrdinalIgnoreCase) ||
                a.Equals("--silent", StringComparison.OrdinalIgnoreCase))
            {
                silent = true;
            }
            else if (a.Equals("--relaunch", StringComparison.OrdinalIgnoreCase))
            {
                relaunch = true;
            }
        }

        if (silent)
        {
            try
            {
                RunInstall(true, null);
                if (relaunch)
                {
                    string exe = Path.Combine(InstallDir, "CatBrowser.exe");
                    if (File.Exists(exe)) Process.Start(exe);
                }
            }
            catch
            {
                Environment.Exit(1);
            }
            return;
        }

        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        Application.Run(new SetupForm());
    }

    internal static string InstallDir
    {
        get
        {
            return Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "CatBrowser",
                "Application");
        }
    }

    internal static void RunInstall(bool createDesktopShortcut, Action<int, string> report)
    {
        Action<int, string> log = delegate(int p, string s)
        {
            if (report != null) report(p, s);
        };

        log(4, "Closing running Cat Browser processes...");
        foreach (string procName in new[] { "cat", "CatBrowser", "CatWelcome", "CatUpdater", "tor" })
        {
            foreach (Process p in Process.GetProcessesByName(procName))
            {
                try { p.Kill(); p.WaitForExit(3000); } catch { }
            }
        }

        string selfExe = Process.GetCurrentProcess().MainModule.FileName;
        string targetDir = InstallDir;
        Directory.CreateDirectory(targetDir);

        log(10, "Extracting Cat Browser...");
        using (FileStream fs = new FileStream(selfExe, FileMode.Open, FileAccess.Read, FileShare.Read))
        {
            if (fs.Length < 24)
                throw new InvalidOperationException("Installer package is corrupted (missing archive).");

            fs.Seek(-16, SeekOrigin.End);
            byte[] footer = new byte[16];
            fs.Read(footer, 0, 16);

            string magic = Encoding.ASCII.GetString(footer, 8, 8);
            if (magic != MagicFooter)
                throw new InvalidOperationException("Embedded payload archive not found in CatBrowserSetup.exe.");

            long zipOffset = BitConverter.ToInt64(footer, 0);
            long zipLength = (fs.Length - 16) - zipOffset;

            using (SubStream sub = new SubStream(fs, zipOffset, zipLength))
            using (ZipArchive archive = new ZipArchive(sub, ZipArchiveMode.Read, true))
            {
                int total = archive.Entries.Count;
                int done = 0;

                foreach (ZipArchiveEntry entry in archive.Entries)
                {
                    string relPath = entry.FullName.Replace('/', '\\');
                    string destPath = Path.Combine(targetDir, relPath);

                    if (string.IsNullOrEmpty(entry.Name))
                    {
                        Directory.CreateDirectory(destPath);
                    }
                    else
                    {
                        Directory.CreateDirectory(Path.GetDirectoryName(destPath));
                        using (Stream es = entry.Open())
                        using (FileStream outFs = new FileStream(destPath, FileMode.Create, FileAccess.Write, FileShare.None))
                        {
                            es.CopyTo(outFs);
                        }
                    }

                    done++;
                    if (total > 0 && (done % 4 == 0 || done == total))
                    {
                        int pct = 10 + (int)((done * 76.0) / total);
                        log(pct, "Installing files (" + done + " / " + total + ")...");
                    }
                }
            }
        }

        log(89, "Creating shortcuts...");
        string launcherExe = Path.Combine(targetDir, "CatBrowser.exe");
        string catExe = Path.Combine(targetDir, "cat.exe");
        string primaryExe = File.Exists(launcherExe) ? launcherExe : catExe;

        if (createDesktopShortcut)
        {
            CreateShortcut(
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), "Cat Browser.lnk"),
                primaryExe, targetDir, "Cat Browser — minimal, fast and private browser");
        }

        CreateShortcut(
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), "Cat Browser.lnk"),
            primaryExe, targetDir, "Cat Browser — minimal, fast and private browser");

        log(94, "Registering Cat Browser in Windows...");
        try { File.WriteAllText(Path.Combine(targetDir, "cat_version.txt"), AppVersion, new UTF8Encoding(false)); } catch { }
        RegisterWindowsDefaultBrowser(targetDir, primaryExe);
        RegisterUninstaller(targetDir, primaryExe);

        SHChangeNotify(0x08000000, 0x0000, IntPtr.Zero, IntPtr.Zero);
        log(100, "Cat Browser is installed and ready to launch.");
    }

    private static void CreateShortcut(string lnkPath, string targetExe, string workDir, string desc)
    {
        Type shellType = Type.GetTypeFromProgID("WScript.Shell");
        object shell = Activator.CreateInstance(shellType);
        object shortcut = shellType.InvokeMember(
            "CreateShortcut",
            BindingFlags.InvokeMethod,
            null, shell, new object[] { lnkPath });

        Type scType = shortcut.GetType();
        scType.InvokeMember("TargetPath", BindingFlags.SetProperty, null, shortcut, new object[] { targetExe });
        scType.InvokeMember("WorkingDirectory", BindingFlags.SetProperty, null, shortcut, new object[] { workDir });
        scType.InvokeMember("IconLocation", BindingFlags.SetProperty, null, shortcut, new object[] { targetExe + ",0" });
        scType.InvokeMember("Description", BindingFlags.SetProperty, null, shortcut, new object[] { desc });
        scType.InvokeMember("Save", BindingFlags.InvokeMethod, null, shortcut, null);
    }

    private static void RegisterWindowsDefaultBrowser(string installDir, string exePath)
    {
        const string progId = "CatBrowserHTML";
        const string clientKey = @"Software\Clients\StartMenuInternet\CatBrowser";

        using (RegistryKey k = Registry.CurrentUser.CreateSubKey(@"Software\Classes\" + progId))
        {
            k.SetValue("", "Cat Browser HTML Document");
            k.SetValue("URL Protocol", "");
        }
        using (RegistryKey k = Registry.CurrentUser.CreateSubKey(@"Software\Classes\" + progId + @"\DefaultIcon"))
        {
            k.SetValue("", exePath + ",0");
        }
        using (RegistryKey k = Registry.CurrentUser.CreateSubKey(@"Software\Classes\" + progId + @"\shell\open\command"))
        {
            k.SetValue("", "\"" + exePath + "\" \"%1\"");
        }

        using (RegistryKey k = Registry.CurrentUser.CreateSubKey(clientKey))
        {
            k.SetValue("", "Cat Browser");
        }
        using (RegistryKey k = Registry.CurrentUser.CreateSubKey(clientKey + @"\DefaultIcon"))
        {
            k.SetValue("", exePath + ",0");
        }
        using (RegistryKey k = Registry.CurrentUser.CreateSubKey(clientKey + @"\shell\open\command"))
        {
            k.SetValue("", "\"" + exePath + "\"");
        }

        string capKey = clientKey + @"\Capabilities";
        using (RegistryKey k = Registry.CurrentUser.CreateSubKey(capKey))
        {
            k.SetValue("ApplicationName", "Cat Browser");
            k.SetValue("ApplicationDescription", "Minimal, fast and private browser");
            k.SetValue("ApplicationIcon", exePath + ",0");
        }
        using (RegistryKey k = Registry.CurrentUser.CreateSubKey(capKey + @"\URLAssociations"))
        {
            k.SetValue("http", progId);
            k.SetValue("https", progId);
            k.SetValue("ftp", progId);
        }
        using (RegistryKey k = Registry.CurrentUser.CreateSubKey(capKey + @"\FileAssociations"))
        {
            k.SetValue(".htm", progId);
            k.SetValue(".html", progId);
            k.SetValue(".shtml", progId);
            k.SetValue(".xhtml", progId);
            k.SetValue(".webp", progId);
            k.SetValue(".pdf", progId);
        }
        using (RegistryKey k = Registry.CurrentUser.CreateSubKey(@"Software\RegisteredApplications"))
        {
            k.SetValue("Cat Browser", capKey);
        }
    }

    private static void RegisterUninstaller(string installDir, string exePath)
    {
        string uninstallExe = Path.Combine(installDir, "Uninstall-CatBrowser.exe");
        long totalBytes = 0;
        foreach (string f in Directory.GetFiles(installDir, "*", SearchOption.AllDirectories))
        {
            try { totalBytes += new FileInfo(f).Length; } catch { }
        }

        using (RegistryKey k = Registry.CurrentUser.CreateSubKey(@"Software\Microsoft\Windows\CurrentVersion\Uninstall\CatBrowser"))
        {
            k.SetValue("DisplayName", "Cat Browser");
            k.SetValue("DisplayVersion", AppVersion);
            k.SetValue("Publisher", "Cat Project");
            k.SetValue("DisplayIcon", exePath + ",0");
            k.SetValue("InstallLocation", installDir);
            k.SetValue("UninstallString", "\"" + uninstallExe + "\"");
            k.SetValue("QuietUninstallString", "\"" + uninstallExe + "\" /S");
            k.SetValue("EstimatedSize", (int)(totalBytes / 1024), RegistryValueKind.DWord);
            k.SetValue("NoModify", 1, RegistryValueKind.DWord);
            k.SetValue("NoRepair", 1, RegistryValueKind.DWord);
        }
    }

    private static GraphicsPath RoundedRect(RectangleF r, float radius)
    {
        GraphicsPath p = new GraphicsPath();
        float d = Math.Min(radius * 2f, Math.Min(r.Width, r.Height));
        if (d <= 0.5f)
        {
            p.AddRectangle(r);
            return p;
        }
        p.AddArc(r.X, r.Y, d, d, 180, 90);
        p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
        p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
        p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
        p.CloseFigure();
        return p;
    }

    private static Image LoadHighResLogo()
    {
        try
        {
            Assembly asm = Assembly.GetExecutingAssembly();
            using (Stream s = asm.GetManifestResourceStream("cat_logo.png"))
            {
                if (s != null)
                {
                    using (Image tmp = Image.FromStream(s))
                    {
                        return new Bitmap(tmp);
                    }
                }
            }
        }
        catch { }

        try
        {
            Icon ic = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
            if (ic != null) return ic.ToBitmap();
        }
        catch { }

        return null;
    }

    private sealed class SetupForm : Form
    {
        private readonly float _scale;
        private readonly Image _logo;
        private readonly System.Windows.Forms.Timer _animTimer;

        private bool _installing;
        private bool _finished;
        private bool _createDesktopShortcut = true;
        private int _targetProgress;
        private float _displayProgress;
        private string _statusText;

        // Interactive rects (physical pixels)
        private RectangleF _closeBtnRect;
        private RectangleF _minBtnRect;
        private RectangleF _checkboxHitRect;
        private RectangleF _checkboxBoxRect;
        private RectangleF _secondaryBtnRect;
        private RectangleF _primaryBtnRect;

        // Hover / press state
        private bool _hoverClose;
        private bool _hoverMin;
        private bool _hoverCheckbox;
        private bool _hoverSecondary;
        private bool _hoverPrimary;
        private bool _pressSecondary;
        private bool _pressPrimary;

        private float S(float dip) { return dip * _scale; }
        private int Si(float dip) { return (int)Math.Round(dip * _scale); }

        private Font MakeFont(float pt, FontStyle style)
        {
            // Since we use AutoScaleMode.None and render directly in physical pixels,
            // specify GraphicsUnit.Pixel scaled by _scale for razor-sharp DPI-exact typography!
            float px = pt * (96f / 72f) * _scale;
            try { return new Font("Segoe UI Variable Text", px, style, GraphicsUnit.Pixel); }
            catch
            {
                return new Font("Segoe UI", px, style, GraphicsUnit.Pixel);
            }
        }

        private Font MakeDisplayFont(float pt, FontStyle style)
        {
            float px = pt * (96f / 72f) * _scale;
            try { return new Font("Segoe UI Variable Display", px, style, GraphicsUnit.Pixel); }
            catch
            {
                return new Font("Segoe UI", px, style, GraphicsUnit.Pixel);
            }
        }

        public SetupForm()
        {
            float dpi = 96f;
            using (Graphics g = CreateGraphics())
            {
                dpi = g.DpiX;
            }
            _scale = dpi / 96f;
            _logo = LoadHighResLogo();
            _statusText = InstallDir;

            Text = "Cat Browser Setup";
            AutoScaleMode = AutoScaleMode.None;
            FormBorderStyle = FormBorderStyle.None;
            StartPosition = FormStartPosition.CenterScreen;
            ClientSize = new Size(Si(488), Si(372));
            BackColor = Color.FromArgb(250, 250, 252);
            DoubleBuffered = true;

            SetStyle(ControlStyles.AllPaintingInWmPaint |
                     ControlStyles.OptimizedDoubleBuffer |
                     ControlStyles.UserPaint |
                     ControlStyles.ResizeRedraw, true);

            try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }

            ComputeLayout();

            _animTimer = new System.Windows.Forms.Timer { Interval = 16 };
            _animTimer.Tick += delegate
            {
                float diff = _targetProgress - _displayProgress;
                if (Math.Abs(diff) < 0.15f)
                {
                    _displayProgress = _targetProgress;
                    if (!_installing) _animTimer.Stop();
                }
                else
                {
                    _displayProgress += diff * 0.22f;
                }
                Invalidate();
            };
        }

        protected override void OnHandleCreated(EventArgs e)
        {
            base.OnHandleCreated(e);
            try
            {
                uint realDpi = GetDpiForWindow(Handle);
                if (realDpi >= 96 && Math.Abs((realDpi / 96f) - _scale) > 0.01f)
                {
                    // Already scaled cleanly at system DPI; DWM attributes below apply natively.
                }
                // Native Windows 11 rounded corners + soft drop shadow + subtle hairline border
                int cornerPref = 2; // DWMWCP_ROUND
                DwmSetWindowAttribute(Handle, 33, ref cornerPref, sizeof(int));
                int borderColor = unchecked((int)0x00EAEBF0); // subtle cool-gray border (BGR)
                DwmSetWindowAttribute(Handle, 34, ref borderColor, sizeof(int));
                MARGINS m = new MARGINS { left = 0, right = 0, top = 0, bottom = 1 };
                DwmExtendFrameIntoClientArea(Handle, ref m);
            }
            catch { }
        }

        private void ComputeLayout()
        {
            float padX = S(28);
            float w = ClientSize.Width;
            float h = ClientSize.Height;

            // Crisp Windows 11 caption buttons (Minimize, Close) top-right
            float capW = S(42);
            float capH = S(32);
            _closeBtnRect = new RectangleF(w - capW, 0, capW, capH);
            _minBtnRect = new RectangleF(w - capW * 2f, 0, capW, capH);

            // Checkbox inside info card
            float cardY = S(204);
            _checkboxBoxRect = new RectangleF(padX + S(16), cardY + S(55), S(16), S(16));
            _checkboxHitRect = new RectangleF(padX + S(12), cardY + S(49), S(220), S(28));

            // Footer pill buttons
            float btnH = S(40);
            float btnY = h - S(24) - btnH;
            float primaryW = S(176);
            float secondaryW = S(104);
            float gap = S(10);

            _primaryBtnRect = new RectangleF(w - padX - primaryW, btnY, primaryW, btnH);
            _secondaryBtnRect = new RectangleF(_primaryBtnRect.X - gap - secondaryW, btnY, secondaryW, btnH);
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;

            float w = ClientSize.Width;
            float h = ClientSize.Height;
            float padX = S(28);

            // 1. Clean subtle vertical background gradient
            using (LinearGradientBrush bg = new LinearGradientBrush(
                new RectangleF(0, 0, w, h),
                Color.FromArgb(255, 255, 255),
                Color.FromArgb(245, 247, 251),
                LinearGradientMode.Vertical))
            {
                g.FillRectangle(bg, 0, 0, w, h);
            }

            // Soft radial ambient glow behind the hero emblem
            using (GraphicsPath glowPath = new GraphicsPath())
            {
                RectangleF glowRect = new RectangleF(w * 0.5f - S(160), -S(40), S(320), S(210));
                glowPath.AddEllipse(glowRect);
                using (PathGradientBrush pgb = new PathGradientBrush(glowPath))
                {
                    pgb.CenterColor = Color.FromArgb(24, 99, 102, 241); // ultra-soft indigo tint
                    pgb.SurroundColors = new[] { Color.FromArgb(0, 255, 255, 255) };
                    g.FillPath(pgb, glowPath);
                }
            }

            // 2. Top-left subtle version badge + Top-right Windows 11 Minimize & Close buttons
            using (Font badgeFont = MakeFont(8.2f, FontStyle.Regular))
            {
                string verText = "v" + AppVersion + "  •  Chromium 158";
                SizeF sz = g.MeasureString(verText, badgeFont);
                float bw = sz.Width + S(16);
                float bh = S(22);
                RectangleF badgeRect = new RectangleF(S(16), S(13), bw, bh);
                using (GraphicsPath bp = RoundedRect(badgeRect, bh / 2f))
                using (SolidBrush bbg = new SolidBrush(Color.FromArgb(241, 243, 248)))
                using (Pen bpen = new Pen(Color.FromArgb(228, 231, 239), S(1)))
                using (SolidBrush bfg = new SolidBrush(Color.FromArgb(100, 106, 120)))
                {
                    g.FillPath(bbg, bp);
                    g.DrawPath(bpen, bp);
                    StringFormat sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center };
                    g.DrawString(verText, badgeFont, bfg, badgeRect, sf);
                }
            }

            DrawWinCaptionButton(g, _minBtnRect, false, _hoverMin, true);
            DrawWinCaptionButton(g, _closeBtnRect, true, _hoverClose && !_installing, !_installing);

            // 3. Hero Section: Squircle Logo Card + Crisp Cat Logo
            float iconCardSize = S(68);
            RectangleF iconCard = new RectangleF((w - iconCardSize) / 2f, S(34), iconCardSize, iconCardSize);

            // Soft drop shadow under icon card
            for (int i = 3; i >= 1; i--)
            {
                RectangleF sh = new RectangleF(iconCard.X - S(i * 0.6f), iconCard.Y + S(i * 1.8f),
                                               iconCard.Width + S(i * 1.2f), iconCard.Height + S(i * 0.8f));
                using (GraphicsPath sp = RoundedRect(sh, S(18)))
                using (SolidBrush sb = new SolidBrush(Color.FromArgb(10, 15, 23, 42)))
                {
                    g.FillPath(sb, sp);
                }
            }

            using (GraphicsPath icp = RoundedRect(iconCard, S(18)))
            using (LinearGradientBrush icbg = new LinearGradientBrush(iconCard,
                Color.FromArgb(255, 255, 255), Color.FromArgb(247, 248, 252), LinearGradientMode.Vertical))
            using (Pen icpen = new Pen(Color.FromArgb(226, 229, 237), S(1)))
            {
                g.FillPath(icbg, icp);
                g.DrawPath(icpen, icp);
            }

            if (_logo != null)
            {
                float inset = S(8.5f);
                RectangleF logoRect = new RectangleF(iconCard.X + inset, iconCard.Y + inset,
                                                     iconCard.Width - inset * 2, iconCard.Height - inset * 2);
                g.DrawImage(_logo, logoRect);
            }

            // Title & Subtitle
            StringFormat centerSf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Near };
            using (Font titleFont = MakeDisplayFont(18.5f, FontStyle.Bold))
            using (SolidBrush titleBrush = new SolidBrush(Color.FromArgb(17, 19, 24)))
            {
                g.DrawString("Cat Browser", titleFont, titleBrush, new RectangleF(0, S(112), w, S(34)), centerSf);
            }

            using (Font subFont = MakeFont(9.5f, FontStyle.Regular))
            using (SolidBrush subBrush = new SolidBrush(Color.FromArgb(104, 110, 124)))
            {
                g.DrawString("Minimal, fast & private browser for Windows", subFont, subBrush,
                             new RectangleF(0, S(143), w, S(22)), centerSf);
            }

            // 4. Three Feature Pills centered cleanly
            DrawFeaturePills(g, w, S(170));

            // 5. Rounded Card (Pre-install Info OR Live Progress OR Completed)
            RectangleF card = new RectangleF(padX, S(204), w - padX * 2, S(90));
            using (GraphicsPath cp = RoundedRect(card, S(14)))
            using (SolidBrush cbg = new SolidBrush(Color.White))
            using (Pen cpen = new Pen(Color.FromArgb(229, 232, 240), S(1)))
            {
                g.FillPath(cbg, cp);
                g.DrawPath(cpen, cp);
            }

            if (!_installing && !_finished)
            {
                // Location label + path
                using (Font lblFont = MakeFont(8.2f, FontStyle.Bold))
                using (Font pathFont = MakeFont(8.6f, FontStyle.Regular))
                using (SolidBrush lblBr = new SolidBrush(Color.FromArgb(128, 134, 148)))
                using (SolidBrush pathBr = new SolidBrush(Color.FromArgb(35, 39, 48)))
                using (SolidBrush tagBr = new SolidBrush(Color.FromArgb(16, 145, 96)))
                {
                    g.DrawString("INSTALL LOCATION", lblFont, lblBr, card.X + S(16), card.Y + S(12));
                    StringFormat rightSf = new StringFormat { Alignment = StringAlignment.Far };
                    g.DrawString("No admin required", lblFont, tagBr,
                                 new RectangleF(card.X, card.Y + S(12), card.Width - S(16), S(16)), rightSf);

                    StringFormat ellipSf = new StringFormat { Trimming = StringTrimming.EllipsisPath, FormatFlags = StringFormatFlags.NoWrap };
                    g.DrawString(InstallDir, pathFont, pathBr,
                                 new RectangleF(card.X + S(16), card.Y + S(28), card.Width - S(32), S(18)), ellipSf);
                }

                // Custom crisp vector checkbox: Create Desktop shortcut
                DrawCheckbox(g, _checkboxBoxRect, _createDesktopShortcut, _hoverCheckbox);
                using (Font cbFont = MakeFont(9.0f, FontStyle.Regular))
                using (SolidBrush cbBr = new SolidBrush(Color.FromArgb(46, 51, 62)))
                {
                    StringFormat vCenter = new StringFormat { LineAlignment = StringAlignment.Center };
                    g.DrawString("Create Desktop shortcut", cbFont, cbBr,
                                 new RectangleF(_checkboxBoxRect.Right + S(8), _checkboxBoxRect.Y - S(1), S(200), _checkboxBoxRect.Height + S(2)), vCenter);
                }
            }
            else
            {
                // Live installation / Completion state inside the rounded card
                using (Font stFont = MakeFont(9.2f, _finished ? FontStyle.Bold : FontStyle.Regular))
                using (Font pctFont = MakeFont(9.5f, FontStyle.Bold))
                using (SolidBrush stBr = new SolidBrush(_finished ? Color.FromArgb(15, 138, 89) : Color.FromArgb(32, 36, 46)))
                using (SolidBrush pctBr = new SolidBrush(_finished ? Color.FromArgb(15, 138, 89) : Color.FromArgb(20, 22, 28)))
                {
                    StringFormat ellipSf = new StringFormat { Trimming = StringTrimming.EllipsisCharacter, FormatFlags = StringFormatFlags.NoWrap };
                    g.DrawString(_statusText, stFont, stBr,
                                 new RectangleF(card.X + S(16), card.Y + S(18), card.Width - S(76), S(22)), ellipSf);

                    StringFormat rightSf = new StringFormat { Alignment = StringAlignment.Far };
                    string pctStr = ((int)Math.Round(_displayProgress)) + "%";
                    g.DrawString(pctStr, pctFont, pctBr,
                                 new RectangleF(card.Right - S(62), card.Y + S(18), S(46), S(22)), rightSf);
                }

                // Sleek pill progress track
                RectangleF track = new RectangleF(card.X + S(16), card.Y + S(50), card.Width - S(32), S(10));
                using (GraphicsPath tp = RoundedRect(track, track.Height / 2f))
                using (SolidBrush tbg = new SolidBrush(Color.FromArgb(234, 237, 244)))
                {
                    g.FillPath(tbg, tp);
                }

                if (_displayProgress > 0.2f)
                {
                    float fillW = Math.Max(track.Height, track.Width * (_displayProgress / 100f));
                    if (fillW > track.Width) fillW = track.Width;
                    RectangleF fillRect = new RectangleF(track.X, track.Y, fillW, track.Height);
                    Color cStart = _finished ? Color.FromArgb(16, 185, 129) : Color.FromArgb(24, 26, 34);
                    Color cEnd = _finished ? Color.FromArgb(5, 150, 105) : Color.FromArgb(79, 70, 229);
                    using (GraphicsPath fp = RoundedRect(fillRect, track.Height / 2f))
                    using (LinearGradientBrush fbg = new LinearGradientBrush(fillRect, cStart, cEnd, LinearGradientMode.Horizontal))
                    {
                        g.FillPath(fbg, fp);
                    }
                }
            }

            // 6. Footer Buttons (Secondary + Primary Pill)
            string secLabel = _finished ? "Close" : "Cancel";
            string priLabel = _finished ? "Launch Cat Browser" : (_installing ? "Installing..." : "Install Cat Browser");

            DrawPillButton(g, _secondaryBtnRect, secLabel, false, !_installing, _hoverSecondary, _pressSecondary);
            DrawPillButton(g, _primaryBtnRect, priLabel, true, !_installing, _hoverPrimary, _pressPrimary);
        }

        private void DrawWinCaptionButton(Graphics g, RectangleF rect, bool isClose, bool hover, bool enabled)
        {
            if (hover)
            {
                Color hoverBg = isClose ? Color.FromArgb(232, 17, 35) : Color.FromArgb(235, 237, 244);
                using (SolidBrush b = new SolidBrush(hoverBg))
                {
                    g.FillRectangle(b, rect);
                }
            }

            Color glyphColor = !enabled
                ? Color.FromArgb(190, 194, 204)
                : (hover && isClose ? Color.White : Color.FromArgb(46, 51, 62));

            float cx = rect.X + rect.Width / 2f;
            float cy = rect.Y + rect.Height / 2f;
            using (Pen gp = new Pen(glyphColor, S(1.2f)))
            {
                gp.StartCap = LineCap.Round;
                gp.EndCap = LineCap.Round;
                if (isClose)
                {
                    float d = S(4.6f);
                    g.DrawLine(gp, cx - d, cy - d, cx + d, cy + d);
                    g.DrawLine(gp, cx + d, cy - d, cx - d, cy + d);
                }
                else
                {
                    float d = S(5.2f);
                    g.DrawLine(gp, cx - d, cy, cx + d, cy);
                }
            }
        }

        private void DrawFeaturePills(Graphics g, float totalW, float y)
        {
            string[] labels = { "Built-in Tor", "Zero Telemetry", "uBlock Lite" };
            Color[] bgs = {
                Color.FromArgb(241, 238, 255),
                Color.FromArgb(234, 251, 243),
                Color.FromArgb(239, 243, 250)
            };
            Color[] dots = {
                Color.FromArgb(109, 74, 255),
                Color.FromArgb(16, 163, 107),
                Color.FromArgb(71, 85, 105)
            };
            Color[] fgs = {
                Color.FromArgb(79, 53, 186),
                Color.FromArgb(14, 122, 81),
                Color.FromArgb(51, 65, 85)
            };

            using (Font pf = MakeFont(8.2f, FontStyle.Bold))
            {
                float gap = S(8);
                float h = S(22);
                float[] widths = new float[labels.Length];
                float sumW = 0;
                for (int i = 0; i < labels.Length; i++)
                {
                    SizeF sz = g.MeasureString(labels[i], pf);
                    widths[i] = sz.Width + S(24);
                    sumW += widths[i];
                }
                sumW += gap * (labels.Length - 1);

                float x = (totalW - sumW) / 2f;
                StringFormat sf = new StringFormat { LineAlignment = StringAlignment.Center };
                for (int i = 0; i < labels.Length; i++)
                {
                    RectangleF pr = new RectangleF(x, y, widths[i], h);
                    using (GraphicsPath pp = RoundedRect(pr, h / 2f))
                    using (SolidBrush bgb = new SolidBrush(bgs[i]))
                    using (SolidBrush dotb = new SolidBrush(dots[i]))
                    using (SolidBrush fgb = new SolidBrush(fgs[i]))
                    {
                        g.FillPath(bgb, pp);
                        float dr = S(5.2f);
                        g.FillEllipse(dotb, pr.X + S(8), pr.Y + (h - dr) / 2f, dr, dr);
                        g.DrawString(labels[i], pf, fgb, new RectangleF(pr.X + S(16), pr.Y, pr.Width - S(18), h), sf);
                    }
                    x += widths[i] + gap;
                }
            }
        }

        private void DrawCheckbox(Graphics g, RectangleF r, bool isChecked, bool hover)
        {
            using (GraphicsPath p = RoundedRect(r, S(4.5f)))
            {
                if (isChecked)
                {
                    using (SolidBrush b = new SolidBrush(hover ? Color.FromArgb(38, 42, 54) : Color.FromArgb(20, 22, 28)))
                    {
                        g.FillPath(b, p);
                    }
                    using (Pen cp = new Pen(Color.White, S(1.8f)))
                    {
                        cp.StartCap = LineCap.Round;
                        cp.EndCap = LineCap.Round;
                        cp.LineJoin = LineJoin.Round;
                        g.DrawLines(cp, new[] {
                            new PointF(r.X + r.Width * 0.24f, r.Y + r.Height * 0.52f),
                            new PointF(r.X + r.Width * 0.43f, r.Y + r.Height * 0.72f),
                            new PointF(r.X + r.Width * 0.77f, r.Y + r.Height * 0.30f)
                        });
                    }
                }
                else
                {
                    using (SolidBrush b = new SolidBrush(hover ? Color.FromArgb(245, 246, 250) : Color.White))
                    using (Pen pen = new Pen(hover ? Color.FromArgb(140, 146, 160) : Color.FromArgb(196, 201, 214), S(1.2f)))
                    {
                        g.FillPath(b, p);
                        g.DrawPath(pen, p);
                    }
                }
            }
        }

        private void DrawPillButton(Graphics g, RectangleF r, string text, bool primary, bool enabled, bool hover, bool press)
        {
            float rad = S(11);
            using (GraphicsPath p = RoundedRect(r, rad))
            {
                if (primary)
                {
                    Color bg = !enabled
                        ? Color.FromArgb(148, 152, 164)
                        : (press ? Color.FromArgb(12, 13, 18) : (hover ? Color.FromArgb(38, 41, 52) : Color.FromArgb(20, 22, 28)));
                    using (SolidBrush b = new SolidBrush(bg))
                    {
                        g.FillPath(b, p);
                    }
                }
                else
                {
                    Color bg = !enabled
                        ? Color.FromArgb(245, 246, 249)
                        : (press ? Color.FromArgb(232, 235, 242) : (hover ? Color.FromArgb(240, 242, 248) : Color.White));
                    using (SolidBrush b = new SolidBrush(bg))
                    using (Pen pen = new Pen(Color.FromArgb(222, 226, 236), S(1)))
                    {
                        g.FillPath(b, p);
                        g.DrawPath(pen, p);
                    }
                }
            }

            using (Font bf = MakeFont(9.5f, primary ? FontStyle.Bold : FontStyle.Regular))
            using (SolidBrush fg = new SolidBrush(primary
                ? Color.White
                : (enabled ? Color.FromArgb(46, 51, 62) : Color.FromArgb(165, 170, 182))))
            {
                StringFormat sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center };
                g.DrawString(text, bf, fg, r, sf);
            }
        }

        protected override void OnMouseMove(MouseEventArgs e)
        {
            base.OnMouseMove(e);
            PointF pt = e.Location;
            bool hc = _closeBtnRect.Contains(pt);
            bool hm = _minBtnRect.Contains(pt);
            bool hcb = (!_installing && !_finished) && _checkboxHitRect.Contains(pt);
            bool hs = !_installing && _secondaryBtnRect.Contains(pt);
            bool hp = !_installing && _primaryBtnRect.Contains(pt);

            bool changed = (hc != _hoverClose || hm != _hoverMin ||
                            hcb != _hoverCheckbox || hs != _hoverSecondary || hp != _hoverPrimary);
            _hoverClose = hc;
            _hoverMin = hm;
            _hoverCheckbox = hcb;
            _hoverSecondary = hs;
            _hoverPrimary = hp;

            Cursor = (hcb || hs || hp) ? Cursors.Hand : Cursors.Default;
            if (changed) Invalidate();
        }

        protected override void OnMouseLeave(EventArgs e)
        {
            base.OnMouseLeave(e);
            _hoverClose = _hoverMin = _hoverCheckbox = _hoverSecondary = _hoverPrimary = false;
            _pressSecondary = _pressPrimary = false;
            Cursor = Cursors.Default;
            Invalidate();
        }

        protected override void OnMouseDown(MouseEventArgs e)
        {
            base.OnMouseDown(e);
            if (e.Button != MouseButtons.Left) return;
            PointF pt = e.Location;

            if (_closeBtnRect.Contains(pt))
            {
                if (!_installing) Close();
                return;
            }
            if (_minBtnRect.Contains(pt))
            {
                WindowState = FormWindowState.Minimized;
                return;
            }
            if (!_installing && !_finished && _checkboxHitRect.Contains(pt))
            {
                _createDesktopShortcut = !_createDesktopShortcut;
                Invalidate();
                return;
            }
            if (!_installing && _secondaryBtnRect.Contains(pt))
            {
                _pressSecondary = true;
                Invalidate();
                return;
            }
            if (!_installing && _primaryBtnRect.Contains(pt))
            {
                _pressPrimary = true;
                Invalidate();
                return;
            }

            // Drag window from any empty surface
            ReleaseCapture();
            SendMessage(Handle, 0x00A1 /*WM_NCLBUTTONDOWN*/, new IntPtr(2 /*HTCAPTION*/), IntPtr.Zero);
        }

        protected override void OnMouseUp(MouseEventArgs e)
        {
            base.OnMouseUp(e);
            if (e.Button != MouseButtons.Left) return;
            PointF pt = e.Location;
            bool wasSec = _pressSecondary;
            bool wasPri = _pressPrimary;
            _pressSecondary = _pressPrimary = false;
            Invalidate();

            if (wasSec && !_installing && _secondaryBtnRect.Contains(pt))
            {
                Close();
            }
            else if (wasPri && !_installing && _primaryBtnRect.Contains(pt))
            {
                TriggerPrimaryAction();
            }
        }

        private void TriggerPrimaryAction()
        {
            if (_finished)
            {
                string exe = Path.Combine(InstallDir, "CatBrowser.exe");
                if (File.Exists(exe)) Process.Start(exe);
                Close();
                return;
            }

            _installing = true;
            _targetProgress = 3;
            _displayProgress = 0;
            _statusText = "Preparing installation...";
            _animTimer.Start();
            Invalidate();

            bool desktopShortcut = _createDesktopShortcut;
            Thread t = new Thread(delegate()
            {
                try
                {
                    RunInstall(desktopShortcut, delegate(int pct, string msg)
                    {
                        BeginInvoke((Action)delegate()
                        {
                            _targetProgress = Math.Min(100, Math.Max(0, pct));
                            _statusText = msg;
                            Invalidate();
                        });
                    });

                    BeginInvoke((Action)delegate()
                    {
                        _installing = false;
                        _finished = true;
                        _targetProgress = 100;
                        _statusText = "Cat Browser is installed and ready to launch!";
                        Invalidate();
                    });
                }
                catch (Exception ex)
                {
                    BeginInvoke((Action)delegate()
                    {
                        _installing = false;
                        _targetProgress = 0;
                        _displayProgress = 0;
                        _animTimer.Stop();
                        MessageBox.Show(this, "Installation error:\n" + ex.Message, "Cat Browser Setup",
                            MessageBoxButtons.OK, MessageBoxIcon.Error);
                        _statusText = InstallDir;
                        Invalidate();
                    });
                }
            });
            t.IsBackground = true;
            t.Start();
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing)
            {
                if (_animTimer != null) _animTimer.Dispose();
                if (_logo != null) _logo.Dispose();
            }
            base.Dispose(disposing);
        }
    }
}
