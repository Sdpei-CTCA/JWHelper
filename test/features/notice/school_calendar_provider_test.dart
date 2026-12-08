import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:JWHelper/features/attendance/data/sso_token_service.dart';
import 'package:JWHelper/features/attendance/presentation/attendance_provider.dart';
import 'package:JWHelper/features/notice/data/notice_source.dart';
import 'package:JWHelper/features/notice/data/school_calendar_source.dart';
import 'package:JWHelper/features/notice/domain/school_calendar_item.dart';
import 'package:JWHelper/features/notice/presentation/school_calendar_provider.dart';

class _FakeCalendarSource implements SchoolCalendarSource {
  int fetchListCount = 0;
  int authFailuresBeforeSuccess = 0;
  List<SchoolCalendarItem> listResponse = const [];

  final Map<String, int> imageFetchCounts = {};
  final Map<String, Uint8List?> imageResponses = {};
  final Map<String, Completer<Uint8List?>> pendingImages = {};

  String lastCtTicket = '';

  @override
  void updateCredentials({
    required String userToken,
    required String ctTicket,
    required String appCtTicket,
  }) {
    lastCtTicket = ctTicket;
  }

  @override
  Future<List<SchoolCalendarItem>> fetchCalendarList() async {
    fetchListCount++;
    if (authFailuresBeforeSuccess > 0) {
      authFailuresBeforeSuccess--;
      throw const NoticeException(NoticeErrorKind.authFailed, '登录态失效');
    }
    return listResponse;
  }

  @override
  Future<Uint8List?> fetchImageBytes(String imageSource) async {
    imageFetchCounts[imageSource] = (imageFetchCounts[imageSource] ?? 0) + 1;
    final pending = pendingImages[imageSource];
    if (pending != null) {
      return pending.future;
    }
    if (imageResponses.containsKey(imageSource)) {
      return imageResponses[imageSource];
    }
    return Uint8List.fromList([1, 2, 3, 4]);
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
      userToken: 'token-$loginCount',
      ctTicket: 'ticket-$loginCount',
      appCtTicket: 'app-ticket-$loginCount',
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  test('未绑定统一认证账号时返回 notConfigured 错误', () async {
    final source = _FakeCalendarSource();
    final auth = AttendanceProvider(ssoTokenService: _FakeSsoTokenService());
    await auth.ensureLoaded();

    final provider = SchoolCalendarProvider(source: source);
    provider.attachAuth(auth);

    // 绑定时不自动发请求。
    expect(source.fetchListCount, 0);

    await provider.refresh();
    expect(provider.hasLoaded, isTrue);
    expect(provider.errorKind, NoticeErrorKind.notConfigured);
    expect(source.fetchListCount, 0);
  });

  test('refresh 成功拉取校历列表；遇 authFailed 会强制重登后重试一次', () async {
    final source = _FakeCalendarSource()
      ..authFailuresBeforeSuccess = 1
      ..listResponse = const [
        SchoolCalendarItem(
          title: '2026-2027 第二学期校历',
          school: '山东体育学院',
          imageSources: ['https://cloudtopapi.sdpei.edu.cn/files/cal.png'],
        ),
      ];
    final sso = _FakeSsoTokenService();
    final auth = AttendanceProvider(ssoTokenService: sso);
    await auth.saveCredentials(username: '20230001', password: 'password');

    final provider = SchoolCalendarProvider(source: source);
    provider.attachAuth(auth);

    await provider.refresh();
    expect(provider.errorMessage, isNull);
    expect(provider.items.length, 1);
    expect(provider.items.first.title, '2026-2027 第二学期校历');
    expect(source.fetchListCount, 2);
    expect(sso.loginCount, 2);
  });

  test('loadImage 支持并发去重、成功缓存、失败不缓存与内联 data URI 直接解码', () async {
    final source = _FakeCalendarSource();
    final provider = SchoolCalendarProvider(source: source);

    const url = 'https://cloudtopapi.sdpei.edu.cn/files/cal.png';
    final completer = Completer<Uint8List?>();
    source.pendingImages[url] = completer;

    final f1 = provider.loadImage(url);
    final f2 = provider.loadImage(url);
    final payload = Uint8List.fromList([7, 8, 9]);
    completer.complete(payload);

    final results = await Future.wait([f1, f2]);
    expect(source.imageFetchCounts[url], 1);
    expect(results[0], equals(payload));
    expect(results[1], equals(payload));

    // 命中缓存不再请求数据源。
    expect(await provider.loadImage(url), equals(payload));
    expect(source.imageFetchCounts[url], 1);

    // 失败不缓存，下次可重试成功。
    const flakyUrl = 'https://static.sdpei.edu.cn/app/schoolCalendar/flaky.png';
    source.imageResponses[flakyUrl] = null;
    expect(await provider.loadImage(flakyUrl), isNull);
    expect(source.imageFetchCounts[flakyUrl], 1);

    source.imageResponses[flakyUrl] = Uint8List.fromList([5, 6]);
    expect(await provider.loadImage(flakyUrl), equals(Uint8List.fromList([5, 6])));
    expect(source.imageFetchCounts[flakyUrl], 2);

    // 内联 data URI 不走网络数据源。
    const dataUri =
        'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';
    final decoded = await provider.loadImage(dataUri);
    expect(decoded, isNotNull);
    expect(source.imageFetchCounts[dataUri], isNull);
  });

  test('切换绑定账号时清空已加载校历与图片缓存', () async {
    final source = _FakeCalendarSource()
      ..listResponse = const [
        SchoolCalendarItem(title: '2026-2027 第二学期校历'),
      ];
    final auth = AttendanceProvider(ssoTokenService: _FakeSsoTokenService());
    await auth.saveCredentials(username: '20230001', password: 'password');

    final provider = SchoolCalendarProvider(source: source);
    provider.attachAuth(auth);
    await provider.refresh();
    expect(provider.items.length, 1);

    await auth.saveCredentials(username: '20230002', password: 'password');
    provider.attachAuth(auth);

    expect(provider.items, isEmpty);
    expect(provider.hasLoaded, isFalse);
  });
}
