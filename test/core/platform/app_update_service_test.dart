import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tday/core/domain/system_models.dart';
import 'package:tday/core/platform/app_update_service.dart';

void main() {
  group('AppUpdateService', () {
    test(
      'compareVersions handles prefixes, build metadata, and multi-digit',
      () {
        expect(AppUpdateService.compareVersions('0.2.6', '0.2.7'), lessThan(0));
        expect(AppUpdateService.compareVersions('v0.2.7', '0.2.7+10073'), 0);
        expect(
          AppUpdateService.compareVersions('0.10.0', '0.2.9'),
          greaterThan(0),
        );
        expect(
          AppUpdateService.compareVersions('v1.0.0', '0.99.99'),
          greaterThan(0),
        );
      },
    );

    test(
      'checkLatestRelease parses Windows EXE, Android APK, and Wear APK',
      () async {
        final client = MockClient((req) async {
          expect(req.url.toString(), AppUpdateService.latestReleaseApiUrl);
          return http.Response(
            jsonEncode({
              'tag_name': 'v0.2.8',
              'html_url':
                  'https://github.com/BYHadong/Tday/releases/tag/v0.2.8',
              'body': '업데이트 노트',
              'assets': [
                {
                  'name': 'Tday-windows-setup-v0.2.8.exe',
                  'browser_download_url':
                      'https://example.com/Tday-windows-setup-v0.2.8.exe',
                  'digest': 'sha256:abcdef1234',
                },
                {
                  'name': 'Tday-android-v0.2.8.apk',
                  'browser_download_url':
                      'https://example.com/Tday-android-v0.2.8.apk',
                  'digest': 'sha256:123456abcd',
                },
                {
                  'name': 'Tday-wear-v0.1.2.apk',
                  'browser_download_url':
                      'https://example.com/Tday-wear-v0.1.2.apk',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        });

        final service = AppUpdateService(
          client: client,
          currentVersion: '0.2.7',
        );
        final res = await service.checkLatestRelease();
        expect(res.hasUpdate, isTrue);
        expect(res.latestTag, 'v0.2.8');
        expect(res.windowsSetupUrl, contains('Tday-windows-setup-v0.2.8.exe'));
        expect(res.windowsSetupSha256, 'abcdef1234');
        expect(res.androidApkUrl, contains('Tday-android-v0.2.8.apk'));
        expect(res.androidApkSha256, '123456abcd');
        expect(res.wearVersion, 'v0.1.2');
        expect(res.wearApkUrl, contains('Tday-wear-v0.1.2.apk'));
      },
    );

    test('AppSettings.lastSeenAppVersion round-trips JSON', () {
      const s = AppSettings(lastSeenAppVersion: '0.2.7');
      final restored = AppSettings.fromJson(s.toJson());
      expect(restored.lastSeenAppVersion, '0.2.7');
    });
  });
}
