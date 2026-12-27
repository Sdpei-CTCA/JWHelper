part of 'library_provider.dart';

extension LibraryProviderBorrow on LibraryProvider {
  /// 将当前在借列表同步到本地还书到期提醒（静默吞掉无原生插件的测试环境异常）。
  Future<void> syncBorrowReminders({bool force = false}) async {
    try {
      await NotificationService().scheduleBorrowReminders(
        borrows: _currentBorrows,
        force: force,
      );
    } catch (e) {
      debugPrint('Sync borrow reminders skipped: $e');
    }
  }

  /// 加载书籍详情并精准匹配复本，结果按书目 LRU 缓存，同时记录 ISBN 供列表展示封面。
  Future<LibraryBookDetail> loadBookDetail(
    LibraryBookSummary summary, {
    bool forceRefresh = false,
  }) async {
    final detail = await _loadBookDetailInternal(
      summary,
      forceRefresh: forceRefresh,
    );

    if (detail.effectiveIsbn.isNotEmpty) {
      final key = _detailKey(summary);
      final changed = _knownIsbnIndex[key] !=
          BookCoverService.normalizeIsbn(detail.effectiveIsbn);
      _recordKnownIsbn(summary, detail.effectiveIsbn);
      if (changed) {
        _notify();
      }
    }
    return detail;
  }

  /// 刷新借阅统计与当前在借列表（可选同步刷新历史借阅）。
  Future<void> refreshBorrow({
    bool silent = false,
    bool includeHistory = false,
  }) async {
    if (_disposed || _isLoadingBorrow) return;

    if (!hasCredentials) {
      _borrowErrorKind = LibraryErrorKind.notConfigured;
      _borrowError = '绑定智慧山体账号后可同步个人借阅与到期提醒';
      _notify();
      return;
    }

    _isLoadingBorrow = true;
    if (!silent) {
      _borrowError = null;
      _borrowErrorKind = null;
    }
    _notify();

    try {
      final results = await _withAuthRetry(
        () => Future.wait<Object>([
          _source.fetchBorrowSummary(),
          _source.fetchBorrowList(state: 0, page: 1, pageCount: LibraryProvider.borrowPageSize),
        ]),
      );
      if (_disposed) return;

      final summary = results[0] as BorrowSummary;
      final currentPage =
          results[1] as ({List<BorrowRecord> records, String serverDate});

      _borrowSummary = currentPage.serverDate.isNotEmpty
          ? summary.copyWith(serverDate: currentPage.serverDate)
          : summary;
      _currentBorrows = currentPage.records;
      _currentBorrowPage = 1;
      _hasMoreCurrent = currentPage.records.length >= LibraryProvider.borrowPageSize;
      _borrowHasLoaded = true;
      _borrowError = null;
      _borrowErrorKind = null;

      await _persistBorrowSnapshot();
      _recommendationsDirty = true;
      unawaited(syncBorrowReminders());

      if (includeHistory) {
        unawaited(refreshBorrowHistory(silent: true));
      }
    } on LibraryException catch (e) {
      if (_disposed) return;
      if (!silent || !_borrowHasLoaded) {
        _borrowErrorKind = e.kind;
        _borrowError = e.message;
      }
    } catch (e) {
      if (_disposed) return;
      if (!silent || !_borrowHasLoaded) {
        _borrowErrorKind = LibraryErrorKind.network;
        _borrowError = '加载借阅信息失败：$e';
      }
    } finally {
      _isLoadingBorrow = false;
      _notify();
    }
  }

  /// 刷新历史借阅列表（`state=1`）。
  Future<void> refreshBorrowHistory({bool silent = false}) async {
    if (_disposed || _isLoadingHistory) return;
    if (!hasCredentials) {
      _borrowErrorKind = LibraryErrorKind.notConfigured;
      _borrowError = '绑定智慧山体账号后可同步个人借阅与到期提醒';
      _notify();
      return;
    }

    _isLoadingHistory = true;
    if (!silent) {
      _borrowError = null;
      _borrowErrorKind = null;
    }
    _notify();

    try {
      final res = await _withAuthRetry(
        () => _source.fetchBorrowList(
          state: 1,
          page: 1,
          pageCount: LibraryProvider.borrowPageSize,
        ),
      );
      if (_disposed) return;
      _historyBorrows = res.records;
      _historyBorrowPage = 1;
      _hasMoreHistory = res.records.length >= LibraryProvider.borrowPageSize;
      _historyHasLoaded = true;
      _borrowError = null;
      _borrowErrorKind = null;
      await _persistBorrowSnapshot();
    } on LibraryException catch (e) {
      if (_disposed) return;
      if (!silent || !_historyHasLoaded) {
        _borrowErrorKind = e.kind;
        _borrowError = e.message;
      }
    } catch (e) {
      if (_disposed) return;
      if (!silent || !_historyHasLoaded) {
        _borrowErrorKind = LibraryErrorKind.network;
        _borrowError = '加载借阅历史失败：$e';
      }
    } finally {
      _isLoadingHistory = false;
      _notify();
    }
  }

  /// 分页加载更多借阅记录（`state=0` 当前在借，`state=1` 借阅历史）。
  Future<void> loadMoreBorrow({required int state}) async {
    if (_disposed || !hasCredentials) return;
    if (state == 0) {
      if (_isLoadingBorrow || _isLoadingMoreCurrent || !_hasMoreCurrent) return;
      _isLoadingMoreCurrent = true;
      _notify();
      try {
        final nextPage = _currentBorrowPage + 1;
        final res = await _withAuthRetry(
          () => _source.fetchBorrowList(
            state: 0,
            page: nextPage,
            pageCount: LibraryProvider.borrowPageSize,
          ),
        );
        if (_disposed) return;
        if (res.records.isNotEmpty) {
          _currentBorrows = [..._currentBorrows, ...res.records];
          _currentBorrowPage = nextPage;
          await _persistBorrowSnapshot();
        }
        _hasMoreCurrent = res.records.length >= LibraryProvider.borrowPageSize;
      } catch (e) {
        debugPrint('Library load more current borrows failed: $e');
      } finally {
        _isLoadingMoreCurrent = false;
        _notify();
      }
      return;
    }

    if (_isLoadingHistory || _isLoadingMoreHistory || !_hasMoreHistory) return;
    _isLoadingMoreHistory = true;
    _notify();
    try {
      final nextPage = _historyBorrowPage + 1;
      final res = await _withAuthRetry(
        () => _source.fetchBorrowList(
          state: 1,
          page: nextPage,
          pageCount: LibraryProvider.borrowPageSize,
        ),
      );
      if (_disposed) return;
      if (res.records.isNotEmpty) {
        _historyBorrows = [..._historyBorrows, ...res.records];
        _historyBorrowPage = nextPage;
        await _persistBorrowSnapshot();
      }
      _hasMoreHistory = res.records.length >= LibraryProvider.borrowPageSize;
    } catch (e) {
      debugPrint('Library load more history borrows failed: $e');
    } finally {
      _isLoadingMoreHistory = false;
      _notify();
    }
  }

  Future<void> _persistBorrowSnapshot() async {
    final user = _auth?.savedUsername.trim() ?? _username;
    if (user.isEmpty) return;
    await _store.saveBorrowSnapshot(
      user,
      summary: _borrowSummary,
      current: _currentBorrows,
      history: _historyBorrows,
    );
  }
}
