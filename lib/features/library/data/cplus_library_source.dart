import 'dart:collection';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:JWHelper/core/constants/campus_config.dart';
import 'package:JWHelper/core/constants/config.dart';
import 'package:JWHelper/core/security/app_security.dart';
import 'package:JWHelper/features/library/data/library_parser.dart';
import 'package:JWHelper/features/library/data/library_source.dart';
import 'package:JWHelper/features/library/domain/borrow_record.dart';
import 'package:JWHelper/features/library/domain/library_book.dart';

/// 智慧山体图书馆数据源（`POST https://cplus.sdpei.edu.cn/index.php`）。
///
/// 复用统一认证 SSO 票据（`CTTICKET` / `APPCTTICKET`），无验证码、无签名加密。
class CplusLibrarySource implements LibrarySource {
  CplusLibrarySource({Dio? dio}) : _dio = dio ?? _buildDio();

  static String get endpointUrl => CampusConfig.cplusEndpointUrl;
  static Uri get _endpointUri => Uri.parse(endpointUrl);
  static const int _maxCallNoRawCacheEntries = 16;

  final Dio _dio;
  String _username = '';
  String _userToken = '';
  String _ctTicket = '';
  String _appCtTicket = '';

  // 按 callNo 短期复用原始响应与并发去重：同一分类号下的多本书共用一次网络往返。
  final LinkedHashMap<String, Map<String, dynamic>> _callNoRawCache =
      LinkedHashMap();
  final Map<String, Future<Map<String, dynamic>>> _callNoInFlight = {};

  /// 清空按分类号缓存的原始详情响应（切换账号或系统内存压力时调用）。
  void clearCallNoCache() {
    _callNoRawCache.clear();
  }

  static Dio _buildDio() {
    return Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 12),
        receiveTimeout: const Duration(seconds: 20),
        sendTimeout: const Duration(seconds: 12),
        followRedirects: false,
        responseType: ResponseType.plain,
        validateStatus: (status) => status != null && status < 500,
        headers: {
          'User-Agent': Config.userAgent,
          'Accept': '*/*',
          'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.6',
        },
      ),
    );
  }

  @override
  void updateCredentials({
    required String username,
    required String userToken,
    required String ctTicket,
    required String appCtTicket,
  }) {
    _username = username.trim();
    _userToken = userToken.trim();
    _ctTicket = ctTicket.trim();
    _appCtTicket = appCtTicket.trim();
  }

  String get _cookieHeader {
    final parts = <String>['md5=1'];
    if (_ctTicket.isNotEmpty) {
      parts.add('CTTICKET=$_ctTicket');
    }
    if (_appCtTicket.isNotEmpty) {
      parts.add('APPCTTICKET=$_appCtTicket');
    }
    if (_ctTicket.isEmpty && _appCtTicket.isEmpty && _userToken.isNotEmpty) {
      parts.add('userToken=$_userToken');
    }
    return parts.join('; ');
  }

  Map<String, String> _buildForm(
    String rid, {
    Map<String, String> extra = const {},
  }) {
    return {
      'rid': rid,
      'appname': CampusConfig.ssoAppName,
      'source': CampusConfig.cplusSource,
      'clientOSType': 'android15',
      'clientVerNum': '5.0.3',
      'deviceId': 'jwhelper_library_client',
      'deviceName': 'JWHelper',
      'deviceModel': 'Mobile',
      'deviceBrand': 'JWHelper',
      'pi_stuyhbh': '',
      'clientIp': '',
      'SC_ID': '',
      'reqToken': '${_username}__${DateTime.now().millisecondsSinceEpoch}',
      ...extra,
    };
  }

  Future<Map<String, dynamic>> _post(
    String rid, {
    Map<String, String> extra = const {},
  }) async {
    if (!AppSecurity.isTrustedSdpeiOrigin(_endpointUri)) {
      throw const LibraryException(LibraryErrorKind.http, '非受信任的接口地址');
    }

    final Response<String> response;
    try {
      response = await _dio.postUri<String>(
        _endpointUri,
        data: _buildForm(rid, extra: extra),
        options: Options(
          contentType: Headers.formUrlEncodedContentType,
          headers: {
            'Cookie': _cookieHeader,
          },
        ),
      );
    } on DioException catch (e) {
      final safeMsg = AppSecurity.sanitizeLogText(e.message ?? e.toString());
      debugPrint('CplusLibrarySource($rid) network error: $safeMsg');
      throw LibraryException(
        LibraryErrorKind.network,
        _describeDioError(e),
      );
    } catch (e) {
      final safeMsg = AppSecurity.sanitizeLogText(e.toString());
      debugPrint('CplusLibrarySource($rid) error: $safeMsg');
      throw LibraryException(
        LibraryErrorKind.network,
        '请求图书馆接口失败：$safeMsg',
      );
    }

    final status = response.statusCode ?? 0;
    if (status == 401 || status == 403) {
      throw const LibraryException(
        LibraryErrorKind.authFailed,
        '智慧山体登录态已失效，请重新登录',
      );
    }
    if (status >= 300 && status < 400) {
      final location = (response.headers.value('location') ?? '').toLowerCase();
      if (CampusConfig.containsSsoHost(location) || location.contains('login')) {
        throw const LibraryException(
          LibraryErrorKind.authFailed,
          '智慧山体登录态已失效，请重新登录',
        );
      }
      throw LibraryException(
        LibraryErrorKind.http,
        '图书馆接口发生异常跳转（HTTP $status）',
      );
    }
    if (status != 200) {
      throw LibraryException(
        LibraryErrorKind.http,
        '图书馆接口返回 HTTP $status',
      );
    }

    final rawBody = response.data ?? '';
    if (rawBody.length > 16384) {
      return compute(LibraryParser.decodeResponseBody, rawBody);
    }
    return LibraryParser.decodeResponseBody(rawBody);
  }

  String _describeDioError(DioException e) {
    return switch (e.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout =>
        '连接图书馆服务器超时，请检查网络后重试',
      DioExceptionType.connectionError => '无法连接智慧山体服务器，请检查网络',
      _ => '网络请求失败，请稍后重试',
    };
  }

  @override
  Future<List<String>> fetchHotKeywords() async {
    final json = await _post('showHotSearch');
    return LibraryParser.parseHotKeywords(json);
  }

  @override
  Future<List<LibraryBookSummary>> searchBooks({
    required String keyword,
    int type = 1,
    int page = 1,
    int pageCount = 15,
  }) async {
    final json = await _post(
      'getBookInfoByInput',
      extra: {
        'keyword': keyword.trim(),
        'type': '$type',
        'page': '$page',
        'pageCount': '$pageCount',
      },
    );
    return LibraryParser.parseSearchResults(json);
  }

  @override
  Future<LibraryBookDetail> fetchBookDetail(LibraryBookSummary summary) async {
    final callNo = summary.callNo.trim();
    if (callNo.isEmpty) {
      return LibraryBookDetail(summary: summary);
    }

    final cached = _callNoRawCache.remove(callNo);
    if (cached != null) {
      _callNoRawCache[callNo] = cached;
      return LibraryParser.parseBookDetail(cached, summary);
    }

    final pending = _callNoInFlight[callNo];
    if (pending != null) {
      final json = await pending;
      return LibraryParser.parseBookDetail(json, summary);
    }

    final future = _post(
      'showBookInfoByCallNo',
      extra: {
        'callNo': callNo,
      },
    );
    _callNoInFlight[callNo] = future;
    try {
      final json = await future;
      _callNoRawCache.remove(callNo);
      _callNoRawCache[callNo] = json;
      while (_callNoRawCache.length > _maxCallNoRawCacheEntries) {
        _callNoRawCache.remove(_callNoRawCache.keys.first);
      }
      return LibraryParser.parseBookDetail(json, summary);
    } finally {
      _callNoInFlight.remove(callNo);
    }
  }

  @override
  Future<BorrowSummary> fetchBorrowSummary() async {
    final json = await _post(
      'showMyBorrowInfo',
      extra: {
        'userid': _username,
      },
    );
    return LibraryParser.parseBorrowSummary(json);
  }

  @override
  Future<({List<BorrowRecord> records, String serverDate})> fetchBorrowList({
    required int state,
    int page = 1,
    int pageCount = 15,
  }) async {
    final json = await _post(
      'showMyBorrowList',
      extra: {
        'userid': _username,
        'state': '$state',
        'page': '$page',
        'pageCount': '$pageCount',
      },
    );
    return LibraryParser.parseBorrowList(json, state: state);
  }
}
