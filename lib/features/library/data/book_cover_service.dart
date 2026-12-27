import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:JWHelper/core/constants/campus_config.dart';
import 'package:JWHelper/core/constants/config.dart';

/// 基于 ISBN 的 HTTPS 多源图书封面获取与二级缓存服务（内存 LRU + 磁盘容量与闲置淘汰）。
///
/// 全部请求严格使用 HTTPS，遵守 Android `network_security_config.xml` 与 iOS ATS。
class BookCoverService {
  BookCoverService({
    Dio? dio,
    Directory? overrideCacheRootDir,
    String? dataesbGlc,
    String? bookcoversClient,
  })  : _dio = dio ?? _buildDio(),
        // ignore: prefer_initializing_formals
        _overrideCacheRootDir = overrideCacheRootDir,
        _dataesbGlc = (dataesbGlc ?? CampusConfig.dataesbGlc).trim(),
        _bookcoversClient =
            (bookcoversClient ?? CampusConfig.bookcoversClient).trim();

  static const String autoCoverPrefKey = 'library_auto_cover_enabled';
  static const String lastUsedAtPrefKey = 'library_last_used_at_ms';
  static const Duration defaultMaxIdle = Duration(days: 7);
  static const String coverDirName = 'library_book_covers';

  // 内存 LRU 保持轻量（磁盘命中极快），同时对磁盘总文件数与体积设置上限防止长期膨胀。
  static const int _maxMemoryEntries = 24;
  static const int _maxMemoryBytes = 4 * 1024 * 1024;
  static const int _softMemoryEntries = 8;
  static const int _softMemoryBytes = 1536 * 1024;
  static const int _maxDiskFiles = 100;
  static const int _maxDiskBytes = 8 * 1024 * 1024;
  static const int _maxDataesbMetaEntries = 160;
  static const int _dataesbBatchSize = 15;
  static const int _maxConcurrentDownloads = 3;
  static const int _minValidImageBytes = 800;

  final Dio _dio;
  final Directory? _overrideCacheRootDir;
  final String _dataesbGlc;
  final String _bookcoversClient;

  final LinkedHashMap<String, Uint8List> _memoryCache = LinkedHashMap();
  int _memoryCacheBytes = 0;
  final LinkedHashMap<String, String?> _resolvedDataesbUrls = LinkedHashMap();
  final Set<String> _failedIsbns = <String>{};
  final Map<String, Future<Uint8List?>> _inFlight = {};

  // 轻量异步信号量：限制并发封面下载路数，避免批量搜索时打爆连接池或引发掉帧。
  int _activeDownloads = 0;
  final Queue<Completer<void>> _downloadWaiters = Queue<Completer<void>>();
  int _writesSinceDiskPrune = 0;

  static Dio _buildDio() {
    return Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 6),
        receiveTimeout: const Duration(seconds: 10),
        sendTimeout: const Duration(seconds: 6),
        followRedirects: true,
        validateStatus: (status) => status != null && status < 500,
        headers: {
          'User-Agent': Config.userAgent,
          'Accept': 'image/webp,image/png,image/jpeg,application/json,*/*;q=0.8',
        },
      ),
    );
  }

  /// 读取「图书封面自动获取」设置开关，默认开启。
  static Future<bool> readAutoCoverEnabled() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(autoCoverPrefKey) ?? true;
    } catch (_) {
      return true;
    }
  }

  /// 持久化「图书封面自动获取」设置开关。
  static Future<void> saveAutoCoverEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(autoCoverPrefKey, enabled);
  }

  /// 记录图书馆功能最近一次使用时间，用于闲置自动清理封面缓存。
  static Future<void> markLibraryUsed({DateTime? now}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(
        lastUsedAtPrefKey,
        (now ?? DateTime.now()).millisecondsSinceEpoch,
      );
    } catch (_) {}
  }

  /// 读取图书馆功能最近一次使用时间。
  static Future<DateTime?> readLastUsedAt() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final ms = prefs.getInt(lastUsedAtPrefKey);
      if (ms == null || ms <= 0) return null;
      return DateTime.fromMillisecondsSinceEpoch(ms);
    } catch (_) {
      return null;
    }
  }

  static Future<Directory?> _resolveCoverDir({
    Directory? overrideRootDir,
  }) async {
    if (kIsWeb && overrideRootDir == null) return null;
    try {
      final root = overrideRootDir ?? await getTemporaryDirectory();
      return Directory('${root.path}${Platform.pathSeparator}$coverDirName');
    } catch (_) {
      return null;
    }
  }

  /// 若超过 [maxIdle] 未使用图书馆功能，自动清空全部磁盘封面缓存并返回释放字节数。
  static Future<int> pruneCoversIfInactive({
    Duration maxIdle = defaultMaxIdle,
    DateTime? now,
    Directory? overrideRootDir,
  }) async {
    final dir = await _resolveCoverDir(overrideRootDir: overrideRootDir);
    if (dir == null || !await dir.exists()) return 0;

    final current = now ?? DateTime.now();
    var lastUsed = await readLastUsedAt();

    if (lastUsed == null) {
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        try {
          final modified = (await entity.stat()).modified;
          if (lastUsed == null || modified.isAfter(lastUsed)) {
            lastUsed = modified;
          }
        } catch (_) {}
      }
    }

    if (lastUsed == null) return 0;
    if (current.difference(lastUsed) < maxIdle) return 0;

    return clearDiskCache(overrideRootDir: overrideRootDir);
  }

  /// 按文件数与总字节上限淘汰最旧的磁盘封面缓存，返回释放字节数。
  static Future<int> enforceDiskLimit({
    int maxFiles = _maxDiskFiles,
    int maxBytes = _maxDiskBytes,
    Directory? overrideRootDir,
  }) async {
    final dir = await _resolveCoverDir(overrideRootDir: overrideRootDir);
    if (dir == null || !await dir.exists()) return 0;

    final entries = <({File file, int size, DateTime modified})>[];
    var totalBytes = 0;
    try {
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        try {
          final stat = await entity.stat();
          entries.add((file: entity, size: stat.size, modified: stat.modified));
          totalBytes += stat.size;
        } catch (_) {}
      }
    } catch (_) {
      return 0;
    }

    if (entries.length <= maxFiles && totalBytes <= maxBytes) return 0;

    entries.sort((a, b) => a.modified.compareTo(b.modified));
    var freed = 0;
    var remainingFiles = entries.length;
    for (final entry in entries) {
      if (remainingFiles <= maxFiles && totalBytes <= maxBytes) break;
      try {
        await entry.file.delete();
        freed += entry.size;
        totalBytes -= entry.size;
        remainingFiles--;
      } catch (_) {}
    }
    return freed;
  }

  /// 立即清空封面磁盘缓存并返回释放字节数。
  static Future<int> clearDiskCache({Directory? overrideRootDir}) async {
    final dir = await _resolveCoverDir(overrideRootDir: overrideRootDir);
    if (dir == null || !await dir.exists()) return 0;

    var freed = 0;
    try {
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        try {
          final size = (await entity.stat()).size;
          await entity.delete();
          freed += size;
        } catch (_) {}
      }
      if (await dir.list(followLinks: false).isEmpty) {
        await dir.delete();
      }
    } catch (_) {}
    return freed;
  }

  /// 规范化 ISBN：仅保留数字与大写 `X`，有效长度需 >= 9。
  static String normalizeIsbn(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[^0-9Xx]'), '').toUpperCase();
    if (cleaned.length < 9) return '';
    return cleaned;
  }

  /// 解析图创官方 `book-resource.dataesb.com` 批量 JSONP 响应，返回合法 HTTPS 封面映射。
  static Map<String, String> parseDataesbCoverUrls(String rawBody) {
    final trimmed = rawBody.trim();
    if (trimmed.isEmpty) return const {};

    var jsonText = trimmed;
    if (jsonText.startsWith('(') && jsonText.endsWith(')')) {
      jsonText = jsonText.substring(1, jsonText.length - 1).trim();
    } else {
      final start = jsonText.indexOf('{');
      final end = jsonText.lastIndexOf('}');
      if (start == -1 || end <= start) return const {};
      jsonText = jsonText.substring(start, end + 1);
    }

    final dynamic decoded;
    try {
      decoded = jsonDecode(jsonText);
    } catch (_) {
      return const {};
    }

    if (decoded is! Map) return const {};
    final results = decoded['result'];
    if (results is! List || results.isEmpty) return const {};

    final map = <String, String>{};
    for (final item in results) {
      if (item is! Map) continue;
      final entryIsbn = normalizeIsbn(item['isbn']?.toString() ?? '');
      if (entryIsbn.isEmpty) continue;
      final candidate = _extractValidHttpsUrl(
        item['coverlink']?.toString() ?? item['resourceLink']?.toString() ?? '',
      );
      if (candidate != null) {
        map[entryIsbn] = candidate;
      }
    }
    return map;
  }

  /// 解析图创官方 `book-resource.dataesb.com` JSONP 响应，提取单本合法 HTTPS 封面 URL。
  static String? parseDataesbCoverUrl(String rawBody, String targetCleanIsbn) {
    final urls = parseDataesbCoverUrls(rawBody);
    if (urls.isEmpty) return null;
    if (targetCleanIsbn.isNotEmpty) {
      final exact = urls[targetCleanIsbn];
      if (exact != null) return exact;
    }
    return urls.values.first;
  }

  static String? _extractValidHttpsUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return null;
    final lower = trimmed.toLowerCase();
    if (lower.contains('default') ||
        lower.contains('nopic') ||
        lower.contains('waiting') ||
        lower.contains('placeholder')) {
      return null;
    }
    if (lower.startsWith('https://')) {
      return trimmed;
    }
    // 仅对图创/山体已知支持 HTTPS 的封面主机自动升级协议，其他明文 http 链接一律拒绝。
    if (lower.startsWith('http://')) {
      final uri = Uri.tryParse(trimmed);
      final host = uri?.host.toLowerCase() ?? '';
      final isTrustedCoverHost = host.endsWith('.openbookscan.com.cn') ||
          host == 'openbookscan.com.cn' ||
          host.endsWith('.dataesb.com') ||
          CampusConfig.isTrustedHost(host);
      if (uri != null && isTrustedCoverHost) {
        return uri.replace(scheme: 'https').toString();
      }
    }
    return null;
  }

  /// 校验字节是否为合法的 JPEG / PNG / WebP 图片（过滤 1x1 占位像素与错误 HTML）。
  static bool isValidImageBytes(List<int> bytes) {
    if (bytes.length < _minValidImageBytes) return false;
    if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) {
      return true;
    }
    if (bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A) {
      return true;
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
      return true;
    }
    return false;
  }

  /// 批量向 `dataesb` 预查封面链接，将 N 次元数据请求合并为少数几次批量 GET。
  Future<void> prefetchMetadataForIsbns(
    Iterable<String> rawIsbns, {
    bool enabled = true,
  }) async {
    if (!enabled) return;
    final candidates = <String>{};
    for (final raw in rawIsbns) {
      final clean = normalizeIsbn(raw);
      if (clean.isEmpty) continue;
      if (_memoryCache.containsKey(clean)) continue;
      if (_failedIsbns.contains(clean)) continue;
      if (_resolvedDataesbUrls.containsKey(clean)) continue;
      candidates.add(clean);
    }
    if (candidates.isEmpty || _dataesbGlc.isEmpty) return;

    final list = candidates.toList(growable: false);
    for (var i = 0; i < list.length; i += _dataesbBatchSize) {
      final end = (i + _dataesbBatchSize < list.length)
          ? i + _dataesbBatchSize
          : list.length;
      final batch = list.sublist(i, end);
      try {
        final resp = await _dio.get<String>(
          'https://book-resource.dataesb.com/websearch/metares',
          queryParameters: {
            'glc': _dataesbGlc,
            'cmdACT': 'getImages',
            'type': '0',
            'isbns': batch.join(','),
          },
          options: Options(responseType: ResponseType.plain),
        );
        if (resp.statusCode != 200) continue;
        final resolved = parseDataesbCoverUrls(resp.data ?? '');
        for (final isbn in batch) {
          _putResolvedDataesbUrl(isbn, resolved[isbn]);
        }
      } catch (_) {}
    }
  }

  void _putResolvedDataesbUrl(String cleanIsbn, String? url) {
    _resolvedDataesbUrls.remove(cleanIsbn);
    _resolvedDataesbUrls[cleanIsbn] = url;
    while (_resolvedDataesbUrls.length > _maxDataesbMetaEntries) {
      _resolvedDataesbUrls.remove(_resolvedDataesbUrls.keys.first);
    }
  }

  /// 获取指定 ISBN（或 OPAC `bookrecno`）的封面图片字节；
  /// 优先尝试山体 OPAC 馆内自有封面 `/opac/bscover/{bookrecno}`，再依次回退图创官方源 / bookcovers / OpenLibrary。
  Future<Uint8List?> fetchCoverByIsbn(
    String rawIsbn, {
    String bookrecno = '',
    bool enabled = true,
  }) async {
    if (!enabled) return null;
    final cleanIsbn = normalizeIsbn(rawIsbn);
    final cleanRecno = RegExp(r'^\d+$').hasMatch(bookrecno.trim())
        ? bookrecno.trim()
        : '';
    if (cleanIsbn.isEmpty && cleanRecno.isEmpty) return null;

    final cacheKey = cleanIsbn.isNotEmpty ? cleanIsbn : 'recno_$cleanRecno';

    final memHit = _memoryCache.remove(cacheKey);
    if (memHit != null) {
      _memoryCache[cacheKey] = memHit;
      return memHit;
    }

    if (_failedIsbns.contains(cacheKey)) return null;

    final existing = _inFlight[cacheKey];
    if (existing != null) return existing;

    final future = _resolveCover(
      cacheKey: cacheKey,
      cleanIsbn: cleanIsbn,
      cleanRecno: cleanRecno,
    );
    _inFlight[cacheKey] = future;
    try {
      return await future;
    } finally {
      _inFlight.remove(cacheKey);
    }
  }

  Future<T> _runWithSlot<T>(Future<T> Function() task) async {
    if (_activeDownloads >= _maxConcurrentDownloads) {
      final waiter = Completer<void>();
      _downloadWaiters.add(waiter);
      await waiter.future;
    }
    _activeDownloads++;
    try {
      return await task();
    } finally {
      _activeDownloads--;
      if (_downloadWaiters.isNotEmpty) {
        _downloadWaiters.removeFirst().complete();
      }
    }
  }

  Future<Uint8List?> _resolveCover({
    required String cacheKey,
    required String cleanIsbn,
    required String cleanRecno,
  }) async {
    final diskBytes = await _readFromDisk(cacheKey);
    if (diskBytes != null) {
      _putMemoryCache(cacheKey, diskBytes);
      return diskBytes;
    }

    return _runWithSlot(() async {
      // 再次检查内存/失败缓存，避免排队期间已被其他路径处理
      final memHit = _memoryCache[cacheKey];
      if (memHit != null) return memHit;
      if (_failedIsbns.contains(cacheKey)) return null;

      // 源 0：校园 OPAC 馆内自有封面（部分书目有本地封面，无图时返回 0 字节秒跳过）
      if (cleanRecno.isNotEmpty) {
        final opacLocalBytes = await _downloadImage(
          '${CampusConfig.opacBaseUrl}/opac/bscover/$cleanRecno',
        );
        if (opacLocalBytes != null) {
          return _storeAndReturn(cacheKey, opacLocalBytes);
        }
      }

      if (cleanIsbn.isNotEmpty) {
        // 源 1：图创官方 HTTPS 封面元数据接口（需配置 DATAESB_GLC）
        final dataesbBytes = await _fetchFromDataesb(cleanIsbn);
        if (dataesbBytes != null) {
          return _storeAndReturn(cacheKey, dataesbBytes);
        }

        // 源 2：可选中文书封面库 HTTPS 接口（仅在显式配置 BOOKCOVERS_CLIENT 时启用）
        if (_bookcoversClient.isNotEmpty) {
          final bookcoversBytes = await _downloadImage(
            'https://www.bookcovers.cn/index.php?client=${Uri.encodeQueryComponent(_bookcoversClient)}&isbn=$cleanIsbn/cover',
          );
          if (bookcoversBytes != null) {
            return _storeAndReturn(cacheKey, bookcoversBytes);
          }
        }

        // 源 3：OpenLibrary HTTPS 封面源
        final openLibBytes = await _downloadImage(
          'https://covers.openlibrary.org/b/isbn/$cleanIsbn-M.jpg?default=false',
        );
        if (openLibBytes != null) {
          return _storeAndReturn(cacheKey, openLibBytes);
        }
      }

      _failedIsbns.add(cacheKey);
      return null;
    });
  }

  Future<Uint8List?> _fetchFromDataesb(String cleanIsbn) async {
    if (_dataesbGlc.isEmpty) return null;
    if (_resolvedDataesbUrls.containsKey(cleanIsbn)) {
      final cachedUrl = _resolvedDataesbUrls[cleanIsbn];
      if (cachedUrl == null) return null;
      return _downloadImage(cachedUrl);
    }

    try {
      final resp = await _dio.get<String>(
        'https://book-resource.dataesb.com/websearch/metares',
        queryParameters: {
          'glc': _dataesbGlc,
          'cmdACT': 'getImages',
          'type': '0',
          'isbns': cleanIsbn,
        },
        options: Options(responseType: ResponseType.plain),
      );
      if (resp.statusCode != 200) return null;
      final coverUrl = parseDataesbCoverUrl(resp.data ?? '', cleanIsbn);
      _putResolvedDataesbUrl(cleanIsbn, coverUrl);
      if (coverUrl == null) return null;
      return await _downloadImage(coverUrl);
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List?> _downloadImage(String url) async {
    if (!url.toLowerCase().startsWith('https://')) return null;
    try {
      final resp = await _dio.get<List<int>>(
        url,
        options: Options(responseType: ResponseType.bytes),
      );
      if (resp.statusCode != 200) return null;
      final bytes = resp.data;
      if (bytes == null || !isValidImageBytes(bytes)) return null;
      return Uint8List.fromList(bytes);
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List> _storeAndReturn(String cleanIsbn, Uint8List bytes) async {
    _putMemoryCache(cleanIsbn, bytes);
    await _writeToDisk(cleanIsbn, bytes);
    return bytes;
  }

  void _putMemoryCache(String cleanIsbn, Uint8List bytes) {
    final removed = _memoryCache.remove(cleanIsbn);
    if (removed != null) {
      _memoryCacheBytes -= removed.lengthInBytes;
    }
    _memoryCache[cleanIsbn] = bytes;
    _memoryCacheBytes += bytes.lengthInBytes;

    while (_memoryCache.length > _maxMemoryEntries ||
        _memoryCacheBytes > _maxMemoryBytes) {
      final oldestKey = _memoryCache.keys.first;
      final evicted = _memoryCache.remove(oldestKey);
      if (evicted != null) {
        _memoryCacheBytes -= evicted.lengthInBytes;
      }
    }
  }

  Future<Uint8List?> _readFromDisk(String cleanIsbn) async {
    final dir = await _resolveCoverDir(overrideRootDir: _overrideCacheRootDir);
    if (dir == null) return null;
    final file = File('${dir.path}${Platform.pathSeparator}$cleanIsbn.img');
    try {
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      if (!isValidImageBytes(bytes)) {
        await file.delete();
        return null;
      }
      return bytes;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeToDisk(String cleanIsbn, Uint8List bytes) async {
    final dir = await _resolveCoverDir(overrideRootDir: _overrideCacheRootDir);
    if (dir == null) return;
    try {
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final file = File('${dir.path}${Platform.pathSeparator}$cleanIsbn.img');
      await file.writeAsBytes(bytes, flush: false);
      _writesSinceDiskPrune++;
      if (_writesSinceDiskPrune >= 8) {
        _writesSinceDiskPrune = 0;
        unawaited(
          enforceDiskLimit(overrideRootDir: _overrideCacheRootDir),
        );
      }
    } catch (_) {}
  }

  /// 回收封面内存缓存：`aggressive` 为 true 时全部清空，否则保留最近 8 张（<=1.5MB）。
  void trimMemory({bool aggressive = false}) {
    if (aggressive) {
      _memoryCache.clear();
      _memoryCacheBytes = 0;
      _resolvedDataesbUrls.clear();
      return;
    }
    while (_memoryCache.length > _softMemoryEntries ||
        _memoryCacheBytes > _softMemoryBytes) {
      final oldestKey = _memoryCache.keys.first;
      final evicted = _memoryCache.remove(oldestKey);
      if (evicted != null) {
        _memoryCacheBytes -= evicted.lengthInBytes;
      }
    }
  }

  Future<void> clearAll() async {
    trimMemory(aggressive: true);
    _failedIsbns.clear();
    await clearDiskCache(overrideRootDir: _overrideCacheRootDir);
  }
}
