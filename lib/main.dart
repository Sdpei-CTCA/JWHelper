import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/foundation.dart' show kIsWeb, kReleaseMode;
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:JWHelper/core/constants/campus_config.dart';
import 'package:JWHelper/core/security/smart_sdpei_biometric_guard.dart';
import 'package:JWHelper/features/auth/presentation/auth_provider.dart';
import 'package:JWHelper/features/attendance/presentation/attendance_provider.dart';
import 'package:JWHelper/features/attendance/presentation/attendance_web_actions.dart';
import 'package:JWHelper/features/library/presentation/library_provider.dart';
import 'package:JWHelper/features/notice/presentation/notice_entry_style.dart';
import 'package:JWHelper/features/notice/presentation/notice_provider.dart';
import 'package:JWHelper/features/notice/presentation/school_calendar_provider.dart';
import 'package:JWHelper/app/state/data_provider.dart';
import 'package:JWHelper/shared/theme/theme_provider.dart';
import 'package:JWHelper/shared/theme/wallpaper_provider.dart';
import 'package:JWHelper/app/coordinators/session_expired_coordinator.dart';
import 'package:JWHelper/app/navigation/app_navigator.dart';
import 'package:JWHelper/app/presentation/app_biometric_lock_gate.dart';
import 'package:JWHelper/app/presentation/home_screen.dart';
import 'package:JWHelper/infrastructure/network/client.dart';
import 'package:JWHelper/infrastructure/platform/widget_service.dart';
import 'package:JWHelper/app/background/background_sync.dart';
import 'package:JWHelper/app/cache/storage_cleanup_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kReleaseMode) {
    // Release 包静默全部 debugPrint 输出，避免泄露请求地址、票据或用户学号。
    debugPrint = (String? message, {int? wrapWidth}) {};
  }
  // 控制解码图片缓存上限，防止壁纸/公告/校历大图长时间堆积导致后台被杀或 OOM
  final imageCache = PaintingBinding.instance.imageCache;
  imageCache.maximumSize = 120;
  imageCache.maximumSizeBytes = 48 << 20;

  ApiClient.onSessionExpired = SessionExpiredCoordinator.handle;

  // 并行快速读取本地 SharedPreferences 与应用 Support 目录（~4ms），
  // 同步注入主题/壁纸（自动修复 iOS 更新后沙盒容器 UUID 变更）/课表缓存与视图模式，
  // 让 Flutter 第 1 帧直接呈现完整主页面。
  final results = await Future.wait<Object?>([
    CampusConfig.init().then<Object?>((_) => null),
    SharedPreferences.getInstance().then<Object?>(
      (v) => v,
      onError: (Object e) {
        debugPrint('Preflight SharedPreferences failed: $e');
        return null;
      },
    ),
    if (!kIsWeb)
      getApplicationSupportDirectory().then<Object?>(
        (d) => d.path,
        onError: (Object e) {
          debugPrint('Preflight support directory failed: $e');
          return null;
        },
      )
    else
      Future<Object?>.value(null),
  ]);
  final initialPrefs = results[1] as SharedPreferences?;
  final appSupportDirPath = results[2] as String?;

  runApp(
    MyApp(
      initialPrefs: initialPrefs,
      appSupportDirPath: appSupportDirPath,
    ),
  );

  // 非首屏关键初始化延后到首帧渲染完成后的空闲窗口执行，避免阻塞冷启动主线程。
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(_initDeferredServices());
  });
}

Future<void> _initDeferredServices() async {
  await Future<void>.delayed(const Duration(milliseconds: 500));
  unawaited(WidgetService.init());
  unawaited(BackgroundSync.initialize());
  await Future<void>.delayed(const Duration(milliseconds: 1500));
  unawaited(StorageCleanupService.pruneStaleTempFiles());
}

/// 路由切换时自动关闭所有残留 Tooltip，防止点击入口后在新页面残留悬浮提示框。
class _TooltipDismissNavigatorObserver extends NavigatorObserver {
  void _dismiss() => Tooltip.dismissAllToolTips();

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _dismiss();
    super.didPush(route, previousRoute);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _dismiss();
    super.didPop(route, previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _dismiss();
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _dismiss();
    super.didRemove(route, previousRoute);
  }
}

class MyApp extends StatelessWidget {
  const MyApp({
    super.key,
    this.initialPrefs,
    this.appSupportDirPath,
  });

  final SharedPreferences? initialPrefs;
  final String? appSupportDirPath;

  @override
  Widget build(BuildContext context) {
    final prefs = initialPrefs;
    final initialIsGrid = prefs?.getBool('is_grid_schedule') ?? false;

    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider(initialPrefs: prefs)),
        ChangeNotifierProvider(
          create: (_) => AttendanceProvider(deferLoad: prefs != null),
        ),
        // 考勤网页版与首页标题栏之间的操作桥（按钮在标题栏，动作在 tab 页里）
        ChangeNotifierProvider(create: (_) => AttendanceWebActions()),
        ChangeNotifierProvider(
          create: (_) => ThemeProvider(initialPrefs: prefs),
        ),
        ChangeNotifierProvider(
          create: (_) => WallpaperProvider(
            initialPrefs: prefs,
            appSupportDirPath: appSupportDirPath,
          ),
        ),
        ChangeNotifierProvider(
          create: (_) => SmartSdpeiBiometricGuard(initialPrefs: prefs),
        ),
        ChangeNotifierProxyProvider<AuthProvider, DataProvider>(
          create: (_) => DataProvider(initialPrefs: prefs),
          update: (_, auth, data) =>
              data!..updateUsername(auth.currentUsername),
        ),
        // 通知公告复用考勤模块的统一认证登录态，因此挂在 AttendanceProvider 之后。
        ChangeNotifierProxyProvider<AttendanceProvider, NoticeProvider>(
          create: (_) => NoticeProvider(deferInit: prefs != null),
          update: (_, attendance, notice) => notice!..attachAuth(attendance),
        ),
        ChangeNotifierProxyProvider<AttendanceProvider, SchoolCalendarProvider>(
          create: (_) => SchoolCalendarProvider(),
          update: (_, attendance, calendar) => calendar!..attachAuth(attendance),
        ),
        ChangeNotifierProxyProvider<AttendanceProvider, LibraryProvider>(
          create: (_) => LibraryProvider(),
          update: (_, attendance, library) => library!..attachAuth(attendance),
        ),
        ChangeNotifierProvider(
          create: (_) => NoticeEntryStyleProvider(initialPrefs: prefs),
        ),
      ],
      child: Selector2<
          ThemeProvider,
          WallpaperProvider,
          ({
            ThemeMode themeMode,
            Color lp,
            Color dp,
            Color sc,
            Color tc,
            Color lightSurface,
            Color lightAppBar,
            Color lightCard,
            Color darkSurface,
            Color darkAppBar,
            Color darkCard,
          })>(
        selector: (_, themeProvider, wp) => (
          themeMode: themeProvider.themeMode,
          lp: wp.lightPrimary,
          dp: wp.darkPrimary,
          sc: wp.secondaryColor,
          tc: wp.accentColor,
          lightSurface: wp.lightSurface,
          lightAppBar: wp.lightAppBar,
          lightCard: wp.lightCard,
          darkSurface: wp.darkSurface,
          darkAppBar: wp.darkAppBar,
          darkCard: wp.darkCard,
        ),
        child: HomeScreen(
          initialIsGrid: initialIsGrid,
          initialPrefs: prefs,
        ),
        builder: (context, s, home) {
          return MaterialApp(
            navigatorKey: rootNavigatorKey,
            navigatorObservers: [_TooltipDismissNavigatorObserver()],
            title: '教务小助手',
            themeMode: s.themeMode,
            theme: _buildThemeData(
              brightness: Brightness.light,
              primary: s.lp,
              secondary: s.sc,
              tertiary: s.tc,
              surface: s.lightSurface,
              appBar: s.lightAppBar,
              card: s.lightCard,
              navIndicatorAlpha: 0.15,
              dividerColor: Colors.grey.withValues(alpha: 0.15),
            ),
            darkTheme: _buildThemeData(
              brightness: Brightness.dark,
              primary: s.dp,
              secondary: s.sc,
              tertiary: s.tc,
              surface: s.darkSurface,
              appBar: s.darkAppBar,
              card: s.darkCard,
              navIndicatorAlpha: 0.2,
              dividerColor: Colors.white.withValues(alpha: 0.08),
            ),
            home: home,
            builder: (context, child) => AppBiometricLockGate(
              child: child ?? const SizedBox.shrink(),
            ),
            debugShowCheckedModeBanner: false,
          );
        },
      ),
    );
  }

  static ThemeData _buildThemeData({
    required Brightness brightness,
    required Color primary,
    required Color secondary,
    required Color tertiary,
    required Color surface,
    required Color appBar,
    required Color card,
    required double navIndicatorAlpha,
    required Color dividerColor,
  }) {
    return ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: primary,
        primary: primary,
        secondary: secondary,
        tertiary: tertiary,
        surface: surface,
        brightness: brightness,
      ),
      scaffoldBackgroundColor: surface,
      appBarTheme: AppBarTheme(
        backgroundColor: appBar,
        surfaceTintColor: Colors.transparent,
        foregroundColor: primary,
        iconTheme: IconThemeData(color: primary),
        actionsIconTheme: IconThemeData(color: primary),
        titleTextStyle: TextStyle(
          color: primary,
          fontWeight: FontWeight.bold,
          fontSize: 18,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: appBar.withValues(alpha: 0.6),
        surfaceTintColor: Colors.transparent,
        indicatorColor: primary.withValues(alpha: navIndicatorAlpha),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return IconThemeData(color: primary);
          }
          return const IconThemeData(color: Colors.grey);
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return TextStyle(
              color: primary,
              fontWeight: FontWeight.bold,
              fontSize: 12,
            );
          }
          return const TextStyle(color: Colors.grey, fontSize: 12);
        }),
      ),
      cardTheme: CardThemeData(
        color: card,
        surfaceTintColor: Colors.transparent,
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: primary,
        foregroundColor: Colors.white,
      ),
      dividerColor: dividerColor,
      tooltipTheme: const TooltipThemeData(
        waitDuration: Duration(milliseconds: 800),
        showDuration: Duration(milliseconds: 1200),
        triggerMode: TooltipTriggerMode.longPress,
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: ZoomPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: ZoomPageTransitionsBuilder(),
          TargetPlatform.linux: ZoomPageTransitionsBuilder(),
        },
      ),
      useMaterial3: true,
    );
  }
}
