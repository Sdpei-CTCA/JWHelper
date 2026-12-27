import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:home_widget/home_widget.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:JWHelper/app/coordinators/evaluation_flow_coordinator.dart';
import 'package:JWHelper/app/coordinators/home_navigation_coordinator.dart';
import 'package:JWHelper/app/coordinators/logout_coordinator.dart';
import 'package:JWHelper/app/presentation/home_settings_sheet.dart';
import 'package:JWHelper/app/presentation/privacy_disclaimer_dialog.dart';
import 'package:JWHelper/app/state/data_provider.dart';
import 'package:JWHelper/app/update/update_service.dart';
import 'package:JWHelper/core/security/smart_sdpei_biometric_guard.dart';
import 'package:JWHelper/features/attendance/presentation/attendance_provider.dart';
import 'package:JWHelper/features/attendance/presentation/attendance_screen.dart';
import 'package:JWHelper/features/attendance/presentation/attendance_web_actions.dart';
import 'package:JWHelper/features/auth/presentation/auth_provider.dart';
import 'package:JWHelper/features/auth/presentation/login_screen.dart';
import 'package:JWHelper/features/evaluation/presentation/evaluation_helper_screen.dart';
import 'package:JWHelper/features/exam/presentation/exam_screen.dart';
import 'package:JWHelper/features/grades/presentation/grades_screen.dart';
import 'package:JWHelper/features/library/presentation/library_provider.dart';
import 'package:JWHelper/features/library/presentation/library_screen.dart';
import 'package:JWHelper/features/notice/presentation/notice_entry_button.dart';
import 'package:JWHelper/features/notice/presentation/notice_entry_style.dart';
import 'package:JWHelper/features/notice/presentation/notice_list_screen.dart';
import 'package:JWHelper/features/notice/presentation/notice_provider.dart';
import 'package:JWHelper/features/notice/presentation/school_calendar_provider.dart';
import 'package:JWHelper/features/progress/presentation/progress_screen.dart';
import 'package:JWHelper/features/schedule/presentation/schedule_screen.dart';
import 'package:JWHelper/features/schedule/presentation/widgets/schedule_wallpaper_layer.dart';
import 'package:JWHelper/infrastructure/notifications/notification_service.dart';
import 'package:JWHelper/infrastructure/platform/widget_permission_service.dart';
import 'package:JWHelper/shared/motion/app_motion.dart';
import 'package:JWHelper/shared/theme/liquid_glass.dart';
import 'package:JWHelper/shared/theme/wallpaper_adaptive_style.dart';
import 'package:JWHelper/shared/theme/wallpaper_provider.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.initialIsGrid, this.initialPrefs});

  /// 冷启动预读的课表视图模式（列表 / 周网格），避免首帧后再切换造成跳变。
  final bool? initialIsGrid;

  /// 冷启动预读的 SharedPreferences，避免首帧后多次重复异步读取。
  final SharedPreferences? initialPrefs;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  int _currentIndex = 0;

  /// 底部 5 个 Tab 均采用首次访问后懒挂载保活，切走时用 Offstage + TickerMode
  /// 保留滚动位置、筛选条件与考勤 WebView，并暂停离屏动画 Ticker。
  /// 考勤 WebView 在离屏超过 5 分钟、退后台超过 3 分钟或收到内存压力时自动卸载释放内存。
  final List<bool> _tabActivated = [true, false, false, false, false];
  Timer? _attendanceReleaseTimer;
  static const Duration _attendanceOffTabReleaseDelay = Duration(minutes: 5);
  static const Duration _attendanceBackgroundReleaseDelay =
      Duration(minutes: 3);

  late final ValueNotifier<bool> _isGridSchedule;
  final ValueNotifier<int> _selectedWeek = ValueNotifier(1);
  final ValueNotifier<bool> _scheduleEditing = ValueNotifier(false);
  final UpdateService _updateService = UpdateService();
  bool _isEvaluationDialogShowing = false;
  StreamSubscription? _sub;
  DataProvider? _dataProvider;

  // Auto-login state
  bool _isAutoLoggingIn = false;
  String? _loginError;
  bool _defaultTabApplied = false;
  bool _openedFromExternalEntry = false;

  /// 通知冷启动：等自动登录完成后再打开通知中心，避免被登录页覆盖。
  bool _pendingNoticeOpen = false;
  String? _prewarmedWallpaperKey;

  late final List<Widget> _pages;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _isGridSchedule = ValueNotifier(widget.initialIsGrid ?? false);
    if (widget.initialIsGrid == null) {
      _initScheduleViewMode();
    }
    _pages = [
      ScheduleScreen(
        isGridViewNotifier: _isGridSchedule,
        selectedWeekNotifier: _selectedWeek,
        editingNotifier: _scheduleEditing,
        allowFullBleedWallpaper: true,
      ),
      const AttendanceScreen(),
      const ExamScreen(),
      const GradesScreen(),
      const ProgressScreen(),
    ];

    _isGridSchedule.addListener(_onGridScheduleChanged);
    _scheduleEditing.addListener(_onScheduleEditingChanged);

    _dataProvider = context.read<DataProvider>();
    _dataProvider!.addListener(_onDataChanged);

    // 若首帧已由 main() 同步水合课表，直接应用默认 Tab（例如考试周自动切到考试页）
    if (_dataProvider!.scheduleLoaded) {
      final defaultTab = HomeNavigationCoordinator.resolveDefaultTab(
        schedule: _dataProvider!.schedule,
        currentWeek: _dataProvider!.currentWeek,
      );
      if (defaultTab != _currentIndex) {
        _currentIndex = defaultTab;
        _tabActivated[defaultTab] = true;
      }
      _defaultTabApplied = true;
    }

    // 所有异步平台通道、自动登录、更新检查与次级缓存全部放到首帧绘制完成之后，
    // 保证系统桌面点开 App 的首帧耗时最短。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _sub = HomeWidget.widgetClicked.listen(_handleWidgetClick);
      _loadCacheAndBoot();
      _scheduleDeferredPostFrameWork();
    });
  }

  /// 延后非关键的后台初始化（更新检查、通知缓存、次级 Tab 缓存），避免与首帧抢占 CPU/IO。
  void _scheduleDeferredPostFrameWork() {
    Future<void>.delayed(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      unawaited(
        PrivacyDisclaimerDialog.showIfNeeded(
          context,
          prefs: widget.initialPrefs,
        ),
      );
      final data = context.read<DataProvider>();
      data.loadGradesFromCache();
      data.loadProgressFromCache();
      try {
        unawaited(context.read<NoticeProvider>().initialize());
      } on ProviderNotFoundException {
        // Ignore in partial test trees.
      }
    });
    Future<void>.delayed(const Duration(milliseconds: 1200), () {
      if (!mounted) return;
      _updateService.init();
    });
  }

  Future<void> _onGridScheduleChanged() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('is_grid_schedule', _isGridSchedule.value);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final wp = context.read<WallpaperProvider>();
    final path = wp.wallpaperPath;
    if (path == null || path.isEmpty) return;
    final cacheWidth = (MediaQuery.sizeOf(context).width *
            MediaQuery.devicePixelRatioOf(context))
        .round();
    final key = '$path@$cacheWidth';
    if (_prewarmedWallpaperKey == key) return;
    _prewarmedWallpaperKey = key;
    // 复用 ScheduleWallpaperLayer 的精确 ResizeImage key 提前解码壁纸纹理，消除首帧绘制抖动。
    precacheImage(
      ResizeImage(FileImage(File(path)), width: cacheWidth),
      context,
    ).catchError((_) {});
  }

  /// 纯磁盘缓存兜底与后续登录初始化（若 main() 已同步水合课表，此处跳过重复解码）。
  void _loadCacheAndBoot() {
    final cachedPrefs = widget.initialPrefs;
    if (cachedPrefs != null) {
      _bootWithPrefs(cachedPrefs);
      return;
    }
    SharedPreferences.getInstance().then((prefs) {
      if (!mounted) return;
      _bootWithPrefs(prefs);
    });
  }

  void _bootWithPrefs(SharedPreferences prefs) {
    final username = prefs.getString('username') ?? '';
    if (username.isNotEmpty) {
      final data = context.read<DataProvider>();
      data.setUsernameDirectly(username);
      if (!data.scheduleLoaded) {
        data.loadScheduleFromCache();
      }
    }
    unawaited(_initApp(prefs));
  }

  Future<void> _initApp(SharedPreferences prefs) async {
    if (!mounted) return;
    final auth = context.read<AuthProvider>();
    final data = context.read<DataProvider>();

    // 若 main() 已同步预读 prefs，此处直接短路返回，省去冗余磁盘读取与 rebuild。
    await auth.loadSavedPreferences();
    if (!mounted) return;

    _onDataChanged();
    // 并行启动非阻塞外部入口检测，避免串行等待拖慢自动登录与校区提示。
    unawaited(_checkWidgetLaunch());
    unawaited(_initNotificationNavigation());

    // Try auto-login only when this session is not already authenticated.
    final hasSavedUser = prefs.getBool('auto_login') ?? false;
    final savedUsername = prefs.getString('username') ?? '';

    if (!auth.isLoggedIn) {
      if (hasSavedUser && savedUsername.isNotEmpty) {
        setState(() => _isAutoLoggingIn = true);
        final error = await auth.performAutoLogin();
        if (mounted) {
          setState(() {
            _isAutoLoggingIn = false;
            _loginError = error;
          });
          if (error == null && auth.isLoggedIn) {
            if (auth.isOfflineMode) {
              data.prepareOfflineLoginData();
            } else {
              await data.prepareOnlineLoginData();
            }
            if (mounted) _onDataChanged();
          }
        }
      } else {
        if (mounted) {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(builder: (_) => const LoginScreen()),
          );
        }
        return;
      }
    }

    // LoginScreen may have already refreshed data; avoid duplicate network calls.
    if (auth.isLoggedIn && !data.scheduleLoaded && !data.scheduleLoading) {
      if (auth.isOfflineMode) {
        data.prepareOfflineLoginData();
      } else {
        data.loadSchedule();
      }
    }

    if (mounted) await _checkCampusSetting();

    // 通知检查不阻塞首屏：静默拉一次，并处理「点通知冷启动」的待办跳转。
    unawaited(_checkNoticesInBackground());
    _maybeOpenPendingNotice();
  }

  void _promptWidgetPermissionsIfNeeded() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        WidgetPermissionService.promptIfNeeded(context);
      }
    });
  }

  Future<void> _initScheduleViewMode() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    if (prefs.containsKey('is_grid_schedule')) {
      _isGridSchedule.value = prefs.getBool('is_grid_schedule') ?? false;
    }
  }

  Future<void> _checkCampusSetting() async {
    final prefs = await SharedPreferences.getInstance();
    if (!prefs.containsKey('campus_prompt_shown')) {
      if (!mounted) return;
      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) {
          String selectedCampus = '济南';
          return StatefulBuilder(
            builder: (context, setState) {
              return AlertDialog(
                title: const Text('选择校区'),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      '请选择您的所在校区，以便应用能够为您提供准确的上课时间表。您稍后可以在“关于我们”中更改。',
                    ),
                    const SizedBox(height: 16),
                    RadioGroup<String>(
                      groupValue: selectedCampus,
                      onChanged: (value) =>
                          setState(() => selectedCampus = value!),
                      child: const Column(
                        children: [
                          RadioListTile<String>(
                            title: Text('济南校区'),
                            value: '济南',
                          ),
                          RadioListTile<String>(
                            title: Text('日照校区'),
                            value: '日照',
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                actions: [
                  TextButton(
                    onPressed: () async {
                      final data =
                          Provider.of<DataProvider>(context, listen: false);
                      await data.setCampus(selectedCampus);
                      await prefs.setBool('campus_prompt_shown', true);
                      if (context.mounted) Navigator.of(context).pop();
                    },
                    child: const Text('确定'),
                  ),
                ],
              );
            },
          );
        },
      );
    }

    _promptWidgetPermissionsIfNeeded();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _attendanceReleaseTimer?.cancel();
    _sub?.cancel();
    _isGridSchedule.removeListener(_onGridScheduleChanged);
    _isGridSchedule.dispose();
    _selectedWeek.dispose();
    _scheduleEditing.removeListener(_onScheduleEditingChanged);
    _scheduleEditing.dispose();
    _dataProvider?.removeListener(_onDataChanged);
    _updateService.dispose();
    if (NotificationService.onNotificationSelected == _openTabForToken) {
      NotificationService.onNotificationSelected = null;
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_currentIndex == HomeNavigationCoordinator.attendanceTab) {
        _attendanceReleaseTimer?.cancel();
      }
      unawaited(_checkNoticesInBackground());
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      SmartSdpeiBiometricGuard.maybeOf(context)?.lockAllOnBackground();
      _trimMemoryCaches(aggressive: false);
      _scheduleAttendanceWebViewRelease(_attendanceBackgroundReleaseDelay);
    }
  }

  @override
  void didHaveMemoryPressure() {
    PaintingBinding.instance.imageCache.clear();
    _trimMemoryCaches(aggressive: true);
    _releaseAttendanceWebViewIfInactive();
  }

  void _syncAttendanceReleaseSchedule(int nextIndex) {
    if (nextIndex == HomeNavigationCoordinator.attendanceTab) {
      _attendanceReleaseTimer?.cancel();
      _attendanceReleaseTimer = null;
    } else if (_tabActivated[HomeNavigationCoordinator.attendanceTab]) {
      _scheduleAttendanceWebViewRelease(_attendanceOffTabReleaseDelay);
    }
  }

  void _scheduleAttendanceWebViewRelease(Duration delay) {
    if (!_tabActivated[HomeNavigationCoordinator.attendanceTab]) return;
    _attendanceReleaseTimer?.cancel();
    _attendanceReleaseTimer = Timer(delay, () {
      _attendanceReleaseTimer = null;
      _releaseAttendanceWebViewIfInactive();
    });
  }

  void _releaseAttendanceWebViewIfInactive() {
    if (!mounted) return;
    const attendanceIdx = HomeNavigationCoordinator.attendanceTab;
    if (_currentIndex == attendanceIdx || !_tabActivated[attendanceIdx]) {
      return;
    }
    setState(() {
      _tabActivated[attendanceIdx] = false;
    });
  }

  void _trimMemoryCaches({required bool aggressive}) {
    if (!mounted) return;
    try {
      context.read<NoticeProvider>().trimMemory(aggressive: aggressive);
    } on ProviderNotFoundException {
      // Partial widget trees in tests may omit optional providers.
    }
    try {
      context.read<SchoolCalendarProvider>().trimMemory(aggressive: aggressive);
    } on ProviderNotFoundException {
      // Partial widget trees in tests may omit optional providers.
    }
    try {
      context.read<LibraryProvider>().trimMemory(aggressive: aggressive);
    } on ProviderNotFoundException {
      // Partial widget trees in tests may omit optional providers.
    }
  }

  Future<void> _checkNoticesInBackground() async {
    if (!mounted) return;
    try {
      await context.read<NoticeProvider>().checkForNewInBackground();
    } catch (e) {
      debugPrint('Notice background check failed: $e');
    }
  }

  Future<void> _openNoticeCenter() async {
    if (!mounted) return;
    final guard = SmartSdpeiBiometricGuard.maybeOf(context);
    if (guard != null &&
        !await guard.verifyAccess(resourceName: '通知公告与校历')) {
      return;
    }
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    NoticeListScreen.open(context);
  }

  void _maybeOpenPendingNotice() {
    if (!_pendingNoticeOpen || !mounted) return;
    if (!context.read<AuthProvider>().isLoggedIn) return;
    _pendingNoticeOpen = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_openNoticeCenter());
    });
  }

  Widget _buildNoticeAction(
    BuildContext context, {
    Color? foregroundOverride,
    Color? outlineColor,
  }) {
    final unread = context.select<NoticeProvider, int>((p) => p.unreadCount);
    return Consumer<NoticeEntryStyleProvider>(
      builder: (context, style, _) {
        return NoticeEntryButton(
          unread: unread,
          mode: style.mode,
          fill: style.fill,
          onTap: _openNoticeCenter,
          compact: true,
          foregroundOverride: foregroundOverride,
          outlineColor: outlineColor,
        );
      },
    );
  }

  Future<void> _checkWidgetLaunch() async {
    try {
      final uri = await HomeWidget.initiallyLaunchedFromHomeWidget();
      if (uri != null) {
        _openedFromExternalEntry = true;
      }
      _handleWidgetClick(uri);
    } catch (e) {
      debugPrint('Error checking widget launch: $e');
    }
  }

  void _handleWidgetClick(Uri? uri) {
    if (!mounted || uri == null) return;
    _openTabForToken(uri.host);
  }

  Future<void> _initNotificationNavigation() async {
    final service = NotificationService();
    NotificationService.onNotificationSelected = _openTabForToken;

    try {
      await service.init();
      final payload = await service.consumeLaunchPayload();
      if (payload != null && mounted) {
        _openTabForToken(payload);
      }
    } catch (e) {
      debugPrint('Error checking notification launch: $e');
    }
  }

  void _openTabForToken(String? token) {
    if (!mounted) return;

    if (token == NotificationService.noticePayload) {
      _pendingNoticeOpen = true;
      _maybeOpenPendingNotice();
      return;
    }

    if (token == NotificationService.libraryBorrowPayload) {
      Navigator.of(context).popUntil((route) => route.isFirst);
      LibraryScreen.open(context, initialTab: 2);
      return;
    }

    final nextIndex = HomeNavigationCoordinator.tabIndexFromToken(token);
    if (nextIndex == null) return;

    Navigator.of(context).popUntil((route) => route.isFirst);

    setState(() {
      _currentIndex = nextIndex;
      _tabActivated[nextIndex] = true;
      if (nextIndex != 0 && _scheduleEditing.value) {
        _scheduleEditing.value = false;
      }
      _openedFromExternalEntry = true;
      _defaultTabApplied = true;
    });
    _syncAttendanceReleaseSchedule(nextIndex);
  }

  void _applyDefaultTabIfNeeded() {
    if (_defaultTabApplied || _openedFromExternalEntry || !mounted) return;

    final data = context.read<DataProvider>();
    if (!data.scheduleLoaded) return;

    final nextIndex = HomeNavigationCoordinator.resolveDefaultTab(
      schedule: data.schedule,
      currentWeek: data.currentWeek,
    );
    if (_currentIndex != nextIndex) {
      setState(() {
        _currentIndex = nextIndex;
        _tabActivated[nextIndex] = true;
        _defaultTabApplied = true;
      });
    } else {
      _defaultTabApplied = true;
    }
  }

  void _onDataChanged() {
    if (!mounted) return;
    final data = context.read<DataProvider>();
    if (EvaluationFlowCoordinator.shouldShowDialog(
      evaluationRequired: data.evaluationRequired,
      dialogShowing: _isEvaluationDialogShowing,
    )) {
      _showEvaluationDialog();
    }
    _applyDefaultTabIfNeeded();
  }

  Future<void> _showEvaluationDialog() async {
    _isEvaluationDialogShowing = true;
    final data = context.read<DataProvider>();

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        final colorScheme = Theme.of(context).colorScheme;
        final textTheme = Theme.of(context).textTheme;

        return Dialog(
          backgroundColor: colorScheme.surface,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: colorScheme.tertiaryContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.assignment_late_outlined,
                    color: colorScheme.onTertiaryContainer,
                    size: 32,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  '需要进行教学评价',
                  style: textTheme.titleLarge?.copyWith(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  '系统检测到您未完成教学评价，导致数据无法加载。\n请优先完成评价。',
                  textAlign: TextAlign.center,
                  style: textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    fontSize: 14,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () =>
                            EvaluationFlowCoordinator.openWebEvaluation(
                                context),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: colorScheme.primary,
                          side: BorderSide(color: colorScheme.outline),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10)),
                        ),
                        child: const Text('网页评价'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: () async {
                          Navigator.of(context).pop();
                          await EvaluationFlowCoordinator.openHelperAndReset(
                            openHelper: () async {
                              await Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) =>
                                      const EvaluationHelperScreen(),
                                ),
                              );
                            },
                            resetEvaluationState: data.resetEvaluationState,
                          );
                        },
                        style: FilledButton.styleFrom(
                          backgroundColor: colorScheme.primary,
                          foregroundColor: colorScheme.onPrimary,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10)),
                        ),
                        child: const Text('手动评教'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
    _isEvaluationDialogShowing = false;
  }

  Widget _buildAboutIcon() => _updateService.buildAboutIcon();

  void _onScheduleEditingChanged() {
    if (mounted) setState(() {});
  }

  List<Widget> _buildAttendanceActions(BuildContext context) {
    return [
      Consumer<AttendanceWebActions>(
        builder: (context, actions, _) {
          if (!actions.isReady) {
            return const SizedBox.shrink();
          }
          final username = context.select<AttendanceProvider, String>(
            (provider) => provider.savedUsername,
          );
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                icon: const Icon(Icons.refresh, size: 20),
                tooltip: '重新加载考勤页面',
                visualDensity: VisualDensity.compact,
                onPressed: actions.reload,
              ),
              IconButton(
                icon: const Icon(Icons.lock_reset, size: 20),
                tooltip: '重新登录智慧考勤',
                visualDensity: VisualDensity.compact,
                onPressed: actions.relogin,
              ),
              IconButton(
                icon: const Icon(Icons.manage_accounts_outlined, size: 20),
                tooltip:
                    username.isEmpty ? '配置智慧考勤账号' : '智慧考勤账号: $username',
                visualDensity: VisualDensity.compact,
                onPressed: actions.editAccount,
              ),
              IconButton(
                icon: const Icon(Icons.open_in_browser, size: 20),
                tooltip: '用浏览器打开',
                visualDensity: VisualDensity.compact,
                onPressed: actions.openInBrowser,
              ),
            ],
          );
        },
      ),
    ];
  }

  void _showUpdateDialog() {
    showDialog(
      context: context,
      builder: (dialogContext) {
        final screenSize = MediaQuery.sizeOf(dialogContext);
        return Dialog(
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 20.0, vertical: 24.0),
          child: Container(
            constraints: BoxConstraints(
              maxHeight: screenSize.height * 0.8,
              maxWidth: screenSize.width * 0.9,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Padding(
                  padding: EdgeInsets.all(16.0),
                  child: Text(
                    '版本更新',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16.0),
                      child: _updateService.buildUpdateSection(context),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 16.0, vertical: 8.0),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: const Text('关闭'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _performLogout() async {
    if (!mounted) return;
    final auth = context.read<AuthProvider>();
    final data = context.read<DataProvider>();
    final navigator = Navigator.of(context);
    await LogoutCoordinator.execute(
      logoutAuth: auth.logout,
      clearData: data.clearAll,
    );
    if (!mounted) return;
    navigator.pushReplacement(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
    );
  }

  void _showSettingsDialog() {
    HomeSettingsSheet.show(
      context,
      currentVersion: _updateService.currentVersion,
      onRestoreSchedule: () {
        if (!mounted) return;
        confirmAndRestoreSchedule(context, context.read<DataProvider>());
      },
      onCheckUpdate: _showUpdateDialog,
      onLogout: _performLogout,
    );
  }

  Widget _buildWeekSubtitle(
    BuildContext context,
    bool isLocalMode,
    String text, {
    required Color color,
    Color? outlineColor,
    Color? iconColor,
  }) {
    final style = TextStyle(
      color: color,
      fontSize: 12,
      fontWeight: FontWeight.normal,
    );
    if (!isLocalMode) {
      return OutlinedAdaptiveText(
        text,
        style: style,
        outlineColor: outlineColor,
        strokeWidth: 1.8,
      );
    }
    return InkWell(
      borderRadius: BorderRadius.circular(4),
      onTap: () {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('当前为自定义课表，不与教务同步'),
            action: SnackBarAction(
              label: '恢复',
              onPressed: () => confirmAndRestoreSchedule(
                context,
                context.read<DataProvider>(),
              ),
            ),
          ),
        );
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          OutlinedAdaptiveText(
            text,
            style: style,
            outlineColor: outlineColor,
            strokeWidth: 1.8,
          ),
          const SizedBox(width: 3),
          Icon(
            Icons.edit_calendar,
            size: 12,
            color: iconColor ?? Theme.of(context).colorScheme.primary,
            shadows: outlineColor != null
                ? [Shadow(color: outlineColor, blurRadius: 2.5)]
                : null,
          ),
        ],
      ),
    );
  }

  Widget _buildAppBarSubtitle({
    Color color = Colors.grey,
    Color? outlineColor,
    Color? iconColor,
  }) {
    return Selector<
        DataProvider,
        ({
          bool termUnavailable,
          String? termSubtitle,
          bool keptStale,
          String? keptStaleSubtitle,
          int daysUntilStart,
          int currentWeek,
          bool isLocalMode,
        })>(
      selector: (_, d) => (
        termUnavailable: d.isScheduleTermUnavailable,
        termSubtitle: d.scheduleTermSubtitle,
        keptStale: d.isScheduleKeptStaleCache,
        keptStaleSubtitle: d.scheduleKeptStaleSubtitle,
        daysUntilStart: d.daysUntilStart,
        currentWeek: d.currentWeek,
        isLocalMode: d.isScheduleLocalMode,
      ),
      builder: (context, s, _) {
        final plainStyle = TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.normal,
        );
        if (s.termUnavailable) {
          return OutlinedAdaptiveText(
            s.termSubtitle ?? '假期或未发课表',
            style: plainStyle,
            outlineColor: outlineColor,
            strokeWidth: 1.8,
          );
        }
        if (s.keptStale) {
          return OutlinedAdaptiveText(
            s.keptStaleSubtitle ?? '已保留本地课表',
            style: plainStyle,
            outlineColor: outlineColor,
            strokeWidth: 1.8,
          );
        }
        if (s.daysUntilStart > 0) {
          return _buildWeekSubtitle(
            context,
            s.isLocalMode,
            '距新学期还有${s.daysUntilStart}天',
            color: color,
            outlineColor: outlineColor,
            iconColor: iconColor,
          );
        }
        if (s.currentWeek > 0) {
          return _buildWeekSubtitle(
            context,
            s.isLocalMode,
            '第${s.currentWeek}周',
            color: color,
            outlineColor: outlineColor,
            iconColor: iconColor,
          );
        }
        if (s.isLocalMode) {
          return _buildWeekSubtitle(
            context,
            true,
            '自定义课表',
            color: color,
            outlineColor: outlineColor,
            iconColor: iconColor,
          );
        }
        return const SizedBox.shrink();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    _tabActivated[_currentIndex] = true;

    final editingThisTab = _currentIndex == 0 && _scheduleEditing.value;
    final showLoginErrorPill = !_isAutoLoggingIn &&
        _loginError != null &&
        !context.select<AuthProvider, bool>((a) => a.isLoggedIn);
    final barStyle = context.select<
        WallpaperProvider,
        ({
          bool hasWallpaper,
          double opacity,
          double appBarOpacity,
          double navBarOpacity,
          double topLuminance,
          double bodyLuminance,
          double bottomLuminance,
        })>(
      (w) => (
        hasWallpaper: w.wallpaperPath != null,
        opacity: w.opacity,
        appBarOpacity: w.appBarOpacity,
        navBarOpacity: w.navBarOpacity,
        topLuminance: w.topLuminance,
        bodyLuminance: w.bodyLuminance,
        bottomLuminance: w.bottomLuminance,
      ),
    );
    final isScheduleTab = _currentIndex == 0;
    final useLiquidGlass = isAppleLiquidGlass(context);
    final extendAppBar =
        useLiquidGlass || (isScheduleTab && barStyle.appBarOpacity < 1.0);
    final extendNavBar =
        useLiquidGlass || (isScheduleTab && barStyle.navBarOpacity < 1.0);
    final showFullBleedWallpaper = isScheduleTab &&
        (barStyle.appBarOpacity < 1.0 || barStyle.navBarOpacity < 1.0);
    final theme = Theme.of(context);
    final baseBarColor =
        theme.appBarTheme.backgroundColor ?? theme.colorScheme.surface;
    final adaptive = isScheduleTab
        ? WallpaperAdaptivePalette.resolve(
            hasWallpaper: barStyle.hasWallpaper,
            wallpaperTopLuma: barStyle.topLuminance,
            wallpaperBodyLuma: barStyle.bodyLuminance,
            wallpaperBottomLuma: barStyle.bottomLuminance,
            wallpaperFadeOpacity: barStyle.opacity,
            appBarOpacity: barStyle.appBarOpacity,
            navBarOpacity: barStyle.navBarOpacity,
            scaffoldBgColor: theme.scaffoldBackgroundColor,
            barBgColor: baseBarColor,
            primaryColor: theme.colorScheme.primary,
            isDarkTheme: theme.brightness == Brightness.dark,
          )
        : null;
    final appBarIconShadows = (adaptive != null && adaptive.useAppBarOutline)
        ? <Shadow>[
            Shadow(color: adaptive.appBarOutlineColor!, blurRadius: 3),
          ]
        : null;

    return PopScope(
      canPop: !editingThisTab,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _scheduleEditing.value) {
          _scheduleEditing.value = false;
        }
      },
      child: Stack(
        children: [
          Positioned.fill(
            child: ColoredBox(color: theme.scaffoldBackgroundColor),
          ),
          if (showFullBleedWallpaper) const ScheduleWallpaperLayer(),
          Scaffold(
            backgroundColor: showFullBleedWallpaper
                ? Colors.transparent
                : theme.scaffoldBackgroundColor,
            extendBodyBehindAppBar: extendAppBar,
            extendBody: extendNavBar,
            appBar: AppBar(
              backgroundColor: useLiquidGlass
                  ? Colors.transparent
                  : (isScheduleTab
                      ? baseBarColor.withValues(alpha: barStyle.appBarOpacity)
                      : theme.appBarTheme.backgroundColor),
              foregroundColor: adaptive?.appBarIconColor,
              iconTheme: adaptive != null
                  ? IconThemeData(
                      color: adaptive.appBarIconColor,
                      shadows: appBarIconShadows,
                    )
                  : null,
              actionsIconTheme: adaptive != null
                  ? IconThemeData(
                      color: adaptive.appBarIconColor,
                      shadows: appBarIconShadows,
                    )
                  : null,
              systemOverlayStyle: adaptive != null && adaptive.useAppBarOutline
                  ? (adaptive.isAppBarDark
                      ? SystemUiOverlayStyle.light
                      : SystemUiOverlayStyle.dark)
                  : null,
              flexibleSpace: useLiquidGlass
                  ? LiquidGlassAppBarBackground(
                      opacity: isScheduleTab ? barStyle.appBarOpacity : 1.0,
                    )
                  : null,
              surfaceTintColor: Colors.transparent,
              scrolledUnderElevation: 0,
              centerTitle: false,
          titleSpacing: 8,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedSwitcher(
                duration: AppMotion.fast,
                switchInCurve: AppMotion.easeOut,
                switchOutCurve: Curves.easeIn,
                child: OutlinedAdaptiveText(
                  editingThisTab ? '编辑课表' : '教务小助手',
                  key: ValueKey(editingThisTab),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  outlineColor: adaptive?.appBarOutlineColor,
                  strokeWidth: 2.4,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 17,
                    color: adaptive?.appBarTitleColor,
                  ),
                ),
              ),
              _buildAppBarSubtitle(
                color: adaptive?.appBarSubtitleColor ?? Colors.grey,
                outlineColor: adaptive?.appBarOutlineColor,
                iconColor: adaptive?.appBarIconColor,
              ),
            ],
          ),
          elevation: 0,
          actions: [
            if (editingThisTab) ...[
              ValueListenableBuilder<bool>(
                valueListenable: _isGridSchedule,
                builder: (context, isGrid, _) {
                  if (!isGrid) return const SizedBox.shrink();
                  return _ScheduleWeekStepper(
                    selectedWeekNotifier: _selectedWeek,
                    foregroundColor: adaptive?.appBarIconColor,
                    outlineColor: adaptive?.appBarOutlineColor,
                  );
                },
              ),
              TextButton(
                onPressed: () => _scheduleEditing.value = false,
                child: OutlinedAdaptiveText(
                  '完成',
                  outlineColor: adaptive?.appBarOutlineColor,
                  strokeWidth: 2.0,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: adaptive?.appBarTitleColor,
                  ),
                ),
              ),
            ] else ...[
              if (_currentIndex == 0)
                Selector<DataProvider, bool>(
                  selector: (_, d) => d.isScheduleTermUnavailable,
                  builder: (context, termUnavailable, _) {
                    return ValueListenableBuilder<bool>(
                      valueListenable: _isGridSchedule,
                      builder: (context, isGrid, _) {
                        if (isGrid) {
                          if (termUnavailable) {
                            return IconButton(
                              icon: const AppIconMorph(
                                iconKey: ValueKey('grid_icon'),
                                child: Icon(Icons.view_agenda, size: 20),
                              ),
                              tooltip: '切换视图',
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                  minWidth: 32, minHeight: 32),
                              onPressed: () => _isGridSchedule.value = false,
                            );
                          }
                          return Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _ScheduleWeekStepper(
                                selectedWeekNotifier: _selectedWeek,
                                foregroundColor: adaptive?.appBarIconColor,
                                outlineColor: adaptive?.appBarOutlineColor,
                              ),
                              IconButton(
                                icon: const AppIconMorph(
                                  iconKey: ValueKey('grid_icon_compact'),
                                  child: Icon(Icons.view_agenda, size: 18),
                                ),
                                tooltip: '切换视图',
                                padding: EdgeInsets.zero,
                                visualDensity: VisualDensity.compact,
                                constraints: const BoxConstraints(
                                    minWidth: 26, minHeight: 32),
                                onPressed: () => _isGridSchedule.value = false,
                              ),
                            ],
                          );
                        }
                        return IconButton(
                          icon: const AppIconMorph(
                            iconKey: ValueKey('list_icon'),
                            child: Icon(Icons.view_headline),
                          ),
                          tooltip: '切换视图',
                          onPressed: () => _isGridSchedule.value = true,
                        );
                      },
                    );
                  },
                ),
              if (_currentIndex == HomeNavigationCoordinator.attendanceTab)
                ..._buildAttendanceActions(context),
              if (_currentIndex != HomeNavigationCoordinator.attendanceTab)
                _buildNoticeAction(
                  context,
                  foregroundOverride: adaptive?.useAppBarOutline == true
                      ? adaptive?.appBarIconColor
                      : null,
                  outlineColor: adaptive?.appBarOutlineColor,
                ),
              IconButton(
                icon: _buildAboutIcon(),
                tooltip: '设置',
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                onPressed: _showSettingsDialog,
              ),
            ],
          ],
        ),
        body: Builder(
          builder: (bodyContext) {
            final bodyPadding = MediaQuery.paddingOf(bodyContext);
            final bottomOffset = extendNavBar ? bodyPadding.bottom : 0.0;
            // iOS 液态玻璃开启全屏穿透顶/底栏，非课表 Tab 统一补齐顶部栏安全距离，
            // 让滚动内容从玻璃底栏下方自然流过而不会被顶栏遮挡。
            Widget wrapTab(int index, Widget page) {
              if (!useLiquidGlass || index == 0) return page;
              return Padding(
                padding: EdgeInsets.only(top: bodyPadding.top),
                child: MediaQuery.removePadding(
                  context: bodyContext,
                  removeTop: true,
                  child: page,
                ),
              );
            }

            return Stack(
              children: [
                for (int i = 0; i < _pages.length; i++)
                  if (_tabActivated[i])
                    AppTabPresence(
                      active: _currentIndex == i,
                      animate: i != 0,
                      child: wrapTab(i, _pages[i]),
                    ),
                if (_isAutoLoggingIn)
                  _FloatingStatusPill(
                    bottom: 24 + bottomOffset,
                    backgroundColor: Theme.of(context)
                        .colorScheme
                        .surface
                        .withValues(alpha: 0.9),
                    shadowAlpha: 0.1,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '正在自动登录...',
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                  )
                else if (showLoginErrorPill)
                  _FloatingStatusPill(
                    bottom: 24 + bottomOffset,
                    backgroundColor: Colors.orange.withValues(alpha: 0.12),
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const LoginScreen()),
                      );
                    },
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.warning_amber_rounded,
                            size: 14, color: Colors.orange),
                        const SizedBox(width: 6),
                        Text(
                          '登录失败 · 点击重试',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.orange.shade800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ValueListenableBuilder<UpdateUiState>(
                  valueListenable: _updateService.updateState,
                  builder: (context, state, _) {
                    if (!state.hasUpdate) return const SizedBox.shrink();
                    final tertiary = Theme.of(context).colorScheme.tertiary;
                    return _FloatingStatusPill(
                      bottom: ((_isAutoLoggingIn || showLoginErrorPill)
                              ? 64
                              : 24) +
                          bottomOffset,
                      backgroundColor: tertiary.withValues(alpha: 0.15),
                      onTap: _showUpdateDialog,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.system_update, size: 14, color: tertiary),
                          const SizedBox(width: 6),
                          Text(
                            '发现新版本 v${state.latestVersion ?? ''}',
                            style: TextStyle(
                              fontSize: 12,
                              color: tertiary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Icon(Icons.chevron_right, size: 14, color: tertiary),
                        ],
                      ),
                    );
                  },
                ),
              ],
            );
          },
        ),
        bottomNavigationBar: useLiquidGlass
            ? LiquidGlassFloatingNavBar(
                selectedIndex: _currentIndex,
                opacity: isScheduleTab ? barStyle.navBarOpacity : 1.0,
                overrideIsDark: (isScheduleTab && adaptive?.adaptNavBar == true)
                    ? adaptive!.isNavBarDark
                    : null,
                overrideTintColor:
                    (isScheduleTab && adaptive?.adaptNavBar == true)
                        ? adaptive!.navSelectedColor
                        : null,
                onDestinationSelected: (index) {
                  if (index != 0 && _scheduleEditing.value) {
                    _scheduleEditing.value = false;
                  }
                  setState(() {
                    _currentIndex = index;
                    _tabActivated[index] = true;
                  });
                  _syncAttendanceReleaseSchedule(index);
                },
                items: const [
                  LiquidGlassNavItem(
                    icon: Icons.calendar_today_outlined,
                    selectedIcon: Icons.calendar_today,
                    label: '课表',
                    sfSymbol: 'calendar',
                    selectedSfSymbol: 'calendar',
                  ),
                  LiquidGlassNavItem(
                    icon: Icons.how_to_reg_outlined,
                    selectedIcon: Icons.how_to_reg,
                    label: '考勤',
                    sfSymbol: 'person.badge.clock',
                    selectedSfSymbol: 'person.badge.clock.fill',
                  ),
                  LiquidGlassNavItem(
                    icon: Icons.assignment_outlined,
                    selectedIcon: Icons.assignment,
                    label: '考试',
                    sfSymbol: 'doc.text',
                    selectedSfSymbol: 'doc.text.fill',
                  ),
                  LiquidGlassNavItem(
                    icon: Icons.bar_chart_outlined,
                    selectedIcon: Icons.bar_chart,
                    label: '成绩',
                    sfSymbol: 'chart.bar',
                    selectedSfSymbol: 'chart.bar.fill',
                  ),
                  LiquidGlassNavItem(
                    icon: Icons.school_outlined,
                    selectedIcon: Icons.school,
                    label: '进度',
                    sfSymbol: 'graduationcap',
                    selectedSfSymbol: 'graduationcap.fill',
                  ),
                ],
              )
            : NavigationBarTheme(
                data: (adaptive != null && adaptive.adaptNavBar)
                    ? theme.navigationBarTheme.copyWith(
                        indicatorColor: adaptive.navIndicatorColor,
                        iconTheme: WidgetStateProperty.resolveWith((states) {
                          final shadows = adaptive.navOutlineColor != null
                              ? <Shadow>[
                                  Shadow(
                                    color: adaptive.navOutlineColor!,
                                    blurRadius: 3,
                                  ),
                                ]
                              : null;
                          final color = states.contains(WidgetState.selected)
                              ? adaptive.navSelectedColor
                              : adaptive.navUnselectedColor;
                          return IconThemeData(color: color, shadows: shadows);
                        }),
                        labelTextStyle:
                            WidgetStateProperty.resolveWith((states) {
                          final selected =
                              states.contains(WidgetState.selected);
                          final shadows = adaptive.navOutlineColor != null
                              ? <Shadow>[
                                  Shadow(
                                    color: adaptive.navOutlineColor!,
                                    blurRadius: 3,
                                  ),
                                ]
                              : null;
                          return TextStyle(
                            color: selected
                                ? adaptive.navSelectedColor
                                : adaptive.navUnselectedColor,
                            fontWeight:
                                selected ? FontWeight.bold : FontWeight.w500,
                            fontSize: 12,
                            shadows: shadows,
                          );
                        }),
                      )
                    : theme.navigationBarTheme,
                child: NavigationBar(
                  backgroundColor: isScheduleTab
                      ? baseBarColor.withValues(alpha: barStyle.navBarOpacity)
                      : null,
                  surfaceTintColor: Colors.transparent,
                  selectedIndex: _currentIndex,
                  onDestinationSelected: (index) {
                    if (index != 0 && _scheduleEditing.value) {
                      _scheduleEditing.value = false;
                    }
                    setState(() {
                      _currentIndex = index;
                      _tabActivated[index] = true;
                    });
                    _syncAttendanceReleaseSchedule(index);
                  },
                  elevation: 0,
                  destinations: const [
                    NavigationDestination(
                      icon: Icon(Icons.calendar_today_outlined),
                      selectedIcon: Icon(Icons.calendar_today),
                      label: '课表',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.how_to_reg_outlined),
                      selectedIcon: Icon(Icons.how_to_reg),
                      label: '考勤',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.assignment_outlined),
                      selectedIcon: Icon(Icons.assignment),
                      label: '考试',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.bar_chart_outlined),
                      selectedIcon: Icon(Icons.bar_chart),
                      label: '成绩',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.school_outlined),
                      selectedIcon: Icon(Icons.school),
                      label: '进度',
                    ),
                  ],
                ),
              ),
      ),
        ],
      ),
    );
  }
}

class _ScheduleWeekStepper extends StatefulWidget {
  const _ScheduleWeekStepper({
    required this.selectedWeekNotifier,
    this.foregroundColor,
    this.outlineColor,
  });

  final ValueNotifier<int> selectedWeekNotifier;
  final Color? foregroundColor;
  final Color? outlineColor;

  @override
  State<_ScheduleWeekStepper> createState() => _ScheduleWeekStepperState();
}

class _ScheduleWeekStepperState extends State<_ScheduleWeekStepper> {
  late int _lastWeek;
  bool _forward = true;

  @override
  void initState() {
    super.initState();
    _lastWeek = widget.selectedWeekNotifier.value;
    widget.selectedWeekNotifier.addListener(_handleWeekChange);
  }

  @override
  void didUpdateWidget(covariant _ScheduleWeekStepper oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedWeekNotifier != widget.selectedWeekNotifier) {
      oldWidget.selectedWeekNotifier.removeListener(_handleWeekChange);
      _lastWeek = widget.selectedWeekNotifier.value;
      widget.selectedWeekNotifier.addListener(_handleWeekChange);
    }
  }

  void _handleWeekChange() {
    final next = widget.selectedWeekNotifier.value;
    if (next == _lastWeek) return;
    setState(() {
      _forward = next > _lastWeek;
      _lastWeek = next;
    });
  }

  @override
  void dispose() {
    widget.selectedWeekNotifier.removeListener(_handleWeekChange);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final week = _lastWeek;
    final primary = widget.foregroundColor ?? Theme.of(context).colorScheme.primary;
    final iconShadows = widget.outlineColor != null
        ? <Shadow>[Shadow(color: widget.outlineColor!, blurRadius: 3)]
        : null;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          icon: Icon(Icons.chevron_left, size: 18, color: primary, shadows: iconShadows),
          padding: EdgeInsets.zero,
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints(minWidth: 26, minHeight: 32),
          onPressed: week > 1
              ? () => widget.selectedWeekNotifier.value = week - 1
              : null,
        ),
        AppRollingSwitch(
          valueKey: ValueKey<int>(week),
          forward: _forward,
          child: OutlinedAdaptiveText(
            '第$week周',
            outlineColor: widget.outlineColor,
            strokeWidth: 2.0,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: primary,
            ),
          ),
        ),
        IconButton(
          icon: Icon(Icons.chevron_right, size: 18, color: primary, shadows: iconShadows),
          padding: EdgeInsets.zero,
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints(minWidth: 26, minHeight: 32),
          onPressed: week < 25
              ? () => widget.selectedWeekNotifier.value = week + 1
              : null,
        ),
      ],
    );
  }
}

class _FloatingStatusPill extends StatelessWidget {
  const _FloatingStatusPill({
    required this.bottom,
    required this.backgroundColor,
    required this.child,
    this.onTap,
    this.shadowAlpha = 0.08,
  });

  final double bottom;
  final Color backgroundColor;
  final Widget child;
  final VoidCallback? onTap;
  final double shadowAlpha;

  @override
  Widget build(BuildContext context) {
    final pill = isAppleLiquidGlass(context)
        ? LiquidGlassContainer(
            borderRadius: BorderRadius.circular(20),
            blurSigma: 20,
            tintColor: backgroundColor,
            tintAlpha: 0.72,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: child,
          )
        : Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: backgroundColor,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: shadowAlpha),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: child,
          );

    final interactivePill = onTap == null
        ? pill
        : AppPressable(
            pressedScale: 0.96,
            child: GestureDetector(onTap: onTap, child: pill),
          );

    return Positioned(
      bottom: bottom,
      left: 0,
      right: 0,
      child: Center(
        child: AppEntrance(
          duration: const Duration(milliseconds: 360),
          curve: AppMotion.springOut,
          slideOffset: const Offset(0, 0.35),
          beginScale: 0.92,
          child: interactivePill,
        ),
      ),
    );
  }
}
