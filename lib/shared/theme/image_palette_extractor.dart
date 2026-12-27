import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';

/// 从壁纸提取的完整主题色板（完整复刻 AndroidX Palette / `palette_generator` 算法），
/// 并附带顶/中/底三段感知亮度供标题栏、课表区与底栏独立自适应文字颜色。
class ExtractedPalette {
  final Color? vibrant;
  final Color? lightVibrant;
  final Color? dominant;
  final Color? darkVibrant;
  final Color? muted;
  final Color? lightMuted;
  final Color? darkMuted;
  final double? topLuminance;
  final double? bodyLuminance;
  final double? bottomLuminance;
  final double? overallLuminance;

  const ExtractedPalette({
    this.vibrant,
    this.lightVibrant,
    this.dominant,
    this.darkVibrant,
    this.muted,
    this.lightMuted,
    this.darkMuted,
    this.topLuminance,
    this.bodyLuminance,
    this.bottomLuminance,
    this.overallLuminance,
  });
}

ExtractedPalette _extractPaletteFromRgbaTask((Uint8List, int, int) args) {
  return ImagePaletteExtractor.extractFromRgba(
    args.$1,
    width: args.$2,
    height: args.$3,
  );
}

/// 基于经典中位切分（Median-Cut / ColorCutQuantizer）+ 互斥 Target 评分的纯 Dart 取色器。
///
/// 与原版 `palette_generator` 保持一致的色彩丰富度与区分度：
/// 1. 采样宽度 112px（对应 AndroidX Palette 默认 112×112 采样面积），保留前景细节色；
/// 2. 过滤极黑、极白与偏红灰噪声后，按 RGB 颜色盒体积递归执行中位切分，避免被大面积背景色垄断；
/// 3. 按 `PaletteTarget` 权重评分并强制互斥（已分配给 vibrant 的色块不会重复分配给 darkVibrant/muted）。
class ImagePaletteExtractor {
  const ImagePaletteExtractor._();

  static const int _sampleTargetWidth = 112;
  static const int _maxColorCount = 20;

  static Future<ExtractedPalette> extractFromFile(String imagePath) async {
    final file = File(imagePath);
    if (!await file.exists()) return const ExtractedPalette();
    final bytes = await file.readAsBytes();
    return extractFromEncodedBytes(bytes);
  }

  static Future<ExtractedPalette> extractFromEncodedBytes(
    Uint8List encodedBytes,
  ) async {
    if (encodedBytes.isEmpty) return const ExtractedPalette();
    ui.Codec? codec;
    ui.Image? image;
    try {
      codec = await ui.instantiateImageCodec(
        encodedBytes,
        targetWidth: _sampleTargetWidth,
      );
      final frame = await codec.getNextFrame();
      image = frame.image;
      final byteData = await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      if (byteData == null) return const ExtractedPalette();
      final rgba = byteData.buffer.asUint8List();
      final w = image.width;
      final h = image.height;
      return await compute(_extractPaletteFromRgbaTask, (rgba, w, h));
    } finally {
      image?.dispose();
      codec?.dispose();
    }
  }

  /// 对 RGBA8888 像素缓冲执行 Median-Cut 量化与互斥目标取色（纯 Dart，可直接单元测试），
  /// 并在同一趟像素扫描中统计顶栏（上 18%）、主体（中 64%）与底栏（下 18%）的感知亮度。
  static ExtractedPalette extractFromRgba(
    Uint8List rgba, {
    int? width,
    int? height,
  }) {
    final len = rgba.length;
    if (len < 4) return const ExtractedPalette();

    final hasDims =
        width != null && height != null && width > 0 && height > 0;
    final topEndRow = hasDims ? math.max(1, (height * 0.18).round()) : 0;
    final bottomStartRow =
        hasDims ? math.min(height - 1, (height * 0.82).round()) : 0;

    // 1. 构建 15-bit (5-5-5) RGB 直方图并同步统计分区 Rec.709 感知亮度。
    final histogram = Int32List(1 << 15);
    var hasOpaquePixel = false;
    var topLumaSum = 0.0;
    var topCount = 0;
    var bodyLumaSum = 0.0;
    var bodyCount = 0;
    var bottomLumaSum = 0.0;
    var bottomCount = 0;
    var allLumaSum = 0.0;
    var allCount = 0;

    final pixelCount = len ~/ 4;
    for (var p = 0; p < pixelCount; p++) {
      final i = p * 4;
      if (rgba[i + 3] < 128) continue;
      hasOpaquePixel = true;
      final r = rgba[i];
      final g = rgba[i + 1];
      final b = rgba[i + 2];
      final q = _quantizeFromRgb(r, g, b);
      histogram[q]++;

      final luma = (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255.0;
      allLumaSum += luma;
      allCount++;
      if (hasDims) {
        final row = p ~/ width;
        if (row < topEndRow) {
          topLumaSum += luma;
          topCount++;
        } else if (row >= bottomStartRow) {
          bottomLumaSum += luma;
          bottomCount++;
        } else {
          bodyLumaSum += luma;
          bodyCount++;
        }
      }
    }
    if (!hasOpaquePixel) return const ExtractedPalette();

    final overallLuma = allCount > 0 ? allLumaSum / allCount : 0.5;
    final topLuma = topCount > 0 ? topLumaSum / topCount : overallLuma;
    final bodyLuma = bodyCount > 0 ? bodyLumaSum / bodyCount : overallLuma;
    final bottomLuma =
        bottomCount > 0 ? bottomLumaSum / bottomCount : overallLuma;

    // 2. 收集全部有效色值（先过滤极黑/极白/偏红噪点；若全图都被过滤则回退不过滤）。
    final allColors = <int>[];
    final filteredColors = <int>[];
    for (var color = 0; color < histogram.length; color++) {
      if (histogram[color] <= 0) continue;
      allColors.add(color);
      if (!_shouldIgnoreQuantizedColor(color)) {
        filteredColors.add(color);
      }
    }

    final distinctColors =
        filteredColors.isNotEmpty ? filteredColors : allColors;
    if (distinctColors.isEmpty) return const ExtractedPalette();

    // 3. Median-Cut 颜色量化：颜色数超过 maxColors 时按颜色盒体积切分。
    final List<_Swatch> swatches;
    if (distinctColors.length <= _maxColorCount) {
      swatches = [
        for (final q in distinctColors)
          _Swatch.fromColor(
            _approximateToRgb888(q),
            histogram[q],
          ),
      ];
    } else {
      swatches = _quantizePixels(
        Int32List.fromList(distinctColors),
        histogram,
        _maxColorCount,
      );
    }

    if (swatches.isEmpty) return const ExtractedPalette();

    // 4. 找最大人口主色（dominant）。
    _Swatch dominantSwatch = swatches.first;
    var maxPop = dominantSwatch.population;
    for (final s in swatches) {
      if (s.population > maxPop) {
        maxPop = s.population;
        dominantSwatch = s;
      }
    }

    // 5. 按 AndroidX Palette 标准顺序与互斥约束依次匹配 6 个 Target。
    final usedArgb = <int>{};
    Color? scoreTarget(_PaletteTarget target) {
      _Swatch? best;
      var bestScore = 0.0;

      for (final swatch in swatches) {
        if (usedArgb.contains(swatch.argb)) continue;
        final hsl = swatch.hsl;
        if (hsl.saturation < target.minSat || hsl.saturation > target.maxSat) {
          continue;
        }
        if (hsl.lightness < target.minLuma || hsl.lightness > target.maxLuma) {
          continue;
        }

        final satScore =
            0.24 * (1.0 - (hsl.saturation - target.targetSat).abs());
        final lumaScore =
            0.52 * (1.0 - (hsl.lightness - target.targetLuma).abs());
        final popScore = maxPop > 0 ? 0.24 * (swatch.population / maxPop) : 0.0;
        final score = satScore + lumaScore + popScore;
        if (best == null || score > bestScore) {
          best = swatch;
          bestScore = score;
        }
      }

      if (best != null) {
        usedArgb.add(best.argb);
        return best.color;
      }
      return null;
    }

    final lightVibrant = scoreTarget(_PaletteTarget.lightVibrant);
    final vibrant = scoreTarget(_PaletteTarget.vibrant);
    final darkVibrant = scoreTarget(_PaletteTarget.darkVibrant);
    final lightMuted = scoreTarget(_PaletteTarget.lightMuted);
    final muted = scoreTarget(_PaletteTarget.muted);
    final darkMuted = scoreTarget(_PaletteTarget.darkMuted);

    return ExtractedPalette(
      vibrant: vibrant,
      lightVibrant: lightVibrant,
      dominant: dominantSwatch.color,
      darkVibrant: darkVibrant,
      muted: muted,
      lightMuted: lightMuted,
      darkMuted: darkMuted,
      topLuminance: topLuma,
      bodyLuminance: bodyLuma,
      bottomLuminance: bottomLuma,
      overallLuminance: overallLuma,
    );
  }

  static List<_Swatch> _quantizePixels(
    Int32List colors,
    Int32List histogram,
    int maxColors,
  ) {
    final boxes = <_VBox>[
      _VBox(colors, histogram, 0, colors.length - 1),
    ];

    while (boxes.length < maxColors) {
      var bestIdx = -1;
      var bestVolume = -1;
      for (var i = 0; i < boxes.length; i++) {
        final box = boxes[i];
        if (!box.canSplit) continue;
        final vol = box.volume;
        if (vol > bestVolume) {
          bestVolume = vol;
          bestIdx = i;
        }
      }
      if (bestIdx == -1) break;
      final splitBox = boxes[bestIdx].splitBox();
      boxes.add(splitBox);
    }

    final result = <_Swatch>[];
    for (final box in boxes) {
      final swatch = box.averageColor();
      if (!_shouldIgnoreHsl(swatch.hsl)) {
        result.add(swatch);
      }
    }
    if (result.isEmpty) {
      return [for (final box in boxes) box.averageColor()];
    }
    return result;
  }

  static int _quantizeFromRgb(int r, int g, int b) =>
      ((r >> 3) << 10) | ((g >> 3) << 5) | (b >> 3);

  static int _qRed(int q) => (q >> 10) & 0x1f;
  static int _qGreen(int q) => (q >> 5) & 0x1f;
  static int _qBlue(int q) => q & 0x1f;

  static int _expand5To8(int v) => (v << 3) | (v >> 2);

  static Color _approximateToRgb888(int q) => Color.fromARGB(
        255,
        _expand5To8(_qRed(q)),
        _expand5To8(_qGreen(q)),
        _expand5To8(_qBlue(q)),
      );

  static bool _shouldIgnoreQuantizedColor(int q) =>
      _shouldIgnoreHsl(HSLColor.fromColor(_approximateToRgb888(q)));

  static bool _shouldIgnoreHsl(HSLColor hsl) {
    // 复刻 AndroidX Palette.DEFAULT_FILTER：过滤纯黑、纯白与窄带红灰噪点。
    if (hsl.lightness <= 0.05 || hsl.lightness >= 0.95) return true;
    if (hsl.hue >= 10.0 && hsl.hue <= 37.0 && hsl.saturation <= 0.82) {
      return true;
    }
    return false;
  }
}

class _PaletteTarget {
  final double minSat;
  final double targetSat;
  final double maxSat;
  final double minLuma;
  final double targetLuma;
  final double maxLuma;

  const _PaletteTarget({
    required this.minSat,
    required this.targetSat,
    required this.maxSat,
    required this.minLuma,
    required this.targetLuma,
    required this.maxLuma,
  });

  static const lightVibrant = _PaletteTarget(
    minSat: 0.35,
    targetSat: 1.0,
    maxSat: 1.0,
    minLuma: 0.55,
    targetLuma: 0.74,
    maxLuma: 1.0,
  );

  static const vibrant = _PaletteTarget(
    minSat: 0.35,
    targetSat: 1.0,
    maxSat: 1.0,
    minLuma: 0.30,
    targetLuma: 0.50,
    maxLuma: 0.70,
  );

  static const darkVibrant = _PaletteTarget(
    minSat: 0.35,
    targetSat: 1.0,
    maxSat: 1.0,
    minLuma: 0.0,
    targetLuma: 0.26,
    maxLuma: 0.45,
  );

  static const lightMuted = _PaletteTarget(
    minSat: 0.0,
    targetSat: 0.30,
    maxSat: 0.40,
    minLuma: 0.55,
    targetLuma: 0.74,
    maxLuma: 1.0,
  );

  static const muted = _PaletteTarget(
    minSat: 0.0,
    targetSat: 0.30,
    maxSat: 0.40,
    minLuma: 0.30,
    targetLuma: 0.50,
    maxLuma: 0.70,
  );

  static const darkMuted = _PaletteTarget(
    minSat: 0.0,
    targetSat: 0.30,
    maxSat: 0.40,
    minLuma: 0.0,
    targetLuma: 0.26,
    maxLuma: 0.45,
  );
}

class _Swatch {
  final Color color;
  final int argb;
  final int population;
  final HSLColor hsl;

  _Swatch(this.color, this.argb, this.population, this.hsl);

  factory _Swatch.fromColor(Color color, int population) => _Swatch(
        color,
        color.toARGB32(),
        population,
        HSLColor.fromColor(color),
      );
}

class _VBox {
  final Int32List _colors;
  final Int32List _histogram;
  final int _lowerIndex;
  int _upperIndex;

  int _population = 0;
  int _minRed = 31;
  int _maxRed = 0;
  int _minGreen = 31;
  int _maxGreen = 0;
  int _minBlue = 31;
  int _maxBlue = 0;

  _VBox(this._colors, this._histogram, this._lowerIndex, this._upperIndex) {
    _fitBox();
  }

  bool get canSplit => (_upperIndex - _lowerIndex) >= 1;

  int get volume =>
      (_maxRed - _minRed + 1) *
      (_maxGreen - _minGreen + 1) *
      (_maxBlue - _minBlue + 1);

  void _fitBox() {
    var minR = 31;
    var maxR = 0;
    var minG = 31;
    var maxG = 0;
    var minB = 31;
    var maxB = 0;
    var count = 0;

    for (var i = _lowerIndex; i <= _upperIndex; i++) {
      final q = _colors[i];
      count += _histogram[q];
      final r = (q >> 10) & 0x1f;
      final g = (q >> 5) & 0x1f;
      final b = q & 0x1f;
      if (r > maxR) maxR = r;
      if (r < minR) minR = r;
      if (g > maxG) maxG = g;
      if (g < minG) minG = g;
      if (b > maxB) maxB = b;
      if (b < minB) minB = b;
    }

    _minRed = minR;
    _maxRed = maxR;
    _minGreen = minG;
    _maxGreen = maxG;
    _minBlue = minB;
    _maxBlue = maxB;
    _population = count;
  }

  int _longestColorDimension() {
    final redLen = _maxRed - _minRed;
    final greenLen = _maxGreen - _minGreen;
    final blueLen = _maxBlue - _minBlue;
    if (redLen >= greenLen && redLen >= blueLen) return 0;
    if (greenLen >= redLen && greenLen >= blueLen) return 1;
    return 2;
  }

  int _findSplitPoint() {
    final dim = _longestColorDimension();
    _modifySignificantOctet(dim, _lowerIndex, _upperIndex);
    _sortRange(_lowerIndex, _upperIndex);
    _modifySignificantOctet(dim, _lowerIndex, _upperIndex);

    final midPoint = _population ~/ 2;
    var count = 0;
    for (var i = _lowerIndex; i <= _upperIndex; i++) {
      count += _histogram[_colors[i]];
      if (count >= midPoint) {
        return math.min(_upperIndex - 1, i);
      }
    }
    return _lowerIndex;
  }

  _VBox splitBox() {
    final splitPoint = _findSplitPoint();
    final newBox = _VBox(_colors, _histogram, splitPoint + 1, _upperIndex);
    _upperIndex = splitPoint;
    _fitBox();
    return newBox;
  }

  void _modifySignificantOctet(int dim, int lower, int upper) {
    if (dim == 0) return; // Red is already most significant bits.
    if (dim == 1) {
      // Swap R and G: GGRRRBB -> RRRGGBB (reversible!)
      for (var i = lower; i <= upper; i++) {
        final q = _colors[i];
        final r = (q >> 10) & 0x1f;
        final g = (q >> 5) & 0x1f;
        final b = q & 0x1f;
        _colors[i] = (g << 10) | (r << 5) | b;
      }
    } else {
      // Swap R and B (reversible!)
      for (var i = lower; i <= upper; i++) {
        final q = _colors[i];
        final r = (q >> 10) & 0x1f;
        final g = (q >> 5) & 0x1f;
        final b = q & 0x1f;
        _colors[i] = (b << 10) | (g << 5) | r;
      }
    }
  }

  void _sortRange(int lower, int upper) {
    // Int32List doesn't have subrange sort; extract small slice, sort, copy back.
    final length = upper - lower + 1;
    final slice = Int32List(length);
    for (var i = 0; i < length; i++) {
      slice[i] = _colors[lower + i];
    }
    slice.sort();
    for (var i = 0; i < length; i++) {
      _colors[lower + i] = slice[i];
    }
  }

  _Swatch averageColor() {
    var redSum = 0;
    var greenSum = 0;
    var blueSum = 0;
    var totalPop = 0;

    for (var i = _lowerIndex; i <= _upperIndex; i++) {
      final q = _colors[i];
      final pop = _histogram[q];
      totalPop += pop;
      redSum += pop * ((q >> 10) & 0x1f);
      greenSum += pop * ((q >> 5) & 0x1f);
      blueSum += pop * (q & 0x1f);
    }

    if (totalPop <= 0) {
      return _Swatch.fromColor(Colors.black, 0);
    }

    final rMean = ((redSum / totalPop).round()).clamp(0, 31);
    final gMean = ((greenSum / totalPop).round()).clamp(0, 31);
    final bMean = ((blueSum / totalPop).round()).clamp(0, 31);

    final color = Color.fromARGB(
      255,
      (rMean << 3) | (rMean >> 2),
      (gMean << 3) | (gMean >> 2),
      (bMean << 3) | (bMean >> 2),
    );
    return _Swatch.fromColor(color, totalPop);
  }
}
