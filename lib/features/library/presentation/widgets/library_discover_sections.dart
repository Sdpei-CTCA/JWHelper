part of '../library_screen.dart';

extension _LibraryDiscoverSections on _LibraryScreenState {
  Widget _buildRecommendationsSection(
    ThemeData theme,
    ColorScheme colorScheme,
    LibraryProvider provider,
    String campus,
  ) {
    final recs = provider.recommendations;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.auto_awesome_rounded, size: 18, color: colorScheme.primary),
            const SizedBox(width: 6),
            Text(
              '为你推荐',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                provider.recommendationSourceLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 11,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: provider.isLoadingRecommendations
                  ? null
                  : () => provider.refreshRecommendations(
                        nextBatch: true,
                        preferredCampus: campus,
                      ),
              icon: const Icon(Icons.refresh_rounded, size: 15),
              label: const Text('换一批', style: TextStyle(fontSize: 12)),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 6),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (recs.isEmpty && provider.isLoadingRecommendations)
          const SizedBox(
            height: 180,
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          )
        else
          SizedBox(
            height: 224,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: recs.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final rec = recs[index];
                final book = rec.book;
                final heroTag = 'rec_cover_${index}_${book.stableKey}';
                final isFav = provider.isFavorite(book);
                final opac = provider.cachedOpacEnrichmentFor(book);
                final displayCallNo = opac?.fullCallNo.isNotEmpty == true
                    ? opac!.fullCallNo
                    : book.callNo;

                return SizedBox(
                  width: 146,
                  child: AppPressable(
                    child: Card(
                      margin: EdgeInsets.zero,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(
                          color: colorScheme.outlineVariant
                              .withValues(alpha: 0.45),
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => BookDetailScreen.open(
                          context,
                          book,
                          heroTag: heroTag,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Stack(
                                children: [
                                  Center(
                                    child: Selector<LibraryProvider, String?>(
                                      selector: (_, p) => p.knownIsbnFor(book),
                                      builder: (_, isbn, _) => BookCoverView(
                                        title: book.title,
                                        callNo: displayCallNo,
                                        isbn: isbn,
                                        bookrecno: book.bookrecno,
                                        width: 68,
                                        height: 94,
                                        heroTag: heroTag,
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    right: 0,
                                    top: 0,
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(14),
                                      onTap: () => _toggleBookFavorite(book),
                                      child: Container(
                                        padding: const EdgeInsets.all(4),
                                        decoration: BoxDecoration(
                                          color: colorScheme.surface
                                              .withValues(alpha: 0.85),
                                          shape: BoxShape.circle,
                                        ),
                                        child: Icon(
                                          isFav
                                              ? Icons.favorite_rounded
                                              : Icons.favorite_border_rounded,
                                          size: 16,
                                          color: isFav
                                              ? colorScheme.error
                                              : colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                book.cleanTitle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.bold,
                                  height: 1.25,
                                ),
                              ),
                              const SizedBox(height: 4),
                              if (opac != null && opac.totalCount > 0)
                                Text(
                                  '${displayCallNo.isNotEmpty ? "$displayCallNo · " : ""}在馆 ${opac.availableCount}/${opac.totalCount}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: opac.availableCount > 0
                                        ? Colors.green.shade700
                                        : Colors.orange.shade800,
                                  ),
                                )
                              else if (displayCallNo.isNotEmpty)
                                Text(
                                  '分类 $displayCallNo',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: colorScheme.primary,
                                  ),
                                ),
                              const Spacer(),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: colorScheme.primaryContainer
                                      .withValues(alpha: 0.55),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  rec.reason,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: colorScheme.onPrimaryContainer,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  static const List<({String label, String keyword, IconData icon})>
      _quickCategories = [
    (label: '体育科学', keyword: '体育', icon: Icons.sports_rounded),
    (label: '运动生理', keyword: '运动生理', icon: Icons.monitor_heart_outlined),
    (label: '篮球足球', keyword: '篮球', icon: Icons.sports_basketball_outlined),
    (label: '健身训练', keyword: '健身', icon: Icons.fitness_center_rounded),
    (label: '文学经典', keyword: '小说', icon: Icons.auto_stories_outlined),
    (label: '心理哲学', keyword: '心理', icon: Icons.psychology_outlined),
  ];

  Widget _buildQuickCategorySection(ThemeData theme, ColorScheme colorScheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '体育特色分类速览',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: _quickCategories.map((cat) {
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: AppPressable(
                  pressedScale: 0.95,
                  child: ActionChip(
                    avatar: Icon(cat.icon, size: 15, color: colorScheme.primary),
                    label: Text(cat.label, style: const TextStyle(fontSize: 12)),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _submitSearch(cat.keyword),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  Widget _buildLoanRankSection(
    ThemeData theme,
    ColorScheme colorScheme,
    LibraryProvider provider,
  ) {
    final top5 = provider.loanRankBooks.take(5).toList(growable: false);
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.emoji_events_outlined,
                    size: 18, color: colorScheme.tertiary),
                const SizedBox(width: 6),
                Text(
                  '馆藏热门借阅榜',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => _showFullLoanRankSheet(provider.loanRankBooks),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  child: Text(
                    '全部 ${provider.loanRankBooks.length} 本',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            for (final entry in top5)
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => BookDetailScreen.open(
                  context,
                  entry.toSummary(),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(
                    children: [
                      Container(
                        width: 22,
                        height: 22,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: entry.rank <= 3
                              ? colorScheme.tertiaryContainer
                              : colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '${entry.rank}',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            color: entry.rank <= 3
                                ? colorScheme.onTertiaryContainer
                                : colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (entry.author.isNotEmpty)
                              Text(
                                entry.author,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: 11,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (entry.loanCount > 0)
                        Text(
                          '${entry.loanCount} 次',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: colorScheme.primary,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _showFullLoanRankSheet(List<OpacLoanRankEntry> entries) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.8,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                  child: Text(
                    '山体图书馆热门借阅榜（共 ${entries.length} 本）',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
                    itemCount: entries.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (_, idx) {
                      final entry = entries[idx];
                      final summary = entry.toSummary();
                      return ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                        leading: CircleAvatar(
                          radius: 13,
                          backgroundColor: entry.rank <= 3
                              ? colorScheme.tertiaryContainer
                              : colorScheme.surfaceContainerHighest,
                          child: Text(
                            '${entry.rank}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: entry.rank <= 3
                                  ? colorScheme.onTertiaryContainer
                                  : colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        title: Text(
                          entry.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          [
                            if (entry.author.isNotEmpty) entry.author,
                            if (entry.publisher.isNotEmpty) entry.publisher,
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        trailing: Text(
                          '${entry.loanCount} 次',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: colorScheme.primary,
                          ),
                        ),
                        onTap: () {
                          Navigator.pop(sheetContext);
                          BookDetailScreen.open(context, summary);
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildPortalNewsSection(
    ThemeData theme,
    ColorScheme colorScheme,
    LibraryProvider provider,
  ) {
    final isNews = _selectedArticleCategory == LibraryArticleCategory.news;
    final currentList =
        isNews ? provider.newsArticles : provider.serviceArticles;
    final accent = isNews ? colorScheme.primary : colorScheme.tertiary;
    final previewItems = currentList.take(5).toList(growable: false);
    final totalNew = provider.totalNewArticlesCount;
    final disableAnim = MediaQuery.disableAnimationsOf(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.campaign_outlined, size: 19, color: colorScheme.primary),
            const SizedBox(width: 6),
            Text(
              '馆务与读者服务',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            if (totalNew > 0) ...[
              const SizedBox(width: 8),
              AppEntrance(
                beginScale: 0.72,
                curve: AppMotion.springOut,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.error,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'NEW +$totalNew',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ],
            const Spacer(),
            if (provider.isCheckingArticles)
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              IconButton(
                tooltip: '检测新动态',
                icon: const Icon(Icons.refresh_rounded, size: 18),
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                onPressed: () =>
                    provider.checkLibraryArticles(showErrors: true),
              ),
          ],
        ),
        // 页内新动态提示条（仅页内展示，不发系统通知）
        AnimatedSize(
          duration: disableAnim ? Duration.zero : AppMotion.standard,
          curve: Curves.easeOutCubic,
          child: totalNew > 0
              ? Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: colorScheme.primaryContainer.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: colorScheme.primary.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.fiber_new_rounded,
                          size: 20,
                          color: colorScheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '发现 $totalNew 条图书馆新动态',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: colorScheme.onPrimaryContainer,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () => provider.dismissNewArticlesBanner(),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          child: const Text('知道了', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            _CategoryTabChip(
              label: '馆务动态',
              selected: isNews,
              badgeCount: provider.newNewsCount,
              color: colorScheme.primary,
              onTap: () => _updateUi(
                () => _selectedArticleCategory = LibraryArticleCategory.news,
              ),
            ),
            const SizedBox(width: 8),
            _CategoryTabChip(
              label: '读者服务',
              selected: !isNews,
              badgeCount: provider.newServiceCount,
              color: colorScheme.tertiary,
              onTap: () => _updateUi(
                () => _selectedArticleCategory = LibraryArticleCategory.service,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        AnimatedSwitcher(
          duration: disableAnim ? Duration.zero : AppMotion.standard,
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.03),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          ),
          child: provider.isCheckingArticles && currentList.isEmpty
              ? _buildArticleSkeleton(colorScheme)
              : currentList.isEmpty
                  ? Card(
                      key: ValueKey<String>(
                        'empty_${_selectedArticleCategory.name}',
                      ),
                      margin: EdgeInsets.zero,
                      elevation: 0,
                      color: colorScheme.surfaceContainerLow,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          children: [
                            Icon(
                              Icons.info_outline_rounded,
                              size: 18,
                              color: colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                provider.articlesError ??
                                    '暂无${_selectedArticleCategory.label}内容',
                                style: theme.textTheme.bodySmall,
                              ),
                            ),
                            TextButton(
                              onPressed: () => provider.checkLibraryArticles(
                                showErrors: true,
                              ),
                              child: const Text('重试'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : Column(
                      key: ValueKey<String>(
                        'list_${_selectedArticleCategory.name}',
                      ),
                      children: [
                        for (var i = 0; i < previewItems.length; i++)
                          AppEntrance.staggered(
                            index: i,
                            maxAnimatedIndex: 5,
                            slideOffset: const Offset(0, 0.04),
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: _ArticleTileCard(
                                article: previewItems[i],
                                accentColor: accent,
                                onTap: () => _openArticle(previewItems[i]),
                              ),
                            ),
                          ),
                        if (currentList.length > previewItems.length)
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              onPressed: () => _showAllArticlesSheet(
                                _selectedArticleCategory,
                                currentList,
                              ),
                              icon: const Icon(
                                Icons.unfold_more_rounded,
                                size: 17,
                              ),
                              label: Text(
                                '查看全部（共 ${currentList.length} 条）',
                                style: const TextStyle(fontSize: 12.5),
                              ),
                            ),
                          ),
                      ],
                    ),
        ),
      ],
    );
  }

  Widget _buildArticleSkeleton(ColorScheme colorScheme) {
    final bar = colorScheme.surfaceContainerHighest.withValues(alpha: 0.65);
    return Column(
      key: const ValueKey<String>('articles_loading'),
      children: [
        for (var i = 0; i < 3; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              margin: EdgeInsets.zero,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.35),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: AppShimmer(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        height: 14,
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: bar,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        height: 11,
                        width: 96,
                        decoration: BoxDecoration(
                          color: bar,
                          borderRadius: BorderRadius.circular(5),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

}
