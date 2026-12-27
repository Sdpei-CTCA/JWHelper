import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:JWHelper/core/constants/campus_config.dart';
import 'package:JWHelper/core/security/app_security.dart';
import 'package:JWHelper/features/attendance/presentation/attendance_account_form.dart';
import 'package:JWHelper/features/attendance/presentation/attendance_provider.dart';
import 'package:JWHelper/features/student_card/data/student_card_cache_store.dart';

/// 数字学生证页面（支持智慧山体免登录 + 本地离线缓存）。
///
/// 打开时优先秒开本地缓存，无网或弱网环境也能直接出示；
/// 在线刷新成功后会自动将自包含 HTML（含样式与内联图片）落盘更新。
class StudentCardScreen extends StatefulWidget {
  static String get studentCardUrl => CampusConfig.studentCardUrl;
  static String get _baseUrl => CampusConfig.studentCardBaseUrl;

  const StudentCardScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const StudentCardScreen()),
    );
  }

  /// 根据响应头、文件头魔数与 URL 扩展名判断图片 MIME 类型。
  @visibleForTesting
  static String detectImageMime(
    List<int> bytes, {
    String? contentType,
    String? url,
  }) {
    final normalizedCt = (contentType ?? '').split(';').first.trim().toLowerCase();
    if (normalizedCt.startsWith('image/')) {
      return normalizedCt;
    }

    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A) {
      return 'image/png';
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'image/jpeg';
    }
    if (bytes.length >= 6 &&
        bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x38 &&
        (bytes[4] == 0x37 || bytes[4] == 0x39) &&
        bytes[5] == 0x61) {
      return 'image/gif';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'image/webp';
    }
    if (bytes.isNotEmpty) {
      final headLen = bytes.length < 256 ? bytes.length : 256;
      final head = utf8.decode(bytes.sublist(0, headLen), allowMalformed: true)
          .trimLeft()
          .toLowerCase();
      if (head.startsWith('<svg') ||
          (head.startsWith('<?xml') && head.contains('<svg'))) {
        return 'image/svg+xml';
      }
    }

    final path = (url ?? '').split('?').first.split('#').first.toLowerCase();
    if (path.endsWith('.png')) return 'image/png';
    if (path.endsWith('.webp')) return 'image/webp';
    if (path.endsWith('.gif')) return 'image/gif';
    if (path.endsWith('.svg')) return 'image/svg+xml';
    return 'image/jpeg';
  }

  /// 将 HTML 中所有外链图片 URL（含 `&amp;` 转义形式）按最长优先顺序替换为 `data:` URI。
  @visibleForTesting
  static String replaceImageUrlsWithDataUris(
    String html,
    Map<String, String> urlToDataUri,
  ) {
    if (urlToDataUri.isEmpty) return html;
    final expanded = <String, String>{};
    urlToDataUri.forEach((url, dataUri) {
      if (url.isEmpty || dataUri.isEmpty) return;
      expanded[url] = dataUri;
      final escaped = url.replaceAll('&', '&amp;');
      if (escaped != url) {
        expanded[escaped] = dataUri;
      }
    });
    final keys = expanded.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    var result = html;
    for (final key in keys) {
      result = result.replaceAll(key, expanded[key]!);
    }
    return result;
  }

  @override
  State<StudentCardScreen> createState() => _StudentCardScreenState();
}

class _StudentCardScreenState extends State<StudentCardScreen> {
  final StudentCardCacheStore _cacheStore = StudentCardCacheStore();

  WebViewCookieManager? _cookieManager;
  WebViewController? _controller;
  bool _isSupportedPlatform = true;
  String _activeToken = '';
  String _activeCtTicket = '';
  String _activeAppCtTicket = '';
  String _cacheKeyUser = '';

  StudentCardSnapshot? _cachedSnapshot;
  bool _showingCached = false;
  bool _isPreparing = true;
  bool _isLoading = false;
  bool _isCapturing = false;
  bool _capturedThisLoad = false;
  bool _autoReloginAttempted = false;
  int _loadGeneration = 0;
  String? _statusBanner;
  bool _bannerIsError = false;

  @override
  void initState() {
    super.initState();
    _isSupportedPlatform = WebViewPlatform.instance != null;

    if (_isSupportedPlatform) {
      _cookieManager = WebViewCookieManager();
      _controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(const Color(0x00000000))
        ..setNavigationDelegate(
          NavigationDelegate(
            onPageStarted: (_) {
              if (!_showingCached && mounted) {
                setState(() => _isLoading = true);
              }
            },
            onPageFinished: (url) async {
              if (_showingCached) {
                if (mounted) setState(() => _isLoading = false);
                return;
              }
              await _injectSessionToWebView(url);
              if (mounted) setState(() => _isLoading = false);
              if (await _maybeRecoverFromLoginRedirect(url)) {
                return;
              }
              _scheduleSnapshotCapture(_loadGeneration);
            },
            onUrlChange: (change) {
              final nextUrl = change.url ?? '';
              if (!_showingCached && _isLoginUrl(nextUrl)) {
                unawaited(_maybeRecoverFromLoginRedirect(nextUrl));
              }
            },
            onWebResourceError: (error) {
              if (_showingCached || error.isForMainFrame == false) return;
              _fallbackToCacheOnError('网络连接不佳，已为你展示本地缓存的学生证');
            },
          ),
        );

      final platformController = _controller?.platform;
      if (platformController is AndroidWebViewController) {
        platformController
          ..setAllowFileAccess(false)
          ..setAllowContentAccess(false);
      }
    } else {
      _isPreparing = false;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _initialize();
    });
  }

  Future<void> _initialize() async {
    final provider = context.read<AttendanceProvider>();
    await provider.ensureLoaded();
    if (!mounted) return;

    _cacheKeyUser = provider.savedUsername;
    final cached = await _cacheStore.read(_cacheKeyUser);
    if (!mounted) return;

    setState(() {
      _cachedSnapshot = cached;
    });

    if (!_isSupportedPlatform) {
      setState(() => _isPreparing = false);
      return;
    }

    // 优先秒开本地缓存，弱网或断网时也能立刻展示学生证。
    if (cached != null) {
      await _displayCachedSnapshot(cached);
      return;
    }

    // 首次无缓存时直接拉取在线页面（如有账号自动免登录）。
    await _loadLivePage();
  }

  Future<void> _displayCachedSnapshot(
    StudentCardSnapshot snapshot, {
    String? banner,
    bool isError = false,
  }) async {
    _loadGeneration++;
    setState(() {
      _showingCached = true;
      _isPreparing = false;
      _isLoading = false;
      _statusBanner = banner;
      _bannerIsError = isError;
    });
    await _controller?.loadHtmlString(
      snapshot.html,
      baseUrl: StudentCardScreen._baseUrl,
    );
  }

  Future<void> _fallbackToCacheOnError(String message) async {
    final cached = _cachedSnapshot;
    if (cached == null || !mounted) return;
    await _displayCachedSnapshot(cached, banner: message, isError: false);
  }

  Future<void> _loadLivePage({bool forceRelogin = false}) async {
    if (!_isSupportedPlatform) return;

    final generation = ++_loadGeneration;
    _capturedThisLoad = false;
    _autoReloginAttempted = forceRelogin;

    if (mounted) {
      setState(() {
        _showingCached = false;
        _isPreparing = true;
        _isLoading = true;
        _statusBanner = null;
        _bannerIsError = false;
      });
    }

    try {
      final provider = context.read<AttendanceProvider>();
      await provider.ensureLoaded();
      _cacheKeyUser = provider.savedUsername;

      if (provider.hasSavedCredentials) {
        // 智慧山体 H5 依赖 APPCTTICKET 与 CTTICKET 两个票据；
        // 旧版本缓存若缺少任一票据，主动刷新一次统一认证以补齐。
        final missingPortalTicket =
            provider.appCtTicket.isEmpty || provider.ctTicket.isEmpty;
        if (forceRelogin || missingPortalTicket) {
          final err = await provider.refreshSession();
          if (err != null && mounted) {
            if (_cachedSnapshot != null) {
              await _displayCachedSnapshot(
                _cachedSnapshot!,
                banner: '在线刷新失败（$err），已展示本地缓存',
                isError: false,
              );
              return;
            }
            setState(() {
              _statusBanner = '免登录失败：$err，可在页面内手动登录';
              _bannerIsError = true;
            });
          }
        } else {
          await provider.ensureAuthorizedWithRecovery();
        }
      }

      if (!mounted || generation != _loadGeneration) return;

      _activeToken = provider.userToken;
      _activeCtTicket = provider.ctTicket;
      _activeAppCtTicket = provider.appCtTicket;
      final targetUri = Uri.parse(StudentCardScreen.studentCardUrl);

      await _setAuthCookies(
        uri: targetUri,
        userToken: _activeToken,
        ctTicket: _activeCtTicket,
        appCtTicket: _activeAppCtTicket,
      );

      final cookieParts = <String>[
        if (_activeAppCtTicket.isNotEmpty) 'APPCTTICKET=$_activeAppCtTicket',
        if (_activeCtTicket.isNotEmpty) 'CTTICKET=$_activeCtTicket',
        if (_activeToken.isNotEmpty) 'userToken=$_activeToken',
      ];
      final headers = <String, String>{
        if (cookieParts.isNotEmpty) 'Cookie': cookieParts.join('; '),
        if (_activeToken.isNotEmpty) 'Authorization': 'Bearer $_activeToken',
        if (_activeToken.isNotEmpty) 'X-User-Token': _activeToken,
      };

      await _controller?.loadRequest(targetUri, headers: headers);
      if (mounted && generation == _loadGeneration) {
        setState(() => _isPreparing = false);
      }
    } catch (e) {
      if (!mounted || generation != _loadGeneration) return;
      if (_cachedSnapshot != null) {
        await _displayCachedSnapshot(
          _cachedSnapshot!,
          banner: '无法连接校园网，已展示本地缓存的学生证',
          isError: false,
        );
      } else {
        setState(() {
          _isPreparing = false;
          _isLoading = false;
          _statusBanner = '加载失败：$e';
          _bannerIsError = true;
        });
      }
    }
  }

  bool _isLoginUrl(String url) {
    final lower = url.toLowerCase();
    return lower.contains('/pages/user/login') ||
        lower.contains('caslogin') ||
        CampusConfig.containsSsoHost(lower);
  }

  /// 若缓存的票据已在服务端过期导致 H5 跳转到登录页，自动静默重新登录一次并重进学生证。
  Future<bool> _maybeRecoverFromLoginRedirect(String url) async {
    if (_autoReloginAttempted || !_isLoginUrl(url) || !mounted) {
      return false;
    }
    final provider = context.read<AttendanceProvider>();
    if (!provider.hasSavedCredentials) return false;
    _autoReloginAttempted = true;
    await _loadLivePage(forceRelogin: true);
    return true;
  }

  /// 在 Vue H5 渲染完成后尝试抓取自包含离线快照（多阶段温和重试，避免过早抓到白屏）。
  void _scheduleSnapshotCapture(int generation) {
    const delays = [
      Duration(milliseconds: 1200),
      Duration(milliseconds: 2600),
      Duration(milliseconds: 4800),
    ];
    for (final delay in delays) {
      Future<void>.delayed(delay, () {
        if (!mounted ||
            _showingCached ||
            _capturedThisLoad ||
            generation != _loadGeneration) {
          return;
        }
        _captureAndCacheSnapshot(generation);
      });
    }
  }

  Future<void> _captureAndCacheSnapshot(int generation) async {
    if (_isCapturing ||
        _capturedThisLoad ||
        _showingCached ||
        _controller == null) {
      return;
    }
    _isCapturing = true;
    try {
      final currentHref = _unwrapJsStringResult(
        await _controller!.runJavaScriptReturningResult('window.location.href'),
      );
      if (currentHref != null && _isLoginUrl(currentHref)) {
        _isCapturing = false;
        await _maybeRecoverFromLoginRedirect(currentHref);
        return;
      }

      final rawResult = await _controller!.runJavaScriptReturningResult(_captureJs);
      if (!mounted || _showingCached || generation != _loadGeneration) return;

      final jsonStr = _unwrapJsStringResult(rawResult);
      if (jsonStr == null || jsonStr.isEmpty) return;

      final decoded = jsonDecode(jsonStr);
      if (decoded is! Map<String, dynamic>) return;

      final text = (decoded['text'] as String?) ?? '';
      final html = (decoded['html'] as String?) ?? '';
      final imageCount = (decoded['imgCount'] as num?)?.toInt() ?? 0;

      if (!StudentCardCacheStore.isLikelyValidCardContent(
        text: text,
        html: html,
        imageCount: imageCount,
      )) {
        return;
      }

      final imageRefs = <({String raw, String resolved})>[];
      final rawImageUrls = decoded['imageUrls'];
      if (rawImageUrls is List) {
        for (final entry in rawImageUrls) {
          if (entry is Map) {
            final raw = (entry['raw'] as String?)?.trim() ?? '';
            final resolved = (entry['resolved'] as String?)?.trim() ?? '';
            if (resolved.isNotEmpty) {
              imageRefs.add((raw: raw, resolved: resolved));
            }
          }
        }
      }

      final inlinedHtml = await _inlineExternalImages(html, imageRefs);
      if (!mounted || _showingCached || generation != _loadGeneration) return;

      final snapshot = StudentCardSnapshot(
        savedAt: DateTime.now(),
        html: inlinedHtml,
        plainText: text,
        sourceUrl: StudentCardScreen.studentCardUrl,
      );
      final saved = await _cacheStore.save(_cacheKeyUser, snapshot);
      if (saved && mounted && generation == _loadGeneration) {
        _capturedThisLoad = true;
        setState(() {
          _cachedSnapshot = snapshot;
          _statusBanner = '已更新本地缓存，离线也可直接展示';
          _bannerIsError = false;
        });
      }
    } catch (e) {
      debugPrint('Capture student card snapshot failed: $e');
    } finally {
      _isCapturing = false;
    }
  }

  /// 由原生 Dart `Dio` 绕过 WebView CORS 限制下载学生证外链图片（含 CSS background-image 证件照）并内联为 data URI。
  Future<String> _inlineExternalImages(
    String html,
    List<({String raw, String resolved})> refs,
  ) async {
    if (refs.isEmpty) return html;

    final groupedByResolved = <String, Set<String>>{};
    for (final ref in refs) {
      final resolved = ref.resolved;
      final uri = Uri.tryParse(resolved);
      if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
        continue;
      }
      if (!groupedByResolved.containsKey(resolved) &&
          groupedByResolved.length >= 16) {
        continue;
      }
      final aliases = groupedByResolved.putIfAbsent(resolved, () => <String>{});
      aliases.add(resolved);
      if (ref.raw.isNotEmpty) aliases.add(ref.raw);
      try {
        final decoded = Uri.decodeFull(resolved);
        if (decoded != resolved) aliases.add(decoded);
      } catch (_) {}
    }
    if (groupedByResolved.isEmpty) return html;

    final cookieParts = <String>[
      if (_activeAppCtTicket.isNotEmpty) 'APPCTTICKET=$_activeAppCtTicket',
      if (_activeCtTicket.isNotEmpty) 'CTTICKET=$_activeCtTicket',
      if (_activeToken.isNotEmpty) 'userToken=$_activeToken',
    ];
    final trustedHeaders = <String, dynamic>{
      'Referer': StudentCardScreen._baseUrl,
      if (cookieParts.isNotEmpty) 'Cookie': cookieParts.join('; '),
      if (_activeToken.isNotEmpty) 'Authorization': 'Bearer $_activeToken',
      if (_activeToken.isNotEmpty) 'X-User-Token': _activeToken,
    };

    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 6),
        receiveTimeout: const Duration(seconds: 8),
        responseType: ResponseType.bytes,
        followRedirects: true,
        validateStatus: (status) => status != null && status >= 200 && status < 300,
      ),
    );

    const maxImageBytes = 1024 * 1024; // 单张内联图片上限 1 MB
    const maxTotalInlineBytes = 3 * 1024 * 1024; // 单份快照全部内联图片总上限 3 MB
    var totalInlineBytes = 0;
    final urlToDataUri = <String, String>{};
    try {
      await Future.wait(
        groupedByResolved.entries.map((entry) async {
          final url = entry.key;
          try {
            // 仅向受信任的 HTTPS 校园域名附带 SSO 凭据请求头
            final reqHeaders = AppSecurity.isTrustedSdpeiOrigin(Uri.tryParse(url))
                ? trustedHeaders
                : <String, dynamic>{'Referer': StudentCardScreen._baseUrl};
            final response = await dio.get<List<int>>(
              url,
              options: Options(headers: reqHeaders),
            );
            final bytes = response.data;
            if (bytes == null || bytes.isEmpty || bytes.length > maxImageBytes) {
              return;
            }
            if (totalInlineBytes + bytes.length > maxTotalInlineBytes) {
              return;
            }
            totalInlineBytes += bytes.length;
            final headLen = bytes.length < 64 ? bytes.length : 64;
            final head = utf8
                .decode(bytes.sublist(0, headLen), allowMalformed: true)
                .trimLeft()
                .toLowerCase();
            if (head.startsWith('<!doctype') ||
                head.startsWith('<html') ||
                head.startsWith('{')) {
              return;
            }
            final mime = StudentCardScreen.detectImageMime(
              bytes,
              contentType: response.headers.value(Headers.contentTypeHeader),
              url: url,
            );
            final dataUri = 'data:$mime;base64,${base64Encode(bytes)}';
            for (final alias in entry.value) {
              urlToDataUri[alias] = dataUri;
            }
          } catch (e) {
            debugPrint('Inline student card image failed ($url): $e');
          }
        }),
      );
    } finally {
      dio.close();
    }

    return StudentCardScreen.replaceImageUrlsWithDataUris(html, urlToDataUri);
  }

  String? _unwrapJsStringResult(Object result) {
    if (result is! String) return null;
    final trimmed = result.trim();
    if (trimmed.isEmpty || trimmed == 'null' || trimmed == 'undefined') {
      return null;
    }
    // Android WebView wraps string results in JSON quotes; iOS may return raw string.
    if (trimmed.startsWith('"') && trimmed.endsWith('"')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is String) return decoded;
      } catch (_) {}
    }
    return trimmed;
  }

  Future<void> _setAuthCookies({
    required Uri uri,
    required String userToken,
    required String ctTicket,
    required String appCtTicket,
  }) async {
    final domains = <String>{
      uri.host,
      ...CampusConfig.ssoCookieDomains,
    };

    for (final domain in domains) {
      if (appCtTicket.isNotEmpty) {
        await _cookieManager?.setCookie(
          WebViewCookie(
            name: 'APPCTTICKET',
            value: appCtTicket,
            domain: domain,
            path: '/',
          ),
        );
      }
      if (ctTicket.isNotEmpty) {
        await _cookieManager?.setCookie(
          WebViewCookie(
            name: 'CTTICKET',
            value: ctTicket,
            domain: domain,
            path: '/',
          ),
        );
      }
      if (userToken.isNotEmpty) {
        await _cookieManager?.setCookie(
          WebViewCookie(
            name: 'userToken',
            value: userToken,
            domain: domain,
            path: '/',
          ),
        );
      }
    }
  }

  String _escapeJs(String value) => value
      .replaceAll('\\', '\\\\')
      .replaceAll("'", "\\'")
      .replaceAll('\n', '')
      .replaceAll('\r', '');

  Future<void> _injectSessionToWebView(String url) async {
    if (!AppSecurity.isTrustedSdpeiOrigin(Uri.tryParse(url))) return;
    final statements = <String>[];
    final cookieRoot = _escapeJs(CampusConfig.trustedDomain);
    if (_activeAppCtTicket.isNotEmpty) {
      final v = _escapeJs(_activeAppCtTicket);
      statements.add(
        "document.cookie='APPCTTICKET=$v;domain=$cookieRoot;path=/';"
        "document.cookie='APPCTTICKET=$v;path=/';",
      );
    }
    if (_activeCtTicket.isNotEmpty) {
      final v = _escapeJs(_activeCtTicket);
      statements.add(
        "document.cookie='CTTICKET=$v;domain=$cookieRoot;path=/';"
        "document.cookie='CTTICKET=$v;path=/';",
      );
    }
    if (_activeToken.isNotEmpty) {
      final v = _escapeJs(_activeToken);
      statements.add(
        "window.localStorage.setItem('userToken','$v');"
        "window.sessionStorage.setItem('userToken','$v');",
      );
    }
    if (_cacheKeyUser.isNotEmpty) {
      final u = _escapeJs(_cacheKeyUser);
      statements.add(
        "window.localStorage.setItem('userid', JSON.stringify({type:'string',data:'$u'}));",
      );
    }
    if (_activeAppCtTicket.isNotEmpty || _activeCtTicket.isNotEmpty) {
      statements.add(
        "window.localStorage.setItem('isLogin', JSON.stringify({type:'boolean',data:true}));",
      );
    }
    if (statements.isEmpty) return;
    try {
      await _controller?.runJavaScript(statements.join());
    } catch (_) {}
  }

  Future<void> _editAccount() async {
    final saved = await AttendanceAccountDialog.show(context);
    if (!saved || !mounted) return;
    await _loadLivePage(forceRelogin: true);
  }

  Future<void> _clearCacheAndReload() async {
    await _cacheStore.clear(_cacheKeyUser);
    if (!mounted) return;
    setState(() {
      _cachedSnapshot = null;
      _showingCached = false;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已清除学生证本地缓存，正在重新加载')),
    );
    await _loadLivePage();
  }

  Future<void> _openInBrowser() async {
    final provider = context.read<AttendanceProvider>();
    if (provider.hasSavedCredentials) {
      await provider.ensureAuthorizedWithRecovery();
    }
    if (!mounted) return;

    final uri = Uri.parse(StudentCardScreen.studentCardUrl);
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('无法打开浏览器')),
      );
    }
  }

  String _formatSavedAt(DateTime time) {
    final m = time.month.toString().padLeft(2, '0');
    final d = time.day.toString().padLeft(2, '0');
    final h = time.hour.toString().padLeft(2, '0');
    final min = time.minute.toString().padLeft(2, '0');
    return '$m-$d $h:$min';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasCredentials = context.select<AttendanceProvider, bool>(
      (p) => p.hasSavedCredentials,
    );

    return Scaffold(
      appBar: AppBar(
        leading: const TooltipVisibility(
          visible: false,
          child: BackButton(),
        ),
        title: const Text('数字学生证'),
        actions: [
          if (_isSupportedPlatform)
            IconButton(
              icon: const Icon(Icons.refresh, size: 20),
              tooltip: '在线刷新并更新缓存',
              onPressed: () => _loadLivePage(),
            ),
          if (_isSupportedPlatform)
            IconButton(
              icon: const Icon(Icons.lock_reset, size: 20),
              tooltip: '重新免登录',
              onPressed: () => _loadLivePage(forceRelogin: true),
            ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, size: 20),
            onSelected: (value) {
              switch (value) {
                case 'account':
                  _editAccount();
                case 'clear_cache':
                  _clearCacheAndReload();
                case 'browser':
                  _openInBrowser();
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'account',
                child: Row(
                  children: [
                    Icon(Icons.manage_accounts_outlined, size: 18),
                    SizedBox(width: 8),
                    Text('智慧山体账号设置'),
                  ],
                ),
              ),
              if (_cachedSnapshot != null)
                const PopupMenuItem(
                  value: 'clear_cache',
                  child: Row(
                    children: [
                      Icon(Icons.delete_outline, size: 18),
                      SizedBox(width: 8),
                      Text('清除缓存并重拉'),
                    ],
                  ),
                ),
              const PopupMenuItem(
                value: 'browser',
                child: Row(
                  children: [
                    Icon(Icons.open_in_browser, size: 18),
                    SizedBox(width: 8),
                    Text('用浏览器打开'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          if (!hasCredentials && _cachedSnapshot == null)
            Material(
              color: theme.colorScheme.secondaryContainer.withValues(alpha: 0.7),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
                child: Row(
                  children: [
                    Icon(
                      Icons.badge_outlined,
                      size: 18,
                      color: theme.colorScheme.onSecondaryContainer,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '绑定智慧山体账号后可自动免登录并离线缓存',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _editAccount,
                      child: const Text('去绑定'),
                    ),
                  ],
                ),
              ),
            ),
          if (_showingCached && _cachedSnapshot != null)
            Material(
              color: theme.colorScheme.tertiaryContainer.withValues(alpha: 0.72),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
                child: Row(
                  children: [
                    Icon(
                      Icons.offline_pin_outlined,
                      size: 16,
                      color: theme.colorScheme.onTertiaryContainer,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _statusBanner ??
                            '离线快照 · 仅供无网应急参考 · 缓存于 ${_formatSavedAt(_cachedSnapshot!.savedAt)}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onTertiaryContainer,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(0, 30),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () => _loadLivePage(),
                      child: const Text('在线刷新'),
                    ),
                  ],
                ),
              ),
            )
          else if (_statusBanner != null)
            Material(
              color: (_bannerIsError
                      ? theme.colorScheme.errorContainer
                      : theme.colorScheme.tertiaryContainer)
                  .withValues(alpha: 0.65),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                child: Row(
                  children: [
                    Icon(
                      _bannerIsError
                          ? Icons.info_outline
                          : Icons.check_circle_outline,
                      size: 16,
                      color: _bannerIsError
                          ? theme.colorScheme.onErrorContainer
                          : theme.colorScheme.onTertiaryContainer,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _statusBanner!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: _bannerIsError
                              ? theme.colorScheme.onErrorContainer
                              : theme.colorScheme.onTertiaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Expanded(
            child: _isSupportedPlatform
                ? Stack(
                    children: [
                      WebViewWidget(controller: _controller!),
                      if (_showingCached && _cachedSnapshot != null)
                        Positioned(
                          right: 12,
                          bottom: 12,
                          child: IgnorePointer(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.surface
                                    .withValues(alpha: 0.78),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: theme.colorScheme.outlineVariant
                                      .withValues(alpha: 0.7),
                                ),
                              ),
                              child: Text(
                                '离线快照 · ${_formatSavedAt(_cachedSnapshot!.savedAt)}',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (_isPreparing || _isLoading)
                        const Center(child: CircularProgressIndicator()),
                    ],
                  )
                : _buildUnsupportedPlatformView(theme),
          ),
        ],
      ),
    );
  }

  Widget _buildUnsupportedPlatformView(ThemeData theme) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.badge_outlined,
              size: 44,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 12),
            const Text(
              '当前平台不支持应用内网页视图',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              '可使用系统浏览器打开数字学生证页面。',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _openInBrowser,
              icon: const Icon(Icons.open_in_browser, size: 18),
              label: const Text('用浏览器打开'),
            ),
          ],
        ),
      ),
    );
  }

  /// 抓取当前渲染好的 DOM，将同源样式与图片内联为自包含 HTML，剥离脚本以便离线秒开。
  static const String _captureJs = r'''
(function() {
  try {
    var href = (window.location && window.location.href) ? window.location.href : '';
    if (href.indexOf('/pages/user/login') !== -1 || href.indexOf('student-card') === -1) {
      return '';
    }
    if (document.querySelector('input[type="password"]')) {
      return '';
    }
    var body = document.body;
    if (!body) return '';
    var text = (body.innerText || '').trim();
    if (!text || text.indexOf('欢迎登录') !== -1 || text.indexOf('用户协议及隐私政策') !== -1) {
      return '';
    }
    var nameEl = document.querySelector('.info-name');
    if (nameEl) {
      var nameText = (nameEl.innerText || '').replace(/学生|教职工|\s+/g, '');
      if (!nameText) return '';
    }
    var cssParts = [];
    try {
      for (var i = 0; i < document.styleSheets.length; i++) {
        var sheet = document.styleSheets[i];
        try {
          var rules = sheet.cssRules;
          if (!rules) continue;
          for (var j = 0; j < rules.length; j++) {
            cssParts.push(rules[j].cssText);
          }
        } catch (e) {}
      }
    } catch (e) {}

    var clone = document.documentElement.cloneNode(true);
    var scripts = clone.querySelectorAll('script, link[rel="modulepreload"]');
    for (var s = 0; s < scripts.length; s++) {
      scripts[s].remove();
    }

    var imageUrls = [];
    var seenResolved = {};
    function addImageUrl(rawUrl) {
      if (!rawUrl || imageUrls.length >= 24) return;
      var cleaned = String(rawUrl).trim().replace(/^['"]|['"]$/g, '');
      if (!cleaned) return;
      var lower = cleaned.toLowerCase();
      if (lower.indexOf('data:') === 0 ||
          lower.indexOf('blob:') === 0 ||
          lower.indexOf('javascript:') === 0 ||
          lower.indexOf('about:') === 0) {
        return;
      }
      var resolved = cleaned;
      try {
        resolved = new URL(cleaned, window.location.href).href;
      } catch (e) {}
      if (resolved.indexOf('http://') !== 0 && resolved.indexOf('https://') !== 0) {
        return;
      }
      var key = cleaned + '||' + resolved;
      if (seenResolved[key]) return;
      seenResolved[key] = true;
      imageUrls.push({ raw: cleaned, resolved: resolved });
    }

    function extractCssUrls(cssText) {
      var urls = [];
      if (!cssText || cssText === 'none') return urls;
      var re = /url\(\s*(?:"([^"]*)"|'([^']*)'|([^)\s"']+))\s*\)/gi;
      var m;
      while ((m = re.exec(cssText)) !== null) {
        var u = m[1] || m[2] || m[3] || '';
        if (u) urls.push(u);
      }
      return urls;
    }

    var liveImgs = document.querySelectorAll('img');
    var cloneImgs = clone.querySelectorAll('img');
    var imgCount = 0;
    for (var k = 0; k < liveImgs.length && k < cloneImgs.length; k++) {
      var img = liveImgs[k];
      var attrSrc = img.getAttribute('src') || '';
      var curSrc = img.currentSrc || img.src || '';
      if (curSrc.indexOf('data:') === 0) {
        imgCount++;
        cloneImgs[k].setAttribute('src', curSrc);
        continue;
      }
      var inlined = false;
      if (img.complete && img.naturalWidth > 0) {
        imgCount++;
        try {
          var maxSide = 720;
          var w = img.naturalWidth;
          var h = img.naturalHeight;
          if (w > maxSide || h > maxSide) {
            var scale = maxSide / Math.max(w, h);
            w = Math.round(w * scale);
            h = Math.round(h * scale);
          }
          var canvas = document.createElement('canvas');
          canvas.width = w;
          canvas.height = h;
          var ctx = canvas.getContext('2d');
          ctx.drawImage(img, 0, 0, w, h);
          var dataUrl = canvas.toDataURL('image/png');
          if (dataUrl && dataUrl.length > 32) {
            cloneImgs[k].setAttribute('src', dataUrl);
            inlined = true;
          }
        } catch (e) {}
      }
      if (!inlined) {
        if (attrSrc) addImageUrl(attrSrc);
        if (curSrc) {
          addImageUrl(curSrc);
          if (curSrc.indexOf('http://') === 0 || curSrc.indexOf('https://') === 0) {
            cloneImgs[k].setAttribute('src', curSrc);
          }
        }
      }
    }

    // uni-app <uni-image> 会将真实证件照渲染在内部 <div> 的 CSS background-image 上
    var liveAll = document.querySelectorAll('*');
    var cloneAll = clone.querySelectorAll('*');
    var totalEls = Math.min(liveAll.length, cloneAll.length);
    for (var idx = 0; idx < totalEls; idx++) {
      var el = liveAll[idx];
      var inlineBg = (el.style && el.style.backgroundImage) ? el.style.backgroundImage : '';
      var computedBg = '';
      try {
        computedBg = window.getComputedStyle(el).backgroundImage || '';
      } catch (e) {}
      var bgSource = (inlineBg && inlineBg.indexOf('url(') !== -1) ? inlineBg : computedBg;
      if (!bgSource || bgSource.indexOf('url(') === -1) continue;
      var bgUrls = extractCssUrls(bgSource);
      var hasExternal = false;
      for (var b = 0; b < bgUrls.length; b++) {
        var bgUrl = bgUrls[b];
        if (String(bgUrl).trim().toLowerCase().indexOf('data:') !== 0) {
          addImageUrl(bgUrl);
          hasExternal = true;
        }
      }
      if (hasExternal) {
        imgCount++;
        if ((!inlineBg || inlineBg.indexOf('url(') === -1) && computedBg) {
          cloneAll[idx].style.backgroundImage = computedBg;
        }
      }
    }

    var allCss = cssParts.join('\n');
    var cssUrls = extractCssUrls(allCss);
    for (var c = 0; c < cssUrls.length; c++) {
      var cu = cssUrls[c];
      var cl = String(cu).toLowerCase();
      if (/\.(png|jpe?g|webp|gif|svg)(\?|#|$)/.test(cl) ||
          cl.indexOf('cloudtopapi') !== -1 ||
          cl.indexOf('pubfilestor') !== -1) {
        addImageUrl(cu);
      }
    }

    var head = clone.querySelector('head');
    if (head && cssParts.length > 0) {
      var styleEl = document.createElement('style');
      styleEl.textContent = allCss;
      head.appendChild(styleEl);
    }

    return JSON.stringify({
      text: text,
      imgCount: imgCount,
      imageUrls: imageUrls,
      html: '<!DOCTYPE html>' + clone.outerHTML
    });
  } catch (e) {
    return '';
  }
})();
''';
}
