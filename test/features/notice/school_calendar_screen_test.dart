import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:JWHelper/features/attendance/data/sso_token_service.dart';
import 'package:JWHelper/features/attendance/presentation/attendance_provider.dart';
import 'package:JWHelper/features/notice/data/notice_source.dart';
import 'package:JWHelper/features/notice/data/school_calendar_source.dart';
import 'package:JWHelper/features/notice/domain/notice_detail.dart';
import 'package:JWHelper/features/notice/domain/notice_item.dart';
import 'package:JWHelper/features/notice/domain/school_calendar_item.dart';
import 'package:JWHelper/features/notice/presentation/notice_list_screen.dart';
import 'package:JWHelper/features/notice/presentation/notice_provider.dart';
import 'package:JWHelper/features/notice/presentation/school_calendar_detail_screen.dart';
import 'package:JWHelper/features/notice/presentation/school_calendar_list_screen.dart';
import 'package:JWHelper/features/notice/presentation/school_calendar_provider.dart';

const _pngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';

final Uint8List _pngBytes = base64Decode(_pngBase64);

class _FakeNoticeSource implements NoticeSource {
  @override
  void updateCredentials({
    required String userToken,
    required String ctTicket,
    required String appCtTicket,
  }) {}

  @override
  Future<List<NoticeItem>> fetchList() async => const [];

  @override
  Future<NoticeDetail> fetchDetail(NoticeItem item) async =>
      NoticeDetail(url: item.url, title: item.title, blocks: const []);

  @override
  Future<Uint8List?> fetchBytes(String url) async => null;
}

class _FakeCalendarSource implements SchoolCalendarSource {
  @override
  void updateCredentials({
    required String userToken,
    required String ctTicket,
    required String appCtTicket,
  }) {}

  @override
  Future<List<SchoolCalendarItem>> fetchCalendarList() async {
    return const [
      SchoolCalendarItem(
        title: '2026-2027 第二学期校历',
        school: '山东体育学院',
        imageSources: [
          'https://cloudtopapi.sdpei.edu.cn/files/20260831/cal.png',
        ],
      ),
      SchoolCalendarItem(
        title: '2021-2022 第二学期校历',
        school: '山东体育学院',
        imageSources: ['data:image/png;base64,$_pngBase64'],
      ),
    ];
  }

  @override
  Future<Uint8List?> fetchImageBytes(String imageSource) async => _pngBytes;
}

class _FakeSsoTokenService extends SsoTokenService {
  @override
  Future<SsoSession?> loginAndFetchToken({
    required String username,
    required String password,
  }) async {
    return const SsoSession(
      userToken: 'token',
      ctTicket: 'ticket',
      appCtTicket: 'app-ticket',
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  testWidgets('公告页标题栏显示校历按钮，点击后进入校历列表并可查看校历图片',
      (tester) async {
    final auth = AttendanceProvider(ssoTokenService: _FakeSsoTokenService());
    await auth.saveCredentials(username: '20230001', password: 'password');

    final noticeProvider = NoticeProvider(source: _FakeNoticeSource())
      ..attachAuth(auth);
    final calendarProvider =
        SchoolCalendarProvider(source: _FakeCalendarSource())..attachAuth(auth);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AttendanceProvider>.value(value: auth),
          ChangeNotifierProvider<NoticeProvider>.value(value: noticeProvider),
          ChangeNotifierProvider<SchoolCalendarProvider>.value(
            value: calendarProvider,
          ),
        ],
        child: const MaterialApp(home: NoticeListScreen()),
      ),
    );
    await tester.pumpAndSettle();

    final calendarButton = find.byTooltip('校历');
    expect(calendarButton, findsOneWidget);
    expect(find.byIcon(Icons.calendar_month_outlined), findsOneWidget);
    expect(find.text('校历'), findsOneWidget);

    await tester.tap(calendarButton);
    await tester.pumpAndSettle();

    expect(find.byType(SchoolCalendarListScreen), findsOneWidget);
    expect(find.text('2026-2027 第二学期校历'), findsOneWidget);
    expect(find.text('2021-2022 第二学期校历'), findsOneWidget);

    // 点击外链校历条目，打开详情图片查看器。
    await tester.tap(find.text('2026-2027 第二学期校历'));
    await tester.pumpAndSettle();

    expect(find.byType(SchoolCalendarDetailScreen), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);

    // 返回列表再点击内联 Base64 校历条目。
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    await tester.tap(find.text('2021-2022 第二学期校历'));
    await tester.pumpAndSettle();

    expect(find.byType(SchoolCalendarDetailScreen), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
  });
}
