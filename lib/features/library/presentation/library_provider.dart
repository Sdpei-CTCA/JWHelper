import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:JWHelper/features/attendance/presentation/attendance_provider.dart';
import 'package:JWHelper/features/library/data/book_cover_service.dart';
import 'package:JWHelper/features/library/data/cplus_library_source.dart';
import 'package:JWHelper/features/library/data/library_cache_store.dart';
import 'package:JWHelper/features/library/data/library_source.dart';
import 'package:JWHelper/features/library/data/opac_api_source.dart';
import 'package:JWHelper/features/library/data/tsg_portal_source.dart';
import 'package:JWHelper/features/library/domain/borrow_record.dart';
import 'package:JWHelper/features/library/domain/favorite_book.dart';
import 'package:JWHelper/features/library/domain/library_article.dart';
import 'package:JWHelper/features/library/domain/library_book.dart';
import 'package:JWHelper/features/library/domain/library_recommendation_engine.dart';
import 'package:JWHelper/features/library/domain/opac_book_enrichment.dart';
import 'package:JWHelper/features/library/domain/recommended_book.dart';
import 'package:JWHelper/infrastructure/notifications/notification_service.dart';

part 'library_provider_articles.dart';
part 'library_provider_favorites.dart';
part 'library_provider_borrow.dart';

/// 图书馆查书、个人借阅、ISBN 自动封面与官网动态/读者服务状态管理。
///
/// - 个人查书/借阅复用智慧山体 SSO（[AttendanceProvider]），按需懒加载；
/// - 馆务动态与读者服务来自公开 HTTPS 官网，每次进入图书馆都会检测新动态（仅页内提示，不发系统通知）；
/// - 封面按 ISBN 多源 HTTPS 获取并支持闲置自动清理与设置开关。
class LibraryProvider with ChangeNotifier {
  LibraryProvider({
    LibrarySource? source,
    LibraryCacheStore? store,
    TsgPortalSource? portalSource,
    BookCoverService? coverService,
    OpacApiSource? opacSource,
  })  : _source = source ?? CplusLibrarySource(),
        _store = store ?? const LibraryCacheStore(),
        _portalSource = portalSource ?? HttpTsgPortalSource(),
        _coverService = coverService ?? BookCoverService(),
        _opacSource = opacSource ?? HttpOpacApiSource();

  static const int searchPageSize = 15;
  static const int borrowPageSize = 15;
  static const int _maxDetailCacheEntries = 20;
  static const int _maxOpacCacheEntries = 48;
  static const int _maxKnownIsbnEntries = LibraryCacheStore.maxKnownIsbnEntries;
  static const int _maxArticleDetailCacheEntries = 10;
  static const int _maxPrefetchCallNoConcurrency = 2;

  final LibrarySource _source;
  final LibraryCacheStore _store;
  final TsgPortalSource _portalSource;
  final BookCoverService _coverService;
  final OpacApiSource _opacSource;

  AttendanceProvider? _auth;
  String _username = '';
  bool _hasAttachedAuth = false;
  bool _initialized = false;
  bool _initializing = false;
  bool _disposed = false;

  // 封面自动获取开关与已知 ISBN 索引
  bool _autoFetchCovers = true;
  final LinkedHashMap<String, String> _knownIsbnIndex = LinkedHashMap();
  bool _isbnIndexLoaded = false;
  Timer? _isbnPersistTimer;

  // 馆务动态 & 读者服务状态
  List<LibraryArticle> _newsArticles = const [];
  List<LibraryArticle> _serviceArticles = const [];
  Set<String> _seenArticleIds = <String>{};
  Set<String> _readArticleIds = <String>{};
  bool _articlesCacheLoaded = false;
  bool _isCheckingArticles = false;
  String? _articlesError;
  final LinkedHashMap<String, LibraryArticleDetail> _articleDetailCache =
      LinkedHashMap();

  // 搜索状态
  List<String> _hotKeywords = const [];
  List<String> _searchHistory = const [];
  String _currentQuery = '';
  int _searchType = 1;
  List<LibraryBookSummary> _searchResults = const [];
  bool _isSearching = false;
  bool _isLoadingMoreSearch = false;
  bool _hasMoreSearch = false;
  int _searchPage = 0;
  int _searchSeq = 0;
  String? _searchError;
  LibraryErrorKind? _searchErrorKind;

  // 详情内存缓存（LRU）与 OPAC 公开接口增强缓存
  final LinkedHashMap<String, LibraryBookDetail> _detailCache = LinkedHashMap();
  final LinkedHashMap<String, OpacBookEnrichment> _opacCache = LinkedHashMap();
  int _bgSessionSeq = 0;

  // 图书收藏书架状态
  List<FavoriteBook> _favorites = const [];
  bool _favoritesLoaded = false;
  bool _isRefreshingFavoriteHoldings = false;

  // OPAC 馆藏热门借阅榜 & 5 本个性化推荐状态
  List<OpacLoanRankEntry> _loanRankBooks = const [];
  bool _isLoadingLoanRank = false;
  List<RecommendedBook> _recommendations = const [];
  bool _isLoadingRecommendations = false;
  bool _recommendationsDirty = true;
  int _recommendationBatchOffset = 0;
  List<RecommendationCandidate> _cachedRecCandidates = const [];

  // 借阅状态
  BorrowSummary _borrowSummary = const BorrowSummary();
  List<BorrowRecord> _currentBorrows = const [];
  List<BorrowRecord> _historyBorrows = const [];
  bool _borrowHasLoaded = false;
  bool _historyHasLoaded = false;
  bool _isLoadingBorrow = false;
  bool _isLoadingHistory = false;
  bool _isLoadingMoreCurrent = false;
  bool _isLoadingMoreHistory = false;
  bool _hasMoreCurrent = false;
  bool _hasMoreHistory = false;
  int _currentBorrowPage = 0;
  int _historyBorrowPage = 0;
  String? _borrowError;
  LibraryErrorKind? _borrowErrorKind;

  bool get hasCredentials => _auth?.hasSavedCredentials ?? false;
  bool get isInitialized => _initialized;
  bool get autoFetchCovers => _autoFetchCovers;

  List<LibraryArticle> get newsArticles => _newsArticles;
  List<LibraryArticle> get serviceArticles => _serviceArticles;
  int get newNewsCount => _newsArticles.where((e) => e.isNew).length;
  int get newServiceCount => _serviceArticles.where((e) => e.isNew).length;
  int get totalNewArticlesCount => newNewsCount + newServiceCount;
  bool get isCheckingArticles => _isCheckingArticles;
  String? get articlesError => _articlesError;

  List<String> get hotKeywords => _hotKeywords;
  List<String> get searchHistory => _searchHistory;
  String get currentQuery => _currentQuery;
  int get searchType => _searchType;
  List<LibraryBookSummary> get searchResults => _searchResults;
  bool get isSearching => _isSearching;
  bool get isLoadingMoreSearch => _isLoadingMoreSearch;
  bool get hasMoreSearch => _hasMoreSearch;
  String? get searchError => _searchError;
  LibraryErrorKind? get searchErrorKind => _searchErrorKind;

  List<FavoriteBook> get favorites => _favorites;
  bool get isRefreshingFavoriteHoldings => _isRefreshingFavoriteHoldings;
  List<OpacLoanRankEntry> get loanRankBooks => _loanRankBooks;
  bool get isLoadingLoanRank => _isLoadingLoanRank;
  List<RecommendedBook> get recommendations => _recommendations;
  bool get isLoadingRecommendations => _isLoadingRecommendations;
  bool get hasPersonalRecommendationSignals =>
      _favorites.isNotEmpty ||
      _currentBorrows.isNotEmpty ||
      _historyBorrows.isNotEmpty;
  String get recommendationSourceLabel => hasPersonalRecommendationSignals
      ? '结合你的收藏与借阅偏好精选 5 本馆藏'
      : '馆藏热门借阅精选（收藏图书后可定制推荐）';

  List<FavoriteBook> favoritesByStatus(ReadingStatus status) {
    return _favorites
        .where((e) => e.status == status)
        .toList(growable: false);
  }

  FavoriteBook? findFavorite(LibraryBookSummary book) {
    final targetId = book.stableKey;
    final recno = book.bookrecno.trim();
    final cleanTitle = book.cleanTitle.toLowerCase();
    for (final fav in _favorites) {
      if (fav.id == targetId) return fav;
      if (recno.isNotEmpty && fav.bookrecno.trim() == recno) return fav;
      if (cleanTitle.isNotEmpty &&
          fav.title.trim().toLowerCase() == cleanTitle) {
        return fav;
      }
    }
    return null;
  }

  bool isFavorite(LibraryBookSummary book) => findFavorite(book) != null;

  /// 读取已缓存的 OPAC 完整索书号与实时在馆数据（不发起网络请求）。
  OpacBookEnrichment? cachedOpacEnrichmentFor(LibraryBookSummary book) {
    var recno = book.bookrecno.trim();
    if (recno.isEmpty) {
      recno = _detailCache[_detailKey(book)]?.primaryCopy?.propNo.trim() ?? '';
    }
    if (recno.isEmpty) {
      recno = findFavorite(book)?.bookrecno.trim() ?? '';
    }
    if (recno.isEmpty) return null;
    return _opacCache[recno];
  }

  BorrowSummary get borrowSummary => _borrowSummary;
  List<BorrowRecord> get currentBorrows => _currentBorrows;
  List<BorrowRecord> get historyBorrows => _historyBorrows;
  bool get borrowHasLoaded => _borrowHasLoaded;
  bool get historyHasLoaded => _historyHasLoaded;
  bool get isLoadingBorrow => _isLoadingBorrow;
  bool get isLoadingHistory => _isLoadingHistory;
  bool get isLoadingMoreCurrent => _isLoadingMoreCurrent;
  bool get isLoadingMoreHistory => _isLoadingMoreHistory;
  bool get hasMoreCurrent => _hasMoreCurrent;
  bool get hasMoreHistory => _hasMoreHistory;
  String? get borrowError => _borrowError;
  LibraryErrorKind? get borrowErrorKind => _borrowErrorKind;

  /// 由 `ChangeNotifierProxyProvider` 绑定智慧山体统一认证状态。
  ///
  /// 切换账号时立即清空上一个账号的借阅数据与详情缓存，不主动发网络请求。
  void attachAuth(AttendanceProvider auth) {
    _auth = auth;
    final nextUsername = auth.savedUsername.trim();
    if (_hasAttachedAuth && nextUsername != _username) {
      _resetUserScopedState();
      _initialized = false;
    }
    _username = nextUsername;
    _hasAttachedAuth = true;
  }

  void _resetUserScopedState() {
    _borrowSummary = const BorrowSummary();
    _currentBorrows = const [];
    _historyBorrows = const [];
    _borrowHasLoaded = false;
    _historyHasLoaded = false;
    _currentBorrowPage = 0;
    _historyBorrowPage = 0;
    _hasMoreCurrent = false;
    _hasMoreHistory = false;
    _borrowError = null;
    _borrowErrorKind = null;
    _searchError = null;
    _searchErrorKind = null;
    _detailCache.clear();
    _opacCache.clear();
    _favorites = const [];
    _favoritesLoaded = false;
    _recommendations = const [];
    _cachedRecCandidates = const [];
    _recommendationsDirty = true;
    _recommendationBatchOffset = 0;
    final source = _source;
    if (source is CplusLibrarySource) {
      source.clearCallNoCache();
    }
    _opacSource.clearMemoryCache();
    _notify();
  }

  /// 响应内存压力、退后台或关闭图书馆时回收内存缓存。
  void trimMemory({bool aggressive = false}) {
    if (_disposed) return;
    _articleDetailCache.clear();
    _coverService.trimMemory(aggressive: aggressive);
    if (aggressive) {
      _detailCache.clear();
      _opacCache.clear();
      _opacSource.clearMemoryCache();
      final source = _source;
      if (source is CplusLibrarySource) {
        source.clearCallNoCache();
      }
      return;
    }
    while (_detailCache.length > 6) {
      _detailCache.remove(_detailCache.keys.first);
    }
    while (_opacCache.length > 20) {
      _opacCache.remove(_opacCache.keys.first);
    }
  }

  /// 更新「图书封面自动获取」设置开关；关闭时立即清空内存与磁盘封面缓存。
  Future<void> setAutoFetchCovers(bool enabled) async {
    await BookCoverService.saveAutoCoverEnabled(enabled);
    _autoFetchCovers = enabled;
    if (!enabled) {
      await _coverService.clearAll();
    }
    _notify();
  }

  /// 按 ISBN / OPAC `bookrecno` 获取封面图片字节（受 [autoFetchCovers] 开关控制）。
  Future<Uint8List?> loadBookCover(
    String rawIsbn, {
    String bookrecno = '',
  }) {
    return _coverService.fetchCoverByIsbn(
      rawIsbn,
      bookrecno: bookrecno,
      enabled: _autoFetchCovers,
    );
  }

  /// 查询某本书是否在本次会话详情解析或 OPAC 编目中提取过精准 ISBN。
  String? knownIsbnFor(LibraryBookSummary book) {
    if (book.isbn.trim().isNotEmpty) {
      final direct = BookCoverService.normalizeIsbn(book.isbn);
      if (direct.isNotEmpty) return direct;
    }
    final cached = _knownIsbnIndex[_detailKey(book)];
    if (cached != null && cached.isNotEmpty) return cached;
    final opac = cachedOpacEnrichmentFor(book);
    final opacIsbn = opac?.biblio?.isbn ?? '';
    if (opacIsbn.isNotEmpty) {
      final norm = BookCoverService.normalizeIsbn(opacIsbn);
      if (norm.isNotEmpty) return norm;
    }
    return null;
  }

  void _recordKnownIsbn(
    LibraryBookSummary book,
    String isbn, {
    bool schedulePersist = true,
  }) {
    final cleaned = BookCoverService.normalizeIsbn(isbn);
    if (cleaned.isEmpty) return;
    final key = _detailKey(book);
    if (_knownIsbnIndex[key] == cleaned) return;
    _knownIsbnIndex.remove(key);
    _knownIsbnIndex[key] = cleaned;
    while (_knownIsbnIndex.length > _maxKnownIsbnEntries) {
      _knownIsbnIndex.remove(_knownIsbnIndex.keys.first);
    }
    if (schedulePersist) {
      _scheduleIsbnIndexPersist();
    }
  }

  void _scheduleIsbnIndexPersist() {
    _isbnPersistTimer?.cancel();
    _isbnPersistTimer = Timer(const Duration(milliseconds: 600), () {
      unawaited(_store.saveKnownIsbnIndex(_knownIsbnIndex));
    });
  }

  /// 每次打开图书馆页面时调用：
  /// 1. 重置上次残留的搜索状态，确保始终回到主页；
  /// 2. 清理闲置超期封面并刷新最近使用时间；
  /// 3. 同步封面开关最新状态；
  /// 4. 初始化搜索历史/热搜/借阅缓存；
  /// 5. 每次都检测「馆务动态」与「读者服务」是否有新动态（仅页内提示，不发系统通知）。
  Future<void> onLibraryOpened({String preferredCampus = ''}) async {
    if (_disposed) return;
    _bgSessionSeq++;
    clearSearch();
    unawaited(_refreshCoverPreferencesAndCleanup());
    await ensureInitialized();
    unawaited(checkLibraryArticles());
    unawaited(loadLoanRank());
    unawaited(refreshRecommendations(preferredCampus: preferredCampus));
  }

  /// 退出图书馆页面时调用：立刻中止进行中的搜索/预取、清空搜索状态并温和回收内存。
  ///
  /// 注意：在 `State.dispose()` 中调用，绝不同步触发 `notifyListeners()`。
  void onLibraryClosed() {
    _bgSessionSeq++;
    clearSearch(notify: false);
    trimMemory(aggressive: false);
  }

  Future<void> _refreshCoverPreferencesAndCleanup() async {
    try {
      await BookCoverService.pruneCoversIfInactive();
      await BookCoverService.markLibraryUsed();
      final enabled = await BookCoverService.readAutoCoverEnabled();
      if (_disposed) return;
      if (_autoFetchCovers != enabled) {
        _autoFetchCovers = enabled;
        _notify();
      }
    } catch (_) {}
  }

  /// 进入图书馆页面时懒初始化：读本地缓存，若有凭据则静默刷新热搜词与借阅概览。
  Future<void> ensureInitialized() async {
    if (_disposed || _initializing) return;

    final auth = _auth;
    if (auth == null) {
      await _loadArticlesCacheIfNeeded();
      await _loadFavoritesIfNeeded();
      if (_loanRankBooks.isEmpty) {
        _loanRankBooks = await _store.readLoanRank();
      }
      _notify();
      return;
    }

    await auth.ensureLoaded();
    final activeUser = auth.savedUsername.trim();
    if (_initialized && activeUser == _username) {
      await _loadFavoritesIfNeeded();
      return;
    }

    _initializing = true;
    try {
      if (activeUser != _username) {
        _resetUserScopedState();
        _username = activeUser;
      }

      await _loadArticlesCacheIfNeeded();

      final cachedResults = await Future.wait([
        _store.readSearchHistory(),
        _store.readHotKeywords(),
        BookCoverService.readAutoCoverEnabled(),
        _store.readFavorites(activeUser),
        _store.readLoanRank(),
        if (!_isbnIndexLoaded) _store.readKnownIsbnIndex(),
        if (activeUser.isNotEmpty) _store.readBorrowSnapshot(activeUser),
      ]);

      var idx = 0;
      _searchHistory = cachedResults[idx++] as List<String>;
      _hotKeywords = cachedResults[idx++] as List<String>;
      _autoFetchCovers = cachedResults[idx++] as bool;
      _favorites = cachedResults[idx++] as List<FavoriteBook>;
      _favoritesLoaded = true;
      final cachedRank = cachedResults[idx++] as List<OpacLoanRankEntry>;
      if (cachedRank.isNotEmpty && _loanRankBooks.isEmpty) {
        _loanRankBooks = cachedRank;
      }
      if (!_isbnIndexLoaded) {
        final persistedIsbns = cachedResults[idx++] as Map<String, String>;
        _isbnIndexLoaded = true;
        persistedIsbns.forEach((k, v) {
          _knownIsbnIndex.putIfAbsent(k, () => v);
        });
      }
      if (activeUser.isNotEmpty && idx < cachedResults.length) {
        final snapshot = cachedResults[idx] as BorrowCacheSnapshot?;
        if (snapshot != null) {
          _borrowSummary = snapshot.summary;
          _currentBorrows = snapshot.currentRecords;
          _historyBorrows = snapshot.historyRecords;
          _borrowHasLoaded = true;
        }
      }

      _initialized = true;
      _notify();

      if (auth.hasSavedCredentials) {
        unawaited(refreshHotKeywords());
        unawaited(refreshBorrow(silent: _borrowHasLoaded));
      } else {
        _borrowErrorKind = LibraryErrorKind.notConfigured;
        _borrowError = '绑定智慧山体账号后可同步个人借阅与到期提醒';
        _notify();
      }
    } finally {
      _initializing = false;
    }
  }

  /// 刷新热门搜索词（失败时静默保留缓存或默认状态）。
  Future<void> refreshHotKeywords() async {
    if (_disposed || !hasCredentials) return;
    try {
      final words = await _withAuthRetry(() => _source.fetchHotKeywords());
      if (_disposed) return;
      if (words.isNotEmpty) {
        _hotKeywords = words;
        unawaited(_store.saveHotKeywords(words));
        _notify();
      }
    } catch (e) {
      debugPrint('Library hot keywords fetch failed: $e');
    }
  }

  /// 按关键词搜索图书，自动写入本地搜索历史。
  Future<void> search(String keyword, {int? type}) async {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) {
      clearSearch();
      return;
    }

    final seq = ++_searchSeq;
    _currentQuery = trimmed;
    if (type != null) _searchType = type;
    _isSearching = true;
    _isLoadingMoreSearch = false;
    _searchError = null;
    _searchErrorKind = null;
    _searchResults = const [];
    _searchPage = 0;
    _hasMoreSearch = false;
    _notify();

    _searchHistory = await _store.addSearchHistory(trimmed);
    _notify();

    try {
      final results = await _withAuthRetry(
        () => _source.searchBooks(
          keyword: trimmed,
          type: _searchType,
          page: 1,
          pageCount: searchPageSize,
        ),
      );
      if (_disposed || seq != _searchSeq) return;
      _searchResults = results;
      _searchPage = 1;
      _hasMoreSearch = results.length >= searchPageSize;
      _searchError = null;
      _searchErrorKind = null;
      if (results.isNotEmpty && _autoFetchCovers) {
        unawaited(_prefetchIsbnsForBooks(results, seq));
      }
    } on LibraryException catch (e) {
      if (_disposed || seq != _searchSeq) return;
      _searchErrorKind = e.kind;
      _searchError = e.message;
    } catch (e) {
      if (_disposed || seq != _searchSeq) return;
      _searchErrorKind = LibraryErrorKind.network;
      _searchError = '检索图书失败：$e';
    } finally {
      if (!_disposed && seq == _searchSeq) {
        _isSearching = false;
        _notify();
      }
    }
  }

  /// 加载下一页检索结果。
  Future<void> loadMoreSearchResults() async {
    if (_disposed ||
        _isSearching ||
        _isLoadingMoreSearch ||
        !_hasMoreSearch ||
        _currentQuery.isEmpty) {
      return;
    }

    final seq = _searchSeq;
    final nextPage = _searchPage + 1;
    _isLoadingMoreSearch = true;
    _notify();

    try {
      final more = await _withAuthRetry(
        () => _source.searchBooks(
          keyword: _currentQuery,
          type: _searchType,
          page: nextPage,
          pageCount: searchPageSize,
        ),
      );
      if (_disposed || seq != _searchSeq) return;
      if (more.isNotEmpty) {
        _searchResults = [..._searchResults, ...more];
        _searchPage = nextPage;
        if (_autoFetchCovers) {
          unawaited(_prefetchIsbnsForBooks(more, seq));
        }
      }
      _hasMoreSearch = more.length >= searchPageSize;
    } catch (e) {
      debugPrint('Library load more search failed: $e');
    } finally {
      if (!_disposed && seq == _searchSeq) {
        _isLoadingMoreSearch = false;
        _notify();
      }
    }
  }

  /// 搜索列表后台按 `callNo` 分组去重预取 ISBN，并批量向 `dataesb` 预查封面链接。
  ///
  /// - 同一分类号的多本书共用一次 `showBookInfoByCallNo` 原始响应（由 [CplusLibrarySource] 缓存）；
  /// - 若用户开启新搜索或退出图书馆（`seq != _searchSeq`），立刻中止后续分组。
  Future<void> _prefetchIsbnsForBooks(
    List<LibraryBookSummary> books,
    int seq,
  ) async {
    if (_disposed || !_autoFetchCovers || !hasCredentials || books.isEmpty) {
      return;
    }

    // 已有本地 ISBN 的书直接先做一次批量 dataesb 元数据预查
    final existingIsbns = <String>[];
    final groups = <String, List<LibraryBookSummary>>{};
    for (final book in books) {
      final known = knownIsbnFor(book);
      if (known != null) {
        existingIsbns.add(known);
        continue;
      }
      final callNo = book.callNo.trim();
      if (callNo.isEmpty) continue;
      groups.putIfAbsent(callNo, () => []).add(book);
    }

    if (existingIsbns.isNotEmpty) {
      unawaited(
        _coverService.prefetchMetadataForIsbns(
          existingIsbns,
          enabled: _autoFetchCovers,
        ),
      );
    }

    if (groups.isEmpty) return;

    final groupList = groups.values.toList(growable: false);
    var nextIndex = 0;

    Future<void> worker() async {
      while (true) {
        if (_disposed || seq != _searchSeq || !_autoFetchCovers) return;
        if (nextIndex >= groupList.length) return;
        final group = groupList[nextIndex++];
        final newlyFound = <String>[];

        for (final book in group) {
          if (_disposed || seq != _searchSeq || !_autoFetchCovers) return;
          try {
            final detail = await _loadBookDetailInternal(book);
            final isbn = BookCoverService.normalizeIsbn(detail.effectiveIsbn);
            if (isbn.isNotEmpty) {
              _recordKnownIsbn(book, isbn, schedulePersist: false);
              newlyFound.add(isbn);
            }
          } catch (e) {
            debugPrint('Library ISBN prefetch failed (${book.callNo}): $e');
            // 同分类号首次请求失败则直接跳过该组剩余书目
            break;
          }
        }

        if (_disposed || seq != _searchSeq || !_autoFetchCovers) return;
        if (newlyFound.isNotEmpty) {
          _scheduleIsbnIndexPersist();
          unawaited(
            _coverService.prefetchMetadataForIsbns(
              newlyFound,
              enabled: _autoFetchCovers,
            ),
          );
          _notify();
        }
      }
    }

    final workerCount = groupList.length < _maxPrefetchCallNoConcurrency
        ? groupList.length
        : _maxPrefetchCallNoConcurrency;
    await Future.wait(List.generate(workerCount, (_) => worker()));
  }

  /// 清空当前检索回到热搜/历史态。
  void clearSearch({bool notify = true}) {
    _searchSeq++;
    _currentQuery = '';
    _searchResults = const [];
    _searchError = null;
    _searchErrorKind = null;
    _isSearching = false;
    _isLoadingMoreSearch = false;
    _hasMoreSearch = false;
    _searchPage = 0;
    if (notify) {
      _notify();
    }
  }

  Future<void> removeHistoryItem(String query) async {
    _searchHistory = await _store.removeSearchHistory(query);
    _notify();
  }

  Future<void> clearHistory() async {
    await _store.clearSearchHistory();
    _searchHistory = const [];
    _notify();
  }

  String _detailKey(LibraryBookSummary summary) =>
      '${summary.callNo}|${summary.title}|${summary.publisher}';

  Future<LibraryBookDetail> _loadBookDetailInternal(
    LibraryBookSummary summary, {
    bool forceRefresh = false,
  }) async {
    final key = _detailKey(summary);
    if (!forceRefresh) {
      final cached = _detailCache.remove(key);
      if (cached != null) {
        _detailCache[key] = cached;
        return cached;
      }
    }

    // 若书目自带 OPAC bookrecno，且当前未绑定智慧山体账号或缺少分类号（例如热门借阅榜条目），
    // 直接走 OPAC 公开接口构建原生详情，免登录即可完整阅读简介与实时在馆复本。
    final recno = summary.bookrecno.trim();
    if (recno.isNotEmpty && (!hasCredentials || summary.callNo.trim().isEmpty)) {
      final enrichment = await loadOpacEnrichment(
        recno,
        includeBiblio: true,
        forceRefresh: forceRefresh,
      );
      if (enrichment != null) {
        final bib = enrichment.biblio;
        final copy = LibraryBookCopy(
          title: bib?.title.isNotEmpty == true ? bib!.title : summary.title,
          author: bib?.author.isNotEmpty == true ? bib!.author : summary.author,
          publisher: bib?.publisher.isNotEmpty == true
              ? bib!.publisher
              : summary.publisher,
          callNo: bib?.classNo.isNotEmpty == true
              ? bib!.classNo
              : (enrichment.fullCallNo.split('/').first),
          isbn: bib?.isbn ?? summary.isbn,
          pubYear: bib?.pubYear ?? '',
          price: bib?.price ?? '',
          propNo: recno,
        );
        final detail = LibraryBookDetail(
          summary: summary.copyWith(
            callNo: copy.callNo.isNotEmpty ? copy.callNo : summary.callNo,
            isbn: copy.isbn.isNotEmpty ? copy.isbn : summary.isbn,
          ),
          matchedCopies: [copy],
          primaryCopy: copy,
        );
        _detailCache.remove(key);
        _detailCache[key] = detail;
        while (_detailCache.length > _maxDetailCacheEntries) {
          _detailCache.remove(_detailCache.keys.first);
        }
        return detail;
      }
    }

    final detail = await _withAuthRetry(() => _source.fetchBookDetail(summary));
    _detailCache.remove(key);
    _detailCache[key] = detail;
    while (_detailCache.length > _maxDetailCacheEntries) {
      _detailCache.remove(_detailCache.keys.first);
    }
    return detail;
  }

  /// 直连 OPAC 公开 JSON 接口加载单本书的完整索书号、校区实时在馆与编目简介。
  Future<OpacBookEnrichment?> loadOpacEnrichment(
    String bookrecno, {
    bool includeBiblio = true,
    bool forceRefresh = false,
  }) async {
    final recno = bookrecno.trim();
    if (recno.isEmpty) return null;

    if (!forceRefresh) {
      final cached = _opacCache.remove(recno);
      if (cached != null && (!includeBiblio || cached.biblio != null)) {
        _opacCache[recno] = cached;
        return cached;
      }
    }

    final enrichment = await _opacSource.fetchEnrichment(
      recno,
      includeBiblio: includeBiblio,
      forceRefresh: forceRefresh,
    );
    if (_disposed || enrichment == null) return enrichment;

    _opacCache.remove(recno);
    _opacCache[recno] = enrichment;
    while (_opacCache.length > _maxOpacCacheEntries) {
      _opacCache.remove(_opacCache.keys.first);
    }

    final bibIsbn = enrichment.biblio?.isbn ?? '';
    if (bibIsbn.isNotEmpty) {
      final summary = LibraryBookSummary(
        title: enrichment.biblio?.title ?? '',
        callNo: enrichment.biblio?.classNo ?? '',
        publisher: enrichment.biblio?.publisher ?? '',
        bookrecno: recno,
        isbn: bibIsbn,
      );
      if (summary.title.isNotEmpty) {
        _recordKnownIsbn(summary, bibIsbn);
      }
    }

    _notify();
    return enrichment;
  }


  Future<T> _withAuthRetry<T>(Future<T> Function() action) async {
    final auth = _auth;
    if (auth == null) {
      throw const LibraryException(
        LibraryErrorKind.notConfigured,
        '绑定智慧山体账号后即可使用原生图书馆服务',
      );
    }

    await auth.ensureLoaded();
    if (!auth.hasSavedCredentials) {
      throw const LibraryException(
        LibraryErrorKind.notConfigured,
        '绑定智慧山体账号后即可使用原生图书馆服务',
      );
    }

    final authError = await auth.ensureAuthorized();
    if (authError != null) {
      throw LibraryException(LibraryErrorKind.authFailed, authError);
    }
    _syncCredentials(auth);

    try {
      return await action();
    } on LibraryException catch (e) {
      if (e.kind != LibraryErrorKind.authFailed) rethrow;
      debugPrint('Library session expired, re-authorizing: ${e.message}');
      final retryError = await auth.ensureAuthorized(force: true);
      if (retryError != null) {
        throw LibraryException(LibraryErrorKind.authFailed, retryError);
      }
      _syncCredentials(auth);
      return await action();
    }
  }

  void _syncCredentials(AttendanceProvider auth) {
    _source.updateCredentials(
      username: auth.savedUsername,
      userToken: auth.userToken,
      ctTicket: auth.ctTicket,
      appCtTicket: auth.appCtTicket,
    );
  }

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _isbnPersistTimer?.cancel();
    _disposed = true;
    super.dispose();
  }
}
