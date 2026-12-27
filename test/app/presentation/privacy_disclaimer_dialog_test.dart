import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:JWHelper/app/presentation/privacy_disclaimer_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('首次启动展示非官方与隐私声明，确认后持久化且不再重复弹出',
      (tester) async {
    final prefs = await SharedPreferences.getInstance();
    expect(PrivacyDisclaimerDialog.isAccepted(prefs), isFalse);

    late BuildContext capturedContext;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            capturedContext = context;
            return const Scaffold(body: Text('主界面'));
          },
        ),
      ),
    );

    final firstFuture =
        PrivacyDisclaimerDialog.showIfNeeded(capturedContext, prefs: prefs);
    await tester.pumpAndSettle();

    expect(find.text('使用说明与隐私声明'), findsOneWidget);
    expect(find.textContaining('第三方开源校园辅助工具'), findsOneWidget);
    expect(find.text('我已了解并继续'), findsOneWidget);

    await tester.tap(find.text('我已了解并继续'));
    await tester.pumpAndSettle();
    await firstFuture;

    expect(PrivacyDisclaimerDialog.isAccepted(prefs), isTrue);
    expect(find.text('使用说明与隐私声明'), findsNothing);

    // 再次调用不再弹出
    await PrivacyDisclaimerDialog.showIfNeeded(capturedContext, prefs: prefs);
    await tester.pumpAndSettle();
    expect(find.text('使用说明与隐私声明'), findsNothing);
  });

  testWidgets('设置页只读查看模式展示「我知道了」按钮', (tester) async {
    late BuildContext capturedContext;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            capturedContext = context;
            return const Scaffold(body: Text('设置页'));
          },
        ),
      ),
    );

    PrivacyDisclaimerDialog.show(capturedContext);
    await tester.pumpAndSettle();

    expect(find.text('使用说明与隐私声明'), findsOneWidget);
    expect(find.text('我知道了'), findsOneWidget);

    await tester.tap(find.text('我知道了'));
    await tester.pumpAndSettle();
    expect(find.text('使用说明与隐私声明'), findsNothing);
  });
}
