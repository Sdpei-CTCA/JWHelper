import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:JWHelper/app/cache/storage_cleanup_service.dart';
import 'package:JWHelper/shared/theme/liquid_glass.dart';

void main() {
  testWidgets('isAppleLiquidGlass enables only on iOS/macOS platforms',
      (tester) async {
    late bool iosResult;
    late bool androidResult;

    await tester.pumpWidget(
      Theme(
        data: ThemeData(platform: TargetPlatform.iOS),
        child: Builder(builder: (context) {
          iosResult = isAppleLiquidGlass(context);
          return const SizedBox.shrink();
        }),
      ),
    );
    expect(iosResult, isTrue);

    await tester.pumpWidget(
      Theme(
        data: ThemeData(platform: TargetPlatform.android),
        child: Builder(builder: (context) {
          androidResult = isAppleLiquidGlass(context);
          return const SizedBox.shrink();
        }),
      ),
    );
    expect(androidResult, isFalse);
  });

  testWidgets('LiquidGlassFloatingNavBar switches tabs smoothly on tap',
      (tester) async {
    var selected = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.iOS),
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            extendBody: true,
            appBar: AppBar(
              backgroundColor: Colors.transparent,
              flexibleSpace: const LiquidGlassAppBarBackground(),
              title: const Text('教务小助手'),
            ),
            body: const SizedBox.expand(),
            bottomNavigationBar: LiquidGlassFloatingNavBar(
              selectedIndex: selected,
              onDestinationSelected: (idx) => setState(() => selected = idx),
              items: const [
                LiquidGlassNavItem(
                  icon: Icons.calendar_today_outlined,
                  selectedIcon: Icons.calendar_today,
                  label: '课表',
                ),
                LiquidGlassNavItem(
                  icon: Icons.bar_chart_outlined,
                  selectedIcon: Icons.bar_chart,
                  label: '成绩',
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    expect(find.byType(BackdropFilter), findsAtLeastNWidgets(2));
    await tester.tap(find.text('成绩'));
    await tester.pumpAndSettle();
    expect(selected, equals(1));
  });

  testWidgets('LiquidGlassAppBarBackground and FloatingNavBar respect 0% opacity completely',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.iOS),
        home: Scaffold(
          extendBody: true,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            flexibleSpace: const LiquidGlassAppBarBackground(opacity: 0.0),
            title: const Text('透明顶栏'),
          ),
          body: const SizedBox.expand(),
          bottomNavigationBar: LiquidGlassFloatingNavBar(
            selectedIndex: 0,
            opacity: 0.0,
            onDestinationSelected: (_) {},
            items: const [
              LiquidGlassNavItem(
                icon: Icons.calendar_today_outlined,
                selectedIcon: Icons.calendar_today,
                label: '课表',
              ),
              LiquidGlassNavItem(
                icon: Icons.bar_chart_outlined,
                selectedIcon: Icons.bar_chart,
                label: '成绩',
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 透明度设为 0% 时不渲染任何模糊/玻璃层，但标题和底栏图标仍清晰可见
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.text('透明顶栏'), findsOneWidget);
    expect(find.text('课表'), findsOneWidget);
    expect(find.text('成绩'), findsOneWidget);
  });

  testWidgets('LiquidGlassAppBarBackground uses frosted BackdropFilter at opacity > 0 and shrinks at 0',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.iOS),
        home: const Scaffold(
          appBar: PreferredSize(
            preferredSize: Size.fromHeight(56),
            child: LiquidGlassAppBarBackground(opacity: 0.6),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(BackdropFilter), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.iOS),
        home: const Scaffold(
          appBar: PreferredSize(
            preferredSize: Size.fromHeight(56),
            child: LiquidGlassAppBarBackground(opacity: 0.0),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(BackdropFilter), findsNothing);
  });

  test('StorageCleanupService.formatBytes formats KB and MB cleanly', () {
    expect(StorageCleanupService.formatBytes(0), '0 KB');
    expect(StorageCleanupService.formatBytes(512 * 1024), '512 KB');
    expect(StorageCleanupService.formatBytes(15 * 1024 * 1024), '15.0 MB');
  });

  test('StorageCleanupService skips protected wallpaper file while deleting temp files',
      () async {
    final tmpDir = await Directory.systemTemp.createTemp('cleanup_protect_');
    addTearDown(() async {
      if (await tmpDir.exists()) {
        await tmpDir.delete(recursive: true);
      }
    });

    final wallpaperFile = File('${tmpDir.path}${Platform.pathSeparator}picked_wallpaper.jpg');
    final tempApkFile = File('${tmpDir.path}${Platform.pathSeparator}old_update.apk');
    final subDir = Directory('${tmpDir.path}${Platform.pathSeparator}nested');
    await subDir.create();
    final nestedCache = File('${subDir.path}${Platform.pathSeparator}cache.bin');

    await wallpaperFile.writeAsBytes(List<int>.filled(2048, 1));
    await tempApkFile.writeAsBytes(List<int>.filled(4096, 2));
    await nestedCache.writeAsBytes(List<int>.filled(1024, 3));

    final freed = await StorageCleanupService.deleteMatchingInDirectory(
      tmpDir,
      protectedPaths: {wallpaperFile.path},
    );

    expect(await wallpaperFile.exists(), isTrue, reason: '当前壁纸必须保留');
    expect(await tempApkFile.exists(), isFalse, reason: '普通临时文件应被清理');
    expect(await nestedCache.exists(), isFalse, reason: '子目录缓存文件应被清理');
    expect(freed, 4096 + 1024);
  });
}
