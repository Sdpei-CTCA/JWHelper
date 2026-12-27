import 'dart:convert';
import 'dart:typed_data';

import 'package:html/parser.dart' as html_parser;
import 'package:JWHelper/core/constants/campus_config.dart';
import 'package:JWHelper/features/notice/data/notice_source.dart';
import 'package:JWHelper/features/notice/domain/school_calendar_item.dart';

/// 学校融合门户校历接口的响应解析。
///
/// 接口：`POST /MergePortal/query/getSchoolCalendarList`
/// 响应结构：`{"code": "0x000000", "data": [{"title": ..., "school": ..., "content": "<p><img src=\"...\"/></p>"}]}`
class SchoolCalendarParser {
  SchoolCalendarParser._();

  static String get origin => CampusConfig.pubfilestorBaseUrl;
  static const String queryPagePath = '/MergePortal/html/query.html';
  static const String listPath = '/MergePortal/query/getSchoolCalendarList';
  static const String successCode = '0x000000';

  static final RegExp _whitespaceRe = RegExp(r'\s+');

  /// 解析校历列表接口响应，保留服务端返回顺序。
  static List<SchoolCalendarItem> parseListJson(
    Map<String, dynamic> json,
    Uri origin,
  ) {
    final code = json['code']?.toString().trim() ?? '';
    if (code.isNotEmpty && code != successCode) {
      final msg = (json['msg'] ?? json['message'])?.toString().trim() ?? '';
      if (_isAuthFailure(code, msg)) {
        throw NoticeException(
          NoticeErrorKind.authFailed,
          msg.isNotEmpty ? msg : '登录态已失效，请重新登录统一认证',
        );
      }
      throw NoticeException(
        NoticeErrorKind.parse,
        msg.isNotEmpty ? '校历接口返回异常：$msg' : '校历接口返回错误码 $code',
      );
    }

    final data = json['data'];
    if (data is! List) return const [];

    final items = <SchoolCalendarItem>[];
    for (final row in data) {
      if (row is! Map) continue;

      final title = (row['title']?.toString() ?? '').trim();
      final school = (row['school']?.toString() ?? '').trim();
      final content = row['content']?.toString() ?? '';
      final images = extractImageSources(content, origin: origin);

      if (title.isEmpty && images.isEmpty) continue;

      items.add(SchoolCalendarItem(
        title: title.isEmpty ? '未命名校历' : title,
        school: school,
        imageSources: images,
      ));
    }
    return items;
  }

  /// 从 `content` HTML 片段中按文档顺序提取去重后的图片地址。
  ///
  /// 与公告正文不同，早期校历图片会以内联 `data:image/png;base64,...` 形式下发，
  /// 因此这里需要同时保留合法的 Data URI 和 HTTP/HTTPS 地址。
  static List<String> extractImageSources(String htmlContent, {Uri? origin}) {
    if (htmlContent.trim().isEmpty) return const [];

    final document = html_parser.parse('<div id="__calendar__">$htmlContent</div>');
    final root = document.querySelector('#__calendar__');
    if (root == null) return const [];

    final result = <String>{};
    final baseUri = origin?.resolve(queryPagePath);

    for (final img in root.querySelectorAll('img')) {
      final rawSrc = (img.attributes['src'] ?? '').trim();
      if (rawSrc.isEmpty) continue;

      if (isDataImageUri(rawSrc)) {
        final commaIndex = rawSrc.indexOf(',');
        if (commaIndex != -1 && rawSrc.substring(commaIndex + 1).trim().isNotEmpty) {
          result.add(rawSrc);
        }
        continue;
      }

      final resolved = _resolveImageUrl(rawSrc, baseUri);
      if (resolved != null) {
        result.add(resolved);
      }
    }

    return result.toList(growable: false);
  }

  /// 判断是否为 `data:image/...` 内联图片 URI。
  static bool isDataImageUri(String source) {
    final trimmed = source.trim();
    return trimmed.toLowerCase().startsWith('data:image/') &&
        trimmed.contains(',');
  }

  /// 解码 `data:image/...;base64,...` URI；格式非法或为空时返回 null。
  static Uint8List? decodeDataImageUri(String source) {
    if (!isDataImageUri(source)) return null;
    final commaIndex = source.indexOf(',');
    final rawPayload =
        source.substring(commaIndex + 1).replaceAll(_whitespaceRe, '');
    if (rawPayload.isEmpty) return null;

    try {
      final bytes = base64Decode(rawPayload);
      return bytes.isEmpty ? null : bytes;
    } catch (_) {
      return null;
    }
  }

  static String? _resolveImageUrl(String rawSrc, Uri? baseUri) {
    var src = rawSrc;
    if (src.startsWith('//')) {
      src = 'https:$src';
    } else if (!src.startsWith('http://') && !src.startsWith('https://')) {
      if (baseUri == null) return null;
      src = baseUri.resolve(src).toString();
    }

    final uri = Uri.tryParse(src);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      return null;
    }
    return src;
  }

  static bool _isAuthFailure(String code, String msg) {
    if (code.toLowerCase().startsWith('0x01')) return true;
    final lowerMsg = msg.toLowerCase();
    return msg.contains('登录') ||
        msg.contains('认证') ||
        msg.contains('失效') ||
        msg.contains('过期') ||
        msg.contains('未授权') ||
        msg.contains('票据') ||
        lowerMsg.contains('token') ||
        lowerMsg.contains('ticket');
  }
}
