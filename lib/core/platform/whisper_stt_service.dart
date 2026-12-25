import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

const int kTdayDefaultWhisperPort = 42818;

/// Single transcribed segment returned by local `whisper-server`.
class WhisperSegment {
  const WhisperSegment({
    required this.startMs,
    required this.endMs,
    required this.text,
    this.avgLogProb = 0.0,
    this.noSpeechProb = 0.0,
  });

  final int startMs;
  final int endMs;
  final String text;
  final double avgLogProb;
  final double noSpeechProb;
}

/// Result of a local STT transcription attempt.
class WhisperTranscriptionResult {
  const WhisperTranscriptionResult({
    required this.isAvailable,
    required this.segments,
  });

  /// `false` when `:42818` is offline/unreachable (Priority 1 keeps raw audio).
  final bool isAvailable;
  final List<WhisperSegment> segments;

  String get fullText => segments.map((s) => s.text).join(' ').trim();
}

/// Client for local `whisper.cpp` HTTP server (`127.0.0.1:42818`) with
/// `/inference` + `/v1/audio/transcriptions` fallback and Korean hallucination filtering.
class WhisperSttService {
  WhisperSttService({
    http.Client? client,
    this.baseUrl = 'http://127.0.0.1:$kTdayDefaultWhisperPort',
    this.timeout = const Duration(seconds: 60),
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final String baseUrl;
  final Duration timeout;

  static const List<String> _koreanHallucinations = [
    '구독과 좋아요',
    '시청해 주셔서 감사합니다',
    '시청해주셔서 감사합니다',
    '자막 제공',
  ];

  /// Fast reachability check for the local Whisper HTTP server (`:42818`).
  Future<bool> checkSttServerOnline({
    Duration probeTimeout = const Duration(seconds: 2),
  }) async {
    try {
      final res = await _client
          .get(Uri.parse('$baseUrl/health'))
          .timeout(probeTimeout);
      return res.statusCode >= 200 && res.statusCode < 500;
    } on Object {
      return false;
    }
  }

  /// Transcribes [audioBytes] (`Ogg/Opus` or `WAV`) via local `whisper-server`.
  Future<WhisperTranscriptionResult> transcribe({
    required Uint8List audioBytes,
    String filename = 'chunk.opus',
  }) async {
    try {
      var res = await _postMultipart(
        Uri.parse('$baseUrl/inference'),
        audioBytes: audioBytes,
        filename: filename,
        includeOpenAiModel: false,
      );
      if (res.statusCode == 404) {
        res = await _postMultipart(
          Uri.parse('$baseUrl/v1/audio/transcriptions'),
          audioBytes: audioBytes,
          filename: filename,
          includeOpenAiModel: true,
        );
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return const WhisperTranscriptionResult(
          isAvailable: false,
          segments: [],
        );
      }
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is! Map<String, Object?>) {
        return const WhisperTranscriptionResult(
          isAvailable: true,
          segments: [],
        );
      }
      return WhisperTranscriptionResult(
        isAvailable: true,
        segments: _parseAndFilterSegments(decoded),
      );
    } on Object {
      return const WhisperTranscriptionResult(isAvailable: false, segments: []);
    }
  }

  Future<http.Response> _postMultipart(
    Uri uri, {
    required Uint8List audioBytes,
    required String filename,
    required bool includeOpenAiModel,
  }) async {
    final req = http.MultipartRequest('POST', uri)
      ..fields['response_format'] = 'verbose_json'
      ..fields['language'] = 'ko';
    if (includeOpenAiModel) {
      req.fields['model'] = 'whisper-1';
    }
    req.files.add(
      http.MultipartFile.fromBytes('file', audioBytes, filename: filename),
    );
    final streamed = await _client.send(req).timeout(timeout);
    return http.Response.fromStream(streamed);
  }

  static List<WhisperSegment> _parseAndFilterSegments(
    Map<String, Object?> json,
  ) {
    final rawSegs = json['segments'];
    final out = <WhisperSegment>[];
    if (rawSegs is List) {
      for (final item in rawSegs.whereType<Map<String, Object?>>()) {
        final noSpeech = (item['no_speech_prob'] as num?)?.toDouble() ?? 0.0;
        if (noSpeech > 0.6) continue;
        final text = (item['text'] as String? ?? '').trim();
        if (_isHallucination(text)) continue;
        final startSec = (item['start'] as num?)?.toDouble() ?? 0.0;
        final endSec = (item['end'] as num?)?.toDouble() ?? 0.0;
        out.add(
          WhisperSegment(
            startMs: (startSec * 1000).round(),
            endMs: (endSec * 1000).round(),
            text: text,
            avgLogProb: (item['avg_logprob'] as num?)?.toDouble() ?? 0.0,
            noSpeechProb: noSpeech,
          ),
        );
      }
      return out;
    }
    final topText = (json['text'] as String? ?? '').trim();
    if (!_isHallucination(topText)) {
      out.add(WhisperSegment(startMs: 0, endMs: 0, text: topText));
    }
    return out;
  }

  static bool _isHallucination(String text) {
    if (text.isEmpty) return true;
    for (final phrase in _koreanHallucinations) {
      if (text.contains(phrase)) return true;
    }
    return false;
  }
}

final whisperSttServiceProvider = Provider<WhisperSttService>(
  (ref) => WhisperSttService(),
);
