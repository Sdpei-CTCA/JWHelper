import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:JWHelper/features/library/data/library_source.dart';
import 'package:JWHelper/features/library/data/tsg_portal_source.dart';
import 'package:JWHelper/features/library/domain/borrow_record.dart';
import 'package:JWHelper/features/library/domain/library_article.dart';
import 'package:JWHelper/features/library/domain/library_book.dart';
import 'package:JWHelper/features/library/presentation/library_article_detail_screen.dart';
import 'package:JWHelper/features/library/presentation/library_provider.dart';

final Uint8List _kTinyPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

class _FakeHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _FakeHttpClient();
}

class _FakeHttpClient implements HttpClient {
  @override
  bool autoUncompress = true;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _FakeHttpClientRequest();

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpClientRequest implements HttpClientRequest {
  @override
  final HttpHeaders headers = _FakeHttpHeaders();

  @override
  bool followRedirects = true;

  @override
  int maxRedirects = 5;

  @override
  bool persistentConnection = true;

  @override
  Future<HttpClientResponse> close() async => _FakeHttpClientResponse();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpHeaders implements HttpHeaders {
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}

  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpClientResponse extends Stream<List<int>>
    implements HttpClientResponse {
  @override
  int get statusCode => HttpStatus.ok;

  @override
  String get reasonPhrase => 'OK';

  @override
  int get contentLength => _kTinyPng.length;

  @override
  bool get isRedirect => false;

  @override
  bool get persistentConnection => false;

  @override
  List<RedirectInfo> get redirects => const [];

  @override
  final HttpHeaders headers = _FakeHttpHeaders();

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return Stream<List<int>>.value(_kTinyPng).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _UnusedLibrarySource implements LibrarySource {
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
  Future<LibraryBookDetail> fetchBookDetail(LibraryBookSummary summary) =>
      throw UnimplementedError();

  @override
  Future<BorrowSummary> fetchBorrowSummary() => throw UnimplementedError();

  @override
  Future<({List<BorrowRecord> records, String serverDate})> fetchBorrowList({
    required int state,
    int page = 1,
    int pageCount = 15,
  }) =>
      throw UnimplementedError();
}

class _InterleavedPortalSource implements TsgPortalSource {
  @override
  Future<List<LibraryArticle>> fetchArticleList(
    LibraryArticleCategory category,
  ) async =>
      const [];

  @override
  Future<LibraryArticleDetail> fetchArticleDetail(LibraryArticle article) async {
    return LibraryArticleDetail(
      title: article.title,
      publishTime: '2026-10-22 10:00',
      sourceUrl: article.url,
      blocks: const [
        LibraryArticleBlock.text('第一段'),
        LibraryArticleBlock.heading('《抗战家书》'),
        LibraryArticleBlock.image(
          'https://tsg.sdpei.edu.cn/cover.png',
          imageWidth: 227,
          imageHeight: 302,
        ),
        LibraryArticleBlock.text('第二段'),
      ],
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late HttpOverrides? previousOverrides;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    previousOverrides = HttpOverrides.current;
    HttpOverrides.global = _FakeHttpOverrides();
  });

  tearDown(() {
    HttpOverrides.global = previousOverrides;
  });

  Future<Size> pumpWithViewport(WidgetTester tester, Size viewport) async {
    tester.view.physicalSize = viewport;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final library = LibraryProvider(
      source: _UnusedLibrarySource(),
      portalSource: _InterleavedPortalSource(),
    );
    const article = LibraryArticle(
      id: 'service_1',
      title: '青春阅读季｜十月好书推荐',
      url: 'https://tsg.sdpei.edu.cn/2026/1022/c935a86521/page.htm',
      category: LibraryArticleCategory.service,
      dateText: '2026-10-22',
    );

    await tester.pumpWidget(
      ChangeNotifierProvider<LibraryProvider>.value(
        value: library,
        child: const MaterialApp(
          home: LibraryArticleDetailScreen(article: article),
        ),
      ),
    );
    // 等待 post-frame 加载文章详情、AnimatedSwitcher 过渡及各块交错入场完成；
    // Image.network 的原生解码在 FakeAsync 下处于 loadingBuilder（含无限旋转指示器），
    // 故使用固定时长推进而非 pumpAndSettle()。
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));

    final firstY = tester.getTopLeft(find.text('第一段')).dy;
    final headingY = tester.getTopLeft(find.text('《抗战家书》')).dy;
    final imageY = tester.getTopLeft(find.byType(Image)).dy;
    final secondY = tester.getTopLeft(find.text('第二段')).dy;

    expect(firstY, lessThan(headingY));
    expect(headingY, lessThan(imageY));
    expect(imageY, lessThan(secondY));

    final constrainedBoxFinder = find.ancestor(
      of: find.byType(Image),
      matching: find.byType(ConstrainedBox),
    );
    final box = tester.widget<ConstrainedBox>(constrainedBoxFinder.first);
    return Size(box.constraints.maxWidth, box.constraints.maxHeight);
  }

  testWidgets('renders interleaved blocks in order and adapts image bounds to screen size',
      (tester) async {
    final phoneBounds = await pumpWithViewport(tester, const Size(360, 780));
    expect(phoneBounds.width, lessThanOrEqualTo(320));
    expect(phoneBounds.height, lessThanOrEqualTo(780 * 0.58 + 0.1));

    final tabletBounds = await pumpWithViewport(tester, const Size(900, 1024));
    expect(tabletBounds.width, greaterThan(phoneBounds.width));
    expect(tabletBounds.width, lessThanOrEqualTo(340));
    expect(tabletBounds.height, lessThanOrEqualTo(540));
  });
}
