import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:JWHelper/core/constants/campus_config.dart';

/// 应用级安全基础设施：统一加密存储选项、受信任域名校验、WebView 导航防护与日志脱敏。
class AppSecurity {
  const AppSecurity._();

  /// 强化版安全存储：
  /// - iOS 使用 `first_unlock_this_device`，阻止凭据随 iCloud/iTunes 备份导出，
  ///   同时保证设备首次解锁后后台同步仍可正常读取 Keychain；
  /// - Android 启用 `resetOnError: true`，避免系统升级导致 Keystore 密钥损坏时反复崩溃。
  static const FlutterSecureStorage secureStorage = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
    aOptions: AndroidOptions(
      resetOnError: true,
    ),
  );

  /// 历史版本（<= 1.5.4）使用的默认 Keychain 选项（`KeychainAccessibility.unlocked`），
  /// 用于在 iOS 覆盖升级时平滑迁移旧凭据并避免 `-25299 (errSecDuplicateItem)` 冲突。
  static const FlutterSecureStorage _legacyIosStorage = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.unlocked,
    ),
    aOptions: AndroidOptions(
      resetOnError: true,
    ),
  );

  static bool get _isApplePlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  /// 判断是否为 iOS/macOS Keychain 重复条目错误（`errSecDuplicateItem = -25299`）。
  @visibleForTesting
  static bool isDuplicateKeychainError(Object error) {
    if (error is PlatformException) {
      final combined =
          '${error.code} ${error.message ?? ''} ${error.details ?? ''}'
              .toLowerCase();
      return combined.contains('-25299') ||
          combined.contains('already exists in the keychain') ||
          combined.contains('errsecduplicateitem');
    }
    final text = error.toString().toLowerCase();
    return text.contains('-25299') ||
        text.contains('already exists in the keychain');
  }

  /// 安全读取凭据：优先读取当前强化 Keychain 项；若 iOS 覆盖升级后命中旧版
  /// `unlocked` Keychain 条目，则自动无感迁移至 `first_unlock_this_device`。
  static Future<String?> readSecure({
    required String key,
    FlutterSecureStorage? storage,
    FlutterSecureStorage? legacyStorage,
  }) async {
    final primary = storage ?? secureStorage;
    final current = await primary.read(key: key);
    if (current != null && current.isNotEmpty) {
      return current;
    }

    if (legacyStorage == null && !_isApplePlatform) {
      return current;
    }

    final legacy = legacyStorage ?? _legacyIosStorage;
    try {
      final legacyValue = await legacy.read(key: key);
      if (legacyValue == null || legacyValue.isEmpty) {
        return current;
      }
      // 迁移到新 accessibility：先删旧项，再写入新项，避免触发 -25299。
      try {
        await legacy.delete(key: key);
      } catch (_) {}
      try {
        await writeSecure(
          key: key,
          value: legacyValue,
          storage: primary,
          legacyStorage: legacy,
        );
      } catch (_) {}
      return legacyValue;
    } catch (_) {
      return current;
    }
  }

  /// 安全写入凭据：遇到 iOS Keychain `-25299`（旧版本不同 accessibility 同名条目冲突）时，
  /// 自动清理旧条目并重试写入。
  static Future<void> writeSecure({
    required String key,
    required String value,
    FlutterSecureStorage? storage,
    FlutterSecureStorage? legacyStorage,
  }) async {
    final primary = storage ?? secureStorage;
    try {
      await primary.write(key: key, value: value);
      return;
    } catch (e) {
      if (!isDuplicateKeychainError(e)) rethrow;
    }

    // 清理可能由旧版本或其他 accessibility 遗留的同名 Keychain 条目后重试一次。
    await _purgeConflictingKeychainItems(
      key: key,
      primary: primary,
      legacyStorage: legacyStorage,
    );
    await primary.write(key: key, value: value);
  }

  /// 安全删除凭据：同步清理当前存储与 iOS 旧版默认 accessibility 残留条目。
  static Future<void> deleteSecure({
    required String key,
    FlutterSecureStorage? storage,
    FlutterSecureStorage? legacyStorage,
  }) async {
    final primary = storage ?? secureStorage;
    await primary.delete(key: key);
    if (legacyStorage != null || _isApplePlatform) {
      try {
        await (legacyStorage ?? _legacyIosStorage).delete(key: key);
      } catch (_) {}
    }
  }

  static Future<void> _purgeConflictingKeychainItems({
    required String key,
    required FlutterSecureStorage primary,
    FlutterSecureStorage? legacyStorage,
  }) async {
    try {
      await primary.delete(key: key);
    } catch (_) {}

    if (legacyStorage != null) {
      try {
        await legacyStorage.delete(key: key);
      } catch (_) {}
      return;
    }

    if (!_isApplePlatform) return;

    for (final accessibility in KeychainAccessibility.values) {
      try {
        await primary.delete(
          key: key,
          iOptions: IOSOptions(accessibility: accessibility),
        );
      } catch (_) {}
    }
    try {
      await _legacyIosStorage.delete(key: key);
    } catch (_) {}
  }

  /// 仅允许 HTTPS 协议的受信任校园根域及其合法子域名接收 SSO 凭据。
  static bool isTrustedSdpeiOrigin(Uri? uri) {
    if (uri == null) return false;
    if (uri.scheme.toLowerCase() != 'https') return false;
    return CampusConfig.isTrustedHost(uri.host);
  }

  /// WebView 顶层导航协议白名单：禁止 `file://`、`content://`、`javascript:` 等高危协议。
  static bool isAllowedWebViewNavigation(
    Uri? uri, {
    bool allowDataUri = false,
  }) {
    if (uri == null) return false;
    final scheme = uri.scheme.toLowerCase();
    if (scheme == 'https') return true;
    if (scheme == 'about' && uri.toString().toLowerCase() == 'about:blank') {
      return true;
    }
    if (allowDataUri && scheme == 'data') return true;
    return false;
  }

  static final RegExp _sensitivePairRe = RegExp(
    r'(userToken|CTTICKET|APPCTTICKET|password|web_token|app_token|Authorization)=([^&\s;"'
    "'"
    r']+)',
    caseSensitive: false,
  );

  /// 对异常/诊断日志文本中的敏感令牌与密码参数做脱敏掩码。
  static String sanitizeLogText(String text) {
    if (text.isEmpty) return text;
    return text.replaceAllMapped(_sensitivePairRe, (match) {
      return '${match.group(1)}=***';
    });
  }
}
