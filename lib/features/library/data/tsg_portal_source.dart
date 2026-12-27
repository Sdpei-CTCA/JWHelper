import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:JWHelper/core/constants/campus_config.dart';
import 'package:JWHelper/core/constants/config.dart';
import 'package:JWHelper/features/library/domain/library_article.dart';

/// 山东体育学院图书馆官网（`tsg.sdpei.edu.cn`）栏目数据源接口。
abstract class TsgPortalSource {
  Future<List<LibraryArticle>> fetchArticleList(LibraryArticleCategory category);
  Future<LibraryArticleDetail> fetchArticleDetail(LibraryArticle article);
}

List<LibraryArticle> _parseTsgArticleListTask(
  (String html, LibraryArticleCategory category) args,
) {
  return HttpTsgPortalSource.parseArticleListHtml(args.$1, args.$2);
}

LibraryArticleDetail _parseTsgArticleDetailTask(
  (String html, String pageUrl, String fallbackTitle) args,
) {
  return HttpTsgPortalSource.parseArticleDetailHtml(
    args.$1,
    Uri.parse(args.$2),
    fallbackTitle: args.$3,
  );
}

/// 公开 HTTPS 网页解析数据源（无需统一认证 Cookie）。
class HttpTsgPortalSource implements TsgPortalSource {
  HttpTsgPortalSource({Dio? dio}) : _dio = dio ?? _buildDio();

  static String get origin => CampusConfig.tsgPortalUrl;
  static Uri get _originUri => Uri.parse(origin);

  final Dio _dio;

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
          'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
          'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.6',
        },
      ),
    );
  }

  @override
  Future<List<LibraryArticle>> fetchArticleList(
    LibraryArticleCategory category,
  ) async {
    final resp = await _dio.get<String>(category.listUrl);
    if (resp.statusCode != 200) {
      throw Exception('获取${category.label}失败（HTTP ${resp.statusCode}）');
    }
    final rawHtml = resp.data ?? '';
    if (rawHtml.length > 8192) {
      return compute(_parseTsgArticleListTask, (rawHtml, category));
    }
    return parseArticleListHtml(rawHtml, category);
  }

  @override
  Future<LibraryArticleDetail> fetchArticleDetail(LibraryArticle article) async {
    final safeUrl = normalizeHttpsUrl(article.url, _originUri);
    final resp = await _dio.get<String>(safeUrl);
    if (resp.statusCode != 200) {
      throw Exception('获取文章详情失败（HTTP ${resp.statusCode}）');
    }
    final rawHtml = resp.data ?? '';
    final pageUri = Uri.tryParse(safeUrl) ?? _originUri;
    if (rawHtml.length > 8192) {
      return compute(
        _parseTsgArticleDetailTask,
        (rawHtml, pageUri.toString(), article.title),
      );
    }
    return parseArticleDetailHtml(
      rawHtml,
      pageUri,
      fallbackTitle: article.title,
    );
  }

  /// 将相对链接或 `http://tsg.sdpei.edu.cn` 统一转换为安全的 `https://` 绝对 URL。
  static String normalizeHttpsUrl(String rawHref, Uri baseUri) {
    final trimmed = rawHref.trim();
    if (trimmed.isEmpty) return '';
    final resolved = baseUri.resolve(trimmed);
    if (resolved.scheme == 'http' &&
        (CampusConfig.isTrustedHost(resolved.host) ||
            resolved.host.toLowerCase() == baseUri.host.toLowerCase())) {
      return resolved.replace(scheme: 'https').toString();
    }
    return resolved.toString();
  }

  /// 解析 `934/list.htm`、`935/list.htm` 列表 HTML。
  static List<LibraryArticle> parseArticleListHtml(
    String html,
    LibraryArticleCategory category,
  ) {
    if (html.trim().isEmpty) return const [];
    final document = html_parser.parse(html);
    var links = document.querySelectorAll('ul.info-list li a');
    if (links.isEmpty) {
      links = document.querySelectorAll('.wp_article_list li a');
    }

    final seenIds = <String>{};
    final items = <LibraryArticle>[];
    final idRe = RegExp(r'(c\d+a\d+)', caseSensitive: false);
    final urlDateRe = RegExp(r'/(\d{4})/(\d{2})(\d{2})/');
    final textDateRe = RegExp(r'(\d{4}[-/.年]\d{1,2}[-/.月]\d{1,2})');

    for (final anchor in links) {
      final rawHref = anchor.attributes['href']?.trim() ?? '';
      final title = anchor.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (rawHref.isEmpty || title.isEmpty) continue;

      final fullUrl = normalizeHttpsUrl(rawHref, _originUri);
      if (!fullUrl.toLowerCase().startsWith('https://')) continue;

      final idMatch = idRe.firstMatch(rawHref);
      final id = idMatch != null
          ? '${category.name}_${idMatch.group(1)!.toLowerCase()}'
          : '${category.name}_${Uri.parse(fullUrl).path}';
      if (!seenIds.add(id)) continue;

      var dateText = '';
      final li = anchor.parent;
      if (li != null) {
        final spanText = li.querySelector('span')?.text.trim() ?? '';
        final dm = textDateRe.firstMatch(spanText);
        if (dm != null) {
          dateText = dm.group(1)!.replaceAll('/', '-').replaceAll('.', '-');
        }
      }
      if (dateText.isEmpty) {
        final um = urlDateRe.firstMatch(rawHref);
        if (um != null) {
          dateText = '${um.group(1)}-${um.group(2)}-${um.group(3)}';
        }
      }

      items.add(
        LibraryArticle(
          id: id,
          title: title,
          url: fullUrl,
          category: category,
          dateText: dateText,
        ),
      );
    }

    return items;
  }

  /// 解析图书馆官网文章正文 HTML。
  static LibraryArticleDetail parseArticleDetailHtml(
    String html,
    Uri pageUri, {
    String fallbackTitle = '',
  }) {
    final document = html_parser.parse(html);

    String title = document.querySelector('.view-title h2')?.text.trim() ?? '';
    if (title.isEmpty) {
      title = document.querySelector('.arti_title')?.text.trim() ?? '';
    }
    if (title.isEmpty) {
      title = fallbackTitle.trim();
    }
    if (title.isEmpty) {
      title = document.querySelector('title')?.text.trim() ?? '图书馆公告';
    }

    final bodyTextAll = document.body?.text ?? '';
    final timeMatch =
        RegExp(r'发布时间[:：]\s*(\d{4}[-/.]\d{1,2}[-/.]\d{1,2}(?:\s+\d{1,2}:\d{2})?)')
            .firstMatch(bodyTextAll);
    final publishTime = timeMatch?.group(1)?.trim() ?? '';

    final contentEl = document.querySelector('.wp_articlecontent') ??
        document.querySelector('#contentbody') ??
        document.body;

    final blocks = <LibraryArticleBlock>[];
    final seenImages = <String>{};
    final attachments = <LibraryArticleAttachment>[];
    final seenAttachments = <String>{};

    if (contentEl != null) {
      const skippedTags = <String>{
        'script',
        'style',
        'noscript',
        'meta',
        'link',
        'head',
        'title',
        'iframe',
        'svg',
      };
      const headingTags = <String>{'h1', 'h2', 'h3', 'h4', 'h5', 'h6'};
      const blockTags = <String>{
        'p',
        'div',
        'section',
        'article',
        'blockquote',
        'li',
        'tr',
        'figure',
        'figcaption',
        'pre',
        'header',
        'footer',
        'ul',
        'ol',
        'table',
        'tbody',
        'thead',
      };
      const cellTags = <String>{'td', 'th'};

      final textBuf = StringBuffer();

      void flushText({bool heading = false}) {
        if (textBuf.isEmpty) return;
        final cleaned = _cleanParagraph(textBuf.toString());
        textBuf.clear();
        if (cleaned.isNotEmpty && !_isPureDecoration(cleaned)) {
          blocks.add(
            heading
                ? LibraryArticleBlock.heading(cleaned)
                : LibraryArticleBlock.text(cleaned),
          );
        }
      }

      void walkNode(dom.Node node, {bool inHeading = false}) {
        if (node is dom.Text) {
          textBuf.write(node.text);
          return;
        }
        if (node is! dom.Element) return;
        final tag = node.localName?.toLowerCase() ?? '';
        if (skippedTags.contains(tag)) return;

        if (tag == 'br') {
          textBuf.write('\n');
          return;
        }

        if (tag == 'img') {
          final styleAttr = node.attributes['style'] ?? '';
          if (RegExp(r'display\s*:\s*none', caseSensitive: false)
              .hasMatch(styleAttr)) {
            return;
          }
          final rawSrc = (node.attributes['src'] ??
                  node.attributes['data-original'] ??
                  node.attributes['data-src'] ??
                  '')
              .trim();
          if (rawSrc.isEmpty ||
              rawSrc.startsWith('data:') ||
              rawSrc.toLowerCase().contains('_visitcount')) {
            return;
          }
          final width = _parseImageDimension(node, 'width');
          final height = _parseImageDimension(node, 'height');
          if ((width != null && width <= 1) ||
              (height != null && height <= 1)) {
            return;
          }
          final abs = normalizeHttpsUrl(rawSrc, pageUri);
          if (!abs.toLowerCase().startsWith('https://') ||
              !seenImages.add(abs)) {
            return;
          }
          flushText(heading: inHeading);
          blocks.add(
            LibraryArticleBlock.image(
              abs,
              imageWidth: width,
              imageHeight: height,
            ),
          );
          return;
        }

        if (headingTags.contains(tag)) {
          flushText(heading: inHeading);
          for (final child in node.nodes) {
            walkNode(child, inHeading: true);
          }
          flushText(heading: true);
          return;
        }

        if (blockTags.contains(tag)) {
          flushText(heading: inHeading);
          for (final child in node.nodes) {
            walkNode(child, inHeading: inHeading);
          }
          flushText(heading: inHeading);
          return;
        }

        if (cellTags.contains(tag)) {
          final current = textBuf.toString();
          if (current.isNotEmpty && !RegExp(r'\s$').hasMatch(current)) {
            textBuf.write('  ');
          }
          for (final child in node.nodes) {
            walkNode(child, inHeading: inHeading);
          }
          return;
        }

        for (final child in node.nodes) {
          walkNode(child, inHeading: inHeading);
        }
      }

      for (final child in contentEl.nodes) {
        walkNode(child);
      }
      flushText();

      for (final anchor in contentEl.querySelectorAll('a')) {
        final href = anchor.attributes['href']?.trim() ?? '';
        if (href.isEmpty || href.startsWith('javascript:')) continue;
        final lower = href.toLowerCase();
        final isFile = lower.contains('/_upload/') ||
            lower.endsWith('.pdf') ||
            lower.endsWith('.doc') ||
            lower.endsWith('.docx') ||
            lower.endsWith('.xls') ||
            lower.endsWith('.xlsx') ||
            lower.endsWith('.zip') ||
            lower.endsWith('.rar');
        if (!isFile) continue;
        final abs = normalizeHttpsUrl(href, pageUri);
        if (!abs.toLowerCase().startsWith('https://') ||
            !seenAttachments.add(abs)) {
          continue;
        }
        final name = anchor.text.replaceAll(RegExp(r'\s+'), ' ').trim();
        attachments.add(
          LibraryArticleAttachment(
            name: name.isNotEmpty ? name : '查看附件',
            url: abs,
          ),
        );
      }
    }

    final paragraphs = [
      for (final block in blocks)
        if (block.type != LibraryArticleBlockType.image && block.text != null)
          block.text!,
    ];
    final imageUrls = [
      for (final block in blocks)
        if (block.type == LibraryArticleBlockType.image &&
            block.imageUrl != null)
          block.imageUrl!,
    ];

    return LibraryArticleDetail(
      title: title,
      publishTime: publishTime,
      blocks: blocks,
      paragraphs: paragraphs,
      imageUrls: imageUrls,
      attachments: attachments,
      sourceUrl: pageUri.toString(),
    );
  }

  static double? _parseImageDimension(dom.Element el, String prop) {
    final attr = el.attributes[prop]?.trim() ?? '';
    if (attr.isNotEmpty) {
      final m = RegExp(r'^(\d+(?:\.\d+)?)').firstMatch(attr);
      if (m != null) {
        return double.tryParse(m.group(1)!);
      }
    }
    final style = el.attributes['style'] ?? '';
    if (style.isNotEmpty) {
      final m = RegExp(
        '(?:^|;)\\s*$prop\\s*:\\s*(\\d+(?:\\.\\d+)?)px',
        caseSensitive: false,
      ).firstMatch(style);
      if (m != null) {
        return double.tryParse(m.group(1)!);
      }
    }
    return null;
  }

  static String _cleanParagraph(String raw) {
    final normalized = raw.replaceAll('\u00A0', ' ');
    final lines = normalized
        .split('\n')
        .map((line) => line.replaceAll(RegExp(r'[ \t\r\f]+'), ' ').trim())
        .where((line) => line.isNotEmpty)
        .toList(growable: false);
    return lines.join('\n');
  }

  static bool _isPureDecoration(String text) {
    return RegExp(r'^[\s_\-—=·•*]+$').hasMatch(text);
  }
}
