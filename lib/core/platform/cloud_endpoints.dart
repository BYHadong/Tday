import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const String _fakeCloudEnv = String.fromEnvironment('TDAY_FAKE_CLOUD');

/// Base URLs for external cloud services, with debug-only fake-cloud routing
/// when `--dart-define=TDAY_FAKE_CLOUD=http://127.0.0.1:<port>` is set.
class CloudEndpoints {
  const CloudEndpoints({
    required this.googleAuthEndpoint,
    required this.googleTokenEndpoint,
    required this.googleRevokeEndpoint,
    required this.googleApisBase,
    required this.gmailBase,
    required this.msAuthorizeEndpoint,
    required this.msTokenEndpoint,
    required this.msGraphBase,
    required this.openAiBase,
    required this.geminiBase,
    required this.anthropicBase,
    required this.isFake,
  });

  factory CloudEndpoints.fromEnvironment() {
    final trimmed = _fakeCloudEnv.trim();
    if (kDebugMode && trimmed.isNotEmpty) {
      final base = trimmed.endsWith('/')
          ? trimmed.substring(0, trimmed.length - 1)
          : trimmed;
      return CloudEndpoints(
        googleAuthEndpoint: '$base/google-oauth/auth',
        googleTokenEndpoint: '$base/google-oauth/token',
        googleRevokeEndpoint: '$base/google-oauth/revoke',
        googleApisBase: '$base/googleapis',
        gmailBase: '$base/gmail',
        msAuthorizeEndpoint: '$base/ms-login/authorize',
        msTokenEndpoint: '$base/ms-login/token',
        msGraphBase: '$base/graph',
        openAiBase: '$base/openai',
        geminiBase: '$base/gemini',
        anthropicBase: '$base/anthropic',
        isFake: true,
      );
    }
    return const CloudEndpoints.production();
  }

  const CloudEndpoints.production()
    : googleAuthEndpoint = 'https://accounts.google.com/o/oauth2/v2/auth',
      googleTokenEndpoint = 'https://oauth2.googleapis.com/token',
      googleRevokeEndpoint = 'https://oauth2.googleapis.com/revoke',
      googleApisBase = 'https://www.googleapis.com',
      gmailBase = 'https://gmail.googleapis.com',
      msAuthorizeEndpoint =
          'https://login.microsoftonline.com/common/oauth2/v2.0/authorize',
      msTokenEndpoint =
          'https://login.microsoftonline.com/common/oauth2/v2.0/token',
      msGraphBase = 'https://graph.microsoft.com/v1.0',
      openAiBase = 'https://api.openai.com',
      geminiBase = 'https://generativelanguage.googleapis.com',
      anthropicBase = 'https://api.anthropic.com',
      isFake = false;

  final String googleAuthEndpoint;
  final String googleTokenEndpoint;
  final String googleRevokeEndpoint;
  final String googleApisBase;
  final String gmailBase;
  final String msAuthorizeEndpoint;
  final String msTokenEndpoint;
  final String msGraphBase;
  final String openAiBase;
  final String geminiBase;
  final String anthropicBase;
  final bool isFake;
}

final cloudEndpointsProvider = Provider<CloudEndpoints>(
  (ref) => CloudEndpoints.fromEnvironment(),
);
