import 'package:JWHelper/app/domain/upcoming_exam_selector.dart';
import 'package:JWHelper/core/constants/period_time_table.dart';
import 'package:JWHelper/features/exam/domain/exam.dart';
import 'package:JWHelper/features/library/domain/borrow_record.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_10y.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/foundation.dart';
import 'package:JWHelper/features/schedule/domain/schedule_item.dart';

class NotificationService {
  static final NotificationService _instance = NotificationService._internal();

  factory NotificationService() {
    return _instance;
  }

  NotificationService._internal();

  /// 点击上课提醒后要跳转的目标（由 app 层解析成具体 tab）。
  static const String attendancePayload = 'attendance';

  /// 点击考试提醒后要跳转的目标（由 app 层切换到考试页）。
  static const String examPayload = 'exam';

  /// 点击「新通知」提醒后要跳转的目标（由 app 层打开通知中心）。
  static const String noticePayload = 'notice';

  /// 点击「还书到期提醒」后要跳转的目标（由 app 层打开图书馆「我的借阅」Tab）。
  static const String libraryBorrowPayload = 'library_borrow';

  /// 通知 ID 区间划分，彻底避免课前提醒、考试提醒、公告通知、测试通知、还书提醒相互覆盖。
  static const int _classReminderIdMin = 10000;
  static const int _classReminderIdSpan = 79000; // [10000, 88999]
  static const int _examReminderIdMin = 89000;
  static const int _examReminderIdSpan = 2000; // [89000, 90999]
  static const int _noticeSummaryId = 91000;
  static const int _testNotificationId = 92000;
  static const int _borrowReminderIdMin = 93000;
  static const int _borrowReminderIdSpan = 2000; // [93000, 94999]

  static const String _scheduleCountKey = 'class_reminder_count';
  static const String _nextReminderKey = 'class_reminder_next_at';
  static const String _scheduledIdsKey = 'class_reminder_notification_ids';
  static const String _scheduleFingerprintKey = 'class_reminder_fingerprint';

  static const String _examEnabledKey = 'exam_reminder_enabled';
  static const String _examCountKey = 'exam_reminder_count';
  static const String _examNextReminderKey = 'exam_reminder_next_at';
  static const String _examScheduledIdsKey = 'exam_reminder_notification_ids';
  static const String _examFingerprintKey = 'exam_reminder_fingerprint';

  static const String _borrowEnabledKey = 'library_borrow_reminder_enabled';
  static const String _borrowCountKey = 'library_borrow_reminder_count';
  static const String _borrowNextReminderKey =
      'library_borrow_reminder_next_at';
  static const String _borrowScheduledIdsKey =
      'library_borrow_reminder_notification_ids';
  static const String _borrowFingerprintKey =
      'library_borrow_reminder_fingerprint';

  /// 用户点击通知时回调 payload，由 app 层负责导航。
  static void Function(String? payload)? onNotificationSelected;

  final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
      FlutterLocalNotificationsPlugin();

  bool _pluginInitialized = false;
  Future<void>? _pluginInitFuture;

  bool _timezoneInitialized = false;
  Future<void>? _timezoneInitFuture;

  Future<void> _scheduleQueue = Future<void>.value();

  /// 仅初始化通知插件与渠道（不解析时区数据库），供冷启动快速读取点击 payload 与即时推送。
  Future<void> init() {
    if (_pluginInitialized) return Future<void>.value();
    return _pluginInitFuture ??=
        _initPluginInternal().catchError((Object e, StackTrace s) {
      _pluginInitFuture = null;
      Error.throwWithStackTrace(e, s);
    });
  }

  Future<void> _initPluginInternal() async {
    const AndroidInitializationSettings initializationSettingsAndroid =
        AndroidInitializationSettings('@mipmap/launcher_icon');

    const initializationSettingsIOS = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );

    const initializationSettings = InitializationSettings(
      android: initializationSettingsAndroid,
      iOS: initializationSettingsIOS,
    );

    await flutterLocalNotificationsPlugin.initialize(
      settings: initializationSettings,
      onDidReceiveNotificationResponse: (response) {
        onNotificationSelected?.call(response.payload);
      },
    );

    await _ensureAndroidChannels();
    _pluginInitialized = true;
  }

  /// 提前创建 Android 通知渠道，让小米/华为/OPPO/vivo 等厂商在设置页里立刻可见并可单独配置。
  Future<void> _ensureAndroidChannels() async {
    final androidPlugin = flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    if (androidPlugin == null) return;

    const channels = [
      AndroidNotificationChannel(
        'class_reminder_channel',
        '上课提醒',
        description: '课前十分钟准点提醒，建议保持重要程度为最高并允许锁屏显示',
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
        showBadge: true,
      ),
      AndroidNotificationChannel(
        'exam_reminder_channel',
        '考试提醒',
        description: '考前一天晚间与开考前30分钟提醒，避免错过重要考试',
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
        showBadge: true,
      ),
      AndroidNotificationChannel(
        'notice_channel',
        '通知公告',
        description: '学校发布新通知公告时及时推送提醒',
        importance: Importance.high,
        playSound: true,
        enableVibration: true,
        showBadge: true,
      ),
      AndroidNotificationChannel(
        'library_borrow_reminder_channel',
        '还书到期提醒',
        description: '图书馆借阅到期前提醒，避免产生超期费用',
        importance: Importance.high,
        playSound: true,
        enableVibration: true,
        showBadge: true,
      ),
      AndroidNotificationChannel(
        'debug_reminder_channel',
        '测试提醒',
        description: '用于在通知自检中验证推送通道是否畅通',
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
      ),
    ];

    for (final channel in channels) {
      try {
        await androidPlugin.createNotificationChannel(channel);
      } catch (e) {
        debugPrint('Create notification channel ${channel.id} failed: $e');
      }
    }
  }

  /// 懒加载时区数据库：只在真正执行定时排程时才解析 10y 时区数据，冷启动零开销。
  Future<void> _ensureTimezoneInitialized() {
    if (_timezoneInitialized) return Future<void>.value();
    return _timezoneInitFuture ??=
        _initTimezoneInternal().catchError((Object e, StackTrace s) {
      _timezoneInitFuture = null;
      Error.throwWithStackTrace(e, s);
    });
  }

  Future<void> _initTimezoneInternal() async {
    tz.initializeTimeZones();
    try {
      final timeZoneInfo = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(timeZoneInfo.identifier));
    } catch (e) {
      // 个别定制 ROM 返回非标准时区名时兜底 Asia/Shanghai，避免定时提醒整体失效。
      debugPrint('Fallback to Asia/Shanghai timezone: $e');
      tz.setLocalLocation(tz.getLocation('Asia/Shanghai'));
    }
    _timezoneInitialized = true;
  }

  /// 如果本次启动是用户点击通知触发的，返回该通知的 payload。
  Future<String?> consumeLaunchPayload() async {
    if (!_pluginInitialized) await init();

    final launchDetails =
        await flutterLocalNotificationsPlugin.getNotificationAppLaunchDetails();
    if (launchDetails?.didNotificationLaunchApp != true) {
      return null;
    }

    return launchDetails?.notificationResponse?.payload;
  }

  /// 上课提醒的通知正文（含点击跳转提示）。
  static String buildClassReminderBody({
    required String courseName,
    required String classroom,
  }) {
    final name = courseName.trim().isEmpty ? '下一节课' : courseName.trim();
    final room = classroom.trim();
    if (room.isEmpty) {
      return '$name 还有10分钟就要上课啦，不要迟到哦！点击可进入考勤签到';
    }
    return '$name 还有10分钟在 $room 上课，不要迟到哦！点击可进入考勤签到';
  }

  /// 计算稳定的课前提醒通知 ID（固定在 [10000, 88999] 区间，不与公告/测试通知冲突）。
  static int computeReminderId(DateTime reminderTime, Set<int> usedIds) {
    final epochMinute = reminderTime.millisecondsSinceEpoch ~/ 60000;
    var candidate = _classReminderIdMin + (epochMinute % _classReminderIdSpan);
    while (usedIds.contains(candidate)) {
      candidate = _classReminderIdMin +
          ((candidate - _classReminderIdMin + 1) % _classReminderIdSpan);
    }
    usedIds.add(candidate);
    return candidate;
  }

  /// 考试提醒的通知正文。
  static String buildExamReminderBody({
    required Exam exam,
    required bool isPreDay,
  }) {
    final name = exam.courseName.trim().isEmpty ? '考试科目' : exam.courseName.trim();
    final location = exam.location.trim().isEmpty ? '地点待定' : exam.location.trim();
    final time = exam.time.trim();
    final timePart = time.isEmpty ? '' : '（$time）';
    if (isPreDay) {
      return '$name 将于明天开考$timePart，地点：$location，请提前带好证件与文具，点击查看考试详情';
    }
    return '$name 还有30分钟开考，地点：$location$timePart，请尽快前往考场！';
  }

  /// 计算稳定的考试提醒通知 ID（固定在 [89000, 90999] 区间，不与课前/公告/测试通知冲突）。
  static int computeExamReminderId(DateTime reminderTime, Set<int> usedIds) {
    final epochMinute = reminderTime.millisecondsSinceEpoch ~/ 60000;
    var candidate = _examReminderIdMin + (epochMinute % _examReminderIdSpan);
    while (usedIds.contains(candidate)) {
      candidate = _examReminderIdMin +
          ((candidate - _examReminderIdMin + 1) % _examReminderIdSpan);
    }
    usedIds.add(candidate);
    return candidate;
  }

  /// 为即将到来的考试规划提醒（考前一天 20:00 + 开考前 30 分钟），上限默认 14 条以兼顾 iOS 64 条上限。
  static List<ExamReminderPlan> buildExamReminderPlans(
    List<Exam> exams, {
    DateTime? now,
    int maxCount = 14,
  }) {
    final current = now ?? DateTime.now();
    final horizon = current.add(const Duration(days: 60));
    final seen = <String>{};
    final candidates = <({
      DateTime scheduledAt,
      String title,
      String body,
      bool isPreDay,
    })>[];

    for (final exam in exams) {
      final startTime = UpcomingExamSelector.parseExamStartTime(exam.time);
      if (startTime == null) continue;
      if (!startTime.isAfter(current) || startTime.isAfter(horizon)) continue;

      final dedupeKey =
          '${exam.courseName.trim()}|${exam.time.trim()}|${exam.location.trim()}';
      if (!seen.add(dedupeKey)) continue;

      final hasExplicitClock = RegExp(r'\d{1,2}:\d{2}').hasMatch(exam.time);

      // 1) 考前一天 20:00 提醒
      final prevDay = startTime.subtract(const Duration(days: 1));
      final preDayTime = DateTime(prevDay.year, prevDay.month, prevDay.day, 20, 0);
      if (preDayTime.isAfter(current) &&
          startTime.difference(preDayTime) >= const Duration(hours: 2)) {
        candidates.add((
          scheduledAt: preDayTime,
          title: '明日考试提醒',
          body: buildExamReminderBody(exam: exam, isPreDay: true),
          isPreDay: true,
        ));
      }

      // 2) 开考前 30 分钟提醒（仅当包含具体时刻时）
      if (hasExplicitClock) {
        final beforeStart = startTime.subtract(const Duration(minutes: 30));
        if (beforeStart.isAfter(current)) {
          candidates.add((
            scheduledAt: beforeStart,
            title: '即将开考提醒',
            body: buildExamReminderBody(exam: exam, isPreDay: false),
            isPreDay: false,
          ));
        }
      }
    }

    candidates.sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
    final usedIds = <int>{};
    final plans = <ExamReminderPlan>[];
    for (final item in candidates) {
      if (plans.length >= maxCount) break;
      final id = computeExamReminderId(item.scheduledAt, usedIds);
      plans.add(ExamReminderPlan(
        id: id,
        scheduledAt: item.scheduledAt,
        title: item.title,
        body: item.body,
        isPreDay: item.isPreDay,
      ));
    }
    return plans;
  }

  /// 计算稳定的还书提醒通知 ID（固定在 [93000, 94999] 区间，不与课前/考试/公告/测试冲突）。
  static int computeBorrowReminderId(DateTime reminderTime, Set<int> usedIds) {
    final epochMinute = reminderTime.millisecondsSinceEpoch ~/ 60000;
    var candidate =
        _borrowReminderIdMin + (epochMinute % _borrowReminderIdSpan);
    while (usedIds.contains(candidate)) {
      candidate = _borrowReminderIdMin +
          ((candidate - _borrowReminderIdMin + 1) % _borrowReminderIdSpan);
    }
    usedIds.add(candidate);
    return candidate;
  }

  /// 为当前在借图书规划还书到期提醒（提前 3 天、提前 1 天与到期日 09:00），上限默认 8 条以严守 iOS 64 条上限。
  static List<BorrowReminderPlan> buildBorrowReminderPlans(
    List<BorrowRecord> borrows, {
    DateTime? now,
    int maxCount = 8,
  }) {
    final current = now ?? DateTime.now();
    final seenBooks = <String>{};
    final candidates = <({
      DateTime scheduledAt,
      String title,
      String body,
      int daysBefore,
    })>[];

    for (final record in borrows) {
      if (record.isReturned) continue;
      final dueMatch = RegExp(r'(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})')
          .firstMatch(record.dueDate.trim());
      if (dueMatch == null) continue;
      final due = DateTime(
        int.parse(dueMatch.group(1)!),
        int.parse(dueMatch.group(2)!),
        int.parse(dueMatch.group(3)!),
      );
      final bookName = record.title.trim().isEmpty ? '所借图书' : record.title.trim();
      final dedupeKey = '$bookName|${record.dueDate.trim()}';
      if (!seenBooks.add(dedupeKey)) continue;

      final dueDayStart = DateTime(due.year, due.month, due.day, 9, 0);
      final checkpoints = <(int daysBefore, String title, String body)>[
        (
          3,
          '还书提前提醒',
          '《$bookName》将于 ${record.dueDate} 到期（还剩 3 天），记得安排时间归还或续借。',
        ),
        (
          1,
          '明日还书提醒',
          '《$bookName》将于明天（${record.dueDate}）到期，请及时归还以免产生逾期。',
        ),
        (
          0,
          '今日到期提醒',
          '《$bookName》今天（${record.dueDate}）到期，请尽快前往图书馆归还或续借！',
        ),
      ];

      for (final cp in checkpoints) {
        final scheduledAt = dueDayStart.subtract(Duration(days: cp.$1));
        if (scheduledAt.isAfter(current)) {
          candidates.add((
            scheduledAt: scheduledAt,
            title: cp.$2,
            body: cp.$3,
            daysBefore: cp.$1,
          ));
        }
      }
    }

    candidates.sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
    final usedIds = <int>{};
    final plans = <BorrowReminderPlan>[];
    for (final item in candidates) {
      if (plans.length >= maxCount) break;
      final id = computeBorrowReminderId(item.scheduledAt, usedIds);
      plans.add(
        BorrowReminderPlan(
          id: id,
          scheduledAt: item.scheduledAt,
          title: item.title,
          body: item.body,
          daysBefore: item.daysBefore,
        ),
      );
    }
    return plans;
  }

  /// 生成未来两周课前提醒的确定性指纹，用于增量跳过重复排程。
  static String _computeBatchFingerprint(List<_PlannedReminder> plans) {
    if (plans.isEmpty) return 'empty';
    final buf = StringBuffer();
    for (final p in plans) {
      buf
        ..write(p.id)
        ..write('|')
        ..write(p.scheduledAt.millisecondsSinceEpoch)
        ..write('|')
        ..write(p.body)
        ..write('\n');
    }
    return buf.toString();
  }

  Future<bool> get isEnabled async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('class_reminder_enabled') ?? true;
  }

  Future<void> setEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('class_reminder_enabled', value);
  }

  Future<bool> get isExamReminderEnabled async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_examEnabledKey) ?? true;
  }

  Future<void> setExamReminderEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_examEnabledKey, value);
  }

  Future<bool> get isBorrowReminderEnabled async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_borrowEnabledKey) ?? true;
  }

  Future<void> setBorrowReminderEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_borrowEnabledKey, value);
  }

  Future<void> scheduleBorrowReminders({
    required List<BorrowRecord> borrows,
    bool force = false,
  }) {
    final next = _scheduleQueue.then(
      (_) => _scheduleBorrowRemindersInternal(borrows: borrows, force: force),
    );
    _scheduleQueue = next.catchError((_) {});
    return next;
  }

  Future<void> _scheduleBorrowRemindersInternal({
    required List<BorrowRecord> borrows,
    bool force = false,
  }) async {
    if (!_pluginInitialized) await init();

    final prefs = await SharedPreferences.getInstance();
    if (!(prefs.getBool(_borrowEnabledKey) ?? true)) {
      await _cancelScheduledBorrowReminders(prefs: prefs);
      await Future.wait([
        _saveScheduledIds(const [], key: _borrowScheduledIdsKey, prefs: prefs),
        _saveBorrowSummary(count: 0, nextAt: null, prefs: prefs),
        prefs.remove(_borrowFingerprintKey),
      ]);
      return;
    }

    final plans = buildBorrowReminderPlans(borrows);
    final nextFingerprint = _computeBatchFingerprint(
      plans
          .map(
            (e) => _PlannedReminder(
              id: e.id,
              scheduledAt: e.scheduledAt,
              body: '${e.title}|${e.body}',
            ),
          )
          .toList(growable: false),
    );
    final prevFingerprint = prefs.getString(_borrowFingerprintKey);
    if (!force && prevFingerprint == nextFingerprint) {
      return;
    }

    final previousIds = _readSavedIds(prefs, key: _borrowScheduledIdsKey);
    final nextIdSet = plans.map((e) => e.id).toSet();
    final staleIds = previousIds.where((id) => !nextIdSet.contains(id)).toList();
    if (staleIds.isNotEmpty) {
      await _cancelIdsInBatches(staleIds);
    }

    if (plans.isEmpty) {
      await Future.wait([
        _saveScheduledIds(const [], key: _borrowScheduledIdsKey, prefs: prefs),
        _saveBorrowSummary(count: 0, nextAt: null, prefs: prefs),
        prefs.setString(_borrowFingerprintKey, nextFingerprint),
      ]);
      return;
    }

    await _ensureTimezoneInitialized();

    final scheduledIds = <int>[];
    DateTime? nextReminderAt;
    var exactAllowed = true;

    for (final plan in plans) {
      try {
        final usedExact = await _scheduleNotification(
          id: plan.id,
          title: plan.title,
          body: plan.body,
          payload: libraryBorrowPayload,
          scheduledDate: plan.scheduledAt,
          preferExact: exactAllowed,
          channelId: 'library_borrow_reminder_channel',
          channelName: '还书到期提醒',
          channelDescription: '图书馆借阅到期前提醒，避免产生超期费用',
          subText: plan.daysBefore == 0
              ? '今日到期'
              : '距离到期 ${plan.daysBefore} 天',
        );
        if (!usedExact) exactAllowed = false;
        scheduledIds.add(plan.id);
        if (nextReminderAt == null || plan.scheduledAt.isBefore(nextReminderAt)) {
          nextReminderAt = plan.scheduledAt;
        }
      } catch (e) {
        debugPrint('Schedule borrow reminder failed: $e');
      }
    }

    await Future.wait([
      _saveScheduledIds(
        scheduledIds,
        key: _borrowScheduledIdsKey,
        prefs: prefs,
      ),
      _saveBorrowSummary(
        count: scheduledIds.length,
        nextAt: nextReminderAt,
        prefs: prefs,
      ),
      prefs.setString(_borrowFingerprintKey, nextFingerprint),
    ]);
  }

  Future<void> _saveBorrowSummary({
    required int count,
    required DateTime? nextAt,
    SharedPreferences? prefs,
  }) async {
    final store = prefs ?? await SharedPreferences.getInstance();
    await Future.wait([
      store.setInt(_borrowCountKey, count),
      if (nextAt == null)
        store.remove(_borrowNextReminderKey)
      else
        store.setInt(_borrowNextReminderKey, nextAt.millisecondsSinceEpoch),
    ]);
  }

  /// 撤销「还书到期提醒」，不影响课前提醒、考试提醒与公告通知。
  Future<void> cancelBorrowReminders() {
    final next = _scheduleQueue.then((_) async {
      if (!_pluginInitialized) await init();
      final prefs = await SharedPreferences.getInstance();
      await _cancelScheduledBorrowReminders(prefs: prefs);
      await Future.wait([
        _saveBorrowSummary(count: 0, nextAt: null, prefs: prefs),
        prefs.remove(_borrowFingerprintKey),
      ]);
    });
    _scheduleQueue = next.catchError((_) {});
    return next;
  }

  Future<void> _cancelScheduledBorrowReminders({
    SharedPreferences? prefs,
  }) async {
    final store = prefs ?? await SharedPreferences.getInstance();
    final ids = _readSavedIds(store, key: _borrowScheduledIdsKey);
    if (ids.isNotEmpty) {
      await _cancelIdsInBatches(ids);
    }
    await store.remove(_borrowScheduledIdsKey);
  }

  Future<void> scheduleExamReminders({
    required List<Exam> exams,
    bool force = false,
  }) {
    final next = _scheduleQueue.then(
      (_) => _scheduleExamRemindersInternal(exams: exams, force: force),
    );
    _scheduleQueue = next.catchError((_) {});
    return next;
  }

  Future<void> _scheduleExamRemindersInternal({
    required List<Exam> exams,
    bool force = false,
  }) async {
    if (!_pluginInitialized) await init();

    final prefs = await SharedPreferences.getInstance();
    if (!(prefs.getBool(_examEnabledKey) ?? true)) {
      await _cancelScheduledExamReminders(prefs: prefs);
      await Future.wait([
        _saveScheduledIds(const [], key: _examScheduledIdsKey, prefs: prefs),
        _saveExamSummary(count: 0, nextAt: null, prefs: prefs),
        prefs.remove(_examFingerprintKey),
      ]);
      return;
    }

    final plans = buildExamReminderPlans(exams);
    final nextFingerprint = _computeBatchFingerprint(
      plans
          .map(
            (e) => _PlannedReminder(
              id: e.id,
              scheduledAt: e.scheduledAt,
              body: '${e.title}|${e.body}',
            ),
          )
          .toList(growable: false),
    );
    final prevFingerprint = prefs.getString(_examFingerprintKey);
    if (!force && prevFingerprint == nextFingerprint) {
      debugPrint(
        'Exam reminders unchanged (${plans.length} items), skipped rescheduling.',
      );
      return;
    }

    final previousIds = _readSavedIds(prefs, key: _examScheduledIdsKey);
    final nextIdSet = plans.map((e) => e.id).toSet();
    final staleIds = previousIds.where((id) => !nextIdSet.contains(id)).toList();
    if (staleIds.isNotEmpty) {
      await _cancelIdsInBatches(staleIds);
    }

    if (plans.isEmpty) {
      await Future.wait([
        _saveScheduledIds(const [], key: _examScheduledIdsKey, prefs: prefs),
        _saveExamSummary(count: 0, nextAt: null, prefs: prefs),
        prefs.setString(_examFingerprintKey, nextFingerprint),
      ]);
      return;
    }

    await _ensureTimezoneInitialized();

    final scheduledIds = <int>[];
    DateTime? nextReminderAt;
    var exactAllowed = true;

    const batchSize = 8;
    for (var i = 0; i < plans.length; i += batchSize) {
      final batch = plans.sublist(
        i,
        (i + batchSize) > plans.length ? plans.length : i + batchSize,
      );
      final results = await Future.wait(
        batch.map((plan) async {
          try {
            final usedExact = await _scheduleNotification(
              id: plan.id,
              title: plan.title,
              body: plan.body,
              payload: examPayload,
              scheduledDate: plan.scheduledAt,
              preferExact: exactAllowed,
              channelId: 'exam_reminder_channel',
              channelName: '考试提醒',
              channelDescription: '考前一天晚间与开考前30分钟提醒，避免错过重要考试',
              subText: plan.isPreDay ? '考前一天提醒' : '开考前30分钟',
            );
            if (!usedExact) exactAllowed = false;
            return plan;
          } catch (e) {
            debugPrint('Schedule exam reminder failed: $e');
            return null;
          }
        }),
      );
      for (final ok in results) {
        if (ok == null) continue;
        scheduledIds.add(ok.id);
        if (nextReminderAt == null || ok.scheduledAt.isBefore(nextReminderAt)) {
          nextReminderAt = ok.scheduledAt;
        }
      }
    }

    await Future.wait([
      _saveScheduledIds(scheduledIds, key: _examScheduledIdsKey, prefs: prefs),
      _saveExamSummary(
        count: scheduledIds.length,
        nextAt: nextReminderAt,
        prefs: prefs,
      ),
      prefs.setString(_examFingerprintKey, nextFingerprint),
    ]);
    debugPrint('Scheduled ${scheduledIds.length} exam reminders.');
  }

  Future<void> _saveExamSummary({
    required int count,
    required DateTime? nextAt,
    SharedPreferences? prefs,
  }) async {
    final store = prefs ?? await SharedPreferences.getInstance();
    await Future.wait([
      store.setInt(_examCountKey, count),
      if (nextAt == null)
        store.remove(_examNextReminderKey)
      else
        store.setInt(_examNextReminderKey, nextAt.millisecondsSinceEpoch),
    ]);
  }

  /// 撤销「考试提醒」，不影响课前提醒与公告通知。
  Future<void> cancelExamReminders() {
    final next = _scheduleQueue.then((_) async {
      if (!_pluginInitialized) await init();
      final prefs = await SharedPreferences.getInstance();
      await _cancelScheduledExamReminders(prefs: prefs);
      await Future.wait([
        _saveExamSummary(count: 0, nextAt: null, prefs: prefs),
        prefs.remove(_examFingerprintKey),
      ]);
    });
    _scheduleQueue = next.catchError((_) {});
    return next;
  }

  Future<void> _cancelScheduledExamReminders({SharedPreferences? prefs}) async {
    final store = prefs ?? await SharedPreferences.getInstance();
    final ids = _readSavedIds(store, key: _examScheduledIdsKey);
    if (ids.isNotEmpty) {
      await _cancelIdsInBatches(ids);
    }
    await store.remove(_examScheduledIdsKey);
  }

  Future<void> scheduleClassReminders({
    required List<ScheduleItem> schedule,
    required DateTime startDay,
    String? campus,
    bool force = false,
  }) {
    final next = _scheduleQueue.then(
      (_) => _scheduleClassRemindersInternal(
        schedule: schedule,
        startDay: startDay,
        campus: campus,
        force: force,
      ),
    );
    _scheduleQueue = next.catchError((_) {});
    return next;
  }

  Future<void> _scheduleClassRemindersInternal({
    required List<ScheduleItem> schedule,
    required DateTime startDay,
    String? campus,
    bool force = false,
  }) async {
    if (!_pluginInitialized) await init();

    final prefs = await SharedPreferences.getInstance();

    if (!(prefs.getBool('class_reminder_enabled') ?? true)) {
      await _cancelScheduledClassReminders(prefs: prefs);
      await Future.wait([
        _saveScheduledClassReminderIds(const [], prefs: prefs),
        _saveScheduleSummary(count: 0, nextAt: null, prefs: prefs),
        prefs.remove(_scheduleFingerprintKey),
      ]);
      return;
    }

    final resolvedCampus = campus ?? prefs.getString('campus') ?? '济南';
    final now = DateTime.now();
    final horizon = now.add(const Duration(days: 14));

    // 先在内存中汇总并按时间升序排列，同时去重（同时间同课程不重复推送），确保 48 条上限优先覆盖最近的课程。
    final candidates = <({DateTime reminderTime, ScheduleItem item})>[];
    final dedupeKeys = <String>{};
    for (final item in schedule) {
      final startMinutes = PeriodTimeTable.periodStartMinutes(
        item.startUnit,
        campus: resolvedCampus,
      );
      if (startMinutes == null) continue;
      final hour = startMinutes ~/ 60;
      final minute = startMinutes % 60;

      for (final week in item.activeWeeks) {
        final daysToAdd = (week - 1) * 7 + item.dayIndex;
        final classBaseDate = startDay.add(Duration(days: daysToAdd));
        final classDateTime = DateTime(
          classBaseDate.year,
          classBaseDate.month,
          classBaseDate.day,
          hour,
          minute,
        );
        final reminderTime = classDateTime.subtract(const Duration(minutes: 10));
        if (reminderTime.isAfter(now) && reminderTime.isBefore(horizon)) {
          final key =
              '${reminderTime.millisecondsSinceEpoch}|${item.name.trim()}|${item.classroom.trim()}';
          if (dedupeKeys.add(key)) {
            candidates.add((reminderTime: reminderTime, item: item));
          }
        }
      }
    }

    candidates.sort((a, b) => a.reminderTime.compareTo(b.reminderTime));
    final usedIds = <int>{};
    final plans = <_PlannedReminder>[];
    for (final entry in candidates) {
      if (plans.length >= 42) break; // 与 14 条考试提醒、8 条还书提醒共享 iOS 64 条本地通知上限
      final id = computeReminderId(entry.reminderTime, usedIds);
      plans.add(_PlannedReminder(
        id: id,
        scheduledAt: entry.reminderTime,
        body: buildClassReminderBody(
          courseName: entry.item.name,
          classroom: entry.item.classroom,
        ),
      ));
    }

    final nextFingerprint = _computeBatchFingerprint(plans);
    final prevFingerprint = prefs.getString(_scheduleFingerprintKey);
    if (!force && prevFingerprint == nextFingerprint) {
      // 排程内容完全一致，跳过全部 AlarmManager / IPC 重建（0ms 零功耗）。
      debugPrint(
        'Class reminders unchanged (${plans.length} items), skipped rescheduling.',
      );
      return;
    }

    // 增量撤销：先仅撤销已不再需要的旧 ID（或全量重排变更项）。
    final previousIds = _readSavedIds(prefs);
    final nextIdSet = plans.map((e) => e.id).toSet();
    final staleIds = previousIds.where((id) => !nextIdSet.contains(id)).toList();
    if (staleIds.isNotEmpty) {
      await _cancelIdsInBatches(staleIds);
    }

    if (plans.isEmpty) {
      await Future.wait([
        _saveScheduledClassReminderIds(const [], prefs: prefs),
        _saveScheduleSummary(count: 0, nextAt: null, prefs: prefs),
        prefs.setString(_scheduleFingerprintKey, nextFingerprint),
      ]);
      return;
    }

    // 真正需要落盘定时提醒时才初始化时区数据库。
    await _ensureTimezoneInitialized();

    final scheduledIds = <int>[];
    DateTime? nextReminderAt;
    var exactAllowed = true;

    // 分批并发提交定时通知（每批 8 条），相比逐条串行提速 5~8 倍。
    const batchSize = 8;
    for (var i = 0; i < plans.length; i += batchSize) {
      final batch = plans.sublist(
        i,
        (i + batchSize) > plans.length ? plans.length : i + batchSize,
      );
      final results = await Future.wait(
        batch.map((plan) async {
          try {
            final usedExact = await _scheduleNotification(
              id: plan.id,
              title: '上课提醒',
              body: plan.body,
              payload: attendancePayload,
              scheduledDate: plan.scheduledAt,
              preferExact: exactAllowed,
            );
            if (!usedExact) exactAllowed = false;
            return plan;
          } catch (e) {
            debugPrint('Schedule class reminder failed: $e');
            return null;
          }
        }),
      );
      for (final ok in results) {
        if (ok == null) continue;
        scheduledIds.add(ok.id);
        if (nextReminderAt == null || ok.scheduledAt.isBefore(nextReminderAt)) {
          nextReminderAt = ok.scheduledAt;
        }
      }
    }

    await Future.wait([
      _saveScheduledClassReminderIds(scheduledIds, prefs: prefs),
      _saveScheduleSummary(
        count: scheduledIds.length,
        nextAt: nextReminderAt,
        prefs: prefs,
      ),
      prefs.setString(_scheduleFingerprintKey, nextFingerprint),
    ]);
    debugPrint('Scheduled ${scheduledIds.length} class reminders.');
  }

  /// 记下「排了多少条、下一条什么时候」，供设置里的自检面板展示。
  Future<void> _saveScheduleSummary({
    required int count,
    required DateTime? nextAt,
    SharedPreferences? prefs,
  }) async {
    final store = prefs ?? await SharedPreferences.getInstance();
    await Future.wait([
      store.setInt(_scheduleCountKey, count),
      if (nextAt == null)
        store.remove(_nextReminderKey)
      else
        store.setInt(_nextReminderKey, nextAt.millisecondsSinceEpoch),
    ]);
  }

  /// 撤销「课前提醒」，不影响通知公告的提醒。
  Future<void> cancelClassReminders() {
    final next = _scheduleQueue.then((_) async {
      if (!_pluginInitialized) await init();
      final prefs = await SharedPreferences.getInstance();
      await _cancelScheduledClassReminders(prefs: prefs);
      await Future.wait([
        _saveScheduleSummary(count: 0, nextAt: null, prefs: prefs),
        prefs.remove(_scheduleFingerprintKey),
      ]);
    });
    _scheduleQueue = next.catchError((_) {});
    return next;
  }

  List<int> _readSavedIds(
    SharedPreferences store, {
    String key = _scheduledIdsKey,
  }) {
    final rawIds = store.getStringList(key) ?? const [];
    final parsed = <int>[];
    for (final raw in rawIds) {
      final id = int.tryParse(raw);
      if (id != null) parsed.add(id);
    }
    return parsed;
  }

  Future<void> _cancelIdsInBatches(List<int> ids) async {
    const batchSize = 12;
    for (var i = 0; i < ids.length; i += batchSize) {
      final slice = ids.sublist(
        i,
        (i + batchSize) > ids.length ? ids.length : i + batchSize,
      );
      await Future.wait(
        slice.map(
          (id) => flutterLocalNotificationsPlugin
              .cancel(id: id)
              .catchError((Object e) {
            debugPrint('Cancel notification $id failed: $e');
          }),
        ),
      );
    }
  }

  /// 撤销上一批课前提醒（按记录下来的 id 分批并发撤销）。
  Future<void> _cancelScheduledClassReminders({SharedPreferences? prefs}) async {
    final store = prefs ?? await SharedPreferences.getInstance();
    final ids = _readSavedIds(store);
    if (ids.isNotEmpty) {
      await _cancelIdsInBatches(ids);
    }
    await store.remove(_scheduledIdsKey);
  }

  Future<void> _saveScheduledClassReminderIds(
    List<int> ids, {
    SharedPreferences? prefs,
  }) =>
      _saveScheduledIds(ids, key: _scheduledIdsKey, prefs: prefs);

  Future<void> _saveScheduledIds(
    List<int> ids, {
    required String key,
    SharedPreferences? prefs,
  }) async {
    final store = prefs ?? await SharedPreferences.getInstance();
    await store.setStringList(
      key,
      ids.map((e) => '$e').toList(growable: false),
    );
  }

  Future<bool> _scheduleNotification({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledDate,
    String? payload,
    bool preferExact = true,
    String channelId = 'class_reminder_channel',
    String channelName = '上课提醒',
    String channelDescription = '课前十分钟准点提醒，建议保持重要程度为最高并允许锁屏显示',
    String subText = '课前10分钟',
  }) async {
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: channelDescription,
        subText: subText,
        importance: Importance.max,
        priority: Priority.high,
        playSound: true,
        enableVibration: true,
        visibility: NotificationVisibility.public,
        category: AndroidNotificationCategory.alarm,
        styleInformation: BigTextStyleInformation(body),
      ),
      iOS: const DarwinNotificationDetails(
        presentSound: true,
        presentAlert: true,
        presentBadge: true,
      ),
    );

    final when = tz.TZDateTime.from(scheduledDate, tz.local);

    Future<void> schedule(AndroidScheduleMode mode) {
      return flutterLocalNotificationsPlugin.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: when,
        payload: payload,
        notificationDetails: details,
        androidScheduleMode: mode,
      );
    }

    if (!preferExact) {
      await schedule(AndroidScheduleMode.inexactAllowWhileIdle);
      return false;
    }

    try {
      await schedule(AndroidScheduleMode.exactAllowWhileIdle);
      return true;
    } on PlatformException catch (e) {
      if (e.code == 'exact_alarms_not_permitted') {
        debugPrint('Exact alarm not permitted, falling back to inexact.');
        await schedule(AndroidScheduleMode.inexactAllowWhileIdle);
        return false;
      }
      rethrow;
    }
  }

  /// 新通知提醒正文构建（便于单测校验文案准确性）。
  static String buildNoticeSummaryBody({
    required int count,
    String? latestTitle,
  }) {
    final cleanTitle = latestTitle?.trim() ?? '';
    if (cleanTitle.isEmpty) {
      return '学校发布了 $count 条新通知，点击查看';
    }
    return '$cleanTitle${count > 1 ? ' 等 $count 条' : ''}，点击查看';
  }

  /// 新通知提醒：同类消息聚合成一条，带大文本展开样式，避免长标题被截断。
  Future<void> showNoticeSummary({
    required int count,
    String? latestTitle,
  }) async {
    if (count <= 0) return;
    if (!_pluginInitialized) await init();

    final body = buildNoticeSummaryBody(
      count: count,
      latestTitle: latestTitle,
    );

    await flutterLocalNotificationsPlugin.show(
      id: _noticeSummaryId,
      title: count > 1 ? '有 $count 条新通知' : '有 1 条新通知',
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          'notice_channel',
          '通知公告',
          channelDescription: '学校发布新通知公告时及时推送提醒',
          subText: '校园公告',
          importance: Importance.high,
          priority: Priority.high,
          playSound: true,
          enableVibration: true,
          visibility: NotificationVisibility.public,
          groupKey: 'edu.sdpei.JWSystem.NOTICE',
          styleInformation: BigTextStyleInformation(body),
        ),
        iOS: const DarwinNotificationDetails(
          presentSound: true,
          presentAlert: true,
          presentBadge: true,
        ),
      ),
      payload: noticePayload,
    );
  }

  Future<void> showNotification({
    required String title,
    required String body,
    String? payload,
    int id = _testNotificationId,
  }) async {
    if (!_pluginInitialized) await init();

    await flutterLocalNotificationsPlugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          'debug_reminder_channel',
          '测试提醒',
          channelDescription: '用于在通知自检中验证推送通道是否畅通',
          importance: Importance.max,
          priority: Priority.high,
          playSound: true,
          enableVibration: true,
          visibility: NotificationVisibility.public,
          styleInformation: BigTextStyleInformation(body),
        ),
        iOS: const DarwinNotificationDetails(
          presentSound: true,
          presentAlert: true,
          presentBadge: true,
        ),
      ),
      payload: payload,
    );
  }
}

class ExamReminderPlan {
  const ExamReminderPlan({
    required this.id,
    required this.scheduledAt,
    required this.title,
    required this.body,
    required this.isPreDay,
  });

  final int id;
  final DateTime scheduledAt;
  final String title;
  final String body;
  final bool isPreDay;
}

class BorrowReminderPlan {
  const BorrowReminderPlan({
    required this.id,
    required this.scheduledAt,
    required this.title,
    required this.body,
    required this.daysBefore,
  });

  final int id;
  final DateTime scheduledAt;
  final String title;
  final String body;
  final int daysBefore;
}

class _PlannedReminder {
  const _PlannedReminder({
    required this.id,
    required this.scheduledAt,
    required this.body,
  });

  final int id;
  final DateTime scheduledAt;
  final String body;
}
