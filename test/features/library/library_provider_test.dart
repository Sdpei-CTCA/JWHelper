import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:JWHelper/features/attendance/data/sso_token_service.dart';
import 'package:JWHelper/features/attendance/presentation/attendance_provider.dart';
import 'package:JWHelper/features/library/data/book_cover_service.dart';
import 'package:JWHelper/features/library/data/library_source.dart';
import 'package:JWHelper/features/library/data/tsg_portal_source.dart';
import 'package:JWHelper/features/library/domain/borrow_record.dart';
import 'package:JWHelper/features/library/domain/library_article.dart';
import 'package:JWHelper/features/library/domain/library_book.dart';
import 'package:JWHelper/features/library/presentation/library_provider.dart';

class _FakeLibrarySource implements LibrarySource {
  int authFailuresBeforeSuccess = 0;
  int searchCalls = 0;
  int borrowSummaryCalls = 0;
  String lastUsername = '';
  String lastCtTicket = '';

  List<String> hotKeywords = const ['健身', '运动生理学'];
  List<LibraryBookSummary> Function(String keyword, int page)? searchHandler;
  BorrowSummary borrowSummary = const BorrowSummary();
  List<BorrowRecord> currentBorrows = const [];
  List<BorrowRecord> historyBorrows = const [];

  @override
  void updateCredentials({
    required String username,
    required String userToken,
    required String ctTicket,
    required String appCtTicket,
  }) {
    lastUsername = username;
    lastCtTicket = ctTicket;
  }

  void _checkAuthFailure() {
    if (authFailuresBeforeSuccess > 0) {
      authFailuresBeforeSuccess--;
      throw const LibraryException(LibraryErrorKind.authFailed, '登录态已失效');
    }
  }

  @override
  Future<List<String>> fetchHotKeywords() async {
    _checkAuthFailure();
    return hotKeywords;
  }

  @override
  Future<List<LibraryBookSummary>> searchBooks({
    required String keyword,
    int type = 1,
    int page = 1,
    int pageCount = 15,
  }) async {
    searchCalls++;
    _checkAuthFailure();
    if (searchHandler != null) return searchHandler!(keyword, page);
    return [
      LibraryBookSummary(
        title: '$keyword-第$page页图书',
        author: '测试作者',
        publisher: '测试出版社',
        callNo: 'G804.6',
      ),
    ];
  }

  @override
  Future<LibraryBookDetail> fetchBookDetail(LibraryBookSummary summary) async {
    _checkAuthFailure();
    return LibraryBookDetail(
      summary: summary,
      primaryCopy: LibraryBookCopy(
        title: summary.title,
        author: summary.author,
        publisher: summary.publisher,
        callNo: summary.callNo,
        isbn: '978-7-5624-6835-6',
      ),
    );
  }

  @override
  Future<BorrowSummary> fetchBorrowSummary() async {
    borrowSummaryCalls++;
    _checkAuthFailure();
    return borrowSummary;
  }

  @override
  Future<({List<BorrowRecord> records, String serverDate})> fetchBorrowList({
    required int state,
    int page = 1,
    int pageCount = 15,
  }) async {
    _checkAuthFailure();
    return (
      records: state == 0 ? currentBorrows : historyBorrows,
      serverDate: '2026-12-26',
    );
  }
}

class _FakePortalSource implements TsgPortalSource {
  List<LibraryArticle> news = const [];
  List<LibraryArticle> service = const [];

  @override
  Future<List<LibraryArticle>> fetchArticleList(
    LibraryArticleCategory category,
  ) async {
    return category == LibraryArticleCategory.news ? news : service;
  }

  @override
  Future<LibraryArticleDetail> fetchArticleDetail(LibraryArticle article) async {
    return LibraryArticleDetail(
      title: article.title,
      publishTime: article.dateText,
      paragraphs: const ['正文测试内容'],
      sourceUrl: article.url,
    );
  }
}

class _FakeBookCoverService extends BookCoverService {
  int prefetchMetaCalls = 0;

  @override
  Future<void> prefetchMetadataForIsbns(
    Iterable<String> rawIsbns, {
    bool enabled = true,
  }) async {
    if (!enabled) return;
    prefetchMetaCalls++;
  }
}

class _FakeSsoTokenService extends SsoTokenService {
  int loginCount = 0;

  @override
  Future<SsoSession?> loginAndFetchToken({
    required String username,
    required String password,
  }) async {
    loginCount++;
    return SsoSession(
      userToken: 'tok-$loginCount',
      ctTicket: 'ct-$loginCount',
      appCtTicket: 'app-$loginCount',
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  test('未绑定智慧山体账号时返回 notConfigured 且不发请求', () async {
    final source = _FakeLibrarySource();
    final portal = _FakePortalSource();
    final auth = AttendanceProvider(ssoTokenService: _FakeSsoTokenService());
    await auth.ensureLoaded();

    final provider = LibraryProvider(source: source, portalSource: portal);
    provider.attachAuth(auth);

    await provider.ensureInitialized();
    expect(provider.hasCredentials, isFalse);
    expect(provider.borrowErrorKind, LibraryErrorKind.notConfigured);
    expect(source.borrowSummaryCalls, 0);

    await provider.search('健身');
    expect(provider.searchErrorKind, LibraryErrorKind.notConfigured);
    expect(source.searchCalls, 0);
  });

  test('搜索、分页、历史记录 LRU 与清空工作正常', () async {
    final source = _FakeLibrarySource()
      ..searchHandler = (keyword, page) => List.generate(
            page == 1 ? LibraryProvider.searchPageSize : 2,
            (i) => LibraryBookSummary(
              title: '$keyword-p$page-$i',
              callNo: 'G8',
            ),
          );
    final sso = _FakeSsoTokenService();
    final auth = AttendanceProvider(ssoTokenService: sso);
    await auth.saveCredentials(username: '20230001', password: 'pw');

    final provider = LibraryProvider(
      source: source,
      portalSource: _FakePortalSource(),
    );
    provider.attachAuth(auth);

    await provider.search('运动生理学');
    expect(provider.searchResults.length, LibraryProvider.searchPageSize);
    expect(provider.hasMoreSearch, isTrue);
    expect(provider.searchHistory, ['运动生理学']);

    await provider.loadMoreSearchResults();
    expect(provider.searchResults.length, LibraryProvider.searchPageSize + 2);
    expect(provider.hasMoreSearch, isFalse);

    await provider.search('健身');
    expect(provider.searchHistory, ['健身', '运动生理学']);

    await provider.removeHistoryItem('运动生理学');
    expect(provider.searchHistory, ['健身']);

    await provider.clearHistory();
    expect(provider.searchHistory, isEmpty);
  });

  test('遇 authFailed 会强制重新登录并重试一次', () async {
    final source = _FakeLibrarySource()..authFailuresBeforeSuccess = 1;
    final sso = _FakeSsoTokenService();
    final auth = AttendanceProvider(ssoTokenService: sso);
    await auth.saveCredentials(username: '20230001', password: 'pw');

    final provider = LibraryProvider(
      source: source,
      portalSource: _FakePortalSource(),
    );
    provider.attachAuth(auth);

    await provider.search('健身');
    expect(provider.searchError, isNull);
    expect(provider.searchResults.length, 1);
    expect(source.searchCalls, 2);
    expect(sso.loginCount, 2);
  });

  test('借阅快照持久化与切换账号自动清理', () async {
    final source = _FakeLibrarySource()
      ..borrowSummary = const BorrowSummary(noReturn: 1, nearToEnd: 1)
      ..currentBorrows = const [
        BorrowRecord(
          title: '运动解剖学',
          borrowDate: '2026-12-01',
          dueDate: '2026-12-28',
        ),
      ];
    final sso = _FakeSsoTokenService();
    final auth = AttendanceProvider(ssoTokenService: sso);
    await auth.saveCredentials(username: '20230001', password: 'pw');

    final provider = LibraryProvider(
      source: source,
      portalSource: _FakePortalSource(),
    );
    provider.attachAuth(auth);
    await provider.refreshBorrow();

    expect(provider.borrowSummary.noReturn, 1);
    expect(provider.currentBorrows.length, 1);

    final restoredProvider = LibraryProvider(
      source: _FakeLibrarySource(),
      portalSource: _FakePortalSource(),
    );
    restoredProvider.attachAuth(auth);
    await restoredProvider.ensureInitialized();
    expect(restoredProvider.borrowHasLoaded, isTrue);
    expect(restoredProvider.currentBorrows.first.title, '运动解剖学');

    await auth.saveCredentials(username: '20230002', password: 'pw');
    provider.attachAuth(auth);
    expect(provider.currentBorrows, isEmpty);
    expect(provider.borrowHasLoaded, isFalse);
  });

  test('馆务动态与读者服务：首次建立基线不标 NEW，后续新动态标记 NEW 且点读后消除', () async {
    final portal = _FakePortalSource()
      ..news = const [
        LibraryArticle(
          id: 'news_1',
          title: '旧动态',
          url: 'https://tsg.sdpei.edu.cn/1',
          category: LibraryArticleCategory.news,
          dateText: '2026-12-10',
        ),
      ]
      ..service = const [
        LibraryArticle(
          id: 'svc_1',
          title: '十月好书推荐',
          url: 'https://tsg.sdpei.edu.cn/2',
          category: LibraryArticleCategory.service,
          dateText: '2026-10-22',
        ),
      ];

    final provider = LibraryProvider(
      source: _FakeLibrarySource(),
      portalSource: portal,
    );

    // 首次检测建立基线，不标 NEW（即使未绑定账号也能正常检测）
    await provider.checkLibraryArticles();
    expect(provider.newsArticles.length, 1);
    expect(provider.serviceArticles.length, 1);
    expect(provider.totalNewArticlesCount, 0);

    // 模拟新增一条馆务动态
    portal.news = [
      const LibraryArticle(
        id: 'news_2',
        title: '关于本科教材征订的通知',
        url: 'https://tsg.sdpei.edu.cn/3',
        category: LibraryArticleCategory.news,
        dateText: '2026-12-26',
      ),
      ...portal.news,
    ];

    await provider.checkLibraryArticles();
    expect(provider.newNewsCount, 1);
    expect(provider.totalNewArticlesCount, 1);
    expect(provider.newsArticles.first.isNew, isTrue);

    await provider.markArticleRead(provider.newsArticles.first);
    expect(provider.totalNewArticlesCount, 0);
  });

  test('autoFetchCovers 开关持久化与详情记录已知 ISBN', () async {
    final source = _FakeLibrarySource();
    final sso = _FakeSsoTokenService();
    final auth = AttendanceProvider(ssoTokenService: sso);
    await auth.saveCredentials(username: '20230001', password: 'pw');

    final provider = LibraryProvider(
      source: source,
      portalSource: _FakePortalSource(),
      coverService: _FakeBookCoverService(),
    )..attachAuth(auth);

    const summary = LibraryBookSummary(
      title: '哲学健身馆',
      publisher: '重庆大学出版社',
      callNo: 'B-49',
    );
    await provider.loadBookDetail(summary);
    expect(provider.knownIsbnFor(summary), '9787562468356');

    await provider.setAutoFetchCovers(false);
    expect(provider.autoFetchCovers, isFalse);
    expect(await BookCoverService.readAutoCoverEnabled(), isFalse);
  });

  test('搜索结果自动后台预取 ISBN 供列表直接加载封面，退出时清空搜索回到主页', () async {
    final source = _FakeLibrarySource();
    final covers = _FakeBookCoverService();
    final sso = _FakeSsoTokenService();
    final auth = AttendanceProvider(ssoTokenService: sso);
    await auth.saveCredentials(username: '20230001', password: 'pw');

    final provider = LibraryProvider(
      source: source,
      portalSource: _FakePortalSource(),
      coverService: covers,
    )..attachAuth(auth);

    await provider.search('健身');
    // 等待异步 ISBN 预取完成
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final book = provider.searchResults.first;
    expect(provider.knownIsbnFor(book), '9787562468356');
    expect(covers.prefetchMetaCalls, greaterThanOrEqualTo(1));

    // 退出图书馆应重置搜索状态，保留搜索历史
    provider.onLibraryClosed();
    expect(provider.currentQuery, isEmpty);
    expect(provider.searchResults, isEmpty);
    expect(provider.searchHistory, ['健身']);

    // 再次打开同样处于主页初始态
    await provider.onLibraryOpened();
    expect(provider.currentQuery, isEmpty);
    expect(provider.searchResults, isEmpty);
  });

  test('关闭自动封面时搜索不触发 ISBN 预取', () async {
    final source = _FakeLibrarySource();
    final covers = _FakeBookCoverService();
    final sso = _FakeSsoTokenService();
    final auth = AttendanceProvider(ssoTokenService: sso);
    await auth.saveCredentials(username: '20230001', password: 'pw');

    final provider = LibraryProvider(
      source: source,
      portalSource: _FakePortalSource(),
      coverService: covers,
    )..attachAuth(auth);

    await provider.setAutoFetchCovers(false);
    await provider.search('健身');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(provider.knownIsbnFor(provider.searchResults.first), isNull);
    expect(covers.prefetchMetaCalls, 0);
  });
}
