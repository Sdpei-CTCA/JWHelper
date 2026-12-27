import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:JWHelper/app/cache/storage_cleanup_service.dart';
import 'package:JWHelper/app/presentation/background_sync_tiles.dart';
import 'package:JWHelper/app/presentation/privacy_disclaimer_dialog.dart';
import 'package:JWHelper/app/presentation/reminder_diagnostics_tile.dart';
import 'package:JWHelper/app/presentation/widget_settings_sheet.dart';
import 'package:JWHelper/app/state/data_provider.dart';
import 'package:JWHelper/core/security/smart_sdpei_biometric_guard.dart';
import 'package:JWHelper/features/attendance/presentation/attendance_account_form.dart';
import 'package:JWHelper/features/attendance/presentation/attendance_provider.dart';
import 'package:JWHelper/features/library/data/book_cover_service.dart';
import 'package:JWHelper/features/library/presentation/library_provider.dart';
import 'package:JWHelper/features/notice/presentation/notice_provider.dart';
import 'package:JWHelper/features/notice/presentation/school_calendar_provider.dart';
import 'package:JWHelper/features/schedule/presentation/wallpaper_settings_screen.dart';
import 'package:JWHelper/infrastructure/notifications/notification_service.dart';
import 'package:JWHelper/infrastructure/platform/widget_permission_service.dart';
import 'package:JWHelper/shared/motion/app_motion.dart';
import 'package:JWHelper/shared/theme/liquid_glass.dart';
import 'package:JWHelper/shared/theme/theme_provider.dart';

/// 申请通知权限；未授权时弹出引导前往系统设置的提示框。
Future<bool> ensureNotificationPermission(
  BuildContext context, {
  required String rationale,
}) async {
  var status = await Permission.notification.status;
  if (!status.isGranted) {
    status = await Permission.notification.request();
  }
  if (status.isGranted) return true;

  if (!context.mounted) return false;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('需要通知权限'),
      content: Text(rationale),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () {
            openAppSettings();
            Navigator.pop(dialogContext);
          },
          child: const Text('去设置'),
        ),
      ],
    ),
  );
  return false;
}

/// 首页「设置与关于」底部弹窗。
///
/// 按「外观与显示 / 课表与校园 / 通知与提醒 / 账号管理 / 关于与反馈」分组呈现，
/// 版本号、课前提醒开关、桌面小组件权限等异步查询在 [initState] 仅发起一次，
/// 避免弹窗刷新时重复创建 Future。
class HomeSettingsSheet extends StatefulWidget {
  const HomeSettingsSheet({
    super.key,
    required this.currentVersion,
    required this.onRestoreSchedule,
    required this.onCheckUpdate,
    required this.onLogout,
  });

  final String currentVersion;
  final VoidCallback onRestoreSchedule;
  final VoidCallback onCheckUpdate;
  final VoidCallback onLogout;

  static Future<void> show(
    BuildContext context, {
    required String currentVersion,
    required VoidCallback onRestoreSchedule,
    required VoidCallback onCheckUpdate,
    required VoidCallback onLogout,
  }) {
    context.read<AttendanceProvider>().ensureLoaded();
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => HomeSettingsSheet(
        currentVersion: currentVersion,
        onRestoreSchedule: onRestoreSchedule,
        onCheckUpdate: onCheckUpdate,
        onLogout: onLogout,
      ),
    );
  }

  @override
  State<HomeSettingsSheet> createState() => _HomeSettingsSheetState();
}

class _HomeSettingsSheetState extends State<HomeSettingsSheet> {
  Future<PackageInfo>? _packageInfoFuture;
  late Future<List<WidgetPermissionRequirement>> _unmetPermissionsFuture;
  late Future<int> _tempBytesFuture;
  bool _reminderEnabled = true;
  bool _examReminderEnabled = true;
  bool _borrowReminderEnabled = true;
  bool _libraryAutoCoverEnabled = true;
  bool _clearingCache = false;

  @override
  void initState() {
    super.initState();
    if (widget.currentVersion.isEmpty) {
      _packageInfoFuture = PackageInfo.fromPlatform();
    }
    _unmetPermissionsFuture = WidgetPermissionService.getUnmetRequirements();
    _tempBytesFuture = StorageCleanupService.estimateTempBytes();
    _loadReminderEnabled();
    _loadLibraryCoverSetting();
  }

  Future<void> _loadLibraryCoverSetting() async {
    final enabled = await BookCoverService.readAutoCoverEnabled();
    if (!mounted) return;
    setState(() => _libraryAutoCoverEnabled = enabled);
  }

  Future<void> _toggleLibraryAutoCover(bool nextValue) async {
    setState(() => _libraryAutoCoverEnabled = nextValue);
    await BookCoverService.saveAutoCoverEnabled(nextValue);
    if (!mounted) return;
    var syncedProvider = false;
    try {
      await context.read<LibraryProvider>().setAutoFetchCovers(nextValue);
      syncedProvider = true;
    } on ProviderNotFoundException {
      // Optional in partial widget trees.
    }
    if (!nextValue && !syncedProvider) {
      await BookCoverService.clearDiskCache();
    }
    if (!mounted) return;
    setState(() {
      _tempBytesFuture = StorageCleanupService.estimateTempBytes();
    });
  }

  Future<void> _handleClearTransientCache() async {
    if (_clearingCache) return;
    setState(() => _clearingCache = true);
    try {
      final freed = await StorageCleanupService.clearTransientStorage();
      if (!mounted) return;
      try {
        context.read<NoticeProvider>().trimMemory(aggressive: true);
      } on ProviderNotFoundException {
        // Optional in partial widget trees.
      }
      try {
        context.read<SchoolCalendarProvider>().trimMemory(aggressive: true);
      } on ProviderNotFoundException {
        // Optional in partial widget trees.
      }
      try {
        context.read<LibraryProvider>().trimMemory();
      } on ProviderNotFoundException {
        // Optional in partial widget trees.
      }
      setState(() {
        _tempBytesFuture = StorageCleanupService.estimateTempBytes();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            freed > 0
                ? '已清理网页与临时缓存，释放 ${StorageCleanupService.formatBytes(freed)}'
                : '已清理网页与内存缓存',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _clearingCache = false);
      }
    }
  }

  Future<void> _loadReminderEnabled() async {
    final service = NotificationService();
    final results = await Future.wait([
      service.isEnabled,
      service.isExamReminderEnabled,
      service.isBorrowReminderEnabled,
    ]);
    if (!mounted) return;
    setState(() {
      _reminderEnabled = results[0];
      _examReminderEnabled = results[1];
      _borrowReminderEnabled = results[2];
    });
  }

  Future<void> _toggleBorrowReminder(bool newValue) async {
    if (newValue) {
      final granted = await ensureNotificationPermission(
        context,
        rationale: '还书到期提醒功能需要通知权限。请在系统设置中允许「教务小助手」发送通知。',
      );
      if (!granted || !mounted) return;
    }

    await NotificationService().setBorrowReminderEnabled(newValue);
    if (!mounted) return;
    setState(() => _borrowReminderEnabled = newValue);

    if (newValue) {
      try {
        await context.read<LibraryProvider>().syncBorrowReminders(force: true);
      } on ProviderNotFoundException {
        // Partial widget trees may not mount LibraryProvider.
      }
    } else {
      await NotificationService().cancelBorrowReminders();
    }
  }

  Future<void> _toggleExamReminder(bool newValue) async {
    if (newValue) {
      final granted = await ensureNotificationPermission(
        context,
        rationale: '考试提醒功能需要通知权限。请在系统设置中允许「教务小助手」发送通知。',
      );
      if (!granted || !mounted) return;
    }

    await NotificationService().setExamReminderEnabled(newValue);
    if (!mounted) return;
    setState(() => _examReminderEnabled = newValue);

    if (newValue) {
      final dataProvider = context.read<DataProvider>();
      if (dataProvider.examsLoaded) {
        await dataProvider.rescheduleExamReminders(force: true);
      } else {
        await dataProvider.loadDefaultExamsForWidget();
      }
    } else {
      await NotificationService().cancelExamReminders();
    }
  }

  Future<void> _toggleClassReminder(bool newValue) async {
    if (newValue) {
      final granted = await ensureNotificationPermission(
        context,
        rationale: '课前提醒功能需要通知权限。请在系统设置中允许「教务小助手」发送通知。',
      );
      if (!granted || !mounted) return;
    }

    await NotificationService().setEnabled(newValue);
    if (!mounted) return;
    setState(() => _reminderEnabled = newValue);

    if (newValue) {
      final dataProvider = context.read<DataProvider>();
      if (dataProvider.scheduleLoaded) {
        await dataProvider.rescheduleScheduleOutputs();
      } else {
        await dataProvider.loadSchedule();
      }
    } else {
      await NotificationService().cancelClassReminders();
    }
  }

  Widget _divider() => const Divider(height: 1, indent: 16, endIndent: 16);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primaryColor = theme.colorScheme.primary;
    final screenHeight = MediaQuery.sizeOf(context).height;

    final content = Column(
      children: [
        Container(
          margin: const EdgeInsets.symmetric(vertical: 12),
          width: 40,
          height: 4,
          decoration: BoxDecoration(
            color: Colors.grey.withValues(alpha: 0.3),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const Text(
          '设置与关于',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            children: [
              _buildHeader(context, primaryColor),
              const SizedBox(height: 20),
              _SettingsSection(
                icon: Icons.palette_outlined,
                title: '外观与显示',
                color: primaryColor,
                children: _buildAppearanceTiles(context, primaryColor),
              ),
              const SizedBox(height: 18),
              _SettingsSection(
                icon: Icons.calendar_month_outlined,
                title: '课表与校园',
                color: primaryColor,
                children: _buildScheduleTiles(context, primaryColor),
              ),
              const SizedBox(height: 18),
              _SettingsSection(
                icon: Icons.notifications_outlined,
                title: '通知与提醒',
                color: primaryColor,
                children: _buildNotificationTiles(theme, primaryColor),
              ),
              const SizedBox(height: 18),
              _SettingsSection(
                icon: Icons.manage_accounts_outlined,
                title: '账号管理',
                color: primaryColor,
                children: _buildAccountTiles(primaryColor),
              ),
              const SizedBox(height: 18),
              _SettingsSection(
                icon: Icons.info_outline,
                title: '关于与反馈',
                color: primaryColor,
                children: _buildAboutTiles(context, primaryColor),
              ),
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    widget.onLogout();
                  },
                  icon: const Icon(Icons.logout, color: Colors.red),
                  label: const Text(
                    '退出登录',
                    style: TextStyle(
                      color: Colors.red,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: Colors.red, width: 1.5),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              const Center(
                child: Text(
                  'GPL3.0 License\nOriginal Author: Chendayday-2025\nRemake by: Sdpei-CTCA',
                  textAlign: TextAlign.center,
                  style:
                      TextStyle(fontSize: 12, color: Colors.grey, height: 1.5),
                ),
              ),
              const SizedBox(height: 28),
            ],
          ),
        ),
      ],
    );

    if (isAppleLiquidGlass(context)) {
      return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: screenHeight * 0.85),
        child: LiquidGlassContainer(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          blurSigma: 28,
          tintAlpha: theme.brightness == Brightness.dark ? 0.68 : 0.76,
          showShadow: false,
          child: content,
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: theme.scaffoldBackgroundColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      constraints: BoxConstraints(
        maxHeight: screenHeight * 0.85,
      ),
      child: content,
    );
  }

  Widget _buildHeader(BuildContext context, Color primaryColor) {
    return Center(
      child: Column(
        children: [
          AppEntrance(
            duration: const Duration(milliseconds: 360),
            beginScale: 0.82,
            curve: AppMotion.springOut,
            child: Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.1),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.asset(
                  'assets/images/logo.png',
                  fit: BoxFit.cover,
                  cacheWidth:
                      (68 * MediaQuery.devicePixelRatioOf(context)).round(),
                  errorBuilder: (context, error, stackTrace) => Container(
                    color: primaryColor,
                    child:
                        const Icon(Icons.school, size: 38, color: Colors.white),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            '教务小助手',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          if (widget.currentVersion.isNotEmpty)
            Text(
              'v${widget.currentVersion}',
              style: const TextStyle(color: Colors.grey, fontSize: 13),
            )
          else
            FutureBuilder<PackageInfo>(
              future: _packageInfoFuture,
              builder: (context, snapshot) {
                if (snapshot.hasData) {
                  return Text(
                    'v${snapshot.data!.version}',
                    style: const TextStyle(color: Colors.grey, fontSize: 13),
                  );
                }
                return const Text(
                  'v...',
                  style: TextStyle(color: Colors.grey, fontSize: 13),
                );
              },
            ),
        ],
      ),
    );
  }

  List<Widget> _buildAppearanceTiles(
    BuildContext context,
    Color primaryColor,
  ) {
    return [
      Consumer<ThemeProvider>(
        builder: (context, themeProvider, _) {
          final (themeText, icon) = switch (themeProvider.themeMode) {
            ThemeMode.system => ('跟随系统', Icons.brightness_auto),
            ThemeMode.light => ('浅色模式', Icons.brightness_7),
            ThemeMode.dark => ('深色模式', Icons.brightness_2),
          };
          return ListTile(
            leading: Icon(icon, color: primaryColor),
            title: const Text('外观主题'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(themeText, style: const TextStyle(color: Colors.grey)),
                const SizedBox(width: 8),
                const Icon(Icons.chevron_right, size: 16, color: Colors.grey),
              ],
            ),
            onTap: themeProvider.toggleTheme,
          );
        },
      ),
      _divider(),
      ListTile(
        leading: Icon(Icons.wallpaper, color: primaryColor),
        title: const Text('课表外观自定义'),
        subtitle: const Text(
          '自定义课表壁纸、配色、透明顶底栏与卡片',
          style: TextStyle(fontSize: 12),
        ),
        trailing: const Icon(Icons.chevron_right, size: 16, color: Colors.grey),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => const WallpaperSettingsScreen(),
            ),
          );
        },
      ),
    ];
  }

  List<Widget> _buildScheduleTiles(
    BuildContext context,
    Color primaryColor,
  ) {
    return [
      Selector<DataProvider, String>(
        selector: (_, d) => d.campus,
        builder: (context, campus, _) {
          return ListTile(
            leading: Icon(Icons.location_city, color: primaryColor),
            title: const Text('当前校区'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(campus, style: const TextStyle(color: Colors.grey)),
                const SizedBox(width: 8),
                const Icon(Icons.compare_arrows, size: 16, color: Colors.grey),
              ],
            ),
            onTap: () async {
              final newCampus = campus == '济南' ? '日照' : '济南';
              await context.read<DataProvider>().setCampus(newCampus);
            },
          );
        },
      ),
      _divider(),
      Selector<DataProvider, ({bool isLocal, bool loading})>(
        selector: (_, d) =>
            (isLocal: d.isScheduleLocalMode, loading: d.scheduleLoading),
        builder: (sheetContext, state, _) {
          return ListTile(
            leading: Icon(Icons.restore, color: primaryColor),
            title: const Text('恢复课表'),
            subtitle: Text(
              state.isLocal
                  ? '当前为自定义课表，点击从教务重新获取'
                  : '从教务网站重新获取最新课表',
              style: const TextStyle(fontSize: 12),
            ),
            trailing: state.loading
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.chevron_right, size: 16, color: Colors.grey),
            onTap: state.loading
                ? null
                : () {
                    Navigator.pop(sheetContext);
                    widget.onRestoreSchedule();
                  },
          );
        },
      ),
      _divider(),
      FutureBuilder<List<WidgetPermissionRequirement>>(
        future: _unmetPermissionsFuture,
        builder: (context, snapshot) {
          final missing = (snapshot.data ?? const [])
              .where((item) => item.detectable)
              .toList();
          final subtitle = !WidgetPermissionService.isHomeWidgetSupported
              ? '当前平台不支持'
              : missing.isNotEmpty
                  ? '缺少权限：${missing.map((e) => e.title).join('、')}'
                  : '添加课表、学业进度到桌面';
          return ListTile(
            leading: Icon(Icons.widgets_outlined, color: primaryColor),
            title: const Text('桌面小组件'),
            subtitle: Text(subtitle, style: const TextStyle(fontSize: 12)),
            trailing:
                const Icon(Icons.chevron_right, size: 16, color: Colors.grey),
            onTap: () => WidgetSettingsSheet.show(context),
          );
        },
      ),
      _divider(),
      SwitchListTile(
        secondary: Icon(Icons.auto_stories_outlined, color: primaryColor),
        title: const Text('图书封面自动获取'),
        subtitle: const Text(
          '按 ISBN 自动加载封面，超过 7 天未使用自动清理缓存',
          style: TextStyle(fontSize: 12),
        ),
        value: _libraryAutoCoverEnabled,
        activeThumbColor: Theme.of(context).colorScheme.secondary,
        onChanged: _toggleLibraryAutoCover,
      ),
    ];
  }

  List<Widget> _buildNotificationTiles(ThemeData theme, Color primaryColor) {
    return [
      SwitchListTile(
        secondary: Icon(Icons.notifications_active, color: primaryColor),
        title: const Text('课前提醒'),
        subtitle:
            const Text('课前10分钟发送本地通知', style: TextStyle(fontSize: 12)),
        value: _reminderEnabled,
        activeThumbColor: theme.colorScheme.secondary,
        onChanged: _toggleClassReminder,
      ),
      _divider(),
      SwitchListTile(
        secondary: Icon(Icons.event_note_outlined, color: primaryColor),
        title: const Text('考试提醒'),
        subtitle: const Text(
          '考前一天 20:00 与开考前30分钟提醒',
          style: TextStyle(fontSize: 12),
        ),
        value: _examReminderEnabled,
        activeThumbColor: theme.colorScheme.secondary,
        onChanged: _toggleExamReminder,
      ),
      _divider(),
      SwitchListTile(
        secondary: Icon(Icons.menu_book_outlined, color: primaryColor),
        title: const Text('还书到期提醒'),
        subtitle: const Text(
          '还书前 3 天、前 1 天与到期日 09:00 提醒',
          style: TextStyle(fontSize: 12),
        ),
        value: _borrowReminderEnabled,
        activeThumbColor: theme.colorScheme.secondary,
        onChanged: _toggleBorrowReminder,
      ),
      _divider(),
      BackgroundSyncTiles(accentColor: primaryColor),
      _divider(),
      ReminderDiagnosticsTile(accentColor: primaryColor),
    ];
  }

  List<Widget> _buildAccountTiles(Color primaryColor) {
    final biometricGuard = SmartSdpeiBiometricGuard.maybeOf(
      context,
      listen: true,
    );
    return [
      Selector<AttendanceProvider, String>(
        selector: (_, p) => p.savedUsername,
        builder: (context, username, _) {
          return ListTile(
            leading: Icon(Icons.how_to_reg_outlined, color: primaryColor),
            title: const Text('智慧考勤账号'),
            subtitle: Text(
              username.isEmpty
                  ? '未配置，用于考勤签到、通知公告与校历'
                  : '已绑定学号: $username',
              style: const TextStyle(fontSize: 12),
            ),
            trailing:
                const Icon(Icons.chevron_right, size: 16, color: Colors.grey),
            onTap: () async {
              final guard = SmartSdpeiBiometricGuard.maybeOf(context);
              if (guard != null && guard.enabled) {
                final ok = await guard.verifyAccess(
                  resourceName: '智慧山体账号设置',
                );
                if (!ok || !context.mounted) return;
              }
              await AttendanceAccountDialog.show(context);
            },
          );
        },
      ),
      if (biometricGuard != null) ...[
        _divider(),
        SwitchListTile(
          secondary: Icon(Icons.lock_outline, color: primaryColor),
          title: const Text('进入应用前验证'),
          subtitle: const Text(
            '打开应用或从后台返回时验证指纹/人脸',
            style: TextStyle(fontSize: 12),
          ),
          value: biometricGuard.appLaunchEnabled,
          activeThumbColor: Theme.of(context).colorScheme.secondary,
          onChanged: (nextValue) async {
            final result = await biometricGuard.setAppLaunchEnabled(nextValue);
            if (!mounted || result.success) return;
            if (result.message.isNotEmpty) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(result.message)),
              );
            }
          },
        ),
        _divider(),
        SwitchListTile(
          secondary: Icon(Icons.fingerprint, color: primaryColor),
          title: const Text('访问智慧山体前验证'),
          subtitle: const Text(
            '进入考勤、公告、校历、数字学生证、图书馆及账号设置前验证指纹/人脸',
            style: TextStyle(fontSize: 12),
          ),
          value: biometricGuard.enabled,
          activeThumbColor: Theme.of(context).colorScheme.secondary,
          onChanged: (nextValue) async {
            final result = await biometricGuard.setEnabled(nextValue);
            if (!mounted || result.success) return;
            if (result.message.isNotEmpty) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(result.message)),
              );
            }
          },
        ),
      ],
    ];
  }

  List<Widget> _buildAboutTiles(BuildContext context, Color primaryColor) {
    return [
      FutureBuilder<int>(
        future: _tempBytesFuture,
        builder: (context, snapshot) {
          final sizeText = snapshot.hasData
              ? '当前临时文件 ${StorageCleanupService.formatBytes(snapshot.data!)}（不影响登录与课表）'
              : '清理考勤网页缓存与临时下载文件';
          return ListTile(
            leading:
                Icon(Icons.cleaning_services_outlined, color: primaryColor),
            title: const Text('清理网页与临时缓存'),
            subtitle: Text(sizeText, style: const TextStyle(fontSize: 12)),
            trailing: _clearingCache
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.chevron_right, size: 16, color: Colors.grey),
            onTap: _clearingCache ? null : _handleClearTransientCache,
          );
        },
      ),
      _divider(),
      ListTile(
        leading: Icon(Icons.update, color: primaryColor),
        title: const Text('检查更新'),
        trailing: const Icon(Icons.chevron_right, size: 16, color: Colors.grey),
        onTap: () {
          Navigator.pop(context);
          widget.onCheckUpdate();
        },
      ),
      _divider(),
      ListTile(
        leading: Icon(Icons.verified_user_outlined, color: primaryColor),
        title: const Text('隐私说明与免责声明'),
        subtitle: const Text(
          '非官方声明、本地加密存储与数据流向说明',
          style: TextStyle(fontSize: 12),
        ),
        trailing: const Icon(Icons.chevron_right, size: 16, color: Colors.grey),
        onTap: () => PrivacyDisclaimerDialog.show(context),
      ),
      _divider(),
      ListTile(
        leading: Icon(Icons.code, color: primaryColor),
        title: const Text('开源仓库'),
        subtitle: const Text(
          'GitHub: Sdpei-CTCA/JWHelper',
          style: TextStyle(fontSize: 12),
        ),
        trailing: const Icon(Icons.open_in_new, size: 16, color: Colors.grey),
        onTap: () =>
            launchUrl(Uri.parse('https://github.com/Sdpei-CTCA/JWHelper')),
      ),
      _divider(),
      ListTile(
        leading: Icon(Icons.feedback, color: primaryColor),
        title: const Text('反馈与交流'),
        subtitle:
            const Text('加入QQ群反馈问题', style: TextStyle(fontSize: 12)),
        trailing: const Icon(Icons.chevron_right, size: 16, color: Colors.grey),
        onTap: () => launchUrl(Uri.parse('https://qm.qq.com/q/YOwkJmn3gc')),
      ),
    ];
  }
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({
    required this.icon,
    required this.title,
    required this.color,
    required this.children,
  });

  final IconData icon;
  final String title;
  final Color color;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 8),
          child: Row(
            children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 6),
              Text(
                title,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),
            ],
          ),
        ),
        Card(
          elevation: 0,
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: Colors.grey.withValues(alpha: 0.2)),
          ),
          child: Column(children: children),
        ),
      ],
    );
  }
}
