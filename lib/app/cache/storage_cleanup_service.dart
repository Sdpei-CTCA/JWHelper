import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:JWHelper/app/cache/json_file_cache_store.dart';
import 'package:JWHelper/features/library/data/book_cover_service.dart';

/// 临时文件与 WebView 缓存清理服务：
///
/// - 定期自动清理临时目录中超过 7 天的旧附件、校历图片与安装包，避免长期使用后缓存堆积；
/// - 提供一键清理入口：释放临时文件、WebView HTTP 缓存与内存图片缓存，不影响登录态与课表数据。
class StorageCleanupService {
  const StorageCleanupService._();

  /// 启动后空闲期调用：静默删除过期的临时文件（默认超过 7 天），始终保护当前壁纸文件。
  /// 同时按闲置时间自动清理长期未使用的图书馆封面缓存。
  static Future<int> pruneStaleTempFiles({
    Duration maxAge = const Duration(days: 7),
  }) async {
    if (kIsWeb) return 0;
    var reclaimed = 0;
    try {
      final dir = await getTemporaryDirectory();
      if (await dir.exists()) {
        final protectedPaths = await _loadProtectedPaths();
        final cutoff = DateTime.now().subtract(maxAge);
        reclaimed += await deleteMatchingInDirectory(
          dir,
          olderThan: cutoff,
          protectedPaths: protectedPaths,
        );
      }
    } catch (e) {
      debugPrint('Prune stale temp files failed: $e');
    }
    try {
      reclaimed += await BookCoverService.pruneCoversIfInactive(maxIdle: maxAge);
    } catch (e) {
      debugPrint('Prune inactive book covers failed: $e');
    }
    return reclaimed;
  }

  /// 一键清理全部临时文件、WebView 磁盘缓存与内存图片缓存，返回释放的磁盘字节数。
  ///
  /// 始终跳过用户正在使用的课表壁纸文件（即使旧版本曾将壁纸路径保存在临时目录中）。
  static Future<int> clearTransientStorage() async {
    var reclaimedBytes = 0;

    // 1. 清理 Flutter 内存图片缓存
    try {
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
    } catch (_) {}

    if (kIsWeb) return 0;

    // 2. 清理临时目录（附件、校历导出图、旧 APK 等；保护当前壁纸）
    try {
      final dir = await getTemporaryDirectory();
      if (await dir.exists()) {
        final protectedPaths = await _loadProtectedPaths();
        reclaimedBytes += await deleteMatchingInDirectory(
          dir,
          protectedPaths: protectedPaths,
        );
      }
    } catch (e) {
      debugPrint('Clear temp directory failed: $e');
    }

    // 3. 清理 WebView HTTP 缓存（保留登录 Cookie 与课表缓存）
    try {
      if (WebViewPlatform.instance != null) {
        final controller = WebViewController();
        await controller.clearCache();
      }
    } catch (e) {
      debugPrint('Clear WebView cache failed: $e');
    }

    // 4. 清理独立磁盘离线 JSON 缓存（保留课表、壁纸、数字学生证与用户收藏书架）
    try {
      reclaimedBytes += await JsonFileCacheStore.clearCacheFiles();
    } catch (e) {
      debugPrint('Clear json file cache failed: $e');
    }

    return reclaimedBytes;
  }

  /// 估算当前可清理的临时文件与离线 JSON 缓存字节数（不包含受保护的壁纸与收藏数据）。
  static Future<int> estimateTempBytes() async {
    if (kIsWeb) return 0;
    var total = 0;
    try {
      final dir = await getTemporaryDirectory();
      if (await dir.exists()) {
        final protectedPaths = await _loadProtectedPaths();
        total += await _dirSize(dir, protectedPaths: protectedPaths);
      }
    } catch (_) {}
    try {
      total += await JsonFileCacheStore.estimateCacheBytes();
    } catch (_) {}
    return total;
  }

  static Future<Set<String>> _loadProtectedPaths() async {
    final protected = <String>{};
    try {
      final prefs = await SharedPreferences.getInstance();
      final wallpaperPath = prefs.getString('wallpaperPath');
      if (wallpaperPath != null && wallpaperPath.trim().isNotEmpty) {
        protected.addAll(_pathVariants(wallpaperPath));
      }
    } catch (_) {}
    return protected;
  }

  static Set<String> _pathVariants(String rawPath) {
    final variants = <String>{};
    final trimmed = rawPath.trim();
    if (trimmed.isEmpty) return variants;
    final abs = File(trimmed).absolute.path;
    variants.add(_normalizePath(trimmed));
    variants.add(_normalizePath(abs));
    try {
      final resolved = File(trimmed).resolveSymbolicLinksSync();
      variants.add(_normalizePath(resolved));
    } catch (_) {}
    return variants;
  }

  static String _normalizePath(String path) {
    final normalized = path.replaceAll('\\', '/');
    return Platform.isWindows ? normalized.toLowerCase() : normalized;
  }

  static bool _isProtected(File file, Set<String> protectedPaths) {
    if (protectedPaths.isEmpty) return false;
    if (protectedPaths.contains(_normalizePath(file.path))) return true;
    if (protectedPaths.contains(_normalizePath(file.absolute.path))) return true;
    try {
      if (protectedPaths
          .contains(_normalizePath(file.resolveSymbolicLinksSync()))) {
        return true;
      }
    } catch (_) {}
    return false;
  }

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 KB';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  static Future<int> _dirSize(
    Directory dir, {
    Set<String> protectedPaths = const {},
  }) async {
    var total = 0;
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is File) {
        if (_isProtected(entity, protectedPaths)) continue;
        try {
          total += await entity.length();
        } catch (_) {}
      }
    }
    return total;
  }

  @visibleForTesting
  static Future<int> deleteMatchingInDirectory(
    Directory dir, {
    DateTime? olderThan,
    Set<String> protectedPaths = const {},
  }) async {
    final normalizedProtected = <String>{
      for (final p in protectedPaths) ..._pathVariants(p),
    };
    return _deleteMatchingInDir(
      dir,
      olderThan: olderThan,
      protectedPaths: normalizedProtected,
    );
  }

  static Future<int> _deleteMatchingInDir(
    Directory dir, {
    DateTime? olderThan,
    Set<String> protectedPaths = const {},
  }) async {
    var freed = 0;
    final entities = await dir.list(followLinks: false).toList();
    for (final entity in entities) {
      try {
        if (entity is File) {
          if (_isProtected(entity, protectedPaths)) continue;
          final stat = await entity.stat();
          if (olderThan == null || stat.modified.isBefore(olderThan)) {
            final size = stat.size;
            await entity.delete();
            freed += size;
          }
        } else if (entity is Directory) {
          freed += await _deleteMatchingInDir(
            entity,
            olderThan: olderThan,
            protectedPaths: protectedPaths,
          );
          if (olderThan == null) {
            final remaining = await entity.list(followLinks: false).isEmpty;
            if (remaining) {
              await entity.delete();
            }
          }
        }
      } catch (_) {
        // 个别正在被系统占用的文件直接跳过
      }
    }
    return freed;
  }
}
