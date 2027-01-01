import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/card_statement_models.dart';

/// User-facing exception thrown when on-device OCR cannot complete.
class StatementOcrException implements Exception {
  const StatementOcrException(this.message, {this.code = 'OCR_ERROR'});

  final String message;
  final String code;

  @override
  String toString() => message;
}

/// Platform abstraction for 100% on-device OCR and CP949/UTF-8 text decoding.
abstract class StatementOcrService {
  /// Recognizes text with bounding boxes from encoded image bytes (PNG/JPEG/WebP).
  Future<OcrDocumentResult> recognizeImage(Uint8List imageBytes);

  /// Decodes raw spreadsheet/CSV bytes (UTF-8/UTF-16/CP949) into a Dart String.
  Future<String> decodeTextBytes(Uint8List rawBytes);
}

/// [StatementOcrService] backed by `com.byhadong.tday/storage` on Windows and Android.
class MethodChannelStatementOcrService implements StatementOcrService {
  const MethodChannelStatementOcrService({
    MethodChannel channel = const MethodChannel(channelName),
  }) : _channel = channel; // ignore: prefer_initializing_formals

  static const String channelName = 'com.byhadong.tday/storage';
  final MethodChannel _channel;

  @override
  Future<OcrDocumentResult> recognizeImage(Uint8List imageBytes) async {
    if (imageBytes.isEmpty) {
      return OcrDocumentResult.empty;
    }
    try {
      final result = await _channel.invokeMapMethod<Object?, Object?>(
        'recognizeImageOcr',
        {'bytes': imageBytes},
      );
      if (result == null) {
        return OcrDocumentResult.empty;
      }
      return OcrDocumentResult.fromPlatformMap(result);
    } on MissingPluginException {
      throw const StatementOcrException(
        '이 기기에서는 온디바이스 OCR 기능을 사용할 수 없습니다. 엑셀·CSV 또는 텍스트 붙여넣기를 이용해 주세요.',
        code: 'UNSUPPORTED_PLATFORM',
      );
    } on PlatformException catch (e) {
      final friendly = (e.message != null && e.message!.trim().isNotEmpty)
          ? e.message!.trim()
          : '이미지에서 텍스트를 인식하지 못했습니다.';
      throw StatementOcrException(friendly, code: e.code);
    }
  }

  @override
  Future<String> decodeTextBytes(Uint8List rawBytes) async {
    if (rawBytes.isEmpty) return '';
    try {
      final decoded = await _channel.invokeMethod<String>('decodeTextBytes', {
        'bytes': rawBytes,
      });
      if (decoded != null) return decoded;
    } on MissingPluginException {
      // Fall through to pure-Dart UTF-8 fallback in headless tests.
    } on PlatformException {
      // Fall through to pure-Dart UTF-8 fallback.
    }
    return utf8.decode(rawBytes, allowMalformed: true);
  }
}

/// Riverpod provider for [StatementOcrService].
final statementOcrServiceProvider = Provider<StatementOcrService>(
  (ref) => const MethodChannelStatementOcrService(),
);
