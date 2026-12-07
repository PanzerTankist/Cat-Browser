using System;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.Globalization;
using System.IO;
using System.Net;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Forms;

internal static class CatUpdater
{
    private const string RepoApiUrl = "https://api.github.com/repos/PanzerTankist/Cat-Browser/releases/latest";
    private const string FallbackVersion = "1.2.0";
    private const double SilentThrottleHours = 12.0;

    [DllImport("user32.dll")]
    private static extern bool SetProcessDpiAwarenessContext(IntPtr dpiFlag);

    [DllImport("user32.dll")]
    private static extern bool SetProcessDPIAware();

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
            if (!SetProcessDpiAwarenessContext(new IntPtr(-4)))
                SetProcessDPIAware();
        }
        catch
        {
            try { SetProcessDPIAware(); } catch { }
        }
    }

    internal sealed class ReleaseInfo
    {
        public string TagName;
        public string Version;
        public string DownloadUrl;
        public long SizeBytes;
        public string ExpectedSha256;
        public string ReleaseNotes;
    }

    private static string UserDataDir
    {
        get
        {
            return Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "CatBrowser", "User Data");
        }
    }

    internal static string GetInstalledVersion()
    {
        try
        {
            string baseDir = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\');
            string verFile = Path.Combine(baseDir, "cat_version.txt");
            if (File.Exists(verFile))
            {
                string v = File.ReadAllText(verFile, Encoding.UTF8).Trim().TrimStart('v', 'V');
                if (v.Length > 0) return v;
            }
        }
        catch { }
        return FallbackVersion;
    }

    private static bool IsNewerVersion(string remoteVer, string localVer)
    {
        try
        {
            Version r = ParseSemVer(remoteVer);
            Version l = ParseSemVer(localVer);
            return r > l;
        }
        catch
        {
            return !string.Equals(remoteVer, localVer, StringComparison.OrdinalIgnoreCase);
        }
    }

    private static Version ParseSemVer(string raw)
    {
        string clean = (raw ?? "0.0.0").Trim().TrimStart('v', 'V');
        int dash = clean.IndexOf('-');
        if (dash >= 0) clean = clean.Substring(0, dash);
        string[] parts = clean.Split('.');
        int major = parts.Length > 0 ? SafeInt(parts[0]) : 0;
        int minor = parts.Length > 1 ? SafeInt(parts[1]) : 0;
        int patch = parts.Length > 2 ? SafeInt(parts[2]) : 0;
        return new Version(major, minor, patch);
    }

    private static int SafeInt(string s)
    {
        int v;
        return int.TryParse(s, out v) && v >= 0 ? v : 0;
    }

    private static string UnescapeJsonString(string s)
    {
        if (string.IsNullOrEmpty(s)) return "";
        StringBuilder sb = new StringBuilder(s.Length);
        for (int i = 0; i < s.Length; i++)
        {
            char c = s[i];
            if (c == '\\' && i + 1 < s.Length)
            {
                char n = s[++i];
                if (n == 'n') sb.Append('\n');
                else if (n == 'r') { }
                else if (n == 't') sb.Append(' ');
                else if (n == '"' || n == '\\' || n == '/') sb.Append(n);
                else if (n == 'u' && i + 4 < s.Length)
                {
                    string hex = s.Substring(i + 1, 4);
                    int code;
                    if (int.TryParse(hex, NumberStyles.HexNumber, CultureInfo.InvariantCulture, out code))
                    {
                        sb.Append((char)code);
                        i += 4;
                    }
                }
                else sb.Append(n);
            }
            else
            {
                sb.Append(c);
            }
        }
        return sb.ToString();
    }

    private static string ExtractJsonField(string json, string key)
    {
        Match m = Regex.Match(json, "\"" + Regex.Escape(key) + "\"\\s*:\\s*\"((?:\\\\.|[^\"\\\\])*)\"");
        return m.Success ? UnescapeJsonString(m.Groups[1].Value) : "";
    }

    internal static ReleaseInfo FetchLatestRelease()
    {
        ServicePointManager.SecurityProtocol = SecurityProtocolType.Tls12 | (SecurityProtocolType)3072 | (SecurityProtocolType)12288;
        HttpWebRequest req = (HttpWebRequest)WebRequest.Create(RepoApiUrl);
        req.Method = "GET";
        req.UserAgent = "Cat-Browser-Updater/1.0";
        req.Accept = "application/vnd.github+json";
        req.Timeout = 10000;
        req.ReadWriteTimeout = 10000;

        string json;
        using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse())
        using (Stream s = resp.GetResponseStream())
        using (StreamReader sr = new StreamReader(s, Encoding.UTF8))
        {
            json = sr.ReadToEnd();
        }

        string tag = ExtractJsonField(json, "tag_name");
        if (string.IsNullOrEmpty(tag)) return null;

        // Find CatBrowserSetup.exe asset download URL + size
        string dlUrl = "";
        long assetSize = 0;
        MatchCollection urlMatches = Regex.Matches(json, "\"browser_download_url\"\\s*:\\s*\"((?:\\\\.|[^\"\\\\])*)\"");
        foreach (Match um in urlMatches)
        {
            string u = UnescapeJsonString(um.Groups[1].Value);
            if (u.EndsWith("CatBrowserSetup.exe", StringComparison.OrdinalIgnoreCase))
            {
                dlUrl = u;
                // Try to read nearby "size": 12345
                int start = Math.Max(0, um.Index - 500);
                string snippet = json.Substring(start, Math.Min(600, json.Length - start));
                Match sm = Regex.Match(snippet, "\"size\"\\s*:\\s*(\\d+)");
                if (sm.Success) long.TryParse(sm.Groups[1].Value, out assetSize);
                break;
            }
        }

        string body = ExtractJsonField(json, "body");
        string sha256 = "";
        Match shaMatch = Regex.Match(body, "(?:SHA-?256[^0-9a-fA-F]{0,20})([0-9a-fA-F]{64})", RegexOptions.IgnoreCase);
        if (shaMatch.Success) sha256 = shaMatch.Groups[1].Value.ToLowerInvariant();

        // Clean concise summary from release notes
        string summary = FormatReleaseSummary(body);

        return new ReleaseInfo
        {
            TagName = tag,
            Version = tag.TrimStart('v', 'V'),
            DownloadUrl = dlUrl,
            SizeBytes = assetSize,
            ExpectedSha256 = sha256,
            ReleaseNotes = summary
        };
    }

    private static string FormatReleaseSummary(string body)
    {
        if (string.IsNullOrWhiteSpace(body))
            return "Includes the latest improvements, patches, and Chromium security updates.";

        StringBuilder sb = new StringBuilder();
        string[] lines = body.Split('\n');
        int count = 0;
        foreach (string raw in lines)
        {
            string line = raw.Trim();
            if (line.Length == 0 || line.StartsWith("#") || line.StartsWith(">") ||
                line.IndexOf("SHA-256", StringComparison.OrdinalIgnoreCase) >= 0 ||
                line.IndexOf("Size:", StringComparison.OrdinalIgnoreCase) >= 0)
            {
                continue;
            }
            if (line.StartsWith("- ") || line.StartsWith("* "))
            {
                string clean = line.Substring(2).Replace("**", "").Replace("`", "").Trim();
                if (clean.Length > 88) clean = clean.Substring(0, 85) + "...";
                if (sb.Length > 0) sb.Append('\n');
                sb.Append("• ").Append(clean);
                count++;
                if (count >= 3) break;
            }
        }
        if (sb.Length == 0)
            return "Includes the latest improvements, patches, and Chromium security updates.";
        return sb.ToString();
    }

    private static bool ShouldRunSilentCheck()
    {
        try
        {
            string stampFile = Path.Combine(UserDataDir, "last_update_check.txt");
            if (File.Exists(stampFile))
            {
                string raw = File.ReadAllText(stampFile, Encoding.UTF8).Trim();
                long ticks;
                if (long.TryParse(raw, out ticks))
                {
                    DateTime last = new DateTime(ticks, DateTimeKind.Utc);
                    if ((DateTime.UtcNow - last).TotalHours < SilentThrottleHours)
                    {
                        return false;
                    }
                }
            }
        }
        catch { }
        return true;
    }

    private static void RecordCheckTime()
    {
        try
        {
            Directory.CreateDirectory(UserDataDir);
            string stampFile = Path.Combine(UserDataDir, "last_update_check.txt");
            File.WriteAllText(stampFile, DateTime.UtcNow.Ticks.ToString(), Encoding.UTF8);
        }
        catch { }
    }

    private static bool IsVersionSkipped(string ver)
    {
        try
        {
            string skipFile = Path.Combine(UserDataDir, "skipped_update_version.txt");
            if (File.Exists(skipFile))
            {
                return string.Equals(File.ReadAllText(skipFile, Encoding.UTF8).Trim(), ver, StringComparison.OrdinalIgnoreCase);
            }
        }
        catch { }
        return false;
    }

    internal static void MarkVersionSkipped(string ver)
    {
        try
        {
            Directory.CreateDirectory(UserDataDir);
            File.WriteAllText(Path.Combine(UserDataDir, "skipped_update_version.txt"), ver, Encoding.UTF8);
        }
        catch { }
    }

    [STAThread]
    private static void Main(string[] args)
    {
        EnableHighDpi();

        bool silent = false;
        bool demoUpdate = false;
        foreach (string a in args)
        {
            if (a.Equals("--silent", StringComparison.OrdinalIgnoreCase) || a.Equals("/S", StringComparison.OrdinalIgnoreCase))
                silent = true;
            else if (a.Equals("--demo-update", StringComparison.OrdinalIgnoreCase))
                demoUpdate = true;
        }

        // Prevent duplicate updater dialogs
        bool createdNew;
        using (Mutex mtx = new Mutex(true, "Local\\CatBrowserUpdaterSingleInstance", out createdNew))
        {
            if (!createdNew) return;

            string currentVer = GetInstalledVersion();

            if (demoUpdate)
            {
                ReleaseInfo demo = new ReleaseInfo
                {
                    TagName = "v1.1.0",
                    Version = "1.1.0",
                    DownloadUrl = "",
                    SizeBytes = 214 * 1024 * 1024,
                    ExpectedSha256 = "",
                    ReleaseNotes = "• Built-in Tor toolbar button + instant New Identity\n• Compact single-line toolbar mode in Appearance\n• Built-in GitHub Releases auto-updater with SHA-256 check"
                };
                Application.EnableVisualStyles();
                Application.SetCompatibleTextRenderingDefault(false);
                Application.Run(new UpdaterForm(currentVer, demo));
                return;
            }

            if (silent)
            {
                if (!ShouldRunSilentCheck()) return;
                RecordCheckTime();
                ReleaseInfo rel = null;
                try { rel = FetchLatestRelease(); } catch { return; }

                if (rel == null || string.IsNullOrEmpty(rel.DownloadUrl)) return;
                if (!IsNewerVersion(rel.Version, currentVer)) return;
                if (IsVersionSkipped(rel.Version)) return;

                Application.EnableVisualStyles();
                Application.SetCompatibleTextRenderingDefault(false);
                Application.Run(new UpdaterForm(currentVer, rel));
                return;
            }

            // Interactive mode: open crisp UI immediately and check GitHub Releases live
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new UpdaterForm(currentVer, null));
        }
    }

    private static GraphicsPath RoundedRect(RectangleF r, float radius)
    {
        GraphicsPath p = new GraphicsPath();
        float d = Math.Min(radius * 2f, Math.Min(r.Width, r.Height));
        if (d <= 0.5f) { p.AddRectangle(r); return p; }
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
                        return new Bitmap(tmp);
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

    private enum UiState { Checking, UpToDate, Available, Downloading, Verifying, Installing, Error }

    private sealed class UpdaterForm : Form
    {
        private readonly float _scale;
        private readonly Image _logo;
        private readonly string _currentVer;
        private readonly System.Windows.Forms.Timer _animTimer;

        private UiState _state;
        private ReleaseInfo _release;
        private string _statusTitle;
        private string _statusDetail;
        private int _targetProgress;
        private float _displayProgress;
        private bool _cancelDownload;

        private RectangleF _closeBtnRect;
        private RectangleF _minBtnRect;
        private RectangleF _secondaryBtnRect;
        private RectangleF _primaryBtnRect;

        private bool _hoverClose, _hoverMin, _hoverSecondary, _hoverPrimary;
        private bool _pressSecondary, _pressPrimary;

        private float S(float dip) { return dip * _scale; }
        private int Si(float dip) { return (int)Math.Round(dip * _scale); }

        private Font MakeFont(float pt, FontStyle style)
        {
            float px = pt * (96f / 72f) * _scale;
            try { return new Font("Segoe UI Variable Text", px, style, GraphicsUnit.Pixel); }
            catch { return new Font("Segoe UI", px, style, GraphicsUnit.Pixel); }
        }

        private Font MakeDisplayFont(float pt, FontStyle style)
        {
            float px = pt * (96f / 72f) * _scale;
            try { return new Font("Segoe UI Variable Display", px, style, GraphicsUnit.Pixel); }
            catch { return new Font("Segoe UI", px, style, GraphicsUnit.Pixel); }
        }

        public UpdaterForm(string currentVer, ReleaseInfo preloaded)
        {
            float dpi = 96f;
            using (Graphics g = CreateGraphics()) dpi = g.DpiX;
            _scale = dpi / 96f;
            _logo = LoadHighResLogo();
            _currentVer = currentVer;

            Text = "Cat Browser Updater";
            AutoScaleMode = AutoScaleMode.None;
            FormBorderStyle = FormBorderStyle.None;
            StartPosition = FormStartPosition.CenterScreen;
            ClientSize = new Size(Si(472), Si(340));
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
                    if (_state != UiState.Downloading && _state != UiState.Verifying) _animTimer.Stop();
                }
                else
                {
                    _displayProgress += diff * 0.22f;
                }
                Invalidate();
            };

            if (preloaded != null)
            {
                _release = preloaded;
                _state = UiState.Available;
                _statusTitle = "Cat Browser v" + preloaded.Version + " is available";
                _statusDetail = preloaded.ReleaseNotes;
            }
            else
            {
                _state = UiState.Checking;
                _statusTitle = "Checking for updates...";
                _statusDetail = "Connecting to GitHub Releases (zero telemetry)";
                StartCheckAsync();
            }
        }

        protected override void OnHandleCreated(EventArgs e)
        {
            base.OnHandleCreated(e);
            try
            {
                int cornerPref = 2; // DWMWCP_ROUND
                DwmSetWindowAttribute(Handle, 33, ref cornerPref, sizeof(int));
                int borderColor = unchecked((int)0x00EAEBF0);
                DwmSetWindowAttribute(Handle, 34, ref borderColor, sizeof(int));
                MARGINS m = new MARGINS { left = 0, right = 0, top = 0, bottom = 1 };
                DwmExtendFrameIntoClientArea(Handle, ref m);
            }
            catch { }
        }

        private void ComputeLayout()
        {
            float padX = S(26);
            float w = ClientSize.Width;
            float h = ClientSize.Height;

            float capW = S(42);
            float capH = S(32);
            _closeBtnRect = new RectangleF(w - capW, 0, capW, capH);
            _minBtnRect = new RectangleF(w - capW * 2f, 0, capW, capH);

            float btnH = S(40);
            float btnY = h - S(22) - btnH;
            float primaryW = S(178);
            float secondaryW = S(104);
            float gap = S(10);

            _primaryBtnRect = new RectangleF(w - padX - primaryW, btnY, primaryW, btnH);
            _secondaryBtnRect = new RectangleF(_primaryBtnRect.X - gap - secondaryW, btnY, secondaryW, btnH);
        }

        private void StartCheckAsync()
        {
            Thread t = new Thread(delegate()
            {
                try
                {
                    RecordCheckTime();
                    ReleaseInfo rel = FetchLatestRelease();
                    BeginInvoke((Action)delegate()
                    {
                        if (rel == null)
                        {
                            _state = UiState.Error;
                            _statusTitle = "Could not check for updates";
                            _statusDetail = "No published GitHub release was found.";
                        }
                        else if (IsNewerVersion(rel.Version, _currentVer) && !string.IsNullOrEmpty(rel.DownloadUrl))
                        {
                            _release = rel;
                            _state = UiState.Available;
                            _statusTitle = "Cat Browser v" + rel.Version + " is available";
                            _statusDetail = rel.ReleaseNotes;
                        }
                        else
                        {
                            _release = rel;
                            _state = UiState.UpToDate;
                            _statusTitle = "Cat Browser is up to date";
                            _statusDetail = "You are running the latest version (v" + _currentVer + ").";
                        }
                        Invalidate();
                    });
                }
                catch (Exception ex)
                {
                    BeginInvoke((Action)delegate()
                    {
                        _state = UiState.Error;
                        _statusTitle = "Update check failed";
                        _statusDetail = ex.Message;
                        Invalidate();
                    });
                }
            });
            t.IsBackground = true;
            t.Start();
        }

        private void StartDownloadAndInstall()
        {
            if (_release == null || string.IsNullOrEmpty(_release.DownloadUrl))
            {
                Close();
                return;
            }

            _state = UiState.Downloading;
            _cancelDownload = false;
            _targetProgress = 2;
            _displayProgress = 0;
            _statusTitle = "Downloading Cat Browser v" + _release.Version + "...";
            _statusDetail = "Starting download from GitHub Releases...";
            _animTimer.Start();
            Invalidate();

            Thread t = new Thread(delegate()
            {
                string tmpFile = Path.Combine(Path.GetTempPath(), "CatBrowserSetup_update.exe");
                try
                {
                    ServicePointManager.SecurityProtocol = SecurityProtocolType.Tls12 | (SecurityProtocolType)3072 | (SecurityProtocolType)12288;
                    HttpWebRequest req = (HttpWebRequest)WebRequest.Create(_release.DownloadUrl);
                    req.UserAgent = "Cat-Browser-Updater/1.0";
                    req.Timeout = 15000;

                    using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse())
                    using (Stream netStream = resp.GetResponseStream())
                    using (FileStream fs = new FileStream(tmpFile, FileMode.Create, FileAccess.Write, FileShare.None))
                    {
                        long total = resp.ContentLength > 0 ? resp.ContentLength : _release.SizeBytes;
                        byte[] buf = new byte[65536];
                        long received = 0;
                        int read;
                        DateTime lastUi = DateTime.MinValue;

                        while ((read = netStream.Read(buf, 0, buf.Length)) > 0)
                        {
                            if (_cancelDownload)
                            {
                                try { fs.Close(); File.Delete(tmpFile); } catch { }
                                BeginInvoke((Action)delegate()
                                {
                                    _state = UiState.Available;
                                    _statusTitle = "Cat Browser v" + _release.Version + " is available";
                                    _statusDetail = _release.ReleaseNotes;
                                    Invalidate();
                                });
                                return;
                            }

                            fs.Write(buf, 0, read);
                            received += read;

                            if ((DateTime.UtcNow - lastUi).TotalMilliseconds > 80)
                            {
                                lastUi = DateTime.UtcNow;
                                int pct = total > 0 ? (int)Math.Min(92, (received * 92L) / total) : 50;
                                double gotMB = received / (1024.0 * 1024.0);
                                string detail = total > 0
                                    ? string.Format(CultureInfo.InvariantCulture, "{0:F1} / {1:F1} MB downloaded", gotMB, total / (1024.0 * 1024.0))
                                    : string.Format(CultureInfo.InvariantCulture, "{0:F1} MB downloaded", gotMB);
                                BeginInvoke((Action)delegate()
                                {
                                    _targetProgress = pct;
                                    _statusDetail = detail;
                                    Invalidate();
                                });
                            }
                        }
                    }

                    // Verify SHA-256 checksum if published in release notes
                    if (!string.IsNullOrEmpty(_release.ExpectedSha256))
                    {
                        BeginInvoke((Action)delegate()
                        {
                            _state = UiState.Verifying;
                            _targetProgress = 96;
                            _statusTitle = "Verifying SHA-256 checksum...";
                            _statusDetail = "Checking package integrity before installing...";
                            Invalidate();
                        });

                        string actualSha;
                        using (SHA256 sha = SHA256.Create())
                        using (FileStream fs = File.OpenRead(tmpFile))
                        {
                            byte[] hash = sha.ComputeHash(fs);
                            actualSha = BitConverter.ToString(hash).Replace("-", "").ToLowerInvariant();
                        }

                        if (!string.Equals(actualSha, _release.ExpectedSha256, StringComparison.OrdinalIgnoreCase))
                        {
                            try { File.Delete(tmpFile); } catch { }
                            throw new InvalidOperationException("SHA-256 verification failed! The downloaded file may be corrupted.");
                        }
                    }

                    BeginInvoke((Action)delegate()
                    {
                        _state = UiState.Installing;
                        _targetProgress = 100;
                        _statusTitle = "Installing Cat Browser v" + _release.Version + "...";
                        _statusDetail = "Cat Browser will automatically relaunch in a few seconds.";
                        Invalidate();
                    });

                    ProcessStartInfo psi = new ProcessStartInfo
                    {
                        FileName = tmpFile,
                        Arguments = "/S --relaunch",
                        UseShellExecute = false
                    };
                    Process.Start(psi);

                    Thread.Sleep(500);
                    BeginInvoke((Action)delegate() { Close(); });
                }
                catch (Exception ex)
                {
                    BeginInvoke((Action)delegate()
                    {
                        _state = UiState.Error;
                        _statusTitle = "Update failed";
                        _statusDetail = ex.Message;
                        _animTimer.Stop();
                        Invalidate();
                    });
                }
            });
            t.IsBackground = true;
            t.Start();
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
            float padX = S(26);

            using (LinearGradientBrush bg = new LinearGradientBrush(
                new RectangleF(0, 0, w, h),
                Color.FromArgb(255, 255, 255),
                Color.FromArgb(245, 247, 251),
                LinearGradientMode.Vertical))
            {
                g.FillRectangle(bg, 0, 0, w, h);
            }

            // Soft glow behind logo
            using (GraphicsPath glowPath = new GraphicsPath())
            {
                glowPath.AddEllipse(new RectangleF(w * 0.5f - S(150), -S(40), S(300), S(180)));
                using (PathGradientBrush pgb = new PathGradientBrush(glowPath))
                {
                    pgb.CenterColor = Color.FromArgb(22, 99, 102, 241);
                    pgb.SurroundColors = new[] { Color.FromArgb(0, 255, 255, 255) };
                    g.FillPath(pgb, glowPath);
                }
            }

            // Top-left current version badge
            using (Font badgeFont = MakeFont(8.2f, FontStyle.Regular))
            {
                string verText = "Installed: v" + _currentVer;
                SizeF sz = g.MeasureString(verText, badgeFont);
                float bw = sz.Width + S(16);
                float bh = S(22);
                RectangleF br = new RectangleF(S(16), S(13), bw, bh);
                using (GraphicsPath bp = RoundedRect(br, bh / 2f))
                using (SolidBrush bbg = new SolidBrush(Color.FromArgb(241, 243, 248)))
                using (Pen bpen = new Pen(Color.FromArgb(228, 231, 239), S(1)))
                using (SolidBrush bfg = new SolidBrush(Color.FromArgb(100, 106, 120)))
                {
                    g.FillPath(bbg, bp);
                    g.DrawPath(bpen, bp);
                    StringFormat sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center };
                    g.DrawString(verText, badgeFont, bfg, br, sf);
                }
            }

            // Top-right Windows 11 Minimize & Close buttons
            bool canClose = (_state != UiState.Installing && _state != UiState.Verifying);
            DrawWinCaptionButton(g, _minBtnRect, false, _hoverMin, true);
            DrawWinCaptionButton(g, _closeBtnRect, true, _hoverClose && canClose, canClose);

            // Hero squircle icon
            float iconSize = S(58);
            RectangleF iconCard = new RectangleF((w - iconSize) / 2f, S(34), iconSize, iconSize);
            for (int i = 3; i >= 1; i--)
            {
                RectangleF sh = new RectangleF(iconCard.X - S(i * 0.5f), iconCard.Y + S(i * 1.6f),
                                               iconCard.Width + S(i * 1.0f), iconCard.Height + S(i * 0.7f));
                using (GraphicsPath sp = RoundedRect(sh, S(15)))
                using (SolidBrush sb = new SolidBrush(Color.FromArgb(10, 15, 23, 42)))
                    g.FillPath(sb, sp);
            }
            using (GraphicsPath icp = RoundedRect(iconCard, S(15)))
            using (LinearGradientBrush icbg = new LinearGradientBrush(iconCard, Color.White, Color.FromArgb(247, 248, 252), LinearGradientMode.Vertical))
            using (Pen icpen = new Pen(Color.FromArgb(226, 229, 237), S(1)))
            {
                g.FillPath(icbg, icp);
                g.DrawPath(icpen, icp);
            }
            if (_logo != null)
            {
                float inset = S(7.5f);
                g.DrawImage(_logo, new RectangleF(iconCard.X + inset, iconCard.Y + inset, iconSize - inset * 2, iconSize - inset * 2));
            }

            // Title
            StringFormat centerSf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Near };
            using (Font tf = MakeDisplayFont(15.5f, FontStyle.Bold))
            using (SolidBrush tb = new SolidBrush(
                _state == UiState.UpToDate ? Color.FromArgb(14, 128, 84) :
                (_state == UiState.Error ? Color.FromArgb(195, 42, 42) : Color.FromArgb(17, 19, 24))))
            {
                g.DrawString(_statusTitle, tf, tb, new RectangleF(padX, S(104), w - padX * 2, S(30)), centerSf);
            }

            // Rounded content card
            RectangleF card = new RectangleF(padX, S(144), w - padX * 2, S(114));
            using (GraphicsPath cp = RoundedRect(card, S(14)))
            using (SolidBrush cbg = new SolidBrush(Color.White))
            using (Pen cpen = new Pen(Color.FromArgb(229, 232, 240), S(1)))
            {
                g.FillPath(cbg, cp);
                g.DrawPath(cpen, cp);
            }

            if (_state == UiState.Downloading || _state == UiState.Verifying || _state == UiState.Installing)
            {
                using (Font df = MakeFont(9.0f, FontStyle.Regular))
                using (Font pf = MakeFont(9.5f, FontStyle.Bold))
                using (SolidBrush dbr = new SolidBrush(Color.FromArgb(65, 71, 84)))
                using (SolidBrush pbr = new SolidBrush(Color.FromArgb(20, 22, 28)))
                {
                    g.DrawString(_statusDetail, df, dbr, new RectangleF(card.X + S(16), card.Y + S(26), card.Width - S(80), S(24)));
                    StringFormat rsf = new StringFormat { Alignment = StringAlignment.Far };
                    g.DrawString(((int)Math.Round(_displayProgress)) + "%", pf, pbr, new RectangleF(card.Right - S(64), card.Y + S(26), S(48), S(24)), rsf);
                }

                RectangleF track = new RectangleF(card.X + S(16), card.Y + S(62), card.Width - S(32), S(10));
                using (GraphicsPath tp = RoundedRect(track, track.Height / 2f))
                using (SolidBrush tbg = new SolidBrush(Color.FromArgb(234, 237, 244)))
                    g.FillPath(tbg, tp);

                if (_displayProgress > 0.2f)
                {
                    float fw = Math.Min(track.Width, Math.Max(track.Height, track.Width * (_displayProgress / 100f)));
                    RectangleF fr = new RectangleF(track.X, track.Y, fw, track.Height);
                    using (GraphicsPath fp = RoundedRect(fr, track.Height / 2f))
                    using (LinearGradientBrush fbg = new LinearGradientBrush(fr, Color.FromArgb(24, 26, 34), Color.FromArgb(79, 70, 229), LinearGradientMode.Horizontal))
                        g.FillPath(fbg, fp);
                }
            }
            else
            {
                string headerLabel = _state == UiState.Available ? "WHAT'S NEW IN V" + _release.Version.ToUpperInvariant()
                                   : (_state == UiState.UpToDate ? "STATUS" : (_state == UiState.Checking ? "CHECKING" : "DETAILS"));
                using (Font hf = MakeFont(8.0f, FontStyle.Bold))
                using (Font bf = MakeFont(8.9f, FontStyle.Regular))
                using (SolidBrush hbr = new SolidBrush(Color.FromArgb(128, 134, 148)))
                using (SolidBrush bbr = new SolidBrush(Color.FromArgb(42, 46, 56)))
                {
                    g.DrawString(headerLabel, hf, hbr, card.X + S(16), card.Y + S(14));
                    if (_state == UiState.Available && _release != null && _release.SizeBytes > 0)
                    {
                        StringFormat rsf = new StringFormat { Alignment = StringAlignment.Far };
                        string szText = string.Format(CultureInfo.InvariantCulture, "{0:F1} MB", _release.SizeBytes / (1024.0 * 1024.0));
                        g.DrawString(szText, hf, new SolidBrush(Color.FromArgb(79, 70, 229)),
                                     new RectangleF(card.X, card.Y + S(14), card.Width - S(16), S(16)), rsf);
                    }
                    g.DrawString(_statusDetail, bf, bbr,
                                 new RectangleF(card.X + S(16), card.Y + S(34), card.Width - S(32), card.Height - S(42)));
                }
            }

            // Footer buttons
            if (_state == UiState.Available)
            {
                DrawPillButton(g, _secondaryBtnRect, "Later", false, true, _hoverSecondary, _pressSecondary);
                DrawPillButton(g, _primaryBtnRect, "Update & Relaunch", true, true, _hoverPrimary, _pressPrimary);
            }
            else if (_state == UiState.Downloading)
            {
                DrawPillButton(g, _secondaryBtnRect, "Cancel", false, true, _hoverSecondary, _pressSecondary);
                DrawPillButton(g, _primaryBtnRect, "Downloading...", true, false, false, false);
            }
            else if (_state == UiState.Verifying || _state == UiState.Installing)
            {
                DrawPillButton(g, _primaryBtnRect, "Installing...", true, false, false, false);
            }
            else if (_state == UiState.Error)
            {
                DrawPillButton(g, _secondaryBtnRect, "Close", false, true, _hoverSecondary, _pressSecondary);
                DrawPillButton(g, _primaryBtnRect, "Try Again", true, true, _hoverPrimary, _pressPrimary);
            }
            else
            {
                DrawPillButton(g, _primaryBtnRect, "Close", true, true, _hoverPrimary, _pressPrimary);
            }
        }

        private void DrawWinCaptionButton(Graphics g, RectangleF rect, bool isClose, bool hover, bool enabled)
        {
            if (hover)
            {
                Color hoverBg = isClose ? Color.FromArgb(232, 17, 35) : Color.FromArgb(235, 237, 244);
                using (SolidBrush b = new SolidBrush(hoverBg)) g.FillRectangle(b, rect);
            }
            Color glyphColor = !enabled ? Color.FromArgb(190, 194, 204)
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

        private void DrawPillButton(Graphics g, RectangleF r, string text, bool primary, bool enabled, bool hover, bool press)
        {
            using (GraphicsPath p = RoundedRect(r, S(11)))
            {
                if (primary)
                {
                    Color bg = !enabled ? Color.FromArgb(148, 152, 164)
                             : (press ? Color.FromArgb(12, 13, 18) : (hover ? Color.FromArgb(38, 41, 52) : Color.FromArgb(20, 22, 28)));
                    using (SolidBrush b = new SolidBrush(bg)) g.FillPath(b, p);
                }
                else
                {
                    Color bg = !enabled ? Color.FromArgb(245, 246, 249)
                             : (press ? Color.FromArgb(232, 235, 242) : (hover ? Color.FromArgb(240, 242, 248) : Color.White));
                    using (SolidBrush b = new SolidBrush(bg))
                    using (Pen pen = new Pen(Color.FromArgb(222, 226, 236), S(1)))
                    {
                        g.FillPath(b, p);
                        g.DrawPath(pen, p);
                    }
                }
            }
            using (Font bf = MakeFont(9.4f, primary ? FontStyle.Bold : FontStyle.Regular))
            using (SolidBrush fg = new SolidBrush(primary ? Color.White : Color.FromArgb(46, 51, 62)))
            {
                StringFormat sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center };
                g.DrawString(text, bf, fg, r, sf);
            }
        }

        private bool HasSecondaryBtn()
        {
            return _state == UiState.Available || _state == UiState.Downloading || _state == UiState.Error;
        }

        private bool PrimaryEnabled()
        {
            return _state == UiState.Available || _state == UiState.UpToDate || _state == UiState.Checking || _state == UiState.Error;
        }

        protected override void OnMouseMove(MouseEventArgs e)
        {
            base.OnMouseMove(e);
            PointF pt = e.Location;
            bool hc = _closeBtnRect.Contains(pt);
            bool hm = _minBtnRect.Contains(pt);
            bool hs = HasSecondaryBtn() && _secondaryBtnRect.Contains(pt);
            bool hp = PrimaryEnabled() && _primaryBtnRect.Contains(pt);

            if (hc != _hoverClose || hm != _hoverMin || hs != _hoverSecondary || hp != _hoverPrimary)
            {
                _hoverClose = hc; _hoverMin = hm; _hoverSecondary = hs; _hoverPrimary = hp;
                Cursor = (hs || hp) ? Cursors.Hand : Cursors.Default;
                Invalidate();
            }
        }

        protected override void OnMouseLeave(EventArgs e)
        {
            base.OnMouseLeave(e);
            _hoverClose = _hoverMin = _hoverSecondary = _hoverPrimary = false;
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
                if (_state != UiState.Installing && _state != UiState.Verifying)
                {
                    _cancelDownload = true;
                    Close();
                }
                return;
            }
            if (_minBtnRect.Contains(pt))
            {
                WindowState = FormWindowState.Minimized;
                return;
            }
            if (HasSecondaryBtn() && _secondaryBtnRect.Contains(pt))
            {
                _pressSecondary = true; Invalidate(); return;
            }
            if (PrimaryEnabled() && _primaryBtnRect.Contains(pt))
            {
                _pressPrimary = true; Invalidate(); return;
            }

            ReleaseCapture();
            SendMessage(Handle, 0x00A1, new IntPtr(2), IntPtr.Zero);
        }

        protected override void OnMouseUp(MouseEventArgs e)
        {
            base.OnMouseUp(e);
            if (e.Button != MouseButtons.Left) return;
            PointF pt = e.Location;
            bool wasSec = _pressSecondary, wasPri = _pressPrimary;
            _pressSecondary = _pressPrimary = false;
            Invalidate();

            if (wasSec && HasSecondaryBtn() && _secondaryBtnRect.Contains(pt))
            {
                if (_state == UiState.Downloading) _cancelDownload = true;
                else Close();
            }
            else if (wasPri && PrimaryEnabled() && _primaryBtnRect.Contains(pt))
            {
                if (_state == UiState.Available) StartDownloadAndInstall();
                else if (_state == UiState.Error)
                {
                    _state = UiState.Checking;
                    _statusTitle = "Checking for updates...";
                    _statusDetail = "Connecting to GitHub Releases...";
                    Invalidate();
                    StartCheckAsync();
                }
                else Close();
            }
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
