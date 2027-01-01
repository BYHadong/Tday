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
      'buildAllowScript uses HNetCfg.FwPolicy2 COM and writes result file',
      () {
        final script = WindowsFirewallHelper.buildAllowScript(
          port: 42817,
          executablePath: r"D:\O'Brien App (테스트)\tday.exe",
          resultFilePath: r'C:\Temp\tday_fw_test.txt',
        );
        expect(script, contains('HNetCfg.FwPolicy2'));
        expect(script, contains('HNetCfg.FWRule'));
        expect(script, contains('Write-FwResult'));
        expect(script, contains(r'C:\Temp\tday_fw_test.txt'));
        expect(script, contains(r"D:\O''Brien App (테스트)\tday.exe"));
        expect(script, contains('delete rule name=all program='));
        expect(script, contains('BlockAllInboundTraffic'));
        expect(script, contains(r'$proto -ne 6 -and $proto -ne 256'));
      },
    );

    test(
      'buildCheckScript uses HNetCfg.FwPolicy2 COM and filters TCP/Any only',
      () {
        final script = WindowsFirewallHelper.buildCheckScript(
          port: 42817,
          executablePath: r'D:\Tday\tday.exe',
        );
        expect(script, contains('HNetCfg.FwPolicy2'));
        expect(script, contains('MpsSvc'));
        expect(script, contains('BlockAllInboundTraffic'));
        expect(script, contains('ExpandEnvironmentVariables'));
        expect(script, contains(r'$proto -ne 6 -and $proto -ne 256'));
        expect(script, isNot(contains('Get-NetFirewallPortFilter')));
      },
    );

    test(
      'generated PowerShell scripts parse with zero syntax errors',
      () async {
        final allowScript = WindowsFirewallHelper.buildAllowScript(
          port: 42817,
          executablePath: r"D:\Tday (테스트)\tday.exe",
          resultFilePath: r'C:\Temp\tday_fw_parse.txt',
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

    test(
      'buildCheckScript executes live on Windows and returns OK or BLOCKED|',
      () async {
        final checkScript = WindowsFirewallHelper.buildCheckScript(
          port: 42817,
          executablePath: r'D:\Tday\tday.exe',
        );
        final b64 = WindowsFirewallHelper.encodePowerShellCommand(checkScript);
        final res = await Process.run('powershell.exe', [
          '-NoProfile',
          '-NonInteractive',
          '-ExecutionPolicy',
          'Bypass',
          '-EncodedCommand',
          b64,
        ]).timeout(const Duration(seconds: 15));
        expect(res.exitCode, 0, reason: '${res.stdout}\n${res.stderr}');
        final out = (res.stdout as String).trim();
        expect(out == 'OK' || out.startsWith('BLOCKED|'), isTrue, reason: out);
      },
      skip: !Platform.isWindows,
    );
  });
}
