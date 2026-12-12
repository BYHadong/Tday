import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tday/core/platform/local_vault_storage_io.dart';
import 'package:tday/core/platform/platform.dart';

void main() {
  group('InMemoryVaultStorage', () {
    test('reads, writes, deletes, and clears JSON values', () async {
      final vault = InMemoryVaultStorage();
      expect(await vault.readJson('state'), isNull);

      await vault.writeJson('state', '{"k":1}');
      expect(await vault.readJson('state'), '{"k":1}');

      await vault.deleteKey('state');
      expect(await vault.readJson('state'), isNull);

      await vault.writeJson('a', '1');
      await vault.clearAll();
      expect(await vault.readJson('a'), isNull);
    });
  });

  group('DesktopEncryptedVaultStorage', () {
    test('persists encrypted .tdaydb file and round-trips JSON', () async {
      final tempDir = await Directory.systemTemp.createTemp('tday_vault_test_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final vaultPath = '${tempDir.path}${Platform.pathSeparator}vault.tdaydb';
      final vault = DesktopEncryptedVaultStorage(
        passphrase: 'test-passphrase',
        vaultFilePath: vaultPath,
      );

      await vault.writeJson('tday_store', '{"activities":[]}');
      final file = File(vaultPath);
      expect(await file.exists(), isTrue);

      final rawBytes = await file.readAsBytes();
      expect(String.fromCharCodes(rawBytes.take(4)), 'TDY1');

      final reloaded = DesktopEncryptedVaultStorage(
        passphrase: 'test-passphrase',
        vaultFilePath: vaultPath,
      );
      expect(await reloaded.readJson('tday_store'), '{"activities":[]}');
    });
  });
}
