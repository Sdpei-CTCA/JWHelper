import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:JWHelper/features/attendance/data/sso_token_service.dart';
import 'package:JWHelper/features/attendance/presentation/attendance_provider.dart';
import 'package:JWHelper/features/library/data/book_cover_service.dart';
import 'package:JWHelper/features/library/data/library_source.dart';
import 'package:JWHelper/features/library/data/opac_api_source.dart';
import 'package:JWHelper/features/library/data/tsg_portal_source.dart';
import 'package:JWHelper/features/library/domain/borrow_record.dart';
import 'package:JWHelper/features/library/domain/library_article.dart';
import 'package:JWHelper/features/library/domain/library_book.dart';
import 'package:JWHelper/features/library/domain/opac_book_enrichment.dart';
import 'package:JWHelper/features/library/presentation/library_provider.dart';
import 'package:JWHelper/features/library/presentation/library_screen.dart';

class _WidgetFakeLibrarySource implements LibrarySource {
  @override
  void updateCredentials({
    required String username,
    required String userToken,
    required String ctTicket,
    required String appCtTicket,
  }) {}

  @override
  Future<List<String>> fetchHotKeywords() async => const ['健身', '运动生理学'];

  @override
  Future<List<LibraryBookSummary>> searchBooks({
    required String keyword,
    int type = 1,
    int page = 1,
    int pageCount = 15,
  }) async {
    return const [
      LibraryBookSummary(
        title: '哲学健身馆',
        author: '(英)史蒂芬·劳著',
        publisher: '重庆大学出版社',
        callNo: 'B-49',
      ),
    ];
  }

  @override
  Future<LibraryBookDetail> fetchBookDetail(LibraryBookSummary summary) async {
    return LibraryBookDetail(
      summary: summary,
      matchedCopies: const [
        LibraryBookCopy(
          title: '哲学健身馆',
          author: '(英)史蒂芬·劳著',
          publisher: '重庆大学出版社',
          callNo: 'B-49',
          isbn: '978-7-5624-6835-6',
          pubYear: '2012',
          price: 'CNY28.00',
          propNo: '143235',
          inDate: '2013-10-22',
        ),
      ],
      primaryCopy: const LibraryBookCopy(
        title: '哲学健身馆',
        author: '(英)史蒂芬·劳著',
        publisher: '重庆大学出版社',
        callNo: 'B-49',
        isbn: '978-7-5624-6835-6',
        pubYear: '2012',
        price: 'CNY28.00',
        propNo: '143235',
        inDate: '2013-10-22',
      ),
    );
  }

  @override
  Future<BorrowSummary> fetchBorrowSummary() async => const BorrowSummary(
        noReturn: 2,
        nearToEnd: 1,
        overdue: 0,
        overdueMoney: 0,
        serverDate: '2026-12-26',
      );

  @override
  Future<({List<BorrowRecord> records, String serverDate})> fetchBorrowList({
    required int state,
    int page = 1,
    int pageCount = 15,
  }) async {
    if (state == 0) {
      return (
        records: const [
          BorrowRecord(
            title: '运动生物力学',
            author: '陆阿明',
            callNo: 'G804.6',
            borrowDate: '2026-12-01',
            dueDate: '2026-12-28',
          ),
        ],
        serverDate: '2026-12-26',
      );
    }
    return (
      records: const [
        BorrowRecord(
          title: '运动训练学',
          borrowDate: '2026-10-01',
          returnDate: '2026-10-20',
          isReturned: true,
        ),
      ],
      serverDate: '2026-12-26',
    );
  }
}

class _WidgetFakePortalSource implements TsgPortalSource {
  @override
  Future<List<LibraryArticle>> fetchArticleList(
    LibraryArticleCategory category,
  ) async {
    if (category == LibraryArticleCategory.news) {
      return const [
        LibraryArticle(
          id: 'news_101',
          title: '关于2026-2027学年第二学期本科教材征订的通知',
          url: 'https://tsg.sdpei.edu.cn/2026/1217/c934a101631/page.htm',
          category: LibraryArticleCategory.news,
          dateText: '2026-12-17',
        ),
      ];
    }
    return const [
      LibraryArticle(
        id: 'svc_201',
        title: '青春阅读季｜十月好书推荐',
        url: 'https://tsg.sdpei.edu.cn/2026/1022/c935a86521/page.htm',
        category: LibraryArticleCategory.service,
        dateText: '2026-10-22',
      ),
    ];
  }

  @override
  Future<LibraryArticleDetail> fetchArticleDetail(LibraryArticle article) async {
    return LibraryArticleDetail(
      title: article.title,
      publishTime: '2026-12-17 14:09',
      paragraphs: const ['这是馆务动态的测试正文。'],
      sourceUrl: article.url,
    );
  }
}

// 1x1 合法 PNG 字节，用于在 Widget 测试中验证搜索结果直接加载并显示真实封面。
final Uint8List _kTinyValidPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

class _WidgetFakeCoverService extends BookCoverService {
  int fetchCalls = 0;

  @override
  Future<void> prefetchMetadataForIsbns(
    Iterable<String> rawIsbns, {
    bool enabled = true,
  }) async {}

  @override
  Future<Uint8List?> fetchCoverByIsbn(
    String rawIsbn, {
    String bookrecno = '',
    bool enabled = true,
  }) async {
    if (!enabled) return null;
    fetchCalls++;
    return _kTinyValidPng;
  }
}

class _WidgetFakeOpacSource implements OpacApiSource {
  @override
  Future<OpacBookEnrichment?> fetchEnrichment(
    String bookrecno, {
    bool includeBiblio = true,
    bool forceRefresh = false,
  }) async {
    if (bookrecno == '143235') {
      return OpacBookEnrichment(
        bookrecno: '143235',
        fullCallNo: 'B-49/16',
        biblio: const OpacBiblioInfo(
          bookrecno: '143235',
          title: '哲学健身馆',
          isbn: '978-7-5624-6835-6',
          page: '343页',
          subject: '哲学; 思维训练',
          summary: '本书相当于哲学思维训练课程的读本。',
        ),
        holdings: const [
          OpacHoldingItem(
            recno: '485823',
            barcode: '00346631',
            callNo: 'B-49/16',
            curLocalCode: 'jinan_sk',
            curLocalName: '济南_书库',
            stateCode: 2,
            stateName: '在馆',
            totalLoanNum: 3,
          ),
        ],
        fetchedAt: DateTime(2026, 12, 27),
      );
    }
    return null;
  }

  @override
  Future<List<OpacLoanRankEntry>> fetchLoanRank({
    bool forceRefresh = false,
  }) async {
    return const [
      OpacLoanRankEntry(
        rank: 1,
        bookrecno: '78242',
        title: '平凡的世界．第一部',
        author: '路遥著',
        loanCount: 201,
      ),
      OpacLoanRankEntry(
        rank: 2,
        bookrecno: '10354',
        title: '篮球规则',
        author: '国家体委编',
        loanCount: 155,
      ),
    ];
  }

  @override
  void clearMemoryCache() {}
}

class _WidgetFakeSso extends SsoTokenService {
  @override
  Future<SsoSession?> loginAndFetchToken({
    required String username,
    required String password,
  }) async {
    return const SsoSession(
      userToken: 'tok',
      ctTicket: 'ct',
      appCtTicket: 'app',
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  Widget buildApp(AttendanceProvider auth, LibraryProvider library) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AttendanceProvider>.value(value: auth),
        ChangeNotifierProvider<LibraryProvider>.value(value: library),
      ],
      child: const MaterialApp(
        home: LibraryScreen(),
      ),
    );
  }

  testWidgets('未绑定账号时展示绑定引导、OPAC 直达按钮与馆务动态/读者服务', (tester) async {
    final auth = AttendanceProvider(ssoTokenService: _WidgetFakeSso());
    await auth.ensureLoaded();
    final library = LibraryProvider(
      source: _WidgetFakeLibrarySource(),
      portalSource: _WidgetFakePortalSource(),
      opacSource: _WidgetFakeOpacSource(),
    )..attachAuth(auth);

    await tester.pumpWidget(buildApp(auth, library));
    await tester.pumpAndSettle();

    expect(find.text('馆藏查书'), findsOneWidget);
    expect(find.text('图书收藏'), findsOneWidget);
    expect(find.text('我的借阅'), findsOneWidget);
    expect(find.text('绑定智慧山体账号'), findsWidgets);
    expect(find.text('为你推荐'), findsOneWidget);
    expect(find.text('先直接用 OPAC 查书'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('馆务与读者服务'),
      200,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey<String>('search_idle')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('馆务动态'), findsOneWidget);
    expect(find.text('读者服务'), findsOneWidget);
    expect(
      find.text('关于2026-2027学年第二学期本科教材征订的通知'),
      findsOneWidget,
    );

    await tester.tap(find.text('读者服务'));
    await tester.pumpAndSettle();
    expect(find.text('青春阅读季｜十月好书推荐'), findsOneWidget);
  });

  testWidgets('点击热搜搜索后列表直接自动加载封面，点进详情页展示精准 ISBN 与 OPAC 入口', (tester) async {
    final auth = AttendanceProvider(ssoTokenService: _WidgetFakeSso());
    await auth.saveCredentials(username: '20230001', password: 'pw');
    final covers = _WidgetFakeCoverService();
    final library = LibraryProvider(
      source: _WidgetFakeLibrarySource(),
      portalSource: _WidgetFakePortalSource(),
      coverService: covers,
      opacSource: _WidgetFakeOpacSource(),
    )..attachAuth(auth);

    await tester.pumpWidget(buildApp(auth, library));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.widgetWithText(ActionChip, '健身'));
    await tester.pumpAndSettle();
    expect(find.text('健身'), findsOneWidget);
    await tester.tap(find.widgetWithText(ActionChip, '健身'));
    await tester.pumpAndSettle();

    expect(find.text('哲学健身馆'), findsOneWidget);
    // 无需进入详情页，搜索列表即自动预取 ISBN 并渲染真实封面 Image
    expect(covers.fetchCalls, greaterThanOrEqualTo(1));
    expect(find.byType(Image), findsWidgets);

    await tester.tap(find.text('哲学健身馆'));
    await tester.pumpAndSettle();

    expect(find.text('图书详情'), findsOneWidget);
    expect(find.text('978-7-5624-6835-6'), findsOneWidget);
    expect(find.text('B-49/16'), findsOneWidget);
    expect(find.text('济南_书库'), findsOneWidget);
  });

  testWidgets('搜索后返回上级页面再重新进入图书馆时自动回到主页', (tester) async {
    final auth = AttendanceProvider(ssoTokenService: _WidgetFakeSso());
    await auth.saveCredentials(username: '20230001', password: 'pw');
    final library = LibraryProvider(
      source: _WidgetFakeLibrarySource(),
      portalSource: _WidgetFakePortalSource(),
      coverService: _WidgetFakeCoverService(),
      opacSource: _WidgetFakeOpacSource(),
    )..attachAuth(auth);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AttendanceProvider>.value(value: auth),
          ChangeNotifierProvider<LibraryProvider>.value(value: library),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => LibraryScreen.open(context),
                  child: const Text('打开图书馆'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 首次进入并搜索
    await tester.tap(find.text('打开图书馆'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(ActionChip, '健身'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ActionChip, '健身'));
    await tester.pumpAndSettle();
    expect(find.text('哲学健身馆'), findsOneWidget);

    // 退回课表/宿主页面
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('打开图书馆'), findsOneWidget);

    // 再次进入应回到主页（显示为你推荐/体育特色分类速览，而非上次搜索结果）
    await tester.tap(find.text('打开图书馆'));
    await tester.pumpAndSettle();
    expect(find.text('为你推荐'), findsOneWidget);
    expect(find.text('哲学健身馆'), findsNothing);
  });

  testWidgets('我的借阅 Tab 展示四项指标与当前/历史切换', (tester) async {
    final auth = AttendanceProvider(ssoTokenService: _WidgetFakeSso());
    await auth.saveCredentials(username: '20230001', password: 'pw');
    final library = LibraryProvider(
      source: _WidgetFakeLibrarySource(),
      portalSource: _WidgetFakePortalSource(),
      opacSource: _WidgetFakeOpacSource(),
    )..attachAuth(auth);

    await tester.pumpWidget(buildApp(auth, library));
    await tester.pumpAndSettle();

    await tester.tap(find.text('我的借阅'));
    await tester.pumpAndSettle();

    expect(find.text('当前在借'), findsWidgets);
    expect(find.text('即将到期'), findsOneWidget);
    expect(find.text('已逾期'), findsOneWidget);
    expect(find.text('逾期欠费'), findsOneWidget);
    expect(find.text('运动生物力学'), findsOneWidget);
    expect(find.text('剩 2 天'), findsOneWidget);

    await tester.tap(find.text('借阅历史'));
    await tester.pumpAndSettle();

    expect(find.text('运动训练学'), findsOneWidget);
    expect(find.text('已归还'), findsOneWidget);
  });
}
