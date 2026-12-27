import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:JWHelper/app/presentation/app_biometric_lock_gate.dart';
import 'package:JWHelper/core/constants/campus_config.dart';
import 'package:JWHelper/core/security/app_security.dart';
import 'package:JWHelper/core/security/smart_sdpei_biometric_guard.dart';

class _FakeBiometricDriver implements BiometricAuthDriver {
  _FakeBiometricDriver({
    this.availability = const BiometricAvailability(
      available: true,
      hasBiometric: true,
      label: '指纹 / 人脸',
    ),
  });

  BiometricAvailability availability;
  BiometricAuthResult nextAuthResult = const BiometricAuthResult(success: true);
  int authCalls = 0;

  @override
  Future<BiometricAvailability> checkAvailability() async => availability;

  @override
  Future<BiometricAuthResult> authenticate({required String reason}) async {
    authCalls++;
    return nextAuthResult;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('AppSecurity', () {
    test('isTrustedSdpeiOrigin 严格校验 HTTPS 与受信任校园合法子域', () {
      final root = CampusConfig.trustedDomain;
      expect(
        AppSecurity.isTrustedSdpeiOrigin(Uri.parse('https://$root')),
        isTrue,
      );
      expect(
        AppSecurity.isTrustedSdpeiOrigin(
          Uri.parse('https://sso.$root/oauth2/authorize'),
        ),
        isTrue,
      );
      expect(
        AppSecurity.isTrustedSdpeiOrigin(
          Uri.parse('https://qdxt.$root:7083/pages/sso'),
        ),
        isTrue,
      );

      expect(AppSecurity.isTrustedSdpeiOrigin(null), isFalse);
      expect(
        AppSecurity.isTrustedSdpeiOrigin(Uri.parse('http://$root')),
        isFalse,
      );
      expect(
        AppSecurity.isTrustedSdpeiOrigin(
          Uri.parse('https://evil-$root/login'),
        ),
        isFalse,
      );
      expect(
        AppSecurity.isTrustedSdpeiOrigin(
          Uri.parse('https://$root.evil.com/login'),
        ),
        isFalse,
      );
      expect(
        AppSecurity.isTrustedSdpeiOrigin(Uri.parse('file:///etc/passwd')),
        isFalse,
      );
    });

    test('isAllowedWebViewNavigation 拦截高危协议', () {
      expect(
        AppSecurity.isAllowedWebViewNavigation(
          Uri.parse('https://static.sdpei.edu.cn/h5/'),
        ),
        isTrue,
      );
      expect(
        AppSecurity.isAllowedWebViewNavigation(Uri.parse('about:blank')),
        isTrue,
      );
      expect(
        AppSecurity.isAllowedWebViewNavigation(
          Uri.parse('file:///data/data/edu.sdpei.JWSystem/cache'),
        ),
        isFalse,
      );
      expect(
        AppSecurity.isAllowedWebViewNavigation(
          Uri.parse('content://media/external/images/1'),
        ),
        isFalse,
      );
      expect(
        AppSecurity.isAllowedWebViewNavigation(Uri.parse('javascript:alert(1)')),
        isFalse,
      );
      expect(
        AppSecurity.isAllowedWebViewNavigation(
          Uri.parse('data:text/html,hi'),
          allowDataUri: false,
        ),
        isFalse,
      );
      expect(
        AppSecurity.isAllowedWebViewNavigation(
          Uri.parse('data:text/html,hi'),
          allowDataUri: true,
        ),
        isTrue,
      );
    });

    test('sanitizeLogText 对令牌与密码字段脱敏', () {
      const raw =
          'GET https://sso.sdpei.edu.cn?userToken=SECRET123&CTTICKET=TK456 password=pw789';
      final masked = AppSecurity.sanitizeLogText(raw);
      expect(masked, isNot(contains('SECRET123')));
      expect(masked, isNot(contains('TK456')));
      expect(masked, isNot(contains('pw789')));
      expect(masked, contains('userToken=***'));
      expect(masked, contains('CTTICKET=***'));
      expect(masked, contains('password=***'));
    });

    test('CampusConfig.init 可在未传 dart-define 时自动回退读取本地资产配置', () async {
      addTearDown(CampusConfig.resetForTest);
      CampusConfig.resetForTest();
      final bundle = _MemoryAssetBundle({
        CampusConfig.localAssetPath:
            '{"TRUSTED_CAMPUS_DOMAIN":"demo.edu.cn","QDXT_WEB_URL":"https://qdxt.demo.edu.cn/sso","SSO_CLIENT_ID":"cid-123"}',
      });
      await CampusConfig.init(bundle: bundle);
      expect(CampusConfig.trustedDomain, 'demo.edu.cn');
      expect(CampusConfig.qdxtWebUrl, 'https://qdxt.demo.edu.cn/sso');
      expect(CampusConfig.isConfigured, isTrue);
      expect(
        AppSecurity.isTrustedSdpeiOrigin(Uri.parse('https://sso.demo.edu.cn')),
        isTrue,
      );
    });

    test('writeSecure 遇到 iOS Keychain -25299 重复条目时自动清理旧项并重试成功',
        () async {
      final primary = _FakeSecureStorage(throwDuplicateOnFirstWrite: true);
      final legacy = _FakeSecureStorage(initial: {'k_pwd': 'old_pwd'});

      await AppSecurity.writeSecure(
        key: 'k_pwd',
        value: 'new_pwd',
        storage: primary,
        legacyStorage: legacy,
      );

      expect(primary.data['k_pwd'], 'new_pwd');
      expect(legacy.data.containsKey('k_pwd'), isFalse);
    });

    test('readSecure 可将旧版 Keychain 条目自动迁移到新版强化存储', () async {
      final primary = _FakeSecureStorage();
      final legacy = _FakeSecureStorage(initial: {'k_pwd': 'legacy_secret'});

      final value = await AppSecurity.readSecure(
        key: 'k_pwd',
        storage: primary,
        legacyStorage: legacy,
      );

      expect(value, 'legacy_secret');
      expect(primary.data['k_pwd'], 'legacy_secret');
      expect(legacy.data.containsKey('k_pwd'), isFalse);

      await AppSecurity.deleteSecure(
        key: 'k_pwd',
        storage: primary,
        legacyStorage: legacy,
      );
      expect(primary.data.containsKey('k_pwd'), isFalse);
    });
  });

  group('SmartSdpeiBiometricGuard', () {
    test('默认关闭时直接放行不弹窗', () async {
      final prefs = await SharedPreferences.getInstance();
      final driver = _FakeBiometricDriver();
      final guard = SmartSdpeiBiometricGuard(
        initialPrefs: prefs,
        driver: driver,
      );

      expect(guard.enabled, isFalse);
      expect(guard.isUnlocked, isTrue);
      expect(await guard.verifyAccess(resourceName: '智慧考勤'), isTrue);
      expect(driver.authCalls, 0);
    });

    test('设备不可用时无法开启保护', () async {
      final prefs = await SharedPreferences.getInstance();
      final driver = _FakeBiometricDriver(
        availability: BiometricAvailability.unavailable,
      );
      final guard = SmartSdpeiBiometricGuard(
        initialPrefs: prefs,
        driver: driver,
      );

      final result = await guard.setEnabled(true);
      expect(result.success, isFalse);
      expect(guard.enabled, isFalse);
      expect(driver.authCalls, 0);
    });

    test('开启、会话宽限免重复、后台重锁、关闭需再次验证', () async {
      var now = DateTime(2026, 12, 26, 10, 0);
      final prefs = await SharedPreferences.getInstance();
      final driver = _FakeBiometricDriver();
      final guard = SmartSdpeiBiometricGuard(
        initialPrefs: prefs,
        driver: driver,
        sessionGrace: const Duration(minutes: 2),
        nowProvider: () => now,
      );

      // 取消验证时无法开启
      driver.nextAuthResult = const BiometricAuthResult(
        success: false,
        cancelled: true,
        message: '已取消验证',
      );
      final cancelEnable = await guard.setEnabled(true);
      expect(cancelEnable.success, isFalse);
      expect(guard.enabled, isFalse);

      // 成功验证后开启并进入已解锁窗口
      driver.nextAuthResult = const BiometricAuthResult(success: true);
      final okEnable = await guard.setEnabled(true);
      expect(okEnable.success, isTrue);
      expect(guard.enabled, isTrue);
      expect(prefs.getBool(SmartSdpeiBiometricGuard.prefKey), isTrue);
      final callsAfterEnable = driver.authCalls;

      // 2 分钟内访问直接放行
      now = now.add(const Duration(seconds: 60));
      expect(await guard.verifyAccess(resourceName: '数字学生证'), isTrue);
      expect(driver.authCalls, callsAfterEnable);

      // 切到后台立即重锁
      guard.lockSession();
      expect(guard.isUnlocked, isFalse);
      expect(await guard.verifyAccess(resourceName: '通知公告'), isTrue);
      expect(driver.authCalls, callsAfterEnable + 1);

      // 超过会话宽限自动过期重锁
      now = now.add(const Duration(minutes: 3));
      expect(guard.isUnlocked, isFalse);

      // 关闭时若验证取消则继续保持开启
      driver.nextAuthResult = const BiometricAuthResult(
        success: false,
        cancelled: true,
      );
      final cancelDisable = await guard.setEnabled(false);
      expect(cancelDisable.success, isFalse);
      expect(guard.enabled, isTrue);

      // 验证通过后成功关闭
      driver.nextAuthResult = const BiometricAuthResult(success: true);
      final okDisable = await guard.setEnabled(false);
      expect(okDisable.success, isTrue);
      expect(guard.enabled, isFalse);
      expect(prefs.getBool(SmartSdpeiBiometricGuard.prefKey), isFalse);
    });

    test('进入应用前验证开关独立工作，并在认证进行中忽略后台锁定防死循环', () async {
      final completer = Completer<BiometricAuthResult>();
      final driver = _PendingBiometricDriver(completer);
      final prefs = await SharedPreferences.getInstance();
      final guard = SmartSdpeiBiometricGuard(
        initialPrefs: prefs,
        driver: driver,
      );

      expect(guard.appLaunchEnabled, isFalse);
      expect(guard.isAppUnlocked, isTrue);

      // 开启过程触发认证弹窗时模拟系统切 inactive/paused，不应触发重锁
      final enableFuture = guard.setAppLaunchEnabled(true);
      await Future<void>.delayed(Duration.zero);
      expect(guard.isAuthenticating, isTrue);
      guard.lockAllOnBackground();
      completer.complete(const BiometricAuthResult(success: true));

      final enableResult = await enableFuture;
      expect(enableResult.success, isTrue);
      expect(guard.appLaunchEnabled, isTrue);
      expect(guard.isAppUnlocked, isTrue);
      expect(prefs.getBool(SmartSdpeiBiometricGuard.appLaunchPrefKey), isTrue);

      // 退到后台立即锁定应用入口
      guard.lockAllOnBackground();
      expect(guard.isAppUnlocked, isFalse);

      // 再次通过验证即可解锁
      driver.overrideResult = const BiometricAuthResult(success: true);
      expect(await guard.verifyAppLaunch(), isTrue);
      expect(guard.isAppUnlocked, isTrue);
    });

    testWidgets('AppBiometricLockGate 开启时遮蔽内容并在取消后停留在锁定页',
        (tester) async {
      SharedPreferences.setMockInitialValues({
        SmartSdpeiBiometricGuard.appLaunchPrefKey: true,
      });
      final prefs = await SharedPreferences.getInstance();
      final driver = _FakeBiometricDriver()
        ..nextAuthResult = const BiometricAuthResult(
          success: false,
          cancelled: true,
        );
      final guard = SmartSdpeiBiometricGuard(
        initialPrefs: prefs,
        driver: driver,
      );

      await tester.pumpWidget(
        ChangeNotifierProvider<SmartSdpeiBiometricGuard>.value(
          value: guard,
          child: const MaterialApp(
            home: AppBiometricLockGate(
              child: Scaffold(body: Text('受保护的主页')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 取消后只自动弹窗一次，不死循环
      expect(driver.authCalls, 1);
      expect(find.text('教务小助手已锁定'), findsOneWidget);
      expect(find.text('点击验证'), findsOneWidget);

      // 再次点击验证并成功，立即放行
      driver.nextAuthResult = const BiometricAuthResult(success: true);
      await tester.tap(find.text('点击验证'));
      await tester.pumpAndSettle();

      expect(driver.authCalls, 2);
      expect(find.text('教务小助手已锁定'), findsNothing);
      expect(find.text('受保护的主页'), findsOneWidget);
    });
  });
}

class _FakeSecureStorage extends FlutterSecureStorage {
  _FakeSecureStorage({
    Map<String, String>? initial,
    this.throwDuplicateOnFirstWrite = false,
  }) : data = Map<String, String>.from(initial ?? const {});

  final Map<String, String> data;
  bool throwDuplicateOnFirstWrite;

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      data[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (throwDuplicateOnFirstWrite) {
      throwDuplicateOnFirstWrite = false;
      throw PlatformException(
        code: 'Unexpected security result code',
        message: 'Code: -25299, Message: The specified item already exists in the keychain.',
        details: -25299,
      );
    }
    if (value == null) {
      data.remove(key);
    } else {
      data[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    data.remove(key);
  }
}

class _MemoryAssetBundle extends CachingAssetBundle {
  _MemoryAssetBundle(this._assets);

  final Map<String, String> _assets;

  @override
  Future<ByteData> load(String key) async {
    throw FlutterError('Asset not found: $key');
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    final value = _assets[key];
    if (value == null) throw FlutterError('Asset not found: $key');
    return value;
  }
}

class _PendingBiometricDriver implements BiometricAuthDriver {
  _PendingBiometricDriver(this.completer);

  final Completer<BiometricAuthResult> completer;
  BiometricAuthResult? overrideResult;

  @override
  Future<BiometricAvailability> checkAvailability() async =>
      const BiometricAvailability(
        available: true,
        hasBiometric: true,
        label: '指纹 / 人脸',
      );

  @override
  Future<BiometricAuthResult> authenticate({required String reason}) {
    if (overrideResult != null) {
      return Future<BiometricAuthResult>.value(overrideResult!);
    }
    return completer.future;
  }
}
