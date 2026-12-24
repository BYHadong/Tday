import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

/// Holds the resolved directory for persisted custom category icon PNGs.
abstract final class CustomCategoryIconRegistry {
  static String? baseDirPath;

  static File? resolveFile(String iconName) {
    if (!iconName.startsWith('custom:')) return null;
    final fileName = iconName.substring('custom:'.length).trim();
    if (fileName.isEmpty) return null;
    final dirPath = baseDirPath;
    if (dirPath == null || dirPath.isEmpty) return null;
    return File('$dirPath${Platform.pathSeparator}$fileName');
  }

  static List<String> listCustomIconKeys() {
    final dirPath = baseDirPath;
    if (dirPath == null || dirPath.isEmpty) return const [];
    final dir = Directory(dirPath);
    if (!dir.existsSync()) return const [];
    final keys = <String>[];
    for (final entity in dir.listSync()) {
      if (entity is File && entity.path.toLowerCase().endsWith('.png')) {
        final name = entity.uri.pathSegments.isNotEmpty
            ? entity.uri.pathSegments.last
            : entity.path.split(Platform.pathSeparator).last;
        keys.add('custom:$name');
      }
    }
    keys.sort((a, b) => b.compareTo(a));
    return keys;
  }
}

/// Processes user-uploaded images into `48×48px (@2x)` aspect-ratio-preserving
/// transparent PNGs for crisp `24dp` category icon rendering.
abstract final class CustomCategoryIconProcessor {
  static const int targetPx = 48;

  static Future<String> ensureInitialized() async {
    final appDir = await getApplicationSupportDirectory();
    final dir = Directory(
      '${appDir.path}${Platform.pathSeparator}custom_icons',
    );
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    CustomCategoryIconRegistry.baseDirPath = dir.path;
    return dir.path;
  }

  /// Decodes [sourceBytes], preserves original aspect ratio (`contain`),
  /// downscales into a `48×48` transparent RGBA canvas, and encodes as PNG.
  static Uint8List processToPng48(Uint8List sourceBytes) {
    final decoded = img.decodeImage(sourceBytes);
    if (decoded == null) {
      throw const FormatException('지원하지 않는 이미지 형식입니다.');
    }
    final oriented = img.bakeOrientation(decoded);
    final srcW = math.max(1, oriented.width);
    final srcH = math.max(1, oriented.height);

    final scale = math.min(targetPx / srcW, targetPx / srcH);
    final scaledW = math.max(1, (srcW * scale).round());
    final scaledH = math.max(1, (srcH * scale).round());

    final resized = img.copyResize(
      oriented,
      width: scaledW,
      height: scaledH,
      interpolation: img.Interpolation.average,
    );

    final canvas = img.Image(width: targetPx, height: targetPx, numChannels: 4);
    img.fill(canvas, color: img.ColorRgba8(0, 0, 0, 0));

    final dstX = (targetPx - scaledW) ~/ 2;
    final dstY = (targetPx - scaledH) ~/ 2;
    img.compositeImage(canvas, resized, dstX: dstX, dstY: dstY);

    return Uint8List.fromList(img.encodePng(canvas, level: 6));
  }

  /// Processes and writes [sourceBytes] to `custom_icons/`, returning `'custom:<file>'`.
  static Future<String> saveCustomIconBytes(
    Uint8List sourceBytes, {
    Directory? overrideDir,
  }) async {
    final pngBytes = processToPng48(sourceBytes);
    final dirPath = overrideDir?.path ?? await ensureInitialized();
    final dir = Directory(dirPath);
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    CustomCategoryIconRegistry.baseDirPath = dir.path;
    final fileName = 'custom_${DateTime.now().microsecondsSinceEpoch}.png';
    final file = File('${dir.path}${Platform.pathSeparator}$fileName');
    await file.writeAsBytes(pngBytes, flush: true);
    return 'custom:$fileName';
  }
}
