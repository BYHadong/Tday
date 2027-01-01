import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

/// Current app version baked in by `tool/release.ps1` via `--dart-define`.
const String kTdayAppVersion = String.fromEnvironment(
  'TDAY_APP_VERSION',
  defaultValue: '0.2.12',
);

/// Current Wear OS companion version paired with this release.
const String kTdayWearVersion = '0.1.2';

/// Error thrown when checking, verifying, or downloading an app update fails.
class AppUpdateException implements Exception {
  const AppUpdateException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Metadata parsed from the latest GitHub Release for in-app update prompts.
class AppUpdateCheckResult {
  const AppUpdateCheckResult({
    required this.currentVersion,
    required this.latestTag,
    required this.hasUpdate,
    required this.releasePageUrl,
    this.windowsSetupUrl,
    this.windowsSetupSha256,
    this.androidApkUrl,
    this.androidApkSha256,
    this.wearVersion,
    this.wearApkUrl,
    this.releaseNotes = '',
  });

  final String currentVersion;
  final String latestTag;
  final bool hasUpdate;
  final String releasePageUrl;
  final String? windowsSetupUrl;
  final String? windowsSetupSha256;
  final String? androidApkUrl;
  final String? androidApkSha256;
  final String? wearVersion;
  final String? wearApkUrl;
  final String releaseNotes;
}

/// Privacy-respecting manual update checker & platform-aware updater.
///
/// Never phones home automatically at startup (preserves 0% default outbound
/// network traffic). When the user clicks **"업데이트 확인"** in Settings:
/// - **Windows**: downloads the self-contained setup `.exe`, verifies SHA-256,
///   and launches it silently (`/S`) so the previous version is cleanly wiped
///   while `%APPDATA%\Tday` data stays intact.
/// - **Android (Play Store)**: opens Google Play Store so Play manages the
///   in-place update cleanly (zero `REQUEST_INSTALL_PACKAGES` permission).
/// - **Android (sideloaded APK)**: opens the latest GitHub Release APK link
///   so Android's system package installer upgrades in-place.
class AppUpdateService {
  AppUpdateService({http.Client? client, String? currentVersion})
    : _client = client ?? http.Client(),
      _ownsClient = client == null,
      currentVersion = currentVersion ?? kTdayAppVersion;

  static const String latestReleaseApiUrl =
      'https://api.github.com/repos/BYHadong/Tday/releases/latest';
  static const String defaultReleasesPageUrl =
      'https://github.com/BYHadong/Tday/releases/latest';
  static const String playStoreMarketUrl =
      'market://details?id=com.byhadong.tday';
  static const String playStoreWebUrl =
      'https://play.google.com/store/apps/details?id=com.byhadong.tday';

  final http.Client _client;
  final bool _ownsClient;
  final String currentVersion;

  void dispose() {
    if (_ownsClient) _client.close();
  }

  /// Compares semantic versions (`v0.2.7+10073` vs `0.2.6`).
  /// Returns `< 0` if `a < b`, `0` if equal, `> 0` if `a > b`.
  static int compareVersions(String a, String b) {
    final pa = _parseSegments(a);
    final pb = _parseSegments(b);
    final len = pa.length > pb.length ? pa.length : pb.length;
    for (var i = 0; i < len; i++) {
      final va = i < pa.length ? pa[i] : 0;
      final vb = i < pb.length ? pb[i] : 0;
      if (va != vb) return va.compareTo(vb);
    }
    return 0;
  }

  static List<int> _parseSegments(String raw) {
    var clean = raw.trim();
    if (clean.startsWith('v') || clean.startsWith('V')) {
      clean = clean.substring(1);
    }
    final plusIdx = clean.indexOf('+');
    if (plusIdx >= 0) clean = clean.substring(0, plusIdx);
    final dashIdx = clean.indexOf('-');
    if (dashIdx >= 0) clean = clean.substring(0, dashIdx);
    return clean
        .split('.')
        .map((part) => int.tryParse(part.trim()) ?? 0)
        .toList(growable: false);
  }

  static String? _stripShaPrefix(Object? digest) {
    if (digest is! String || digest.trim().isEmpty) return null;
    return digest.trim().replaceFirst(
      RegExp(r'^sha256:', caseSensitive: false),
      '',
    );
  }

  /// Checks GitHub Releases for a newer Tday release.
  Future<AppUpdateCheckResult> checkLatestRelease() async {
    final http.Response res;
    try {
      res = await _client
          .get(
            Uri.parse(latestReleaseApiUrl),
            headers: const {'Accept': 'application/vnd.github+json'},
          )
          .timeout(const Duration(seconds: 10));
    } catch (e) {
      throw AppUpdateException('업데이트 서버에 연결하지 못했습니다: $e');
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw AppUpdateException('업데이트 정보를 불러오지 못했습니다 (HTTP ${res.statusCode}).');
    }
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    if (decoded is! Map<String, Object?>) {
      throw const AppUpdateException('업데이트 응답 형식이 올바르지 않습니다.');
    }

    final latestTag = (decoded['tag_name'] as String? ?? '').trim();
    final pageUrl = (decoded['html_url'] as String? ?? defaultReleasesPageUrl)
        .trim();
    final notes = (decoded['body'] as String? ?? '').trim();
    final assetsRaw = decoded['assets'];

    String? winUrl;
    String? winSha;
    String? androidUrl;
    String? androidSha;
    String? wearVer;
    String? wearUrl;

    if (assetsRaw is List) {
      for (final raw in assetsRaw.whereType<Map<String, Object?>>()) {
        final name = (raw['name'] as String? ?? '').trim();
        final url = (raw['browser_download_url'] as String? ?? '').trim();
        if (url.isEmpty) continue;
        final sha = _stripShaPrefix(raw['digest']);
        final lower = name.toLowerCase();
        if (lower.contains('windows') && lower.endsWith('.exe')) {
          winUrl = url;
          winSha = sha;
        } else if (lower.contains('wear') && lower.endsWith('.apk')) {
          wearUrl = url;
          final m = RegExp(
            r'v\d+\.\d+\.\d+',
            caseSensitive: false,
          ).firstMatch(name);
          wearVer = m?.group(0);
        } else if (lower.contains('android') && lower.endsWith('.apk')) {
          androidUrl = url;
          androidSha = sha;
        }
      }
    }

    return AppUpdateCheckResult(
      currentVersion: currentVersion,
      latestTag: latestTag.isEmpty ? 'v$currentVersion' : latestTag,
      hasUpdate:
          latestTag.isNotEmpty &&
          compareVersions(latestTag, currentVersion) > 0,
      releasePageUrl: pageUrl,
      windowsSetupUrl: winUrl,
      windowsSetupSha256: winSha,
      androidApkUrl: androidUrl,
      androidApkSha256: androidSha,
      wearVersion: wearVer,
      wearApkUrl: wearUrl,
      releaseNotes: notes,
    );
  }

  /// Downloads the Windows setup `.exe`, verifies SHA-256 (when provided), and
  /// launches it in silent upgrade mode so the previous version is cleaned up.
  Future<String> downloadAndRunWindowsInstaller(
    AppUpdateCheckResult info, {
    void Function(double progress)? onProgress,
  }) async {
    if (kIsWeb || !Platform.isWindows) {
      throw const AppUpdateException('Windows 환경에서만 자동 설치를 지원합니다.');
    }
    final url = info.windowsSetupUrl;
    if (url == null || url.isEmpty) {
      throw const AppUpdateException('Windows 설치 파일(.exe)을 찾을 수 없습니다.');
    }

    final req = http.Request('GET', Uri.parse(url));
    final streamed = await _client
        .send(req)
        .timeout(const Duration(minutes: 3));
    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      throw AppUpdateException(
        '설치 파일을 다운로드하지 못했습니다 (HTTP ${streamed.statusCode}).',
      );
    }

    final total = streamed.contentLength ?? 0;
    final safeTag = info.latestTag.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '');
    final targetPath =
        '${Directory.systemTemp.path}\\Tday-windows-setup-$safeTag.exe';
    final file = File(targetPath);
    final sink = file.openWrite();
    final bytesBuffer = BytesBuilder(copy: false);
    var received = 0;

    try {
      await for (final chunk in streamed.stream) {
        sink.add(chunk);
        bytesBuffer.add(chunk);
        received += chunk.length;
        if (total > 0 && onProgress != null) {
          onProgress((received / total).clamp(0.0, 1.0));
        }
      }
      await sink.flush();
    } finally {
      await sink.close();
    }

    final expectedSha = info.windowsSetupSha256?.toLowerCase();
    if (expectedSha != null && expectedSha.isNotEmpty) {
      final actualSha = sha256
          .convert(bytesBuffer.takeBytes())
          .toString()
          .toLowerCase();
      if (actualSha != expectedSha) {
        try {
          await file.delete();
        } catch (_) {}
        throw const AppUpdateException('설치 파일 SHA-256 무결성 검증에 실패했습니다.');
      }
    }

    final escaped = targetPath.replaceAll("'", "''");
    await Process.start('powershell.exe', [
      '-NoProfile',
      '-WindowStyle',
      'Hidden',
      '-Command',
      "Start-Process -FilePath '$escaped' -ArgumentList '/S' -Verb RunAs",
    ], mode: ProcessStartMode.detached);
    return targetPath;
  }

  /// Opens Google Play Store (Play-installed app) or latest GitHub APK download
  /// URL (sideloaded app) so Android performs a safe in-place OS upgrade.
  Future<bool> triggerAndroidUpdate(
    AppUpdateCheckResult info, {
    required bool isPlayStoreInstall,
  }) async {
    if (isPlayStoreInstall) {
      final marketUri = Uri.parse(playStoreMarketUrl);
      if (await canLaunchUrl(marketUri)) {
        return launchUrl(marketUri, mode: LaunchMode.externalApplication);
      }
      return launchUrl(
        Uri.parse(playStoreWebUrl),
        mode: LaunchMode.externalApplication,
      );
    }
    final apkUrl = info.androidApkUrl ?? info.releasePageUrl;
    return launchUrl(Uri.parse(apkUrl), mode: LaunchMode.externalApplication);
  }
}

final appUpdateServiceProvider = Provider<AppUpdateService>((ref) {
  final service = AppUpdateService();
  ref.onDispose(service.dispose);
  return service;
});
