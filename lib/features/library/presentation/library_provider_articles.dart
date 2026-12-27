part of 'library_provider.dart';

extension LibraryProviderArticles on LibraryProvider {
  Future<void> _loadArticlesCacheIfNeeded() async {
    if (_articlesCacheLoaded) return;
    _articlesCacheLoaded = true;
    try {
      final results = await Future.wait([
        _store.readArticles(LibraryArticleCategory.news),
        _store.readArticles(LibraryArticleCategory.service),
        _store.readSeenArticleIds(),
        _store.readReadArticleIds(),
      ]);
      _newsArticles = results[0] as List<LibraryArticle>;
      _serviceArticles = results[1] as List<LibraryArticle>;
      _seenArticleIds = results[2] as Set<String>;
      _readArticleIds = results[3] as Set<String>;
      _notify();
    } catch (_) {}
  }

  /// 检测「馆务动态」与「读者服务」是否有新动态（仅页内状态标记，不发系统通知）。
  Future<void> checkLibraryArticles({bool showErrors = false}) async {
    if (_disposed || _isCheckingArticles) return;
    await _loadArticlesCacheIfNeeded();

    _isCheckingArticles = true;
    _articlesError = null;
    _notify();

    try {
      final results = await Future.wait<List<LibraryArticle>>([
        _portalSource.fetchArticleList(LibraryArticleCategory.news),
        _portalSource.fetchArticleList(LibraryArticleCategory.service),
      ]);
      if (_disposed) return;

      final fetchedNews = results[0];
      final fetchedService = results[1];
      final isBaseline = _seenArticleIds.isEmpty;

      // 保留当前会话中尚未被点读的新动态标记，避免重复刷新时红点闪没。
      final previousNewIds = {
        ..._newsArticles.where((e) => e.isNew).map((e) => e.id),
        ..._serviceArticles.where((e) => e.isNew).map((e) => e.id),
      };

      List<LibraryArticle> applyNewFlags(List<LibraryArticle> list) {
        return list.map((article) {
          final isFresh = !isBaseline && !_seenArticleIds.contains(article.id);
          final keepNew =
              previousNewIds.contains(article.id) &&
              !_readArticleIds.contains(article.id);
          return article.copyWith(isNew: isFresh || keepNew);
        }).toList(growable: false);
      }

      _newsArticles = applyNewFlags(fetchedNews);
      _serviceArticles = applyNewFlags(fetchedService);

      _seenArticleIds = {
        ..._seenArticleIds,
        ...fetchedNews.map((e) => e.id),
        ...fetchedService.map((e) => e.id),
      };

      await Future.wait([
        _store.saveArticles(LibraryArticleCategory.news, _newsArticles),
        _store.saveArticles(LibraryArticleCategory.service, _serviceArticles),
        _store.saveSeenArticleIds(_seenArticleIds),
      ]);
      _articlesError = null;
    } catch (e) {
      debugPrint('Library articles check failed: $e');
      if (showErrors || (_newsArticles.isEmpty && _serviceArticles.isEmpty)) {
        _articlesError = '暂未获取到最新动态，请稍后重试';
      }
    } finally {
      _isCheckingArticles = false;
      _notify();
    }
  }

  /// 将单条动态标为已读并消除其 NEW 标记。
  Future<void> markArticleRead(LibraryArticle article) async {
    _readArticleIds.add(article.id);
    _newsArticles = _newsArticles
        .map((e) => e.id == article.id ? e.copyWith(isNew: false) : e)
        .toList(growable: false);
    _serviceArticles = _serviceArticles
        .map((e) => e.id == article.id ? e.copyWith(isNew: false) : e)
        .toList(growable: false);
    _notify();

    await Future.wait([
      _store.saveReadArticleIds(_readArticleIds),
      _store.saveArticles(LibraryArticleCategory.news, _newsArticles),
      _store.saveArticles(LibraryArticleCategory.service, _serviceArticles),
    ]);
  }

  /// 收起新动态提示条，清除对应栏目（或全部）的 NEW 标记。
  Future<void> dismissNewArticlesBanner({
    LibraryArticleCategory? category,
  }) async {
    if (category == null || category == LibraryArticleCategory.news) {
      for (final item in _newsArticles.where((e) => e.isNew)) {
        _readArticleIds.add(item.id);
      }
      _newsArticles = _newsArticles
          .map((e) => e.isNew ? e.copyWith(isNew: false) : e)
          .toList(growable: false);
    }
    if (category == null || category == LibraryArticleCategory.service) {
      for (final item in _serviceArticles.where((e) => e.isNew)) {
        _readArticleIds.add(item.id);
      }
      _serviceArticles = _serviceArticles
          .map((e) => e.isNew ? e.copyWith(isNew: false) : e)
          .toList(growable: false);
    }
    _notify();

    await Future.wait([
      _store.saveReadArticleIds(_readArticleIds),
      _store.saveArticles(LibraryArticleCategory.news, _newsArticles),
      _store.saveArticles(LibraryArticleCategory.service, _serviceArticles),
    ]);
  }

  /// 加载馆务动态/读者服务文章详情（带内存 LRU 缓存）。
  Future<LibraryArticleDetail> loadArticleDetail(
    LibraryArticle article, {
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh) {
      final cached = _articleDetailCache.remove(article.id);
      if (cached != null) {
        _articleDetailCache[article.id] = cached;
        return cached;
      }
    }

    final detail = await _portalSource.fetchArticleDetail(article);
    _articleDetailCache.remove(article.id);
    _articleDetailCache[article.id] = detail;
    while (_articleDetailCache.length >
        LibraryProvider._maxArticleDetailCacheEntries) {
      _articleDetailCache.remove(_articleDetailCache.keys.first);
    }
    return detail;
  }

}
