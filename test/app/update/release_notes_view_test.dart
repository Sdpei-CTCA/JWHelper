import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:JWHelper/app/update/release_notes_view.dart';

void main() {
  testWidgets('ReleaseNotesView renders markdown headings and list', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ReleaseNotesView(
            markdown: '## 更新亮点\n\n- 修复刷新\n- **考试周**',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('更新亮点'), findsOneWidget);
    expect(find.text('修复刷新'), findsOneWidget);
    expect(find.text('考试周'), findsOneWidget);
    expect(find.textContaining('##'), findsNothing);
    expect(find.textContaining('**'), findsNothing);
  });

  testWidgets('ReleaseNotesView renders links, inline code, and ordered lists',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ReleaseNotesView(
            markdown: '# v1.6.0\n\n1. 优化 `APK` 体积\n> 详情见 [发布页](https://example.com)',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('v1.6.0'), findsOneWidget);
    expect(find.textContaining('优化 APK 体积'), findsOneWidget);
    expect(find.textContaining('详情见 发布页'), findsOneWidget);
    expect(find.textContaining('https://example.com'), findsNothing);
  });
}
