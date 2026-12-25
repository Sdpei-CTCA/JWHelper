import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:JWHelper/shared/theme/wallpaper_provider.dart';

Future<void> _waitLoaded(WallpaperProvider provider) async {
  for (var i = 0; i < 50 && !provider.isLoaded; i++) {
    await Future<void>.delayed(Duration.zero);
  }
  expect(provider.isLoaded, isTrue);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('derived palette caches colors and updates when theme changes',
      () async {
    final provider = WallpaperProvider();
    await _waitLoaded(provider);

    final initialLightPrimary = provider.lightPrimary;
    final initialDarkSurface = provider.darkSurface;

    // Repeated reads return the exact same cached values.
    expect(provider.lightPrimary, equals(initialLightPrimary));
    expect(provider.darkSurface, equals(initialDarkSurface));

    await provider.applyDefaultTheme('spring');
    final springHsl = HSLColor.fromColor(const Color(0xFF4CAF50));
    final expectedSpringLight = springHsl
        .withLightness(0.45)
        .withSaturation((springHsl.saturation * 1.1).clamp(0.0, 1.0))
        .toColor();
    expect(provider.lightPrimary, equals(expectedSpringLight));
    expect(provider.lightPrimary, isNot(equals(initialLightPrimary)));

    await provider.applyDefaultTheme('winter');
    expect(provider.lightPrimary, isNot(equals(expectedSpringLight)));
  });

  test('persist=false updates memory without disk writes until persist=true',
      () async {
    final provider = WallpaperProvider();
    await _waitLoaded(provider);

    var notifications = 0;
    provider.addListener(() => notifications++);

    await provider.setOpacity(0.65, persist: false);
    await provider.setListCardOpacity(0.8, persist: false);
    await provider.setGridCardOpacity(0.75, persist: false);
    await provider.setPanX(0.4, persist: false);
    await provider.setPanY(-0.3, persist: false);

    expect(provider.opacity, closeTo(0.65, 1e-6));
    expect(provider.listCardOpacity, closeTo(0.8, 1e-6));
    expect(provider.gridCardOpacity, closeTo(0.75, 1e-6));
    expect(provider.panX, closeTo(0.4, 1e-6));
    expect(provider.panY, closeTo(-0.3, 1e-6));
    expect(notifications, 5);

    final prefsBeforePersist = await SharedPreferences.getInstance();
    expect(prefsBeforePersist.containsKey('wallpaperOpacity'), isFalse);
    expect(prefsBeforePersist.containsKey('listCardOpacity'), isFalse);
    expect(prefsBeforePersist.containsKey('gridCardOpacity'), isFalse);
    expect(prefsBeforePersist.containsKey('wallpaperPanX'), isFalse);
    expect(prefsBeforePersist.containsKey('wallpaperPanY'), isFalse);

    // Persisting unchanged values writes to disk without extra notifications.
    await provider.setOpacity(0.65, persist: true);
    await provider.setListCardOpacity(0.8, persist: true);
    await provider.setGridCardOpacity(0.75, persist: true);
    await provider.setPanX(0.4, persist: true);
    await provider.setPanY(-0.3, persist: true);

    expect(notifications, 5);
    final prefsAfterPersist = await SharedPreferences.getInstance();
    expect(prefsAfterPersist.getDouble('wallpaperOpacity'), closeTo(0.65, 1e-6));
    expect(prefsAfterPersist.getDouble('listCardOpacity'), closeTo(0.8, 1e-6));
    expect(prefsAfterPersist.getDouble('gridCardOpacity'), closeTo(0.75, 1e-6));
    expect(prefsAfterPersist.getDouble('wallpaperPanX'), closeTo(0.4, 1e-6));
    expect(prefsAfterPersist.getDouble('wallpaperPanY'), closeTo(-0.3, 1e-6));
  });

  test('resetPan resets both axes in a single notification and persists',
      () async {
    final provider = WallpaperProvider();
    await _waitLoaded(provider);

    await provider.setPanX(0.5, persist: false);
    await provider.setPanY(-0.5, persist: false);

    var notifications = 0;
    provider.addListener(() => notifications++);

    await provider.resetPan();
    expect(provider.panX, 0.0);
    expect(provider.panY, 0.0);
    expect(notifications, 1);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble('wallpaperPanX'), 0.0);
    expect(prefs.getDouble('wallpaperPanY'), 0.0);

    // Calling resetPan again when already centered is a no-op.
    await provider.resetPan();
    expect(notifications, 1);
  });

  test('appBarOpacity and navBarOpacity default to 0.9, persist, clamp, and survive clearWallpaper',
      () async {
    final provider = WallpaperProvider();
    await _waitLoaded(provider);

    expect(provider.appBarOpacity, closeTo(0.9, 1e-6));
    expect(provider.navBarOpacity, closeTo(0.9, 1e-6));

    await provider.setAppBarOpacity(0.25, persist: false);
    await provider.setNavBarOpacity(1.2, persist: false);
    expect(provider.appBarOpacity, closeTo(0.25, 1e-6));
    expect(provider.navBarOpacity, closeTo(1.0, 1e-6));

    final prefsBeforePersist = await SharedPreferences.getInstance();
    expect(prefsBeforePersist.containsKey('scheduleAppBarOpacity'), isFalse);
    expect(prefsBeforePersist.containsKey('scheduleNavBarOpacity'), isFalse);

    await provider.setAppBarOpacity(0.25, persist: true);
    await provider.setNavBarOpacity(0.8, persist: true);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble('scheduleAppBarOpacity'), closeTo(0.25, 1e-6));
    expect(prefs.getDouble('scheduleNavBarOpacity'), closeTo(0.8, 1e-6));

    // Reload into a fresh provider instance.
    final reloaded = WallpaperProvider();
    await _waitLoaded(reloaded);
    expect(reloaded.appBarOpacity, closeTo(0.25, 1e-6));
    expect(reloaded.navBarOpacity, closeTo(0.8, 1e-6));

    // clearWallpaper should preserve bar opacity preferences.
    await reloaded.clearWallpaper();
    expect(reloaded.appBarOpacity, closeTo(0.25, 1e-6));
    expect(reloaded.navBarOpacity, closeTo(0.8, 1e-6));
  });

  test('scheduleFabSize and scheduleFabOpacity clamp, persist, and survive clearWallpaper',
      () async {
    final provider = WallpaperProvider();
    await _waitLoaded(provider);

    expect(
      provider.scheduleFabSize,
      closeTo(WallpaperProvider.defaultScheduleFabSize, 1e-6),
    );
    expect(
      provider.scheduleFabOpacity,
      closeTo(WallpaperProvider.defaultScheduleFabOpacity, 1e-6),
    );

    await provider.setScheduleFabSize(80, persist: false);
    await provider.setScheduleFabOpacity(0.05, persist: false);
    expect(
      provider.scheduleFabSize,
      closeTo(WallpaperProvider.maxScheduleFabSize, 1e-6),
    );
    expect(
      provider.scheduleFabOpacity,
      closeTo(WallpaperProvider.minScheduleFabOpacity, 1e-6),
    );

    await provider.setScheduleFabSize(56, persist: true);
    await provider.setScheduleFabOpacity(0.55, persist: true);

    final reloaded = WallpaperProvider();
    await _waitLoaded(reloaded);
    expect(reloaded.scheduleFabSize, closeTo(56, 1e-6));
    expect(reloaded.scheduleFabOpacity, closeTo(0.55, 1e-6));

    await reloaded.clearWallpaper();
    expect(reloaded.scheduleFabSize, closeTo(56, 1e-6));
    expect(reloaded.scheduleFabOpacity, closeTo(0.55, 1e-6));
  });

  group('WallpaperProvider 跨版本更新壁纸路径自愈', () {
    test('iOS 容器 UUID 轮换后（含与不含 wallpaperFileName）均能同步恢复壁纸并持久化',
        () async {
      final newSupportDir =
          await Directory.systemTemp.createTemp('wp_new_uuid_');
      addTearDown(() async {
        if (await newSupportDir.exists()) {
          await newSupportDir.delete(recursive: true);
        }
      });
      final wpDir = Directory(
        '${newSupportDir.path}${Platform.pathSeparator}wallpaper',
      );
      await wpDir.create(recursive: true);
      final actualFile = File(
        '${wpDir.path}${Platform.pathSeparator}current_123456.jpg',
      );
      await actualFile.writeAsBytes(const [0xFF, 0xD8, 0xFF, 0xD9]);

      // 场景 A：仅保存了旧 UUID 绝对路径（模拟从老版本升级上来的用户）
      const staleOldUuidPath =
          '/var/mobile/Containers/Data/Application/OLD-UUID/Library/Application Support/wallpaper/current_123456.jpg';
      SharedPreferences.setMockInitialValues({
        'wallpaperPath': staleOldUuidPath,
      });
      var prefs = await SharedPreferences.getInstance();
      final healedLegacy = WallpaperProvider(
        initialPrefs: prefs,
        appSupportDirPath: newSupportDir.path,
      );
      expect(healedLegacy.wallpaperPath, equals(actualFile.path));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(prefs.getString('wallpaperPath'), equals(actualFile.path));
      expect(
        prefs.getString('wallpaperFileName'),
        equals('current_123456.jpg'),
      );

      // 场景 B：同时保存了旧 UUID 绝对路径与 wallpaperFileName
      SharedPreferences.setMockInitialValues({
        'wallpaperPath': staleOldUuidPath,
        'wallpaperFileName': 'current_123456.jpg',
      });
      prefs = await SharedPreferences.getInstance();
      final healedWithName = WallpaperProvider(
        initialPrefs: prefs,
        appSupportDirPath: newSupportDir.path,
      );
      expect(healedWithName.wallpaperPath, equals(actualFile.path));

      // clearWallpaper 同时清理 wallpaperPath 与 wallpaperFileName
      await healedWithName.clearWallpaper();
      expect(prefs.getString('wallpaperPath'), isNull);
      expect(prefs.getString('wallpaperFileName'), isNull);
    });

    test('将保存在持久化目录外的旧壁纸自动迁移到 ApplicationSupport/wallpaper',
        () async {
      final supportDir = await Directory.systemTemp.createTemp('wp_support_');
      final externalDir = await Directory.systemTemp.createTemp('wp_external_');
      addTearDown(() async {
        if (await supportDir.exists()) {
          await supportDir.delete(recursive: true);
        }
        if (await externalDir.exists()) {
          await externalDir.delete(recursive: true);
        }
      });

      final externalFile = File(
        '${externalDir.path}${Platform.pathSeparator}picked.png',
      );
      await externalFile.writeAsBytes(const [0x89, 0x50, 0x4E, 0x47]);

      SharedPreferences.setMockInitialValues({
        'wallpaperPath': externalFile.path,
      });
      final prefs = await SharedPreferences.getInstance();
      final provider = WallpaperProvider(
        initialPrefs: prefs,
        appSupportDirPath: supportDir.path,
      );

      // 等待异步迁移完成
      for (var i = 0; i < 50; i++) {
        if (provider.wallpaperPath != null &&
            provider.wallpaperPath!.contains(supportDir.path)) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }

      expect(provider.wallpaperPath, isNotNull);
      expect(
        provider.wallpaperPath!.replaceAll('\\', '/'),
        startsWith(
          '${supportDir.path}${Platform.pathSeparator}wallpaper'
              .replaceAll('\\', '/'),
        ),
      );
      expect(await File(provider.wallpaperPath!).exists(), isTrue);
      expect(
        prefs.getString('wallpaperPath'),
        equals(provider.wallpaperPath),
      );
      expect(
        prefs.getString('wallpaperFileName'),
        equals(
          WallpaperProvider.extractWallpaperFileName(provider.wallpaperPath),
        ),
      );
    });
  });
}
