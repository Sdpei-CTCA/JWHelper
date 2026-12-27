import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class BiometricAvailability {
  const BiometricAvailability({
    required this.available,
    required this.hasBiometric,
    required this.label,
  });

  final bool available;
  final bool hasBiometric;
  final String label;

  static const BiometricAvailability unavailable = BiometricAvailability(
    available: false,
    hasBiometric: false,
    label: '不可用',
  );
}

class BiometricAuthResult {
  const BiometricAuthResult({
    required this.success,
    this.cancelled = false,
    this.message = '',
  });

  final bool success;
  final bool cancelled;
  final String message;
}

abstract class BiometricAuthDriver {
  Future<BiometricAvailability> checkAvailability();
  Future<BiometricAuthResult> authenticate({required String reason});
}

/// 零依赖原生指纹/人脸/锁屏验证通道（Android 框架 BiometricPrompt / iOS LocalAuthentication）。
class MethodChannelBiometricDriver implements BiometricAuthDriver {
  const MethodChannelBiometricDriver();

  static const MethodChannel _channel =
      MethodChannel('edu.sdpei.JWSystem/biometric_auth');

  @override
  Future<BiometricAvailability> checkAvailability() async {
    if (kIsWeb) return BiometricAvailability.unavailable;
    try {
      final result =
          await _channel.invokeMapMethod<String, dynamic>('checkAvailability');
      if (result == null) return BiometricAvailability.unavailable;
      return BiometricAvailability(
        available: result['available'] == true,
        hasBiometric: result['hasBiometric'] == true,
        label: (result['label'] as String?) ?? '身份验证',
      );
    } on MissingPluginException {
      return BiometricAvailability.unavailable;
    } on PlatformException {
      return BiometricAvailability.unavailable;
    }
  }

  @override
  Future<BiometricAuthResult> authenticate({required String reason}) async {
    if (kIsWeb) {
      return const BiometricAuthResult(
        success: false,
        message: '当前平台不支持生物识别验证',
      );
    }
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        'authenticate',
        <String, dynamic>{'reason': reason},
      );
      if (result == null) {
        return const BiometricAuthResult(
          success: false,
          message: '验证未完成，请重试',
        );
      }
      return BiometricAuthResult(
        success: result['success'] == true,
        cancelled: result['cancelled'] == true,
        message: (result['message'] as String?) ?? '',
      );
    } on MissingPluginException {
      return const BiometricAuthResult(
        success: false,
        message: '当前平台不支持生物识别验证',
      );
    } on PlatformException catch (e) {
      return BiometricAuthResult(
        success: false,
        message: e.message ?? '验证失败，请重试',
      );
    }
  }
}

/// 智慧山体资源访问前的指纹/人脸验证守卫。
///
/// 开启后，进入智慧考勤、通知公告、校历、数字学生证及智慧山体账号设置前，
/// 需要通过设备生物识别（指纹/面容）或锁屏密码验证；
/// 验证通过后在短会话窗口内免重复弹窗，App 退至后台时立即重新锁定。
class SmartSdpeiBiometricGuard with ChangeNotifier {
  SmartSdpeiBiometricGuard({
    SharedPreferences? initialPrefs,
    BiometricAuthDriver? driver,
    this.sessionGrace = const Duration(minutes: 2),
    DateTime Function()? nowProvider,
  })  : _driver = driver ?? const MethodChannelBiometricDriver(),
        _nowProvider = nowProvider ?? DateTime.now {
    if (initialPrefs != null) {
      _enabled = initialPrefs.getBool(prefKey) ?? false;
      _appLaunchEnabled = initialPrefs.getBool(appLaunchPrefKey) ?? false;
      _loaded = true;
    } else {
      unawaited(_loadFromPrefs());
    }
  }

  static const String prefKey = 'smart_sdpei_biometric_lock_enabled';
  static const String appLaunchPrefKey = 'app_launch_biometric_lock_enabled';

  final BiometricAuthDriver _driver;
  final Duration sessionGrace;
  final DateTime Function() _nowProvider;

  bool _enabled = false;
  bool _appLaunchEnabled = false;
  bool _appUnlocked = false;
  bool _isAuthenticating = false;
  bool _loaded = false;
  DateTime? _unlockedAt;
  Future<bool>? _inFlightVerification;
  Future<bool>? _inFlightAppVerification;

  bool get enabled => _enabled;
  bool get appLaunchEnabled => _appLaunchEnabled;
  bool get isAppUnlocked => !_appLaunchEnabled || _appUnlocked;
  bool get isAuthenticating => _isAuthenticating;
  bool get isLoaded => _loaded;

  bool get isUnlocked {
    if (!_enabled) return true;
    final unlockedAt = _unlockedAt;
    if (unlockedAt == null) return false;
    return _nowProvider().difference(unlockedAt) < sessionGrace;
  }

  /// 安全获取上下文中的守卫；局部测试树未挂载时返回 null 而非抛异常。
  static SmartSdpeiBiometricGuard? maybeOf(
    BuildContext context, {
    bool listen = false,
  }) {
    try {
      return Provider.of<SmartSdpeiBiometricGuard>(context, listen: listen);
    } on ProviderNotFoundException {
      return null;
    }
  }

  Future<void> _loadFromPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _enabled = prefs.getBool(prefKey) ?? false;
      _appLaunchEnabled = prefs.getBool(appLaunchPrefKey) ?? false;
    } catch (_) {
      _enabled = false;
      _appLaunchEnabled = false;
    } finally {
      _loaded = true;
      notifyListeners();
    }
  }

  Future<BiometricAvailability> checkAvailability() =>
      _driver.checkAvailability();

  /// App 切入后台时立即锁定智慧山体会话（认证弹窗进行中忽略，避免死循环重锁）。
  void lockSession() {
    if (_isAuthenticating || _unlockedAt == null) return;
    _unlockedAt = null;
    if (_enabled) {
      notifyListeners();
    }
  }

  /// App 切入后台时立即锁定应用入口（认证弹窗进行中忽略，避免死循环重锁）。
  void lockAppSession() {
    if (_isAuthenticating || !_appLaunchEnabled || !_appUnlocked) return;
    _appUnlocked = false;
    notifyListeners();
  }

  /// 退至后台时统一锁定智慧山体会话与应用入口锁。
  void lockAllOnBackground() {
    lockSession();
    lockAppSession();
  }

  Future<BiometricAuthResult> _authenticateWithGuard(String reason) async {
    _isAuthenticating = true;
    try {
      return await _driver.authenticate(reason: reason);
    } finally {
      _isAuthenticating = false;
    }
  }

  /// 开启或关闭「进入应用前指纹/人脸验证」；开启和关闭均要求先通过一次身份验证。
  Future<BiometricAuthResult> setAppLaunchEnabled(bool nextValue) async {
    if (nextValue == _appLaunchEnabled) {
      return const BiometricAuthResult(success: true);
    }

    if (nextValue) {
      final availability = await _driver.checkAvailability();
      if (!availability.available) {
        return const BiometricAuthResult(
          success: false,
          message: '当前设备未启用指纹、人脸或锁屏密码',
        );
      }
      final result = await _authenticateWithGuard('验证身份以开启进入应用保护');
      if (!result.success) return result;
      _appLaunchEnabled = true;
      _appUnlocked = true;
    } else {
      final result = await _authenticateWithGuard('验证身份以关闭进入应用保护');
      if (!result.success) return result;
      _appLaunchEnabled = false;
      _appUnlocked = false;
    }

    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(appLaunchPrefKey, _appLaunchEnabled);
    return const BiometricAuthResult(success: true);
  }

  /// 在启动或从后台恢复进入应用时执行身份校验；并发请求共享同一次系统验证弹窗。
  Future<bool> verifyAppLaunch() {
    if (!_appLaunchEnabled || _appUnlocked) {
      return Future<bool>.value(true);
    }
    final existing = _inFlightAppVerification;
    if (existing != null) return existing;

    final future = _runAppVerification();
    _inFlightAppVerification = future;
    return future;
  }

  Future<bool> _runAppVerification() async {
    try {
      final result = await _authenticateWithGuard('请验证身份以进入教务小助手');
      if (result.success) {
        _appUnlocked = true;
        notifyListeners();
        return true;
      }
      return false;
    } finally {
      _inFlightAppVerification = null;
    }
  }

  /// 开启或关闭生物识别保护；开启前检测设备能力，开启和关闭均要求先通过一次身份验证。
  Future<BiometricAuthResult> setEnabled(bool nextValue) async {
    if (nextValue == _enabled) {
      return const BiometricAuthResult(success: true);
    }

    if (nextValue) {
      final availability = await _driver.checkAvailability();
      if (!availability.available) {
        return const BiometricAuthResult(
          success: false,
          message: '当前设备未启用指纹、人脸或锁屏密码',
        );
      }
      final result = await _authenticateWithGuard('验证身份以开启智慧山体访问保护');
      if (!result.success) return result;
      _enabled = true;
      _unlockedAt = _nowProvider();
    } else {
      final result = await _authenticateWithGuard('验证身份以关闭智慧山体访问保护');
      if (!result.success) return result;
      _enabled = false;
      _unlockedAt = null;
    }

    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(prefKey, _enabled);
    return const BiometricAuthResult(success: true);
  }

  /// 在访问智慧山体受保护资源前执行校验；并发请求共享同一次系统验证弹窗。
  Future<bool> verifyAccess({required String resourceName}) {
    if (!_enabled || isUnlocked) {
      return Future<bool>.value(true);
    }
    final existing = _inFlightVerification;
    if (existing != null) return existing;

    final future = _runVerification(resourceName);
    _inFlightVerification = future;
    return future;
  }

  Future<bool> _runVerification(String resourceName) async {
    try {
      final result = await _authenticateWithGuard(
        '请验证身份以访问智慧山体 · $resourceName',
      );
      if (result.success) {
        _unlockedAt = _nowProvider();
        notifyListeners();
        return true;
      }
      return false;
    } finally {
      _inFlightVerification = null;
    }
  }
}
