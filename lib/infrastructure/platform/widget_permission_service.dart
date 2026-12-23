import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:home_widget/home_widget.dart';
import 'package:permission_handler/permission_handler.dart';

enum WidgetPermissionType {
  exactAlarm,
  notification,
  batteryOptimization,
  autostart,
}

class WidgetPermissionStatus {
  const WidgetPermissionStatus({
    required this.canScheduleExactAlarms,
    required this.exactAlarmRequired,
    required this.notificationGranted,
    required this.notificationRequired,
    required this.isXiaomiFamily,
    required this.sdkInt,
    this.oemFamily = 'generic',
    this.oemDisplayName = 'Android',
    this.isIgnoringBatteryOptimizations = true,
    this.batteryOptimizationRequired = false,
  });

  final bool canScheduleExactAlarms;
  final bool exactAlarmRequired;
  final bool notificationGranted;
  final bool notificationRequired;
  final bool isXiaomiFamily;
  final int sdkInt;

  /// 厂商家族标识：xiaomi / huawei / honor / oppo / vivo / samsung / meizu / generic
  final String oemFamily;
  final String oemDisplayName;
  final bool isIgnoringBatteryOptimizations;
  final bool batteryOptimizationRequired;

  bool get exactAlarmReady => !exactAlarmRequired || canScheduleExactAlarms;
  bool get notificationReady => !notificationRequired || notificationGranted;
  bool get batteryOptimizationReady =>
      !batteryOptimizationRequired || isIgnoringBatteryOptimizations;

  /// 是否需要重点配置「自启动/关联启动」的国产深度定制系统。
  bool get needsOemAutostartGuide =>
      isXiaomiFamily ||
      oemFamily == 'xiaomi' ||
      oemFamily == 'huawei' ||
      oemFamily == 'honor' ||
      oemFamily == 'oppo' ||
      oemFamily == 'vivo' ||
      oemFamily == 'meizu';

  /// 基础可检测权限（闹钟 + 通知）是否已就绪。
  bool get detectableReady => exactAlarmReady && notificationReady;
}

class WidgetPermissionRequirement {
  const WidgetPermissionRequirement({
    required this.type,
    required this.title,
    required this.description,
    required this.settingsHint,
    this.detectable = true,
  });

  final WidgetPermissionType type;
  final String title;
  final String description;
  final String settingsHint;
  final bool detectable;
}

class WidgetPermissionService {
  static const MethodChannel _channel =
      MethodChannel('edu.sdpei.JWSystem/widget_permission');
  static const String exactAlarmDeniedKey = 'widget_exact_alarm_denied';
  static bool _promptedThisSession = false;

  static bool get _isAndroid => !kIsWeb && Platform.isAndroid;
  static bool get _isIOS => !kIsWeb && Platform.isIOS;

  static bool get isHomeWidgetSupported => _isAndroid || _isIOS;

  static Future<WidgetPermissionStatus> getStatus() async {
    if (!_isAndroid) {
      return const WidgetPermissionStatus(
        canScheduleExactAlarms: true,
        exactAlarmRequired: false,
        notificationGranted: true,
        notificationRequired: false,
        isXiaomiFamily: false,
        sdkInt: 0,
      );
    }

    try {
      final result =
          await _channel.invokeMethod<Object>('getWidgetPermissionStatus');
      if (result is Map) {
        final oemFamily = (result['oemFamily'] as String?) ?? 'generic';
        final isXiaomi =
            result['isXiaomiFamily'] == true || oemFamily == 'xiaomi';
        return WidgetPermissionStatus(
          canScheduleExactAlarms: result['canScheduleExactAlarms'] == true,
          exactAlarmRequired: result['exactAlarmRequired'] == true,
          notificationGranted: result['notificationGranted'] == true,
          notificationRequired: result['notificationRequired'] == true,
          isXiaomiFamily: isXiaomi,
          sdkInt: (result['sdkInt'] as num?)?.toInt() ?? 0,
          oemFamily: oemFamily,
          oemDisplayName: (result['oemDisplayName'] as String?) ??
              oemDisplayNameFor(oemFamily),
          isIgnoringBatteryOptimizations:
              result['isIgnoringBatteryOptimizations'] != false,
          batteryOptimizationRequired:
              result['batteryOptimizationRequired'] == true,
        );
      }
    } catch (e) {
      debugPrint('Native widget permission status failed: $e');
    }

    return _fallbackStatus();
  }

  static String detectOemFamilyFromStrings(String manufacturer, String brand) {
    final combined = '${manufacturer.toLowerCase()} ${brand.toLowerCase()}';
    if (combined.contains('xiaomi') ||
        combined.contains('redmi') ||
        combined.contains('poco')) {
      return 'xiaomi';
    }
    if (combined.contains('honor')) return 'honor';
    if (combined.contains('huawei')) return 'huawei';
    if (combined.contains('oppo') ||
        combined.contains('oneplus') ||
        combined.contains('realme')) {
      return 'oppo';
    }
    if (combined.contains('vivo') || combined.contains('iqoo')) return 'vivo';
    if (combined.contains('samsung')) return 'samsung';
    if (combined.contains('meizu')) return 'meizu';
    return 'generic';
  }

  static String oemDisplayNameFor(String family) {
    switch (family) {
      case 'xiaomi':
        return '小米 / 红米 (HyperOS / MIUI)';
      case 'huawei':
        return '华为 (HarmonyOS / EMUI)';
      case 'honor':
        return '荣耀 (MagicOS)';
      case 'oppo':
        return 'OPPO / 一加 / 真我 (ColorOS)';
      case 'vivo':
        return 'vivo / iQOO (OriginOS)';
      case 'samsung':
        return '三星 (One UI)';
      case 'meizu':
        return '魅族 (Flyme)';
      default:
        return 'Android';
    }
  }

  static Future<WidgetPermissionStatus> _fallbackStatus() async {
    final info = await DeviceInfoPlugin().androidInfo;
    final sdkInt = info.version.sdkInt;
    final exactAlarmRequired = sdkInt >= 31;
    final notificationRequired = sdkInt >= 33;
    final statuses = await Future.wait([
      Permission.scheduleExactAlarm.status,
      Permission.notification.status,
    ]);
    final exactAlarmStatus = statuses[0];
    final notificationStatus = statuses[1];
    final oemFamily = detectOemFamilyFromStrings(info.manufacturer, info.brand);

    return WidgetPermissionStatus(
      canScheduleExactAlarms: exactAlarmStatus.isGranted,
      exactAlarmRequired: exactAlarmRequired,
      notificationGranted: notificationStatus.isGranted,
      notificationRequired: notificationRequired,
      isXiaomiFamily: oemFamily == 'xiaomi',
      sdkInt: sdkInt,
      oemFamily: oemFamily,
      oemDisplayName: oemDisplayNameFor(oemFamily),
      isIgnoringBatteryOptimizations: true,
      batteryOptimizationRequired: sdkInt >= 23,
    );
  }

  static String exactAlarmSettingsHint(WidgetPermissionStatus status) {
    switch (status.oemFamily) {
      case 'xiaomi':
        return '系统设置 → 应用 → 教务小助手 → 权限管理 → 闹钟和提醒 → 允许';
      case 'huawei':
      case 'honor':
        return '系统设置 → 应用和服务 → 应用管理 → 教务小助手 → 权限 → 闹钟和提醒 → 允许';
      case 'oppo':
        return '系统设置 → 应用 → 特殊应用权限 → 闹钟和提醒 → 教务小助手 → 允许';
      case 'vivo':
        return '系统设置 → 应用与权限 → 特殊应用权限 → 闹钟和提醒 → 教务小助手 → 允许';
      case 'samsung':
        return '系统设置 → 应用程序 → 右上角特殊访问 → 闹钟和提醒 → 教务小助手 → 允许';
      default:
        return '系统设置 → 应用 → 特殊应用权限 → 闹钟和提醒 → 教务小助手 → 允许';
    }
  }

  static String notificationSettingsHint(WidgetPermissionStatus status) {
    switch (status.oemFamily) {
      case 'xiaomi':
        return '系统设置 → 应用 → 教务小助手 → 通知管理 → 允许通知（并开启锁屏/悬浮通知）';
      case 'huawei':
      case 'honor':
        return '系统设置 → 通知和状态栏 → 教务小助手 → 允许通知（开启横幅与锁屏通知）';
      case 'oppo':
        return '系统设置 → 通知与状态栏 → 应用通知管理 → 教务小助手 → 允许通知';
      case 'vivo':
        return '系统设置 → 通知与状态栏 → 应用通知管理 → 教务小助手 → 允许通知与锁屏显示';
      case 'samsung':
        return '系统设置 → 通知 → 应用通知 → 教务小助手 → 允许通知';
      default:
        return '系统设置 → 应用 → 教务小助手 → 通知管理 → 允许通知';
    }
  }

  static String batterySettingsHint(WidgetPermissionStatus status) {
    switch (status.oemFamily) {
      case 'xiaomi':
        return '系统设置 → 应用 → 教务小助手 → 电量消耗 → 省电策略 → 无限制';
      case 'huawei':
      case 'honor':
        return '系统设置 → 电池 → 应用启动管理 → 教务小助手 → 关闭自动管理并勾选允许后台活动';
      case 'oppo':
        return '系统设置 → 电池 → 应用耗电管理 → 教务小助手 → 允许完全后台行为';
      case 'vivo':
        return '系统设置 → 电池 → 后台耗电管理 → 教务小助手 → 允许后台高耗电';
      case 'samsung':
        return '系统设置 → 应用程序 → 教务小助手 → 电池 → 不受限制';
      case 'meizu':
        return '手机管家 → 省电模式 → 待机耗电管理 → 教务小助手 → 允许后台运行';
      default:
        return '系统设置 → 应用 → 教务小助手 → 电池 → 不受限制 / 关闭电池优化';
    }
  }

  static String autostartSettingsHint(WidgetPermissionStatus status) {
    switch (status.oemFamily) {
      case 'xiaomi':
        return '系统设置 → 应用设置 → 权限管理 → 自启动管理 → 教务小助手 → 开启';
      case 'huawei':
      case 'honor':
        return '系统设置 → 应用和服务 → 应用启动管理 → 教务小助手 → 手动管理（允许自启动与后台活动）';
      case 'oppo':
        return '系统设置 → 应用 → 自启动 → 教务小助手 → 开启';
      case 'vivo':
        return 'i管家 → 应用管理 → 权限管理 → 自启动 → 教务小助手 → 开启';
      case 'meizu':
        return '手机管家 → 权限管理 → 后台管理 → 教务小助手 → 保持后台运行';
      default:
        return '系统设置 → 应用管理 → 教务小助手 → 允许自启动 / 后台运行';
    }
  }

  static List<WidgetPermissionRequirement> unmetRequirementsFromStatus(
    WidgetPermissionStatus status,
  ) {
    final missing = <WidgetPermissionRequirement>[];

    if (status.exactAlarmRequired && !status.canScheduleExactAlarms) {
      missing.add(WidgetPermissionRequirement(
        type: WidgetPermissionType.exactAlarm,
        title: '闹钟和提醒',
        description:
            '课前提醒与课表小组件需要在每节课前/结束后准时唤醒，请允许「闹钟和提醒」权限。',
        settingsHint: exactAlarmSettingsHint(status),
      ));
    }

    if (status.notificationRequired && !status.notificationGranted) {
      missing.add(WidgetPermissionRequirement(
        type: WidgetPermissionType.notification,
        title: '通知（提醒）',
        description:
            '开启通知后课前提醒与校园新公告可及时弹出，HyperOS/HarmonyOS 等系统常显示为「提醒/通知」。',
        settingsHint: notificationSettingsHint(status),
      ));
    }

    if (status.batteryOptimizationRequired &&
        !status.isIgnoringBatteryOptimizations) {
      missing.add(WidgetPermissionRequirement(
        type: WidgetPermissionType.batteryOptimization,
        title: '关闭省电限制（电池优化白名单）',
        description:
            '${status.oemDisplayName} 在锁屏或静置后可能拦截后台定时任务，设为「无限制」可显著提高提醒准点率。',
        settingsHint: batterySettingsHint(status),
        detectable: false, // 仅作为建议项，不阻塞基础就绪状态
      ));
    }

    if (status.needsOemAutostartGuide) {
      missing.add(WidgetPermissionRequirement(
        type: WidgetPermissionType.autostart,
        title: '自启动与后台保活',
        description:
            '${status.oemDisplayName} 需在「自启动/应用启动管理」中放行本应用，重启手机后小组件与课前提醒才能自动恢复。',
        settingsHint: autostartSettingsHint(status),
        detectable: false,
      ));
    }

    return missing;
  }

  static Future<List<WidgetPermissionRequirement>> getUnmetRequirements() async {
    if (!_isAndroid) return [];

    final status = await getStatus();
    return unmetRequirementsFromStatus(status);
  }

  static Future<bool> requestRequirement(WidgetPermissionType type) async {
    switch (type) {
      case WidgetPermissionType.exactAlarm:
        final status = await Permission.scheduleExactAlarm.request();
        if (status.isGranted) return true;
        try {
          await _channel.invokeMethod<bool>('openExactAlarmSettings');
        } catch (_) {
          await openAppSettings();
        }
        return false;
      case WidgetPermissionType.notification:
        final status = await Permission.notification.request();
        if (status.isGranted) return true;
        try {
          await _channel.invokeMethod<bool>('openNotificationSettings');
        } catch (_) {
          await openAppSettings();
        }
        return false;
      case WidgetPermissionType.batteryOptimization:
        try {
          return await _channel
                  .invokeMethod<bool>('openBatteryOptimizationSettings') ??
              false;
        } catch (_) {
          await openAppSettings();
          return false;
        }
      case WidgetPermissionType.autostart:
        try {
          return await _channel.invokeMethod<bool>('openAutostartSettings') ??
              false;
        } catch (_) {
          await openAppSettings();
          return false;
        }
    }
  }

  static Future<bool> consumeNativeExactAlarmDeniedFlag() async {
    if (!_isAndroid) return false;
    try {
      final denied = await HomeWidget.getWidgetData<bool>(
        exactAlarmDeniedKey,
        defaultValue: false,
      );
      if (denied == true) {
        await HomeWidget.saveWidgetData<bool>(exactAlarmDeniedKey, false);
        return true;
      }
    } catch (e) {
      debugPrint('Failed to read widget exact alarm flag: $e');
    }
    return false;
  }

  static Future<void> promptIfNeeded(BuildContext context) async {
    if (!context.mounted || !isHomeWidgetSupported) return;

    final nativeDenied = await consumeNativeExactAlarmDeniedFlag();
    final status = await getStatus();
    final missing = unmetRequirementsFromStatus(status)
        .where((item) => item.detectable)
        .toList();
    if (!nativeDenied && missing.isEmpty) return;
    if (_promptedThisSession && missing.isEmpty) return;

    _promptedThisSession = true;
    if (!context.mounted) return;

    if (missing.isNotEmpty) {
      await showRequirementsDialog(context, missing);
      return;
    }

    if (nativeDenied && context.mounted) {
      await showRequirementsDialog(
        context,
        [
          WidgetPermissionRequirement(
            type: WidgetPermissionType.exactAlarm,
            title: '闹钟和提醒',
            description:
                '课表小组件未能设置定时刷新，可能因为未授予「闹钟和提醒」权限。'
                '请开启后，小组件才能在每节课结束后自动更新。',
            settingsHint: exactAlarmSettingsHint(status),
          ),
        ],
      );
    }
  }

  static Future<void> showRequirementsDialog(
    BuildContext context,
    List<WidgetPermissionRequirement> requirements,
  ) async {
    if (!context.mounted || requirements.isEmpty) return;

    final body = requirements
        .map(
          (item) => Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(item.description),
                const SizedBox(height: 4),
                Text(
                  '开启路径：${item.settingsHint}',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context)
                        .colorScheme
                        .onSurface
                        .withValues(alpha: 0.6),
                  ),
                ),
              ],
            ),
          ),
        )
        .toList();

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('小组件与提醒权限'),
        content: SingleChildScrollView(child: Column(children: body)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('稍后'),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(dialogContext);
              for (final item in requirements) {
                final granted = await requestRequirement(item.type);
                if (item.type == WidgetPermissionType.autostart ||
                    item.type == WidgetPermissionType.batteryOptimization) {
                  break;
                }
                if (granted) continue;
                break;
              }
            },
            child: const Text('去开启'),
          ),
        ],
      ),
    );
  }

  static String platformGuideText() {
    if (_isIOS) {
      return '长按主屏幕 → 点左上角「+」→ 搜索「教务小助手」→ 添加「今日课表」或「绩点与学分」小组件。';
    }
    if (_isAndroid) {
      return '长按主屏幕 → 小组件 → 找到「教务小助手」→ 添加「今日课表」或「学业进度」（已自动适配浅色/深色主题）。';
    }
    return '当前平台不支持桌面小组件。';
  }
}
