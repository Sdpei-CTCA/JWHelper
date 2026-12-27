import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:JWHelper/features/library/domain/favorite_book.dart';
import 'package:JWHelper/features/library/presentation/book_detail_screen.dart';
import 'package:JWHelper/features/library/presentation/library_provider.dart';
import 'package:JWHelper/features/library/presentation/widgets/book_cover_badge.dart';
import 'package:JWHelper/features/library/presentation/widgets/bookshelf_3d_view.dart';
import 'package:JWHelper/shared/motion/app_motion.dart';

/// 图书馆「图书收藏」中间 Tab：
/// - 默认展示复刻 `BookTrade` 的 3D 磨砂玻璃分层书架（在读 / 想读 / 已读）；
/// - 支持一键切换轻量列表视图、编辑个人读书笔记与一键复制「去图书馆找书清单」。
class LibraryFavoritesTab extends StatefulWidget {
  const LibraryFavoritesTab({
    super.key,
    required this.preferredCampus,
    required this.onGoExplore,
  });

  final String preferredCampus;
  final VoidCallback onGoExplore;

  @override
  State<LibraryFavoritesTab> createState() => _LibraryFavoritesTabState();
}

class _LibraryFavoritesTabState extends State<LibraryFavoritesTab> {
  bool _isBookshelfMode = true;
  ReadingStatus? _statusFilter;
  String? _selectedBookId;

  void _copyText(String label, String text) {
    if (text.trim().isEmpty) return;
    Clipboard.setData(ClipboardData(text: text.trim()));
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已复制$label')),
    );
  }

  Future<void> _openBookDetail(FavoriteBook book) async {
    await BookDetailScreen.open(
      context,
      book.toSummary(),
      heroTag: 'fav_cover_${book.id}',
    );
  }

  Future<void> _showStatusAndNoteSheet(FavoriteBook book) async {
    final provider = context.read<LibraryProvider>();
    final noteController = TextEditingController(text: book.note);
    var selectedStatus = book.status;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
            return SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + bottomInset),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      book.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      '阅读状态',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: ReadingStatus.values.map((st) {
                        return ChoiceChip(
                          label: Text(st.label),
                          selected: selectedStatus == st,
                          onSelected: (_) =>
                              setSheetState(() => selectedStatus = st),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: noteController,
                      maxLines: 4,
                      maxLength: 240,
                      decoration: InputDecoration(
                        labelText: '读书笔记 / 找书备注',
                        hintText: '记录阅读心得、推荐章节或书架层数...',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(sheetContext, false),
                          child: const Text('取消'),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () => Navigator.pop(sheetContext, true),
                          child: const Text('保存'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    if (saved == true && mounted) {
      if (selectedStatus != book.status) {
        await provider.updateFavoriteStatus(book.id, selectedStatus);
      }
      if (noteController.text.trim() != book.note.trim()) {
        await provider.updateFavoriteNote(book.id, noteController.text);
      }
    }
    noteController.dispose();
  }

  Future<void> _cycleStatus(FavoriteBook book) async {
    const values = ReadingStatus.values;
    final next = values[(values.indexOf(book.status) + 1) % values.length];
    await context.read<LibraryProvider>().updateFavoriteStatus(book.id, next);
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已将《${book.title}》移至「${next.label}」书架')),
    );
  }

  Future<void> _removeBook(FavoriteBook book) async {
    await context.read<LibraryProvider>().removeFavorite(book.id);
    if (!mounted) return;
    if (_selectedBookId == book.id) {
      setState(() => _selectedBookId = null);
    }
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已从收藏移出《${book.title}》')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Selector<
        LibraryProvider,
        ({
          List<FavoriteBook> favorites,
          bool isRefreshingHoldings,
        })>(
      selector: (_, p) => (
        favorites: p.favorites,
        isRefreshingHoldings: p.isRefreshingFavoriteHoldings,
      ),
      builder: (context, state, _) {
        final allFavorites = state.favorites;
        final filtered = _statusFilter == null
            ? allFavorites
            : allFavorites
                .where((e) => e.status == _statusFilter)
                .toList(growable: false);

        if (allFavorites.isEmpty) {
          return _buildEmptyState(theme, colorScheme);
        }

        // 若选中的书已被移除或过滤隐藏，自动清空选中态
        FavoriteBook? selectedBook;
        if (_selectedBookId != null) {
          for (final item in filtered) {
            if (item.id == _selectedBookId) {
              selectedBook = item;
              break;
            }
          }
        }

        return RefreshIndicator(
          onRefresh: () => context
              .read<LibraryProvider>()
              .refreshFavoritesHoldings(
                preferredCampus: widget.preferredCampus,
                forceRefresh: true,
              ),
          child: Column(
            children: [
              _buildToolbar(theme, colorScheme, filtered, state.isRefreshingHoldings),
              Expanded(
                child: AnimatedSwitcher(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : AppMotion.fast,
                  child: _isBookshelfMode
                      ? _buildBookshelfMode(
                          theme,
                          colorScheme,
                          filtered,
                          selectedBook,
                        )
                      : _buildListMode(theme, colorScheme, filtered),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildToolbar(
    ThemeData theme,
    ColorScheme colorScheme,
    List<FavoriteBook> visibleBooks,
    bool isRefreshing,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 6),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  ChoiceChip(
                    label: const Text('全部'),
                    selected: _statusFilter == null,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setState(() => _statusFilter = null),
                  ),
                  const SizedBox(width: 6),
                  for (final status in ReadingStatus.values) ...[
                    ChoiceChip(
                      label: Text(status.label),
                      selected: _statusFilter == status,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() => _statusFilter = status),
                    ),
                    const SizedBox(width: 6),
                  ],
                ],
              ),
            ),
          ),
          if (isRefreshing)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 6),
              child: SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          IconButton(
            tooltip: '复制找书清单',
            icon: const Icon(Icons.checklist_rounded, size: 20),
            onPressed: visibleBooks.isEmpty
                ? null
                : () => _copyText(
                      '找书清单（${visibleBooks.length} 本）',
                      FavoriteBook.formatFindList(visibleBooks),
                    ),
          ),
          IconButton(
            tooltip: _isBookshelfMode ? '切换列表视图' : '切换 3D 书架',
            icon: AppIconMorph(
              iconKey: ValueKey<bool>(_isBookshelfMode),
              child: Icon(
                _isBookshelfMode
                    ? Icons.view_agenda_outlined
                    : Icons.shelves,
                size: 20,
              ),
            ),
            onPressed: () =>
                setState(() => _isBookshelfMode = !_isBookshelfMode),
          ),
        ],
      ),
    );
  }

  Widget _buildBookshelfMode(
    ThemeData theme,
    ColorScheme colorScheme,
    List<FavoriteBook> books,
    FavoriteBook? selectedBook,
  ) {
    if (books.isEmpty) {
      return ListView(
        key: const ValueKey<String>('shelf_filtered_empty'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(32),
        children: [
          const SizedBox(height: 60),
          Icon(Icons.auto_stories_outlined, size: 42, color: colorScheme.outline),
          const SizedBox(height: 12),
          Text(
            '该分类书架暂时空空如也',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      );
    }

    final statusGroups = <ReadingStatus>[
      if (_statusFilter != null)
        _statusFilter!
      else
        ...ReadingStatus.values,
    ];

    final shelfColors = <ReadingStatus, Color>{
      ReadingStatus.reading: colorScheme.primary,
      ReadingStatus.wantToRead: colorScheme.tertiary,
      ReadingStatus.finished: Colors.teal,
    };

    return ListView(
      key: const ValueKey<String>('shelf_mode'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            '轻点书脊 3D 抽出封面，再次点击进入详情 · 下拉刷新实时在馆',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
              fontSize: 11.5,
            ),
          ),
        ),
        for (final status in statusGroups) ...[
          if (books.any((b) => b.status == status)) ...[
            GlassBookshelfRow(
              title: '${status.label}书架',
              books: books.where((b) => b.status == status).toList(),
              selectedBookId: selectedBook?.id,
              accentColor: shelfColors[status],
              onSelectBook: (book) => setState(() => _selectedBookId = book.id),
              onOpenBook: _openBookDetail,
            ),
            const SizedBox(height: 16),
          ],
        ],
        AnimatedSize(
          duration: AppMotion.standard,
          curve: AppMotion.easeOut,
          child: selectedBook == null
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: SelectedBookPreviewCard(
                    key: ValueKey<String>('preview_${selectedBook.id}'),
                    book: selectedBook,
                    onOpenDetail: () => _openBookDetail(selectedBook),
                    onCopyCallNo: () => _copyText(
                      '索书号',
                      selectedBook.displayCallNo,
                    ),
                    onChangeStatus: () => _cycleStatus(selectedBook),
                    onEditNote: () => _showStatusAndNoteSheet(selectedBook),
                    onRemove: () => _removeBook(selectedBook),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildListMode(
    ThemeData theme,
    ColorScheme colorScheme,
    List<FavoriteBook> books,
  ) {
    if (books.isEmpty) {
      return ListView(
        key: const ValueKey<String>('list_filtered_empty'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(32),
        children: [
          const SizedBox(height: 60),
          Text(
            '该状态下暂无收藏图书',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      );
    }

    return ListView.separated(
      key: const ValueKey<String>('list_mode'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      itemCount: books.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final book = books[index];
        final callNo = book.displayCallNo;
        return AppPressable(
          child: Card(
            margin: EdgeInsets.zero,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(
                color: colorScheme.outlineVariant.withValues(alpha: 0.45),
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => _openBookDetail(book),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    BookCoverView(
                      title: book.title,
                      callNo: callNo,
                      isbn: book.isbn,
                      bookrecno: book.bookrecno,
                      width: 52,
                      height: 72,
                      heroTag: 'fav_cover_${book.id}',
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  book.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: colorScheme.primaryContainer,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  book.status.label,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: colorScheme.onPrimaryContainer,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (book.author.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Text(
                              book.author,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              if (callNo.isNotEmpty)
                                Text(
                                  '索书号 $callNo',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: colorScheme.primary,
                                  ),
                                ),
                              if (book.locationSummary.isNotEmpty)
                                Text(
                                  '· ${book.locationSummary}',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: book.isAvailable
                                        ? Colors.green.shade700
                                        : Colors.orange.shade800,
                                  ),
                                ),
                            ],
                          ),
                          if (book.note.trim().isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              '笔记：${book.note.trim()}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: '编辑状态与笔记',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.edit_note_rounded, size: 19),
                          onPressed: () => _showStatusAndNoteSheet(book),
                        ),
                        IconButton(
                          tooltip: '移出收藏',
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            Icons.delete_outline_rounded,
                            size: 18,
                            color: colorScheme.error,
                          ),
                          onPressed: () => _removeBook(book),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildEmptyState(ThemeData theme, ColorScheme colorScheme) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 56, 24, 32),
      children: [
        Icon(
          Icons.shelves,
          size: 56,
          color: colorScheme.primary.withValues(alpha: 0.65),
        ),
        const SizedBox(height: 16),
        Text(
          '你的 3D 图书书架还是空的',
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '在查书结果、热门借阅榜或图书详情页点击收藏，\n即可将心仪馆藏摆上书架，并为你精准推荐 5 本同馆好书。',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
            height: 1.55,
          ),
        ),
        const SizedBox(height: 20),
        Center(
          child: FilledButton.tonalIcon(
            onPressed: widget.onGoExplore,
            icon: const Icon(Icons.search_rounded, size: 18),
            label: const Text('去馆藏查书逛逛'),
          ),
        ),
      ],
    );
  }
}
