import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:JWHelper/app/cache/json_file_cache_store.dart';
import 'package:JWHelper/features/library/domain/borrow_record.dart';
import 'package:JWHelper/features/library/domain/favorite_book.dart';
import 'package:JWHelper/features/library/domain/library_article.dart';
import 'package:JWHelper/features/library/domain/opac_book_enrichment.dart';

/// 本地缓存的借阅快照（按学号隔离）。
class BorrowCacheSnapshot {
  const BorrowCacheSnapshot({
    required this.summary,
    this.currentRecords = const [],
    this.historyRecords = const [],
  });

  final BorrowSummary summary;
  final List<BorrowRecord> currentRecords;
  final List<BorrowRecord> historyRecords;
}

/// 图书馆本地轻量缓存（搜索历史、热搜词、借阅快照）。
class LibraryCacheStore {
  const LibraryCacheStore({
    JsonFileCacheStore fileStore = JsonFileCacheStore.instance,
  }) : _fileStore = fileStore; // ignore: prefer_initializing_formals

  final JsonFileCacheStore _fileStore;

  static const String _searchHistoryKey = 'library_search_history_v1';
  static const String _hotKeywordsKey = 'library_hot_keywords_v1';
  static const String _borrowPrefix = 'library_borrow_snapshot_v1_';
  static const String _articlesPrefix = 'library_articles_v1_';
  static const String _seenArticleIdsKey = 'library_seen_article_ids_v1';
  static const String _readArticleIdsKey = 'library_read_article_ids_v1';
  static const String _knownIsbnIndexKey = 'library_known_isbn_index_v1';
  static const String _favoritesPrefix = 'library_favorites_v1_';
  static const String _loanRankKey = 'library_opac_loan_rank_v1';
  static const String guestAccountKey = '__guest__';
  static const int maxHistoryCount = 12;
  static const int maxCachedArticlesPerCategory = 40;
  static const int maxStoredArticleIds = 240;
  static const int maxKnownIsbnEntries = 150;
  static const int maxLoanRankEntries = 50;

  String _borrowKey(String username) => '$_borrowPrefix${username.trim()}';

  String _favoritesKey(String accountKey) {
    final trimmed = accountKey.trim();
    return '$_favoritesPrefix${trimmed.isEmpty ? guestAccountKey : trimmed}';
  }

  Future<List<String>> readSearchHistory() async {
    final prefs = await SharedPreferences.getInstance();
    return List<String>.from(prefs.getStringList(_searchHistoryKey) ?? const []);
  }

  Future<List<String>> addSearchHistory(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return readSearchHistory();

    final prefs = await SharedPreferences.getInstance();
    final existing = List<String>.from(
      prefs.getStringList(_searchHistoryKey) ?? const [],
    );
    existing.removeWhere((item) => item == trimmed);
    existing.insert(0, trimmed);
    if (existing.length > maxHistoryCount) {
      existing.removeRange(maxHistoryCount, existing.length);
    }
    await prefs.setStringList(_searchHistoryKey, existing);
    return existing;
  }

  Future<List<String>> removeSearchHistory(String query) async {
    final prefs = await SharedPreferences.getInstance();
    final existing = List<String>.from(
      prefs.getStringList(_searchHistoryKey) ?? const [],
    );
    existing.removeWhere((item) => item == query);
    await prefs.setStringList(_searchHistoryKey, existing);
    return existing;
  }

  Future<void> clearSearchHistory() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_searchHistoryKey);
  }

  Future<List<String>> readHotKeywords() async {
    final prefs = await SharedPreferences.getInstance();
    return List<String>.from(prefs.getStringList(_hotKeywordsKey) ?? const []);
  }

  Future<void> saveHotKeywords(List<String> keywords) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_hotKeywordsKey, keywords);
  }

  Future<BorrowCacheSnapshot?> readBorrowSnapshot(String username) async {
    final trimmedUser = username.trim();
    if (trimmedUser.isEmpty) return null;

    final raw = await _fileStore.readString(_borrowKey(trimmedUser));
    if (raw == null || raw.isEmpty) return null;

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final summaryMap = decoded['summary'];
      final currentList = decoded['current'];
      final historyList = decoded['history'];

      final summary = summaryMap is Map
          ? BorrowSummary.fromJson(Map<String, dynamic>.from(summaryMap))
          : const BorrowSummary();

      final current = <BorrowRecord>[];
      if (currentList is List) {
        for (final entry in currentList) {
          if (entry is Map) {
            current.add(
              BorrowRecord.fromJson(
                Map<String, dynamic>.from(entry),
                defaultReturned: false,
              ),
            );
          }
        }
      }

      final history = <BorrowRecord>[];
      if (historyList is List) {
        for (final entry in historyList) {
          if (entry is Map) {
            history.add(
              BorrowRecord.fromJson(
                Map<String, dynamic>.from(entry),
                defaultReturned: true,
              ),
            );
          }
        }
      }

      return BorrowCacheSnapshot(
        summary: summary,
        currentRecords: current,
        historyRecords: history,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> saveBorrowSnapshot(
    String username, {
    required BorrowSummary summary,
    required List<BorrowRecord> current,
    required List<BorrowRecord> history,
  }) async {
    final trimmedUser = username.trim();
    if (trimmedUser.isEmpty) return;

    final payload = jsonEncode({
      'summary': summary.toJson(),
      'current': current.map((e) => e.toJson()).toList(growable: false),
      'history': history.map((e) => e.toJson()).toList(growable: false),
    });
    await _fileStore.writeString(_borrowKey(trimmedUser), payload);
  }

  Future<void> clearBorrowSnapshot(String username) async {
    final trimmedUser = username.trim();
    if (trimmedUser.isEmpty) return;
    await _fileStore.remove(_borrowKey(trimmedUser));
  }

  Future<List<LibraryArticle>> readArticles(
    LibraryArticleCategory category,
  ) async {
    final raw = await _fileStore.readString('$_articlesPrefix${category.name}');
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final items = <LibraryArticle>[];
      for (final entry in decoded) {
        if (entry is Map) {
          final article = LibraryArticle.fromJson(
            Map<String, dynamic>.from(entry),
            fallbackCategory: category,
          );
          if (article.id.isNotEmpty && article.title.isNotEmpty) {
            items.add(article);
          }
        }
      }
      return items;
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveArticles(
    LibraryArticleCategory category,
    List<LibraryArticle> articles,
  ) async {
    final trimmed = articles.take(maxCachedArticlesPerCategory).toList();
    final payload = jsonEncode(
      trimmed.map((e) => e.toJson()).toList(growable: false),
    );
    await _fileStore.writeString('$_articlesPrefix${category.name}', payload);
  }

  Future<Set<String>> readSeenArticleIds() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_seenArticleIdsKey) ?? const []).toSet();
  }

  Future<void> saveSeenArticleIds(Set<String> ids) async {
    final prefs = await SharedPreferences.getInstance();
    final list = ids.toList(growable: false);
    final bounded = list.length > maxStoredArticleIds
        ? list.sublist(list.length - maxStoredArticleIds)
        : list;
    await prefs.setStringList(_seenArticleIdsKey, bounded);
  }

  Future<Set<String>> readReadArticleIds() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_readArticleIdsKey) ?? const []).toSet();
  }

  Future<void> saveReadArticleIds(Set<String> ids) async {
    final prefs = await SharedPreferences.getInstance();
    final list = ids.toList(growable: false);
    final bounded = list.length > maxStoredArticleIds
        ? list.sublist(list.length - maxStoredArticleIds)
        : list;
    await prefs.setStringList(_readArticleIdsKey, bounded);
  }

  /// 读取持久化的书目 -> ISBN 索引（按插入顺序维护 LRU）。
  Future<Map<String, String>> readKnownIsbnIndex() async {
    final raw = await _fileStore.readString(_knownIsbnIndexKey);
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      final result = <String, String>{};
      decoded.forEach((k, v) {
        final key = k.toString();
        final value = v?.toString().trim() ?? '';
        if (key.isNotEmpty && value.isNotEmpty) {
          result[key] = value;
        }
      });
      return result;
    } catch (_) {
      return const {};
    }
  }

  /// 保存书目 -> ISBN 索引，超出 [maxKnownIsbnEntries] 时淘汰最早条目。
  Future<void> saveKnownIsbnIndex(Map<String, String> index) async {
    if (index.isEmpty) {
      await _fileStore.remove(_knownIsbnIndexKey);
      return;
    }
    final entries = index.entries.toList(growable: false);
    final bounded = entries.length > maxKnownIsbnEntries
        ? Map<String, String>.fromEntries(
            entries.sublist(entries.length - maxKnownIsbnEntries),
          )
        : index;
    await _fileStore.writeString(_knownIsbnIndexKey, jsonEncode(bounded));
  }

  /// 读取按账号隔离的收藏图书列表（未登录时使用 `__guest__` 桶）。
  ///
  /// 若已登录账号桶尚为空且 `__guest__` 桶存在收藏，自动合并迁移以免丢失游客期收藏。
  Future<List<FavoriteBook>> readFavorites(String accountKey) async {
    final key = _favoritesKey(accountKey);
    var raw = await _fileStore.readString(key, persistent: true);
    if ((raw == null || raw.isEmpty) &&
        accountKey.trim().isNotEmpty &&
        key != _favoritesKey(guestAccountKey)) {
      final guestRaw = await _fileStore.readString(
        _favoritesKey(guestAccountKey),
        persistent: true,
      );
      if (guestRaw != null && guestRaw.isNotEmpty) {
        raw = guestRaw;
        await _fileStore.writeString(key, guestRaw, persistent: true);
      }
    }
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final items = <FavoriteBook>[];
      for (final entry in decoded) {
        if (entry is Map) {
          final fav = FavoriteBook.fromJson(Map<String, dynamic>.from(entry));
          if (fav.id.isNotEmpty && fav.title.isNotEmpty) {
            items.add(fav);
          }
        }
      }
      return items;
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveFavorites(
    String accountKey,
    List<FavoriteBook> items,
  ) async {
    final key = _favoritesKey(accountKey);
    if (items.isEmpty) {
      await _fileStore.remove(key, persistent: true);
      return;
    }
    final payload = jsonEncode(
      items.map((e) => e.toJson()).toList(growable: false),
    );
    await _fileStore.writeString(key, payload, persistent: true);
  }

  /// 读取本地缓存的 OPAC 馆藏热门借阅榜。
  Future<List<OpacLoanRankEntry>> readLoanRank() async {
    final raw = await _fileStore.readString(_loanRankKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final items = <OpacLoanRankEntry>[];
      for (final entry in decoded) {
        if (entry is Map) {
          final parsed =
              OpacLoanRankEntry.fromJson(Map<String, dynamic>.from(entry));
          if (parsed.bookrecno.isNotEmpty && parsed.title.isNotEmpty) {
            items.add(parsed);
          }
        }
      }
      return items;
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveLoanRank(List<OpacLoanRankEntry> items) async {
    final bounded = items.take(maxLoanRankEntries).toList(growable: false);
    if (bounded.isEmpty) return;
    await _fileStore.writeString(
      _loanRankKey,
      jsonEncode(bounded.map((e) => e.toJson()).toList(growable: false)),
    );
  }
}
