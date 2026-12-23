import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:JWHelper/app/background/background_sync.dart';
import 'package:JWHelper/infrastructure/notifications/notification_service.dart';
import 'package:JWHelper/infrastructure/platform/widget_permission_service.dart';

/// 「通知与提醒自检」：自动识别当前安卓厂商（小米/华为/荣耀/OPPO/vivo/三星/魅族），
/// 汇总通知权限、精确闹钟、电池优化白名单与自启动配置，并提供一键直达与测试推送。
class ReminderDiagnosticsTile extends StatefulWidget {
  const ReminderDiagnosticsTile({super.key, required this.accentColor});

  final Color accentColor;

  @override
  State<ReminderDiagnosticsTile> createState() =>
      _ReminderDiagnosticsTileState();
}

class _ReminderDiagnosticsTileState extends State<ReminderDiagnosticsTile>
    with WidgetsBindingObserver {
  WidgetPermissionStatus? _status;
  bool _classReminderEnabled = true;
  bool _examReminderEnabled = true;
  bool _noticePolling = false;
  int _scheduledCount = 0;
  DateTime? _nextAt;
  int _examScheduledCount = 0;
  DateTime? _examNextAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _load();
    }
  }

  Future<void> _load() async {
    final notification = NotificationService();
    final results = await Future.wait([
      WidgetPermissionService.getStatus(),
      notification.isEnabled,
      notification.isExamReminderEnabled,
      SharedPreferences.getInstance(),
      BackgroundSync.isNoticePollingEnabled(),
    ]);
    final status = results[0] as WidgetPermissionStatus;
    final enabled = results[1] as bool;
    final examEnabled = results[2] as bool;
    final prefs = results[3] as SharedPreferences;
    final noticePolling = results[4] as bool;

    final count = prefs.getInt('class_reminder_count') ?? 0;
    final nextMillis = prefs.getInt('class_reminder_next_at');
    final examCount = prefs.getInt('exam_reminder_count') ?? 0;
    final examNextMillis = prefs.getInt('exam_reminder_next_at');

    if (!mounted) return;
    setState(() {
      _status = status;
      _classReminderEnabled = enabled;
      _examReminderEnabled = examEnabled;
      _noticePolling = noticePolling;
      _scheduledCount = count;
      _nextAt = nextMillis == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(nextMillis);
      _examScheduledCount = examCount;
      _examNextAt = examNextMillis == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(examNextMillis);
    });
  }

  String _formatTime(DateTime time) {
    final month = time.month.toString().padLeft(2, '0');
    final day = time.day.toString().padLeft(2, '0');
    final hour = time.hour.toString().padLeft(2, '0');
    final minute = time.minute.toString().padLeft(2, '0');
    return '$month-$day $hour:$minute';
  }

  String get _subtitle {
    final status = _status;
    if (status == null) return '正在检查权限与排程…';
    if (!status.notificationReady) return '通知权限未开启，提醒不会显示';
    if (!status.exactAlarmReady) return '未授予「闹钟和提醒」，提醒可能延迟';
    if (!status.batteryOptimizationReady) {
      return '建议关闭省电限制（${status.oemDisplayName}）';
    }
    if (!_classReminderEnabled && !_examReminderEnabled) {
      return '课前与考试提醒开关均已关闭';
    }
    if (_scheduledCount == 0 && _examScheduledCount == 0) {
      return '当前没有待发送的课前或考试提醒';
    }
    final parts = <String>[];
    if (_scheduledCount > 0) {
      final next = _nextAt == null ? '' : '（下条 ${_formatTime(_nextAt!)}）';
      parts.add('课前 $_scheduledCount 条$next');
    }
    if (_examScheduledCount > 0) {
      final next =
          _examNextAt == null ? '' : '（下条 ${_formatTime(_examNextAt!)}）';
      parts.add('考试 $_examScheduledCount 条$next');
    }
    return '已排 ${parts.join(' · ')}';
  }

  Future<void> _sendTestNotification(BuildContext dialogContext) async {
    try {
      await NotificationService().showNotification(
        title: '教务小助手 · 通知测试',
        body: '恭喜！当前通知渠道工作正常，课前提醒与新公告均可准时送达。',
        payload: NotificationService.attendancePayload,
      );
      if (dialogContext.mounted) {
        ScaffoldMessenger.of(dialogContext).showSnackBar(
          const SnackBar(content: Text('已发送测试通知，请查看系统通知栏')),
        );
      }
    } catch (e) {
      if (dialogContext.mounted) {
        ScaffoldMessenger.of(dialogContext).showSnackBar(
          SnackBar(content: Text('测试通知发送失败：$e')),
        );
      }
    }
  }

  Future<void> _showDetails() async {
    await _load();
    if (!mounted) return;
    final status = _status;
    final isAndroid = !kIsWeb && Platform.isAndroid;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final scheme = Theme.of(dialogContext).colorScheme;
        final ok = scheme.primary;
        final bad = scheme.error;
        final warn = scheme.tertiary;

        Widget row(
          String label,
          String value, {
          Color? color,
          String? actionLabel,
          VoidCallback? onAction,
        }) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(
                  width: 96,
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 13,
                      color: scheme.onSurface.withValues(alpha: 0.6),
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    value,
                    style: TextStyle(fontSize: 13, color: color),
                  ),
                ),
                if (actionLabel != null && onAction != null)
                  TextButton(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 28),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: onAction,
                    child: Text(actionLabel, style: const TextStyle(fontSize: 12)),
                  ),
              ],
            ),
          );
        }

        return AlertDialog(
          title: const Text('通知与厂商保活自检'),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (isAndroid && status != null)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.phone_android,
                            size: 16, color: scheme.primary),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '已适配机型：${status.oemDisplayName}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: scheme.onPrimaryContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                row(
                  '通知权限',
                  status == null
                      ? '未知'
                      : (status.notificationReady ? '已允许' : '未允许'),
                  color: status == null
                      ? null
                      : (status.notificationReady ? ok : bad),
                  actionLabel:
                      status != null && !status.notificationReady ? '去开启' : null,
                  onAction: () async {
                    Navigator.pop(dialogContext);
                    await WidgetPermissionService.requestRequirement(
                      WidgetPermissionType.notification,
                    );
                    await _load();
                  },
                ),
                row(
                  '精确闹钟',
                  status == null
                      ? '未知'
                      : (!status.exactAlarmRequired
                          ? '系统无需授权'
                          : (status.canScheduleExactAlarms ? '已允许' : '未允许')),
                  color: status == null
                      ? null
                      : (status.exactAlarmReady ? ok : bad),
                  actionLabel:
                      status != null && !status.exactAlarmReady ? '去开启' : null,
                  onAction: () async {
                    Navigator.pop(dialogContext);
                    await WidgetPermissionService.requestRequirement(
                      WidgetPermissionType.exactAlarm,
                    );
                    await _load();
                  },
                ),
                if (isAndroid && status != null) ...[
                  row(
                    '省电白名单',
                    status.batteryOptimizationReady ? '无限制' : '受省电限制',
                    color: status.batteryOptimizationReady ? ok : warn,
                    actionLabel: status.batteryOptimizationReady ? null : '去放行',
                    onAction: () async {
                      Navigator.pop(dialogContext);
                      await WidgetPermissionService.requestRequirement(
                        WidgetPermissionType.batteryOptimization,
                      );
                      await _load();
                    },
                  ),
                  if (status.needsOemAutostartGuide)
                    row(
                      '自启动保活',
                      '系统不开放自动检测',
                      color: scheme.onSurface.withValues(alpha: 0.7),
                      actionLabel: '去设置',
                      onAction: () async {
                        Navigator.pop(dialogContext);
                        await WidgetPermissionService.requestRequirement(
                          WidgetPermissionType.autostart,
                        );
                      },
                    ),
                ],
                const Divider(height: 16),
                row(
                  '课前提醒开关',
                  _classReminderEnabled ? '已开启' : '已关闭',
                  color: _classReminderEnabled ? ok : bad,
                ),
                row('已排课前提醒', '$_scheduledCount 条'),
                row('下条课前提醒', _nextAt == null ? '无' : _formatTime(_nextAt!)),
                row(
                  '考试提醒开关',
                  _examReminderEnabled ? '已开启' : '已关闭',
                  color: _examReminderEnabled ? ok : bad,
                ),
                row('已排考试提醒', '$_examScheduledCount 条'),
                row(
                  '下条考试提醒',
                  _examNextAt == null ? '无' : _formatTime(_examNextAt!),
                ),
                row('通知后台轮询', _noticePolling ? '已开启' : '未开启'),
                const SizedBox(height: 10),
                if (isAndroid && status != null)
                  Text(
                    '本机建议路径：\n'
                    '• 省电：${WidgetPermissionService.batterySettingsHint(status)}\n'
                    '${status.needsOemAutostartGuide ? '• 自启：${WidgetPermissionService.autostartSettingsHint(status)}' : ''}',
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.55,
                      color: scheme.onSurface.withValues(alpha: 0.6),
                    ),
                  )
                else
                  Text(
                    '提示：iOS 本地课前提醒由系统准点触发，后台公告轮询由系统机会式调度。',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.55,
                      color: scheme.onSurface.withValues(alpha: 0.6),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => _sendTestNotification(dialogContext),
              child: const Text('测试推送'),
            ),
            TextButton(
              onPressed: () {
                openAppSettings();
                Navigator.pop(dialogContext);
              },
              child: const Text('系统设置'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('关闭'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    final hasProblem = status != null &&
        (!status.notificationReady ||
            !status.exactAlarmReady ||
            !_classReminderEnabled);
    final hasWarning =
        !hasProblem && status != null && !status.batteryOptimizationReady;

    return ListTile(
      leading: Icon(
        hasProblem
            ? Icons.error_outline
            : (hasWarning
                ? Icons.battery_alert_outlined
                : Icons.fact_check_outlined),
        color: hasProblem
            ? Theme.of(context).colorScheme.error
            : (hasWarning
                ? Theme.of(context).colorScheme.tertiary
                : widget.accentColor),
      ),
      title: const Text('通知与提醒自检'),
      subtitle: Text(_subtitle, style: const TextStyle(fontSize: 12)),
      trailing: const Icon(Icons.chevron_right, size: 16, color: Colors.grey),
      onTap: _showDetails,
    );
  }
}
