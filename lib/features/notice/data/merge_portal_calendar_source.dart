import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:JWHelper/core/constants/campus_config.dart';
import 'package:JWHelper/core/constants/config.dart';
import 'package:JWHelper/features/notice/data/notice_parser.dart';
import 'package:JWHelper/features/notice/data/notice_source.dart';
import 'package:JWHelper/features/notice/data/school_calendar_parser.dart';
import 'package:JWHelper/features/notice/data/school_calendar_source.dart';
import 'package:JWHelper/features/notice/domain/school_calendar_item.dart';

/// 学校融合门户（`pubfilestor.sdpei.edu.cn/MergePortal`）的校历数据源。
///
/// 会话流程与 [PubinfoNoticeSource] 类似：
/// 1. 携带统一认证 `CTTICKET` / `APPCTTICKET`（以及固定的 `md5=1`）先访问
///    `GET /MergePortal/html/query.html`，换取并跟踪网关下发的 `gsession`；
/// 2. 携带会话 Cookie 发起 `POST /MergePortal/query/getSchoolCalendarList` 取列表 JSON；
/// 3. 图片支持外链 URL（如 `cloudtopapi.sdpei.edu.cn` / `static.sdpei.edu.cn`）与
///    HTML 中内联的 `data:image/...;base64,...` Data URI。
class MergePortalCalendarSource implements SchoolCalendarSource {
  MergePortalCalendarSource({Dio? dio}) : _dio = dio ?? _buildDio();

  static String get origin => SchoolCalendarParser.origin;
  static String get queryPageUrl =>
      '$origin${SchoolCalendarParser.queryPagePath}';
  static Uri get _originUri => Uri.parse(origin);

  final Dio _dio;
  final Map<String, String> _cookies = {'md5': '1'};

  bool _sessionReady = false;
  Future<void>? _sessionFuture;

  /// 最近一次请求的诊断信息，失败时供界面展示。
  String lastDiagnostics = '';

  /// 失败时的响应摘要（可一键复制反馈）。
  String lastStructureSummary = '';

  static Dio _buildDio() {
    return Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 30),
      sendTimeout: const Duration(seconds: 12),
      followRedirects: false,
      responseType: ResponseType.plain,
      validateStatus: (status) => status != null && status < 500,
      headers: {
        'User-Agent': Config.userAgent,
        'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.6',
      },
    ));
  }

  @override
  void updateCredentials({
    required String userToken,
    required String ctTicket,
    required String appCtTicket,
  }) {
    final previous = _cookies['CTTICKET'] ?? '';
    if (ctTicket.isNotEmpty && previous.isNotEmpty && ctTicket != previous) {
      _cookies
        ..clear()
        ..['md5'] = '1';
      _sessionReady = false;
      _sessionFuture = null;
    }

    _cookies['md5'] = '1';
    if (userToken.isNotEmpty) _cookies['userToken'] = userToken;
    if (ctTicket.isNotEmpty) _cookies['CTTICKET'] = ctTicket;
    if (appCtTicket.isNotEmpty) _cookies['APPCTTICKET'] = appCtTicket;
  }

  @override
  Future<List<SchoolCalendarItem>> fetchCalendarList() async {
    lastDiagnostics = '';
    lastStructureSummary = '';

    await _ensureSession();

    final uri = Uri.parse('$origin${SchoolCalendarParser.listPath}');
    final Response<String> response;
    try {
      response = await _dio.postUri<String>(
        uri,
        options: Options(
          headers: {
            if (_cookies.isNotEmpty) 'Cookie': _cookieHeader,
            'Origin': origin,
            'Referer': queryPageUrl,
            'Accept': '*/*',
            'X-Requested-With': 'XMLHttpRequest',
            'Content-Length': '0',
          },
        ),
      );
    } on DioException catch (e) {
      throw NoticeException(NoticeErrorKind.network, _describeDioError(e));
    } catch (e) {
      throw NoticeException(NoticeErrorKind.network, '请求校历接口失败：$e');
    }

    _captureCookies(response);
    final status = response.statusCode ?? 0;

    if (status >= 300 && status < 400) {
      final location = response.headers.value('location') ?? '';
      if (_isSsoRedirect(location)) {
        _resetSession();
        throw const NoticeException(
          NoticeErrorKind.authFailed,
          '登录态未被融合门户接受，需要重新登录统一认证',
        );
      }
      throw NoticeException(
        NoticeErrorKind.http,
        '校历接口跳转到了未知地址（${location.isEmpty ? '无 Location' : location}）',
      );
    }

    final body = response.data ?? '';
    if (status != 200) {
      if (_looksLikeLoginPage(body)) {
        _resetSession();
        throw const NoticeException(
          NoticeErrorKind.authFailed,
          '登录态已失效，请重新登录统一认证',
        );
      }
      lastStructureSummary = NoticeParser.summarizeBody(body);
      throw NoticeException(
        NoticeErrorKind.http,
        '校历接口返回 HTTP $status',
      );
    }

    if (_looksLikeLoginPage(body)) {
      _resetSession();
      throw const NoticeException(
        NoticeErrorKind.authFailed,
        '登录态已失效，请重新登录统一认证',
      );
    }

    final json = _decode(body);
    try {
      final items = SchoolCalendarParser.parseListJson(json, _originUri);
      lastDiagnostics = '接口正常 · 共 ${items.length} 份校历';
      return items;
    } on NoticeException catch (e) {
      if (e.kind == NoticeErrorKind.authFailed) {
        _resetSession();
      }
      lastStructureSummary = NoticeParser.summarizeBody(body);
      rethrow;
    }
  }

  @override
  Future<Uint8List?> fetchImageBytes(String imageSource) async {
    if (SchoolCalendarParser.isDataImageUri(imageSource)) {
      return SchoolCalendarParser.decodeDataImageUri(imageSource);
    }

    final uri = Uri.tryParse(imageSource);
    if (uri == null || uri.host.isEmpty) return null;

    if (uri.host == _originUri.host) {
      await _ensureSession();
      return _downloadImage(uri, cookieHeader: _cookieHeader);
    }

    // 外部/兄弟域名先不带 pubfilestor 的 gsession 请求，避免干扰目标站；
    // 若是学校域下资源且首次失败，再尝试仅附带统一认证 SSO Cookie 重试一次。
    final firstTry = await _downloadImage(uri);
    if (firstTry != null) return firstTry;

    if (CampusConfig.isTrustedHost(uri.host)) {
      final ssoHeader = _ssoCookieHeader;
      if (ssoHeader.isNotEmpty) {
        return _downloadImage(uri, cookieHeader: ssoHeader);
      }
    }
    return null;
  }

  Future<Uint8List?> _downloadImage(Uri uri, {String? cookieHeader}) async {
    try {
      final response = await _dio.getUri<List<int>>(
        uri,
        options: Options(
          followRedirects: true,
          responseType: ResponseType.bytes,
          validateStatus: (status) => status != null && status < 400,
          headers: {
            if (cookieHeader != null && cookieHeader.isNotEmpty)
              'Cookie': cookieHeader,
            'Referer': '$origin/',
            'Accept': 'image/avif,image/webp,image/apng,image/*,*/*;q=0.8',
          },
        ),
      );
      final data = response.data;
      if (data == null || data.isEmpty) return null;
      final bytes = Uint8List.fromList(data);
      if (_looksLikeHtmlBytes(bytes)) return null;
      return bytes;
    } on DioException catch (e) {
      debugPrint('Calendar image fetch failed (${e.type.name}): ${e.message}');
      return null;
    } catch (e) {
      debugPrint('Calendar image fetch failed: $e');
      return null;
    }
  }

  Future<void> _ensureSession() {
    if (_sessionReady) return Future<void>.value();
    return _sessionFuture ??=
        _ensureSessionInternal().catchError((Object e, StackTrace s) {
      _sessionFuture = null;
      Error.throwWithStackTrace(e, s);
    });
  }

  Future<void> _ensureSessionInternal() async {
    var url = Uri.parse(queryPageUrl);
    for (var hop = 0; hop < 5; hop++) {
      final Response<String> response;
      try {
        response = await _dio.getUri<String>(
          url,
          options: Options(headers: {
            if (_cookies.isNotEmpty) 'Cookie': _cookieHeader,
            'Referer': '$origin/MergePortal/html/',
            'Accept':
                'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
          }),
        );
      } on DioException catch (e) {
        throw NoticeException(NoticeErrorKind.network, _describeDioError(e));
      }

      _captureCookies(response);
      final status = response.statusCode ?? 0;

      if (status == 200) {
        if (_looksLikeLoginPage(response.data ?? '')) {
          _resetSession();
          throw const NoticeException(
            NoticeErrorKind.authFailed,
            '登录态已失效，请在通知页重新登录统一认证',
          );
        }
        _sessionReady = true;
        return;
      }

      if (status >= 300 && status < 400) {
        final location = response.headers.value('location') ?? '';
        if (_isSsoRedirect(location)) {
          _resetSession();
          throw const NoticeException(
            NoticeErrorKind.authFailed,
            '登录态未被融合门户接受，需要重新登录统一认证',
          );
        }
        final next = url.resolve(location);
        if (next.host != url.host) {
          throw NoticeException(
            NoticeErrorKind.http,
            '打开校历门户页时跳转到了外部地址（$location）',
          );
        }
        url = next;
        continue;
      }

      throw NoticeException(
        NoticeErrorKind.http,
        '打开校历门户页失败（HTTP $status）',
      );
    }

    throw const NoticeException(
      NoticeErrorKind.http,
      '打开校历门户页时跳转次数过多',
    );
  }

  Map<String, dynamic> _decode(String body) {
    if (body.trim().isEmpty) {
      throw const NoticeException(NoticeErrorKind.parse, '校历接口返回了空内容');
    }

    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
      throw const FormatException('不是对象');
    } catch (_) {
      lastStructureSummary = NoticeParser.summarizeBody(body);
      if (_looksLikeLoginPage(body)) {
        _resetSession();
        throw const NoticeException(
          NoticeErrorKind.authFailed,
          '登录态已失效，校历接口返回了登录页',
        );
      }
      throw NoticeException(
        NoticeErrorKind.parse,
        '校历接口返回的不是 JSON（${NoticeParser.summarizeBody(body).split('\n').first}）',
      );
    }
  }

  void _resetSession() {
    _sessionReady = false;
    _sessionFuture = null;
  }

  String get _cookieHeader =>
      _cookies.entries.map((e) => '${e.key}=${e.value}').join('; ');

  String get _ssoCookieHeader {
    const keys = ['CTTICKET', 'APPCTTICKET', 'userToken'];
    final parts = <String>[];
    for (final key in keys) {
      final value = _cookies[key] ?? '';
      if (value.isNotEmpty) {
        parts.add('$key=$value');
      }
    }
    return parts.join('; ');
  }

  void _captureCookies(Response response) {
    final raw = response.headers['set-cookie'];
    if (raw == null) return;
    for (final item in raw) {
      final first = item.split(';').first;
      final index = first.indexOf('=');
      if (index <= 0) continue;
      final name = first.substring(0, index).trim();
      final value = first.substring(index + 1).trim();
      if (name.isEmpty) continue;
      _cookies[name] = value;
    }
  }

  bool _isSsoRedirect(String location) {
    final lower = location.toLowerCase();
    return CampusConfig.containsSsoHost(lower) ||
        lower.contains('code=0x0100') ||
        lower.contains('locationurl=');
  }

  bool _looksLikeLoginPage(String body) {
    if (body.isEmpty || body.length > 20000) return false;
    final lower = body.toLowerCase();
    return CampusConfig.containsSsoHost(lower) ||
        (lower.contains('<div id="app"') && lower.contains('sso'));
  }

  bool _looksLikeHtmlBytes(Uint8List bytes) {
    var index = 0;
    while (index < bytes.length &&
        (bytes[index] == 0x20 ||
            bytes[index] == 0x09 ||
            bytes[index] == 0x0A ||
            bytes[index] == 0x0D)) {
      index++;
    }
    if (index >= bytes.length) return false;
    final sampleLen = (bytes.length - index).clamp(0, 16);
    final prefix = String.fromCharCodes(
      bytes.sublist(index, index + sampleLen),
    ).toLowerCase();
    return prefix.startsWith('<!') ||
        prefix.startsWith('<html') ||
        prefix.startsWith('<script') ||
        prefix.startsWith('<div');
  }

  String _describeDioError(DioException error) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return '连接校历平台超时，请检查网络后重试';
      case DioExceptionType.connectionError:
        return '无法连接校历平台，请确认是否在校园网内';
      case DioExceptionType.badCertificate:
        return '校历平台的证书校验失败';
      case DioExceptionType.cancel:
        return '请求已取消';
      case DioExceptionType.badResponse:
        final status = error.response?.statusCode ?? 0;
        if (status >= 500) {
          return '校历平台暂时不可用（HTTP $status），请稍后重试';
        }
        return '校历接口返回 HTTP $status';
      default:
        return '请求校历平台失败：${error.message ?? error.type.name}';
    }
  }
}
