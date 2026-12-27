import 'package:flutter_test/flutter_test.dart';
import 'package:JWHelper/features/library/domain/borrow_record.dart';
import 'package:JWHelper/features/library/domain/favorite_book.dart';
import 'package:JWHelper/features/library/domain/library_book.dart';
import 'package:JWHelper/features/library/domain/library_recommendation_engine.dart';
import 'package:JWHelper/features/library/domain/opac_book_enrichment.dart';

void main() {
  final sampleLoanRank = [
    const OpacLoanRankEntry(
      rank: 1,
      bookrecno: '78242',
      title: '平凡的世界．第一部',
      author: '路遥著',
      loanCount: 201,
    ),
    const OpacLoanRankEntry(
      rank: 2,
      bookrecno: '78243',
      title: '平凡的世界．第二部',
      author: '路遥著',
      loanCount: 144,
    ),
    const OpacLoanRankEntry(
      rank: 3,
      bookrecno: '10354',
      title: '篮球规则',
      author: '国家体委编',
      loanCount: 155,
    ),
    const OpacLoanRankEntry(
      rank: 4,
      bookrecno: '127818',
      title: '边城',
      author: '沈从文著',
      loanCount: 130,
    ),
    const OpacLoanRankEntry(
      rank: 5,
      bookrecno: '201094',
      title: '媒介与传播研究方法',
      author: '伯格著',
      loanCount: 118,
    ),
    const OpacLoanRankEntry(
      rank: 6,
      bookrecno: '300001',
      title: '运动生理学基础',
      author: '王瑞元主编',
      loanCount: 95,
    ),
    const OpacLoanRankEntry(
      rank: 7,
      bookrecno: '300002',
      title: '体育心理学',
      author: '季浏主编',
      loanCount: 90,
    ),
  ];

  test('cold start falls back to 5 diverse OPAC loan rank books without duplicate series', () {
    final recs = LibraryRecommendationEngine.recommend(
      favorites: const [],
      currentBorrows: const [],
      historyBorrows: const [],
      candidates: const [],
      loanRank: sampleLoanRank,
      limit: 5,
    );

    expect(recs.length, 5);
    final titles = recs.map((e) => e.book.title).toList();
    // 同系列《平凡的世界》第一/二部不应同时出现在同一批 5 本中
    expect(
      titles.where((t) => t.startsWith('平凡的世界')).length,
      1,
    );
    expect(recs.first.reason, contains('馆藏借阅 Top'));
  });

  test('personalized recommend excludes favorited/borrowed books and supports batch rotation', () {
    final now = DateTime(2026, 12, 27);
    final favorites = [
      FavoriteBook(
        id: 'recno:143235',
        title: '哲学健身馆',
        author: '史蒂芬·劳著',
        callNo: 'B-49',
        fullCallNo: 'B-49/16',
        bookrecno: '143235',
        subject: '哲学',
        status: ReadingStatus.reading,
        addedAt: now,
        updatedAt: now,
      ),
    ];
    const borrows = [
      BorrowRecord(
        title: '边城',
        author: '沈从文著',
        callNo: 'I246',
      ),
    ];

    final candidates = [
      const RecommendationCandidate(
        book: LibraryBookSummary(
          title: '哲学健身馆',
          callNo: 'B-49',
          bookrecno: '143235',
        ),
        reason: '已收藏应被过滤',
        baseScore: 99,
      ),
      for (var i = 1; i <= 7; i++)
        RecommendationCandidate(
          book: LibraryBookSummary(
            title: '哲学思辨导论$i',
            author: '作者$i',
            callNo: 'B-49',
            bookrecno: '9000$i',
          ),
          reason: '与你收藏的《哲学健身馆》同属 B-49',
          sourceTag: 'B-49',
          baseScore: 2.5,
        ),
    ];

    final batch0 = LibraryRecommendationEngine.recommend(
      favorites: favorites,
      currentBorrows: borrows,
      historyBorrows: const [],
      candidates: candidates,
      loanRank: sampleLoanRank,
      batchOffset: 0,
      limit: 5,
    );

    expect(batch0.length, 5);
    expect(batch0.any((e) => e.book.bookrecno == '143235'), isFalse);
    expect(batch0.any((e) => e.book.title == '边城'), isFalse);
    expect(batch0.first.book.callNo, 'B-49');

    final batch1 = LibraryRecommendationEngine.recommend(
      favorites: favorites,
      currentBorrows: borrows,
      historyBorrows: const [],
      candidates: candidates,
      loanRank: sampleLoanRank,
      batchOffset: 1,
      limit: 5,
    );
    expect(batch1.length, 5);
    expect(
      batch1.map((e) => e.book.title).toSet(),
      isNot(equals(batch0.map((e) => e.book.title).toSet())),
    );
  });
}
