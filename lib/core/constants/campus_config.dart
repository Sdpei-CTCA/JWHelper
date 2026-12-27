import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 校园系统接口与业务参数配置中心。
///
/// 配置加载优先级：
/// 1. 编译期 `--dart-define-from-file=campus_config.json`（CI Release 与命令行构建）；
/// 2. 本地未入库的 `assets/config/campus_config.json`（直接运行 `flutter run` 或 IDE 一键启动时自动兜底）；
/// 3. 占位默认值 `campus.example.edu.cn`（供开源仓库与单元测试无依赖运行）。
class CampusConfig {
  const CampusConfig._();

  static const String _placeholderDomain = 'campus.example.edu.cn';
  static const String localAssetPath = 'assets/config/campus_config.json';

  static const String _envTrustedDomain =
      String.fromEnvironment('TRUSTED_CAMPUS_DOMAIN');
  static const String _envJwBaseUrl = String.fromEnvironment('JW_BASE_URL');
  static const String _envSsoBaseUrl = String.fromEnvironment('SSO_BASE_URL');
  static const String _envJxzlbzBaseUrl =
      String.fromEnvironment('JXZLBZ_BASE_URL');
  static const String _envQdxtWebUrl = String.fromEnvironment('QDXT_WEB_URL');
  static const String _envStaticH5BaseUrl =
      String.fromEnvironment('STATIC_H5_BASE_URL');
  static const String _envCloudtopApiHost =
      String.fromEnvironment('CLOUDTOP_API_HOST');
  static const String _envPubinfoBaseUrl =
      String.fromEnvironment('PUBINFO_BASE_URL');
  static const String _envPubfilestorBaseUrl =
      String.fromEnvironment('PUBFILESTOR_BASE_URL');
  static const String _envCplusEndpointUrl =
      String.fromEnvironment('CPLUS_ENDPOINT_URL');
  static const String _envOpacBaseUrl = String.fromEnvironment('OPAC_BASE_URL');
  static const String _envTsgPortalUrl =
      String.fromEnvironment('TSG_PORTAL_URL');
  static const String _envSsoClientId = String.fromEnvironment('SSO_CLIENT_ID');
  static const String _envSsoAppName = String.fromEnvironment('SSO_APPNAME');
  static const String _envSsoSource = String.fromEnvironment('SSO_SOURCE');
  static const String _envSsoDeviceId = String.fromEnvironment('SSO_DEVICE_ID');
  static const String _envCplusSource = String.fromEnvironment('CPLUS_SOURCE');
  static const String _envDataesbGlc = String.fromEnvironment('DATAESB_GLC');
  static const String _envBookcoversClient =
      String.fromEnvironment('BOOKCOVERS_CLIENT');

  static Map<String, String> _runtimeOverrides = const {};
  static bool _initialized = false;

  static bool get _hasCompileTimeConfig =>
      _envTrustedDomain.isNotEmpty && _envSsoClientId.isNotEmpty;

  /// 在未通过 `--dart-define-from-file` 注入编译期参数时，自动尝试读取本地
  /// `assets/config/campus_config.json`（已 `.gitignore`，不进入开源仓库）。
  static Future<void> init({AssetBundle? bundle}) async {
    if (_initialized) return;
    _initialized = true;
    if (_hasCompileTimeConfig) return;
    if (bundle == null &&
        !kIsWeb &&
        Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }
    try {
      final raw = await (bundle ?? rootBundle).loadString(localAssetPath);
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final parsed = <String, String>{};
        decoded.forEach((key, value) {
          final k = key.toString().trim();
          final v = value?.toString().trim() ?? '';
          if (k.isNotEmpty && v.isNotEmpty) {
            parsed[k] = v;
          }
        });
        _runtimeOverrides = parsed;
      }
    } catch (_) {
      // 未提供本地配置文件时静默使用占位默认值。
    }
  }

  /// 仅用于单元测试重置运行时配置。
  @visibleForTesting
  static void resetForTest([Map<String, String> overrides = const {}]) {
    _runtimeOverrides = overrides;
    _initialized = overrides.isNotEmpty;
  }

  static String _resolve(String envValue, String key, String fallback) {
    if (envValue.isNotEmpty) return envValue;
    final fromAsset = _runtimeOverrides[key];
    if (fromAsset != null && fromAsset.isNotEmpty) return fromAsset;
    return fallback;
  }

  /// 受信任校园根域名（仅该域名及其合法 HTTPS 子域允许携带 SSO 凭据）。
  static String get trustedDomain => _resolve(
        _envTrustedDomain,
        'TRUSTED_CAMPUS_DOMAIN',
        _placeholderDomain,
      );

  static String get jwBaseUrl => _resolve(
        _envJwBaseUrl,
        'JW_BASE_URL',
        'https://jw.$_placeholderDomain',
      );

  static String get ssoBaseUrl => _resolve(
        _envSsoBaseUrl,
        'SSO_BASE_URL',
        'https://sso.$_placeholderDomain',
      );

  static String get jxzlbzBaseUrl => _resolve(
        _envJxzlbzBaseUrl,
        'JXZLBZ_BASE_URL',
        'https://jxzlbz.$_placeholderDomain',
      );

  static String get qdxtWebUrl => _resolve(
        _envQdxtWebUrl,
        'QDXT_WEB_URL',
        'https://qdxt.$_placeholderDomain/pages/sso',
      );

  static String get staticH5BaseUrl => _resolve(
        _envStaticH5BaseUrl,
        'STATIC_H5_BASE_URL',
        'https://static.$_placeholderDomain',
      );

  static String get cloudtopApiHost => _resolve(
        _envCloudtopApiHost,
        'CLOUDTOP_API_HOST',
        'cloudtopapi.$_placeholderDomain',
      );

  static String get pubinfoBaseUrl => _resolve(
        _envPubinfoBaseUrl,
        'PUBINFO_BASE_URL',
        'https://pubinfo.$_placeholderDomain',
      );

  static String get pubfilestorBaseUrl => _resolve(
        _envPubfilestorBaseUrl,
        'PUBFILESTOR_BASE_URL',
        'https://pubfilestor.$_placeholderDomain',
      );

  static String get cplusEndpointUrl => _resolve(
        _envCplusEndpointUrl,
        'CPLUS_ENDPOINT_URL',
        'https://cplus.$_placeholderDomain/index.php',
      );

  static String get opacBaseUrl => _resolve(
        _envOpacBaseUrl,
        'OPAC_BASE_URL',
        'https://lib.$_placeholderDomain:8088',
      );

  static String get tsgPortalUrl => _resolve(
        _envTsgPortalUrl,
        'TSG_PORTAL_URL',
        'https://tsg.$_placeholderDomain',
      );

  /// 统一认证 OAuth2 客户端 ID。
  static String get ssoClientId =>
      _resolve(_envSsoClientId, 'SSO_CLIENT_ID', '');

  /// 智慧校园客户端应用名参数。
  static String get ssoAppName => _resolve(_envSsoAppName, 'SSO_APPNAME', '');

  /// 统一认证登录来源编号。
  static String get ssoSource => _resolve(_envSsoSource, 'SSO_SOURCE', '');

  /// 统一认证客户端设备标识。
  static String get ssoDeviceId =>
      _resolve(_envSsoDeviceId, 'SSO_DEVICE_ID', '');

  /// 智慧校园图书馆聚合接口来源编号。
  static String get cplusSource =>
      _resolve(_envCplusSource, 'CPLUS_SOURCE', '');

  /// 图创 OPAC 封面元数据馆藏代码（`glc`），未配置时跳过图创源。
  static String get dataesbGlc => _resolve(_envDataesbGlc, 'DATAESB_GLC', '');

  /// 可选的 bookcovers.cn 客户端标识；默认留空以跳过该源，不硬编码第三方馆标识。
  static String get bookcoversClient =>
      _resolve(_envBookcoversClient, 'BOOKCOVERS_CLIENT', '');

  /// 当前运行环境是否已加载真实的校园接口配置。
  static bool get isConfigured =>
      trustedDomain.isNotEmpty &&
      trustedDomain != _placeholderDomain &&
      ssoClientId.isNotEmpty;

  static String get ssoHost =>
      Uri.tryParse(ssoBaseUrl)?.host.toLowerCase() ?? '';

  static String get jxzlbzHost =>
      Uri.tryParse(jxzlbzBaseUrl)?.host.toLowerCase() ?? '';

  static String get staticHost =>
      Uri.tryParse(staticH5BaseUrl)?.host.toLowerCase() ?? '';

  static String get pubfilestorHost =>
      Uri.tryParse(pubfilestorBaseUrl)?.host.toLowerCase() ?? '';

  static String get ssoAuthorizeUrl =>
      '$ssoBaseUrl/oauth2/authorize?response_type=redirect&state=1'
      '&client_id=$ssoClientId'
      '&redirect_uri=$jxzlbzBaseUrl/api/manage/cas/toUrl?type=mobile';

  static String get ssoApiBase => '$ssoBaseUrl/ssoApi';

  static String get studentCardBaseUrl => '$staticH5BaseUrl/h5/';

  static String get studentCardUrl =>
      '$studentCardBaseUrl#/pages/application/urgent-report/student-card';

  /// 判断主机名是否属于当前配置的受信任校园根域或其子域。
  static bool isTrustedHost(String host) {
    final normalizedHost = host.trim().toLowerCase();
    final root = trustedDomain.trim().toLowerCase();
    if (normalizedHost.isEmpty || root.isEmpty) return false;
    return normalizedHost == root || normalizedHost.endsWith('.$root');
  }

  /// 判断重定向或页面文本中是否包含当前配置的 SSO 登录主机名。
  static bool containsSsoHost(String text) {
    final host = ssoHost;
    if (host.isEmpty || text.isEmpty) return false;
    return text.toLowerCase().contains(host);
  }

  /// 需要同步注入 SSO Cookie 的校内主机列表。
  static List<String> get ssoCookieDomains {
    final domains = <String>{};
    for (final host in [
      trustedDomain,
      staticHost,
      ssoHost,
      jxzlbzHost,
      cloudtopApiHost,
      pubfilestorHost,
    ]) {
      final cleaned = host.trim().toLowerCase();
      if (cleaned.isNotEmpty) domains.add(cleaned);
    }
    return domains.toList(growable: false);
  }
}
