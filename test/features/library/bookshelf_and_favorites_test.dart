import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:JWHelper/features/library/data/library_source.dart';
import 'package:JWHelper/features/library/data/opac_api_source.dart';
import 'package:JWHelper/features/library/domain/borrow_record.dart';
import 'package:JWHelper/features/library/domain/favorite_book.dart';
import 'package:JWHelper/features/library/domain/library_book.dart';
import 'package:JWHelper/features/library/domain/opac_book_enrichment.dart';
import 'package:JWHelper/features/library/presentation/library_provider.dart';
import 'package:JWHelper/features/library/presentation/widgets/bookshelf_3d_view.dart';
import 'package:JWHelper/features/library/presentation/widgets/library_favorites_tab.dart';

class _NoopLibrarySource implements LibrarySource {
  @override
  void updateCredentials({
    required String username,
    required String userToken,
    required String ctTicket,
    required String appCtTicket,
  }) {}

  @override
  Future<List<String>> fetchHotKeywords() async => const [];

  @override
  Future<List<LibraryBookSummary>> searchBooks({
    required String keyword,
    int type = 1,
    int page = 1,
    int pageCount = 15,
  }) async =>
      const [];

  @override
  Future<LibraryBookDetail> fetchBookDetail(LibraryBookSummary summary) async =>
      LibraryBookDetail(summary: summary);

  @override
  Future<BorrowSummary> fetchBorrowSummary() async => const BorrowSummary();

  @override
  Future<({List<BorrowRecord> records, String serverDate})> fetchBorrowList({
    required int state,
    int page = 1,
    int pageCount = 15,
  }) async =>
      (records: const <BorrowRecord>[], serverDate: '');
}

class _FakeOpacSource implements OpacApiSource {
  @override
  Future<OpacBookEnrichment?> fetchEnrichment(
    String bookrecno, {
    bool includeBiblio = true,
    bool forceRefresh = false,
  }) async =>
      null;

  @override
  Future<List<OpacLoanRankEntry>> fetchLoanRank({
    bool forceRefresh = false,
  }) async =>
      const [];

  @override
  void clearMemoryCache() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('FavoriteBook serialization and formatFindList work cleanly', () {
    final now = DateTime(2026, 12, 27, 12, 0);
    final book = FavoriteBook(
      id: 'recno:143235',
      title: '哲学健身馆',
      author: '史蒂芬·劳',
      callNo: 'B-49',
      fullCallNo: 'B-49/16',
      bookrecno: '143235',
      status: ReadingStatus.reading,
      note: '第三章很有意思',
      locationSummary: '济南_书库 在馆 2/3',
      availableCount: 2,
      totalCount: 3,
      addedAt: now,
      updatedAt: now,
    );

    final restored = FavoriteBook.fromJson(book.toJson());
    expect(restored.id, book.id);
    expect(restored.displayCallNo, 'B-49/16');
    expect(restored.status, ReadingStatus.reading);
    expect(restored.note, '第三章很有意思');

    final listText = FavoriteBook.formatFindList([restored]);
    expect(listText, contains('《哲学健身馆》'));
    expect(listText, contains('B-49/16'));
    expect(listText, contains('济南_书库 在馆 2/3'));
    expect(listText, contains('第三章很有意思'));
  });

  testWidgets('LibraryFavoritesTab renders 3D bookshelf, expands preview on tap, and switches to list mode',
      (tester) async {
    final provider = LibraryProvider(
      source: _NoopLibrarySource(),
      opacSource: _FakeOpacSource(),
    );
    await provider.toggleFavorite(
      const LibraryBookSummary(
        title: '哲学健身馆',
        author: '史蒂芬·劳',
        callNo: 'B-49',
        bookrecno: '143235',
      ),
      status: ReadingStatus.reading,
      enrichment: OpacBookEnrichment(
        bookrecno: '143235',
        fullCallNo: 'B-49/16',
        holdings: const [
          OpacHoldingItem(
            recno: '1',
            barcode: '00346631',
            callNo: 'B-49/16',
            curLocalCode: 'jinan_sk',
            curLocalName: '济南_书库',
            stateCode: 2,
            stateName: '在馆',
          ),
        ],
        fetchedAt: DateTime(2026, 12, 27),
      ),
      preferredCampus: '济南',
    );

    await tester.pumpWidget(
      ChangeNotifierProvider<LibraryProvider>.value(
        value: provider,
        child: MaterialApp(
          home: Scaffold(
            body: LibraryFavoritesTab(
              preferredCampus: '济南',
              onGoExplore: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(GlassBookshelfRow), findsOneWidget);
    expect(find.byType(BookSpine3DItem), findsOneWidget);
    expect(find.byType(SelectedBookPreviewCard), findsNothing);

    // 轻点书脊展开 3D 封面与下方速览卡片
    await tester.tap(find.byType(BookSpine3DItem));
    await tester.pumpAndSettle();
    expect(find.byType(SelectedBookPreviewCard), findsOneWidget);
    expect(find.text('索书号 B-49/16'), findsOneWidget);

    // 切换至列表视图
    await tester.tap(find.byTooltip('切换列表视图'));
    await tester.pumpAndSettle();
    expect(find.byType(GlassBookshelfRow), findsNothing);
    expect(find.text('哲学健身馆'), findsOneWidget);
    expect(find.text('索书号 B-49/16'), findsOneWidget);
  });
}
