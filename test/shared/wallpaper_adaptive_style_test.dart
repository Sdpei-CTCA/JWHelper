import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:JWHelper/shared/theme/image_palette_extractor.dart';
import 'package:JWHelper/shared/theme/wallpaper_adaptive_style.dart';

void main() {
  test('ImagePaletteExtractor 准确提取顶/中/底三段壁纸亮度', () {
    const width = 10;
    const height = 100;
    final rgba = Uint8List(width * height * 4);

    for (var y = 0; y < height; y++) {
      final (r, g, b) = y < 18
          ? (250, 250, 250) // 顶部亮白
          : y >= 82
              ? (10, 10, 10) // 底部纯黑
              : (128, 128, 128); // 中部中灰
      for (var x = 0; x < width; x++) {
        final idx = (y * width + x) * 4;
        rgba[idx] = r;
        rgba[idx + 1] = g;
        rgba[idx + 2] = b;
        rgba[idx + 3] = 255;
      }
    }

    final palette = ImagePaletteExtractor.extractFromRgba(
      rgba,
      width: width,
      height: height,
    );
    expect(palette.topLuminance, isNotNull);
    expect(palette.bodyLuminance, isNotNull);
    expect(palette.bottomLuminance, isNotNull);
    expect(palette.topLuminance!, greaterThan(0.9));
    expect(palette.bodyLuminance!, closeTo(0.502, 0.03));
    expect(palette.bottomLuminance!, lessThan(0.06));
  });

  group('WallpaperAdaptivePalette', () {
    test('顶亮底暗的壁纸让顶栏与底栏分别独立自适应并添加细白/细黑边', () {
      final palette = WallpaperAdaptivePalette.resolve(
        hasWallpaper: true,
        wallpaperTopLuma: 0.92,
        wallpaperBodyLuma: 0.25,
        wallpaperBottomLuma: 0.08,
        wallpaperFadeOpacity: 0.1,
        appBarOpacity: 0.2,
        navBarOpacity: 0.2,
        scaffoldBgColor: Colors.white,
        barBgColor: Colors.white,
        primaryColor: const Color(0xFF409EFF),
        isDarkTheme: false,
      );

      // 顶栏亮底 → 深色文字 + 细白描边
      expect(palette.isAppBarDark, isFalse);
      expect(palette.useAppBarOutline, isTrue);
      expect(palette.appBarTitleColor, equals(const Color(0xFF141820)));
      expect(palette.appBarOutlineColor, equals(const Color(0xEBFFFFFF)));

      // 中部暗底 → 白色文字 + 提亮强调色 + 阴影
      expect(palette.isBodyDark, isTrue);
      expect(palette.bodyPrimaryTextColor, equals(Colors.white));
      expect(palette.bodyTextShadows, isNotNull);

      // 底栏暗底 → 白色选中/未选中图标文字 + 暗色描边
      expect(palette.isNavBarDark, isTrue);
      expect(palette.adaptNavBar, isTrue);
      expect(palette.navSelectedColor, equals(Colors.white));
      expect(palette.navOutlineColor, equals(const Color(0xBF000000)));
    });

    test('深色顶部壁纸 + 半透明顶栏启用白字细黑边', () {
      final palette = WallpaperAdaptivePalette.resolve(
        hasWallpaper: true,
        wallpaperTopLuma: 0.10,
        wallpaperBodyLuma: 0.85,
        wallpaperBottomLuma: 0.85,
        wallpaperFadeOpacity: 0.15,
        appBarOpacity: 0.3,
        navBarOpacity: 0.3,
        scaffoldBgColor: const Color(0xFF121212),
        barBgColor: const Color(0xFF181818),
        primaryColor: const Color(0xFF409EFF),
        isDarkTheme: true,
      );

      expect(palette.isAppBarDark, isTrue);
      expect(palette.useAppBarOutline, isTrue);
      expect(palette.appBarTitleColor, equals(Colors.white));
      expect(palette.appBarOutlineColor, equals(const Color(0xD9000000)));
    });

    test('顶栏完全不透明时不添加描边，保持主题主色', () {
      final palette = WallpaperAdaptivePalette.resolve(
        hasWallpaper: true,
        wallpaperTopLuma: 0.05,
        wallpaperBodyLuma: 0.5,
        wallpaperBottomLuma: 0.05,
        wallpaperFadeOpacity: 0.1,
        appBarOpacity: 1.0,
        navBarOpacity: 1.0,
        scaffoldBgColor: Colors.white,
        barBgColor: Colors.white,
        primaryColor: const Color(0xFF409EFF),
        isDarkTheme: false,
      );

      expect(palette.useAppBarOutline, isFalse);
      expect(palette.appBarOutlineColor, isNull);
      expect(palette.appBarTitleColor, equals(const Color(0xFF409EFF)));
      expect(palette.adaptNavBar, isFalse);
    });
  });

  testWidgets('OutlinedAdaptiveText 描边模式仅保留单个 Text 节点以兼顾无障碍与查找',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: OutlinedAdaptiveText(
            '教务小助手',
            outlineColor: Color(0xD9000000),
            style: TextStyle(fontSize: 17, color: Colors.white),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('教务小助手'), findsOneWidget);
    expect(find.byType(CustomPaint), findsWidgets);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: OutlinedAdaptiveText(
            '教务小助手',
            outlineColor: null,
            style: TextStyle(fontSize: 17, color: Colors.blue),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('教务小助手'), findsOneWidget);
  });
}
