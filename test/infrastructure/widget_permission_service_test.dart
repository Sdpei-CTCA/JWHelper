import 'package:flutter_test/flutter_test.dart';
import 'package:JWHelper/infrastructure/platform/widget_permission_service.dart';

void main() {
  test('platformGuideText mentions home widgets on supported platforms', () {
    final guide = WidgetPermissionService.platformGuideText();
    expect(guide.contains('小组件') || guide.contains('不支持'), isTrue);
  });

  test('detectableReady requires alarm and notification only', () {
    const status = WidgetPermissionStatus(
      canScheduleExactAlarms: true,
      exactAlarmRequired: true,
      notificationGranted: true,
      notificationRequired: true,
      isXiaomiFamily: true,
      sdkInt: 34,
    );

    expect(status.detectableReady, isTrue);
  });

  test('detects all major Android OEM families and builds tailored hints', () {
    expect(
      WidgetPermissionService.detectOemFamilyFromStrings('Xiaomi', 'Redmi'),
      'xiaomi',
    );
    expect(
      WidgetPermissionService.detectOemFamilyFromStrings('HUAWEI', 'HUAWEI'),
      'huawei',
    );
    expect(
      WidgetPermissionService.detectOemFamilyFromStrings('HONOR', 'HONOR'),
      'honor',
    );
    expect(
      WidgetPermissionService.detectOemFamilyFromStrings('OnePlus', 'OnePlus'),
      'oppo',
    );
    expect(
      WidgetPermissionService.detectOemFamilyFromStrings('vivo', 'iQOO'),
      'vivo',
    );
    expect(
      WidgetPermissionService.detectOemFamilyFromStrings('samsung', 'samsung'),
      'samsung',
    );
    expect(
      WidgetPermissionService.detectOemFamilyFromStrings('Meizu', 'meizu'),
      'meizu',
    );

    const huaweiStatus = WidgetPermissionStatus(
      canScheduleExactAlarms: true,
      exactAlarmRequired: true,
      notificationGranted: true,
      notificationRequired: true,
      isXiaomiFamily: false,
      sdkInt: 34,
      oemFamily: 'huawei',
      oemDisplayName: '华为 (HarmonyOS / EMUI)',
      isIgnoringBatteryOptimizations: false,
      batteryOptimizationRequired: true,
    );
    expect(huaweiStatus.needsOemAutostartGuide, isTrue);
    expect(huaweiStatus.batteryOptimizationReady, isFalse);
    final reqs = WidgetPermissionService.unmetRequirementsFromStatus(huaweiStatus);
    expect(
      reqs.any((r) => r.type == WidgetPermissionType.batteryOptimization),
      isTrue,
    );
    expect(
      reqs.any((r) => r.type == WidgetPermissionType.autostart),
      isTrue,
    );
  });
}
