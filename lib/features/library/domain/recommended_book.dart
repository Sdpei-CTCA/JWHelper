import 'package:JWHelper/features/library/domain/library_book.dart';

/// 馆藏查书主页「为你推荐」单条推荐结果。
class RecommendedBook {
  const RecommendedBook({
    required this.book,
    required this.reason,
    this.sourceTag = '',
    this.score = 0.0,
  });

  final LibraryBookSummary book;
  final String reason;
  final String sourceTag;
  final double score;
}
