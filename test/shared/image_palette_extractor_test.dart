import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:JWHelper/shared/theme/image_palette_extractor.dart';

Uint8List _makeRgba(List<(int r, int g, int b, int a, int count)> specs) {
  final totalPixels = specs.fold<int>(0, (sum, e) => sum + e.$5);
  final out = Uint8List(totalPixels * 4);
  var offset = 0;
  for (final (r, g, b, a, count) in specs) {
    for (var i = 0; i < count; i++) {
      out[offset++] = r;
      out[offset++] = g;
      out[offset++] = b;
      out[offset++] = a;
    }
  }
  return out;
}

void main() {
  test('extracts distinct dominant, vibrant, and darkVibrant colors', () {
    final rgba = _makeRgba([
      (195, 210, 224, 255, 160), // muted sky background (dominant)
      (30, 144, 255, 255, 50), // vibrant dodger blue
      (20, 90, 45, 255, 35), // dark vibrant forest green
      (0, 0, 0, 0, 50), // transparent pixels ignored
    ]);

    final palette = ImagePaletteExtractor.extractFromRgba(rgba);

    expect(palette.dominant, isNotNull);
    expect(palette.vibrant, isNotNull);
    expect(palette.darkVibrant, isNotNull);
    // Targets must not collapse into identical swatches.
    expect(palette.vibrant, isNot(equals(palette.darkVibrant)));
    expect(palette.vibrant, isNot(equals(palette.dominant)));
  });

  test('Median-Cut preserves minor vivid accent even under large gradient background', () {
    // 模拟真实壁纸：30 种相近浅蓝渐变背景占 85%，橙红高饱和前景 + 深紫暗部各占一小块
    final specs = <(int, int, int, int, int)>[];
    for (var i = 0; i < 30; i++) {
      specs.add((140 + i, 180 + (i ~/ 2), 220 + (i % 10), 255, 40));
    }
    specs.add((255, 85, 34, 255, 30)); // vivid coral orange accent
    specs.add((72, 24, 118, 255, 25)); // dark vibrant purple

    final palette = ImagePaletteExtractor.extractFromRgba(_makeRgba(specs));

    expect(palette.dominant, isNotNull);
    expect(palette.vibrant, isNotNull);
    expect(palette.darkVibrant, isNotNull);

    // 主色（背景）偏蓝，鲜艳色/暗色与背景色应具备显著色相或亮度差异
    final domHsl = HSLColor.fromColor(palette.dominant!);
    final vibHsl = HSLColor.fromColor(palette.vibrant!);
    final darkHsl = HSLColor.fromColor(palette.darkVibrant!);

    expect(domHsl.hue, inInclusiveRange(180, 235));
    expect(palette.vibrant, isNot(equals(palette.darkVibrant)));
    expect(
      (vibHsl.hue - darkHsl.hue).abs() > 25 ||
          (vibHsl.lightness - darkHsl.lightness).abs() > 0.15,
      isTrue,
    );
  });

  test('returns empty palette for empty or fully transparent RGBA buffer', () {
    expect(
      ImagePaletteExtractor.extractFromRgba(Uint8List(0)).dominant,
      isNull,
    );
    final transparent = _makeRgba([(255, 0, 0, 0, 20)]);
    expect(
      ImagePaletteExtractor.extractFromRgba(transparent).dominant,
      isNull,
    );
  });
}
