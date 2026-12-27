import 'package:JWHelper/features/library/domain/borrow_record.dart';
import 'package:JWHelper/features/library/domain/favorite_book.dart';
import 'package:JWHelper/features/library/domain/library_book.dart';
import 'package:JWHelper/features/library/domain/opac_book_enrichment.dart';
import 'package:JWHelper/features/library/domain/recommended_book.dart';

/// 单条候选推荐书目及其来源召回信息。
class RecommendationCandidate {
  const RecommendationCandidate({
    required this.book,
    required this.reason,
    this.sourceTag = '',
    this.baseScore = 1.0,
  });

  final LibraryBookSummary book;
  final String reason;
  final String sourceTag;
  final double baseScore;
}

/// 图书馆真实馆藏 5 本推荐引擎（纯 Dart，零副作用，便于完整单元测试）。
///
/// 策略：
/// 1. 结合「图书收藏（在读 1.4 / 想读 1.2 / 已读 1.0）」与「借阅记录（0.8）」构建兴趣画像；
/// 2. 排除用户已收藏与已借阅书目（按 `bookrecno` 与规范化书名双重去重）；
/// 3. 对同分类馆藏、主题/作者检索候选与 OPAC 热门借阅榜候选统一打分；
/// 4. 强制系列多样性（避免同一套书第一/二/三部霸榜）与作者多样性（单批同作者最多 2 本）；
/// 5. 支持 `batchOffset` 轮换实现「换一批」，无收藏无借阅时自动降级展示 OPAC 热门馆藏 5 本。
class LibraryRecommendationEngine {
  const LibraryRecommendationEngine._();

  static List<RecommendedBook> recommend({
    required List<FavoriteBook> favorites,
    required List<BorrowRecord> currentBorrows,
    required List<BorrowRecord> historyBorrows,
    required List<RecommendationCandidate> candidates,
    required List<OpacLoanRankEntry> loanRank,
    int batchOffset = 0,
    int limit = 5,
  }) {
    if (limit <= 0) return const [];

    // 1. 排除已收藏 / 已借阅书目
    final excludedRecnos = <String>{};
    final excludedTitles = <String>{};
    for (final fav in favorites) {
      if (fav.bookrecno.trim().isNotEmpty) {
        excludedRecnos.add(fav.bookrecno.trim());
      }
      excludedTitles.add(_normalizeTitle(fav.title));
    }
    for (final borrow in [...currentBorrows, ...historyBorrows]) {
      final norm = _normalizeTitle(borrow.title);
      if (norm.isNotEmpty) excludedTitles.add(norm);
    }

    bool isExcluded(LibraryBookSummary book) {
      if (book.title.trim().isEmpty) return true;
      final rec = book.bookrecno.trim();
      if (rec.isNotEmpty && excludedRecnos.contains(rec)) return true;
      if (excludedTitles.contains(_normalizeTitle(book.title))) return true;
      return false;
    }

    // 2. 构建用户兴趣画像（分类号 / 二级类目 / 主题词 / 作者）
    final callNoWeights = <String, double>{};
    final prefixWeights = <String, double>{};
    final subjectWeights = <String, double>{};
    final authorWeights = <String, double>{};

    void addSignal({
      required String callNo,
      required String author,
      String subject = '',
      required double weight,
    }) {
      final c = callNo.trim().toUpperCase().split('/').first;
      if (c.isNotEmpty) {
        callNoWeights[c] = (callNoWeights[c] ?? 0) + weight;
        final prefix = _callNoPrefix(c);
        if (prefix.isNotEmpty) {
          prefixWeights[prefix] = (prefixWeights[prefix] ?? 0) + weight * 0.7;
        }
      }
      final cleanAuthor = normalizeAuthor(author);
      if (cleanAuthor.length >= 2) {
        authorWeights[cleanAuthor] = (authorWeights[cleanAuthor] ?? 0) + weight;
      }
      if (subject.trim().isNotEmpty) {
        for (final tag in subject.split(RegExp(r'[;；,，、/\s]+'))) {
          final t = tag.trim();
          if (t.length >= 2) {
            subjectWeights[t] = (subjectWeights[t] ?? 0) + weight;
          }
        }
      }
    }

    for (final fav in favorites) {
      final w = switch (fav.status) {
        ReadingStatus.reading => 1.4,
        ReadingStatus.wantToRead => 1.2,
        ReadingStatus.finished => 1.0,
      };
      addSignal(
        callNo: fav.displayCallNo,
        author: fav.author,
        subject: fav.subject,
        weight: w,
      );
    }
    for (final borrow in [...currentBorrows, ...historyBorrows]) {
      addSignal(
        callNo: borrow.callNo,
        author: borrow.author,
        weight: 0.8,
      );
    }

    final hasUserSignals = callNoWeights.isNotEmpty ||
        subjectWeights.isNotEmpty ||
        authorWeights.isNotEmpty;

    // 3. 汇总并去重候选池
    final poolByKey = <String, RecommendedBook>{};

    void consider(RecommendationCandidate item) {
      if (isExcluded(item.book)) return;
      final key = item.book.bookrecno.trim().isNotEmpty
          ? 'recno:${item.book.bookrecno.trim()}'
          : 'title:${_normalizeTitle(item.book.title)}';

      var score = item.baseScore;
      final c = item.book.callNo.trim().toUpperCase().split('/').first;
      if (c.isNotEmpty) {
        score += (callNoWeights[c] ?? 0) * 2.2;
        score += (prefixWeights[_callNoPrefix(c)] ?? 0) * 1.1;
      }
      final a = normalizeAuthor(item.book.author);
      if (a.isNotEmpty) {
        score += (authorWeights[a] ?? 0) * 1.8;
      }
      for (final entry in subjectWeights.entries) {
        if (item.book.title.contains(entry.key)) {
          score += entry.value * 1.4;
        }
      }
      if (item.book.availableCount > 0) {
        score += 0.35;
      }

      final next = RecommendedBook(
        book: item.book,
        reason: item.reason,
        sourceTag: item.sourceTag,
        score: score,
      );
      final existing = poolByKey[key];
      if (existing == null || next.score > existing.score) {
        poolByKey[key] = next;
      }
    }

    for (final c in candidates) {
      consider(c);
    }

    // 合并 OPAC 热门借阅榜作为冷启动与补位兜底（低基础分，确保个性化候选优先）
    for (final entry in loanRank) {
      final summary = entry.toSummary();
      final rankBonus = ((50 - entry.rank).clamp(0, 50) / 50.0) * 0.6;
      consider(
        RecommendationCandidate(
          book: summary,
          reason: entry.loanCount > 0
              ? '馆藏借阅 Top ${entry.rank} · 借阅 ${entry.loanCount} 次'
              : '馆藏热门借阅 Top ${entry.rank}',
          sourceTag: hasUserSignals ? '热门补位' : '馆藏热门',
          baseScore: (hasUserSignals ? 0.45 : 2.0) + rankBonus,
        ),
      );
    }

    if (poolByKey.isEmpty) return const [];

    final ranked = poolByKey.values.toList()
      ..sort((a, b) {
        final cmp = b.score.compareTo(a.score);
        if (cmp != 0) return cmp;
        return a.book.title.compareTo(b.book.title);
      });

    // 4. 先做系列/作者多样性筛选，得到高质量去重序列
    final diverse = <RecommendedBook>[];
    final seenSeries = <String>{};
    final authorCounts = <String, int>{};
    for (final item in ranked) {
      final seriesKey = _seriesKey(item.book.title);
      if (seriesKey.isNotEmpty && !seenSeries.add(seriesKey)) {
        continue;
      }
      final authorKey = normalizeAuthor(item.book.author);
      if (authorKey.length >= 2) {
        final count = authorCounts[authorKey] ?? 0;
        if (count >= 2) continue;
        authorCounts[authorKey] = count + 1;
      }
      diverse.add(item);
    }

    // 若多样性过滤后仍不足 limit，用剩余 ranked 补足
    if (diverse.length < limit) {
      final existingKeys = diverse.map((e) => e.book.stableKey).toSet();
      for (final item in ranked) {
        if (diverse.length >= limit) break;
        if (existingKeys.add(item.book.stableKey)) {
          diverse.add(item);
        }
      }
    }

    if (diverse.length <= limit) return diverse;

    // 5. 按 batchOffset 在候选窗口内轮换 5 本，支持「换一批」
    final windowSize = diverse.length.clamp(limit, 25);
    final window = diverse.sublist(0, windowSize);
    final start = (batchOffset.abs() * limit) % window.length;
    final picked = <RecommendedBook>[];
    for (var i = 0; i < limit; i++) {
      picked.add(window[(start + i) % window.length]);
    }
    return picked;
  }

  /// 提取用户最高权重的几个分类号（供 Provider 按分类号召回同馆藏相关书目）。
  static List<({String callNo, String seedTitle, bool fromFavorite})>
      topSeedCallNos({
    required List<FavoriteBook> favorites,
    required List<BorrowRecord> currentBorrows,
    required List<BorrowRecord> historyBorrows,
    int maxCount = 3,
  }) {
    final scores = <String, ({double score, String title, bool fromFav})>{};

    void record(String rawCallNo, String title, double weight, bool fromFav) {
      final c = rawCallNo.trim().toUpperCase().split('/').first;
      if (c.isEmpty) return;
      final prev = scores[c];
      if (prev == null) {
        scores[c] = (score: weight, title: title, fromFav: fromFav);
      } else {
        scores[c] = (
          score: prev.score + weight,
          title: prev.fromFav ? prev.title : title,
          fromFav: prev.fromFav || fromFav,
        );
      }
    }

    for (final fav in favorites) {
      final w = switch (fav.status) {
        ReadingStatus.reading => 1.4,
        ReadingStatus.wantToRead => 1.2,
        ReadingStatus.finished => 1.0,
      };
      record(fav.displayCallNo, fav.title, w, true);
    }
    for (final b in [...currentBorrows, ...historyBorrows]) {
      record(b.callNo, b.title, 0.8, false);
    }

    final sorted = scores.entries.toList()
      ..sort((a, b) => b.value.score.compareTo(a.value.score));

    return [
      for (final e in sorted.take(maxCount))
        (
          callNo: e.key,
          seedTitle: e.value.title,
          fromFavorite: e.value.fromFav,
        ),
    ];
  }

  /// 提取用户最高权重的 1~2 个主题词/作者关键词（供搜索补位召回）。
  static List<({String keyword, String label})> topSeedKeywords({
    required List<FavoriteBook> favorites,
    int maxCount = 2,
  }) {
    final scores = <String, ({double score, String label})>{};
    for (final fav in favorites) {
      final w = switch (fav.status) {
        ReadingStatus.reading => 1.4,
        ReadingStatus.wantToRead => 1.2,
        ReadingStatus.finished => 1.0,
      };
      if (fav.subject.trim().isNotEmpty) {
        for (final tag in fav.subject.split(RegExp(r'[;；,，、/\s]+'))) {
          final t = tag.trim();
          if (t.length >= 2) {
            final prev = scores[t];
            scores[t] = (
              score: (prev?.score ?? 0) + w * 1.2,
              label: '同主题：$t',
            );
          }
        }
      }
      final author = normalizeAuthor(fav.author);
      if (author.length >= 2 && author.length <= 12) {
        final prev = scores[author];
        scores[author] = (
          score: (prev?.score ?? 0) + w,
          label: '同作者：$author',
        );
      }
    }

    final sorted = scores.entries.toList()
      ..sort((a, b) => b.value.score.compareTo(a.value.score));
    return [
      for (final e in sorted.take(maxCount))
        (keyword: e.key, label: e.value.label),
    ];
  }

  static String normalizeAuthor(String raw) {
    return raw
        .replaceAll(RegExp(r'[\(（\[【][^\)）\]】]*[\)）\]】]'), '')
        .replaceAll(RegExp(r'(?:主编|编著|编|著|译|等)+$'), '')
        .replaceAll(RegExp(r'\s+'), '')
        .trim();
  }

  static String _normalizeTitle(String raw) {
    return raw
        .replaceAll(RegExp(r'[\.．]\s*[\(（](?:日照|济南)[\)）]\s*$'), '')
        .replaceAll(RegExp(r'\s*[\(（](?:日照|济南)[\)）]\s*$'), '')
        .replaceAll(RegExp(r'[\s:：·．\-—_《》()（）\[\]【】]'), '')
        .toLowerCase();
  }

  static String _seriesKey(String raw) {
    final base = raw
        .replaceAll(RegExp(r'[\.．·:：]\s*第?[一二三四五六七八九十\d]+[部卷册辑集].*$'), '')
        .replaceAll(RegExp(r'[\(（][上下中\d一二三四五]+[\)）]\s*$'), '')
        .replaceAll(RegExp(r'\s+'), '')
        .trim()
        .toLowerCase();
    return base.length >= 2 ? base : _normalizeTitle(raw);
  }

  static String _callNoPrefix(String callNo) {
    final m = RegExp(r'^([A-Z]\d{0,3})').firstMatch(callNo);
    return m?.group(1) ?? (callNo.isNotEmpty ? callNo[0] : '');
  }
}
