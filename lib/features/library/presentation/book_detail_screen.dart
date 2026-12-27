import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:JWHelper/app/state/data_provider.dart';
import 'package:JWHelper/features/library/domain/favorite_book.dart';
import 'package:JWHelper/features/library/domain/library_book.dart';
import 'package:JWHelper/features/library/domain/opac_book_enrichment.dart';
import 'package:JWHelper/features/library/domain/opac_url_builder.dart';
import 'package:JWHelper/features/library/presentation/library_opac_web_screen.dart';
import 'package:JWHelper/features/library/presentation/library_provider.dart';
import 'package:JWHelper/features/library/presentation/widgets/book_cover_badge.dart';
import 'package:JWHelper/shared/motion/app_motion.dart';

/// 图书原生详情页：精准匹配真实复本元数据、按 ISBN 自动渐变展示真实封面，
/// 并提供一键直达 OPAC 查完整索书号与馆藏位置。
class BookDetailScreen extends StatefulWidget {
  const BookDetailScreen({
    super.key,
    required this.book,
    this.heroTag,
  });

  final LibraryBookSummary book;
  final String? heroTag;

  static Future<void> open(
    BuildContext context,
    LibraryBookSummary book, {
    String? heroTag,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BookDetailScreen(book: book, heroTag: heroTag),
      ),
    );
  }

  @override
  State<BookDetailScreen> createState() => _BookDetailScreenState();
}

class _BookDetailScreenState extends State<BookDetailScreen> {
  LibraryBookDetail? _detail;
  OpacBookEnrichment? _opacEnrichment;
  bool _loading = true;
  bool _loadingOpac = false;
  bool _summaryExpanded = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadDetail());
  }

  String _resolveCampus(BuildContext context) {
    try {
      return Provider.of<DataProvider>(context, listen: false).campus;
    } on ProviderNotFoundException {
      return '';
    }
  }

  Future<void> _loadDetail({bool forceRefresh = false}) async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final provider = context.read<LibraryProvider>();
    final initialRecno = widget.book.bookrecno.trim();
    if (initialRecno.isNotEmpty) {
      _loadOpacEnrichment(initialRecno, forceRefresh: forceRefresh);
    }
    try {
      final detail = await provider.loadBookDetail(
        widget.book,
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _loading = false;
      });
      final resolvedRecno = detail.primaryCopy?.propNo.trim().isNotEmpty == true
          ? detail.primaryCopy!.propNo.trim()
          : initialRecno;
      if (resolvedRecno.isNotEmpty &&
          (_opacEnrichment == null || forceRefresh)) {
        _loadOpacEnrichment(resolvedRecno, forceRefresh: forceRefresh);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '').trim();
        _loading = false;
      });
    }
  }

  Future<void> _loadOpacEnrichment(
    String bookrecno, {
    bool forceRefresh = false,
  }) async {
    if (!mounted || bookrecno.isEmpty) return;
    setState(() => _loadingOpac = true);
    try {
      final enrichment = await context
          .read<LibraryProvider>()
          .loadOpacEnrichment(
            bookrecno,
            includeBiblio: true,
            forceRefresh: forceRefresh,
          );
      if (!mounted) return;
      setState(() {
        _opacEnrichment = enrichment;
        _loadingOpac = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingOpac = false);
    }
  }

  Future<void> _toggleFavorite() async {
    final provider = context.read<LibraryProvider>();
    final detail = _detail;
    final recno = detail?.primaryCopy?.propNo.trim().isNotEmpty == true
        ? detail!.primaryCopy!.propNo.trim()
        : widget.book.bookrecno;
    final enrichedBook = widget.book.copyWith(
      bookrecno: recno,
      isbn: detail?.effectiveIsbn.isNotEmpty == true
          ? detail!.effectiveIsbn
          : (_opacEnrichment?.biblio?.isbn ?? widget.book.isbn),
      callNo: widget.book.callNo.isNotEmpty
          ? widget.book.callNo
          : (_opacEnrichment?.biblio?.classNo ?? ''),
    );
    final added = await provider.toggleFavorite(
      enrichedBook,
      enrichment: _opacEnrichment,
      preferredCampus: _resolveCampus(context),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          added
              ? '已收藏《${widget.book.cleanTitle}》到图书书架'
              : '已从收藏书架移除',
        ),
      ),
    );
  }

  Future<void> _editFavoriteNote(FavoriteBook fav) async {
    final provider = context.read<LibraryProvider>();
    final controller = TextEditingController(text: fav.note);
    var status = fav.status;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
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
                    '收藏状态与读书笔记',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    children: ReadingStatus.values.map((st) {
                      return ChoiceChip(
                        label: Text(st.label),
                        selected: status == st,
                        onSelected: (_) => setSheetState(() => status = st),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: controller,
                    maxLines: 4,
                    maxLength: 240,
                    decoration: InputDecoration(
                      labelText: '读书笔记 / 找书备注',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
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
      ),
    );
    if (saved == true && mounted) {
      if (status != fav.status) {
        await provider.updateFavoriteStatus(fav.id, status);
      }
      if (controller.text.trim() != fav.note.trim()) {
        await provider.updateFavoriteNote(fav.id, controller.text);
      }
    }
    controller.dispose();
  }

  void _copy(String label, String value) {
    if (value.trim().isEmpty) return;
    Clipboard.setData(ClipboardData(text: value.trim()));
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已复制$label：$value')),
    );
  }

  void _openOpac({String? isbn, required String title}) {
    final uri = OpacUrlBuilder.buildBookHoldingUri(isbn: isbn, title: title);
    LibraryOpacWebScreen.open(
      context,
      url: uri,
      title: 'OPAC 馆藏 · ${OpacUrlBuilder.cleanBookTitle(title)}',
      highlightCampus: _resolveCampus(context),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final detail = _detail;
    final primaryCopy = detail?.primaryCopy;
    final effectiveIsbn = detail?.effectiveIsbn.isNotEmpty == true
        ? detail!.effectiveIsbn
        : (_opacEnrichment?.biblio?.isbn ?? widget.book.isbn);
    final favorite = context.select<LibraryProvider, FavoriteBook?>(
      (p) => p.findFavorite(widget.book),
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('图书详情'),
        actions: [
          if (favorite != null)
            IconButton(
              tooltip: '编辑状态与笔记',
              icon: const Icon(Icons.edit_note_rounded, size: 22),
              onPressed: () => _editFavoriteNote(favorite),
            ),
          IconButton(
            tooltip: favorite != null ? '取消收藏' : '加入图书收藏',
            icon: Icon(
              favorite != null
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              size: 21,
              color: favorite != null ? colorScheme.error : null,
            ),
            onPressed: _toggleFavorite,
          ),
          IconButton(
            tooltip: '复制书名',
            icon: const Icon(Icons.copy_rounded, size: 20),
            onPressed: () => _copy('书名', widget.book.cleanTitle),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _loadDetail(forceRefresh: true),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            _buildHeroCard(theme, colorScheme, effectiveIsbn),
            const SizedBox(height: 14),
            AppEntrance(
              delay: const Duration(milliseconds: 60),
              slideOffset: const Offset(0, 0.04),
              child: _buildOpacHoldingsCard(theme, colorScheme, effectiveIsbn),
            ),
            if (_opacEnrichment?.biblio != null &&
                (_opacEnrichment!.biblio!.summary.isNotEmpty ||
                    _opacEnrichment!.biblio!.subjectTags.isNotEmpty ||
                    _opacEnrichment!.biblio!.page.isNotEmpty)) ...[
              const SizedBox(height: 14),
              _buildOpacBiblioCard(
                theme,
                colorScheme,
                _opacEnrichment!.biblio!,
              ),
            ],
            const SizedBox(height: 16),
            AnimatedSwitcher(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : AppMotion.standard,
              child: _loading
                  ? _buildDetailSkeleton(colorScheme)
                  : _error != null
                      ? _buildErrorCard(theme, colorScheme, _error!)
                      : Column(
                          key: const ValueKey<String>('detail_ready'),
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            AppEntrance(
                              slideOffset: const Offset(0, 0.03),
                              child: _buildMetadataSection(
                                theme,
                                colorScheme,
                                detail!,
                                primaryCopy,
                              ),
                            ),
                            if (detail.relatedBooks.isNotEmpty) ...[
                              const SizedBox(height: 20),
                              _buildRelatedSection(
                                theme,
                                colorScheme,
                                detail.relatedBooks,
                              ),
                            ],
                          ],
                        ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDetailSkeleton(ColorScheme colorScheme) {
    final bar = colorScheme.surfaceContainerHighest.withValues(alpha: 0.65);
    return Card(
      key: const ValueKey<String>('detail_loading'),
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.35),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: AppShimmer(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                height: 16,
                width: 96,
                decoration: BoxDecoration(
                  color: bar,
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              const SizedBox(height: 14),
              for (var i = 0; i < 4; i++) ...[
                Container(
                  height: 14,
                  width: i.isEven ? double.infinity : 220,
                  decoration: BoxDecoration(
                    color: bar,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                const SizedBox(height: 12),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeroCard(
    ThemeData theme,
    ColorScheme colorScheme,
    String effectiveIsbn,
  ) {
    final book = widget.book;
    final campusHint = book.campusHint;
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            BookCoverView(
              title: book.title,
              callNo: book.callNo,
              isbn: effectiveIsbn,
              bookrecno: _detail?.primaryCopy?.propNo.isNotEmpty == true
                  ? _detail!.primaryCopy!.propNo
                  : book.bookrecno,
              width: 82,
              height: 112,
              heroTag: widget.heroTag,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    book.title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      height: 1.35,
                    ),
                  ),
                  if (book.author.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Icon(
                          Icons.person_outline_rounded,
                          size: 15,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            book.author,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (book.publisher.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(
                          Icons.apartment_rounded,
                          size: 15,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            book.publisher,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _ChipTag(
                        label: book.clcCategory,
                        color: colorScheme.primary,
                      ),
                      if (book.callNo.isNotEmpty)
                        InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => _copy('分类号', book.callNo),
                          child: _ChipTag(
                            label: '分类号 ${book.callNo}',
                            color: colorScheme.secondary,
                          ),
                        ),
                      if (campusHint != null)
                        _ChipTag(
                          label: '$campusHint校区',
                          color: colorScheme.tertiary,
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOpacHoldingsCard(
    ThemeData theme,
    ColorScheme colorScheme,
    String effectiveIsbn,
  ) {
    final enrichment = _opacEnrichment;
    final campus = _resolveCampus(context);
    final hasHoldings = enrichment != null && enrichment.holdings.isNotEmpty;

    if (hasHoldings) {
      final sorted = enrichment.sortedHoldings(preferredCampus: campus);
      final fullCallNo = enrichment.fullCallNo;
      return Card(
        margin: EdgeInsets.zero,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: colorScheme.primary.withValues(alpha: 0.3),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.location_on_rounded,
                      size: 19, color: colorScheme.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'OPAC 实时馆藏与索书号',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: (enrichment.availableCount > 0
                              ? Colors.green
                              : Colors.orange)
                          .withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '在馆 ${enrichment.availableCount} / 共 ${enrichment.totalCount} 册',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        color: enrichment.availableCount > 0
                            ? Colors.green.shade700
                            : Colors.orange.shade800,
                      ),
                    ),
                  ),
                ],
              ),
              if (fullCallNo.isNotEmpty) ...[
                const SizedBox(height: 10),
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _copy('完整索书号', fullCallNo),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: colorScheme.primaryContainer
                          .withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Text(
                          '完整索书号',
                          style: TextStyle(
                            fontSize: 12,
                            color: colorScheme.onPrimaryContainer
                                .withValues(alpha: 0.8),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            fullCallNo,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: colorScheme.onPrimaryContainer,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.copy_rounded,
                          size: 16,
                          color: colorScheme.onPrimaryContainer,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              for (var i = 0; i < sorted.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 14,
                    color: colorScheme.outlineVariant.withValues(alpha: 0.35),
                  ),
                _buildHoldingRow(theme, colorScheme, sorted[i], campus),
              ],
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => _openOpac(
                    isbn: effectiveIsbn,
                    title: widget.book.title,
                  ),
                  icon: const Icon(Icons.open_in_new_rounded, size: 15),
                  label: const Text('打开 OPAC 原网页', style: TextStyle(fontSize: 12)),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return _buildOpacActionCard(
      theme,
      colorScheme,
      effectiveIsbn,
      isLoadingOpac: _loadingOpac,
    );
  }

  Widget _buildHoldingRow(
    ThemeData theme,
    ColorScheme colorScheme,
    OpacHoldingItem holding,
    String currentCampus,
  ) {
    final isPreferredCampus =
        currentCampus.isNotEmpty && holding.campus == currentCampus;
    final statusColor = holding.isAvailable
        ? Colors.green.shade700
        : (holding.stateCode == 3 ? Colors.orange.shade800 : colorScheme.primary);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      holding.displayLocation,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: isPreferredCampus
                            ? colorScheme.primary
                            : colorScheme.onSurface,
                      ),
                    ),
                  ),
                  if (isPreferredCampus) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '本校区',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 3),
              Text(
                [
                  if (holding.callNo.isNotEmpty) '索书号 ${holding.callNo}',
                  if (holding.barcode.isNotEmpty) '条码 ${holding.barcode}',
                  if (holding.totalLoanNum > 0) '借阅 ${holding.totalLoanNum} 次',
                ].join(' · '),
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 11.5,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: statusColor.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            holding.stateName.isNotEmpty ? holding.stateName : '未知',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: statusColor,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildOpacBiblioCard(
    ThemeData theme,
    ColorScheme colorScheme,
    OpacBiblioInfo biblio,
  ) {
    final summary = biblio.summary.trim();
    final isLong = summary.length > 96;
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.4),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.subject_rounded,
                    size: 18, color: colorScheme.primary),
                const SizedBox(width: 6),
                Text(
                  '内容简介与编目',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Spacer(),
                if (biblio.page.isNotEmpty)
                  Text(
                    biblio.page,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
            if (summary.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                summary,
                maxLines: _summaryExpanded ? null : 4,
                overflow: _summaryExpanded
                    ? TextOverflow.visible
                    : TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 13.5,
                  height: 1.6,
                ),
              ),
              if (isLong)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () =>
                        setState(() => _summaryExpanded = !_summaryExpanded),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    child: Text(_summaryExpanded ? '收起简介' : '展开全部'),
                  ),
                ),
            ],
            if (biblio.subjectTags.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: biblio.subjectTags.map((tag) {
                  return InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _copy('主题词', tag),
                    child: _ChipTag(
                      label: '# $tag',
                      color: colorScheme.tertiary,
                    ),
                  );
                }).toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildOpacActionCard(
    ThemeData theme,
    ColorScheme colorScheme,
    String effectiveIsbn, {
    bool isLoadingOpac = false,
  }) {
    final hasIsbn = effectiveIsbn.replaceAll(RegExp(r'[^0-9Xx]'), '').length >= 9;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
          colors: [
            colorScheme.primaryContainer.withValues(alpha: 0.72),
            colorScheme.secondaryContainer.withValues(alpha: 0.55),
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.location_searching_rounded, color: colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isLoadingOpac
                      ? '正在直连 OPAC 获取实时馆藏...'
                      : '找书必看 · 完整索书号与在架位置',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: colorScheme.onPrimaryContainer,
                  ),
                ),
              ),
              if (isLoadingOpac)
                const SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            hasIsbn
                ? '已精确提取 ISBN（$effectiveIsbn），可一键直达 OPAC 查看济南/日照具体书库、完整索书号与实时可借状态。'
                : '智慧山体仅提供分类号，前往 OPAC 可实时查看济南/日照具体书库、完整索书号与可借复本。',
            style: theme.textTheme.bodySmall?.copyWith(
              height: 1.45,
              color: colorScheme.onPrimaryContainer.withValues(alpha: 0.85),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: AppPressable(
              child: FilledButton.icon(
                onPressed: () => _openOpac(
                  isbn: effectiveIsbn,
                  title: widget.book.title,
                ),
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                label: Text(
                  hasIsbn
                      ? '查看完整索书号与馆藏位置（OPAC）'
                      : '去 OPAC 搜索馆藏与索书号',
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorCard(
    ThemeData theme,
    ColorScheme colorScheme,
    String message,
  ) {
    return Card(
      key: const ValueKey<String>('detail_error'),
      margin: EdgeInsets.zero,
      elevation: 0,
      color: colorScheme.errorContainer.withValues(alpha: 0.45),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Icon(Icons.error_outline_rounded, color: colorScheme.error),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: TextStyle(fontSize: 13, color: colorScheme.onErrorContainer),
              ),
            ),
            TextButton(
              onPressed: () => _loadDetail(forceRefresh: true),
              child: const Text('重试'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMetadataSection(
    ThemeData theme,
    ColorScheme colorScheme,
    LibraryBookDetail detail,
    LibraryBookCopy? primaryCopy,
  ) {
    if (primaryCopy == null) {
      return Card(
        margin: EdgeInsets.zero,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.4),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline_rounded, color: colorScheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '智慧山体后台未返回该书的精确复本详情，已自动过滤同分类下的其他无关书目（修复官方 App 错书问题）。请直接点击上方按钮前往 OPAC 查看实时馆藏。',
                  style: theme.textTheme.bodySmall?.copyWith(height: 1.5),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final rows = <(String, String, bool)>[
      if (primaryCopy.isbn.isNotEmpty) ('ISBN', primaryCopy.isbn, true),
      if (primaryCopy.pubYear.isNotEmpty) ('出版年份', primaryCopy.pubYear, false),
      if (primaryCopy.price.isNotEmpty) ('定价', primaryCopy.price, false),
      if (primaryCopy.callNo.isNotEmpty) ('中图分类号', primaryCopy.callNo, true),
      if (primaryCopy.inDate.isNotEmpty) ('入藏日期', primaryCopy.inDate, false),
      if (primaryCopy.propNo.isNotEmpty) ('财产号', primaryCopy.propNo, true),
      ('匹配复本数', '${detail.matchedCopies.length} 册（以 OPAC 实时为准）', false),
    ];

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.4),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  '书目档案',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Spacer(),
                Text(
                  '智慧山体已精准匹配',
                  style: TextStyle(
                    fontSize: 11,
                    color: colorScheme.primary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Divider(height: 1),
            for (var i = 0; i < rows.length; i++) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    SizedBox(
                      width: 82,
                      child: Text(
                        rows[i].$1,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        rows[i].$2,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    if (rows[i].$3)
                      IconButton(
                        tooltip: '复制${rows[i].$1}',
                        icon: const Icon(Icons.copy_rounded, size: 16),
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                        onPressed: () => _copy(rows[i].$1, rows[i].$2),
                      ),
                  ],
                ),
              ),
              if (i != rows.length - 1) const Divider(height: 1),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildRelatedSection(
    ThemeData theme,
    ColorScheme colorScheme,
    List<LibraryBookCopy> relatedBooks,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 10),
          child: Text(
            '同分类号相关藏书（${relatedBooks.length}）',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        for (var i = 0; i < relatedBooks.length; i++)
          AppEntrance.staggered(
            index: i,
            maxAnimatedIndex: 6,
            slideOffset: const Offset(0, 0.04),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppPressable(
                child: Card(
                  margin: EdgeInsets.zero,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(
                      color: colorScheme.outlineVariant.withValues(alpha: 0.35),
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => _openOpac(
                      isbn: relatedBooks[i].isbn,
                      title: relatedBooks[i].title,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          BookCoverView(
                            title: relatedBooks[i].title,
                            callNo: relatedBooks[i].callNo,
                            isbn: relatedBooks[i].isbn,
                            width: 42,
                            height: 58,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  relatedBooks[i].title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  [
                                    if (relatedBooks[i].author.isNotEmpty)
                                      relatedBooks[i].author,
                                    if (relatedBooks[i].pubYear.isNotEmpty)
                                      relatedBooks[i].pubYear,
                                  ].join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 20,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _ChipTag extends StatelessWidget {
  const _ChipTag({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}
