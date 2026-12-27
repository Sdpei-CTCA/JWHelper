part of '../library_screen.dart';

extension _LibraryBorrowTab on _LibraryScreenState {
  Widget _buildBorrowTab(
    ThemeData theme,
    ColorScheme colorScheme,
    LibraryProvider provider,
  ) {
    if (!provider.hasCredentials) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const SizedBox(height: 24),
          AppEntrance(
            slideOffset: const Offset(0, 0.03),
            child: _buildBindAccountBanner(theme, colorScheme),
          ),
        ],
      );
    }

    final isCurrent = _borrowStateFilter == 0;
    final records = isCurrent ? provider.currentBorrows : provider.historyBorrows;
    final isLoading =
        isCurrent ? provider.isLoadingBorrow : provider.isLoadingHistory;
    final hasMore =
        isCurrent ? provider.hasMoreCurrent : provider.hasMoreHistory;
    final isLoadingMore =
        isCurrent ? provider.isLoadingMoreCurrent : provider.isLoadingMoreHistory;
    final refDate = DateTime.tryParse(provider.borrowSummary.serverDate ?? '') ??
        DateTime.now();
    final disableAnim = MediaQuery.disableAnimationsOf(context);

    return RefreshIndicator(
      onRefresh: () => isCurrent
          ? provider.refreshBorrow()
          : provider.refreshBorrowHistory(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          AppEntrance(
            slideOffset: const Offset(0, 0.03),
            child: _BorrowSummaryCard(summary: provider.borrowSummary),
          ),
          const SizedBox(height: 14),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment<int>(
                value: 0,
                icon: Icon(Icons.menu_book_rounded, size: 17),
                label: Text('当前在借'),
              ),
              ButtonSegment<int>(
                value: 1,
                icon: Icon(Icons.history_rounded, size: 17),
                label: Text('借阅历史'),
              ),
            ],
            selected: {_borrowStateFilter},
            onSelectionChanged: (selection) {
              final next = selection.first;
              _updateUi(() => _borrowStateFilter = next);
              if (next == 1 && !provider.historyHasLoaded) {
                unawaited(provider.refreshBorrowHistory());
              }
            },
          ),
          const SizedBox(height: 14),
          AnimatedSwitcher(
            duration: disableAnim ? Duration.zero : AppMotion.standard,
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: provider.borrowError != null && records.isEmpty
                ? Card(
                    key: const ValueKey<String>('borrow_error'),
                    elevation: 0,
                    color: colorScheme.errorContainer.withValues(alpha: 0.45),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          Icon(
                            Icons.error_outline_rounded,
                            color: colorScheme.error,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              provider.borrowError!,
                              style: TextStyle(
                                color: colorScheme.onErrorContainer,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () => isCurrent
                                ? provider.refreshBorrow()
                                : provider.refreshBorrowHistory(),
                            child: const Text('重试'),
                          ),
                        ],
                      ),
                    ),
                  )
                : isLoading && records.isEmpty
                    ? const Padding(
                        key: ValueKey<String>('borrow_loading'),
                        padding: EdgeInsets.symmetric(vertical: 48),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    : records.isEmpty
                        ? Padding(
                            key: ValueKey<String>('borrow_empty_$_borrowStateFilter'),
                            padding: const EdgeInsets.symmetric(vertical: 42),
                            child: Column(
                              children: [
                                Icon(
                                  isCurrent
                                      ? Icons.auto_stories_outlined
                                      : Icons.history_toggle_off_rounded,
                                  size: 52,
                                  color: colorScheme.outline,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  isCurrent ? '当前没有在借图书' : '暂无历史借阅记录',
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  isCurrent
                                      ? '去馆藏里找本喜欢的书吧'
                                      : '归还后的图书会记录在这里',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                                if (isCurrent) ...[
                                  const SizedBox(height: 16),
                                  AppPressable(
                                    child: FilledButton.tonalIcon(
                                      onPressed: () =>
                                          _tabController.animateTo(0),
                                      icon: const Icon(
                                        Icons.search_rounded,
                                        size: 18,
                                      ),
                                      label: const Text('去查书看看'),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          )
                        : Column(
                            key: ValueKey<String>('borrow_list_$_borrowStateFilter'),
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (var i = 0; i < records.length; i++)
                                AppEntrance.staggered(
                                  index: i,
                                  maxAnimatedIndex: 8,
                                  slideOffset: const Offset(0, 0.04),
                                  child: Padding(
                                    padding: const EdgeInsets.only(bottom: 10),
                                    child: _BorrowRecordCard(
                                      record: records[i],
                                      referenceDate: refDate,
                                      onTapOpac: () => _openOpacSearch(
                                        query: records[i].title,
                                      ),
                                    ),
                                  ),
                                ),
                              if (hasMore)
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: OutlinedButton(
                                    onPressed: isLoadingMore
                                        ? null
                                        : () => provider.loadMoreBorrow(
                                              state: _borrowStateFilter,
                                            ),
                                    child: isLoadingMore
                                        ? const SizedBox(
                                            width: 16,
                                            height: 16,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Text('加载更多'),
                                  ),
                                ),
                            ],
                          ),
          ),
        ],
      ),
    );
  }

  Widget _buildBindAccountBanner(ThemeData theme, ColorScheme colorScheme) {
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: colorScheme.primaryContainer.withValues(alpha: 0.45),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colorScheme.primary.withValues(alpha: 0.2)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.local_library_rounded, color: colorScheme.primary),
                const SizedBox(width: 8),
                Text(
                  '绑定智慧山体账号',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '绑定后可使用免验证码极速查书、热搜推荐及个人借阅查询（与智慧考勤、通知公告共用同一账号）。暂不绑定也可直接打开 OPAC 网页检索。',
              style: theme.textTheme.bodySmall?.copyWith(
                height: 1.5,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                AppPressable(
                  child: FilledButton.icon(
                    onPressed: _bindSmartSdpeiAccount,
                    icon: const Icon(Icons.link_rounded, size: 18),
                    label: const Text('绑定智慧山体账号'),
                  ),
                ),
                AppPressable(
                  child: OutlinedButton.icon(
                    onPressed: () => _openOpacSearch(),
                    icon: const Icon(Icons.public_rounded, size: 18),
                    label: const Text('先直接用 OPAC 查书'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOpacPromoCard(
    ThemeData theme,
    ColorScheme colorScheme, {
    required String query,
  }) {
    final hasQuery = query.trim().isNotEmpty;
    return AppPressable(
      child: Card(
        margin: EdgeInsets.zero,
        elevation: 0,
        color: colorScheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.45),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _openOpacSearch(query: query),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: colorScheme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.travel_explore_rounded,
                    color: colorScheme.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        hasQuery
                            ? '在 OPAC 实时馆藏中搜索「$query」'
                            : '查找新书与精准索书号（OPAC）',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '支持济南/日照具体书库位置、完整索书号与最新入藏图书',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 11.5,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  color: colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
