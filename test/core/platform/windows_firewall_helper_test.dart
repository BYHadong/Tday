import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tday/core/platform/windows_firewall_helper.dart';

void main() {
  group('WindowsFirewallHelper', () {
    test(
      'encodePowerShellCommand round-trips UTF-16LE including Korean paths',
      () {
        const sample = r"Write-Output 'D:\내 앱 (Tday)\tday.exe'";
        final encoded = WindowsFirewallHelper.encodePowerShellCommand(sample);
        final bytes = base64Decode(encoded);
        final decodedUnits = <int>[
          for (var i = 0; i < bytes.length; i += 2)
            bytes[i] | (bytes[i + 1] << 8),
        ];
        expect(String.fromCharCodes(decodedUnits), sample);
      },
    );

    test(
      'buildAllowScript escapes single quotes and removes conflicting rules',
      () {
        final script = WindowsFirewallHelper.buildAllowScript(
          port: 42817,
          executablePath: r"D:\O'Brien App (테스트)\tday.exe",
        );
        expect(script, isNot(contains(r'$_. |')));
        expect(script, contains(r"D:\O''Brien App (테스트)\tday.exe"));
        expect(script, contains('delete rule name=all dir=in program='));
        expect(script, contains('localport=42817 profile=any'));
      },
    );

    test(
      'buildCheckScript avoids per-rule WMI loops and normalizes Domain',
      () {
        final script = WindowsFirewallHelper.buildCheckScript(
          port: 42817,
          executablePath: r'D:\Tday\tday.exe',
        );
        expect(script, isNot(contains(r'$_. |')));
        expect(
          script,
          contains("if (\$cat -eq 'DomainAuthenticated') { 'Domain' }"),
        );
        expect(script, contains('ExpandEnvironmentVariables'));
        expect(script, contains(r'Get-NetFirewallRule -Name @($matchedIds)'));
        expect(script, contains(r'$_.Protocol -eq'));
      },
    );

    test(
      'generated PowerShell scripts parse with zero syntax errors',
      () async {
        final allowScript = WindowsFirewallHelper.buildAllowScript(
          port: 42817,
          executablePath: r"D:\Tday (테스트)\tday.exe",
        );
        final checkScript = WindowsFirewallHelper.buildCheckScript(
          port: 42817,
          executablePath: r"D:\Tday (테스트)\tday.exe",
        );
        for (final candidate in [allowScript, checkScript]) {
          final b64 = WindowsFirewallHelper.encodePowerShellCommand(candidate);
          final parseCmd =
              '''
\$bytes = [Convert]::FromBase64String('$b64')
\$code = [Text.Encoding]::Unicode.GetString(\$bytes)
\$tokens = \$null
\$errors = \$null
[void][System.Management.Automation.Language.Parser]::ParseInput(\$code, [ref]\$tokens, [ref]\$errors)
if (\$errors.Count -gt 0) {
  \$errors | ForEach-Object { Write-Error \$_.Message }
  exit 1
}
Write-Output 'PARSE_OK'
''';
          final parseB64 = WindowsFirewallHelper.encodePowerShellCommand(
            parseCmd,
          );
          final res = await Process.run('powershell.exe', [
            '-NoProfile',
            '-NonInteractive',
            '-EncodedCommand',
            parseB64,
          ]);
          expect(res.exitCode, 0, reason: '${res.stdout}\n${res.stderr}');
          expect((res.stdout as String).trim(), 'PARSE_OK');
        }
      },
      skip: !Platform.isWindows,
    );
  });
}
