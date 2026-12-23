import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:JWHelper/features/schedule/presentation/widgets/schedule_more_fab.dart';
import 'package:JWHelper/features/student_card/data/student_card_cache_store.dart';
import 'package:JWHelper/shared/theme/wallpaper_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('StudentCardCacheStore', () {
    test('save / read / clear 离线快照读写一致', () async {
      final tmpDir = await Directory.systemTemp.createTemp('student_card_test_');
      addTearDown(() async {
        if (await tmpDir.exists()) {
          await tmpDir.delete(recursive: true);
        }
      });

      final store = StudentCardCacheStore(overrideDirectory: tmpDir);
      expect(await store.read('20230001'), isNull);

      final snapshot = StudentCardSnapshot(
        savedAt: DateTime(2026, 12, 23, 18, 30),
        html: '<!DOCTYPE html><html><body><div>山东体育学院 数字学生证 张三 20230001</div></body></html>'
            '<!-- padding to exceed min html length threshold cleanly -->',
        plainText: '山东体育学院 数字学生证 张三 20230001',
        sourceUrl: 'https://static.sdpei.edu.cn/h5/#/pages/application/urgent-report/student-card',
      );

      final saved = await store.save('20230001', snapshot);
      expect(saved, isTrue);

      final restored = await store.read('20230001');
      expect(restored, isNotNull);
      expect(restored!.savedAt, snapshot.savedAt);
      expect(restored.html, snapshot.html);
      expect(restored.plainText, snapshot.plainText);

      await store.clear('20230001');
      expect(await store.read('20230001'), isNull);
    });

    test('isLikelyValidCardContent 识别真实学生证并过滤登录/空页', () {
      const validHtml =
          '<!DOCTYPE html><html><head><style>.card{color:#333}</style></head>'
          '<body><div class="card"><h1>山东体育学院学生证</h1><p>姓名：张三 学号：20230001</p></div></body></html>';

      expect(
        StudentCardCacheStore.isLikelyValidCardContent(
          text: '山东体育学院学生证 姓名：张三 学号：20230001',
          html: validHtml,
        ),
        isTrue,
      );

      expect(
        StudentCardCacheStore.isLikelyValidCardContent(
          text: '统一身份认证 请输入密码',
          html: validHtml,
        ),
        isFalse,
      );

      expect(
        StudentCardCacheStore.isLikelyValidCardContent(
          text: '加载中...',
          html: validHtml,
        ),
        isFalse,
      );

      expect(
        StudentCardCacheStore.isLikelyValidCardContent(
          text: '山东体育学院 欢迎登录 我已阅读并同意《用户协议及隐私政策》 登录',
          html: '<!DOCTYPE html><html><body><div class="pages-user-login">'
              '<input type="password" placeholder="请输入密码"/>欢迎登录</div></body></html>',
        ),
        isFalse,
      );

      expect(
        StudentCardCacheStore.isLikelyValidCardContent(
          text: '',
          html: '<html></html>',
        ),
        isFalse,
      );
    });

    test('read 发现历史误缓存的登录页时自动清理并返回 null', () async {
      final tmpDir = await Directory.systemTemp.createTemp('student_card_purge_');
      addTearDown(() async {
        if (await tmpDir.exists()) {
          await tmpDir.delete(recursive: true);
        }
      });

      final store = StudentCardCacheStore(overrideDirectory: tmpDir);
      final badLoginSnapshot = StudentCardSnapshot(
        savedAt: DateTime(2026, 12, 23, 17, 47),
        html: '<!DOCTYPE html><html><body><div>山东体育学院 欢迎登录 我已阅读并同意《用户协议及隐私政策》'
            '<input type="password" /> 登录 <!-- padding padding padding --></div></body></html>',
        plainText: '山东体育学院 欢迎登录 我已阅读并同意《用户协议及隐私政策》 登录',
        sourceUrl: 'https://static.sdpei.edu.cn/h5/#/pages/application/urgent-report/student-card',
      );
      await store.save('20230001', badLoginSnapshot);

      expect(await store.read('20230001'), isNull);
    });
  });

  group('ScheduleMoreFab', () {
    test('radialAngle 始终朝左上方象限展开', () {
      for (final count in [1, 2, 3, 4]) {
        for (var i = 0; i < count; i++) {
          final theta = ScheduleMoreFab.radialAngle(i, count);
          expect(theta, greaterThan(0));
          expect(theta, lessThan(math.pi / 2));
          expect(-math.cos(theta), lessThan(0));
          expect(-math.sin(theta), lessThan(0));
        }
      }
    });

    testWidgets('点击主按钮朝左上方展开并触发数字学生证动作', (tester) async {
      final prefs = await SharedPreferences.getInstance();
      final wallpaperProvider = WallpaperProvider(initialPrefs: prefs);
      var tapped = false;

      await tester.pumpWidget(
        ChangeNotifierProvider<WallpaperProvider>.value(
          value: wallpaperProvider,
          child: MaterialApp(
            home: Scaffold(
              body: Stack(
                children: [
                  const SizedBox.expand(),
                  ScheduleMoreFab(
                    actions: [
                      ScheduleMoreAction(
                        icon: Icons.badge_outlined,
                        label: '数字学生证',
                        onTap: () => tapped = true,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 初始收起时不显示弹出项
      expect(find.text('数字学生证'), findsNothing);

      final fabFinder = find.byIcon(Icons.apps_rounded);
      expect(fabFinder, findsOneWidget);
      final fabCenter = tester.getCenter(fabFinder);

      await tester.tap(fabFinder);
      await tester.pumpAndSettle();

      final itemFinder = find.text('数字学生证');
      expect(itemFinder, findsOneWidget);
      final itemCenter = tester.getCenter(itemFinder);

      // 验证确实在按钮左上方展开
      expect(itemCenter.dx, lessThan(fabCenter.dx));
      expect(itemCenter.dy, lessThan(fabCenter.dy));

      await tester.tap(itemFinder);
      await tester.pumpAndSettle();
      expect(tapped, isTrue);
      expect(find.text('数字学生证'), findsNothing);
    });

    testWidgets('全屏透明底栏时自动避让底部导航栏高度不被遮挡', (tester) async {
      final prefs = await SharedPreferences.getInstance();
      final wallpaperProvider = WallpaperProvider(initialPrefs: prefs);

      await tester.pumpWidget(
        ChangeNotifierProvider<WallpaperProvider>.value(
          value: wallpaperProvider,
          child: MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(400, 800),
                padding: EdgeInsets.only(bottom: 80),
              ),
              child: Scaffold(
                body: Stack(
                  children: [
                    const SizedBox.expand(),
                    ScheduleMoreFab(
                      actions: [
                        ScheduleMoreAction(
                          icon: Icons.badge_outlined,
                          label: '数字学生证',
                          onTap: () {},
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
      await tester.pumpAndSettle();

      final fabRect = tester.getRect(find.byIcon(Icons.apps_rounded));
      // 底栏占据 y ∈ [720, 800]，按钮应完整落在底栏上方
      expect(fabRect.bottom, lessThanOrEqualTo(720));
    });
  });
}
