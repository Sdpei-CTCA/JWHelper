import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// 本地缓存的数字学生证快照（自包含 HTML + 文本摘要 + 保存时间）。
///
/// 保存在独立文件中而非 `SharedPreferences`，避免冷启动时把大段离线页面/图片载入内存，
/// 同时不会被「清理网页与临时缓存」误删。
class StudentCardSnapshot {
  static const int currentCacheVersion = 2;

  const StudentCardSnapshot({
    required this.savedAt,
    required this.html,
    required this.plainText,
    required this.sourceUrl,
    this.cacheVersion = currentCacheVersion,
  });

  final DateTime savedAt;
  final String html;
  final String plainText;
  final String sourceUrl;
  final int cacheVersion;

  Map<String, dynamic> toJson() => {
        'cacheVersion': cacheVersion,
        'savedAt': savedAt.millisecondsSinceEpoch,
        'html': html,
        'plainText': plainText,
        'sourceUrl': sourceUrl,
      };

  static StudentCardSnapshot? fromJson(Map<String, dynamic> json) {
    final savedAtMs = json['savedAt'];
    final html = json['html'];
    if (savedAtMs is! int || html is! String || html.trim().isEmpty) {
      return null;
    }
    return StudentCardSnapshot(
      cacheVersion: (json['cacheVersion'] as num?)?.toInt() ?? 1,
      savedAt: DateTime.fromMillisecondsSinceEpoch(savedAtMs),
      html: html,
      plainText: (json['plainText'] as String?) ?? '',
      sourceUrl: (json['sourceUrl'] as String?) ?? '',
    );
  }
}

class StudentCardCacheStore {
  StudentCardCacheStore({this.overrideDirectory});

  final Directory? overrideDirectory;

  static const int _maxHtmlLength = 5 * 1024 * 1024; // 5 MB 防御上限（含 base64 内联证件照）

  static const List<String> _invalidMarkers = [
    '统一身份认证',
    '请输入密码',
    '请输入用户账号',
    '欢迎登录',
    '用户协议及隐私政策',
    'pages-user-login',
    '/pages/user/login',
    'type="password"',
    'caslogin',
    '账号登录',
    '忘记密码',
  ];

  static const List<String> _positiveCardMarkers = [
    '电子学生证',
    '数字学生证',
    '我的信息',
    '识别码',
    '学号',
    '工号',
    '所属院系',
    'check-center-main',
  ];

  /// 校验捕获的页面内容是否为真实学生证（过滤登录页、空白页和纯加载态）。
  static bool isLikelyValidCardContent({
    required String text,
    required String html,
    int imageCount = 0,
  }) {
    final cleanHtml = html.trim();
    if (cleanHtml.length < 120 || cleanHtml.length > _maxHtmlLength) {
      return false;
    }

    final compactText = text.replaceAll(RegExp(r'\s+'), '');
    if (compactText.length < 8 && imageCount == 0) {
      return false;
    }

    final lowerText = compactText.toLowerCase();
    final lowerHtml = cleanHtml.toLowerCase();
    for (final marker in _invalidMarkers) {
      if (lowerText.contains(marker) || lowerHtml.contains(marker)) {
        return false;
      }
    }

    if (compactText == '加载中' ||
        compactText == '加载中...' ||
        compactText == 'loading' ||
        compactText == 'loading...') {
      return false;
    }

    final hasCardMarker = _positiveCardMarkers.any(
      (marker) => compactText.contains(marker) || cleanHtml.contains(marker),
    );
    if (!hasCardMarker) {
      return false;
    }

    return true;
  }

  static String _safeFileName(String username) {
    final trimmed = username.trim();
    if (trimmed.isEmpty) return 'default';
    final sanitized = trimmed.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return sanitized.isEmpty ? 'default' : sanitized;
  }

  Future<File?> _resolveFile(String username) async {
    try {
      final baseDir = overrideDirectory ?? await getApplicationSupportDirectory();
      final cacheDir = Directory(
        '${baseDir.path}${Platform.pathSeparator}student_card',
      );
      if (!await cacheDir.exists()) {
        await cacheDir.create(recursive: true);
      }
      return File(
        '${cacheDir.path}${Platform.pathSeparator}card_${_safeFileName(username)}.json',
      );
    } catch (e) {
      debugPrint('Resolve student card cache file failed: $e');
      return null;
    }
  }

  Future<StudentCardSnapshot?> read(String username) async {
    try {
      final file = await _resolveFile(username);
      if (file == null || !await file.exists()) return null;
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final snapshot = StudentCardSnapshot.fromJson(decoded);
      if (snapshot == null) return null;
      // 旧版本缓存未内联跨域 CSS background-image 证件照，自动失效以便重新拉取完整版。
      if (snapshot.cacheVersion < StudentCardSnapshot.currentCacheVersion) {
        await clear(username);
        return null;
      }
      // 自动清理历史版本误缓存的登录页/异常页，确保下次直接拉取真实学生证。
      if (!isLikelyValidCardContent(
        text: snapshot.plainText,
        html: snapshot.html,
      )) {
        await clear(username);
        return null;
      }
      return snapshot;
    } catch (e) {
      debugPrint('Read student card cache failed: $e');
      return null;
    }
  }

  Future<bool> save(String username, StudentCardSnapshot snapshot) async {
    if (snapshot.html.length > _maxHtmlLength) return false;
    try {
      final file = await _resolveFile(username);
      if (file == null) return false;
      final encoded = jsonEncode(snapshot.toJson());
      await file.writeAsString(encoded, flush: true);
      return true;
    } catch (e) {
      debugPrint('Save student card cache failed: $e');
      return false;
    }
  }

  Future<void> clear(String username) async {
    try {
      final file = await _resolveFile(username);
      if (file != null && await file.exists()) {
        await file.delete();
      }
    } catch (e) {
      debugPrint('Clear student card cache failed: $e');
    }
  }
}
