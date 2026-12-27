import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:JWHelper/core/constants/campus_config.dart';
import 'package:JWHelper/core/constants/config.dart';
import 'package:JWHelper/core/security/app_security.dart';
import 'package:JWHelper/features/library/domain/opac_book_enrichment.dart';

/// Interlib OPAC 公开直连接口抽象（仅访问无需登录、无验证码的 HTTPS 公开接口）。
abstract class OpacApiSource {
  Future<OpacBookEnrichment?> fetchEnrichment(
    String bookrecno, {
    bool includeBiblio = true,
    bool forceRefresh = false,
  });

  Future<List<OpacLoanRankEntry>> fetchLoanRank({bool forceRefresh = false});

  void clearMemoryCache();
}

/// 山东体育学院 Interlib OPAC（`https://lib.sdpei.edu.cn:8088`）公开数据实现。
///
/// 实测有效 CA 证书、免登录免验证码直接返回 HTTP 200 的三个公开接口：
/// - `GET /opac/api/holding/{bookrecno}`：完整索书号、各校区书库复本与实时在馆状态
/// - `GET /opac/api/book/{bookrecno}`：内容简介、页数、主题词、ISBN 等深度编目元数据
/// - `GET /opac/ranking/bookLoanRank`：馆藏热门借阅榜（含 `bookrecno` 与借阅量）
class HttpOpacApiSource implements OpacApiSource {
  HttpOpacApiSource({Dio? dio}) : _dio = dio ?? _buildDio();

  static String get opacOrigin => CampusConfig.opacBaseUrl;
  static const int _maxCacheEntries = 48;
  static const Duration _cacheTtl = Duration(minutes: 15);
  static const Duration _rankCacheTtl = Duration(minutes: 30);
  static const int _maxConcurrentRequests = 2;

  final Dio _dio;
  final LinkedHashMap<String, OpacBookEnrichment> _cache = LinkedHashMap();
  final Map<String, Future<OpacBookEnrichment?>> _inFlight = {};

  List<OpacLoanRankEntry>? _loanRankCache;
  DateTime? _loanRankFetchedAt;
  Future<List<OpacLoanRankEntry>>? _loanRankInFlight;

  int _activeRequests = 0;
  final Queue<Completer<void>> _waiters = Queue();

  static Dio _buildDio() {
    return Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 15),
        sendTimeout: const Duration(seconds: 10),
        followRedirects: true,
        responseType: ResponseType.plain,
        validateStatus: (status) => status != null && status < 500,
        headers: {
          'User-Agent': Config.userAgent,
          'Accept': 'application/json, text/html, */*;q=0.8',
          'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.6',
        },
      ),
    );
  }

  Future<T> _withPermit<T>(Future<T> Function() action) async {
    if (_activeRequests >= _maxConcurrentRequests) {
      final completer = Completer<void>();
      _waiters.addLast(completer);
      await completer.future;
    }
    _activeRequests++;
    try {
      return await action();
    } finally {
      _activeRequests--;
      if (_waiters.isNotEmpty) {
        _waiters.removeFirst().complete();
      }
    }
  }

  @override
  void clearMemoryCache() {
    _cache.clear();
    _loanRankCache = null;
    _loanRankFetchedAt = null;
  }

  @override
  Future<OpacBookEnrichment?> fetchEnrichment(
    String bookrecno, {
    bool includeBiblio = true,
    bool forceRefresh = false,
  }) async {
    final recno = bookrecno.trim();
    if (recno.isEmpty || !RegExp(r'^\d+$').hasMatch(recno)) return null;

    if (!forceRefresh) {
      final cached = _cache.remove(recno);
      if (cached != null) {
        final fresh = DateTime.now().difference(cached.fetchedAt) < _cacheTtl;
        final satisfiesBiblio = !includeBiblio || cached.biblio != null;
        if (fresh && satisfiesBiblio) {
          _cache[recno] = cached;
          return cached;
        }
      }
    }

    final dedupeKey = '$recno|${includeBiblio ? 1 : 0}';
    final pending = _inFlight[dedupeKey];
    if (pending != null) return pending;

    final future = _fetchEnrichmentInternal(
      recno,
      includeBiblio: includeBiblio,
    );
    _inFlight[dedupeKey] = future;
    try {
      final result = await future;
      if (result != null) {
        _cache.remove(recno);
        _cache[recno] = result;
        while (_cache.length > _maxCacheEntries) {
          _cache.remove(_cache.keys.first);
        }
      }
      return result;
    } finally {
      _inFlight.remove(dedupeKey);
    }
  }

  Future<OpacBookEnrichment?> _fetchEnrichmentInternal(
    String recno, {
    required bool includeBiblio,
  }) {
    return _withPermit(() async {
      final holdingUri = Uri.parse('$opacOrigin/opac/api/holding/$recno');
      final biblioUri = Uri.parse('$opacOrigin/opac/api/book/$recno');
      if (!AppSecurity.isTrustedSdpeiOrigin(holdingUri)) return null;

      Future<({String fullCallNo, List<OpacHoldingItem> holdings})?> loadHolding() async {
        try {
          final resp = await _dio.getUri<String>(holdingUri);
          if (resp.statusCode != 200) return null;
          final decoded = _tryDecodeMap(resp.data ?? '');
          if (decoded == null) return null;
          return parseHoldingJson(decoded, recno);
        } catch (e) {
          debugPrint('OPAC holding($recno) error: ${AppSecurity.sanitizeLogText(e.toString())}');
          return null;
        }
      }

      Future<OpacBiblioInfo?> loadBiblio() async {
        if (!includeBiblio) return null;
        try {
          final resp = await _dio.getUri<String>(biblioUri);
          if (resp.statusCode != 200) return null;
          final decoded = _tryDecodeMap(resp.data ?? '');
          if (decoded == null) return null;
          return parseBiblioJson(decoded, recno);
        } catch (e) {
          debugPrint('OPAC biblio($recno) error: ${AppSecurity.sanitizeLogText(e.toString())}');
          return null;
        }
      }

      final holdingFuture = loadHolding();
      final biblioFuture = loadBiblio();
      final holdingResult = await holdingFuture;
      final biblioResult = await biblioFuture;

      if (holdingResult == null && biblioResult == null) return null;

      return OpacBookEnrichment(
        bookrecno: recno,
        fullCallNo: holdingResult?.fullCallNo ?? biblioResult?.classNo ?? '',
        biblio: biblioResult,
        holdings: holdingResult?.holdings ?? const [],
        fetchedAt: DateTime.now(),
      );
    });
  }

  @override
  Future<List<OpacLoanRankEntry>> fetchLoanRank({
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh &&
        _loanRankCache != null &&
        _loanRankFetchedAt != null &&
        DateTime.now().difference(_loanRankFetchedAt!) < _rankCacheTtl) {
      return _loanRankCache!;
    }
    if (_loanRankInFlight != null) return _loanRankInFlight!;

    final future = _withPermit(() async {
      final uri = Uri.parse('$opacOrigin/opac/ranking/bookLoanRank');
      if (!AppSecurity.isTrustedSdpeiOrigin(uri)) return const <OpacLoanRankEntry>[];
      final resp = await _dio.getUri<String>(uri);
      if (resp.statusCode != 200) return const <OpacLoanRankEntry>[];
      final rawHtml = resp.data ?? '';
      final parsed = rawHtml.length > 8192
          ? await compute(HttpOpacApiSource.parseLoanRankHtml, rawHtml)
          : parseLoanRankHtml(rawHtml);
      if (parsed.isNotEmpty) {
        _loanRankCache = parsed;
        _loanRankFetchedAt = DateTime.now();
      }
      return parsed;
    });
    _loanRankInFlight = future;
    try {
      return await future;
    } finally {
      _loanRankInFlight = null;
    }
  }

  static Map<String, dynamic>? _tryDecodeMap(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || !trimmed.startsWith('{')) return null;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}
    return null;
  }

  /// 解析 `GET /opac/api/holding/{bookrecno}` 原始 JSON。
  static ({String fullCallNo, List<OpacHoldingItem> holdings}) parseHoldingJson(
    Map<String, dynamic> json,
    String bookrecno,
  ) {
    final localMap = <String, String>{};
    final rawLocalMap = json['localMap'];
    if (rawLocalMap is Map) {
      rawLocalMap.forEach((k, v) {
        localMap[k.toString()] = (v ?? '').toString().trim();
      });
    }

    final libcodeMap = <String, String>{};
    final rawLibMap = json['libcodeMap'];
    if (rawLibMap is Map) {
      rawLibMap.forEach((k, v) {
        libcodeMap[k.toString()] = (v ?? '').toString().trim();
      });
    }

    final holdStateMap = <int, String>{};
    final rawStateMap = json['holdStateMap'];
    if (rawStateMap is Map) {
      rawStateMap.forEach((k, v) {
        final code = int.tryParse(k.toString());
        if (code == null) return;
        if (v is Map) {
          holdStateMap[code] = (v['stateName'] ?? '').toString().trim();
        } else {
          holdStateMap[code] = (v ?? '').toString().trim();
        }
      });
    }

    int parseInt(dynamic v, {int fallback = 0}) {
      if (v is int) return v;
      if (v is num) return v.toInt();
      return int.tryParse(v?.toString().trim() ?? '') ?? fallback;
    }

    final holdings = <OpacHoldingItem>[];
    String fullCallNo = '';
    final rawList = json['holdingList'];
    if (rawList is List) {
      for (final item in rawList) {
        if (item is! Map) continue;
        final map = Map<String, dynamic>.from(item);
        final callNo = (map['callno'] ?? '').toString().trim();
        if (fullCallNo.isEmpty && callNo.isNotEmpty) {
          fullCallNo = callNo;
        }
        final curLocalCode = (map['curlocal'] ?? map['orglocal'] ?? '').toString().trim();
        final curLibCode = (map['curlib'] ?? map['orglib'] ?? '').toString().trim();
        final stateCode = parseInt(map['state'], fallback: -1);
        final stateName = (map['stateStr']?.toString().trim().isNotEmpty == true)
            ? map['stateStr'].toString().trim()
            : (holdStateMap[stateCode] ?? (stateCode == 2 ? '在馆' : '未知'));

        holdings.add(
          OpacHoldingItem(
            recno: (map['recno'] ?? '').toString().trim(),
            barcode: (map['barcode'] ?? '').toString().trim(),
            callNo: callNo,
            curLibName: libcodeMap[curLibCode] ?? curLibCode,
            curLocalCode: curLocalCode,
            curLocalName: localMap[curLocalCode] ?? curLocalCode,
            stateCode: stateCode,
            stateName: stateName,
            totalLoanNum: parseInt(map['totalLoanNum']),
            inDate: (map['indate'] ?? map['regdate'] ?? '').toString().trim(),
          ),
        );
      }
    }

    return (fullCallNo: fullCallNo, holdings: holdings);
  }

  /// 解析 `GET /opac/api/book/{bookrecno}` 原始 JSON。
  static OpacBiblioInfo? parseBiblioJson(
    Map<String, dynamic> json,
    String bookrecno,
  ) {
    final rawBiblios = json['biblios'];
    if (rawBiblios is! Map) return null;
    final b = Map<String, dynamic>.from(rawBiblios);

    String readStr(String key) => (b[key] ?? '').toString().trim();

    final title = readStr('title');
    final summary = readStr('summary');
    final isbn = readStr('isbn');
    if (title.isEmpty && summary.isEmpty && isbn.isEmpty) return null;

    return OpacBiblioInfo(
      bookrecno: readStr('bookrecno').isNotEmpty ? readStr('bookrecno') : bookrecno,
      title: title,
      author: readStr('author'),
      publisher: readStr('publisher'),
      pubYear: readStr('pubdate'),
      isbn: isbn,
      classNo: readStr('classNo'),
      page: readStr('page'),
      price: readStr('price'),
      subject: readStr('subject'),
      summary: summary,
    );
  }

  /// 解析 `GET /opac/ranking/bookLoanRank` 馆藏热门借阅榜 HTML 表格。
  static List<OpacLoanRankEntry> parseLoanRankHtml(String html) {
    if (html.trim().isEmpty) return const [];
    final document = html_parser.parse(html);
    final rows = document.querySelectorAll('tr');
    final recnoRe = RegExp(r'book/(\d+)');
    final seen = <String>{};
    final result = <OpacLoanRankEntry>[];

    for (final row in rows) {
      final cells = row.querySelectorAll('td');
      if (cells.length < 5) continue;
      final anchor = row.querySelector('a[href*="book/"]');
      if (anchor == null) continue;

      final href = anchor.attributes['href'] ?? '';
      final recMatch = recnoRe.firstMatch(href);
      if (recMatch == null) continue;
      final bookrecno = recMatch.group(1)!;
      if (!seen.add(bookrecno)) continue;

      final title = anchor.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (title.isEmpty) continue;

      final rank = int.tryParse(cells[0].text.trim()) ?? (result.length + 1);
      final author = cells.length > 2 ? cells[2].text.replaceAll(RegExp(r'\s+'), ' ').trim() : '';
      final publisher = cells.length > 3 ? cells[3].text.replaceAll(RegExp(r'\s+'), ' ').trim() : '';
      final pubYear = cells.length > 4 ? cells[4].text.trim() : '';
      final loanCount = cells.length > 5 ? (int.tryParse(cells[5].text.trim()) ?? 0) : 0;

      result.add(
        OpacLoanRankEntry(
          rank: rank,
          bookrecno: bookrecno,
          title: title,
          author: author,
          publisher: publisher,
          pubYear: pubYear,
          loanCount: loanCount,
        ),
      );
    }

    return result;
  }
}
