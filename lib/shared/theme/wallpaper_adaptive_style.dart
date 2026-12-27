import 'package:flutter/material.dart';

/// 根据壁纸分区亮度、淡化程度与顶/底栏不透明度计算的自适应可读性色板。
///
/// 分别针对顶部标题栏、课表主体与底部导航栏计算合成亮度（壁纸 + 淡化层 + 栏背景），
/// 确保明暗跨度较大的壁纸上三处文字与图标都清晰可辨。
class WallpaperAdaptivePalette {
  const WallpaperAdaptivePalette({
    required this.isAppBarDark,
    required this.isBodyDark,
    required this.isNavBarDark,
    required this.useAppBarOutline,
    required this.appBarTitleColor,
    required this.appBarSubtitleColor,
    required this.appBarIconColor,
    required this.appBarOutlineColor,
    required this.bodyPrimaryTextColor,
    required this.bodySecondaryTextColor,
    required this.bodyTertiaryTextColor,
    required this.bodyTextShadows,
    required this.bodyAccentColor,
    required this.gridLineColor,
    required this.adaptNavBar,
    required this.navSelectedColor,
    required this.navUnselectedColor,
    required this.navIndicatorColor,
    required this.navOutlineColor,
  });

  final bool isAppBarDark;
  final bool isBodyDark;
  final bool isNavBarDark;

  final bool useAppBarOutline;
  final Color appBarTitleColor;
  final Color appBarSubtitleColor;
  final Color appBarIconColor;
  final Color? appBarOutlineColor;

  final Color bodyPrimaryTextColor;
  final Color bodySecondaryTextColor;
  final Color bodyTertiaryTextColor;
  final List<Shadow>? bodyTextShadows;
  final Color bodyAccentColor;
  final Color gridLineColor;

  final bool adaptNavBar;
  final Color navSelectedColor;
  final Color navUnselectedColor;
  final Color navIndicatorColor;
  final Color? navOutlineColor;

  static double blendLuminance(
    double baseLuma,
    double overlayLuma,
    double overlayAlpha,
  ) {
    final alpha = overlayAlpha.clamp(0.0, 1.0);
    return (baseLuma * (1.0 - alpha) + overlayLuma * alpha).clamp(0.0, 1.0);
  }

  static Color _boostAccentForBackground(
    Color color, {
    required bool isDarkBackground,
  }) {
    final hsl = HSLColor.fromColor(color);
    if (isDarkBackground) {
      if (hsl.lightness >= 0.66) return color;
      return hsl
          .withLightness(0.68)
          .withSaturation((hsl.saturation * 0.92).clamp(0.25, 1.0))
          .toColor();
    }
    if (hsl.lightness <= 0.42) return color;
    return hsl
        .withLightness(0.38)
        .withSaturation((hsl.saturation * 1.05).clamp(0.25, 1.0))
        .toColor();
  }

  static WallpaperAdaptivePalette resolve({
    required bool hasWallpaper,
    required double wallpaperTopLuma,
    required double wallpaperBodyLuma,
    required double wallpaperBottomLuma,
    required double wallpaperFadeOpacity,
    required double appBarOpacity,
    required double navBarOpacity,
    required Color scaffoldBgColor,
    required Color barBgColor,
    required Color primaryColor,
    required bool isDarkTheme,
  }) {
    final scaffoldLuma = scaffoldBgColor.computeLuminance();
    final barLuma = barBgColor.computeLuminance();

    final topAfterFade =
        blendLuminance(wallpaperTopLuma, scaffoldLuma, wallpaperFadeOpacity);
    final effectiveTopLuma = hasWallpaper
        ? blendLuminance(topAfterFade, barLuma, appBarOpacity)
        : barLuma;

    final effectiveBodyLuma = hasWallpaper
        ? blendLuminance(wallpaperBodyLuma, scaffoldLuma, wallpaperFadeOpacity)
        : scaffoldLuma;

    final bottomAfterFade =
        blendLuminance(wallpaperBottomLuma, scaffoldLuma, wallpaperFadeOpacity);
    final effectiveBottomLuma = hasWallpaper
        ? blendLuminance(bottomAfterFade, barLuma, navBarOpacity)
        : barLuma;

    final isAppBarDark = effectiveTopLuma < 0.48;
    final isBodyDark = effectiveBodyLuma < 0.48;
    final isNavBarDark = effectiveBottomLuma < 0.48;

    // 标题栏：使用壁纸且顶栏非完全不透明时启用自适应黑白字 + 细白/细黑描边。
    final useAppBarOutline = hasWallpaper && appBarOpacity < 0.92;
    final appBarTitleColor = useAppBarOutline
        ? (isAppBarDark ? Colors.white : const Color(0xFF141820))
        : primaryColor;
    final appBarSubtitleColor = useAppBarOutline
        ? (isAppBarDark
            ? Colors.white.withValues(alpha: 0.92)
            : const Color(0xFF222733))
        : Colors.grey;
    final appBarIconColor = appBarTitleColor;
    final appBarOutlineColor = useAppBarOutline
        ? (isAppBarDark ? const Color(0xD9000000) : const Color(0xEBFFFFFF))
        : null;

    // 课表主体区：基于真实中部壁纸亮度决定深浅文字与高对比强调色。
    final bodyPrimaryTextColor =
        isBodyDark ? Colors.white : const Color(0xFF141820);
    final bodySecondaryTextColor = isBodyDark
        ? Colors.white.withValues(alpha: 0.86)
        : Colors.black.withValues(alpha: 0.82);
    final bodyTertiaryTextColor = isBodyDark
        ? Colors.white.withValues(alpha: 0.68)
        : Colors.black.withValues(alpha: 0.62);
    final bodyTextShadows = (hasWallpaper && wallpaperFadeOpacity < 0.65)
        ? <Shadow>[
            Shadow(
              color: (isBodyDark ? Colors.black : Colors.white)
                  .withValues(alpha: 0.55),
              blurRadius: 3,
            ),
          ]
        : null;
    final bodyAccentColor = hasWallpaper
        ? _boostAccentForBackground(
            primaryColor,
            isDarkBackground: isBodyDark,
          )
        : primaryColor;
    final gridLineColor = isBodyDark
        ? Colors.white.withValues(alpha: 0.14)
        : Colors.black.withValues(alpha: 0.08);

    // 底部导航栏：独立按底部壁纸亮度适配选中/未选中颜色与描边阴影。
    final adaptNavBar = hasWallpaper && navBarOpacity < 0.90;
    final navSelectedColor = adaptNavBar
        ? (isNavBarDark ? Colors.white : const Color(0xFF141820))
        : primaryColor;
    final navUnselectedColor = adaptNavBar
        ? (isNavBarDark
            ? Colors.white.withValues(alpha: 0.78)
            : const Color(0xFF2B303B).withValues(alpha: 0.78))
        : Colors.grey;
    final navIndicatorColor = adaptNavBar
        ? (isNavBarDark
            ? Colors.white.withValues(alpha: 0.22)
            : Colors.black.withValues(alpha: 0.12))
        : primaryColor.withValues(alpha: isDarkTheme ? 0.2 : 0.15);
    final navOutlineColor = adaptNavBar
        ? (isNavBarDark ? const Color(0xBF000000) : const Color(0xD9FFFFFF))
        : null;

    return WallpaperAdaptivePalette(
      isAppBarDark: isAppBarDark,
      isBodyDark: isBodyDark,
      isNavBarDark: isNavBarDark,
      useAppBarOutline: useAppBarOutline,
      appBarTitleColor: appBarTitleColor,
      appBarSubtitleColor: appBarSubtitleColor,
      appBarIconColor: appBarIconColor,
      appBarOutlineColor: appBarOutlineColor,
      bodyPrimaryTextColor: bodyPrimaryTextColor,
      bodySecondaryTextColor: bodySecondaryTextColor,
      bodyTertiaryTextColor: bodyTertiaryTextColor,
      bodyTextShadows: bodyTextShadows,
      bodyAccentColor: bodyAccentColor,
      gridLineColor: gridLineColor,
      adaptNavBar: adaptNavBar,
      navSelectedColor: navSelectedColor,
      navUnselectedColor: navUnselectedColor,
      navIndicatorColor: navIndicatorColor,
      navOutlineColor: navOutlineColor,
    );
  }
}

/// 自适应细描边文字：在底层用 `CustomPaint` 绘制圆角描边，顶层保留单个真实 `Text`，
/// 兼顾无障碍语义、`find.text` 单一匹配与高清晰矢量细黑/细白边效果。
class OutlinedAdaptiveText extends StatelessWidget {
  const OutlinedAdaptiveText(
    this.data, {
    super.key,
    required this.style,
    this.outlineColor,
    this.strokeWidth = 2.4,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
    this.textAlign = TextAlign.start,
  });

  final String data;
  final TextStyle style;
  final Color? outlineColor;
  final double strokeWidth;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) {
    final textWidget = Text(
      data,
      style: style,
      maxLines: maxLines,
      overflow: overflow,
      textAlign: textAlign,
    );
    final stroke = outlineColor;
    if (stroke == null || strokeWidth <= 0) {
      return textWidget;
    }

    final mergedStyle = DefaultTextStyle.of(context).style.merge(style);
    final textDirection = Directionality.of(context);
    final textScaler = MediaQuery.textScalerOf(context);
    final strokeStyle = mergedStyle.copyWith(
      color: null,
      foreground: Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..color = stroke,
    );

    return CustomPaint(
      painter: _TextOutlinePainter(
        text: data,
        strokeStyle: strokeStyle,
        textDirection: textDirection,
        textAlign: textAlign,
        textScaler: textScaler,
        maxLines: maxLines,
        ellipsis: overflow == TextOverflow.ellipsis ? '\u2026' : null,
      ),
      child: textWidget,
    );
  }
}

class _TextOutlinePainter extends CustomPainter {
  const _TextOutlinePainter({
    required this.text,
    required this.strokeStyle,
    required this.textDirection,
    required this.textAlign,
    required this.textScaler,
    required this.maxLines,
    required this.ellipsis,
  });

  final String text;
  final TextStyle strokeStyle;
  final TextDirection textDirection;
  final TextAlign textAlign;
  final TextScaler textScaler;
  final int? maxLines;
  final String? ellipsis;

  @override
  void paint(Canvas canvas, Size size) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: strokeStyle),
      textDirection: textDirection,
      textAlign: textAlign,
      textScaler: textScaler,
      maxLines: maxLines,
      ellipsis: ellipsis,
    )..layout(minWidth: 0, maxWidth: size.width);

    final dx = switch (textAlign) {
      TextAlign.center => (size.width - painter.width) / 2,
      TextAlign.right || TextAlign.end => size.width - painter.width,
      _ => 0.0,
    };
    painter.paint(canvas, Offset(dx, 0));
  }

  @override
  bool shouldRepaint(covariant _TextOutlinePainter oldDelegate) {
    return oldDelegate.text != text ||
        oldDelegate.strokeStyle != strokeStyle ||
        oldDelegate.textDirection != textDirection ||
        oldDelegate.textAlign != textAlign ||
        oldDelegate.textScaler != textScaler ||
        oldDelegate.maxLines != maxLines ||
        oldDelegate.ellipsis != ellipsis;
  }
}
