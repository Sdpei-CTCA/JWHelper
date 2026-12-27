import 'dart:convert';

import 'package:JWHelper/core/constants/campus_config.dart';
import 'package:JWHelper/features/library/data/library_source.dart';
import 'package:JWHelper/features/library/domain/borrow_record.dart';
import 'package:JWHelper/features/library/domain/library_book.dart';

/// 智慧山体图书馆（`cplus.sdpei.edu.cn/index.php`）响应解析器。
class LibraryParser {
  const LibraryParser._();

  static const String successCode = '0x000000';
  static const int maxRelatedBooks = 30;

  /// 解析带有前导换行/空白的 JSON 响应文本，并校验统一业务码。
  static Map<String, dynamic> decodeResponseBody(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw const LibraryException(LibraryErrorKind.parse, '图书馆接口返回为空');
    }

    final lower = trimmed.toLowerCase();
    if (CampusConfig.containsSsoHost(lower) ||
        (lower.contains('<html') &&
            (lower.contains('password') || lower.contains('sso.')))) {
      throw const LibraryException(
        LibraryErrorKind.authFailed,
        '智慧山体登录态已失效，请重新登录',
      );
    }

    var jsonText = trimmed;
    if (!jsonText.startsWith('{')) {
      final start = jsonText.indexOf('{');
      final end = jsonText.lastIndexOf('}');
      if (start == -1 || end <= start) {
        throw const LibraryException(
          LibraryErrorKind.parse,
          '图书馆接口返回格式异常',
        );
      }
      jsonText = jsonText.substring(start, end + 1);
    }

    final dynamic decoded;
    try {
      decoded = jsonDecode(jsonText);
    } catch (_) {
      throw const LibraryException(
        LibraryErrorKind.parse,
        '图书馆接口 JSON 解析失败',
      );
    }

    if (decoded is! Map) {
      throw const LibraryException(
        LibraryErrorKind.parse,
        '图书馆接口响应结构非对象',
      );
    }

    final map = Map<String, dynamic>.from(decoded);
    final code = map['code']?.toString().trim() ?? '';
    final msg = map['msg']?.toString().trim() ?? '';

    if (code != successCode) {
      if (_isAuthFailureMessage(msg, code)) {
        throw LibraryException(
          LibraryErrorKind.authFailed,
          msg.isNotEmpty ? msg : '智慧山体登录态已失效，请重新登录',
        );
      }
      throw LibraryException(
        LibraryErrorKind.parse,
        msg.isNotEmpty ? msg : '图书馆接口请求失败（$code）',
      );
    }

    return map;
  }

  static bool _isAuthFailureMessage(String msg, String code) {
    final lowerMsg = msg.toLowerCase();
    final lowerCode = code.toLowerCase();
    if (lowerCode == '401' || lowerCode == '403') return true;
    return msg.contains('未登录') ||
        msg.contains('登录失效') ||
        msg.contains('登录过期') ||
        msg.contains('请重新登录') ||
        msg.contains('未授权') ||
        msg.contains('认证') ||
        msg.contains('过期') ||
        lowerMsg.contains('token') ||
        lowerMsg.contains('ticket') ||
        lowerMsg.contains('unauthorized');
  }

  /// 解析热搜词列表（`rid=showHotSearch`）。
  static List<String> parseHotKeywords(Map<String, dynamic> json) {
    final data = json['data'];
    if (data is! List) return const [];
    final seen = <String>{};
    final result = <String>[];
    for (final entry in data) {
      if (entry is! Map) continue;
      final word = (entry['WORDS'] ?? entry['words'] ?? '').toString().trim();
      if (word.isNotEmpty && seen.add(word)) {
        result.add(word);
      }
    }
    return result;
  }

  /// 解析书目检索列表（`rid=getBookInfoByInput`）。
  static List<LibraryBookSummary> parseSearchResults(Map<String, dynamic> json) {
    final data = json['data'];
    if (data is! List) return const [];
    final results = <LibraryBookSummary>[];
    for (final entry in data) {
      if (entry is! Map) continue;
      final item = LibraryBookSummary.fromJson(Map<String, dynamic>.from(entry));
      if (item.title.isNotEmpty) {
        results.add(item);
      }
    }
    return results;
  }

  /// 解析 `showBookInfoByCallNo` 响应并精准匹配目标图书。
  ///
  /// 智慧山体后端会把同一分类号下的所有图书全部塞进 `data`，且 `basic` 硬取了
  /// `data[0]`，因此这里**绝对不**把 `basic` 当成目标书，而是严格在 `data` 列表中
  /// 按书名/作者/出版社匹配目标书的真实复本，并把其余不同书名条目归入 [LibraryBookDetail.relatedBooks]。
  static LibraryBookDetail parseBookDetail(
    Map<String, dynamic> json,
    LibraryBookSummary target,
  ) {
    final rawList = json['data'];
    final allCopies = <LibraryBookCopy>[];
    if (rawList is List) {
      for (final entry in rawList) {
        if (entry is! Map) continue;
        allCopies.add(LibraryBookCopy.fromJson(Map<String, dynamic>.from(entry)));
      }
    }

    final libStateMap = <String, String>{};
    final basic = json['basic'];
    if (basic is Map && basic['LIB_STATE'] is Map) {
      (basic['LIB_STATE'] as Map).forEach((k, v) {
        final key = k.toString().trim();
        final val = v.toString().trim();
        if (key.isNotEmpty && val.isNotEmpty) {
          libStateMap[key] = val;
        }
      });
    }

    final targetTitle = normalizeText(target.title);
    final targetCleanTitle = normalizeText(target.cleanTitle);
    final targetAuthor = normalizeText(target.author);
    final targetPublisher = normalizeText(target.publisher);

    // 三级精准匹配：
    // 1. 书名相等/前缀一致 + 作者或出版社匹配
    // 2. 书名完全相等（包含去校区尾注后的书名）
    // 3. 书名相互包含（长度至少 2 个字符，避免单字误命中）
    final tier1 = <LibraryBookCopy>[];
    final tier2 = <LibraryBookCopy>[];
    final tier3 = <LibraryBookCopy>[];

    for (final copy in allCopies) {
      final copyTitle = normalizeText(copy.title);
      final copyAuthor = normalizeText(copy.author);
      final copyPublisher = normalizeText(copy.publisher);
      if (copyTitle.isEmpty) continue;

      final exactTitle = copyTitle == targetTitle ||
          (targetCleanTitle.isNotEmpty && copyTitle == targetCleanTitle);
      final prefixTitle = exactTitle ||
          (targetCleanTitle.length >= 2 &&
              (copyTitle.startsWith(targetCleanTitle) ||
                  targetCleanTitle.startsWith(copyTitle)));
      final authorMatch = targetAuthor.isNotEmpty &&
          copyAuthor.isNotEmpty &&
          (copyAuthor == targetAuthor ||
              copyAuthor.contains(targetAuthor) ||
              targetAuthor.contains(copyAuthor));
      final publisherMatch = targetPublisher.isNotEmpty &&
          copyPublisher.isNotEmpty &&
          (copyPublisher == targetPublisher ||
              copyPublisher.contains(targetPublisher) ||
              targetPublisher.contains(copyPublisher));

      if (prefixTitle && (authorMatch || publisherMatch)) {
        tier1.add(copy);
      } else if (exactTitle) {
        tier2.add(copy);
      } else if (targetCleanTitle.length >= 2 &&
          copyTitle.length >= 2 &&
          (copyTitle.contains(targetCleanTitle) ||
              targetCleanTitle.contains(copyTitle))) {
        tier3.add(copy);
      }
    }

    final matched = tier1.isNotEmpty
        ? tier1
        : (tier2.isNotEmpty ? tier2 : tier3);

    LibraryBookCopy? primary;
    if (matched.isNotEmpty) {
      final sorted = List<LibraryBookCopy>.from(matched)
        ..sort((a, b) {
          final aHasIsbn = a.cleanIsbn.length >= 9 ? 1 : 0;
          final bHasIsbn = b.cleanIsbn.length >= 9 ? 1 : 0;
          if (aHasIsbn != bHasIsbn) return bHasIsbn.compareTo(aHasIsbn);
          return b.inDate.compareTo(a.inDate);
        });
      primary = sorted.first;
    }

    final matchedSet = matched.toSet();
    final seenRelated = <String>{};
    final related = <LibraryBookCopy>[];
    for (final copy in allCopies) {
      if (matchedSet.contains(copy)) continue;
      if (copy.title.trim().isEmpty) continue;
      final dedupKey =
          '${normalizeText(copy.title)}|${normalizeText(copy.author)}';
      if (seenRelated.add(dedupKey)) {
        related.add(copy);
        if (related.length >= maxRelatedBooks) break;
      }
    }

    return LibraryBookDetail(
      summary: target,
      matchedCopies: matched,
      primaryCopy: primary,
      relatedBooks: related,
      libStateMap: libStateMap,
    );
  }

  /// 解析借阅统计（`rid=showMyBorrowInfo`）。
  static BorrowSummary parseBorrowSummary(Map<String, dynamic> json) {
    return BorrowSummary.fromJson(json).copyWith(updatedAt: DateTime.now());
  }

  /// 解析借阅列表（`rid=showMyBorrowList`）。
  static ({List<BorrowRecord> records, String serverDate}) parseBorrowList(
    Map<String, dynamic> json, {
    required int state,
  }) {
    final serverDate = json['date']?.toString().trim() ?? '';
    final rawList = json['data'];
    if (rawList is! List) {
      return (records: const <BorrowRecord>[], serverDate: serverDate);
    }

    final records = <BorrowRecord>[];
    for (final entry in rawList) {
      if (entry is! Map) continue;
      records.add(
        BorrowRecord.fromJson(
          Map<String, dynamic>.from(entry),
          defaultReturned: state == 1,
        ),
      );
    }
    return (records: records, serverDate: serverDate);
  }

  /// 宽松文本规范化：去空白、转小写、统一全半角括号与常见标点。
  static String normalizeText(String raw) {
    return raw
        .toLowerCase()
        .replaceAll(RegExp(r'[\s\u3000]+'), '')
        .replaceAll('（', '(')
        .replaceAll('）', ')')
        .replaceAll('：', ':')
        .replaceAll('，', ',')
        .replaceAll('．', '.')
        .replaceAll('。', '.')
        .replaceAll('·', '')
        .replaceAll('—', '-')
        .replaceAll('－', '-');
  }
}
