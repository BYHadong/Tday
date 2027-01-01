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

/// Inspects and updates Windows Defender Firewall inbound rules for the Tday
/// LAN hub using UTF-16LE `-EncodedCommand` PowerShell and `netsh.exe`.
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

  /// Builds the elevated PowerShell script that removes conflicting rules and
  /// adds inbound Allow rules for TCP [port] and [executablePath] on all profiles.
  @visibleForTesting
  static String buildAllowScript({
    required int port,
    required String executablePath,
  }) {
    final ruleName = 'Tday LAN Hub (TCP $port)';
    final escapedExe = executablePath.replaceAll("'", "''");
    final escapedRuleName = ruleName.replaceAll("'", "''");
    return '''
\$ErrorActionPreference = 'Continue'
\$exe = '$escapedExe'
\$ruleName = '$escapedRuleName'
& netsh.exe advfirewall firewall delete rule name="\$ruleName" *> \$null
& netsh.exe advfirewall firewall delete rule name="Tday App" *> \$null
& netsh.exe advfirewall firewall delete rule name=all dir=in program="\$exe" *> \$null
& netsh.exe advfirewall firewall delete rule name=all dir=in protocol=TCP localport=$port *> \$null
& netsh.exe advfirewall firewall add rule name="\$ruleName" dir=in action=allow protocol=TCP localport=$port profile=any | Out-Null
\$rc1 = \$LASTEXITCODE
& netsh.exe advfirewall firewall add rule name="Tday App" dir=in action=allow program="\$exe" profile=any | Out-Null
\$rc2 = \$LASTEXITCODE
if (\$rc1 -ne 0 -and \$rc2 -ne 0) { exit 1 }
exit 0
''';
  }

  /// Builds a fast bulk PowerShell check script avoiding per-rule WMI loops.
  @visibleForTesting
  static String buildCheckScript({
    required int port,
    required String executablePath,
  }) {
    final escapedExe = executablePath.toLowerCase().replaceAll("'", "''");
    return '''
\$rawProfiles = @(Get-NetConnectionProfile -ErrorAction SilentlyContinue | Where-Object { \$_.IPv4Connectivity -ne 'Disconnected' -or \$_.IPv6Connectivity -ne 'Disconnected' })
if (\$rawProfiles.Count -eq 0) {
  \$rawProfiles = @(Get-NetConnectionProfile -ErrorAction SilentlyContinue)
}
\$profiles = @(\$rawProfiles | ForEach-Object {
  \$cat = \$_.NetworkCategory.ToString()
  if (\$cat -eq 'DomainAuthenticated') { 'Domain' } else { \$cat }
} | Select-Object -Unique)
if (\$profiles.Count -eq 0) { Write-Output "OK"; exit 0 }

\$exe = '$escapedExe'
\$portStr = '$port'
\$matchedIds = New-Object System.Collections.Generic.HashSet[string]

\$appFilters = @(Get-NetFirewallApplicationFilter -ErrorAction SilentlyContinue | Where-Object {
  \$_.Program -and \$_.Program -ne 'Any' -and ([Environment]::ExpandEnvironmentVariables(\$_.Program)).ToLower() -eq \$exe
})
foreach (\$af in \$appFilters) {
  if (\$af.InstanceID) { [void]\$matchedIds.Add(\$af.InstanceID) }
}

\$portFilters = @(Get-NetFirewallPortFilter -ErrorAction SilentlyContinue | Where-Object {
  \$_.Protocol -eq 'TCP' -and \$_.LocalPort -contains \$portStr
})
foreach (\$pf in \$portFilters) {
  if (\$pf.InstanceID) { [void]\$matchedIds.Add(\$pf.InstanceID) }
}

if (\$matchedIds.Count -eq 0) {
  Write-Output ("BLOCKED|" + (\$profiles -join ', '))
  exit 0
}

\$rules = @(Get-NetFirewallRule -Name @(\$matchedIds) -ErrorAction SilentlyContinue | Where-Object {
  \$_.Enabled.ToString() -eq 'True' -and \$_.Direction.ToString() -eq 'Inbound'
})
\$allowedCats = New-Object System.Collections.Generic.HashSet[string]
\$blockedCats = New-Object System.Collections.Generic.HashSet[string]

\$appMap = @{}
foreach (\$af in \$appFilters) { if (\$af.InstanceID) { \$appMap[\$af.InstanceID] = \$af } }
\$portMap = @{}
foreach (\$pf in \$portFilters) { if (\$pf.InstanceID) { \$portMap[\$pf.InstanceID] = \$pf } }

foreach (\$r in \$rules) {
  \$id = \$r.Name
  \$progMatch = \$appMap.ContainsKey(\$id)
  \$portMatch = \$portMap.ContainsKey(\$id)
  if (-not \$progMatch -and -not \$portMatch) { continue }
  \$profText = \$r.Profile.ToString()
  foreach (\$cat in \$profiles) {
    if (\$profText -eq 'Any' -or \$profText -match \$cat) {
      if (\$r.Action.ToString() -eq 'Block') { [void]\$blockedCats.Add(\$cat) }
      elseif (\$r.Action.ToString() -eq 'Allow') { [void]\$allowedCats.Add(\$cat) }
    }
  }
}

\$missing = @(\$profiles | Where-Object { \$blockedCats.Contains(\$_) -or -not \$allowedCats.Contains(\$_) })
if (\$missing.Count -gt 0) {
  Write-Output ("BLOCKED|" + (\$missing -join ', '))
} else {
  Write-Output "OK"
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
  /// [executablePath] across `Private`, `Public`, and `Domain` profiles.
  static Future<bool> requestAllowFirewall({
    required int port,
    String? executablePath,
  }) async {
    if (!_isLiveWindows) return false;
    final exe = executablePath ?? Platform.resolvedExecutable;
    final allowScript = buildAllowScript(port: port, executablePath: exe);
    final innerB64 = encodePowerShellCommand(allowScript);
    final outerScript =
        '''
\$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (\$isAdmin) {
  & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand '$innerB64'
  exit \$LASTEXITCODE
}
\$p = Start-Process -FilePath 'powershell.exe' -Verb RunAs -Wait -PassThru -WindowStyle Hidden -ArgumentList '-NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand $innerB64'
if (\$null -eq \$p) { exit 1 }
exit \$p.ExitCode
''';
    final outerB64 = encodePowerShellCommand(outerScript);
    try {
      final res = await Process.run('powershell.exe', [
        '-NoProfile',
        '-NonInteractive',
        '-ExecutionPolicy',
        'Bypass',
        '-EncodedCommand',
        outerB64,
      ]).timeout(const Duration(seconds: 45));
      if (res.exitCode != 0) return false;
      var after = await checkHubFirewall(port: port, executablePath: exe);
      if (after.isBlockedOnActiveProfile) {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        after = await checkHubFirewall(port: port, executablePath: exe);
      }
      return !after.isBlockedOnActiveProfile;
    } catch (_) {
      return false;
    }
  }
}
