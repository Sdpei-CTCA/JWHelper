import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 将大块 JSON 缓存从 `SharedPreferences` 迁移至独立磁盘文件的轻量存储层。
///
/// - 默认写入 `ApplicationSupport/json_cache/`，按需懒读取，避免 Android 启动时
///   `SharedPreferences.getInstance()` 将全部大 JSON 一次性载入堆内存；
/// - 首次读取若磁盘文件尚不存在，自动从旧 `SharedPreferences` 键无感迁移并移除旧键；
/// - 用户持久数据（如收藏书架）可通过 `persistent: true` 存入 `user_json/`，清理缓存时不受影响；
/// - Web 端或未注册 `path_provider` 的测试环境自动回退到 `SharedPreferences`，保证全平台兼容。
class JsonFileCacheStore {
  const JsonFileCacheStore({
    Directory? overrideRootDir,
  }) : _overrideRootDir = overrideRootDir; // ignore: prefer_initializing_formals

  static const JsonFileCacheStore instance = JsonFileCacheStore();

  static const String cacheDirName = 'json_cache';
  static const String persistentDirName = 'user_json';

  final Directory? _overrideRootDir;

  static Future<Directory?> _resolveSubDir({
    required bool persistent,
    Directory? overrideRootDir,
  }) async {
    if (kIsWeb && overrideRootDir == null) return null;
    if (overrideRootDir == null &&
        Platform.environment.containsKey('FLUTTER_TEST')) {
      return null;
    }
    try {
      final root = overrideRootDir ?? await getApplicationSupportDirectory();
      final sub = persistent ? persistentDirName : cacheDirName;
      return Directory('${root.path}${Platform.pathSeparator}$sub');
    } catch (_) {
      return null;
    }
  }

  /// 将业务键名编码为安全且无冲突的文件名。
  static String safeFileName(String key) {
    final sanitized = key.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final hash = _fnv1a32(key).toRadixString(16).padLeft(8, '0');
    final prefix =
        sanitized.length > 64 ? sanitized.substring(0, 64) : sanitized;
    return '${prefix}_$hash.json';
  }

  static int _fnv1a32(String input) {
    var hash = 0x811c9dc5;
    for (final unit in input.codeUnits) {
      hash ^= unit & 0xFF;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash;
  }

  Future<File?> _resolveFile(String key, {required bool persistent}) async {
    final dir = await _resolveSubDir(
      persistent: persistent,
      overrideRootDir: _overrideRootDir,
    );
    if (dir == null) return null;
    return File('${dir.path}${Platform.pathSeparator}${safeFileName(key)}');
  }

  /// 读取 JSON 文本；若文件不存在且旧 `SharedPreferences` 中有数据，自动迁移并清理旧键。
  Future<String?> readString(
    String key, {
    bool persistent = false,
    SharedPreferences? prefs,
  }) async {
    final file = await _resolveFile(key, persistent: persistent);
    if (file != null) {
      try {
        if (await file.exists()) {
          final content = await file.readAsString();
          if (content.isNotEmpty) return content;
        }
      } catch (e) {
        debugPrint('JsonFileCacheStore read failed ($key): $e');
      }
    }

    // 兼容旧版本与无文件系统环境：读取 SharedPreferences 并在可能时迁移落盘。
    final sp = prefs ?? await SharedPreferences.getInstance();
    final legacy = sp.getString(key);
    if (legacy == null || legacy.isEmpty) return null;

    if (file != null) {
      try {
        await _atomicWrite(file, legacy);
        await sp.remove(key);
      } catch (e) {
        debugPrint('JsonFileCacheStore migrate failed ($key): $e');
      }
    }
    return legacy;
  }

  /// 写入 JSON 文本到独立文件，并清理可能残留的旧 `SharedPreferences` 键。
  Future<void> writeString(
    String key,
    String value, {
    bool persistent = false,
    SharedPreferences? prefs,
  }) async {
    final file = await _resolveFile(key, persistent: persistent);
    if (file != null) {
      try {
        await _atomicWrite(file, value);
        final sp = prefs ?? await SharedPreferences.getInstance();
        if (sp.containsKey(key)) {
          await sp.remove(key);
        }
        return;
      } catch (e) {
        debugPrint('JsonFileCacheStore write failed ($key): $e');
      }
    }

    final sp = prefs ?? await SharedPreferences.getInstance();
    await sp.setString(key, value);
  }

  /// 删除对应缓存文件及可能存在的旧 `SharedPreferences` 键。
  Future<void> remove(
    String key, {
    bool persistent = false,
    SharedPreferences? prefs,
  }) async {
    final file = await _resolveFile(key, persistent: persistent);
    if (file != null) {
      try {
        if (await file.exists()) {
          await file.delete();
        }
      } catch (_) {}
    }
    try {
      final sp = prefs ?? await SharedPreferences.getInstance();
      if (sp.containsKey(key)) {
        await sp.remove(key);
      }
    } catch (_) {}
  }

  Future<void> _atomicWrite(File target, String content) async {
    final parent = target.parent;
    if (!await parent.exists()) {
      await parent.create(recursive: true);
    }
    final tmp = File('${target.path}.tmp');
    await tmp.writeAsString(content, flush: true);
    if (await target.exists()) {
      await target.delete();
    }
    await tmp.rename(target.path);
  }

  /// 估算 `json_cache/` 目录占用字节数（不含用户持久数据 `user_json/`）。
  static Future<int> estimateCacheBytes({Directory? overrideRootDir}) async {
    final dir = await _resolveSubDir(
      persistent: false,
      overrideRootDir: overrideRootDir,
    );
    if (dir == null || !await dir.exists()) return 0;
    var total = 0;
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is File) {
        try {
          total += await entity.length();
        } catch (_) {}
      }
    }
    return total;
  }

  /// 清理 `json_cache/` 目录中的全部离线业务缓存（严格保留 `user_json/` 用户数据）。
  static Future<int> clearCacheFiles({Directory? overrideRootDir}) async {
    final dir = await _resolveSubDir(
      persistent: false,
      overrideRootDir: overrideRootDir,
    );
    if (dir == null || !await dir.exists()) return 0;
    var freed = 0;
    final entities = await dir.list(followLinks: false).toList();
    for (final entity in entities) {
      if (entity is File) {
        try {
          final size = await entity.length();
          await entity.delete();
          freed += size;
        } catch (_) {}
      }
    }
    return freed;
  }
}
