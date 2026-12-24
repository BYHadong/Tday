import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:tday/core/services/custom_icon_processor.dart';

Uint8List _makeSolidPng(int width, int height) {
  final image = img.Image(width: width, height: height, numChannels: 4);
  img.fill(image, color: img.ColorRgba8(33, 150, 243, 255));
  return Uint8List.fromList(img.encodePng(image));
}

({int minX, int maxX, int minY, int maxY}) _opaqueBounds(img.Image image) {
  var minX = image.width;
  var maxX = -1;
  var minY = image.height;
  var maxY = -1;
  for (var y = 0; y < image.height; y++) {
    for (var x = 0; x < image.width; x++) {
      final p = image.getPixel(x, y);
      if (p.a > 0) {
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
  }
  return (minX: minX, maxX: maxX, minY: minY, maxY: maxY);
}

void main() {
  group('CustomCategoryIconProcessor', () {
    test('preserves aspect ratio on 48x48 transparent PNG across 16:9, 4:3, mobile portrait, and tablet landscape', () {
      final cases = <(String, int, int, int, int)>[
        ('16:9', 160, 90, 48, 27),
        ('4:3', 120, 90, 48, 36),
        ('mobile_portrait', 90, 195, 22, 48),
        ('tablet_landscape', 200, 140, 48, 34),
      ];

      for (final c in cases) {
        final raw = _makeSolidPng(c.$2, c.$3);
        final outBytes = CustomCategoryIconProcessor.processToPng48(raw);
        final decoded = img.decodePng(outBytes);
        expect(decoded, isNotNull, reason: c.$1);
        expect(decoded!.width, 48, reason: c.$1);
        expect(decoded.height, 48, reason: c.$1);
        expect(decoded.numChannels, 4, reason: c.$1);

        final bounds = _opaqueBounds(decoded);
        final contentW = bounds.maxX - bounds.minX + 1;
        final contentH = bounds.maxY - bounds.minY + 1;
        expect(contentW, c.$4, reason: '${c.$1} width');
        expect(contentH, c.$5, reason: '${c.$1} height');

        // Transparent padding check (e.g., top-left corner when non-square).
        expect(decoded.getPixel(0, 0).a, 0, reason: '${c.$1} transparent bg');
      }
    });
  });
}
