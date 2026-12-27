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
