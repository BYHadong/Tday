// ignore_for_file: prefer_initializing_formals
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'secret_store.dart';
import 'tday_crypto.dart';

/// Encrypted at-rest PC audio vault (`%APPDATA%\Tday\audio_vault\<chunkId>.opus.enc`).
///
/// Uses [TdayCrypto] (AES-256-GCM) with a random 256-bit key stored in
/// [SecretStore] (Windows DPAPI). Zero hardcoded keys.
class PcAudioVault {
  PcAudioVault({required SecretStore secretStore, Directory? directory})
    : _secretStore = secretStore,
      _directory = directory ?? defaultDirectory();

  final SecretStore _secretStore;
  final Directory _directory;

  static Directory defaultDirectory() {
    final appData = Platform.environment['APPDATA'];
    if (appData != null && appData.isNotEmpty) {
      return Directory(
        '$appData${Platform.pathSeparator}Tday${Platform.pathSeparator}audio_vault',
      );
    }
    return Directory(
      '${Directory.systemTemp.path}${Platform.pathSeparator}tday_audio_vault',
    );
  }

  Future<String> _getOrCreateMasterPassphrase() async {
    final existing = await _secretStore.read(SecretKeys.pcAudioVaultKey);
    if (existing != null && existing.isNotEmpty) return existing;
    final fresh = base64Encode(TdayCrypto.randomBytes(TdayCrypto.keyLength));
    await _secretStore.write(SecretKeys.pcAudioVaultKey, fresh);
    return fresh;
  }

  File _chunkFile(String chunkId) {
    final safe = chunkId.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    return File('${_directory.path}${Platform.pathSeparator}$safe.opus.enc');
  }

  /// Verifies [expectedSha256] (if given) and seals [rawAudioBytes] encrypted on disk.
  Future<String> sealChunk({
    required String chunkId,
    required Uint8List rawAudioBytes,
    String? expectedSha256,
  }) async {
    final actualSha = sha256.convert(rawAudioBytes).toString();
    if (expectedSha256 != null &&
        expectedSha256.isNotEmpty &&
        expectedSha256.toLowerCase() != actualSha.toLowerCase()) {
      throw const FormatException('Audio chunk SHA-256 mismatch');
    }
    if (!await _directory.exists()) {
      await _directory.create(recursive: true);
    }
    final passphrase = await _getOrCreateMasterPassphrase();
    final sealed = TdayCrypto.encryptBytes(
      plaintext: rawAudioBytes,
      passphrase: passphrase,
      iterations: 1000,
    );
    final target = _chunkFile(chunkId);
    final tmp = File('${target.path}.tmp');
    await tmp.writeAsBytes(sealed, flush: true);
    if (await target.exists()) {
      await target.delete();
    }
    await tmp.rename(target.path);
    return actualSha;
  }

  /// Unseals [chunkId] in memory only (never written plaintext to disk).
  Future<Uint8List?> unsealChunkBytes(String chunkId) async {
    final file = _chunkFile(chunkId);
    if (!await file.exists()) return null;
    final passphrase = await _getOrCreateMasterPassphrase();
    final sealed = await file.readAsBytes();
    return TdayCrypto.decryptBytes(
      ciphertext: sealed,
      passphrase: passphrase,
      iterations: 1000,
    );
  }

  Future<bool> hasChunk(String chunkId) => _chunkFile(chunkId).exists();

  Future<List<String>> missingChunkIds(List<String> chunkIds) async {
    final missing = <String>[];
    for (final id in chunkIds) {
      if (!await hasChunk(id)) {
        missing.add(id);
      }
    }
    return missing;
  }

  Future<void> purgeChunk(String chunkId) async {
    final file = _chunkFile(chunkId);
    if (await file.exists()) {
      await file.delete();
    }
  }
}

final pcAudioVaultProvider = Provider<PcAudioVault>(
  (ref) => PcAudioVault(secretStore: ref.watch(secretStoreProvider)),
);
