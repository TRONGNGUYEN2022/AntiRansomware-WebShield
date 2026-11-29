<#
.SYNOPSIS
    Anti-Ransomware WebShield v8.1 - PowerShell 1-Click Localhost UI + Clean Vault + Temp Unfreeze 15m + OpenXML VBA Cleaner + C# 24/7 Shield
.DESCRIPTION
    Sở hữu trí tuệ: Nguyễn Hà Thái Trọng và Gemini.
    Chạy trực tiếp cục bộ hoặc 1-Click qua mạng kiểu MAS:
      $env:SHIELD_URL='https://raw.githubusercontent.com/<USER>/<REPO>/main/Shield_AIO.ps1'; irm $env:SHIELD_URL | iex
#>

$ErrorActionPreference = 'Stop'

# ==============================================================================
# 1. TỰ ĐỘNG YÊU CẦU QUYỀN ADMINISTRATOR (HỖ TRỢ CẢ FILE CỤC BỘ LẪN IRM | IEX)
# ==============================================================================
$currIdentity  = [Security.Principal.WindowsIdentity]::GetCurrent()
$currPrincipal = New-Object Security.Principal.WindowsPrincipal($currIdentity)
if (-not $currPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host '[*] Đang yêu cầu quyền Administrator...' -ForegroundColor Yellow
    if ($PSCommandPath -and (Test-Path $PSCommandPath)) {
        Start-Process powershell.exe -Verb RunAs -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "' + $PSCommandPath + '"')
    } elseif ($env:SHIELD_URL) {
        $elevCmd = "-NoProfile -ExecutionPolicy Bypass -Command `"irm '" + $env:SHIELD_URL + "' | iex`""
        Start-Process powershell.exe -Verb RunAs -ArgumentList $elevCmd
    } else {
        Write-Host '[!] Vui lòng mở PowerShell bằng quyền Run as Administrator rồi chạy lại lệnh irm | iex!' -ForegroundColor Red
        Read-Host 'Nhấn Enter để thoát'
    }
    exit
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

# ==============================================================================
# 2. CẤU HÌNH THƯ MỤC DỮ LIỆU & WIN32 API HỖ TRỢ KIỂM TRA THƯ MỤC KHÓA (F)
# ==============================================================================
$Global:BaseDir          = Join-Path $env:ProgramData 'AntiRansomwareShield'
$Global:VaultFile        = Join-Path $Global:BaseDir 'vaults.txt'
$Global:TempUnfreezeFile = Join-Path $Global:BaseDir 'temp_unfreeze.txt'
$Global:AutoRelockScript = Join-Path $Global:BaseDir 'AutoRelock.ps1'
$Global:LogFile          = Join-Path $Global:BaseDir 'incident.log'
$Global:AgentCs          = Join-Path $Global:BaseDir 'ShieldGuard247.cs'
$Global:AgentExe         = Join-Path $Global:BaseDir 'ShieldGuard247.exe'
$Global:TaskName         = 'AntiRansomwareWebShield_Agent247'
$Global:RelockTaskName   = 'AntiRansomwareWebShield_AutoRelock'
$Global:FwSmbRule        = 'AntiRansomwareWebShield_BlockSMB'

if (-not (Test-Path $Global:BaseDir)) {
    New-Item -ItemType Directory -Path $Global:BaseDir -Force | Out-Null
}

$winApiDef = @'
using System;
using System.Runtime.InteropServices;
public static class ShieldPathHelper {
    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    public static extern uint GetFileAttributesW(string lpFileName);

    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    public static extern IntPtr FindFirstFileW(string lpFileName, out WIN32_FIND_DATAW lpFindFileData);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool FindClose(IntPtr hFindFile);

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct WIN32_FIND_DATAW {
        public uint dwFileAttributes;
        public System.Runtime.InteropServices.ComTypes.FILETIME ftCreationTime;
        public System.Runtime.InteropServices.ComTypes.FILETIME ftLastAccessTime;
        public System.Runtime.InteropServices.ComTypes.FILETIME ftLastWriteTime;
        public uint nFileSizeHigh;
        public uint nFileSizeLow;
        public uint dwReserved0;
        public uint dwReserved1;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)]
        public string cFileName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 14)]
        public string cAlternateFileName;
    }

    public static bool ExistsEvenIfDenied(string path) {
        if (string.IsNullOrEmpty(path)) return false;
        uint attr = GetFileAttributesW(path);
        if (attr != 0xFFFFFFFF) return true;
        int err = Marshal.GetLastWin32Error();
        return (err == 5);
    }

    public static bool IsReadDenied(string folderPath) {
        string pattern = folderPath.TrimEnd('\\') + "\\*";
        WIN32_FIND_DATAW fd;
        IntPtr h = FindFirstFileW(pattern, out fd);
        if (h == new IntPtr(-1) || h == IntPtr.Zero) {
            return (Marshal.GetLastWin32Error() == 5);
        }
        FindClose(h);
        return false;
    }
}
'@
if (-not ([System.Management.Automation.PSTypeName]'ShieldPathHelper').Type) {
    Add-Type -TypeDefinition $winApiDef -Language CSharp
}

# ==============================================================================
# 3. MÃ NGUỒN C# 5.0 KHIÊN 24/7 & GIAO DIỆN WEB NHÚNG SẴN
# ==============================================================================
$Global:CSharpAgentSource = @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows.Forms;

namespace AntiRansomwareWebShield
{
    static class NativeMethods
    {
        public const uint PROCESS_SUSPEND_RESUME = 0x0800;
        public const uint PROCESS_QUERY_LIMITED_INFORMATION = 0x1000;
        public const uint MOD_CONTROL = 0x0002;
        public const uint MOD_SHIFT = 0x0004;
        public const uint VK_F11 = 0x7A;
        public const uint VK_F12 = 0x7B;

        [StructLayout(LayoutKind.Sequential)]
        public struct PROCESS_BASIC_INFORMATION
        {
            public IntPtr ExitStatus;
            public IntPtr PebBaseAddress;
            public IntPtr AffinityMask;
            public IntPtr BasePriority;
            public UIntPtr UniqueProcessId;
            public UIntPtr InheritedFromUniqueProcessId;
        }

        [DllImport("kernel32.dll", SetLastError = true)]
        public static extern IntPtr OpenProcess(uint dwDesiredAccess, bool bInheritHandle, int dwProcessId);

        [DllImport("kernel32.dll", SetLastError = true)]
        public static extern bool CloseHandle(IntPtr hObject);

        [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        public static extern bool QueryFullProcessImageNameW(IntPtr hProcess, uint dwFlags, StringBuilder lpExeName, ref uint lpdwSize);

        [DllImport("ntdll.dll")]
        public static extern int NtSuspendProcess(IntPtr processHandle);

        [DllImport("ntdll.dll")]
        public static extern int NtResumeProcess(IntPtr processHandle);

        [DllImport("ntdll.dll")]
        public static extern int NtQueryInformationProcess(IntPtr processHandle, int processInformationClass, ref PROCESS_BASIC_INFORMATION processInformation, int processInformationLength, out int returnLength);

        [DllImport("user32.dll", SetLastError = true)]
        public static extern bool RegisterHotKey(IntPtr hWnd, int id, uint fsModifiers, uint vk);

        [DllImport("user32.dll", SetLastError = true)]
        public static extern bool UnregisterHotKey(IntPtr hWnd, int id);
    }

    public class HotkeyWindow : NativeWindow, IDisposable
    {
        private const int WM_HOTKEY = 0x0312;
        public const int HOTKEY_PANIC = 9001;
        public const int HOTKEY_RESCUE = 9002;
        public event Action<int> HotkeyPressed;

        public HotkeyWindow()
        {
            this.CreateHandle(new CreateParams());
            NativeMethods.RegisterHotKey(this.Handle, HOTKEY_PANIC, NativeMethods.MOD_CONTROL | NativeMethods.MOD_SHIFT, NativeMethods.VK_F12);
            NativeMethods.RegisterHotKey(this.Handle, HOTKEY_RESCUE, NativeMethods.MOD_CONTROL | NativeMethods.MOD_SHIFT, NativeMethods.VK_F11);
        }

        protected override void WndProc(ref Message m)
        {
            if (m.Msg == WM_HOTKEY)
            {
                int id = m.WParam.ToInt32();
                if (HotkeyPressed != null)
                {
                    HotkeyPressed(id);
                }
            }
            base.WndProc(ref m);
        }

        public void Dispose()
        {
            NativeMethods.UnregisterHotKey(this.Handle, HOTKEY_PANIC);
            NativeMethods.UnregisterHotKey(this.Handle, HOTKEY_RESCUE);
            this.DestroyHandle();
        }
    }

    public class ShieldAgentContext : ApplicationContext
    {
        private static readonly string BaseDir = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData),
            "AntiRansomwareShield");
        private static readonly string VaultFile = Path.Combine(BaseDir, "vaults.txt");
        private static readonly string TempUnfreezeFile = Path.Combine(BaseDir, "temp_unfreeze.txt");
        private static readonly string AutoRelockScript = Path.Combine(BaseDir, "AutoRelock.ps1");
        private static readonly string LogFile = Path.Combine(BaseDir, "incident.log");
        private static readonly string PidFile = Path.Combine(BaseDir, "agent.pid");

        private static readonly string[] CriticalBins = new string[] {
            "vssadmin", "wbadmin", "bcdedit", "diskshadow", "cipher"
        };
        private static readonly string[] StealerTools = new string[] {
            "mimikatz", "lazagne", "rclone", "procdump", "procdump64", "nanodump", "pypykatz", "sharphound"
        };
        private static readonly string[] CanaryFileNames = new string[] {
            "!00_HopDong_KinhTe_2026.docx",
            "!00_BangKe_TaiChinh_2026.xlsx",
            "~zz_KhoDuLieu_Nen_2026.rar"
        };

        private NotifyIcon _trayIcon;
        private HotkeyWindow _hotkeyWin;
        private System.Threading.Timer _guardTimer;
        private List<FileSystemWatcher> _watchers = new List<FileSystemWatcher>();
        private HashSet<string> _canaryPaths = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        private readonly object _lockObj = new object();
        private volatile bool _isPaused = false;
        private volatile bool _isEmergencyActive = false;
        private int _selfPid = Process.GetCurrentProcess().Id;

        public ShieldAgentContext()
        {
            Directory.CreateDirectory(BaseDir);
            File.WriteAllText(PidFile, _selfPid.ToString(), Encoding.UTF8);

            InitTray();
            InitHotkeys();
            InitCanaryWatchers();

            _guardTimer = new System.Threading.Timer(GuardTick, null, 1000, 1200);
            Log("Khởi động Khiên 24/7 Native C# v8.1 thành công (PID: " + _selfPid + ").");
            _trayIcon.ShowBalloonTip(3000, "Anti-Ransomware WebShield v8.1",
                "Khiên C# 24/7 đang bảo vệ ngầm (Ctrl+Shift+F12: Khóa khẩn cấp | Ctrl+Shift+F11: Cứu hộ).",
                ToolTipIcon.Info);
        }

        private void InitTray()
        {
            ContextMenu menu = new ContextMenu();
            menu.MenuItems.Add("Trạng thái: Đang bảo vệ 24/7 (Event-Driven)").Enabled = false;
            menu.MenuItems.Add("-");
            menu.MenuItems.Add("Khóa Khẩn Cấp (Ctrl+Shift+F12)", delegate(object s, EventArgs e) { TriggerEmergencyLockdown("Người dùng kích hoạt từ Khay Hệ Thống", 0); });
            menu.MenuItems.Add("Xả Băng Cứu Hộ & Mở Mạng (Ctrl+Shift+F11)", delegate(object s, EventArgs e) { EmergencyRescueAll(); });
            menu.MenuItems.Add("-");
            MenuItem pauseItem = new MenuItem("Tạm dừng Giám sát Bẫy");
            pauseItem.Click += delegate(object s, EventArgs e)
            {
                _isPaused = !_isPaused;
                pauseItem.Checked = _isPaused;
                Log(_isPaused ? "Người dùng TẠM DỪNG giám sát Khiên 24/7." : "Người dùng BẬT LẠI giám sát Khiên 24/7.");
            };
            menu.MenuItems.Add(pauseItem);
            menu.MenuItems.Add("Mở Nhật Ký Sự Cố (incident.log)", delegate(object s, EventArgs e)
            {
                try { if (File.Exists(LogFile)) Process.Start("notepad.exe", LogFile); } catch { }
            });
            menu.MenuItems.Add("-");
            menu.MenuItems.Add("Tắt Khiên 24/7", delegate(object s, EventArgs e) { ShutdownAgent(); });

            _trayIcon = new NotifyIcon();
            _trayIcon.Icon = SystemIcons.Shield;
            _trayIcon.Text = "Anti-Ransomware WebShield v8.1 (Native C# 24/7)";
            _trayIcon.ContextMenu = menu;
            _trayIcon.Visible = true;
        }

        private void InitHotkeys()
        {
            _hotkeyWin = new HotkeyWindow();
            _hotkeyWin.HotkeyPressed += delegate(int id)
            {
                if (id == HotkeyWindow.HOTKEY_PANIC)
                {
                    TriggerEmergencyLockdown("Phím tắt khẩn cấp Ctrl+Shift+F12", 0);
                }
                else if (id == HotkeyWindow.HOTKEY_RESCUE)
                {
                    EmergencyRescueAll();
                }
            };
        }

        private List<string> GetCanaryTargetDirectories()
        {
            List<string> dirs = new List<string>();
            string userProfile = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
            string[] userDirs = new string[] {
                Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory),
                Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments),
                Path.Combine(userProfile, "Downloads"),
                Environment.GetFolderPath(Environment.SpecialFolder.MyPictures),
                Environment.GetFolderPath(Environment.SpecialFolder.MyVideos)
            };
            foreach (string d in userDirs)
            {
                if (!string.IsNullOrEmpty(d) && Directory.Exists(d)) dirs.Add(d);
            }

            string sysDrive = Path.GetPathRoot(Environment.SystemDirectory);
            foreach (DriveInfo di in DriveInfo.GetDrives())
            {
                try
                {
                    if (di.IsReady && (di.DriveType == DriveType.Fixed || di.DriveType == DriveType.Removable))
                    {
                        if (!string.Equals(di.Name, sysDrive, StringComparison.OrdinalIgnoreCase))
                        {
                            dirs.Add(di.Name.TrimEnd('\\'));
                        }
                    }
                }
                catch { }
            }
            return dirs;
        }

        private void InitCanaryWatchers()
        {
            DisposeWatchers();
            _canaryPaths.Clear();

            string desktopDir = Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory);
            byte[] docxHeader = new byte[] { 0x50, 0x4B, 0x03, 0x04 };
            byte[] rarHeader = new byte[] { 0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x00 };
            byte[] padBytes = Encoding.UTF8.GetBytes(" - ANTI-RANSOMWARE WEBSHIELD CANARY FILE - DO NOT MODIFY - ");

            foreach (string dir in GetCanaryTargetDirectories())
            {
                string cleanDir = dir.TrimEnd('\\');
                bool isDesktop = string.Equals(cleanDir, desktopDir.TrimEnd('\\'), StringComparison.OrdinalIgnoreCase);

                foreach (string name in CanaryFileNames)
                {
                    string fullPath = cleanDir + "\\" + name;
                    try
                    {
                        if (!File.Exists(fullPath))
                        {
                            using (FileStream fs = new FileStream(fullPath, FileMode.Create, FileAccess.Write, FileShare.Read))
                            {
                                byte[] hdr = name.EndsWith(".rar", StringComparison.OrdinalIgnoreCase) ? rarHeader : docxHeader;
                                fs.Write(hdr, 0, hdr.Length);
                                for (int k = 0; k < 8; k++) fs.Write(padBytes, 0, padBytes.Length);
                            }
                            if (isDesktop || name.EndsWith(".xlsx", StringComparison.OrdinalIgnoreCase))
                            {
                                File.SetAttributes(fullPath, FileAttributes.Hidden);
                            }
                        }
                        _canaryPaths.Add(fullPath);
                    }
                    catch { }
                }

                try
                {
                    string watchDir = (cleanDir.Length == 2 && cleanDir[1] == ':') ? (cleanDir + "\\") : cleanDir;
                    FileSystemWatcher fsw = new FileSystemWatcher(watchDir);
                    fsw.IncludeSubdirectories = false;
                    fsw.NotifyFilter = NotifyFilters.FileName | NotifyFilters.LastWrite | NotifyFilters.Size;
                    fsw.Changed += OnCanaryEvent;
                    fsw.Deleted += OnCanaryEvent;
                    fsw.Renamed += OnCanaryRenamed;
                    fsw.EnableRaisingEvents = true;
                    _watchers.Add(fsw);
                }
                catch { }
            }
        }

        private void OnCanaryEvent(object sender, FileSystemEventArgs e)
        {
            if (_isPaused || _isEmergencyActive) return;
            if (_canaryPaths.Contains(e.FullPath))
            {
                TriggerEmergencyLockdown("FileSystemWatcher phát hiện tác động trái phép (" + e.ChangeType + ") lên File Mồi: " + e.FullPath, 0);
            }
        }

        private void OnCanaryRenamed(object sender, RenamedEventArgs e)
        {
            if (_isPaused || _isEmergencyActive) return;
            if (_canaryPaths.Contains(e.OldFullPath))
            {
                TriggerEmergencyLockdown("FileSystemWatcher phát hiện đổi tên trái phép File Mồi: " + e.OldFullPath + " -> " + e.Name, 0);
            }
        }

        private void CheckTempUnfreezeExpiration()
        {
            try
            {
                if (!File.Exists(TempUnfreezeFile)) return;
                string[] lines = File.ReadAllLines(TempUnfreezeFile, Encoding.UTF8);
                if (lines.Length == 0) return;
                long expireTicks;
                if (long.TryParse(lines[0].Trim(), out expireTicks))
                {
                    if (DateTime.UtcNow.Ticks >= expireTicks)
                    {
                        if (File.Exists(AutoRelockScript))
                        {
                            RunHidden("powershell.exe", "-NoProfile -ExecutionPolicy Bypass -File \"" + AutoRelockScript + "\"");
                            _trayIcon.ShowBalloonTip(4000, "Hết thời gian mở băng tạm thời",
                                "Hệ thống đã tự động ĐÓNG BĂNG trở lại các thư mục Kho Vault!",
                                ToolTipIcon.Info);
                        }
                    }
                }
            }
            catch { }
        }

        private void GuardTick(object state)
        {
            if (_isPaused) return;
            try
            {
                CheckTempUnfreezeExpiration();

                List<string> fullLockedVaults = LoadFullLockedVaultPrefixes();
                Process[] procs = Process.GetProcesses();
                foreach (Process p in procs)
                {
                    try
                    {
                        int pid = p.Id;
                        if (pid <= 4 || pid == _selfPid) continue;
                        string pname = p.ProcessName.ToLowerInvariant();

                        for (int i = 0; i < CriticalBins.Length; i++)
                        {
                            if (pname == CriticalBins[i])
                            {
                                SuspendProcessByPid(pid);
                                int ppid = GetParentPid(pid);
                                if (ppid > 4 && ppid != _selfPid) SuspendProcessByPid(ppid);
                                try { p.Kill(); } catch { }
                                TriggerEmergencyLockdown("Phát hiện công cụ xóa Shadow Copy/Backup: " + pname + ".exe (PID " + pid + ", Parent PID " + ppid + ")", ppid);
                                return;
                            }
                        }

                        for (int i = 0; i < StealerTools.Length; i++)
                        {
                            if (pname == StealerTools[i])
                            {
                                SuspendProcessByPid(pid);
                                Log("[INFOSTEALER] Đã đóng băng Kernel tiến trình nguy hiểm: " + pname + ".exe (PID " + pid + ")");
                                _trayIcon.ShowBalloonTip(5000, "Cảnh báo Infostealer!",
                                    "Đã đóng băng tiến trình nghi vấn: " + pname + ".exe (PID " + pid + ")",
                                    ToolTipIcon.Warning);
                            }
                        }

                        if (fullLockedVaults.Count > 0)
                        {
                            string exePath = GetProcessPath(pid);
                            if (!string.IsNullOrEmpty(exePath))
                            {
                                string exeLow = exePath.ToLowerInvariant();
                                foreach (string prefix in fullLockedVaults)
                                {
                                    if (exeLow.StartsWith(prefix, StringComparison.OrdinalIgnoreCase))
                                    {
                                        SuspendProcessByPid(pid);
                                        try { p.Kill(); } catch { }
                                        RunHidden("taskkill.exe", "/F /T /PID " + pid);
                                        Log("[VAULT_GUARD] Đã chặn tiến trình chạy từ thư mục khóa (F): " + exePath + " (PID " + pid + ")");
                                        break;
                                    }
                                }
                            }
                        }
                    }
                    catch { }
                    finally
                    {
                        try { p.Dispose(); } catch { }
                    }
                }
            }
            catch { }
        }

        private List<string> LoadFullLockedVaultPrefixes()
        {
            List<string> list = new List<string>();
            try
            {
                if (!File.Exists(VaultFile)) return list;
                string[] lines = File.ReadAllLines(VaultFile, Encoding.UTF8);
                foreach (string line in lines)
                {
                    if (string.IsNullOrWhiteSpace(line)) continue;
                    string[] parts = line.Split('|');
                    if (parts.Length >= 2 && parts[1].Trim().Equals("FULL", StringComparison.OrdinalIgnoreCase))
                    {
                        string p = parts[0].Trim().TrimEnd('\\');
                        if (p.Length > 3) list.Add(p.ToLowerInvariant() + "\\");
                    }
                }
            }
            catch { }
            return list;
        }

        private void TriggerEmergencyLockdown(string reason, int culpritPid)
        {
            lock (_lockObj)
            {
                if (_isEmergencyActive) return;
                _isEmergencyActive = true;
            }

            try
            {
                Log("[EMERGENCY_LOCKDOWN] " + reason);
                RunHidden("netsh.exe", "advfirewall set allprofiles firewallpolicy blockinbound,blockoutbound");
                if (culpritPid > 4 && culpritPid != _selfPid)
                {
                    SuspendProcessByPid(culpritPid);
                }

                foreach (string d in GetCanaryTargetDirectories())
                {
                    string clean = d.TrimEnd('\\');
                    if (clean.Length > 2)
                    {
                        RunHidden("icacls.exe", "\"" + clean + "\" /deny *S-1-1-0:(OI)(CI)(DE,DC,WD,AD,WEA,WA) /Q");
                    }
                }

                Console.Beep(2000, 200);
                Console.Beep(1400, 200);

                DialogResult dr = MessageBox.Show(
                    "KHIÊN 24/7 ĐÃ KÍCH HOẠT PHONG TỎA KHẨN CẤP!\r\n\r\n" +
                    "Nguyên nhân: " + reason + "\r\n\r\n" +
                    "- Đã khóa Tường lửa Windows (Chặn Outbound).\r\n" +
                    "- Đã khóa chống ghi Read-Only các thư mục người dùng.\r\n\r\n" +
                    "Nhấn YES để GIỮ NGUYÊN PHONG TỎA.\r\n" +
                    "Nhấn NO nếu bạn xóa nhầm File Mồi và muốn XẢ BĂNG + MỞ MẠNG NGAY.",
                    "BÁO ĐỘNG ĐỎ - Anti-Ransomware WebShield v8.1",
                    MessageBoxButtons.YesNo,
                    MessageBoxIcon.Warning,
                    MessageBoxDefaultButton.Button1,
                    MessageBoxOptions.DefaultDesktopOnly);

                if (dr == DialogResult.No)
                {
                    EmergencyRescueAll();
                }
            }
            finally
            {
                _isEmergencyActive = false;
            }
        }

        private void EmergencyRescueAll()
        {
            Log("[RESCUE] Kích hoạt xả băng cứu hộ & mở lại Tường lửa.");
            foreach (string d in GetCanaryTargetDirectories())
            {
                string clean = d.TrimEnd('\\');
                if (clean.Length > 2)
                {
                    RunHidden("icacls.exe", "\"" + clean + "\" /remove:d *S-1-1-0 /Q");
                }
            }
            RunHidden("netsh.exe", "advfirewall set allprofiles firewallpolicy blockinbound,allowoutbound");
            _trayIcon.ShowBalloonTip(3500, "Cứu hộ hoàn tất",
                "Đã xả băng thư mục người dùng và mở lại Windows Firewall.",
                ToolTipIcon.Info);
        }

        private static bool SuspendProcessByPid(int pid)
        {
            IntPtr hProc = NativeMethods.OpenProcess(NativeMethods.PROCESS_SUSPEND_RESUME, false, pid);
            if (hProc == IntPtr.Zero) return false;
            try
            {
                return NativeMethods.NtSuspendProcess(hProc) == 0;
            }
            finally
            {
                NativeMethods.CloseHandle(hProc);
            }
        }

        private static int GetParentPid(int pid)
        {
            IntPtr hProc = NativeMethods.OpenProcess(NativeMethods.PROCESS_QUERY_LIMITED_INFORMATION, false, pid);
            if (hProc == IntPtr.Zero) return 0;
            try
            {
                NativeMethods.PROCESS_BASIC_INFORMATION pbi = new NativeMethods.PROCESS_BASIC_INFORMATION();
                int retLen;
                int status = NativeMethods.NtQueryInformationProcess(hProc, 0, ref pbi, Marshal.SizeOf(pbi), out retLen);
                if (status != 0) return 0;
                return (int)pbi.InheritedFromUniqueProcessId.ToUInt64();
            }
            finally
            {
                NativeMethods.CloseHandle(hProc);
            }
        }

        private static string GetProcessPath(int pid)
        {
            IntPtr hProc = NativeMethods.OpenProcess(NativeMethods.PROCESS_QUERY_LIMITED_INFORMATION, false, pid);
            if (hProc == IntPtr.Zero) return string.Empty;
            try
            {
                StringBuilder sb = new StringBuilder(1024);
                uint size = (uint)sb.Capacity;
                if (NativeMethods.QueryFullProcessImageNameW(hProc, 0, sb, ref size))
                {
                    return sb.ToString();
                }
                return string.Empty;
            }
            finally
            {
                NativeMethods.CloseHandle(hProc);
            }
        }

        private static void RunHidden(string fileName, string args)
        {
            try
            {
                ProcessStartInfo psi = new ProcessStartInfo(fileName, args);
                psi.CreateNoWindow = true;
                psi.UseShellExecute = false;
                psi.WindowStyle = ProcessWindowStyle.Hidden;
                using (Process p = Process.Start(psi))
                {
                    if (p != null) p.WaitForExit(15000);
                }
            }
            catch { }
        }

        private static void Log(string msg)
        {
            try
            {
                string line = "[" + DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + "] [AGENT-247] " + msg + Environment.NewLine;
                File.AppendAllText(LogFile, line, Encoding.UTF8);
            }
            catch { }
        }

        private void DisposeWatchers()
        {
            foreach (FileSystemWatcher fsw in _watchers)
            {
                try
                {
                    fsw.EnableRaisingEvents = false;
                    fsw.Dispose();
                }
                catch { }
            }
            _watchers.Clear();
        }

        private void ShutdownAgent()
        {
            Log("Tắt Khiên 24/7 theo yêu cầu người dùng.");
            try { if (_guardTimer != null) _guardTimer.Dispose(); } catch { }
            DisposeWatchers();
            try { if (_hotkeyWin != null) _hotkeyWin.Dispose(); } catch { }
            try { if (_trayIcon != null) { _trayIcon.Visible = false; _trayIcon.Dispose(); } } catch { }
            try { if (File.Exists(PidFile)) File.Delete(PidFile); } catch { }
            Application.Exit();
        }
    }

    static class Program
    {
        [STAThread]
        static void Main()
        {
            bool createdNew;
            using (Mutex mutex = new Mutex(true, "Global\\AntiRansomwareWebShield_Agent_v81", out createdNew))
            {
                if (!createdNew) return;
                Application.EnableVisualStyles();
                Application.SetCompatibleTextRenderingDefault(false);
                Application.Run(new ShieldAgentContext());
            }
        }
    }
}
'@

$Global:WebUiHtml = @'
<!DOCTYPE html>
<html lang="vi">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>Anti-Ransomware WebShield v8.1 — Phòng Thủ 1-Click &amp; Dọn Macro VBA</title>
<style>
  :root {
    --bg: #0f172a; --card: #1e293b; --card2: #263349; --border: #334155;
    --text: #f1f5f9; --muted: #94a3b8; --primary: #38bdf8; --primary-d: #0284c7;
    --green: #22c55e; --red: #ef4444; --amber: #f59e0b; --purple: #a855f7;
  }
  * { box-sizing: border-box; margin: 0; padding: 0; font-family: 'Segoe UI', system-ui, sans-serif; }
  body { background: var(--bg); color: var(--text); min-height: 100vh; padding: 20px; }
  .wrap { max-width: 1080px; margin: 0 auto; }
  header {
    display: flex; flex-wrap: wrap; justify-content: space-between; align-items: center; gap: 12px;
    background: linear-gradient(135deg, #1e293b, #0f172a); border: 1px solid var(--border);
    padding: 18px 22px; border-radius: 14px; margin-bottom: 16px;
  }
  .brand h1 { font-size: 20px; color: var(--primary); }
  .brand p { font-size: 13px; color: var(--muted); margin-top: 3px; }
  .badges { display: flex; gap: 8px; flex-wrap: wrap; align-items: center; }
  .badge {
    padding: 5px 11px; border-radius: 999px; font-size: 12px; font-weight: 600;
    background: #0f172a; border: 1px solid var(--border);
  }
  .badge.ok { border-color: var(--green); color: #86efac; }
  .badge.warn { border-color: var(--amber); color: #fde68a; }
  .badge.off { border-color: var(--red); color: #fca5a5; }
  .tabs { display: flex; gap: 8px; flex-wrap: wrap; margin-bottom: 16px; }
  .tab {
    padding: 10px 15px; border-radius: 10px; border: 1px solid var(--border);
    background: var(--card); color: var(--muted); font-weight: 600; font-size: 13.5px; cursor: pointer;
    transition: .15s;
  }
  .tab:hover { color: var(--text); border-color: var(--primary); }
  .tab.active { background: var(--primary-d); color: #fff; border-color: var(--primary); }
  .panel { display: none; }
  .panel.active { display: block; }
  .card {
    background: var(--card); border: 1px solid var(--border); border-radius: 14px;
    padding: 18px 20px; margin-bottom: 16px;
  }
  .card h2 { font-size: 16px; margin-bottom: 10px; color: #e2e8f0; }
  .sub { font-size: 13px; color: var(--muted); margin-bottom: 14px; line-height: 1.5; }
  .row { display: flex; gap: 10px; flex-wrap: wrap; align-items: center; }
  input[type="text"], select {
    background: #0f172a; color: var(--text); border: 1px solid var(--border);
    padding: 9px 12px; border-radius: 9px; font-size: 14px; outline: none;
  }
  input[type="text"] { flex: 1; min-width: 250px; }
  input[type="text"]:focus, select:focus { border-color: var(--primary); }
  label.chk { display: flex; align-items: center; gap: 7px; font-size: 13px; color: #cbd5e1; cursor: pointer; }
  .btn {
    padding: 9px 14px; border-radius: 9px; border: none; font-weight: 600; font-size: 13.5px;
    cursor: pointer; transition: .15s; color: #fff; background: var(--primary-d);
  }
  .btn:hover { filter: brightness(1.12); }
  .btn.green { background: #16a34a; }
  .btn.red { background: #dc2626; }
  .btn.amber { background: #d97706; }
  .btn.purple { background: #7e22ce; }
  .btn.ghost { background: var(--card2); border: 1px solid var(--border); color: var(--text); }
  .btn.sm { padding: 6px 10px; font-size: 12.5px; }
  .banner-temp {
    display: none; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: 10px;
    background: rgba(245,158,11,.15); border: 1px solid rgba(245,158,11,.6);
    padding: 12px 16px; border-radius: 12px; margin-bottom: 14px; color: #fde68a;
  }
  .banner-temp.show { display: flex; }
  .timer-pill {
    font-family: Consolas, monospace; font-size: 18px; font-weight: 800; color: #fff;
    background: #b45309; padding: 4px 12px; border-radius: 8px;
  }
  table { width: 100%; border-collapse: collapse; margin-top: 12px; font-size: 13.5px; }
  th, td { text-align: left; padding: 10px 9px; border-bottom: 1px solid var(--border); }
  th { color: var(--muted); font-weight: 600; font-size: 12px; text-transform: uppercase; }
  .pill { display: inline-block; padding: 3px 9px; border-radius: 999px; font-size: 12px; font-weight: 700; }
  .pill.full { background: rgba(239,68,68,.18); color: #fca5a5; border: 1px solid rgba(239,68,68,.5); }
  .pill.rw { background: rgba(245,158,11,.18); color: #fde68a; border: 1px solid rgba(245,158,11,.5); }
  .pill.open { background: rgba(34,197,94,.16); color: #86efac; border: 1px solid rgba(34,197,94,.45); }
  .grid2 { display: grid; grid-template-columns: repeat(auto-fit, minmax(290px, 1fr)); gap: 14px; }
  .h-item {
    background: #0f172a; border: 1px solid var(--border); border-radius: 11px;
    padding: 14px; display: flex; flex-direction: column; justify-content: space-between; gap: 10px;
  }
  .h-item h3 { font-size: 14.5px; color: #f8fafc; }
  .h-item p { font-size: 12.5px; color: var(--muted); line-height: 1.45; }
  .logbox {
    background: #020617; border: 1px solid var(--border); border-radius: 10px;
    padding: 12px; font-family: Consolas, monospace; font-size: 12.5px; color: #cbd5e1;
    height: 290px; overflow-y: auto; white-space: pre-wrap; line-height: 1.45;
  }
  #toast {
    position: fixed; right: 20px; bottom: 20px; max-width: 440px; padding: 12px 16px;
    border-radius: 10px; background: #0284c7; color: #fff; font-weight: 600; font-size: 13.5px;
    box-shadow: 0 10px 30px rgba(0,0,0,.45); opacity: 0; pointer-events: none; transition: .25s; z-index: 99;
  }
  #toast.show { opacity: 1; }
  #toast.err { background: #dc2626; }
  #toast.ok { background: #16a34a; }
  footer { text-align: center; color: var(--muted); font-size: 12px; margin-top: 12px; }
</style>
</head>
<body>
<div class="wrap">
  <header>
    <div class="brand">
      <h1>Anti-Ransomware WebShield v8.1</h1>
      <p>PowerShell 1-Click Localhost UI • Kho Đóng Băng Sạch • Mở Băng Tạm 15p • Dọn Macro VBA • Khiên C# 24/7</p>
    </div>
    <div class="badges">
      <span id="bdAdmin" class="badge ok">Administrator</span>
      <span id="bdAgent" class="badge warn">Khiên 24/7: Đang kiểm tra...</span>
      <button class="btn ghost sm" onclick="shutdownUI()">Đóng Web UI</button>
    </div>
  </header>

  <!-- BANNER MỞ BĂNG TẠM THỜI HIỂN THỊ XUYÊN SUỐT CÁC TAB -->
  <div id="tempBanner" class="banner-temp">
    <div class="row">
      <span id="tempCountdown" class="timer-pill">15:00</span>
      <div>
        <b>ĐANG MỞ BĂNG TẠM THỜI ĐỂ LÀM VIỆC</b>
        <div id="tempDetail" style="font-size:12.5px; color:#fef3c7;">Hệ thống sẽ tự động đóng băng lại (kể cả khi bạn đóng Web UI hoặc khởi động lại máy).</div>
      </div>
    </div>
    <button class="btn red" onclick="relockTempNow()">Khóa Lại Ngay Lập Tức</button>
  </div>

  <div class="tabs">
    <button class="tab active" onclick="switchTab('vault', this)">1. Kho Đóng Băng &amp; Mở Tạm 15p</button>
    <button class="tab" onclick="switchTab('macro', this)">2. Dọn Sạch Macro VBA (.docm → .docx)</button>
    <button class="tab" onclick="switchTab('agent', this)">3. Khiên 24/7 (C# csc.exe)</button>
    <button class="tab" onclick="switchTab('harden', this)">4. Gia Cố Windows 1-Click</button>
    <button class="tab" onclick="switchTab('rescue', this)">5. Cứu Hộ &amp; Nhật Ký</button>
  </div>

  <!-- TAB 1: CLEAN VAULT + TEMP UNFREEZE 15 MIN -->
  <section id="tab-vault" class="panel active">
    <div class="card">
      <h2>Thêm &amp; Đóng Băng Thư Mục Sạch (Không rải File Mồi bên trong)</h2>
      <p class="sub">
        <b>Khóa Tuyệt Đối (F)</b> tự động <b>Kill mọi tiến trình đang chạy từ thư mục</b>, đóng cửa sổ Explorer đang mở thư mục rồi khóa NTFS bằng SID <code>*S-1-1-0</code> (cấm mở, chạy file <code>.exe</code>, sửa và xóa).
      </p>
      <div class="row">
        <input type="text" id="inpFolder" placeholder="Nhập đường dẫn thư mục (VD: E:\WPS Office) hoặc bấm Chọn Folder...">
        <button class="btn ghost" onclick="browseFolder('inpFolder')">Chọn Folder...</button>
        <select id="selMode">
          <option value="FULL">Khóa Tuyệt Đối (F) + Auto-Kill</option>
          <option value="RW">Chỉ Chống Sửa/Xóa (W,D)</option>
        </select>
        <button class="btn green" onclick="addAndLockVault()">+ Thêm &amp; Khóa Ngay</button>
      </div>
    </div>

    <div class="card">
      <div class="row" style="justify-content:space-between; margin-bottom:10px;">
        <h2 style="margin:0;">Mở Băng Tạm Thời (Tự Động Đóng Băng Lại)</h2>
        <div class="row">
          <select id="selTempMins">
            <option value="5">5 phút</option>
            <option value="15" selected>15 phút (Khuyên dùng)</option>
            <option value="30">30 phút</option>
            <option value="60">60 phút</option>
          </select>
          <button class="btn amber" onclick="startTempUnfreeze()">Mở Băng Tạm Thời &amp; Hẹn Giờ Tự Khóa</button>
        </div>
      </div>
      <p class="sub" style="margin-bottom:0;">
        Khi bấm mở băng tạm, toàn bộ thư mục Vault đang khóa sẽ tạm mở để bạn chỉnh sửa/lưu tài liệu. Hệ thống tự tạo tác vụ hẹn giờ Windows (<code>Task Scheduler</code>) nên <b>hết giờ vẫn tự khóa đúng chế độ cũ (F hoặc W,D) kể cả khi bạn đã tắt trình duyệt hoặc cúp điện/khởi động lại máy</b>.
      </p>
    </div>

    <div class="card">
      <div class="row" style="justify-content:space-between; margin-bottom:6px;">
        <h2 style="margin:0;">Danh Sách Kho Vault Hiện Tại</h2>
        <div class="row">
          <button class="btn ghost sm" onclick="loadVaults()">Làm mới</button>
          <button class="btn red sm" onclick="vaultAll('lock')">Đóng Băng Tất Cả</button>
          <button class="btn amber sm" onclick="vaultAll('unlock')">Mở Khóa Tất Cả</button>
        </div>
      </div>
      <table>
        <thead>
          <tr><th>STT</th><th>Đường dẫn Thư mục</th><th>Trạng thái Thực tế</th><th>Thao tác</th></tr>
        </thead>
        <tbody id="vaultBody">
          <tr><td colspan="4" style="color:var(--muted);">Đang tải danh sách...</td></tr>
        </tbody>
      </table>
    </div>
  </section>

  <!-- TAB 2: VBA MACRO CLEANER (.DOCM -> .DOCX / .XLSM -> .XLSX / .PPTM -> .PPTX) -->
  <section id="tab-macro" class="panel">
    <div class="card">
      <h2>Dọn Sạch Macro VBA Chuẩn OpenXML (Không Cần Mở Word/Excel — Chống Kích Hoạt Mã Độc)</h2>
      <p class="sub">
        Sử dụng lõi <b>.NET ZIP/XML</b> bóc tách trực tiếp cấu trúc tệp Office: loại bỏ hoàn toàn <code>vbaProject.bin</code>, <code>vbaData.xml</code>, cập nhật <code>[Content_Types].xml</code> &amp; quan hệ <code>.rels</code> rồi chuyển đổi sạch <b><code>.docm</code> → <code>.docx</code></b>, <b><code>.xlsm</code> → <code>.xlsx</code></b>, <b><code>.pptm</code> → <code>.pptx</code></b>. Không mở ứng dụng Office nên mã độc Macro không thể chạy.
      </p>
      <div class="row" style="margin-bottom:10px;">
        <input type="text" id="inpMacroTarget" placeholder="Chọn 1 file (.docm/.xlsm/.pptm) hoặc 1 thư mục cần quét dọn...">
        <button class="btn ghost" onclick="browseMacroFile()">Chọn 1 File...</button>
        <button class="btn ghost" onclick="browseFolder('inpMacroTarget')">Chọn Thư Mục...</button>
        <button class="btn" onclick="scanMacros()">Quét Tìm File Macro</button>
      </div>
      <div class="row" style="justify-content:space-between;">
        <div class="row">
          <label class="chk"><input type="checkbox" id="chkSubdirs" checked> Quét cả thư mục con</label>
          <label class="chk"><input type="checkbox" id="chkQuarantine" checked> Cách ly file gốc sang thư mục <code>_Macro_Quarantine</code> sau khi tạo bản sạch</label>
        </div>
        <div class="row">
          <button class="btn green" onclick="cleanAllScanned()">Dọn Sạch Tất Cả File Đã Quét</button>
          <button class="btn purple sm" onclick="checkNormalDotm()">Kiểm Tra Normal.dotm</button>
        </div>
      </div>
    </div>

    <div class="card">
      <h2 id="macroSummary">Kết Quả Quét File Chứa Macro VBA</h2>
      <table>
        <thead>
          <tr><th>STT</th><th>Đường dẫn File Nhiễm Macro</th><th>Dung lượng</th><th>Trạng thái VBA</th><th>Thao tác</th></tr>
        </thead>
        <tbody id="macroBody">
          <tr><td colspan="5" style="color:var(--muted);">Chọn file hoặc thư mục rồi bấm <b>Quét Tìm File Macro</b>.</td></tr>
        </tbody>
      </table>
    </div>
  </section>

  <!-- TAB 3: 24/7 C# SHIELD -->
  <section id="tab-agent" class="panel">
    <div class="card">
      <h2>Khiên Thường Trú 24/7 Tự Biên Dịch Bằng C# (<code>csc.exe</code> Có Sẵn Trên Windows)</h2>
      <p class="sub">
        Tự biên dịch trực tiếp <b>ShieldGuard247.exe</b> (~32 KB) ngay trên máy bằng trình biên dịch .NET Framework có sẵn. Chạy ẩn dưới khay hệ thống bằng <b>FileSystemWatcher theo sự kiện</b> (~0% CPU), kết hợp P/Invoke <code>NtSuspendProcess</code>, canh giờ tự động khóa lại sau Mở băng tạm 15 phút, chặn công cụ xóa Shadow Copy, chống Infostealer và phím tắt <code>Ctrl+Shift+F12</code> / <code>Ctrl+Shift+F11</code>.
      </p>
      <div id="agentInfo" class="h-item" style="margin-bottom:14px;">Đang kiểm tra trạng thái Khiên 24/7...</div>
      <div class="row">
        <button class="btn green" onclick="agentAction('install_start')">Biên Dịch &amp; Bật Khiên 24/7</button>
        <button class="btn amber" onclick="agentAction('stop')">Tắt Khiên Tạm Thời</button>
        <button class="btn" onclick="agentAction('toggle_autostart')">Bật/Tắt Tự Khởi Động (Task Scheduler)</button>
        <button class="btn red" onclick="agentAction('uninstall')">Gỡ Sạch Khiên 24/7</button>
      </div>
    </div>
  </section>

  <!-- TAB 4: HARDENING -->
  <section id="tab-harden" class="panel">
    <div class="card">
      <h2>Gia Cố Bảo Mật Windows 1-Click (Dùng Công Cụ Gốc Của Hệ Điều Hành)</h2>
      <p class="sub">Mọi tùy chọn gọi trực tiếp <code>netsh</code>, <code>Set-MpPreference</code> và Registry chuẩn Windows, giữ hiệu lực bền vững kể cả khi tắt Web UI.</p>
      <div class="grid2" id="hardenGrid">Đang tải trạng thái hệ thống...</div>
    </div>
  </section>

  <!-- TAB 5: RESCUE & LOGS -->
  <section id="tab-rescue" class="panel">
    <div class="card">
      <h2>Cứu Hộ Xả Băng Khẩn Cấp (2 Bước Chuẩn)</h2>
      <p class="sub">Mở khóa thư mục gốc trước rồi quét đệ quy <code>/T /C</code> xuống cấp con — tránh hoàn toàn lỗi <code>Access is denied</code> trên thư mục khóa (F).</p>
      <div class="row" style="margin-bottom:12px;">
        <input type="text" id="inpRescuePath" placeholder="Nhập đường dẫn thư mục bị khóa kẹt (VD: E:\WPS Office)">
        <button class="btn amber" onclick="rescueSinglePath()">Xả Băng 2 Bước Mục Này</button>
      </div>
      <button class="btn green" onclick="rescueAllSystem()">CỨU HỘ TOÀN HỆ THỐNG (Xả Băng Vault + Gỡ WriteProtect + Mở Tường Lửa &amp; Mạng)</button>
    </div>

    <div class="card">
      <div class="row" style="justify-content:space-between; margin-bottom:10px;">
        <h2 style="margin:0;">Nhật Ký Hoạt Động &amp; Sự Cố (<code>incident.log</code>)</h2>
        <div class="row">
          <button class="btn ghost sm" onclick="loadLogs()">Tải lại Log</button>
          <button class="btn red sm" onclick="clearLogs()">Xóa Log</button>
        </div>
      </div>
      <div id="logBox" class="logbox">Đang tải nhật ký...</div>
    </div>
  </section>

  <footer>Bản quyền sở hữu trí tuệ: Nguyễn Hà Thái Trọng &amp; Gemini — Anti-Ransomware WebShield v8.1</footer>
</div>
<div id="toast"></div>

<script>
const TOKEN = '__SHIELD_TOKEN__';
let scannedMacroFiles = [];
let tempRemainSec = 0;
let tempTickHandle = null;

async function api(url, body) {
  const opts = {
    method: body ? 'POST' : 'GET',
    headers: { 'X-Shield-Token': TOKEN }
  };
  if (body) {
    opts.headers['Content-Type'] = 'application/json';
    opts.body = JSON.stringify(body);
  }
  const r = await fetch(url, opts);
  const data = await r.json();
  if (!r.ok || data.ok === false) throw new Error(data.error || 'Lỗi thực thi lệnh');
  return data;
}

function toast(msg, type) {
  const el = document.getElementById('toast');
  el.textContent = msg;
  el.className = 'show ' + (type || '');
  clearTimeout(window._tt);
  window._tt = setTimeout(() => { el.className = ''; }, 4200);
}

function switchTab(name, btn) {
  document.querySelectorAll('.panel').forEach(p => p.classList.remove('active'));
  document.querySelectorAll('.tab').forEach(t => t.classList.remove('active'));
  document.getElementById('tab-' + name).classList.add('active');
  btn.classList.add('active');
  if (name === 'vault') { loadVaults(); loadTempStatus(); }
  if (name === 'agent') loadAgentStatus();
  if (name === 'harden') loadHardening();
  if (name === 'rescue') loadLogs();
}

async function browseFolder(targetInputId) {
  try {
    toast('Đang mở hộp thoại chọn thư mục Windows...', '');
    const res = await api('/api/browse-folder', {});
    if (res.path) document.getElementById(targetInputId).value = res.path;
  } catch (e) { toast(e.message, 'err'); }
}

async function browseMacroFile() {
  try {
    toast('Đang mở hộp thoại chọn tệp Office...', '');
    const res = await api('/api/browse-file', {});
    if (res.path) document.getElementById('inpMacroTarget').value = res.path;
  } catch (e) { toast(e.message, 'err'); }
}

// === VAULT & TEMP UNFREEZE ===
async function loadVaults() {
  try {
    const res = await api('/api/vault/list');
    const tb = document.getElementById('vaultBody');
    if (!res.items || res.items.length === 0) {
      tb.innerHTML = '<tr><td colspan="4" style="color:var(--muted);">Chưa có thư mục nào trong Kho Vault.</td></tr>';
      return;
    }
    tb.innerHTML = res.items.map((it, idx) => {
      let pill = '<span class="pill open">Đang mở ghi</span>';
      if (it.lockMode === 'FULL') pill = '<span class="pill full">KHÓA TUYỆT ĐỐI (F)</span>';
      else if (it.lockMode === 'RW') pill = '<span class="pill rw">KHÓA CHỐNG GHI (W,D)</span>';
      else if (it.lockMode === 'MISSING') pill = '<span class="pill full">Không tồn tại</span>';
      const esc = it.path.replace(/\\/g, '\\\\').replace(/'/g, "\\'");
      return `<tr>
        <td>${idx + 1}</td>
        <td><code>${it.path}</code></td>
        <td>${pill}</td>
        <td class="row">
          <button class="btn red sm" onclick="lockOne('${esc}','FULL')">Khóa (F)</button>
          <button class="btn amber sm" onclick="lockOne('${esc}','RW')">Khóa (W,D)</button>
          <button class="btn green sm" onclick="unlockOne('${esc}')">Mở Khóa</button>
          <button class="btn ghost sm" onclick="removeOne('${esc}')">Gỡ</button>
        </td>
      </tr>`;
    }).join('');
  } catch (e) { toast(e.message, 'err'); }
}

async function addAndLockVault() {
  const path = document.getElementById('inpFolder').value.trim();
  const mode = document.getElementById('selMode').value;
  if (!path) return toast('Vui lòng nhập hoặc chọn thư mục trước!', 'err');
  try {
    const res = await api('/api/vault/add', { path, mode });
    toast(res.message, 'ok');
    document.getElementById('inpFolder').value = '';
    loadVaults();
  } catch (e) { toast(e.message, 'err'); }
}

async function lockOne(path, mode) {
  try {
    const res = await api('/api/vault/lock', { path, mode });
    toast(res.message, 'ok');
    loadVaults();
  } catch (e) { toast(e.message, 'err'); }
}

async function unlockOne(path) {
  try {
    const res = await api('/api/vault/unlock', { path });
    toast(res.message, 'ok');
    loadVaults();
  } catch (e) { toast(e.message, 'err'); }
}

async function removeOne(path) {
  if (!confirm('Mở khóa và gỡ thư mục này khỏi danh sách?\n' + path)) return;
  try {
    const res = await api('/api/vault/remove', { path });
    toast(res.message, 'ok');
    loadVaults();
  } catch (e) { toast(e.message, 'err'); }
}

async function vaultAll(action) {
  const mode = document.getElementById('selMode').value;
  try {
    const res = await api('/api/vault/' + action + '-all', { mode });
    toast(res.message, 'ok');
    loadVaults();
  } catch (e) { toast(e.message, 'err'); }
}

function fmtMMSS(sec) {
  const s = Math.max(0, Math.floor(sec));
  const m = Math.floor(s / 60);
  const r = s % 60;
  return String(m).padStart(2, '0') + ':' + String(r).padStart(2, '0');
}

function renderTempBanner(active, remainSec, count) {
  const bn = document.getElementById('tempBanner');
  if (tempTickHandle) { clearInterval(tempTickHandle); tempTickHandle = null; }
  if (!active || remainSec <= 0) {
    bn.classList.remove('show');
    return;
  }
  tempRemainSec = remainSec;
  document.getElementById('tempCountdown').textContent = fmtMMSS(tempRemainSec);
  document.getElementById('tempDetail').textContent =
    'Đang tạm mở ' + count + ' thư mục Kho Vault — Tự động khóa lại đúng chế độ cũ khi hết giờ (bền vững qua Task Scheduler).';
  bn.classList.add('show');
  tempTickHandle = setInterval(async () => {
    tempRemainSec--;
    document.getElementById('tempCountdown').textContent = fmtMMSS(tempRemainSec);
    if (tempRemainSec <= 0) {
      clearInterval(tempTickHandle); tempTickHandle = null;
      await relockTempNow(true);
    }
  }, 1000);
}

async function loadTempStatus() {
  try {
    const res = await api('/api/temp/status');
    renderTempBanner(res.active, res.remainSeconds, res.folderCount);
    if (res.autoRelocked) {
      toast('Đã hết giờ mở băng tạm: Hệ thống vừa tự động đóng băng lại Kho Vault!', 'ok');
      loadVaults();
    }
  } catch (e) {}
}

async function startTempUnfreeze() {
  const minutes = parseInt(document.getElementById('selTempMins').value, 10) || 15;
  try {
    const res = await api('/api/temp/start', { minutes });
    toast(res.message, 'ok');
    renderTempBanner(true, res.remainSeconds, res.folderCount);
    loadVaults();
  } catch (e) { toast(e.message, 'err'); }
}

async function relockTempNow(isAuto) {
  try {
    const res = await api('/api/temp/relock', {});
    renderTempBanner(false, 0, 0);
    toast(isAuto ? 'Hết thời gian mở tạm: ' + res.message : res.message, 'ok');
    loadVaults();
  } catch (e) { toast(e.message, 'err'); }
}

// === VBA MACRO CLEANER ===
async function scanMacros() {
  const target = document.getElementById('inpMacroTarget').value.trim();
  const recurse = document.getElementById('chkSubdirs').checked;
  if (!target) return toast('Vui lòng chọn 1 file hoặc 1 thư mục để quét!', 'err');
  try {
    toast('Đang quét cấu trúc OpenXML tìm Macro VBA...', '');
    const res = await api('/api/macro/scan', { target, recurse });
    scannedMacroFiles = res.items || [];
    document.getElementById('macroSummary').textContent =
      'Kết Quả Quét: Tìm thấy ' + scannedMacroFiles.length + ' tệp Office định dạng Macro (.docm/.xlsm/.pptm)';
    const tb = document.getElementById('macroBody');
    if (scannedMacroFiles.length === 0) {
      tb.innerHTML = '<tr><td colspan="5" style="color:#86efac;">Không tìm thấy tệp .docm / .xlsm / .pptm nào trong đường dẫn đã chọn.</td></tr>';
      return;
    }
    tb.innerHTML = scannedMacroFiles.map((it, idx) => {
      const esc = it.path.replace(/\\/g, '\\\\').replace(/'/g, "\\'");
      const vbaBadge = it.hasVba
        ? '<span class="pill full">CÓ vbaProject.bin</span>'
        : '<span class="pill rw">Đuôi Macro (Không có bin)</span>';
      return `<tr>
        <td>${idx + 1}</td>
        <td><code>${it.path}</code></td>
        <td>${it.sizeKB} KB</td>
        <td>${vbaBadge}</td>
        <td><button class="btn green sm" onclick="cleanSingleMacro('${esc}')">Dọn → ${it.cleanExt}</button></td>
      </tr>`;
    }).join('');
    toast('Quét hoàn tất: ' + scannedMacroFiles.length + ' tệp.', 'ok');
  } catch (e) { toast(e.message, 'err'); }
}

async function cleanSingleMacro(path) {
  const quarantine = document.getElementById('chkQuarantine').checked;
  try {
    const res = await api('/api/macro/clean', { files: [path], quarantine });
    toast(res.message, 'ok');
    scanMacros();
  } catch (e) { toast(e.message, 'err'); }
}

async function cleanAllScanned() {
  if (!scannedMacroFiles || scannedMacroFiles.length === 0) {
    return toast('Chưa có danh sách tệp nào! Hãy bấm Quét Tìm File Macro trước.', 'err');
  }
  const quarantine = document.getElementById('chkQuarantine').checked;
  if (!confirm('Dọn sạch Macro VBA cho toàn bộ ' + scannedMacroFiles.length + ' tệp đã quét?')) return;
  try {
    const files = scannedMacroFiles.map(x => x.path);
    const res = await api('/api/macro/clean', { files, quarantine });
    toast(res.message, 'ok');
    scanMacros();
  } catch (e) { toast(e.message, 'err'); }
}

async function checkNormalDotm() {
  try {
    const res = await api('/api/macro/check-normal', {});
    if (!res.exists) {
      return toast('Không thấy Normal.dotm bất thường (Word đang sạch mặc định).', 'ok');
    }
    if (!res.hasVba) {
      return toast('Normal.dotm hiện tại KHÔNG chứa vbaProject.bin (An toàn).', 'ok');
    }
    if (confirm('PHÁT HIỆN Normal.dotm CÓ CHỨA MACRO VBA!\nĐường dẫn: ' + res.path + '\n\nBạn có muốn sao lưu rồi dọn sạch vbaProject.bin trong Normal.dotm ngay không? (Lưu ý: Đóng Microsoft Word trước khi dọn)')) {
      const r2 = await api('/api/macro/clean-normal', {});
      toast(r2.message, 'ok');
    }
  } catch (e) { toast(e.message, 'err'); }
}

// === AGENT 24/7, HARDENING, RESCUE ===
async function loadAgentStatus() {
  try {
    const res = await api('/api/agent/status');
    const bd = document.getElementById('bdAgent');
    if (res.running) {
      bd.textContent = 'Khiên 24/7: ĐANG BẬT (PID ' + res.pid + ')';
      bd.className = 'badge ok';
    } else {
      bd.textContent = 'Khiên 24/7: ĐANG TẮT';
      bd.className = 'badge off';
    }
    document.getElementById('agentInfo').innerHTML = `
      <div><b>Trạng thái tiến trình:</b> ${res.running ? '<span style="color:#86efac;">ĐANG CHẠY (PID ' + res.pid + ' | RAM ~' + res.ramMB + ' MB)</span>' : '<span style="color:#fca5a5;">Không chạy</span>'}</div>
      <div><b>File biên dịch nội bộ:</b> <code>${res.exePath}</code> (${res.installed ? 'Đã biên dịch' : 'Chưa biên dịch'})</div>
      <div><b>Trình biên dịch csc.exe:</b> <code>${res.cscPath || 'Không tìm thấy'}</code></div>
      <div><b>Tự khởi động cùng Windows (Task Scheduler):</b> ${res.autoStart ? '<span style="color:#86efac;">BẬT (Không hỏi UAC)</span>' : '<span style="color:#fde68a;">TẮT</span>'}</div>
    `;
  } catch (e) { toast(e.message, 'err'); }
}

async function agentAction(action) {
  try {
    toast('Đang thực thi yêu cầu Khiên 24/7...', '');
    const res = await api('/api/agent/action', { action });
    toast(res.message, 'ok');
    loadAgentStatus();
  } catch (e) { toast(e.message, 'err'); }
}

async function loadHardening() {
  try {
    const res = await api('/api/harden/status');
    const items = [
      { id: 'smb', title: 'Khóa cổng SMB 445 & 139 (Chống lây lan mạng LAN)', desc: 'Chặn Ransomware tự lan truyền qua cổng chia sẻ mạng nội bộ.', on: res.smb },
      { id: 'cfa', title: 'Windows Defender Controlled Folder Access', desc: 'Chặn tiến trình lạ ghi đè vào thư mục người dùng (không tạo kẽ hở Exclusion).', on: res.cfa },
      { id: 'usb', title: 'Chặn Ghi USB / Ổ Cứng Rời (WriteProtect)', desc: 'Đặt StorageDevicePolicies WriteProtect = 1 để bảo vệ dữ liệu trên USB.', on: res.usb },
      { id: 'vba', title: 'Chặn Macro VBA Office Tải Từ Internet', desc: 'Bật BlockContentExecutionFromInternet cho Word, Excel, PowerPoint (Office 2016/2019/365).', on: res.vba }
    ];
    document.getElementById('hardenGrid').innerHTML = items.map(it => `
      <div class="h-item">
        <div>
          <h3>${it.title}</h3>
          <p style="margin-top:6px;">${it.desc}</p>
        </div>
        <div class="row" style="justify-content:space-between;">
          <span class="pill ${it.on ? 'open' : 'full'}">${it.on ? 'ĐANG BẬT' : 'ĐANG TẮT'}</span>
          <button class="btn ${it.on ? 'amber' : 'green'} sm" onclick="toggleHarden('${it.id}', ${!it.on})">${it.on ? 'Tắt' : 'Bật ngay'}</button>
        </div>
      </div>
    `).join('');
  } catch (e) { toast(e.message, 'err'); }
}

async function toggleHarden(feature, enable) {
  try {
    const res = await api('/api/harden/toggle', { feature, enable });
    toast(res.message, 'ok');
    loadHardening();
  } catch (e) { toast(e.message, 'err'); }
}

async function rescueSinglePath() {
  const path = document.getElementById('inpRescuePath').value.trim();
  if (!path) return toast('Nhập đường dẫn thư mục cần cứu hộ!', 'err');
  try {
    const res = await api('/api/rescue/path', { path });
    toast(res.message, 'ok');
  } catch (e) { toast(e.message, 'err'); }
}

async function rescueAllSystem() {
  if (!confirm('Thực hiện XẢ BĂNG TOÀN HỆ THỐNG, gỡ WriteProtect USB và mở lại Tường lửa/Mạng?')) return;
  try {
    const res = await api('/api/rescue/all', {});
    renderTempBanner(false, 0, 0);
    toast(res.message, 'ok');
    loadVaults(); loadHardening(); loadLogs();
  } catch (e) { toast(e.message, 'err'); }
}

async function loadLogs() {
  try {
    const res = await api('/api/logs');
    document.getElementById('logBox').textContent = res.content || '(Chưa có nhật ký sự cố nào)';
  } catch (e) { toast(e.message, 'err'); }
}

async function clearLogs() {
  try {
    await api('/api/logs/clear', {});
    toast('Đã xóa sạch nhật ký.', 'ok');
    loadLogs();
  } catch (e) { toast(e.message, 'err'); }
}

async function shutdownUI() {
  try {
    await api('/api/shutdown', {});
    toast('Đã tắt máy chủ Web UI cục bộ (Khiên 24/7 và Hẹn giờ tự khóa vẫn hoạt động bình thường).', 'ok');
    setTimeout(() => window.close(), 800);
  } catch (e) { toast(e.message, 'err'); }
}

loadVaults();
loadTempStatus();
loadAgentStatus();
</script>
</body>
</html>
'@

# Script độc lập dùng cho Task Scheduler hẹn giờ tự động khóa lại sau Mở băng tạm 15 phút
$Global:AutoRelockBody = @'
$ErrorActionPreference = 'SilentlyContinue'
$BaseDir    = Join-Path $env:ProgramData 'AntiRansomwareShield'
$TempFile   = Join-Path $BaseDir 'temp_unfreeze.txt'
$VaultFile  = Join-Path $BaseDir 'vaults.txt'
$LogFile    = Join-Path $BaseDir 'incident.log'
$TaskName   = 'AntiRansomwareWebShield_AutoRelock'

if (-not (Test-Path $TempFile)) {
    & schtasks.exe /Delete /TN $TaskName /F 2>&1 | Out-Null
    exit
}

$lines = Get-Content -Path $TempFile -Encoding UTF8
if ($lines.Count -lt 2) {
    Remove-Item -LiteralPath $TempFile -Force
    & schtasks.exe /Delete /TN $TaskName /F 2>&1 | Out-Null
    exit
}

# Đọc danh sách vault hiện tại để đồng bộ lại trạng thái sau khi khóa
$vaultMap = @{}
if (Test-Path $VaultFile) {
    foreach ($vl in (Get-Content -Path $VaultFile -Encoding UTF8)) {
        if (-not $vl -or -not $vl.Trim()) { continue }
        $vp = $vl.Split('|')
        $vaultMap[$vp[0].Trim()] = $vp[1].Trim()
    }
}

$relocked = 0
for ($i = 1; $i -lt $lines.Count; $i++) {
    $ln = $lines[$i].Trim()
    if (-not $ln) { continue }
    $parts = $ln.Split('|')
    $folder = $parts[0].Trim().TrimEnd('\')
    $mode = 'FULL'
    if ($parts.Length -ge 2) { $mode = $parts[1].Trim().ToUpperInvariant() }

    if ($mode -eq 'FULL') {
        $prefix = ($folder + '\').ToLowerInvariant()
        $procs = Get-CimInstance Win32_Process -Filter 'ExecutablePath IS NOT NULL'
        foreach ($pr in $procs) {
            if ($pr.ProcessId -le 4 -or $pr.ProcessId -eq $PID) { continue }
            if (([string]$pr.ExecutablePath).ToLowerInvariant().StartsWith($prefix)) {
                & taskkill.exe /F /T /PID $pr.ProcessId 2>&1 | Out-Null
            }
        }
        Start-Sleep -Milliseconds 350
        & icacls.exe $folder /remove:d '*S-1-1-0' /Q 2>&1 | Out-Null
        & icacls.exe $folder /deny '*S-1-1-0:(OI)(CI)(F)' /Q 2>&1 | Out-Null
    } else {
        & icacls.exe $folder /remove:d '*S-1-1-0' /Q 2>&1 | Out-Null
        & icacls.exe $folder /deny '*S-1-1-0:(OI)(CI)(DE,DC,WD,AD,WEA,WA)' /Q 2>&1 | Out-Null
    }
    $vaultMap[$folder] = $mode
    $relocked++
}

$outVault = @()
foreach ($k in $vaultMap.Keys) { $outVault += ($k + '|' + $vaultMap[$k]) }
if ($outVault.Count -gt 0) { Set-Content -Path $VaultFile -Value $outVault -Encoding UTF8 }

Remove-Item -LiteralPath $TempFile -Force
& schtasks.exe /Delete /TN $TaskName /F 2>&1 | Out-Null
$ts = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
Add-Content -Path $LogFile -Value ("[" + $ts + "] [AUTO-RELOCK] Hết hạn Mở băng tạm thời -> Đã tự động đóng băng lại " + $relocked + " thư mục Kho Vault.") -Encoding UTF8
'@

# ==============================================================================
# 4. CÁC HÀM LÕI: LOG, CLEAN VAULT, TEMP UNFREEZE 15P, OPENXML VBA CLEANER
# ==============================================================================
function Write-ShieldLog {
    param([string]$Message)
    $ts = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    Add-Content -Path $Global:LogFile -Value ("[" + $ts + "] [WEB-UI] " + $Message) -Encoding UTF8
}

function Normalize-FolderPath {
    param([string]$Path)
    if (-not $Path) { return '' }
    $p = $Path.Trim().Trim('"').TrimEnd('\')
    if ($p.Length -eq 2 -and $p[1] -eq ':') { return ($p + '\') }
    return $p
}

function Test-DangerousFolderForFullLock {
    param([string]$FolderPath)
    $clean = $FolderPath.TrimEnd('\').ToLowerInvariant()
    if ($clean.Length -le 2) { return $true }
    $pf86 = ''
    if (${env:ProgramFiles(x86)}) { $pf86 = (${env:ProgramFiles(x86)}).TrimEnd('\').ToLowerInvariant() }
    $winRoot = $env:SystemRoot.TrimEnd('\').ToLowerInvariant()
    $pfRoot  = $env:ProgramFiles.TrimEnd('\').ToLowerInvariant()
    $protected = @(
        $winRoot,
        (Join-Path $env:SystemRoot 'System32').ToLowerInvariant(),
        $pfRoot,
        $pf86,
        (Join-Path $env:SystemDrive 'Users').ToLowerInvariant(),
        $env:USERPROFILE.TrimEnd('\').ToLowerInvariant(),
        $Global:BaseDir.TrimEnd('\').ToLowerInvariant(),
        [Environment]::GetFolderPath('DesktopDirectory').TrimEnd('\').ToLowerInvariant(),
        [Environment]::GetFolderPath('MyDocuments').TrimEnd('\').ToLowerInvariant(),
        (Join-Path $env:USERPROFILE 'Downloads').ToLowerInvariant(),
        [Environment]::GetFolderPath('MyPictures').TrimEnd('\').ToLowerInvariant(),
        [Environment]::GetFolderPath('MyVideos').TrimEnd('\').ToLowerInvariant()
    )
    foreach ($d in $protected) {
        if (-not $d) { continue }
        if ($clean -eq $d) { return $true }
        if (($d -eq $winRoot -or $d -eq $pfRoot -or ($pf86 -and $d -eq $pf86)) -and $clean.StartsWith($d + '\')) {
            return $true
        }
    }
    return $false
}

function Get-ActualFolderLockMode {
    param([string]$FolderPath)
    if (-not [ShieldPathHelper]::ExistsEvenIfDenied($FolderPath)) { return 'MISSING' }
    if ([ShieldPathHelper]::IsReadDenied($FolderPath)) { return 'FULL' }
    $probe = Join-Path $FolderPath ('.~ar_probe_' + $PID + '.tmp')
    try {
        [IO.File]::WriteAllText($probe, '')
        Remove-Item -LiteralPath $probe -Force -ErrorAction SilentlyContinue
        return 'OPEN'
    } catch {
        return 'RW'
    }
}

function Stop-ProcessesAndExplorerInFolder {
    param([string]$FolderPath)
    $clean = $FolderPath.TrimEnd('\')
    $prefix = ($clean + '\').ToLowerInvariant()
    $killed = 0

    try {
        $shell = New-Object -ComObject Shell.Application
        $wins = $shell.Windows()
        for ($i = $wins.Count - 1; $i -ge 0; $i--) {
            try {
                $w = $wins.Item($i)
                if ($w -and $w.Document -and $w.Document.Folder -and $w.Document.Folder.Self) {
                    $wp = ($w.Document.Folder.Self.Path.TrimEnd('\') + '\').ToLowerInvariant()
                    if ($wp.StartsWith($prefix)) { $w.Quit() }
                }
            } catch {}
        }
    } catch {}

    try {
        $procs = Get-CimInstance Win32_Process -Filter 'ExecutablePath IS NOT NULL' -ErrorAction SilentlyContinue
        foreach ($pr in $procs) {
            if ($pr.ProcessId -le 4 -or $pr.ProcessId -eq $PID) { continue }
            $exeLow = ([string]$pr.ExecutablePath).ToLowerInvariant()
            if ($exeLow.StartsWith($prefix)) {
                & taskkill.exe /F /T /PID $pr.ProcessId 2>&1 | Out-Null
                $killed++
            }
        }
    } catch {}

    if ($killed -gt 0) { Start-Sleep -Milliseconds 450 }
    return $killed
}

function Lock-VaultFolder {
    param([string]$FolderPath, [string]$Mode = 'FULL')
    $clean = Normalize-FolderPath $FolderPath
    if (-not [ShieldPathHelper]::ExistsEvenIfDenied($clean)) {
        throw ('Thư mục không tồn tại: ' + $clean)
    }
    $driveRoot = $clean.Substring(0, 3)
    $driveInfo = New-Object System.IO.DriveInfo($driveRoot)
    if ($driveInfo.DriveFormat -ne 'NTFS') {
        throw ('Phân vùng ' + $driveRoot + ' đang định dạng ' + $driveInfo.DriveFormat + '. Khóa Instant-NTFS chỉ hỗ trợ ổ NTFS!')
    }

    $useFull = ($Mode -eq 'FULL')
    if ($useFull -and (Test-DangerousFolderForFullLock $clean)) {
        $useFull = $false
        $Mode = 'RW'
    }

    $killed = 0
    if ($useFull) {
        $killed = Stop-ProcessesAndExplorerInFolder $clean
    }

    & icacls.exe $clean /remove:d '*S-1-1-0' /Q 2>&1 | Out-Null
    & icacls.exe $clean /remove:d 'Everyone' /Q 2>&1 | Out-Null

    if ($useFull) {
        & icacls.exe $clean /deny '*S-1-1-0:(OI)(CI)(F)' /Q 2>&1 | Out-Null
    } else {
        & icacls.exe $clean /deny '*S-1-1-0:(OI)(CI)(DE,DC,WD,AD,WEA,WA)' /Q 2>&1 | Out-Null
    }

    Save-VaultEntry -Path $clean -Mode $Mode
    Write-ShieldLog ('ĐÓNG BĂNG [' + $clean + '] | Chế độ: ' + $Mode + ' | Auto-Kill: ' + $killed + ' tiến trình.')
    return @{ killed = $killed; mode = $Mode }
}

function Unlock-VaultFolder {
    param([string]$FolderPath, [bool]$ForceRecursive = $false)
    $clean = Normalize-FolderPath $FolderPath
    if (-not [ShieldPathHelper]::ExistsEvenIfDenied($clean)) {
        throw ('Không tìm thấy thư mục: ' + $clean)
    }

    & icacls.exe $clean /remove:d '*S-1-1-0' /Q 2>&1 | Out-Null
    & icacls.exe $clean /remove:d 'Everyone' /Q 2>&1 | Out-Null

    if ($ForceRecursive -or ((Get-ActualFolderLockMode $clean) -ne 'OPEN')) {
        & icacls.exe $clean /remove:d '*S-1-1-0' /T /C /Q 2>&1 | Out-Null
        & icacls.exe $clean /remove:d 'Everyone' /T /C /Q 2>&1 | Out-Null
    }

    Save-VaultEntry -Path $clean -Mode 'OPEN'
    Write-ShieldLog ('XẢ BĂNG [' + $clean + '] (2 bước chuẩn).')
}

function Read-VaultEntries {
    $list = @()
    if (Test-Path $Global:VaultFile) {
        $lines = Get-Content -Path $Global:VaultFile -Encoding UTF8 -ErrorAction SilentlyContinue
        foreach ($line in $lines) {
            if (-not $line -or -not $line.Trim()) { continue }
            $parts = $line.Split('|')
            $p = Normalize-FolderPath $parts[0]
            if ($p) {
                $m = 'OPEN'
                if ($parts.Length -ge 2) { $m = $parts[1].Trim() }
                $list += [PSCustomObject]@{ path = $p; savedMode = $m }
            }
        }
    }
    return $list
}

function Write-VaultEntries {
    param($Entries)
    $lines = @()
    foreach ($e in $Entries) {
        $lines += ($e.path + '|' + $e.savedMode)
    }
    Set-Content -Path $Global:VaultFile -Value $lines -Encoding UTF8
}

function Save-VaultEntry {
    param([string]$Path, [string]$Mode)
    $entries = @(Read-VaultEntries)
    $found = $false
    foreach ($e in $entries) {
        if ($e.path.ToLowerInvariant() -eq $Path.ToLowerInvariant()) {
            $e.savedMode = $Mode
            $found = $true
            break
        }
    }
    if (-not $found) {
        $entries += [PSCustomObject]@{ path = $Path; savedMode = $Mode }
    }
    Write-VaultEntries $entries
}

function Remove-VaultEntry {
    param([string]$Path)
    $clean = Normalize-FolderPath $Path
    if ([ShieldPathHelper]::ExistsEvenIfDenied($clean)) {
        Unlock-VaultFolder -FolderPath $clean -ForceRecursive $true
    }
    $entries = @(Read-VaultEntries | Where-Object { $_.path.ToLowerInvariant() -ne $clean.ToLowerInvariant() })
    Write-VaultEntries $entries
    Write-ShieldLog ('GỠ KHỎI VAULT [' + $clean + '].')
}

# ==============================================================================
# 4B. MỞ BĂNG TẠM THỜI 15 PHÚT (BỀN VỮNG QUA TASK SCHEDULER & AGENT 24/7)
# ==============================================================================
function Start-TemporaryUnfreeze {
    param([int]$Minutes = 15)
    if ($Minutes -lt 1) { $Minutes = 15 }
    if ($Minutes -gt 240) { $Minutes = 240 }

    $lockedList = @()
    foreach ($e in (Read-VaultEntries)) {
        $actual = Get-ActualFolderLockMode $e.path
        if ($actual -eq 'FULL' -or $actual -eq 'RW') {
            $lockedList += [PSCustomObject]@{ path = $e.path; mode = $actual }
        }
    }

    if ($lockedList.Count -eq 0) {
        throw 'Hiện chưa có thư mục Kho Vault nào đang ở trạng thái đóng băng để mở tạm!'
    }

    # Ghi script AutoRelock.ps1 độc lập để Task Scheduler hoặc Agent 24/7 tự chạy khi hết giờ
    Set-Content -Path $Global:AutoRelockScript -Value $Global:AutoRelockBody -Encoding UTF8

    $expireUtc = [DateTime]::UtcNow.AddMinutes($Minutes)
    $expireLocal = (Get-Date).AddMinutes($Minutes)
    $tempLines = @($expireUtc.Ticks.ToString())
    foreach ($item in $lockedList) {
        $tempLines += ($item.path + '|' + $item.mode)
        Unlock-VaultFolder -FolderPath $item.path -ForceRecursive $false
    }
    Set-Content -Path $Global:TempUnfreezeFile -Value $tempLines -Encoding UTF8

    # Đăng ký tác vụ hẹn giờ 1 lần trên Windows Task Scheduler (kể cả tắt trình duyệt vẫn tự khóa!)
    try {
        & schtasks.exe /Delete /TN $Global:RelockTaskName /F 2>&1 | Out-Null
        $stTime = $expireLocal.ToString('HH:mm')
        $trCmd  = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $Global:AutoRelockScript + '"'
        & schtasks.exe /Create /TN $Global:RelockTaskName /TR $trCmd /SC ONCE /ST $stTime /RL HIGHEST /F 2>&1 | Out-Null
    } catch {}

    Write-ShieldLog ('MỞ BĂNG TẠM THỜI ' + $Minutes + ' phút cho ' + $lockedList.Count + ' thư mục (tự khóa lúc ' + $expireLocal.ToString('HH:mm:ss') + ').')
    return @{
        ok            = $true
        remainSeconds = ($Minutes * 60)
        folderCount   = $lockedList.Count
        message       = ('Đã mở băng tạm ' + $lockedList.Count + ' thư mục trong ' + $Minutes + ' phút (tự động khóa lại lúc ' + $expireLocal.ToString('HH:mm') + ').')
    }
}

function Invoke-TempRelockNow {
    if (-not (Test-Path $Global:TempUnfreezeFile)) {
        & schtasks.exe /Delete /TN $Global:RelockTaskName /F 2>&1 | Out-Null
        return @{ ok = $true; message = 'Không có phiên mở băng tạm thời nào đang chờ khóa lại.' }
    }

    $lines = Get-Content -Path $Global:TempUnfreezeFile -Encoding UTF8
    $cnt = 0
    $totKill = 0
    for ($i = 1; $i -lt $lines.Count; $i++) {
        $ln = $lines[$i].Trim()
        if (-not $ln) { continue }
        $parts = $ln.Split('|')
        $folder = $parts[0].Trim()
        $mode = 'FULL'
        if ($parts.Length -ge 2) { $mode = $parts[1].Trim() }
        if ([ShieldPathHelper]::ExistsEvenIfDenied($folder)) {
            $r = Lock-VaultFolder -FolderPath $folder -Mode $mode
            $cnt++
            $totKill += $r.killed
        }
    }

    Remove-Item -LiteralPath $Global:TempUnfreezeFile -Force -ErrorAction SilentlyContinue
    & schtasks.exe /Delete /TN $Global:RelockTaskName /F 2>&1 | Out-Null
    Write-ShieldLog ('Kết thúc mở băng tạm -> Đã khóa lại ' + $cnt + ' thư mục (Auto-Kill: ' + $totKill + ').')
    return @{ ok = $true; message = ('Đã đóng băng trở lại ' + $cnt + ' thư mục đúng chế độ cũ (Auto-Kill: ' + $totKill + ').') }
}

function Get-TempUnfreezeStatus {
    if (-not (Test-Path $Global:TempUnfreezeFile)) {
        return @{ ok = $true; active = $false; remainSeconds = 0; folderCount = 0; autoRelocked = $false }
    }
    $lines = Get-Content -Path $Global:TempUnfreezeFile -Encoding UTF8 -ErrorAction SilentlyContinue
    if (-not $lines -or $lines.Count -lt 2) {
        return @{ ok = $true; active = $false; remainSeconds = 0; folderCount = 0; autoRelocked = $false }
    }
    $expireTicks = [long]$lines[0].Trim()
    $nowTicks = [DateTime]::UtcNow.Ticks
    if ($nowTicks -ge $expireTicks) {
        Invoke-TempRelockNow | Out-Null
        return @{ ok = $true; active = $false; remainSeconds = 0; folderCount = 0; autoRelocked = $true }
    }
    $remainSec = [int][Math]::Ceiling(($expireTicks - $nowTicks) / 10000000.0)
    return @{ ok = $true; active = $true; remainSeconds = $remainSec; folderCount = ($lines.Count - 1); autoRelocked = $false }
}

# ==============================================================================
# 4C. LÕI DỌN SẠCH MACRO VBA CHUẨN OPENXML (.NET ZIP/XML — KHÔNG CẦN MỞ OFFICE)
# ==============================================================================
function Test-OpenXmlHasVba {
    param([string]$FilePath)
    try {
        $zip = [System.IO.Compression.ZipFile]::OpenRead($FilePath)
        try {
            foreach ($entry in $zip.Entries) {
                $low = $entry.FullName.ToLowerInvariant()
                if ($low -match 'vbaproject.*\.bin$' -or $low -match 'vbadata\.xml$') {
                    return $true
                }
            }
            return $false
        } finally {
            $zip.Dispose()
        }
    } catch {
        return $false
    }
}

function Get-CleanOfficeExtension {
    param([string]$Ext)
    $low = $Ext.ToLowerInvariant()
    if ($low -eq '.docm') { return '.docx' }
    if ($low -eq '.xlsm') { return '.xlsx' }
    if ($low -eq '.pptm') { return '.pptx' }
    return $low
}

function Scan-MacroOfficeFiles {
    param([string]$TargetPath, [bool]$Recurse = $true)
    $cleanTarget = $TargetPath.Trim().Trim('"')
    if (-not (Test-Path -LiteralPath $cleanTarget)) {
        throw ('Đường dẫn không tồn tại: ' + $cleanTarget)
    }

    $exts = @('.docm', '.xlsm', '.pptm')
    $foundFiles = @()
    $item = Get-Item -LiteralPath $cleanTarget
    if (-not $item.PSIsContainer) {
        if ($exts -contains $item.Extension.ToLowerInvariant()) {
            $foundFiles += $item
        } else {
            throw 'Tệp đã chọn không phải định dạng chứa Macro (.docm, .xlsm, .pptm)!'
        }
    } else {
        $all = Get-ChildItem -LiteralPath $cleanTarget -File -Recurse:$Recurse -ErrorAction SilentlyContinue
        foreach ($f in $all) {
            if ($f.FullName -match '\\_Macro_Quarantine\\') { continue }
            if ($f.Name.StartsWith('~$')) { continue }
            if ($exts -contains $f.Extension.ToLowerInvariant()) {
                $foundFiles += $f
            }
        }
    }

    $results = @()
    foreach ($f in $foundFiles) {
        $results += @{
            path     = $f.FullName
            sizeKB   = [Math]::Round($f.Length / 1KB, 1)
            hasVba   = (Test-OpenXmlHasVba $f.FullName)
            cleanExt = (Get-CleanOfficeExtension $f.Extension)
        }
    }
    return $results
}

function Strip-MacroFromOfficeFile {
    param([string]$SourceFile, [bool]$QuarantineOriginal = $true, [bool]$InPlaceTemplate = $false)
    if (-not (Test-Path -LiteralPath $SourceFile)) {
        throw ('Không tìm thấy tệp: ' + $SourceFile)
    }

    $fi = Get-Item -LiteralPath $SourceFile
    $dir = $fi.DirectoryName
    $baseName = [IO.Path]::GetFileNameWithoutExtension($fi.Name)
    $cleanExt = Get-CleanOfficeExtension $fi.Extension
    if ($InPlaceTemplate) { $cleanExt = $fi.Extension }

    $destFile = Join-Path $dir ($baseName + $cleanExt)
    if (-not $InPlaceTemplate -and (Test-Path -LiteralPath $destFile)) {
        $destFile = Join-Path $dir ($baseName + '_Clean_' + (Get-Date).ToString('yyyyMMdd_HHmmss') + $cleanExt)
    }

    $tempWork = Join-Path $env:TEMP ('ar_clean_' + [Guid]::NewGuid().ToString('N') + $cleanExt)
    Copy-Item -LiteralPath $SourceFile -Destination $tempWork -Force

    $zip = [System.IO.Compression.ZipFile]::Open($tempWork, [System.IO.Compression.ZipArchiveMode]::Update)
    try {
        # 1. Xóa toàn bộ thành phần nhị phân & XML của VBA
        $toDelete = @()
        foreach ($entry in $zip.Entries) {
            $low = $entry.FullName.ToLowerInvariant()
            if ($low -match 'vbaproject.*\.bin$' -or $low -match 'vbadata\.xml$' -or $low -match 'vbaprojectsignature\.bin$' -or $low -match '_rels/vbaproject\.bin\.rels$') {
                $toDelete += $entry
            }
        }
        foreach ($del in $toDelete) { $del.Delete() }

        # 2. Cập nhật [Content_Types].xml
        $ctEntry = $zip.GetEntry('[Content_Types].xml')
        if ($ctEntry) {
            $sr = New-Object System.IO.StreamReader($ctEntry.Open(), [System.Text.Encoding]::UTF8)
            $xmlText = $sr.ReadToEnd()
            $sr.Close()

            [xml]$doc = $xmlText
            $nsMgr = New-Object System.Xml.XmlNamespaceManager($doc.NameTable)
            $nsMgr.AddNamespace('ct', 'http://schemas.openxmlformats.org/package/2006/content-types')

            $overrides = $doc.SelectNodes('//ct:Override', $nsMgr)
            foreach ($node in @($overrides)) {
                $pn = $node.GetAttribute('PartName').ToLowerInvariant()
                $ct = $node.GetAttribute('ContentType')
                if ($pn -match 'vbaproject' -or $pn -match 'vbadata') {
                    [void]$node.ParentNode.RemoveChild($node)
                } elseif (-not $InPlaceTemplate) {
                    if ($ct -eq 'application/vnd.ms-word.document.macroEnabled.main+xml') {
                        $node.SetAttribute('ContentType', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml')
                    } elseif ($ct -eq 'application/vnd.ms-excel.sheet.macroEnabled.main+xml') {
                        $node.SetAttribute('ContentType', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml')
                    } elseif ($ct -eq 'application/vnd.ms-powerpoint.presentation.macroEnabled.main+xml') {
                        $node.SetAttribute('ContentType', 'application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml')
                    }
                }
            }

            $defaults = $doc.SelectNodes('//ct:Default', $nsMgr)
            foreach ($dn in @($defaults)) {
                if ($dn.GetAttribute('Extension').ToLowerInvariant() -eq 'bin' -and $dn.GetAttribute('ContentType') -match 'vbaProject') {
                    [void]$dn.ParentNode.RemoveChild($dn)
                }
            }

            $ctEntry.Delete()
            $newCt = $zip.CreateEntry('[Content_Types].xml', [System.IO.Compression.CompressionLevel]::Optimal)
            $sw = New-Object System.IO.StreamWriter($newCt.Open(), (New-Object System.Text.UTF8Encoding($false)))
            $doc.Save($sw)
            $sw.Close()
        }

        # 3. Xóa các Relationship trỏ tới vbaProject trong mọi tệp .rels chính
        $relsCandidates = @('word/_rels/document.xml.rels', 'xl/_rels/workbook.xml.rels', 'ppt/_rels/presentation.xml.rels')
        foreach ($relPath in $relsCandidates) {
            $relEntry = $zip.GetEntry($relPath)
            if (-not $relEntry) { continue }
            $sr = New-Object System.IO.StreamReader($relEntry.Open(), [System.Text.Encoding]::UTF8)
            $rText = $sr.ReadToEnd()
            $sr.Close()

            [xml]$rdoc = $rText
            $rNs = New-Object System.Xml.XmlNamespaceManager($rdoc.NameTable)
            $rNs.AddNamespace('r', 'http://schemas.openxmlformats.org/package/2006/relationships')
            $changed = $false
            foreach ($rn in @($rdoc.SelectNodes('//r:Relationship', $rNs))) {
                $t = $rn.GetAttribute('Type').ToLowerInvariant()
                $tg = $rn.GetAttribute('Target').ToLowerInvariant()
                if ($t -match 'vbaproject' -or $tg -match 'vbaproject') {
                    [void]$rn.ParentNode.RemoveChild($rn)
                    $changed = $true
                }
            }
            if ($changed) {
                $relEntry.Delete()
                $newRel = $zip.CreateEntry($relPath, [System.IO.Compression.CompressionLevel]::Optimal)
                $sw = New-Object System.IO.StreamWriter($newRel.Open(), (New-Object System.Text.UTF8Encoding($false)))
                $rdoc.Save($sw)
                $sw.Close()
            }
        }
    } finally {
        $zip.Dispose()
    }

    if ($InPlaceTemplate) {
        $bak = $SourceFile + '.bak_' + (Get-Date).ToString('yyyyMMdd_HHmmss')
        Copy-Item -LiteralPath $SourceFile -Destination $bak -Force
        Move-Item -LiteralPath $tempWork -Destination $SourceFile -Force
        Write-ShieldLog ('Đã sao lưu & dọn sạch Macro VBA trong mẫu: ' + $SourceFile)
        return $SourceFile
    } else {
        Move-Item -LiteralPath $tempWork -Destination $destFile -Force
        if ($QuarantineOriginal) {
            $qDir = Join-Path $dir '_Macro_Quarantine'
            if (-not (Test-Path -LiteralPath $qDir)) { New-Item -ItemType Directory -Path $qDir -Force | Out-Null }
            $qDest = Join-Path $qDir ($fi.Name + '.quarantined')
            if (Test-Path -LiteralPath $qDest) {
                $qDest = Join-Path $qDir ($baseName + '_' + (Get-Date).ToString('HHmmss') + $fi.Extension + '.quarantined')
            }
            Move-Item -LiteralPath $SourceFile -Destination $qDest -Force
        }
        Write-ShieldLog ('Dọn Macro VBA sạch: ' + $SourceFile + ' -> ' + $destFile)
        return $destFile
    }
}

# ==============================================================================
# 4D. C# AGENT 24/7, HARDENING, RESCUE & FILE/FOLDER PICKERS
# ==============================================================================
function Find-CscCompiler {
    $candidates = @(
        (Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'),
        (Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe')
    )
    foreach ($c in $candidates) {
        if (Test-Path $c) { return $c }
    }
    return ''
}

function Get-AgentStatus {
    $proc = Get-Process -Name 'ShieldGuard247' -ErrorAction SilentlyContinue | Select-Object -First 1
    $running = ($null -ne $proc)
    $pidVal = 0
    $ramMB = 0
    if ($running) {
        $pidVal = $proc.Id
        $ramMB = [Math]::Round($proc.WorkingSet64 / 1MB, 1)
    }
    $taskExists = $false
    try {
        & schtasks.exe /Query /TN $Global:TaskName 2>&1 | Out-Null
        if ($LASTEXITCODE -eq 0) { $taskExists = $true }
    } catch {}

    return @{
        ok        = $true
        running   = $running
        pid       = $pidVal
        ramMB     = $ramMB
        installed = (Test-Path $Global:AgentExe)
        exePath   = $Global:AgentExe
        cscPath   = (Find-CscCompiler)
        autoStart = $taskExists
    }
}

function Invoke-AgentAction {
    param([string]$Action)
    if ($Action -eq 'install_start') {
        $csc = Find-CscCompiler
        if (-not $csc) { throw 'Không tìm thấy trình biên dịch csc.exe (.NET Framework 4.x) trên Windows!' }

        Get-Process -Name 'ShieldGuard247' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 300

        Set-Content -Path $Global:AgentCs -Value $Global:CSharpAgentSource -Encoding UTF8
        $compileArgs = @(
            '/nologo', '/target:winexe', '/optimize+', '/platform:anycpu',
            '/r:System.dll', '/r:System.Windows.Forms.dll', '/r:System.Drawing.dll',
            ('/out:' + $Global:AgentExe),
            $Global:AgentCs
        )
        $out = & $csc @compileArgs 2>&1
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path $Global:AgentExe)) {
            throw ('Biên dịch C# thất bại: ' + ($out -join ' '))
        }

        Start-Process -FilePath $Global:AgentExe -WorkingDirectory $Global:BaseDir
        Start-Sleep -Milliseconds 500
        Write-ShieldLog 'Đã tự biên dịch bằng csc.exe và khởi chạy Khiên 24/7 v8.1 thành công.'
        return 'Đã biên dịch sạch bằng csc.exe và bật Khiên 24/7 dưới Khay Hệ Thống!'
    }
    elseif ($Action -eq 'stop') {
        Get-Process -Name 'ShieldGuard247' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        Write-ShieldLog 'Đã tắt tiến trình Khiên 24/7.'
        return 'Đã tắt Khiên 24/7 tạm thời.'
    }
    elseif ($Action -eq 'toggle_autostart') {
        $st = Get-AgentStatus
        if ($st.autoStart) {
            & schtasks.exe /Delete /TN $Global:TaskName /F 2>&1 | Out-Null
            Write-ShieldLog 'Đã gỡ tự khởi động Khiên 24/7 khỏi Task Scheduler.'
            return 'Đã TẮT tự khởi động Khiên 24/7 cùng Windows.'
        } else {
            if (-not (Test-Path $Global:AgentExe)) { throw 'Hãy bấm "Biên Dịch & Bật Khiên 24/7" trước khi bật tự khởi động!' }
            & schtasks.exe /Create /TN $Global:TaskName /TR ('"' + $Global:AgentExe + '"') /SC ONLOGON /RL HIGHEST /F 2>&1 | Out-Null
            Write-ShieldLog 'Đã bật tự khởi động Khiên 24/7 qua Task Scheduler (không hỏi UAC).'
            return 'Đã BẬT tự khởi động Khiên 24/7 cùng Windows (Quyền Admin, không hỏi UAC).'
        }
    }
    elseif ($Action -eq 'uninstall') {
        Get-Process -Name 'ShieldGuard247' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        & schtasks.exe /Delete /TN $Global:TaskName /F 2>&1 | Out-Null
        Start-Sleep -Milliseconds 300
        Remove-Item -LiteralPath $Global:AgentExe -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $Global:AgentCs -Force -ErrorAction SilentlyContinue
        Write-ShieldLog 'Đã gỡ sạch Khiên 24/7 khỏi hệ thống.'
        return 'Đã dừng và gỡ sạch file Khiên 24/7 + Task Scheduler.'
    }
    throw ('Hành động không hợp lệ: ' + $Action)
}

function Get-HardeningStatus {
    $smbOn = $false
    try {
        $rule = & netsh.exe advfirewall firewall show rule name=$Global:FwSmbRule 2>&1
        if ($LASTEXITCODE -eq 0 -and ($rule -join "`n") -match $Global:FwSmbRule) { $smbOn = $true }
    } catch {}

    $cfaOn = $false
    try {
        $mp = Get-MpPreference -ErrorAction SilentlyContinue
        if ($mp -and $mp.EnableControlledFolderAccess -eq 1) { $cfaOn = $true }
    } catch {}

    $usbOn = $false
    try {
        $val = Get-ItemPropertyValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\StorageDevicePolicies' -Name 'WriteProtect' -ErrorAction SilentlyContinue
        if ($val -eq 1) { $usbOn = $true }
    } catch {}

    $vbaOn = $false
    try {
        $vbaVal = Get-ItemPropertyValue -Path 'HKCU:\Software\Microsoft\Office\16.0\Word\Security' -Name 'BlockContentExecutionFromInternet' -ErrorAction SilentlyContinue
        if ($vbaVal -eq 1) { $vbaOn = $true }
    } catch {}

    return @{ ok = $true; smb = $smbOn; cfa = $cfaOn; usb = $usbOn; vba = $vbaOn }
}

function Set-HardeningFeature {
    param([string]$Feature, [bool]$Enable)
    if ($Feature -eq 'smb') {
        & netsh.exe advfirewall firewall delete rule name=$Global:FwSmbRule 2>&1 | Out-Null
        if ($Enable) {
            & netsh.exe advfirewall firewall add rule name=$Global:FwSmbRule dir=in action=block protocol=TCP localport=445,139 profile=any 2>&1 | Out-Null
            Write-ShieldLog 'Đã BẬT khóa cổng SMB 445/139 trên Windows Firewall.'
            return 'Đã khóa cổng SMB 445 & 139 thành công!'
        }
        Write-ShieldLog 'Đã TẮT quy tắc khóa cổng SMB 445/139.'
        return 'Đã mở lại cổng SMB 445 & 139.'
    }
    elseif ($Feature -eq 'cfa') {
        if ($Enable) {
            Set-MpPreference -EnableControlledFolderAccess Enabled -PUAProtection Enabled -ErrorAction SilentlyContinue
            Write-ShieldLog 'Đã BẬT Windows Defender Controlled Folder Access & PUA Protection.'
            return 'Đã bật Controlled Folder Access (Windows Security)!'
        } else {
            Set-MpPreference -EnableControlledFolderAccess Disabled -ErrorAction SilentlyContinue
            Write-ShieldLog 'Đã TẮT Controlled Folder Access.'
            return 'Đã tắt Controlled Folder Access.'
        }
    }
    elseif ($Feature -eq 'usb') {
        $regPath = 'HKLM:\SYSTEM\CurrentControlSet\Control\StorageDevicePolicies'
        if (-not (Test-Path $regPath)) { New-Item -Path $regPath -Force | Out-Null }
        $val = 0
        if ($Enable) { $val = 1 }
        Set-ItemProperty -Path $regPath -Name 'WriteProtect' -Value $val -Type DWord
        Write-ShieldLog ('StorageDevicePolicies WriteProtect = ' + $val)
        if ($Enable) { return 'Đã BẬT chặn ghi USB (WriteProtect = 1)!' }
        return 'Đã TẮT chặn ghi USB (WriteProtect = 0).'
    }
    elseif ($Feature -eq 'vba') {
        $apps = @('Word', 'Excel', 'PowerPoint')
        $val = 0
        if ($Enable) { $val = 1 }
        foreach ($app in $apps) {
            $p = 'HKCU:\Software\Microsoft\Office\16.0\' + $app + '\Security'
            if (-not (Test-Path $p)) { New-Item -Path $p -Force | Out-Null }
            Set-ItemProperty -Path $p -Name 'BlockContentExecutionFromInternet' -Value $val -Type DWord
        }
        Write-ShieldLog ('Office BlockContentExecutionFromInternet = ' + $val)
        if ($Enable) { return 'Đã BẬT chặn Macro VBA từ Internet cho Word/Excel/PowerPoint!' }
        return 'Đã TẮT chặn Macro VBA từ Internet.'
    }
    throw ('Tính năng không hỗ trợ: ' + $Feature)
}

function Invoke-SystemRescueAll {
    Remove-Item -LiteralPath $Global:TempUnfreezeFile -Force -ErrorAction SilentlyContinue
    & schtasks.exe /Delete /TN $Global:RelockTaskName /F 2>&1 | Out-Null

    foreach ($e in (Read-VaultEntries)) {
        if ([ShieldPathHelper]::ExistsEvenIfDenied($e.path)) {
            Unlock-VaultFolder -FolderPath $e.path -ForceRecursive $true
        }
    }
    $userDirs = @(
        [Environment]::GetFolderPath('DesktopDirectory'),
        [Environment]::GetFolderPath('MyDocuments'),
        (Join-Path $env:USERPROFILE 'Downloads'),
        [Environment]::GetFolderPath('MyPictures'),
        [Environment]::GetFolderPath('MyVideos')
    )
    foreach ($d in $userDirs) {
        if ($d -and (Test-Path $d)) {
            & icacls.exe $d /remove:d '*S-1-1-0' /Q 2>&1 | Out-Null
            & icacls.exe $d /remove:d 'Everyone' /Q 2>&1 | Out-Null
        }
    }
    Set-HardeningFeature -Feature 'usb' -Enable $false | Out-Null
    & netsh.exe advfirewall set allprofiles firewallpolicy blockinbound,allowoutbound 2>&1 | Out-Null
    try {
        Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Disabled' } | Enable-NetAdapter -Confirm:$false -ErrorAction SilentlyContinue
    } catch {}
    Write-ShieldLog 'Đã thực thi CỨU HỘ TOÀN HỆ THỐNG thành công.'
}

function Show-FolderPickerSTA {
    $script:PickedFolder = ''
    $t = New-Object System.Threading.Thread([System.Threading.ThreadStart]{
        $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
        $dlg.Description = 'Chọn thư mục'
        $dlg.ShowNewFolderButton = $false
        $owner = New-Object System.Windows.Forms.Form
        $owner.TopMost = $true
        $owner.StartPosition = 'CenterScreen'
        if ($dlg.ShowDialog($owner) -eq [System.Windows.Forms.DialogResult]::OK) {
            $script:PickedFolder = $dlg.SelectedPath
        }
        $owner.Dispose()
        $dlg.Dispose()
    })
    $t.SetApartmentState([System.Threading.ApartmentState]::STA)
    $t.Start()
    $t.Join()
    return $script:PickedFolder
}

function Show-FilePickerSTA {
    $script:PickedFile = ''
    $t = New-Object System.Threading.Thread([System.Threading.ThreadStart]{
        $dlg = New-Object System.Windows.Forms.OpenFileDialog
        $dlg.Title = 'Chọn tệp Office chứa Macro (.docm, .xlsm, .pptm)'
        $dlg.Filter = 'Office Macro Files (*.docm;*.xlsm;*.pptm)|*.docm;*.xlsm;*.pptm|All Files (*.*)|*.*'
        $owner = New-Object System.Windows.Forms.Form
        $owner.TopMost = $true
        $owner.StartPosition = 'CenterScreen'
        if ($dlg.ShowDialog($owner) -eq [System.Windows.Forms.DialogResult]::OK) {
            $script:PickedFile = $dlg.FileName
        }
        $owner.Dispose()
        $dlg.Dispose()
    })
    $t.SetApartmentState([System.Threading.ApartmentState]::STA)
    $t.Start()
    $t.Join()
    return $script:PickedFile
}

# ==============================================================================
# 5. KHỞI CHẠY MÁY CHỦ HTTP CỤC BỘ (127.0.0.1 + PORT NGẪU NHIÊN + ANTI-CSRF TOKEN)
# ==============================================================================
$tcp = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
$tcp.Start()
$port = $tcp.LocalEndpoint.Port
$tcp.Stop()

$rngBytes = New-Object byte[] 16
[System.Security.Cryptography.RNGCryptoServiceProvider]::Create().GetBytes($rngBytes)
$SessionToken = ([BitConverter]::ToString($rngBytes)).Replace('-', '').ToLowerInvariant()

$prefix   = 'http://127.0.0.1:' + $port + '/'
$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add($prefix)
$listener.Start()

Write-Host '================================================================' -ForegroundColor Cyan
Write-Host '  ANTI-RANSOMWARE WEBSHIELD v8.1 (1-CLICK LOCALHOST ENGINE)' -ForegroundColor Cyan
Write-Host '================================================================' -ForegroundColor Cyan
Write-Host ('  Web Dashboard : ' + $prefix) -ForegroundColor Green
Write-Host '  Tính năng     : Clean Vault + Mở tạm 15p + Dọn VBA + Khiên C# 24/7' -ForegroundColor Gray
Write-Host '  Đóng Web UI bằng nút trên giao diện hoặc nhấn Ctrl+C.' -ForegroundColor Gray
Write-Host ''

Start-Process $prefix

function Send-Json {
    param($Response, $Obj, [int]$StatusCode = 200)
    $Response.StatusCode = $StatusCode
    $Response.ContentType = 'application/json; charset=utf-8'
    $json = $Obj | ConvertTo-Json -Depth 6 -Compress
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
    $Response.ContentLength64 = $bytes.Length
    $Response.OutputStream.Write($bytes, 0, $bytes.Length)
    $Response.Close()
}

$running = $true
try {
    while ($running -and $listener.IsListening) {
        $ctx = $listener.GetContext()
        $req = $ctx.Request
        $res = $ctx.Response
        $urlPath = $req.Url.AbsolutePath

        try {
            $hostHdr = $req.UserHostName
            if ($hostHdr -and ($hostHdr -notmatch '^(127\.0\.0\.1|localhost)(:\d+)?$')) {
                Send-Json $res @{ ok = $false; error = 'Forbidden Host' } 403
                continue
            }

            if ($req.HttpMethod -eq 'GET' -and $urlPath -eq '/') {
                $html = $Global:WebUiHtml.Replace('__SHIELD_TOKEN__', $SessionToken)
                $bytes = [System.Text.Encoding]::UTF8.GetBytes($html)
                $res.StatusCode = 200
                $res.ContentType = 'text/html; charset=utf-8'
                $res.ContentLength64 = $bytes.Length
                $res.OutputStream.Write($bytes, 0, $bytes.Length)
                $res.Close()
                continue
            }

            if ($req.Headers['X-Shield-Token'] -ne $SessionToken) {
                Send-Json $res @{ ok = $false; error = 'Invalid Session Token' } 403
                continue
            }

            $bodyObj = $null
            if ($req.HttpMethod -eq 'POST' -and $req.HasEntityBody) {
                $reader = New-Object System.IO.StreamReader($req.InputStream, [System.Text.Encoding]::UTF8)
                $rawBody = $reader.ReadToEnd()
                $reader.Close()
                if ($rawBody) { $bodyObj = $rawBody | ConvertFrom-Json }
            }

            switch ($urlPath) {
                '/api/browse-folder' {
                    $picked = Show-FolderPickerSTA
                    Send-Json $res @{ ok = $true; path = $picked }
                }
                '/api/browse-file' {
                    $picked = Show-FilePickerSTA
                    Send-Json $res @{ ok = $true; path = $picked }
                }
                '/api/vault/list' {
                    $items = @()
                    foreach ($e in (Read-VaultEntries)) {
                        $items += @{
                            path     = $e.path
                            lockMode = (Get-ActualFolderLockMode $e.path)
                        }
                    }
                    Send-Json $res @{ ok = $true; items = $items }
                }
                '/api/vault/add' {
                    $r = Lock-VaultFolder -FolderPath $bodyObj.path -Mode $bodyObj.mode
                    Send-Json $res @{ ok = $true; message = ('Đã thêm & khóa [' + $r.mode + '] | Tự Kill: ' + $r.killed + ' tiến trình.') }
                }
                '/api/vault/lock' {
                    $r = Lock-VaultFolder -FolderPath $bodyObj.path -Mode $bodyObj.mode
                    Send-Json $res @{ ok = $true; message = ('Đã khóa [' + $r.mode + '] | Tự Kill: ' + $r.killed + ' tiến trình.') }
                }
                '/api/vault/unlock' {
                    Unlock-VaultFolder -FolderPath $bodyObj.path -ForceRecursive $false
                    Send-Json $res @{ ok = $true; message = 'Đã mở khóa thư mục thành công!' }
                }
                '/api/vault/remove' {
                    Remove-VaultEntry -Path $bodyObj.path
                    Send-Json $res @{ ok = $true; message = 'Đã mở khóa và gỡ thư mục khỏi Kho Vault!' }
                }
                '/api/vault/lock-all' {
                    $cnt = 0; $totKill = 0
                    foreach ($e in (Read-VaultEntries)) {
                        $r = Lock-VaultFolder -FolderPath $e.path -Mode $bodyObj.mode
                        $cnt++; $totKill += $r.killed
                    }
                    Send-Json $res @{ ok = $true; message = ('Đã đóng băng ' + $cnt + ' thư mục | Tự Kill: ' + $totKill + ' tiến trình.') }
                }
                '/api/vault/unlock-all' {
                    $cnt = 0
                    foreach ($e in (Read-VaultEntries)) {
                        Unlock-VaultFolder -FolderPath $e.path -ForceRecursive $false
                        $cnt++
                    }
                    Send-Json $res @{ ok = $true; message = ('Đã xả băng toàn bộ ' + $cnt + ' thư mục!') }
                }
                '/api/temp/status' {
                    Send-Json $res (Get-TempUnfreezeStatus)
                }
                '/api/temp/start' {
                    $mins = 15
                    if ($bodyObj -and $bodyObj.minutes) { $mins = [int]$bodyObj.minutes }
                    Send-Json $res (Start-TemporaryUnfreeze -Minutes $mins)
                }
                '/api/temp/relock' {
                    Send-Json $res (Invoke-TempRelockNow)
                }
                '/api/macro/scan' {
                    $rec = $true
                    if ($bodyObj -and $null -ne $bodyObj.recurse) { $rec = [bool]$bodyObj.recurse }
                    $found = Scan-MacroOfficeFiles -TargetPath $bodyObj.target -Recurse $rec
                    Send-Json $res @{ ok = $true; items = @($found) }
                }
                '/api/macro/clean' {
                    $q = $true
                    if ($bodyObj -and $null -ne $bodyObj.quarantine) { $q = [bool]$bodyObj.quarantine }
                    $okCnt = 0
                    foreach ($f in @($bodyObj.files)) {
                        Strip-MacroFromOfficeFile -SourceFile $f -QuarantineOriginal $q -InPlaceTemplate $false | Out-Null
                        $okCnt++
                    }
                    Send-Json $res @{ ok = $true; message = ('Đã dọn sạch Macro VBA thành công cho ' + $okCnt + ' tệp Office!') }
                }
                '/api/macro/check-normal' {
                    $np = Join-Path $env:APPDATA 'Microsoft\Templates\Normal.dotm'
                    if (-not (Test-Path -LiteralPath $np)) {
                        Send-Json $res @{ ok = $true; exists = $false; hasVba = $false; path = $np }
                    } else {
                        Send-Json $res @{ ok = $true; exists = $true; hasVba = (Test-OpenXmlHasVba $np); path = $np }
                    }
                }
                '/api/macro/clean-normal' {
                    $np = Join-Path $env:APPDATA 'Microsoft\Templates\Normal.dotm'
                    if (Get-Process -Name 'WINWORD' -ErrorAction SilentlyContinue) {
                        throw 'Vui lòng đóng Microsoft Word trước khi dọn sạch Normal.dotm!'
                    }
                    Strip-MacroFromOfficeFile -SourceFile $np -QuarantineOriginal $false -InPlaceTemplate $true | Out-Null
                    Send-Json $res @{ ok = $true; message = 'Đã sao lưu và dọn sạch vbaProject.bin trong Normal.dotm!' }
                }
                '/api/agent/status' {
                    Send-Json $res (Get-AgentStatus)
                }
                '/api/agent/action' {
                    $msg = Invoke-AgentAction -Action $bodyObj.action
                    Send-Json $res @{ ok = $true; message = $msg }
                }
                '/api/harden/status' {
                    Send-Json $res (Get-HardeningStatus)
                }
                '/api/harden/toggle' {
                    $msg = Set-HardeningFeature -Feature $bodyObj.feature -Enable ([bool]$bodyObj.enable)
                    Send-Json $res @{ ok = $true; message = $msg }
                }
                '/api/rescue/path' {
                    Unlock-VaultFolder -FolderPath $bodyObj.path -ForceRecursive $true
                    Send-Json $res @{ ok = $true; message = ('Đã xả băng 2 bước chuẩn cho: ' + $bodyObj.path) }
                }
                '/api/rescue/all' {
                    Invoke-SystemRescueAll
                    Send-Json $res @{ ok = $true; message = 'Đã xả băng toàn hệ thống, gỡ WriteProtect và mở lại Tường lửa/Mạng!' }
                }
                '/api/logs' {
                    $txt = ''
                    if (Test-Path $Global:LogFile) { $txt = Get-Content -Path $Global:LogFile -Raw -Encoding UTF8 }
                    Send-Json $res @{ ok = $true; content = $txt }
                }
                '/api/logs/clear' {
                    if (Test-Path $Global:LogFile) { Set-Content -Path $Global:LogFile -Value '' -Encoding UTF8 }
                    Send-Json $res @{ ok = $true }
                }
                '/api/shutdown' {
                    Send-Json $res @{ ok = $true }
                    $running = $false
                }
                default {
                    Send-Json $res @{ ok = $false; error = 'Not Found' } 404
                }
            }
        } catch {
            try { Send-Json $res @{ ok = $false; error = $_.Exception.Message } 500 } catch {}
        }
    }
} finally {
    if ($listener.IsListening) { $listener.Stop() }
    $listener.Close()
}
