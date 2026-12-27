import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:JWHelper/app/presentation/home_settings_sheet.dart';
import 'package:JWHelper/app/state/data_provider.dart';
import 'package:JWHelper/core/security/smart_sdpei_biometric_guard.dart';
import 'package:JWHelper/features/attendance/presentation/attendance_provider.dart';
import 'package:JWHelper/features/notice/presentation/notice_entry_style.dart';
import 'package:JWHelper/features/schedule/presentation/wallpaper_settings_screen.dart';
import 'package:JWHelper/shared/theme/theme_provider.dart';
import 'package:JWHelper/shared/theme/wallpaper_provider.dart';

Future<void> _waitWallpaperLoaded(WallpaperProvider provider) async {
  for (var i = 0; i < 50 && !provider.isLoaded; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  testWidgets('HomeSettingsSheet 展示 5 个清晰的设置分类', (tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider(create: (_) => DataProvider()),
          ChangeNotifierProvider(create: (_) => AttendanceProvider()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: HomeSettingsSheet(
              currentVersion: '1.5.2',
              onRestoreSchedule: () {},
              onCheckUpdate: () {},
              onLogout: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('外观与显示'), findsOneWidget);
    expect(find.text('课表与校园'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('图书封面自动获取'), 200);
    expect(find.text('图书封面自动获取'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('通知与提醒'), 200);
    expect(find.text('通知与提醒'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('账号管理'), 200);
    expect(find.text('账号管理'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('关于与反馈'), 200);
    expect(find.text('关于与反馈'), findsOneWidget);
  });

  testWidgets('HomeSettingsSheet 在挂载生物识别守卫时展示智慧山体验证开关',
      (tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider(create: (_) => DataProvider()),
          ChangeNotifierProvider(create: (_) => AttendanceProvider()),
          ChangeNotifierProvider(create: (_) => SmartSdpeiBiometricGuard()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: HomeSettingsSheet(
              currentVersion: '1.5.4',
              onRestoreSchedule: () {},
              onCheckUpdate: () {},
              onLogout: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('进入应用前验证'), 200);
    expect(find.text('进入应用前验证'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('访问智慧山体前验证'), 200);
    expect(find.text('访问智慧山体前验证'), findsOneWidget);
  });

  testWidgets('WallpaperSettingsScreen 展示 4 个分组卡片并可调节顶底栏不透明度',
      (tester) async {
    late WallpaperProvider wallpaperProvider;
    await tester.runAsync(() async {
      wallpaperProvider = WallpaperProvider();
      await _waitWallpaperLoaded(wallpaperProvider);
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<WallpaperProvider>.value(
            value: wallpaperProvider,
          ),
          ChangeNotifierProvider(create: (_) => NoticeEntryStyleProvider()),
        ],
        child: const MaterialApp(home: WallpaperSettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('效果预览'), findsOneWidget);

    final listScrollable = find.descendant(
      of: find.byType(WallpaperSettingsScreen),
      matching: find.byType(Scrollable),
    ).first;

    await tester.scrollUntilVisible(
      find.text('课表壁纸'),
      250,
      scrollable: listScrollable,
    );
    expect(find.text('课表壁纸'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('透明与层级'),
      250,
      scrollable: listScrollable,
    );
    expect(find.text('透明与层级'), findsOneWidget);
    expect(find.text('顶栏与底栏不透明度'), findsOneWidget);
    expect(find.text('标题栏'), findsOneWidget);
    expect(find.text('底部导航栏'), findsOneWidget);
    expect(find.text('90%'), findsNWidgets(2));

    expect(wallpaperProvider.appBarOpacity, closeTo(0.9, 1e-6));
    expect(wallpaperProvider.navBarOpacity, closeTo(0.9, 1e-6));

    await wallpaperProvider.setAppBarOpacity(0.2, persist: false);
    await wallpaperProvider.setNavBarOpacity(0.75, persist: false);
    await tester.pumpAndSettle();

    expect(find.text('20%'), findsOneWidget);
    expect(find.text('75%'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('主题配色'),
      250,
      scrollable: listScrollable,
    );
    expect(find.text('主题配色'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('首页通知入口'),
      250,
      scrollable: listScrollable,
    );
    expect(find.text('首页通知入口'), findsOneWidget);
  });
}
