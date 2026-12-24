import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tday/core/logging/structured_file_logger.dart';

void main() {
  final lineRegex = RegExp(
    r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.\d{4} >> "[^"]+" >> ".*"$',
  );

  test(
    'formatLine matches exact .ffff spec and escapes single-line fields',
    () {
      final ts = DateTime(2026, 12, 24, 9, 5, 3, 123, 400);
      final line = StructuredFileLogger.formatLine(
        ts,
        'parse"Order\\Fn',
        'line1\nline2\r"quoted" \\path',
      );
      expect(line, startsWith('2026-12-24 09:05:03.1234 >> '));
      expect(line.contains('\n'), isFalse);
      expect(line.contains('\r'), isFalse);
      expect(line, contains(r'\"quoted\" \\path'));
    },
  );

  test('maskSecrets redacts tokens, passwords, and API keys', () {
    const raw =
        'Authorization: Bearer eyJhbGciOiJIUzI1NiJ9 access_token=secret123 api_key=sk-abcdefghijklmnop password=hunter2';
    final masked = StructuredFileLogger.maskSecrets(raw);
    expect(masked, isNot(contains('eyJhbGciOiJIUzI1NiJ9')));
    expect(masked, isNot(contains('secret123')));
    expect(masked, isNot(contains('sk-abcdefghijklmnop')));
    expect(masked, isNot(contains('hunter2')));
    expect(masked, contains('Bearer ***'));
    expect(masked, contains('***'));
  });

  test(
    'strict lazy creation: info only does not create warning or error files',
    () async {
      final tempDir = await Directory.systemTemp.createTemp('tday_log_lazy_');
      addTearDown(() => tempDir.delete(recursive: true));

      final clockTime = DateTime(2026, 12, 24, 9, 5, 3, 123, 400);
      final logger = StructuredFileLogger(
        logDir: tempDir,
        clock: () => clockTime,
      );

      expect(tempDir.listSync(), isEmpty);

      await logger.info('boot', 'started');
      final infoFile = File('${tempDir.path}/2026_12_24_info.log');
      final warnFile = File('${tempDir.path}/2026_12_24_warning.log');
      final errFile = File('${tempDir.path}/2026_12_24_error.log');

      expect(infoFile.existsSync(), isTrue);
      expect(warnFile.existsSync(), isFalse);
      expect(errFile.existsSync(), isFalse);

      final infoLine = infoFile.readAsStringSync().trimRight();
      expect(lineRegex.hasMatch(infoLine), isTrue);

      await logger.warning('validate', 'clamped input');
      expect(warnFile.existsSync(), isTrue);
      expect(errFile.existsSync(), isFalse);

      await logger.error('store', 'io fault', error: StateError('bad'));
      expect(errFile.existsSync(), isTrue);
      expect(
        errFile.readAsStringSync(),
        contains('StateError: Bad state: bad'),
      );
    },
  );

  test('midnight rollover creates new daily files without pre-creating warning/error', () async {
    final tempDir = await Directory.systemTemp.createTemp('tday_log_roll_');
    addTearDown(() => tempDir.delete(recursive: true));

    var current = DateTime(2026, 12, 24, 23, 59, 59, 999, 900);
    final logger = StructuredFileLogger(logDir: tempDir, clock: () => current);

    await logger.info('tick', 'before midnight');
    current = DateTime(2026, 12, 25, 0, 0, 0, 0, 100);
    await logger.info('tick', 'after midnight');

    expect(File('${tempDir.path}/2026_12_24_info.log').existsSync(), isTrue);
    expect(File('${tempDir.path}/2026_12_25_info.log').existsSync(), isTrue);
    expect(
      File('${tempDir.path}/2026_12_25_warning.log').existsSync(),
      isFalse,
    );
    expect(File('${tempDir.path}/2026_12_25_error.log').existsSync(), isFalse);
  });

  test('50 concurrent writes preserve 50 intact single lines', () async {
    final tempDir = await Directory.systemTemp.createTemp('tday_log_conc_');
    addTearDown(() => tempDir.delete(recursive: true));

    final logger = StructuredFileLogger(
      logDir: tempDir,
      clock: () => DateTime(2026, 12, 24, 12, 0, 0, 0, 0),
    );

    await Future.wait([
      for (var i = 0; i < 50; i++)
        logger.info('worker', 'item $i\nwith newline'),
    ]);

    final lines = File('${tempDir.path}/2026_12_24_info.log').readAsLinesSync();
    expect(lines.length, 50);
    for (final line in lines) {
      expect(lineRegex.hasMatch(line), isTrue);
    }
  });

  test('I/O failure is isolated and never throws', () async {
    final tempDir = await Directory.systemTemp.createTemp('tday_log_err_');
    addTearDown(() => tempDir.delete(recursive: true));
    final blockingFile = File('${tempDir.path}/not_a_directory');
    blockingFile.writeAsStringSync('x');

    final logger = StructuredFileLogger(
      logDir: Directory(blockingFile.path),
      clock: () => DateTime(2026, 12, 24, 12, 0, 0),
    );

    await expectLater(logger.info('test', 'safe'), completes);
    await expectLater(logger.error('test', 'safe error'), completes);
  });
}
