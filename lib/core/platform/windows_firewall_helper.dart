import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;

/// Result of checking whether Windows Defender Firewall blocks inbound Tday LAN
/// traffic on the currently connected network profile(s).
class WindowsFirewallStatus {
  const WindowsFirewallStatus({
    required this.isBlockedOnActiveProfile,
    this.activeCategoriesLabel = '',
  });

  static const WindowsFirewallStatus notBlocked = WindowsFirewallStatus(
    isBlockedOnActiveProfile: false,
  );

  final bool isBlockedOnActiveProfile;
  final String activeCategoriesLabel;
}

/// Result of attempting to allow Tday inbound traffic in Windows Firewall.
class WindowsFirewallAllowResult {
  const WindowsFirewallAllowResult({required this.allowed, this.errorDetail});

  final bool allowed;
  final String? errorDetail;
}

/// Inspects and updates Windows Defender Firewall inbound rules for the Tday
/// LAN hub using the direct `HNetCfg.FwPolicy2` COM API and a temp-file UAC
/// result handoff (avoiding slow WMI/CIM cmdlets and Windows 10 cross-UAC
/// `$p.ExitCode` access errors).
class WindowsFirewallHelper {
  const WindowsFirewallHelper._();

  static bool get _isLiveWindows =>
      !kIsWeb &&
      Platform.isWindows &&
      !Platform.environment.containsKey('FLUTTER_TEST');

  /// Encodes [script] as UTF-16LE Base64 for `powershell.exe -EncodedCommand`.
  @visibleForTesting
  static String encodePowerShellCommand(String script) {
    final bytes = <int>[];
    for (final unit in script.codeUnits) {
      bytes
        ..add(unit & 0xFF)
        ..add((unit >> 8) & 0xFF);
    }
    return base64Encode(bytes);
  }

  /// Builds the elevated PowerShell script that clears `BlockAllInboundTraffic`,
  /// removes conflicting TCP/UDP rules, adds inbound TCP Allow rules for [port]
  /// and [executablePath] across all profiles, and writes `'OK'`,
  /// `'OK:SERVICE_OFF'`, or `'ERR:<msg>'` to [resultFilePath].
  @visibleForTesting
  static String buildAllowScript({
    required int port,
    required String executablePath,
    required String resultFilePath,
  }) {
    final ruleName = 'Tday LAN Hub (TCP $port)';
    final escapedExe = executablePath.replaceAll("'", "''");
    final escapedRuleName = ruleName.replaceAll("'", "''");
    final escapedResultPath = resultFilePath.replaceAll("'", "''");
    return '''
\$ErrorActionPreference = 'Continue'
\$resultPath = '$escapedResultPath'
function Write-FwResult([string]\$msg) {
  try {
    [IO.File]::WriteAllText(\$resultPath, \$msg, (New-Object Text.UTF8Encoding(\$false)))
  } catch { }
}
try {
  \$svc = Get-Service -Name 'MpsSvc' -ErrorAction SilentlyContinue
  if (\$null -ne \$svc -and \$svc.Status -ne 'Running') {
    Write-FwResult 'OK:SERVICE_OFF'
    exit 0
  }

  \$exe = '$escapedExe'
  \$exeLower = \$exe.ToLower()
  \$ruleName = '$escapedRuleName'
  \$port = $port
  \$portStr = '$port'

  \$fw = New-Object -ComObject HNetCfg.FwPolicy2
  foreach (\$bit in @(1, 2, 4)) {
    try {
      if (\$fw.FirewallEnabled(\$bit) -and \$fw.BlockAllInboundTraffic(\$bit)) {
        \$fw.BlockAllInboundTraffic(\$bit) = \$false
      }
    } catch { }
  }

  & netsh.exe advfirewall firewall delete rule name="\$ruleName" *> \$null
  & netsh.exe advfirewall firewall delete rule name="Tday App" *> \$null
  & netsh.exe advfirewall firewall delete rule name=all program="\$exe" *> \$null
  & netsh.exe advfirewall firewall delete rule name=all dir=in protocol=TCP localport=\$port *> \$null

  \$toRemove = @()
  foreach (\$r in \$fw.Rules) {
    try {
      if ([int]\$r.Direction -ne 1 -or [int]\$r.Action -ne 0) { continue }
      if (-not [string]::IsNullOrEmpty(\$r.ServiceName)) { continue }
      \$proto = [int]\$r.Protocol
      if (\$proto -ne 6 -and \$proto -ne 256) { continue }
      \$appRaw = [string]\$r.ApplicationName
      \$isAnyApp = [string]::IsNullOrEmpty(\$appRaw) -or \$appRaw -eq '*'
      \$isThisApp = (-not \$isAnyApp) -and ([Environment]::ExpandEnvironmentVariables(\$appRaw).ToLower() -eq \$exeLower)
      \$portRaw = [string]\$r.LocalPorts
      \$isAnyPort = [string]::IsNullOrEmpty(\$portRaw) -or \$portRaw -eq '*'
      \$hasTargetPort = \$false
      if (-not \$isAnyPort) {
        foreach (\$seg in (\$portRaw -split ',')) {
          \$s = \$seg.Trim()
          if (\$s -eq \$portStr) { \$hasTargetPort = \$true; break }
          if (\$s -match '^(\\d+)-(\\d+)\$') {
            if (\$port -ge [int]\$Matches[1] -and \$port -le [int]\$Matches[2]) { \$hasTargetPort = \$true; break }
          }
        }
      }
      if ((\$isThisApp -and (\$isAnyPort -or \$hasTargetPort)) -or (\$isAnyApp -and \$hasTargetPort)) {
        \$toRemove += \$r.Name
      }
    } catch { }
  }
  foreach (\$rn in (\$toRemove | Select-Object -Unique)) {
    try { \$fw.Rules.Remove(\$rn) } catch { }
  }

  \$addedPort = \$false
  \$addedApp = \$false
  \$errors = @()

  try {
    \$rPort = New-Object -ComObject HNetCfg.FWRule
    \$rPort.Name = \$ruleName
    \$rPort.Description = 'Allow inbound Tday LAN sync traffic'
    \$rPort.Protocol = 6
    \$rPort.LocalPorts = \$portStr
    \$rPort.Direction = 1
    \$rPort.Action = 1
    \$rPort.Enabled = \$true
    \$rPort.Profiles = 2147483647
    \$rPort.InterfaceTypes = 'All'
    \$fw.Rules.Add(\$rPort)
    \$addedPort = \$true
  } catch {
    & netsh.exe advfirewall firewall add rule name="\$ruleName" dir=in action=allow protocol=TCP localport=\$port profile=any *> \$null
    if (\$LASTEXITCODE -eq 0) {
      \$addedPort = \$true
    } else {
      \$errors += ('PORT:' + \$_.Exception.Message)
    }
  }

  try {
    \$rApp = New-Object -ComObject HNetCfg.FWRule
    \$rApp.Name = 'Tday App'
    \$rApp.Description = 'Allow inbound Tday desktop app LAN traffic'
    \$rApp.ApplicationName = \$exe
    \$rApp.Protocol = 6
    \$rApp.Direction = 1
    \$rApp.Action = 1
    \$rApp.Enabled = \$true
    \$rApp.Profiles = 2147483647
    \$rApp.InterfaceTypes = 'All'
    \$fw.Rules.Add(\$rApp)
    \$addedApp = \$true
  } catch {
    & netsh.exe advfirewall firewall add rule name="Tday App" dir=in action=allow program="\$exe" protocol=TCP profile=any *> \$null
    if (\$LASTEXITCODE -eq 0) {
      \$addedApp = \$true
    } else {
      \$errors += ('APP:' + \$_.Exception.Message)
    }
  }

  if (-not \$addedPort -and -not \$addedApp) {
    Write-FwResult ('ERR:' + (\$errors -join ' | '))
    exit 1
  }
  Write-FwResult 'OK'
  exit 0
} catch {
  Write-FwResult ('ERR:' + \$_.Exception.Message)
  exit 1
}
''';
  }

  /// Builds a fast `HNetCfg.FwPolicy2` COM check script that ignores UDP
  /// auto-rules and handles `MpsSvc` stopped / `BlockAllInboundTraffic`.
  @visibleForTesting
  static String buildCheckScript({
    required int port,
    required String executablePath,
  }) {
    final escapedExe = executablePath.toLowerCase().replaceAll("'", "''");
    return '''
try {
  \$svc = Get-Service -Name 'MpsSvc' -ErrorAction SilentlyContinue
  if (\$null -ne \$svc -and \$svc.Status -ne 'Running') {
    Write-Output 'OK'
    exit 0
  }

  \$fw = New-Object -ComObject HNetCfg.FwPolicy2
  \$activeMask = [int]\$fw.CurrentProfileTypes
  \$profileDefs = @(
    @{ Bit = 1; Name = 'Domain' },
    @{ Bit = 2; Name = 'Private' },
    @{ Bit = 4; Name = 'Public' }
  )
  \$enabledProfiles = @(\$profileDefs | Where-Object {
    ((\$activeMask -band \$_.Bit) -ne 0) -and \$fw.FirewallEnabled(\$_.Bit)
  })
  if (\$enabledProfiles.Count -eq 0) {
    Write-Output 'OK'
    exit 0
  }

  \$exe = '$escapedExe'
  \$port = $port
  \$portStr = '$port'
  \$blockedAllCats = New-Object System.Collections.Generic.HashSet[string]
  \$blockedCats = New-Object System.Collections.Generic.HashSet[string]
  \$allowedCats = New-Object System.Collections.Generic.HashSet[string]

  foreach (\$p in \$enabledProfiles) {
    if (\$fw.BlockAllInboundTraffic(\$p.Bit)) {
      [void]\$blockedAllCats.Add(\$p.Name)
    }
  }

  foreach (\$r in \$fw.Rules) {
    if (-not \$r.Enabled) { continue }
    if ([int]\$r.Direction -ne 1) { continue }
    if (-not [string]::IsNullOrEmpty(\$r.ServiceName)) { continue }
    \$proto = [int]\$r.Protocol
    if (\$proto -ne 6 -and \$proto -ne 256) { continue }

    \$appRaw = [string]\$r.ApplicationName
    \$isAnyApp = [string]::IsNullOrEmpty(\$appRaw) -or \$appRaw -eq '*'
    \$isThisApp = (-not \$isAnyApp) -and ([Environment]::ExpandEnvironmentVariables(\$appRaw).ToLower() -eq \$exe)

    \$portRaw = [string]\$r.LocalPorts
    \$isAnyPort = [string]::IsNullOrEmpty(\$portRaw) -or \$portRaw -eq '*'
    \$hasTargetPort = \$false
    if (-not \$isAnyPort) {
      foreach (\$seg in (\$portRaw -split ',')) {
        \$s = \$seg.Trim()
        if (\$s -eq \$portStr) { \$hasTargetPort = \$true; break }
        if (\$s -match '^(\\d+)-(\\d+)\$') {
          if (\$port -ge [int]\$Matches[1] -and \$port -le [int]\$Matches[2]) { \$hasTargetPort = \$true; break }
        }
      }
    }

    \$matchesRule = (\$isThisApp -and (\$isAnyPort -or \$hasTargetPort)) -or (\$isAnyApp -and \$hasTargetPort)
    if (-not \$matchesRule) { continue }

    \$ruleProf = [int]\$r.Profiles
    \$action = [int]\$r.Action
    foreach (\$p in \$enabledProfiles) {
      if ((\$ruleProf -band \$p.Bit) -ne 0) {
        if (\$action -eq 0) { [void]\$blockedCats.Add(\$p.Name) }
        elseif (\$action -eq 1) { [void]\$allowedCats.Add(\$p.Name) }
      }
    }
  }

  \$missing = @(\$enabledProfiles | ForEach-Object { \$_.Name } | Where-Object {
    \$blockedAllCats.Contains(\$_) -or \$blockedCats.Contains(\$_) -or (-not \$allowedCats.Contains(\$_))
  })
  if (\$missing.Count -gt 0) {
    Write-Output ('BLOCKED|' + (\$missing -join ', '))
  } else {
    Write-Output 'OK'
  }
  exit 0
} catch {
  Write-Output ('ERR:' + \$_.Exception.Message)
  exit 1
}
''';
  }

  /// Checks whether active Windows network profile(s) allow inbound TCP on
  /// [port] or [executablePath].
  static Future<WindowsFirewallStatus> checkHubFirewall({
    required int port,
    String? executablePath,
  }) async {
    if (!_isLiveWindows) return WindowsFirewallStatus.notBlocked;
    final exe = executablePath ?? Platform.resolvedExecutable;
    final script = buildCheckScript(port: port, executablePath: exe);
    final encoded = encodePowerShellCommand(script);
    try {
      final result = await Process.run('powershell.exe', [
        '-NoProfile',
        '-NonInteractive',
        '-ExecutionPolicy',
        'Bypass',
        '-EncodedCommand',
        encoded,
      ]).timeout(const Duration(seconds: 12));
      if (result.exitCode != 0) return WindowsFirewallStatus.notBlocked;
      final out = (result.stdout as String).trim();
      if (out.startsWith('BLOCKED|')) {
        return WindowsFirewallStatus(
          isBlockedOnActiveProfile: true,
          activeCategoriesLabel: out.substring('BLOCKED|'.length).trim(),
        );
      }
      return WindowsFirewallStatus.notBlocked;
    } catch (_) {
      return WindowsFirewallStatus.notBlocked;
    }
  }

  /// Requests standard Windows UAC elevation to allow inbound TCP [port] and
  /// [executablePath] across `Private`, `Public`, and `Domain` profiles,
  /// returning a detailed error message on failure.
  static Future<WindowsFirewallAllowResult> requestAllowFirewallWithDetail({
    required int port,
    String? executablePath,
  }) async {
    if (!_isLiveWindows) {
      return const WindowsFirewallAllowResult(
        allowed: false,
        errorDetail: 'Windows 데스크톱 환경에서만 자동 허용을 실행할 수 있습니다.',
      );
    }
    final exe = executablePath ?? Platform.resolvedExecutable;
    final resultFile = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}'
      'tday_fw_${DateTime.now().microsecondsSinceEpoch}.txt',
    );
    final allowScript = buildAllowScript(
      port: port,
      executablePath: exe,
      resultFilePath: resultFile.path,
    );
    final innerB64 = encodePowerShellCommand(allowScript);
    final outerScript =
        '''
\$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (\$isAdmin) {
  & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand '$innerB64'
  exit 0
}
try {
  Start-Process -FilePath 'powershell.exe' -Verb RunAs -Wait -WindowStyle Hidden -ArgumentList '-NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand $innerB64'
  exit 0
} catch {
  exit 1
}
''';
    final outerB64 = encodePowerShellCommand(outerScript);
    try {
      await Process.run('powershell.exe', [
        '-NoProfile',
        '-NonInteractive',
        '-ExecutionPolicy',
        'Bypass',
        '-EncodedCommand',
        outerB64,
      ]).timeout(const Duration(seconds: 45));

      String? raw;
      if (await resultFile.exists()) {
        raw = (await resultFile.readAsString()).trim();
      }
      if (raw == null || raw.isEmpty) {
        return const WindowsFirewallAllowResult(
          allowed: false,
          errorDetail: '관리자 권한(UAC) 승인이 취소되었거나 PowerShell 실행이 차단되었습니다.',
        );
      }
      if (raw.startsWith('ERR:')) {
        return WindowsFirewallAllowResult(
          allowed: false,
          errorDetail: raw.substring('ERR:'.length).trim(),
        );
      }

      var after = await checkHubFirewall(port: port, executablePath: exe);
      if (after.isBlockedOnActiveProfile) {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        after = await checkHubFirewall(port: port, executablePath: exe);
      }
      if (!after.isBlockedOnActiveProfile) {
        return const WindowsFirewallAllowResult(allowed: true);
      }
      final label = after.activeCategoriesLabel.isEmpty
          ? '활성 네트워크'
          : after.activeCategoriesLabel;
      return WindowsFirewallAllowResult(
        allowed: false,
        errorDetail:
            '규칙 등록 후에도 방화벽($label) 차단이 유지됩니다. 아래 버튼으로 Windows 방화벽 설정을 직접 확인해 주세요.',
      );
    } catch (e) {
      return WindowsFirewallAllowResult(
        allowed: false,
        errorDetail: '방화벽 허용 실행 중 오류가 발생했습니다: $e',
      );
    } finally {
      try {
        if (await resultFile.exists()) {
          await resultFile.delete();
        }
      } catch (_) {}
    }
  }

  /// Requests standard Windows UAC elevation to allow inbound TCP [port] and
  /// [executablePath] across `Private`, `Public`, and `Domain` profiles.
  static Future<bool> requestAllowFirewall({
    required int port,
    String? executablePath,
  }) async {
    final result = await requestAllowFirewallWithDetail(
      port: port,
      executablePath: executablePath,
    );
    return result.allowed;
  }

  /// Opens the classic Windows Defender Firewall Control Panel (`firewall.cpl`).
  static Future<bool> openWindowsFirewallControlPanel() async {
    if (!_isLiveWindows) return false;
    try {
      await Process.start('control.exe', const [
        'firewall.cpl',
      ], mode: ProcessStartMode.detached);
      return true;
    } catch (_) {
      return false;
    }
  }
}
