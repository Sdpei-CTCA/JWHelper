import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:JWHelper/features/attendance/presentation/attendance_provider.dart';
import 'package:JWHelper/features/notice/data/merge_portal_calendar_source.dart';
import 'package:JWHelper/features/notice/data/notice_source.dart';
import 'package:JWHelper/features/notice/data/school_calendar_parser.dart';
import 'package:JWHelper/features/notice/data/school_calendar_source.dart';
import 'package:JWHelper/features/notice/domain/school_calendar_item.dart';

/// 校历列表与图片加载状态。
///
/// 复用智慧考勤模块的统一认证 SSO 登录态（[AttendanceProvider]），按需懒加载：
/// 不在 App 启动时自动拉取，仅在用户进入校历页或下拉刷新时发起请求。
class SchoolCalendarProvider with ChangeNotifier {
  SchoolCalendarProvider({SchoolCalendarSource? source})
      : _source = source ?? MergePortalCalendarSource();

  static const int _maxImageCacheEntries = 12;
  static const int _maxImageCacheBytes = 24 * 1024 * 1024;
  static final RegExp _unsafeFileNameRe = RegExp(r'[\\/:*?"<>|]');

  final SchoolCalendarSource _source;

  AttendanceProvider? _auth;
  String _username = '';
  bool _hasInitializedUser = false;

  List<SchoolCalendarItem> _items = const [];
  final LinkedHashMap<String, Uint8List> _imageCache = LinkedHashMap();
  int _imageCacheBytes = 0;
  final Map<String, Future<Uint8List?>> _inFlightImages = {};

  bool _isLoading = false;
  bool _isRefreshing = false;
  bool _hasLoaded = false;
  bool _disposed = false;

  String? _errorMessage;
  NoticeErrorKind? _errorKind;
  String _diagnostics = '';
  String _structureSummary = '';

  List<SchoolCalendarItem> get items => _items;
  bool get isLoading => _isLoading;
  bool get isRefreshing => _isRefreshing;
  bool get hasLoaded => _hasLoaded;
  String? get errorMessage => _errorMessage;
  NoticeErrorKind? get errorKind => _errorKind;
  String get diagnostics => _diagnostics;
  String get structureSummary => _structureSummary;
  bool get hasCredentials => _auth?.hasSavedCredentials ?? false;

  /// 响应系统内存压力或退到后台时回收校历图片字节缓存。
  void trimMemory({bool aggressive = false}) {
    if (_disposed) return;
    if (aggressive) {
      _imageCache.clear();
      _imageCacheBytes = 0;
      return;
    }
    const lowWatermarkBytes = 4 * 1024 * 1024;
    while (_imageCache.length > 2 || _imageCacheBytes > lowWatermarkBytes) {
      final oldestKey = _imageCache.keys.first;
      final removed = _imageCache.remove(oldestKey);
      if (removed != null) {
        _imageCacheBytes -= removed.lengthInBytes;
      }
    }
  }

  /// 由 `ChangeNotifierProxyProvider` 绑定统一认证状态。
  ///
  /// 切换账号时清空上一个账号的列表与图片缓存，但不自动触发网络请求。
  void attachAuth(AttendanceProvider auth) {
    _auth = auth;
    final nextUsername = auth.savedUsername;
    if (_hasInitializedUser && nextUsername != _username) {
      _items = const [];
      _imageCache.clear();
      _imageCacheBytes = 0;
      _inFlightImages.clear();
      _hasLoaded = false;
      _errorMessage = null;
      _errorKind = null;
      _diagnostics = '';
      _structureSummary = '';
      _notify();
    }
    _username = nextUsername;
    _hasInitializedUser = true;
  }

  /// 首次打开或下拉刷新时拉取校历列表。
  Future<void> refresh() async {
    if (_disposed || _isRefreshing) return;

    _isRefreshing = true;
    _isLoading = _items.isEmpty;
    _errorMessage = null;
    _errorKind = null;
    _notify();

    try {
      await _authorize();
      _applyCredentials();

      final fetched = await _withAuthRetry(() => _source.fetchCalendarList());
      final source = _source;
      _diagnostics = source is MergePortalCalendarSource
          ? source.lastDiagnostics
          : '';
      _structureSummary = source is MergePortalCalendarSource
          ? source.lastStructureSummary
          : '';

      _items = fetched;
      _hasLoaded = true;
      _errorMessage = null;
      _errorKind = null;
    } on NoticeException catch (e) {
      _captureSourceDiagnostics();
      _errorKind = e.kind;
      _errorMessage = e.message;
      debugPrint('School calendar refresh failed (${e.kind.name}): ${e.message}');
      if (e.kind == NoticeErrorKind.notConfigured ||
          e.kind == NoticeErrorKind.authFailed) {
        _hasLoaded = true;
      }
    } catch (e) {
      _errorKind = NoticeErrorKind.network;
      _errorMessage = '加载校历失败：$e';
      debugPrint('School calendar refresh failed: $e');
    } finally {
      _isRefreshing = false;
      _isLoading = false;
      _notify();
    }
  }

  /// 加载校历图片（支持 URL 下载与内联 Data URI 解码），带内存 LRU 缓存与并发去重。
  Future<Uint8List?> loadImage(
    String imageSource, {
    bool forceRefresh = false,
  }) {
    if (forceRefresh) {
      final removed = _imageCache.remove(imageSource);
      if (removed != null) {
        _imageCacheBytes -= removed.lengthInBytes;
      }
    } else {
      final cached = _imageCache.remove(imageSource);
      if (cached != null) {
        _imageCache[imageSource] = cached;
        return Future<Uint8List?>.value(cached);
      }
    }

    final inFlight = _inFlightImages[imageSource];
    if (inFlight != null) return inFlight;

    if (SchoolCalendarParser.isDataImageUri(imageSource)) {
      final decoded = SchoolCalendarParser.decodeDataImageUri(imageSource);
      if (decoded != null && decoded.isNotEmpty) {
        _putImageCache(imageSource, decoded);
      }
      return Future<Uint8List?>.value(decoded);
    }

    final future = () async {
      try {
        final bytes = await _fetchBytesWithAuthRetry(imageSource);
        if (bytes != null && bytes.isNotEmpty) {
          _putImageCache(imageSource, bytes);
        }
        return bytes;
      } catch (e) {
        debugPrint('School calendar image load failed: $e');
        return null;
      } finally {
        _inFlightImages.remove(imageSource);
      }
    }();

    _inFlightImages[imageSource] = future;
    return future;
  }

  /// 将已加载的校历图片写入临时目录，供系统其他应用查看或保存。
  Future<String?> exportTempImage(
    SchoolCalendarItem item,
    Uint8List bytes, {
    int pageIndex = 0,
  }) async {
    if (bytes.isEmpty) return null;
    try {
      final dir = await getTemporaryDirectory();
      final folder = Directory('${dir.path}/school_calendars');
      await folder.create(recursive: true);

      final suffix = item.imageSources.length > 1 ? '_${pageIndex + 1}' : '';
      final fileName = '${_safeFileName(item.title)}$suffix.png';
      final file = File('${folder.path}/$fileName');
      await file.writeAsBytes(bytes, flush: true);
      return file.path;
    } catch (e) {
      debugPrint('Export school calendar image failed: $e');
      return null;
    }
  }

  void _putImageCache(String key, Uint8List bytes) {
    final existing = _imageCache.remove(key);
    if (existing != null) {
      _imageCacheBytes -= existing.lengthInBytes;
    }
    if (bytes.lengthInBytes > _maxImageCacheBytes) {
      return;
    }
    _imageCache[key] = bytes;
    _imageCacheBytes += bytes.lengthInBytes;
    while (_imageCache.length > _maxImageCacheEntries ||
        _imageCacheBytes > _maxImageCacheBytes) {
      final oldestKey = _imageCache.keys.first;
      final removed = _imageCache.remove(oldestKey);
      if (removed != null) {
        _imageCacheBytes -= removed.lengthInBytes;
      }
    }
  }

  Future<Uint8List?> _fetchBytesWithAuthRetry(String imageSource) async {
    _applyCredentials();
    var bytes = await _source.fetchImageBytes(imageSource);

    if (bytes == null && (_auth?.hasSavedCredentials ?? false)) {
      final error = await _auth?.ensureAuthorized(force: true);
      if (error == null) {
        _applyCredentials();
        bytes = await _source.fetchImageBytes(imageSource);
      }
    }
    return bytes;
  }

  Future<T> _withAuthRetry<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on NoticeException catch (e) {
      if (e.kind != NoticeErrorKind.authFailed) rethrow;
      final auth = _auth;
      if (auth == null) rethrow;

      debugPrint('School calendar ticket rejected, re-authorizing once: ${e.message}');
      final error = await auth.ensureAuthorized(force: true);
      if (error != null) rethrow;

      _applyCredentials();
      return action();
    }
  }

  Future<void> _authorize() async {
    final auth = _auth;
    if (auth == null) {
      throw const NoticeException(
        NoticeErrorKind.notConfigured,
        '还没绑定智慧山体账号，绑定后即可查看学校校历',
      );
    }

    await auth.ensureLoaded();
    if (!auth.hasSavedCredentials) {
      throw const NoticeException(
        NoticeErrorKind.notConfigured,
        '还没绑定智慧山体账号，绑定后即可查看学校校历',
      );
    }

    final error = await auth.ensureAuthorizedWithRecovery();
    if (error != null) {
      throw NoticeException(
        NoticeErrorKind.authFailed,
        error.isEmpty ? '统一认证登录失败，请重新登录' : error,
      );
    }
  }

  void _applyCredentials() {
    _source.updateCredentials(
      userToken: _auth?.userToken ?? '',
      ctTicket: _auth?.ctTicket ?? '',
      appCtTicket: _auth?.appCtTicket ?? '',
    );
  }

  void _captureSourceDiagnostics() {
    final source = _source;
    if (source is! MergePortalCalendarSource) return;
    if (source.lastDiagnostics.isNotEmpty) {
      _diagnostics = source.lastDiagnostics;
    }
    _structureSummary = source.lastStructureSummary;
  }

  String _safeFileName(String name) {
    final trimmed = name.trim();
    final cleaned = trimmed.replaceAll(_unsafeFileNameRe, '_');
    if (cleaned.isEmpty) return 'school_calendar';
    if (cleaned.length <= 60) return cleaned;
    return cleaned.substring(0, 60);
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
