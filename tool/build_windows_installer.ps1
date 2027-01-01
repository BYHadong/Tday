<#
.SYNOPSIS
  Builds a self-contained, per-user Windows installer EXE (Tday-windows-setup-vX.Y.Z.exe)
  using the built-in .NET Framework 64-bit C# compiler (csc.exe) with zero external dependencies.

.DESCRIPTION
  Produces:
    1. unins000.exe (embedded inside the payload) supporting interactive Korean UI and /S silent mode.
    2. Tday-windows-setup-<Tag>.exe embedding the zipped Release directory + unins000.exe,
       with automatic previous-version detection & clean file removal (preserving %APPDATA%\Tday),
       DPI-aware Korean WinForms UI, Start Menu/Desktop shortcuts, optional (default ON)
       Windows startup (--minimized tray mode) registration, and HKCU Uninstall entry.
#>
param(
  [Parameter(Mandatory = $true)][string]$ReleaseDir,
  [Parameter(Mandatory = $true)][string]$OutputExe,
  [string]$Version = '0.2.7',
  [string]$IconPath = 'windows/runner/resources/app_icon.ico'
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$resolvedRelease = (Resolve-Path $ReleaseDir).Path
$resolvedIcon = if ([IO.Path]::IsPathRooted($IconPath)) { $IconPath } else { Join-Path $repoRoot $IconPath }
$resolvedOutput = if ([IO.Path]::IsPathRooted($OutputExe)) { $OutputExe } else { Join-Path $repoRoot $OutputExe }

$csc = 'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path $csc)) {
  throw "64-bit .NET Framework csc.exe not found at $csc"
}
if (-not (Test-Path (Join-Path $resolvedRelease 'tday.exe'))) {
  throw "tday.exe not found in $resolvedRelease"
}
if (-not (Test-Path $resolvedIcon)) {
  throw "App icon not found at $resolvedIcon"
}

$verParts = ($Version.TrimStart('v') -split '\.') | Where-Object { $_ -match '^\d+$' }
while ($verParts.Count -lt 4) { $verParts += '0' }
$assemblyVersion = ($verParts[0..3]) -join '.'

$outParent = Split-Path -Parent $resolvedOutput
if ($outParent -and -not (Test-Path $outParent)) {
  New-Item -ItemType Directory -Force -Path $outParent | Out-Null
}

$workDir = Join-Path ([IO.Path]::GetTempPath()) ("tday_installer_build_" + [Guid]::NewGuid().ToString('N'))
$stageDir = Join-Path $workDir 'stage'
New-Item -ItemType Directory -Force -Path $stageDir | Out-Null

try {
  Write-Host "[Installer] Staging release files from $resolvedRelease..." -ForegroundColor Cyan
  Copy-Item -Path (Join-Path $resolvedRelease '*') -Destination $stageDir -Recurse -Force

  $manifestPath = Join-Path $workDir 'app.manifest'
  $manifestXml = @'
<?xml version="1.0" encoding="utf-8"?>
<assembly manifestVersion="1.0" xmlns="urn:schemas-microsoft-com:asm.v1">
  <assemblyIdentity version="__TDAY_ASM_VERSION__" name="BYHadong.Tday.Setup" />
  <trustInfo xmlns="urn:schemas-microsoft-com:asm.v2">
    <security>
      <requestedPrivileges xmlns="urn:schemas-microsoft-com:asm.v3">
        <requestedExecutionLevel level="requireAdministrator" uiAccess="false" />
      </requestedPrivileges>
    </security>
  </trustInfo>
  <compatibility xmlns="urn:schemas-microsoft-com:compatibility.v1">
    <application>
      <supportedOS Id="{8e0f7a12-bfb3-4fe8-b9a5-48fd50a15a9a}" />
      <supportedOS Id="{4f476546-9375-4e28-88d7-848394814820}" />
    </application>
  </compatibility>
</assembly>
'@
  $manifestXml = $manifestXml.Replace('__TDAY_ASM_VERSION__', $assemblyVersion)
  [IO.File]::WriteAllText($manifestPath, $manifestXml, (New-Object Text.UTF8Encoding($false)))

  $uninstCs = Join-Path $workDir 'Uninstaller.cs'
  $uninstExe = Join-Path $stageDir 'unins000.exe'
  $uninstSource = @'
using System;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Security.Principal;
using System.Text;
using System.Windows.Forms;
using Microsoft.Win32;

[assembly: AssemblyTitle("Tday Uninstaller")]
[assembly: AssemblyProduct("Tday")]
[assembly: AssemblyVersion("__TDAY_ASM_VERSION__")]
[assembly: AssemblyFileVersion("__TDAY_ASM_VERSION__")]

internal static class TdayUninstaller
{
    private const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
    private const string UninstallKey = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\Tday";

    private static bool IsAdministrator()
    {
        try
        {
            using (WindowsIdentity id = WindowsIdentity.GetCurrent())
            {
                WindowsPrincipal principal = new WindowsPrincipal(id);
                return principal.IsInRole(WindowsBuiltInRole.Administrator);
            }
        }
        catch { return false; }
    }

    private static string BuildArgsString(string[] args)
    {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < args.Length; i++)
        {
            if (i > 0) sb.Append(' ');
            string a = args[i] ?? "";
            if (a.IndexOf(' ') >= 0 || a.IndexOf('\t') >= 0) sb.Append('"').Append(a.Replace("\"", "\\\"")).Append('"');
            else sb.Append(a);
        }
        return sb.ToString();
    }

    private static void ClearAttributesRecursive(string path)
    {
        try
        {
            if (File.Exists(path))
            {
                File.SetAttributes(path, FileAttributes.Normal);
                return;
            }
            if (!Directory.Exists(path)) return;
            foreach (string file in Directory.GetFiles(path, "*", SearchOption.AllDirectories))
            {
                try { File.SetAttributes(file, FileAttributes.Normal); } catch { }
            }
            foreach (string dir in Directory.GetDirectories(path, "*", SearchOption.AllDirectories))
            {
                try { File.SetAttributes(dir, FileAttributes.Normal); } catch { }
            }
        }
        catch { }
    }

    [STAThread]
    private static int Main(string[] args)
    {
        bool silent = false;
        foreach (string a in args)
        {
            if (string.Equals(a, "/S", StringComparison.OrdinalIgnoreCase) ||
                string.Equals(a, "--silent", StringComparison.OrdinalIgnoreCase))
            {
                silent = true;
            }
        }

        if (!IsAdministrator())
        {
            try
            {
                ProcessStartInfo elev = new ProcessStartInfo
                {
                    FileName = Application.ExecutablePath,
                    Arguments = BuildArgsString(args),
                    UseShellExecute = true,
                    Verb = "runas"
                };
                Process.Start(elev);
                return 0;
            }
            catch (Win32Exception ex)
            {
                if (!silent && ex.NativeErrorCode == 1223)
                {
                    MessageBox.Show("관리자 권한 요청이 취소되어 Tday를 제거할 수 없습니다.", "Tday 제거", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                }
                return 1;
            }
        }

        string installDir = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\', '/');
        if (!silent)
        {
            DialogResult dr = MessageBox.Show(
                "Tday를 이 PC에서 제거할까요?\n\n로컬 암호화 데이터(%APPDATA%\\Tday)는 안전하게 유지됩니다.",
                "Tday 제거",
                MessageBoxButtons.YesNo,
                MessageBoxIcon.Question);
            if (dr != DialogResult.Yes) return 0;
        }

        try
        {
            foreach (Process p in Process.GetProcessesByName("tday"))
            {
                try
                {
                    string path = p.MainModule != null ? p.MainModule.FileName : null;
                    if (!string.IsNullOrEmpty(path) &&
                        path.StartsWith(installDir, StringComparison.OrdinalIgnoreCase))
                    {
                        if (!p.CloseMainWindow() || !p.WaitForExit(1500))
                        {
                            p.Kill();
                            p.WaitForExit(3000);
                        }
                    }
                }
                catch { }
            }

            try
            {
                using (RegistryKey run = Registry.CurrentUser.OpenSubKey(RunKey, true))
                {
                    if (run != null)
                    {
                        string val = run.GetValue("Tday") as string;
                        if (!string.IsNullOrEmpty(val) &&
                            val.IndexOf(installDir, StringComparison.OrdinalIgnoreCase) >= 0)
                        {
                            run.DeleteValue("Tday", false);
                        }
                    }
                }
            }
            catch { }

            try
            {
                Registry.CurrentUser.DeleteSubKeyTree(UninstallKey, false);
            }
            catch { }

            try
            {
                string startLnk = Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.Programs),
                    "Tday.lnk");
                if (File.Exists(startLnk)) File.Delete(startLnk);

                string desktopLnk = Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory),
                    "Tday.lnk");
                if (File.Exists(desktopLnk)) File.Delete(desktopLnk);
            }
            catch { }

            RemoveFirewallRules(Path.Combine(installDir, "tday.exe"));

            string selfExe = Path.Combine(installDir, "unins000.exe");
            foreach (string entry in Directory.GetFileSystemEntries(installDir))
            {
                if (string.Equals(entry, selfExe, StringComparison.OrdinalIgnoreCase)) continue;
                try
                {
                    ClearAttributesRecursive(entry);
                    if (Directory.Exists(entry)) Directory.Delete(entry, true);
                    else File.Delete(entry);
                }
                catch { }
            }

            ProcessStartInfo psi = new ProcessStartInfo
            {
                FileName = "cmd.exe",
                Arguments = "/c ping 127.0.0.1 -n 2 > nul & rmdir /s /q \"" + installDir + "\"",
                WindowStyle = ProcessWindowStyle.Hidden,
                CreateNoWindow = true,
                UseShellExecute = false
            };
            Process.Start(psi);

            if (!silent)
            {
                MessageBox.Show("Tday가 정상적으로 제거되었습니다.", "Tday 제거 완료", MessageBoxButtons.OK, MessageBoxIcon.Information);
            }
            return 0;
        }
        catch (Exception ex)
        {
            if (!silent)
            {
                MessageBox.Show("제거 중 오류가 발생했습니다: " + ex.Message, "Tday 제거 오류", MessageBoxButtons.OK, MessageBoxIcon.Error);
            }
            return 1;
        }
    }

    private static void RunNetsh(string args)
    {
        try
        {
            ProcessStartInfo psi = new ProcessStartInfo
            {
                FileName = "netsh.exe",
                Arguments = args,
                UseShellExecute = false,
                CreateNoWindow = true,
                WindowStyle = ProcessWindowStyle.Hidden
            };
            using (Process p = Process.Start(psi))
            {
                if (p != null) p.WaitForExit(5000);
            }
        }
        catch { }
    }

    private static void RemoveFirewallRules(string exePath)
    {
        RunNetsh("advfirewall firewall delete rule name=\"Tday LAN Hub (TCP 42817)\"");
        RunNetsh("advfirewall firewall delete rule name=\"Tday App\"");
        if (!string.IsNullOrEmpty(exePath))
        {
            RunNetsh("advfirewall firewall delete rule name=all dir=in program=\"" + exePath + "\"");
        }
    }
}
'@
  $uninstSource = $uninstSource.Replace('__TDAY_ASM_VERSION__', $assemblyVersion)
  [IO.File]::WriteAllText($uninstCs, $uninstSource, (New-Object Text.UTF8Encoding($false)))

  Write-Host "[Installer] Compiling unins000.exe..." -ForegroundColor Cyan
  & $csc /nologo /target:winexe /optimize+ /platform:x64 "/win32icon:$resolvedIcon" "/win32manifest:$manifestPath" "/out:$uninstExe" /r:System.dll /r:System.Windows.Forms.dll $uninstCs
  if ($LASTEXITCODE -ne 0) { throw 'Failed to compile unins000.exe' }

  $payloadZip = Join-Path $workDir 'payload.zip'
  Write-Host "[Installer] Packing embedded payload.zip..." -ForegroundColor Cyan
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  [IO.Compression.ZipFile]::CreateFromDirectory($stageDir, $payloadZip, [IO.Compression.CompressionLevel]::Optimal, $false)

  $setupCs = Join-Path $workDir 'Setup.cs'
  $safeVersion = $Version.Replace('"', '')
  $setupSource = @'
using System;
using System.ComponentModel;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Security.Principal;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;
using Microsoft.Win32;

[assembly: AssemblyTitle("Tday Setup")]
[assembly: AssemblyProduct("Tday")]
[assembly: AssemblyVersion("__TDAY_ASM_VERSION__")]
[assembly: AssemblyFileVersion("__TDAY_ASM_VERSION__")]

internal struct PreviousInstallInfo
{
    public bool Found;
    public string PrevVersion;
    public string PrevInstallDir;
}

internal static class TdaySetup
{
    private const string AppVersion = "__TDAY_VERSION__";
    private const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
    private const string UninstallKey = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\Tday";

    private static bool IsAdministrator()
    {
        try
        {
            using (WindowsIdentity id = WindowsIdentity.GetCurrent())
            {
                WindowsPrincipal principal = new WindowsPrincipal(id);
                return principal.IsInRole(WindowsBuiltInRole.Administrator);
            }
        }
        catch { return false; }
    }

    private static string BuildArgsString(string[] args)
    {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < args.Length; i++)
        {
            if (i > 0) sb.Append(' ');
            string a = args[i] ?? "";
            if (a.IndexOf(' ') >= 0 || a.IndexOf('\t') >= 0) sb.Append('"').Append(a.Replace("\"", "\\\"")).Append('"');
            else sb.Append(a);
        }
        return sb.ToString();
    }

    private static void ClearFileAttributes(string filePath)
    {
        try
        {
            if (File.Exists(filePath)) File.SetAttributes(filePath, FileAttributes.Normal);
        }
        catch { }
    }

    private static void ClearAttributesRecursive(string path)
    {
        try
        {
            if (File.Exists(path))
            {
                File.SetAttributes(path, FileAttributes.Normal);
                return;
            }
            if (!Directory.Exists(path)) return;
            foreach (string file in Directory.GetFiles(path, "*", SearchOption.AllDirectories))
            {
                try { File.SetAttributes(file, FileAttributes.Normal); } catch { }
            }
            foreach (string dir in Directory.GetDirectories(path, "*", SearchOption.AllDirectories))
            {
                try { File.SetAttributes(dir, FileAttributes.Normal); } catch { }
            }
        }
        catch { }
    }

    [STAThread]
    private static int Main(string[] args)
    {
        bool silent = false;
        bool noRun = false;
        bool noStartup = false;
        bool noShortcuts = false;
        string overrideDir = null;

        foreach (string arg in args)
        {
            if (string.Equals(arg, "/S", StringComparison.OrdinalIgnoreCase) ||
                string.Equals(arg, "--silent", StringComparison.OrdinalIgnoreCase))
            {
                silent = true;
            }
            else if (string.Equals(arg, "/NORUN", StringComparison.OrdinalIgnoreCase))
            {
                noRun = true;
            }
            else if (string.Equals(arg, "/NOSTARTUP", StringComparison.OrdinalIgnoreCase))
            {
                noStartup = true;
            }
            else if (string.Equals(arg, "/NOSHORTCUTS", StringComparison.OrdinalIgnoreCase))
            {
                noShortcuts = true;
            }
            else if (arg.StartsWith("/DIR=", StringComparison.OrdinalIgnoreCase))
            {
                overrideDir = arg.Substring(5).Trim().Trim('"');
            }
        }

        if (!IsAdministrator())
        {
            try
            {
                ProcessStartInfo elev = new ProcessStartInfo
                {
                    FileName = Application.ExecutablePath,
                    Arguments = BuildArgsString(args),
                    UseShellExecute = true,
                    Verb = "runas"
                };
                Process.Start(elev);
                return 0;
            }
            catch (Win32Exception ex)
            {
                if (!silent && ex.NativeErrorCode == 1223)
                {
                    MessageBox.Show("관리자 권한 요청이 취소되어 설치를 중단했습니다.", "Tday 설치", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                }
                return 1;
            }
        }

        PreviousInstallInfo prev = DetectPreviousInstall(overrideDir);
        string defaultDir = !string.IsNullOrEmpty(overrideDir)
            ? overrideDir
            : (prev.Found && !string.IsNullOrEmpty(prev.PrevInstallDir)
                ? prev.PrevInstallDir
                : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Programs", "Tday"));

        if (silent)
        {
            try
            {
                PerformInstall(
                    defaultDir,
                    prev,
                    createDesktopShortcut: !noShortcuts,
                    createStartMenuShortcut: !noShortcuts,
                    enableStartup: !noStartup,
                    launchAfter: !noRun,
                    onProgress: null);
                return 0;
            }
            catch (Exception ex)
            {
                Console.Error.WriteLine("Install failed: " + ex.Message);
                return 1;
            }
        }

        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        Application.Run(new SetupForm(defaultDir, AppVersion, prev));
        return 0;
    }

    internal static PreviousInstallInfo DetectPreviousInstall(string overrideDir)
    {
        PreviousInstallInfo info = new PreviousInstallInfo();

        if (!string.IsNullOrEmpty(overrideDir))
        {
            string normalizedOverride = Path.GetFullPath(overrideDir).TrimEnd('\\', '/');
            string overrideExe = Path.Combine(normalizedOverride, "tday.exe");
            if (File.Exists(overrideExe))
            {
                info.Found = true;
                info.PrevInstallDir = normalizedOverride;
                info.PrevVersion = ReadExeVersion(overrideExe);
                return info;
            }
        }

        RegistryKey[] roots = new RegistryKey[] { Registry.CurrentUser, Registry.LocalMachine };
        foreach (RegistryKey root in roots)
        {
            try
            {
                using (RegistryKey key = root.OpenSubKey(UninstallKey, false))
                {
                    if (key == null) continue;
                    string loc = (key.GetValue("InstallLocation") as string ?? "").Trim().TrimEnd('\\', '/');
                    string ver = (key.GetValue("DisplayVersion") as string ?? "").Trim();
                    if (!string.IsNullOrEmpty(loc))
                    {
                        info.Found = true;
                        info.PrevInstallDir = loc;
                        info.PrevVersion = string.IsNullOrEmpty(ver) ? ReadExeVersion(Path.Combine(loc, "tday.exe")) : ver;
                        return info;
                    }
                }
            }
            catch { }
        }

        string fallbackDir = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "Programs",
            "Tday");
        string fallbackExe = Path.Combine(fallbackDir, "tday.exe");
        if (File.Exists(fallbackExe))
        {
            info.Found = true;
            info.PrevInstallDir = fallbackDir;
            info.PrevVersion = ReadExeVersion(fallbackExe);
        }

        return info;
    }

    private static string ReadExeVersion(string exePath)
    {
        try
        {
            if (File.Exists(exePath))
            {
                FileVersionInfo fvi = FileVersionInfo.GetVersionInfo(exePath);
                string pv = (fvi.ProductVersion ?? "").Trim();
                if (!string.IsNullOrEmpty(pv)) return pv;
            }
        }
        catch { }
        return "이전 버전";
    }

    private static void StopProcessesInDir(string dir)
    {
        if (string.IsNullOrEmpty(dir)) return;
        string normalized = dir.TrimEnd('\\', '/');
        bool killedAny = false;
        foreach (Process p in Process.GetProcessesByName("tday"))
        {
            bool shouldKill = false;
            try
            {
                string path = p.MainModule != null ? p.MainModule.FileName : null;
                shouldKill = string.IsNullOrEmpty(path) ||
                    path.StartsWith(normalized, StringComparison.OrdinalIgnoreCase);
            }
            catch
            {
                shouldKill = true;
            }
            if (!shouldKill) continue;
            try
            {
                if (!p.CloseMainWindow() || !p.WaitForExit(1500))
                {
                    p.Kill();
                    p.WaitForExit(4000);
                }
                killedAny = true;
            }
            catch { }
        }
        if (killedAny) Thread.Sleep(300);
    }

    private static void CleanDirectoryContents(string dir)
    {
        if (string.IsNullOrEmpty(dir) || !Directory.Exists(dir)) return;
        string full = Path.GetFullPath(dir).TrimEnd('\\', '/');
        string root = (Path.GetPathRoot(full) ?? "").TrimEnd('\\', '/');
        string windowsDir = Environment.GetFolderPath(Environment.SpecialFolder.Windows).TrimEnd('\\', '/');
        string programFiles = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles).TrimEnd('\\', '/');
        string programFilesX86 = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86).TrimEnd('\\', '/');
        string profile = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile).TrimEnd('\\', '/');
        string localAppData = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData).TrimEnd('\\', '/');
        string roamingAppData = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData).TrimEnd('\\', '/');
        // Safety guard: never wipe drive roots or OS/profile roots, while allowing short paths like D:\Tday.
        if (full.Length <= 3 ||
            string.Equals(full, root, StringComparison.OrdinalIgnoreCase) ||
            string.Equals(full, windowsDir, StringComparison.OrdinalIgnoreCase) ||
            string.Equals(full, programFiles, StringComparison.OrdinalIgnoreCase) ||
            string.Equals(full, programFilesX86, StringComparison.OrdinalIgnoreCase) ||
            string.Equals(full, profile, StringComparison.OrdinalIgnoreCase) ||
            string.Equals(full, localAppData, StringComparison.OrdinalIgnoreCase) ||
            string.Equals(full, roamingAppData, StringComparison.OrdinalIgnoreCase) ||
            full.StartsWith(roamingAppData + "\\Tday", StringComparison.OrdinalIgnoreCase))
        {
            return;
        }

        foreach (string entry in Directory.GetFileSystemEntries(full))
        {
            for (int attempt = 0; attempt < 4; attempt++)
            {
                try
                {
                    ClearAttributesRecursive(entry);
                    if (Directory.Exists(entry)) Directory.Delete(entry, true);
                    else File.Delete(entry);
                    break;
                }
                catch
                {
                    if (attempt < 3) Thread.Sleep(250);
                }
            }
        }
    }

    internal static void PerformInstall(
        string targetDir,
        PreviousInstallInfo prev,
        bool createDesktopShortcut,
        bool createStartMenuShortcut,
        bool enableStartup,
        bool launchAfter,
        Action<int, string> onProgress)
    {
        Action<int, string> report = onProgress ?? ((p, m) => { });
        string installDir = Path.GetFullPath(targetDir).TrimEnd('\\', '/');

        report(5, "실행 중인 이전 버전 종료 중...");
        if (prev.Found && !string.IsNullOrEmpty(prev.PrevInstallDir))
        {
            StopProcessesInDir(prev.PrevInstallDir);
        }
        StopProcessesInDir(installDir);

        // Clean previous installation files (never touches %APPDATA%\Tday user vault).
        if (prev.Found && !string.IsNullOrEmpty(prev.PrevInstallDir) && Directory.Exists(prev.PrevInstallDir))
        {
            report(10, "이전 버전(v" + prev.PrevVersion + ") 프로그램 파일 정리 중...");
            CleanDirectoryContents(prev.PrevInstallDir);
            if (!string.Equals(prev.PrevInstallDir.TrimEnd('\\', '/'), installDir, StringComparison.OrdinalIgnoreCase))
            {
                try { Directory.Delete(prev.PrevInstallDir, true); } catch { }
            }
        }
        else if (Directory.Exists(installDir))
        {
            report(10, "대상 폴더 기존 파일 정리 중...");
            CleanDirectoryContents(installDir);
        }

        // Remove stale HKCU registration before writing new version metadata.
        try { Registry.CurrentUser.DeleteSubKeyTree(UninstallKey, false); } catch { }
        try
        {
            using (RegistryKey run = Registry.CurrentUser.OpenSubKey(RunKey, true))
            {
                if (run != null)
                {
                    string existingRun = run.GetValue("Tday") as string;
                    if (!string.IsNullOrEmpty(existingRun) &&
                        ((prev.Found && !string.IsNullOrEmpty(prev.PrevInstallDir) &&
                          existingRun.IndexOf(prev.PrevInstallDir, StringComparison.OrdinalIgnoreCase) >= 0) ||
                         existingRun.IndexOf(installDir, StringComparison.OrdinalIgnoreCase) >= 0))
                    {
                        run.DeleteValue("Tday", false);
                    }
                }
            }
        }
        catch { }

        Directory.CreateDirectory(installDir);
        report(18, "새 버전(v" + AppVersion + ") 설치 파일 압축 해제 중...");

        Assembly asm = Assembly.GetExecutingAssembly();
        using (Stream res = asm.GetManifestResourceStream("TdayPayload.zip"))
        {
            if (res == null) throw new InvalidOperationException("내장 설치 리소스(TdayPayload.zip)를 찾을 수 없습니다.");
            using (ZipArchive archive = new ZipArchive(res, ZipArchiveMode.Read))
            {
                int total = archive.Entries.Count;
                int done = 0;
                foreach (ZipArchiveEntry entry in archive.Entries)
                {
                    string relPath = entry.FullName.Replace('/', '\\');
                    string destPath = Path.GetFullPath(Path.Combine(installDir, relPath));
                    if (!destPath.StartsWith(installDir + "\\", StringComparison.OrdinalIgnoreCase) &&
                        !string.Equals(destPath, installDir, StringComparison.OrdinalIgnoreCase))
                    {
                        throw new InvalidOperationException("잘못된 압축 경로가 감지되었습니다: " + entry.FullName);
                    }
                    if (string.IsNullOrEmpty(entry.Name))
                    {
                        Directory.CreateDirectory(destPath);
                    }
                    else
                    {
                        string parent = Path.GetDirectoryName(destPath);
                        if (!string.IsNullOrEmpty(parent)) Directory.CreateDirectory(parent);
                        for (int attempt = 0; attempt < 4; attempt++)
                        {
                            try
                            {
                                ClearFileAttributes(destPath);
                                if (File.Exists(destPath)) File.Delete(destPath);
                                entry.ExtractToFile(destPath, true);
                                break;
                            }
                            catch
                            {
                                if (attempt == 3) throw;
                                Thread.Sleep(250);
                            }
                        }
                    }
                    done++;
                    if (total > 0 && (done % 5 == 0 || done == total))
                    {
                        int pct = 18 + (int)((done * 64.0) / total);
                        report(pct, string.Format("파일 복사 중... ({0}/{1})", done, total));
                    }
                }
            }
        }

        string exePath = Path.Combine(installDir, "tday.exe");
        string uninstPath = Path.Combine(installDir, "unins000.exe");

        report(86, "바로가기 및 시작 옵션 설정 중...");
        if (createStartMenuShortcut)
        {
            string startLnk = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.Programs),
                "Tday.lnk");
            CreateShortcut(startLnk, exePath, installDir, "Tday — 프라이버시 퍼스트 AI 라이프로그");
        }
        if (createDesktopShortcut)
        {
            string desktopLnk = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory),
                "Tday.lnk");
            CreateShortcut(desktopLnk, exePath, installDir, "Tday — 프라이버시 퍼스트 AI 라이프로그");
        }

        if (enableStartup)
        {
            using (RegistryKey run = Registry.CurrentUser.CreateSubKey(RunKey))
            {
                if (run != null)
                {
                    run.SetValue("Tday", "\"" + exePath + "\" --minimized", RegistryValueKind.String);
                }
            }
        }

        report(90, "Windows 방화벽 로컬 네트워크 허용 등록 중...");
        ConfigureFirewallRules(exePath);

        report(93, "제거 정보 등록 중...");
        using (RegistryKey uk = Registry.CurrentUser.CreateSubKey(UninstallKey))
        {
            if (uk != null)
            {
                uk.SetValue("DisplayName", "Tday", RegistryValueKind.String);
                uk.SetValue("DisplayVersion", AppVersion, RegistryValueKind.String);
                uk.SetValue("Publisher", "BYHadong", RegistryValueKind.String);
                uk.SetValue("DisplayIcon", exePath, RegistryValueKind.String);
                uk.SetValue("InstallLocation", installDir, RegistryValueKind.String);
                uk.SetValue("UninstallString", "\"" + uninstPath + "\"", RegistryValueKind.String);
                uk.SetValue("NoModify", 1, RegistryValueKind.DWord);
                uk.SetValue("NoRepair", 1, RegistryValueKind.DWord);
            }
        }

        report(100, prev.Found ? "업데이트가 완료되었습니다." : "설치가 완료되었습니다.");

        if (launchAfter && File.Exists(exePath))
        {
            // Launch via explorer.exe so Tday runs at standard desktop integrity
            // (preserving drag-and-drop from File Explorer into the app).
            try
            {
                ProcessStartInfo explorerLaunch = new ProcessStartInfo
                {
                    FileName = "explorer.exe",
                    Arguments = "\"" + exePath + "\"",
                    UseShellExecute = false
                };
                Process.Start(explorerLaunch);
            }
            catch
            {
                ProcessStartInfo psi = new ProcessStartInfo
                {
                    FileName = exePath,
                    WorkingDirectory = installDir,
                    UseShellExecute = true
                };
                Process.Start(psi);
            }
        }
    }

    private static void RunNetsh(string args)
    {
        try
        {
            ProcessStartInfo psi = new ProcessStartInfo
            {
                FileName = "netsh.exe",
                Arguments = args,
                UseShellExecute = false,
                CreateNoWindow = true,
                WindowStyle = ProcessWindowStyle.Hidden
            };
            using (Process p = Process.Start(psi))
            {
                if (p != null) p.WaitForExit(5000);
            }
        }
        catch { }
    }

    private static void ConfigureFirewallRules(string exePath)
    {
        RunNetsh("advfirewall firewall delete rule name=\"Tday LAN Hub (TCP 42817)\"");
        RunNetsh("advfirewall firewall delete rule name=\"Tday App\"");
        RunNetsh("advfirewall firewall delete rule name=all dir=in protocol=TCP localport=42817");
        if (!string.IsNullOrEmpty(exePath))
        {
            RunNetsh("advfirewall firewall delete rule name=all program=\"" + exePath + "\"");
        }
        RunNetsh("advfirewall firewall add rule name=\"Tday LAN Hub (TCP 42817)\" dir=in action=allow protocol=TCP localport=42817 profile=any");
        if (!string.IsNullOrEmpty(exePath))
        {
            RunNetsh("advfirewall firewall add rule name=\"Tday App\" dir=in action=allow program=\"" + exePath + "\" protocol=TCP profile=any");
        }
    }

    private static void CreateShortcut(string shortcutPath, string targetPath, string workDir, string description)
    {
        Type shellType = Type.GetTypeFromProgID("WScript.Shell");
        if (shellType == null) return;
        object shell = Activator.CreateInstance(shellType);
        object shortcut = shellType.InvokeMember(
            "CreateShortcut",
            BindingFlags.InvokeMethod,
            null,
            shell,
            new object[] { shortcutPath });
        Type scType = shortcut.GetType();
        scType.InvokeMember("TargetPath", BindingFlags.SetProperty, null, shortcut, new object[] { targetPath });
        scType.InvokeMember("WorkingDirectory", BindingFlags.SetProperty, null, shortcut, new object[] { workDir });
        scType.InvokeMember("IconLocation", BindingFlags.SetProperty, null, shortcut, new object[] { targetPath + ",0" });
        scType.InvokeMember("Description", BindingFlags.SetProperty, null, shortcut, new object[] { description });
        scType.InvokeMember("Save", BindingFlags.InvokeMethod, null, shortcut, null);
    }
}

internal sealed class SetupForm : Form
{
    private readonly TextBox _pathBox;
    private readonly CheckBox _chkDesktop;
    private readonly CheckBox _chkStartMenu;
    private readonly CheckBox _chkStartup;
    private readonly CheckBox _chkLaunch;
    private readonly ProgressBar _progress;
    private readonly Label _statusLabel;
    private readonly Button _installBtn;
    private readonly Button _cancelBtn;
    private readonly PreviousInstallInfo _prev;

    public SetupForm(string defaultDir, string version, PreviousInstallInfo prev)
    {
        _prev = prev;
        Text = prev.Found ? "Tday v" + version + " 업데이트" : "Tday v" + version + " 설치";
        StartPosition = FormStartPosition.CenterScreen;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        AutoScaleMode = AutoScaleMode.Font;
        ClientSize = new Size(540, 410);
        Font = new Font("Malgun Gothic", 9.5f);
        BackColor = Color.FromArgb(248, 250, 252);
        try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }

        Panel header = new Panel
        {
            Dock = DockStyle.Top,
            Height = 82,
            BackColor = Color.FromArgb(11, 127, 192),
            Padding = new Padding(22, 16, 22, 14)
        };
        Label title = new Label
        {
            Text = prev.Found ? "Tday v" + version + " 업데이트" : "Tday v" + version + " 설치",
            ForeColor = Color.White,
            Font = new Font("Malgun Gothic", 15f, FontStyle.Bold),
            AutoSize = true,
            Location = new Point(22, 16)
        };
        Label sub = new Label
        {
            Text = "프라이버시 퍼스트 로컬 AI 라이프로그 워크스페이스",
            ForeColor = Color.FromArgb(224, 242, 254),
            Font = new Font("Malgun Gothic", 9f),
            AutoSize = true,
            Location = new Point(24, 49)
        };
        header.Controls.Add(title);
        header.Controls.Add(sub);
        Controls.Add(header);

        int y = 96;
        if (prev.Found)
        {
            Label banner = new Label
            {
                Text = "이전 버전(v" + prev.PrevVersion + ") 감지됨 — 기존 프로그램 파일을 삭제하고 v" + version + "로 업데이트합니다.\n로컬 암호화 데이터(%APPDATA%\\Tday)는 안전하게 보존됩니다.",
                BackColor = Color.FromArgb(224, 242, 254),
                ForeColor = Color.FromArgb(12, 74, 110),
                Padding = new Padding(10, 6, 10, 6),
                Location = new Point(24, y),
                Size = new Size(492, 44)
            };
            Controls.Add(banner);
            y += 54;
        }

        Label pathLabel = new Label
        {
            Text = "설치 폴더",
            Font = new Font("Malgun Gothic", 9.5f, FontStyle.Bold),
            AutoSize = true,
            Location = new Point(24, y)
        };
        Controls.Add(pathLabel);
        y += 24;

        _pathBox = new TextBox
        {
            Text = defaultDir,
            Location = new Point(24, y),
            Width = 396
        };
        Controls.Add(_pathBox);

        Button browseBtn = new Button
        {
            Text = "찾아보기...",
            Location = new Point(428, y - 2),
            Width = 88,
            Height = 28
        };
        browseBtn.Click += (s, e) =>
        {
            using (FolderBrowserDialog fbd = new FolderBrowserDialog())
            {
                fbd.SelectedPath = _pathBox.Text;
                if (fbd.ShowDialog(this) == DialogResult.OK)
                {
                    string picked = fbd.SelectedPath.TrimEnd('\\', '/');
                    _pathBox.Text = picked.EndsWith("\\Tday", StringComparison.OrdinalIgnoreCase) ||
                        string.Equals(Path.GetFileName(picked), "Tday", StringComparison.OrdinalIgnoreCase)
                        ? picked
                        : Path.Combine(picked, "Tday");
                }
            }
        };
        Controls.Add(browseBtn);
        y += 40;

        _chkDesktop = new CheckBox
        {
            Text = "바탕화면 바로가기 만들기",
            Checked = true,
            AutoSize = true,
            Location = new Point(26, y)
        };
        Controls.Add(_chkDesktop);
        y += 28;

        _chkStartMenu = new CheckBox
        {
            Text = "시작 메뉴 바로가기 만들기",
            Checked = true,
            AutoSize = true,
            Location = new Point(26, y)
        };
        Controls.Add(_chkStartMenu);
        y += 28;

        _chkStartup = new CheckBox
        {
            Text = "Windows 시작 시 백그라운드(트레이)로 자동 실행 (권장)",
            Checked = true,
            AutoSize = true,
            Location = new Point(26, y)
        };
        Controls.Add(_chkStartup);
        y += 28;

        _chkLaunch = new CheckBox
        {
            Text = "설치 완료 후 Tday 바로 실행",
            Checked = true,
            AutoSize = true,
            Location = new Point(26, y)
        };
        Controls.Add(_chkLaunch);
        y += 34;

        _progress = new ProgressBar
        {
            Location = new Point(24, y),
            Width = 492,
            Height = 20,
            Minimum = 0,
            Maximum = 100
        };
        Controls.Add(_progress);
        y += 26;

        _statusLabel = new Label
        {
            Text = prev.Found
                ? "업데이트 준비 완료 (관리자 권한으로 기존 프로그램 파일 자동 정리)"
                : "설치 준비 완료 (관리자 권한으로 실행 중 — 모든 드라이브 설치 지원)",
            ForeColor = Color.FromArgb(71, 85, 105),
            AutoSize = true,
            Location = new Point(24, y)
        };
        Controls.Add(_statusLabel);
        y += 28;

        _cancelBtn = new Button
        {
            Text = "취소",
            Location = new Point(332, y),
            Width = 88,
            Height = 32
        };
        _cancelBtn.Click += (s, e) => Close();
        Controls.Add(_cancelBtn);

        _installBtn = new Button
        {
            Text = prev.Found ? "업데이트" : "설치",
            BackColor = Color.FromArgb(11, 127, 192),
            ForeColor = Color.White,
            FlatStyle = FlatStyle.Flat,
            Location = new Point(428, y),
            Width = 88,
            Height = 32
        };
        _installBtn.FlatAppearance.BorderSize = 0;
        _installBtn.Click += OnInstallClick;
        Controls.Add(_installBtn);
    }

    private async void OnInstallClick(object sender, EventArgs e)
    {
        string targetDir = _pathBox.Text.Trim();
        if (string.IsNullOrEmpty(targetDir))
        {
            MessageBox.Show(this, "설치 폴더를 선택해 주세요.", "Tday 설치", MessageBoxButtons.OK, MessageBoxIcon.Warning);
            return;
        }

        _installBtn.Enabled = false;
        _cancelBtn.Enabled = false;
        _pathBox.Enabled = false;
        _chkDesktop.Enabled = false;
        _chkStartMenu.Enabled = false;
        _chkStartup.Enabled = false;
        _chkLaunch.Enabled = false;

        bool desktop = _chkDesktop.Checked;
        bool startMenu = _chkStartMenu.Checked;
        bool startup = _chkStartup.Checked;
        bool launch = _chkLaunch.Checked;

        try
        {
            await Task.Run(() => TdaySetup.PerformInstall(
                targetDir,
                _prev,
                desktop,
                startMenu,
                startup,
                launch,
                (pct, msg) =>
                {
                    if (!IsDisposed)
                    {
                        BeginInvoke((Action)(() =>
                        {
                            _progress.Value = Math.Max(0, Math.Min(100, pct));
                            _statusLabel.Text = msg;
                        }));
                    }
                }));

            if (!launch)
            {
                MessageBox.Show(this, _prev.Found ? "Tday 업데이트가 완료되었습니다." : "Tday 설치가 완료되었습니다.", "완료", MessageBoxButtons.OK, MessageBoxIcon.Information);
            }
            Close();
        }
        catch (Exception ex)
        {
            MessageBox.Show(this, "설치 중 오류가 발생했습니다:\n" + ex.Message, "설치 오류", MessageBoxButtons.OK, MessageBoxIcon.Error);
            _installBtn.Enabled = true;
            _cancelBtn.Enabled = true;
            _pathBox.Enabled = true;
        }
    }
}
'@
  $setupSource = $setupSource.Replace('__TDAY_VERSION__', $safeVersion).Replace('__TDAY_ASM_VERSION__', $assemblyVersion)
  [IO.File]::WriteAllText($setupCs, $setupSource, (New-Object Text.UTF8Encoding($false)))

  Write-Host "[Installer] Compiling $resolvedOutput..." -ForegroundColor Cyan
  & $csc /nologo /target:winexe /optimize+ /platform:x64 `
    "/win32icon:$resolvedIcon" `
    "/win32manifest:$manifestPath" `
    "/out:$resolvedOutput" `
    "/resource:$payloadZip,TdayPayload.zip" `
    /r:System.dll `
    /r:System.Drawing.dll `
    /r:System.Windows.Forms.dll `
    /r:System.IO.Compression.dll `
    /r:System.IO.Compression.FileSystem.dll `
    $setupCs
  if ($LASTEXITCODE -ne 0) { throw "Failed to compile $resolvedOutput" }

  $sizeMb = [Math]::Round((Get-Item $resolvedOutput).Length / 1MB, 2)
  Write-Host "[Installer] Built $resolvedOutput ($sizeMb MB)" -ForegroundColor Green
}
finally {
  if (Test-Path $workDir) {
    Remove-Item -Path $workDir -Recurse -Force -ErrorAction SilentlyContinue
  }
}
