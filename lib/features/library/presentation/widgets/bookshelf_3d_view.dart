import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:JWHelper/features/library/data/book_cover_service.dart';
import 'package:JWHelper/features/library/domain/favorite_book.dart';
import 'package:JWHelper/features/library/domain/library_book.dart';
import 'package:JWHelper/features/library/presentation/library_provider.dart';
import 'package:JWHelper/features/library/presentation/widgets/book_cover_badge.dart';
import 'package:JWHelper/shared/motion/app_motion.dart';

/// 复刻并精修 `BookTrade`（`Bookshelf.vue` + `BookItem.vue`）的立体磨砂书架：
/// - 书本底部紧贴书架托板，带贴地接触阴影，消除悬浮割裂感；
/// - 书脊自动复用真实封面的高斯模糊底纹（无封面时采用中图分类精装配色）与圆柱立体光影；
/// - 中英文混排书名自动横向旋转竖排，纯中文竖排，彻底告别生硬单字折行；
/// - 点选书脊时无缝展开带书脊折痕与右侧书页切口的实体精装封面，零四角灰边。
class GlassBookshelfRow extends StatelessWidget {
  const GlassBookshelfRow({
    super.key,
    required this.title,
    required this.books,
    required this.selectedBookId,
    required this.onSelectBook,
    required this.onOpenBook,
    this.accentColor,
  });

  final String title;
  final List<FavoriteBook> books;
  final String? selectedBookId;
  final ValueChanged<FavoriteBook> onSelectBook;
  final ValueChanged<FavoriteBook> onOpenBook;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final accent = accentColor ?? colorScheme.primary;

    final alcoveTop = isDark
        ? colorScheme.surfaceContainerLow.withValues(alpha: 0.45)
        : colorScheme.surfaceContainerLow.withValues(alpha: 0.65);
    final alcoveBottom = isDark
        ? colorScheme.surfaceContainer.withValues(alpha: 0.78)
        : colorScheme.surfaceContainerHigh.withValues(alpha: 0.52);

    final plankTop = isDark
        ? const Color(0xFF2D313B)
        : const Color(0xFFF3F4F8);
    final plankFrontTop = isDark
        ? const Color(0xFF242832)
        : const Color(0xFFE6E9F0);
    final plankFrontBottom = isDark
        ? const Color(0xFF191C24)
        : const Color(0xFFD5DAE5);

    return RepaintBoundary(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
          child: Row(
            children: [
              Container(
                width: 3.5,
                height: 15,
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.3,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${books.length} 本',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: accent,
                  ),
                ),
              ),
            ],
          ),
        ),
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [alcoveTop, alcoveBottom],
            ),
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.08)
                  : Colors.white.withValues(alpha: 0.85),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.06),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 书本放置区：底部 padding = 0，使书本稳稳立在托板上
              SizedBox(
                height: 196,
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(18, 16, 22, 0),
                  itemCount: books.length,
                  itemBuilder: (context, index) {
                    final book = books[index];
                    final isSelected = book.id == selectedBookId;
                    return BookSpine3DItem(
                      key: ValueKey<String>('spine_${book.id}'),
                      book: book,
                      index: index,
                      selected: isSelected,
                      onTap: () {
                        if (isSelected) {
                          onOpenBook(book);
                        } else {
                          onSelectBook(book);
                        }
                      },
                    );
                  },
                ),
              ),
              // 书架托板顶面（承托书本的微透视平面）
              Container(
                height: 5,
                decoration: BoxDecoration(
                  color: plankTop,
                  border: Border(
                    top: BorderSide(
                      color: Colors.black.withValues(
                        alpha: isDark ? 0.25 : 0.05,
                      ),
                      width: 0.8,
                    ),
                  ),
                ),
              ),
              // 书架托板前立面（磨砂厚度边沿 + 顶部高光棱线）
              Container(
                height: 11,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [plankFrontTop, plankFrontBottom],
                  ),
                  border: Border(
                    top: BorderSide(
                      color: Colors.white.withValues(
                        alpha: isDark ? 0.14 : 0.92,
                      ),
                      width: 1,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
      ),
    );
  }
}

/// 单个实体精装 3D 书脊组件：
/// - 自动加载 ISBN 封面字节，使书脊与展开封面色调完全协调统一；
/// - 展开时书脊与正面封面 0px 无缝衔接，附带书脊折痕与右侧书页切口质感。
class BookSpine3DItem extends StatefulWidget {
  const BookSpine3DItem({
    super.key,
    required this.book,
    required this.index,
    required this.selected,
    required this.onTap,
  });

  final FavoriteBook book;
  final int index;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<BookSpine3DItem> createState() => _BookSpine3DItemState();
}

class _BookSpine3DItemState extends State<BookSpine3DItem>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _curve;

  Uint8List? _coverBytes;
  String _requestedIsbn = '';
  bool _lastAutoCoverEnabled = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      value: widget.selected ? 1.0 : 0.0,
    );
    _curve = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
  }

  @override
  void didUpdateWidget(covariant BookSpine3DItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.book.isbn != widget.book.isbn ||
        oldWidget.book.bookrecno != widget.book.bookrecno) {
      _coverBytes = null;
      _requestedIsbn = '';
    }
    if (oldWidget.selected != widget.selected) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _controller.value = widget.selected ? 1.0 : 0.0;
      } else if (widget.selected) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _syncCoverLoad(BuildContext context) {
    LibraryProvider? provider;
    var enabled = false;
    try {
      provider = Provider.of<LibraryProvider>(context, listen: false);
      enabled = context.select<LibraryProvider, bool>((p) => p.autoFetchCovers);
    } on ProviderNotFoundException {
      provider = null;
    }
    if (provider == null) return;

    final cleanIsbn = BookCoverService.normalizeIsbn(widget.book.isbn);
    final cleanRecno = widget.book.bookrecno.trim();
    if (!enabled) {
      if (_coverBytes != null || _lastAutoCoverEnabled) {
        _coverBytes = null;
        _requestedIsbn = '';
        _lastAutoCoverEnabled = false;
      }
      return;
    }
    _lastAutoCoverEnabled = true;

    final reqKey = '$cleanIsbn|$cleanRecno';
    if ((cleanIsbn.isEmpty && cleanRecno.isEmpty) || _requestedIsbn == reqKey) {
      return;
    }
    _requestedIsbn = reqKey;
    provider
        .loadBookCover(cleanIsbn, bookrecno: cleanRecno)
        .then((bytes) {
      if (!mounted || _requestedIsbn != reqKey) return;
      if (bytes != null && bytes.isNotEmpty) {
        setState(() => _coverBytes = bytes);
      }
    });
  }

  double _bookHeight() {
    final delta = (widget.book.title.length * 3 + widget.index * 5) % 16;
    return 156.0 + delta;
  }

  @override
  Widget build(BuildContext context) {
    _syncCoverLoad(context);
    final height = _bookHeight();
    final (startColor, endColor) =
        BookCoverBadge.paletteForCallNo(widget.book.displayCallNo);
    final bytes = _coverBytes;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final coverCacheWidth = (114 * dpr).round().clamp(120, 420);

    return RepaintBoundary(
      child: GestureDetector(
        onTap: widget.onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedBuilder(
          animation: _curve,
          builder: (context, _) {
            final t = _curve.value.clamp(0.0, 1.0);
            // 未选中时书脊宽 38；选中展开封面时书脊自然收窄至 22，正面封面无缝滑出至 114
            final spineWidth = lerpDouble(38.0, 22.0, t)!;
            final coverWidth = 114.0 * t;
            final pageEdgeWidth = 3.0 * t;
            final liftY = -8.0 * t;
            final totalWidth = spineWidth + coverWidth + pageEdgeWidth;

            return Padding(
              padding: EdgeInsets.only(right: lerpDouble(5.0, 12.0, t)!),
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.bottomCenter,
                  children: [
                    // 书架底部的真实贴地接触阴影
                    Positioned(
                      bottom: 0,
                      child: Container(
                        width: totalWidth + 2,
                        height: 4,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(2),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(
                                alpha: lerpDouble(0.24, 0.14, t)!,
                              ),
                              blurRadius: lerpDouble(4, 10, t)!,
                              spreadRadius: 0.5,
                            ),
                          ],
                        ),
                      ),
                    ),
                    // 统一实体书体积（书脊 + 无缝折痕 + 封面 + 右侧书页切口）
                    Transform.translate(
                      offset: Offset(0, liftY),
                      child: Container(
                        width: totalWidth,
                        height: height,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.only(
                            topLeft: const Radius.circular(4),
                            bottomLeft: const Radius.circular(3),
                            topRight: Radius.circular(lerpDouble(4, 6, t)!),
                            bottomRight: Radius.circular(lerpDouble(3, 6, t)!),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(
                                alpha: lerpDouble(0.16, 0.24, t)!,
                              ),
                              blurRadius: lerpDouble(6, 16, t)!,
                              offset: Offset(
                                lerpDouble(1.5, 4.0, t)!,
                                lerpDouble(2.0, 8.0, t)!,
                              ),
                            ),
                          ],
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // 1) 书脊面（含封面模糊同色调底纹 + 圆柱立体高光）
                            SizedBox(
                              width: spineWidth,
                              child: _buildSpineFace(
                                startColor: startColor,
                                endColor: endColor,
                                coverBytes: bytes,
                                coverCacheWidth: coverCacheWidth,
                                openProgress: t,
                              ),
                            ),
                            // 2) 无缝展开的正面封面（左侧硬折痕 + 右侧微圆角）
                            if (coverWidth > 0.5)
                              SizedBox(
                                width: coverWidth,
                                child: ClipRect(
                                  child: OverflowBox(
                                    alignment: Alignment.centerLeft,
                                    minWidth: 114,
                                    maxWidth: 114,
                                    child: SizedBox(
                                      width: 114,
                                      height: height,
                                      child: _buildFrontCoverFace(
                                        startColor: startColor,
                                        endColor: endColor,
                                        coverBytes: bytes,
                                        coverCacheWidth: coverCacheWidth,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            // 3) 右侧实体书页切口
                            if (pageEdgeWidth > 0.5)
                              Container(
                                width: pageEdgeWidth,
                                decoration: const BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [
                                      Color(0xFFE7E2D6),
                                      Color(0xFFF7F4EC),
                                      Color(0xFFDCD6C8),
                                    ],
                                  ),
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
          },
        ),
      ),
    );
  }

  Widget _buildSpineFace({
    required Color startColor,
    required Color endColor,
    required Uint8List? coverBytes,
    required int coverCacheWidth,
    required double openProgress,
  }) {
    final title = widget.book.title.trim();
    return Stack(
      fit: StackFit.expand,
      children: [
        if (coverBytes != null) ...[
          // 复刻 BookTrade：以封面模糊图作为书脊底纹，使书脊与展开封面自然同色系
          ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
            child: Image.memory(
              coverBytes,
              fit: BoxFit.cover,
              cacheWidth: coverCacheWidth,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [startColor, endColor],
                  ),
                ),
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.36),
            ),
          ),
        ] else
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [startColor, endColor],
              ),
            ),
          ),
        // 圆柱书脊立体高光（左暗 -> 偏左高光 -> 右缘压暗，模拟真实弧面书脊）
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              stops: const [0.0, 0.22, 0.65, 1.0],
              colors: [
                Colors.black.withValues(alpha: 0.26),
                Colors.white.withValues(alpha: 0.16),
                Colors.transparent,
                Colors.black.withValues(alpha: 0.24),
              ],
            ),
          ),
        ),
        // 顶部与底部精细装帧烫印细线
        Positioned(
          top: 9,
          left: 5,
          right: 5,
          child: Container(
            height: 1,
            color: Colors.white.withValues(alpha: 0.32),
          ),
        ),
        Positioned(
          bottom: 9,
          left: 5,
          right: 5,
          child: Container(
            height: 1,
            color: Colors.white.withValues(alpha: 0.28),
          ),
        ),
        // 书脊文字：统一竖向正立排列（与中文书脊阅读习惯一致），展开时柔和淡出避免过窄挤压
        Opacity(
          opacity: (1.0 - openProgress * 0.75).clamp(0.25, 1.0),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 15, 4, 15),
            child: Center(
              child: Text(
                _stackVerticalTitle(title),
                textAlign: TextAlign.center,
                maxLines: 9,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  height: 1.18,
                  shadows: [
                    Shadow(
                      color: Color(0x88000000),
                      blurRadius: 2,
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

  Widget _buildFrontCoverFace({
    required Color startColor,
    required Color endColor,
    required Uint8List? coverBytes,
    required int coverCacheWidth,
  }) {
    return Stack(
      fit: StackFit.expand,
      children: [
        if (coverBytes != null)
          ColoredBox(
            color: Colors.white,
            child: Image.memory(
              coverBytes,
              fit: BoxFit.cover,
              cacheWidth: coverCacheWidth,
              filterQuality: FilterQuality.medium,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => _buildHardcoverFallback(
                startColor: startColor,
                endColor: endColor,
              ),
            ),
          )
        else
          _buildHardcoverFallback(startColor: startColor, endColor: endColor),
        // 左侧实体精装书脊折痕（与书脊 0px 无缝过渡）
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: 8,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                stops: const [0.0, 0.38, 0.7, 1.0],
                colors: [
                  Colors.black.withValues(alpha: 0.28),
                  Colors.black.withValues(alpha: 0.06),
                  Colors.white.withValues(alpha: 0.16),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHardcoverFallback({
    required Color startColor,
    required Color endColor,
  }) {
    final callNo = widget.book.displayCallNo;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [startColor, endColor],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 14, 10, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (callNo.isNotEmpty)
              Text(
                callNo,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.78),
                  fontSize: 9.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            const SizedBox(height: 8),
            Text(
              widget.book.title,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12.5,
                fontWeight: FontWeight.bold,
                height: 1.3,
              ),
            ),
            const Spacer(),
            if (widget.book.author.isNotEmpty)
              Text(
                widget.book.author,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.72),
                  fontSize: 10,
                ),
              ),
            const SizedBox(height: 6),
            Container(
              height: 2,
              width: 28,
              color: Colors.white.withValues(alpha: 0.38),
            ),
          ],
        ),
      ),
    );
  }

  static String _stackVerticalTitle(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'\s+'), '').trim();
    if (cleaned.isEmpty) return '';
    final chars = cleaned.runes.map((r) => String.fromCharCode(r)).toList();
    if (chars.length <= 9) {
      return chars.join('\n');
    }
    return '${chars.take(8).join('\n')}\n…';
  }
}

/// 选中书脊后在书架下方展开的玻璃速览卡片。
class SelectedBookPreviewCard extends StatelessWidget {
  const SelectedBookPreviewCard({
    super.key,
    required this.book,
    required this.onOpenDetail,
    required this.onCopyCallNo,
    required this.onChangeStatus,
    required this.onEditNote,
    required this.onRemove,
  });

  final FavoriteBook book;
  final VoidCallback onOpenDetail;
  final VoidCallback onCopyCallNo;
  final VoidCallback onChangeStatus;
  final VoidCallback onEditNote;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final callNo = book.displayCallNo;
    final clcLabel = LibraryBookSummary.resolveClcCategory(book.callNo);

    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: isDark
                ? colorScheme.surfaceContainerHigh.withValues(alpha: 0.85)
                : colorScheme.surfaceContainerLow.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: colorScheme.outlineVariant.withValues(alpha: 0.45),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GestureDetector(
                    onTap: onOpenDetail,
                    child: BookCoverView(
                      title: book.title,
                      callNo: callNo,
                      isbn: book.isbn,
                      bookrecno: book.bookrecno,
                      width: 62,
                      height: 86,
                    ),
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
                                  fontSize: 11,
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
                          runSpacing: 6,
                          children: [
                            if (callNo.isNotEmpty)
                              InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: onCopyCallNo,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colorScheme.secondaryContainer
                                        .withValues(alpha: 0.7),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        '索书号 $callNo',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color:
                                              colorScheme.onSecondaryContainer,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Icon(
                                        Icons.copy_rounded,
                                        size: 12,
                                        color: colorScheme.onSecondaryContainer,
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            else
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: colorScheme.surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  clcLabel,
                                  style: const TextStyle(fontSize: 11),
                                ),
                              ),
                            if (book.locationSummary.isNotEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: (book.isAvailable
                                          ? Colors.green
                                          : Colors.orange)
                                      .withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  book.locationSummary,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: book.isAvailable
                                        ? Colors.green.shade700
                                        : Colors.orange.shade800,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (book.note.trim().isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest
                        .withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '笔记：${book.note.trim()}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(height: 1.4),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: AppPressable(
                      child: FilledButton.tonalIcon(
                        onPressed: onOpenDetail,
                        icon: const Icon(Icons.menu_book_rounded, size: 16),
                        label: const Text('详情'),
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton.outlined(
                    tooltip: '切换阅读状态',
                    icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                    onPressed: onChangeStatus,
                  ),
                  const SizedBox(width: 4),
                  IconButton.outlined(
                    tooltip: '编辑读书笔记',
                    icon: const Icon(Icons.edit_note_rounded, size: 19),
                    onPressed: onEditNote,
                  ),
                  const SizedBox(width: 4),
                  IconButton.outlined(
                    tooltip: '移出收藏',
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      size: 18,
                      color: colorScheme.error,
                    ),
                    onPressed: onRemove,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
