part of 'library_provider.dart';

extension LibraryProviderFavorites on LibraryProvider {
  Future<void> _loadFavoritesIfNeeded() async {
    if (_favoritesLoaded) return;
    final user = _auth?.savedUsername.trim() ?? _username;
    _favorites = await _store.readFavorites(user);
    _favoritesLoaded = true;
  }

  String get _activeAccountKey => _auth?.savedUsername.trim() ?? _username;

  Future<void> _persistFavorites() async {
    await _store.saveFavorites(_activeAccountKey, _favorites);
  }

  /// 收藏或取消收藏图书；已收藏时返回 `false`，新加入书架时返回 `true`。
  Future<bool> toggleFavorite(
    LibraryBookSummary book, {
    ReadingStatus status = ReadingStatus.wantToRead,
    OpacBookEnrichment? enrichment,
    String preferredCampus = '',
  }) async {
    await _loadFavoritesIfNeeded();
    final existing = findFavorite(book);
    if (existing != null) {
      _favorites = _favorites.where((e) => e.id != existing.id).toList();
      _recommendationsDirty = true;
      await _persistFavorites();
      _notify();
      return false;
    }

    final cachedDetail = _detailCache[_detailKey(book)];
    final recno = book.bookrecno.trim().isNotEmpty
        ? book.bookrecno.trim()
        : (cachedDetail?.primaryCopy?.propNo.trim() ?? '');
    final resolvedEnrichment =
        enrichment ?? (recno.isNotEmpty ? _opacCache[recno] : null);
    final isbn = book.isbn.trim().isNotEmpty
        ? book.isbn.trim()
        : (knownIsbnFor(book) ??
            cachedDetail?.effectiveIsbn ??
            resolvedEnrichment?.biblio?.isbn ??
            '');
    final now = DateTime.now();
    final item = FavoriteBook(
      id: book.stableKey,
      title: book.cleanTitle.isNotEmpty ? book.cleanTitle : book.title,
      author: book.author.isNotEmpty
          ? book.author
          : (resolvedEnrichment?.biblio?.author ?? ''),
      publisher: book.publisher.isNotEmpty
          ? book.publisher
          : (resolvedEnrichment?.biblio?.publisher ?? ''),
      callNo: book.callNo.isNotEmpty
          ? book.callNo
          : (resolvedEnrichment?.biblio?.classNo ?? ''),
      fullCallNo: resolvedEnrichment?.fullCallNo ?? '',
      isbn: isbn,
      bookrecno: recno,
      subject: resolvedEnrichment?.biblio?.subject ?? '',
      status: status,
      locationSummary: resolvedEnrichment?.formatLocationSummary(
            preferredCampus: preferredCampus,
          ) ??
          '',
      availableCount: resolvedEnrichment?.availableCount,
      totalCount: resolvedEnrichment?.totalCount,
      addedAt: now,
      updatedAt: now,
      holdingUpdatedAt: resolvedEnrichment?.fetchedAt,
    );

    _favorites = [item, ..._favorites];
    _recommendationsDirty = true;
    await _persistFavorites();
    _notify();

    // 若新收藏图书已有 bookrecno 但缺少完整索书号，后台静默补齐一次
    if (recno.isNotEmpty && resolvedEnrichment == null) {
      unawaited(
        refreshFavoritesHoldings(
          preferredCampus: preferredCampus,
          onlyIds: {item.id},
        ),
      );
    }
    return true;
  }

  Future<void> updateFavoriteStatus(
    String favoriteId,
    ReadingStatus status,
  ) async {
    final idx = _favorites.indexWhere((e) => e.id == favoriteId);
    if (idx == -1) return;
    final next = List<FavoriteBook>.from(_favorites);
    next[idx] = next[idx].copyWith(status: status, updatedAt: DateTime.now());
    _favorites = next;
    _recommendationsDirty = true;
    await _persistFavorites();
    _notify();
  }

  Future<void> updateFavoriteNote(String favoriteId, String note) async {
    final idx = _favorites.indexWhere((e) => e.id == favoriteId);
    if (idx == -1) return;
    final next = List<FavoriteBook>.from(_favorites);
    next[idx] = next[idx].copyWith(
      note: note.trim(),
      updatedAt: DateTime.now(),
    );
    _favorites = next;
    await _persistFavorites();
    _notify();
  }

  Future<void> removeFavorite(String favoriteId) async {
    final before = _favorites.length;
    _favorites = _favorites.where((e) => e.id != favoriteId).toList();
    if (_favorites.length == before) return;
    _recommendationsDirty = true;
    await _persistFavorites();
    _notify();
  }

  /// 后台惰性为收藏图书补齐 OPAC 完整索书号与实时在馆状态（并发 ≤ 2，15 分钟内不重复刷）。
  Future<void> refreshFavoritesHoldings({
    String preferredCampus = '',
    Set<String>? onlyIds,
    bool forceRefresh = false,
  }) async {
    if (_disposed || _isRefreshingFavoriteHoldings) return;
    await _loadFavoritesIfNeeded();
    if (_favorites.isEmpty) return;

    final seq = _bgSessionSeq;
    final now = DateTime.now();
    final targets = _favorites.where((fav) {
      if (onlyIds != null && !onlyIds.contains(fav.id)) return false;
      if (fav.bookrecno.trim().isEmpty) return false;
      if (forceRefresh) return true;
      if (fav.fullCallNo.isEmpty || fav.holdingUpdatedAt == null) return true;
      return now.difference(fav.holdingUpdatedAt!) > const Duration(minutes: 15);
    }).toList(growable: false);
    if (targets.isEmpty) return;

    _isRefreshingFavoriteHoldings = true;
    _notify();
    try {
      var changed = false;
      for (var i = 0; i < targets.length; i += 2) {
        if (_disposed || seq != _bgSessionSeq) return;
        final batch = targets.sublist(
          i,
          (i + 2) > targets.length ? targets.length : i + 2,
        );
        final results = await Future.wait(
          batch.map((fav) async {
            final enrichment = await loadOpacEnrichment(
              fav.bookrecno,
              includeBiblio: fav.isbn.isEmpty || fav.subject.isEmpty,
              forceRefresh: forceRefresh,
            );
            return (fav: fav, enrichment: enrichment);
          }),
        );
        if (_disposed || seq != _bgSessionSeq) return;

        final updatedList = List<FavoriteBook>.from(_favorites);
        for (final pair in results) {
          final enrichment = pair.enrichment;
          if (enrichment == null) continue;
          final idx = updatedList.indexWhere((e) => e.id == pair.fav.id);
          if (idx == -1) continue;
          final cur = updatedList[idx];
          updatedList[idx] = cur.copyWith(
            fullCallNo: enrichment.fullCallNo.isNotEmpty
                ? enrichment.fullCallNo
                : cur.fullCallNo,
            isbn: cur.isbn.isEmpty && (enrichment.biblio?.isbn.isNotEmpty == true)
                ? enrichment.biblio!.isbn
                : cur.isbn,
            subject: cur.subject.isEmpty &&
                    (enrichment.biblio?.subject.isNotEmpty == true)
                ? enrichment.biblio!.subject
                : cur.subject,
            locationSummary: enrichment.formatLocationSummary(
              preferredCampus: preferredCampus,
            ),
            availableCount: enrichment.availableCount,
            totalCount: enrichment.totalCount,
            holdingUpdatedAt: enrichment.fetchedAt,
          );
          changed = true;
        }
        if (changed) {
          _favorites = updatedList;
        }
      }
      if (changed && !_disposed) {
        await _persistFavorites();
        _notify();
      }
    } finally {
      _isRefreshingFavoriteHoldings = false;
      _notify();
    }
  }

  /// 加载 OPAC 馆藏热门借阅榜（优先读本地缓存，再静默刷新）。
  Future<void> loadLoanRank({bool forceRefresh = false}) async {
    if (_disposed || _isLoadingLoanRank) return;
    if (_loanRankBooks.isEmpty) {
      final cached = await _store.readLoanRank();
      if (_disposed) return;
      if (cached.isNotEmpty) {
        _loanRankBooks = cached;
        _notify();
      }
    }
    if (!forceRefresh && _loanRankBooks.isNotEmpty) {
      // 已有缓存时不阻塞 UI，仍可在需要时刷新
      return;
    }

    _isLoadingLoanRank = true;
    _notify();
    try {
      final list = await _opacSource.fetchLoanRank(forceRefresh: forceRefresh);
      if (_disposed) return;
      if (list.isNotEmpty) {
        _loanRankBooks = list;
        _recommendationsDirty = true;
        unawaited(_store.saveLoanRank(list));
      }
    } catch (e) {
      debugPrint('Load OPAC loan rank failed: $e');
    } finally {
      _isLoadingLoanRank = false;
      _notify();
    }
  }

  /// 刷新查书主页「为你推荐」5 本真实馆藏书；`nextBatch: true` 触发「换一批」。
  Future<void> refreshRecommendations({
    bool nextBatch = false,
    String preferredCampus = '',
  }) async {
    if (_disposed || _isLoadingRecommendations) return;
    await _loadFavoritesIfNeeded();
    final seq = _bgSessionSeq;

    if (nextBatch) {
      _recommendationBatchOffset++;
      if (!_recommendationsDirty &&
          (_cachedRecCandidates.isNotEmpty || _loanRankBooks.isNotEmpty)) {
        _recommendations = LibraryRecommendationEngine.recommend(
          favorites: _favorites,
          currentBorrows: _currentBorrows,
          historyBorrows: _historyBorrows,
          candidates: _cachedRecCandidates,
          loanRank: _loanRankBooks,
          batchOffset: _recommendationBatchOffset,
          limit: 5,
        );
        _notify();
        unawaited(_enrichRecommendationsInBackground(seq, preferredCampus));
        return;
      }
    } else if (!_recommendationsDirty && _recommendations.isNotEmpty) {
      return;
    }

    _isLoadingRecommendations = true;
    _notify();
    try {
      // 确保热门榜作为冷启动与补位池可用
      if (_loanRankBooks.isEmpty) {
        await loadLoanRank(forceRefresh: true);
        if (_disposed || seq != _bgSessionSeq) return;
      }

      final candidates = <RecommendationCandidate>[];

      // 若已绑定智慧山体账号且有收藏/借阅信号，优先召回同分类馆藏 + 主题/作者检索结果
      if (hasCredentials && hasPersonalRecommendationSignals) {
        final seedCallNos = LibraryRecommendationEngine.topSeedCallNos(
          favorites: _favorites,
          currentBorrows: _currentBorrows,
          historyBorrows: _historyBorrows,
          maxCount: 3,
        );
        for (final seed in seedCallNos) {
          if (_disposed || seq != _bgSessionSeq) return;
          try {
            final detail = await _loadBookDetailInternal(
              LibraryBookSummary(title: seed.seedTitle, callNo: seed.callNo),
            );
            for (final related in detail.relatedBooks) {
              candidates.add(
                RecommendationCandidate(
                  book: related.toSummary(),
                  reason: seed.fromFavorite
                      ? '与你收藏的《${seed.seedTitle}》同属 ${seed.callNo}'
                      : '结合借阅记录 · 同属 ${seed.callNo} 分类',
                  sourceTag: seed.callNo,
                  baseScore: seed.fromFavorite ? 2.6 : 2.0,
                ),
              );
            }
          } catch (_) {}
        }

        // 若同分类召回不足 8 本，补查 1 个高权重主题词/作者
        if (candidates.length < 8) {
          final kwSeeds = LibraryRecommendationEngine.topSeedKeywords(
            favorites: _favorites,
            maxCount: 1,
          );
          for (final kw in kwSeeds) {
            if (_disposed || seq != _bgSessionSeq) return;
            try {
              final results = await _withAuthRetry(
                () => _source.searchBooks(
                  keyword: kw.keyword,
                  page: 1,
                  pageCount: 10,
                ),
              );
              for (final item in results) {
                candidates.add(
                  RecommendationCandidate(
                    book: item,
                    reason: kw.label,
                    sourceTag: kw.keyword,
                    baseScore: 2.1,
                  ),
                );
              }
            } catch (_) {}
          }
        }
      }

      if (_disposed || seq != _bgSessionSeq) return;
      _cachedRecCandidates = candidates;
      _recommendationsDirty = false;
      _recommendations = LibraryRecommendationEngine.recommend(
        favorites: _favorites,
        currentBorrows: _currentBorrows,
        historyBorrows: _historyBorrows,
        candidates: _cachedRecCandidates,
        loanRank: _loanRankBooks,
        batchOffset: _recommendationBatchOffset,
        limit: 5,
      );
      _notify();
      unawaited(_enrichRecommendationsInBackground(seq, preferredCampus));
    } finally {
      _isLoadingRecommendations = false;
      _notify();
    }
  }

  /// 为当前展示的 5 本推荐书后台补齐 OPAC 完整索书号/实时在馆与 ISBN 封面（限并发 2）。
  Future<void> _enrichRecommendationsInBackground(
    int seq,
    String preferredCampus,
  ) async {
    final snapshot = List<RecommendedBook>.from(_recommendations);
    for (var i = 0; i < snapshot.length; i += 2) {
      if (_disposed || seq != _bgSessionSeq) return;
      final batch = snapshot.sublist(
        i,
        (i + 2) > snapshot.length ? snapshot.length : i + 2,
      );
      await Future.wait(
        batch.map((rec) async {
          final recno = rec.book.bookrecno.trim();
          if (recno.isEmpty) return;
          final enrichment = await loadOpacEnrichment(
            recno,
            includeBiblio: rec.book.isbn.isEmpty,
          );
          if (_disposed || seq != _bgSessionSeq || enrichment == null) return;
          final isbn = enrichment.biblio?.isbn ?? '';
          if (isbn.isNotEmpty) {
            _recordKnownIsbn(rec.book, isbn);
          }
        }),
      );
    }
  }

}
