import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:JWHelper/app/state/data_provider.dart';
import 'package:JWHelper/features/attendance/presentation/attendance_account_form.dart';
import 'package:JWHelper/features/library/data/library_source.dart';
import 'package:JWHelper/features/library/domain/borrow_record.dart';
import 'package:JWHelper/features/library/domain/favorite_book.dart';
import 'package:JWHelper/features/library/domain/library_article.dart';
import 'package:JWHelper/features/library/domain/library_book.dart';
import 'package:JWHelper/features/library/domain/opac_book_enrichment.dart';
import 'package:JWHelper/features/library/domain/opac_url_builder.dart';
import 'package:JWHelper/features/library/domain/recommended_book.dart';
import 'package:JWHelper/features/library/presentation/book_detail_screen.dart';
import 'package:JWHelper/features/library/presentation/library_article_detail_screen.dart';
import 'package:JWHelper/features/library/presentation/library_opac_web_screen.dart';
import 'package:JWHelper/features/library/presentation/library_provider.dart';
import 'package:JWHelper/features/library/presentation/widgets/book_cover_badge.dart';
import 'package:JWHelper/features/library/presentation/widgets/library_favorites_tab.dart';
import 'package:JWHelper/shared/motion/app_motion.dart';

part 'widgets/library_discover_sections.dart';
part 'widgets/library_borrow_tab.dart';
part 'widgets/library_cards.dart';

/// 图书馆主页面：「馆藏查书」（含 5 本馆藏推荐、热门借阅榜、官网资讯）+「图书收藏」（3D 书架）+「我的借阅」三 Tab，
/// 原生直连 Interlib OPAC 公开接口补齐完整索书号、实时在馆复本与内容简介。
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, this.initialTab = 0});

  final int initialTab;

  static Future<void> open(BuildContext context, {int initialTab = 0}) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LibraryScreen(initialTab: initialTab),
      ),
    );
  }

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _searchScrollController = ScrollController();
  int _borrowStateFilter = 0; // 0: 当前在借, 1: 借阅历史
  LibraryArticleCategory _selectedArticleCategory = LibraryArticleCategory.news;
  LibraryProvider? _libraryProvider;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 2),
    );
    _tabController.addListener(_handleTabChanged);
    _searchScrollController.addListener(_handleSearchScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // 每次打开图书馆都触发：重置残留搜索 + 闲置清理封面 + 检测新动态 + 加载推荐与热门榜
      unawaited(
        context.read<LibraryProvider>().onLibraryOpened(
              preferredCampus: _resolveCampus(context),
            ),
      );
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _libraryProvider = context.read<LibraryProvider>();
  }

  void _handleTabChanged() {
    if (_tabController.indexIsChanging || !mounted) return;
    final provider = context.read<LibraryProvider>();
    if (_tabController.index == 0) {
      unawaited(
        provider.refreshRecommendations(
          preferredCampus: _resolveCampus(context),
        ),
      );
    } else if (_tabController.index == 1) {
      unawaited(
        provider.refreshFavoritesHoldings(
          preferredCampus: _resolveCampus(context),
        ),
      );
    } else if (_tabController.index == 2 && _borrowStateFilter == 1) {
      if (!provider.historyHasLoaded && !provider.isLoadingHistory) {
        unawaited(provider.refreshBorrowHistory());
      }
    }
  }

  void _handleSearchScroll() {
    if (!_searchScrollController.hasClients) return;
    final pos = _searchScrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 180) {
      unawaited(context.read<LibraryProvider>().loadMoreSearchResults());
    }
  }

  @override
  void dispose() {
    // 退出图书馆立即中止进行中的搜索/预取并回到主页初始态（不触发同步 notifyListeners）
    _libraryProvider?.onLibraryClosed();
    _tabController.removeListener(_handleTabChanged);
    _tabController.dispose();
    _searchScrollController.removeListener(_handleSearchScroll);
    _searchScrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  String _resolveCampus(BuildContext context) {
    try {
      return Provider.of<DataProvider>(context, listen: false).campus;
    } on ProviderNotFoundException {
      return '';
    }
  }

  void _openOpacSearch({String query = '', String searchWay = 'title'}) {
    final campus = _resolveCampus(context);
    final uri = query.trim().isEmpty
        ? Uri.parse(OpacUrlBuilder.opacBaseUrl)
        : OpacUrlBuilder.buildSearchUri(query: query, searchWay: searchWay);
    LibraryOpacWebScreen.open(
      context,
      url: uri,
      title: query.trim().isEmpty ? 'OPAC 实时馆藏' : 'OPAC · $query',
      highlightCampus: campus,
    );
  }

  Future<void> _submitSearch(String keyword) async {
    final trimmed = keyword.trim();
    FocusScope.of(context).unfocus();
    _searchController.text = trimmed;
    _searchController.selection = TextSelection.fromPosition(
      TextPosition(offset: trimmed.length),
    );
    final provider = context.read<LibraryProvider>();
    await provider.search(trimmed);
    if (!mounted || trimmed.isEmpty) return;
    // 智慧山体中台未收录（如 2020 年后新书）时，自动无缝跳转内置 OPAC 检索页
    if (provider.currentQuery == trimmed &&
        !provider.isSearching &&
        provider.searchError == null &&
        provider.searchResults.isEmpty) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('智慧山体未找到「$trimmed」，已自动转入 OPAC 全馆检索'),
        ),
      );
      _openOpacSearch(query: trimmed);
    }
  }

  Future<void> _bindSmartSdpeiAccount() async {
    await AttendanceAccountDialog.show(context);
    if (!mounted) return;
    final provider = context.read<LibraryProvider>();
    if (provider.hasCredentials) {
      unawaited(provider.refreshHotKeywords());
      unawaited(provider.refreshBorrow(includeHistory: _borrowStateFilter == 1));
    }
  }

  Future<void> _openArticle(LibraryArticle article) async {
    final provider = context.read<LibraryProvider>();
    if (article.isNew) {
      unawaited(provider.markArticleRead(article));
    }
    await LibraryArticleDetailScreen.open(context, article);
  }

  void _showAllArticlesSheet(
    LibraryArticleCategory category,
    List<LibraryArticle> articles,
  ) {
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
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.78,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 12, 8),
                  child: Row(
                    children: [
                      Text(
                        '${category.label}（共 ${articles.length} 条）',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: '在网页中打开栏目',
                        icon: const Icon(Icons.open_in_browser, size: 20),
                        onPressed: () {
                          Navigator.pop(sheetContext);
                          LibraryOpacWebScreen.open(
                            context,
                            url: Uri.parse(category.listUrl),
                            title: category.label,
                          );
                        },
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                    itemCount: articles.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, index) {
                      final article = articles[index];
                      return _ArticleTileCard(
                        article: article,
                        accentColor: category == LibraryArticleCategory.news
                            ? colorScheme.primary
                            : colorScheme.tertiary,
                        onTap: () {
                          Navigator.pop(sheetContext);
                          _openArticle(article);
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('图书馆'),
        actions: [
          TextButton.icon(
            onPressed: () => _openOpacSearch(query: _searchController.text),
            icon: const Icon(Icons.public_rounded, size: 17),
            label: const Text('OPAC'),
            style: TextButton.styleFrom(
              foregroundColor: colorScheme.primary,
              visualDensity: VisualDensity.compact,
            ),
          ),
          const SizedBox(width: 4),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: colorScheme.primary,
          labelColor: colorScheme.primary,
          unselectedLabelColor: colorScheme.onSurfaceVariant,
          tabs: const [
            Tab(
              icon: Icon(Icons.search_rounded, size: 19),
              text: '馆藏查书',
            ),
            Tab(
              icon: Icon(Icons.shelves, size: 19),
              text: '图书收藏',
            ),
            Tab(
              icon: Icon(Icons.menu_book_rounded, size: 19),
              text: '我的借阅',
            ),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          Selector<
              LibraryProvider,
              ({
                bool hasCredentials,
                String currentQuery,
                bool isSearching,
                bool isLoadingMoreSearch,
                String? searchError,
                LibraryErrorKind? searchErrorKind,
                List<LibraryBookSummary> searchResults,
                List<String> hotKeywords,
                List<String> searchHistory,
                List<RecommendedBook> recommendations,
                bool isLoadingRecommendations,
                List<OpacLoanRankEntry> loanRankBooks,
                bool isLoadingLoanRank,
                List<FavoriteBook> favorites,
                List<LibraryArticle> newsArticles,
                List<LibraryArticle> serviceArticles,
                int newNewsCount,
                int newServiceCount,
                bool isCheckingArticles,
                String? articlesError,
              })>(
            selector: (_, p) => (
              hasCredentials: p.hasCredentials,
              currentQuery: p.currentQuery,
              isSearching: p.isSearching,
              isLoadingMoreSearch: p.isLoadingMoreSearch,
              searchError: p.searchError,
              searchErrorKind: p.searchErrorKind,
              searchResults: p.searchResults,
              hotKeywords: p.hotKeywords,
              searchHistory: p.searchHistory,
              recommendations: p.recommendations,
              isLoadingRecommendations: p.isLoadingRecommendations,
              loanRankBooks: p.loanRankBooks,
              isLoadingLoanRank: p.isLoadingLoanRank,
              favorites: p.favorites,
              newsArticles: p.newsArticles,
              serviceArticles: p.serviceArticles,
              newNewsCount: p.newNewsCount,
              newServiceCount: p.newServiceCount,
              isCheckingArticles: p.isCheckingArticles,
              articlesError: p.articlesError,
            ),
            builder: (context, _, _) => _buildSearchTab(
              theme,
              colorScheme,
              context.read<LibraryProvider>(),
            ),
          ),
          LibraryFavoritesTab(
            preferredCampus: _resolveCampus(context),
            onGoExplore: () => _tabController.animateTo(0),
          ),
          Selector<
              LibraryProvider,
              ({
                bool hasCredentials,
                BorrowSummary borrowSummary,
                List<BorrowRecord> currentBorrows,
                List<BorrowRecord> historyBorrows,
                bool isLoadingBorrow,
                bool isLoadingHistory,
                bool isLoadingMoreCurrent,
                bool isLoadingMoreHistory,
                bool hasMoreCurrent,
                bool hasMoreHistory,
                String? borrowError,
              })>(
            selector: (_, p) => (
              hasCredentials: p.hasCredentials,
              borrowSummary: p.borrowSummary,
              currentBorrows: p.currentBorrows,
              historyBorrows: p.historyBorrows,
              isLoadingBorrow: p.isLoadingBorrow,
              isLoadingHistory: p.isLoadingHistory,
              isLoadingMoreCurrent: p.isLoadingMoreCurrent,
              isLoadingMoreHistory: p.isLoadingMoreHistory,
              hasMoreCurrent: p.hasMoreCurrent,
              hasMoreHistory: p.hasMoreHistory,
              borrowError: p.borrowError,
            ),
            builder: (context, _, _) => _buildBorrowTab(
              theme,
              colorScheme,
              context.read<LibraryProvider>(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchTab(
    ThemeData theme,
    ColorScheme colorScheme,
    LibraryProvider provider,
  ) {
    final campus = _resolveCampus(context);
    final disableAnim = MediaQuery.disableAnimationsOf(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  textInputAction: TextInputAction.search,
                  onSubmitted: _submitSearch,
                  decoration: InputDecoration(
                    hintText: '搜索书名、关键词（智慧山体免验证码）',
                    hintStyle: TextStyle(
                      fontSize: 13.5,
                      color: colorScheme.onSurfaceVariant.withValues(alpha: 0.75),
                    ),
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _searchController,
                      builder: (context, value, _) {
                        if (value.text.isEmpty) return const SizedBox.shrink();
                        return IconButton(
                          tooltip: '清空',
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () {
                            _searchController.clear();
                            provider.clearSearch();
                          },
                        );
                      },
                    ),
                    filled: true,
                    fillColor: colorScheme.surfaceContainerHighest
                        .withValues(alpha: 0.55),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              AppPressable(
                child: FilledButton(
                  onPressed: () => _submitSearch(_searchController.text),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text('搜索'),
                ),
              ),
            ],
          ),
        ),
        if (campus.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: [
                Icon(
                  Icons.location_city_rounded,
                  size: 14,
                  color: colorScheme.primary,
                ),
                const SizedBox(width: 5),
                Text(
                  '当前校区：$campus · 详情页可一键跳 OPAC 查精准索书号',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        Expanded(
          child: AnimatedSwitcher(
            duration: disableAnim ? Duration.zero : AppMotion.standard,
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.02),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            ),
            child: provider.currentQuery.isEmpty
                ? _buildSearchIdleView(theme, colorScheme, provider)
                : _buildSearchResultsView(theme, colorScheme, provider),
          ),
        ),
      ],
    );
  }

  Widget _buildSearchIdleView(
    ThemeData theme,
    ColorScheme colorScheme,
    LibraryProvider provider,
  ) {
    final campus = _resolveCampus(context);
    return RefreshIndicator(
      key: const ValueKey<String>('search_idle'),
      onRefresh: () async {
        await Future.wait([
          provider.checkLibraryArticles(showErrors: true),
          provider.loadLoanRank(forceRefresh: true),
          provider.refreshRecommendations(preferredCampus: campus),
          if (provider.hasCredentials) provider.refreshHotKeywords(),
        ]);
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
        children: [
          if (!provider.hasCredentials) ...[
            AppEntrance(
              slideOffset: const Offset(0, 0.03),
              child: _buildBindAccountBanner(theme, colorScheme),
            ),
            const SizedBox(height: 16),
          ],
          if (provider.recommendations.isNotEmpty ||
              provider.isLoadingRecommendations) ...[
            _buildRecommendationsSection(theme, colorScheme, provider, campus),
            const SizedBox(height: 20),
          ],
          _buildQuickCategorySection(theme, colorScheme),
          const SizedBox(height: 18),
          if (provider.hotKeywords.isNotEmpty) ...[
            AppEntrance(
              delay: const Duration(milliseconds: 30),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '热门检索',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: provider.hotKeywords.map((word) {
                      return AppPressable(
                        pressedScale: 0.94,
                        child: ActionChip(
                          avatar: Icon(
                            Icons.local_fire_department_rounded,
                            size: 15,
                            color: colorScheme.tertiary,
                          ),
                          label: Text(word, style: const TextStyle(fontSize: 12.5)),
                          onPressed: () => _submitSearch(word),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
          ],
          if (provider.searchHistory.isNotEmpty) ...[
            Row(
              children: [
                Text(
                  '最近搜索',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: provider.clearHistory,
                  icon: const Icon(Icons.delete_outline_rounded, size: 16),
                  label: const Text('清空', style: TextStyle(fontSize: 12)),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: provider.searchHistory.map((word) {
                return InputChip(
                  label: Text(word, style: const TextStyle(fontSize: 12.5)),
                  onPressed: () => _submitSearch(word),
                  onDeleted: () => provider.removeHistoryItem(word),
                );
              }).toList(),
            ),
            const SizedBox(height: 20),
          ],
          if (provider.loanRankBooks.isNotEmpty) ...[
            _buildLoanRankSection(theme, colorScheme, provider),
            const SizedBox(height: 20),
          ],
          _buildOpacPromoCard(theme, colorScheme, query: ''),
          const SizedBox(height: 22),
          _buildPortalNewsSection(theme, colorScheme, provider),
        ],
      ),
    );
  }

  Future<void> _toggleBookFavorite(LibraryBookSummary book) async {
    final provider = context.read<LibraryProvider>();
    final added = await provider.toggleFavorite(
      book,
      preferredCampus: _resolveCampus(context),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          added
              ? '已收藏《${book.cleanTitle}》到图书书架'
              : '已取消收藏《${book.cleanTitle}》',
        ),
      ),
    );
  }

  void _updateUi(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  Widget _buildSearchResultsView(
    ThemeData theme,
    ColorScheme colorScheme,
    LibraryProvider provider,
  ) {
    if (provider.isSearching) {
      return _buildSearchSkeleton(colorScheme);
    }

    if (provider.searchError != null) {
      return ListView(
        key: const ValueKey<String>('search_error'),
        padding: const EdgeInsets.all(20),
        children: [
          if (provider.searchErrorKind == LibraryErrorKind.notConfigured)
            _buildBindAccountBanner(theme, colorScheme)
          else
            Card(
              elevation: 0,
              color: colorScheme.errorContainer.withValues(alpha: 0.45),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Icon(
                      Icons.error_outline_rounded,
                      color: colorScheme.error,
                      size: 32,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      provider.searchError!,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: colorScheme.onErrorContainer),
                    ),
                    const SizedBox(height: 10),
                    FilledButton.tonal(
                      onPressed: () => provider.search(provider.currentQuery),
                      child: const Text('重试'),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 16),
          _buildOpacPromoCard(theme, colorScheme, query: provider.currentQuery),
        ],
      );
    }

    if (provider.searchResults.isEmpty) {
      return ListView(
        key: const ValueKey<String>('search_empty'),
        padding: const EdgeInsets.all(24),
        children: [
          const SizedBox(height: 36),
          Icon(
            Icons.search_off_rounded,
            size: 52,
            color: colorScheme.outline,
          ),
          const SizedBox(height: 12),
          Text(
            '智慧山体中台未找到「${provider.currentQuery}」',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '智慧山体馆藏数据同步偏旧（部分 2020 年后新书可能未收录），建议前往 OPAC 实时馆藏继续查询。',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 20),
          _buildOpacPromoCard(theme, colorScheme, query: provider.currentQuery),
        ],
      );
    }

    return ListView.builder(
      key: ValueKey<String>('search_results_${provider.currentQuery}'),
      controller: _searchScrollController,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
      itemCount: provider.searchResults.length + 1,
      itemBuilder: (context, index) {
        if (index == provider.searchResults.length) {
          if (provider.isLoadingMoreSearch) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2.5)),
            );
          }
          return Padding(
            padding: const EdgeInsets.only(top: 10),
            child: _buildOpacPromoCard(
              theme,
              colorScheme,
              query: provider.currentQuery,
            ),
          );
        }

        final book = provider.searchResults[index];
        final heroTag = 'book_cover_${index}_${book.callNo}_${book.title}';
        return AppEntrance.staggered(
          index: index,
          maxAnimatedIndex: 8,
          slideOffset: const Offset(0, 0.045),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _BookResultCard(
              book: book,
              heroTag: heroTag,
              onToggleFavorite: () => _toggleBookFavorite(book),
              onTap: () => BookDetailScreen.open(
                context,
                book,
                heroTag: heroTag,
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildSearchSkeleton(ColorScheme colorScheme) {
    final bar = colorScheme.surfaceContainerHighest.withValues(alpha: 0.65);
    return ListView.builder(
      key: const ValueKey<String>('search_loading'),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
      itemCount: 5,
      itemBuilder: (_, _) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Card(
          margin: EdgeInsets.zero,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: colorScheme.outlineVariant.withValues(alpha: 0.35),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: AppShimmer(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 58,
                    height: 80,
                    decoration: BoxDecoration(
                      color: bar,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          height: 15,
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: bar,
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          height: 12,
                          width: 150,
                          decoration: BoxDecoration(
                            color: bar,
                            borderRadius: BorderRadius.circular(5),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          height: 12,
                          width: 110,
                          decoration: BoxDecoration(
                            color: bar,
                            borderRadius: BorderRadius.circular(5),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

}
