part of '../library_screen.dart';

class _CategoryTabChip extends StatelessWidget {
  const _CategoryTabChip({
    required this.label,
    required this.selected,
    required this.badgeCount,
    required this.color,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final int badgeCount;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppPressable(
      pressedScale: 0.95,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : AppMotion.fast,
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: selected
                  ? color.withValues(alpha: 0.14)
                  : theme.colorScheme.surfaceContainerHighest
                      .withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: selected
                    ? color.withValues(alpha: 0.45)
                    : Colors.transparent,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                    color: selected
                        ? color
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                if (badgeCount > 0) ...[
                  const SizedBox(width: 5),
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.error,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ArticleTileCard extends StatelessWidget {
  const _ArticleTileCard({
    required this.article,
    required this.accentColor,
    required this.onTap,
  });

  final LibraryArticle article;
  final Color accentColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return RepaintBoundary(
      child: AppPressable(
        child: Card(
          margin: EdgeInsets.zero,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color: article.isNew
                  ? colorScheme.error.withValues(alpha: 0.32)
                  : colorScheme.outlineVariant.withValues(alpha: 0.38),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 3.5,
                    height: 36,
                    margin: const EdgeInsets.only(top: 2, right: 10),
                    decoration: BoxDecoration(
                      color: article.isNew
                          ? colorScheme.error
                          : accentColor.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          article.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            height: 1.35,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Row(
                          children: [
                            if (article.dateText.isNotEmpty)
                              Text(
                                article.dateText,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: 11.5,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            if (article.isNew) ...[
                              if (article.dateText.isNotEmpty)
                                const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: colorScheme.error.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  'NEW',
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.bold,
                                    color: colorScheme.error,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 8, left: 4),
                    child: Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: colorScheme.onSurfaceVariant,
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

class _BookResultCard extends StatelessWidget {
  const _BookResultCard({
    required this.book,
    this.heroTag,
    required this.onTap,
    this.onToggleFavorite,
  });

  final LibraryBookSummary book;
  final String? heroTag;
  final VoidCallback onTap;
  final VoidCallback? onToggleFavorite;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final campusHint = book.campusHint;

    return RepaintBoundary(
      child: AppPressable(
        child: Card(
          margin: EdgeInsets.zero,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: colorScheme.outlineVariant.withValues(alpha: 0.4),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Selector<LibraryProvider, String?>(
                    selector: (_, p) => p.knownIsbnFor(book),
                    builder: (_, isbn, _) => BookCoverView(
                      title: book.title,
                      callNo: book.callNo,
                      isbn: isbn,
                      bookrecno: book.bookrecno,
                      heroTag: heroTag,
                    ),
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        book.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.bold,
                          height: 1.3,
                        ),
                      ),
                      if (book.author.isNotEmpty) ...[
                        const SizedBox(height: 5),
                        Text(
                          book.author,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      if (book.publisher.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          book.publisher,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant
                                .withValues(alpha: 0.85),
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          _SmallTag(
                            label: book.clcCategory,
                            color: colorScheme.primary,
                          ),
                          if (book.callNo.isNotEmpty)
                            _SmallTag(
                              label: book.callNo,
                              color: colorScheme.secondary,
                            ),
                          if (campusHint != null)
                            _SmallTag(
                              label: campusHint,
                              color: colorScheme.tertiary,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (onToggleFavorite != null)
                      Selector<LibraryProvider, bool>(
                        selector: (_, p) => p.isFavorite(book),
                        builder: (_, isFav, _) => IconButton(
                          tooltip: isFav ? '取消收藏' : '加入收藏书架',
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            isFav
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            size: 19,
                            color: isFav
                                ? colorScheme.error
                                : colorScheme.onSurfaceVariant,
                          ),
                          onPressed: onToggleFavorite,
                        ),
                      ),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 20,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ],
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

class _BorrowSummaryCard extends StatelessWidget {
  const _BorrowSummaryCard({required this.summary});

  final BorrowSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
        child: Row(
          children: [
            _MetricCell(
              label: '当前在借',
              rawNumber: '${summary.noReturn}',
              color: colorScheme.primary,
              theme: theme,
            ),
            _MetricCell(
              label: '即将到期',
              rawNumber: '${summary.nearToEnd}',
              color: summary.nearToEnd > 0
                  ? Colors.orange.shade700
                  : colorScheme.onSurfaceVariant,
              theme: theme,
            ),
            _MetricCell(
              label: '已逾期',
              rawNumber: '${summary.overdue}',
              color: summary.overdue > 0
                  ? colorScheme.error
                  : colorScheme.onSurfaceVariant,
              theme: theme,
            ),
            _MetricCell(
              label: '逾期欠费',
              prefix: '¥',
              rawNumber: summary.overdueMoney > 0
                  ? summary.overdueMoney.toStringAsFixed(2)
                  : '0',
              color: summary.overdueMoney > 0
                  ? colorScheme.error
                  : colorScheme.onSurfaceVariant,
              theme: theme,
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricCell extends StatelessWidget {
  const _MetricCell({
    required this.label,
    required this.rawNumber,
    required this.color,
    required this.theme,
    this.prefix = '',
  });

  final String label;
  final String rawNumber;
  final Color color;
  final ThemeData theme;
  final String prefix;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: 20,
      fontWeight: FontWeight.bold,
      color: color,
    );
    return Expanded(
      child: Column(
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              if (prefix.isNotEmpty)
                Text(
                  prefix,
                  style: style.copyWith(fontSize: 15),
                ),
              AppAnimatedNumber(
                rawText: rawNumber,
                style: style,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 11.5,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _BorrowRecordCard extends StatelessWidget {
  const _BorrowRecordCard({
    required this.record,
    required this.referenceDate,
    required this.onTapOpac,
  });

  final BorrowRecord record;
  final DateTime referenceDate;
  final VoidCallback onTapOpac;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final remaining = record.isReturned ? null : record.daysRemaining(referenceDate);

    String? badgeLabel;
    Color badgeColor = colorScheme.primary;
    if (record.isReturned) {
      badgeLabel = '已归还';
      badgeColor = colorScheme.onSurfaceVariant;
    } else if (remaining != null) {
      if (remaining < 0) {
        badgeLabel = '已逾期 ${remaining.abs()} 天';
        badgeColor = colorScheme.error;
      } else if (remaining == 0) {
        badgeLabel = '今日到期';
        badgeColor = Colors.orange.shade800;
      } else if (remaining <= 3) {
        badgeLabel = '剩 $remaining 天';
        badgeColor = Colors.orange.shade700;
      } else {
        badgeLabel = '剩 $remaining 天';
        badgeColor = Colors.teal.shade600;
      }
    }

    return RepaintBoundary(
      child: AppPressable(
        child: Card(
          margin: EdgeInsets.zero,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: colorScheme.outlineVariant.withValues(alpha: 0.4),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTapOpac,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          record.title,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      if (badgeLabel != null) ...[
                        const SizedBox(width: 8),
                        _SmallTag(label: badgeLabel, color: badgeColor),
                      ],
                    ],
                  ),
                  if (record.author.isNotEmpty || record.callNo.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Text(
                      [
                        if (record.author.isNotEmpty) record.author,
                        if (record.callNo.isNotEmpty) '分类号 ${record.callNo}',
                      ].join(' · '),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 14,
                    runSpacing: 4,
                    children: [
                      if (record.borrowDate.isNotEmpty)
                        Text(
                          '借出：${record.borrowDate}',
                          style: theme.textTheme.bodySmall,
                        ),
                      if (!record.isReturned && record.dueDate.isNotEmpty)
                        Text(
                          '应还：${record.dueDate}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      if (record.isReturned && record.returnDate.isNotEmpty)
                        Text(
                          '归还：${record.returnDate}',
                          style: theme.textTheme.bodySmall,
                        ),
                      if (record.location.isNotEmpty)
                        Text(
                          '地点：${record.location}',
                          style: theme.textTheme.bodySmall,
                        ),
                    ],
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

class _SmallTag extends StatelessWidget {
  const _SmallTag({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(7),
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
