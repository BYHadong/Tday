import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;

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
/// LAN hub using documented `powershell.exe` / `netsh` commands.
class WindowsFirewallHelper {
  const WindowsFirewallHelper._();

  static bool get _isLiveWindows =>
      !kIsWeb &&
      Platform.isWindows &&
      !Platform.environment.containsKey('FLUTTER_TEST');

  /// Checks whether the active Windows network profile(s) (`Private`, `Public`,
  /// `DomainAuthenticated`) allow inbound TCP on [port] or [executablePath].
  static Future<WindowsFirewallStatus> checkHubFirewall({
    required int port,
    String? executablePath,
  }) async {
    if (!_isLiveWindows) return WindowsFirewallStatus.notBlocked;
    final exe = (executablePath ?? Platform.resolvedExecutable).toLowerCase();
    final script = _buildCheckScript(port: port, exeLower: exe);
    try {
      final result = await Process.run('powershell', [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        script,
      ]).timeout(const Duration(seconds: 6));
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

  /// Requests standard Windows UAC elevation to add inbound Allow rules for TCP
  /// [port] and [executablePath] across `Private`, `Public`, and `Domain`.
  static Future<bool> requestAllowFirewall({
    required int port,
    String? executablePath,
  }) async {
    if (!_isLiveWindows) return false;
    final exe = (executablePath ?? Platform.resolvedExecutable).replaceAll(
      "'",
      "''",
    );
    final ruleName = 'Tday LAN Hub (TCP $port)';
    final elevatedCmd =
        "Get-NetFirewallRule -ErrorAction SilentlyContinue | "
        "Where-Object { \$_.DisplayName -eq '$ruleName' -or "
        "((\$_. | Get-NetFirewallApplicationFilter -ErrorAction SilentlyContinue).Program -eq '$exe') } | "
        "Remove-NetFirewallRule -ErrorAction SilentlyContinue; "
        "netsh advfirewall firewall add rule name=\"$ruleName\" dir=in action=allow protocol=TCP localport=$port profile=private,public,domain | Out-Null; "
        "netsh advfirewall firewall add rule name=\"Tday App\" dir=in action=allow program=\"$exe\" profile=private,public,domain | Out-Null";
    try {
      final escaped = elevatedCmd.replaceAll('"', '\\"');
      final res = await Process.run('powershell', [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        'Start-Process powershell -Verb RunAs -Wait -WindowStyle Hidden -ArgumentList \'-NoProfile -NonInteractive -Command "$escaped"\'',
      ]).timeout(const Duration(seconds: 45));
      if (res.exitCode != 0) return false;
      final after = await checkHubFirewall(
        port: port,
        executablePath: executablePath,
      );
      return !after.isBlockedOnActiveProfile;
    } catch (_) {
      return false;
    }
  }

  static String _buildCheckScript({
    required int port,
    required String exeLower,
  }) {
    final escapedExe = exeLower.replaceAll("'", "''");
    return '''
\$profiles = @(Get-NetConnectionProfile -ErrorAction SilentlyContinue | ForEach-Object { \$_.NetworkCategory.ToString() } | Select-Object -Unique)
if (\$profiles.Count -eq 0) { Write-Output "OK"; exit 0 }
\$exe = '$escapedExe'
\$portStr = '$port'
\$rules = @(Get-NetFirewallRule -Enabled True -Direction Inbound -ErrorAction SilentlyContinue)
\$allowedCats = New-Object System.Collections.Generic.HashSet[string]
\$blockedCats = New-Object System.Collections.Generic.HashSet[string]
foreach (\$r in \$rules) {
  \$app = \$r | Get-NetFirewallApplicationFilter -ErrorAction SilentlyContinue
  \$pf = \$r | Get-NetFirewallPortFilter -ErrorAction SilentlyContinue
  \$progMatch = (\$app -ne \$null -and \$app.Program -ne \$null -and \$app.Program.ToLower() -eq \$exe)
  \$portMatch = (\$pf -ne \$null -and \$pf.Protocol -eq 'TCP' -and \$pf.LocalPort -contains \$portStr)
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
}
