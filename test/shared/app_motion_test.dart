import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:JWHelper/shared/motion/app_motion.dart';

void main() {
  testWidgets('AppEntrance and staggered settle cleanly with no pending timers',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              const AppEntrance(
                delay: Duration(milliseconds: 120),
                slideOffset: Offset(0, 0.1),
                beginScale: 0.9,
                child: Text('hero'),
              ),
              AppEntrance.staggered(
                index: 2,
                child: const Text('item-2'),
              ),
              AppEntrance.staggered(
                index: 12,
                maxAnimatedIndex: 8,
                child: const Text('item-plain'),
              ),
            ],
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('hero'), findsOneWidget);
    expect(find.text('item-2'), findsOneWidget);
    expect(find.text('item-plain'), findsOneWidget);
  });

  testWidgets('AppTabPresence preserves offstage state while transitioning',
      (tester) async {
    var active = true;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: Column(
              children: [
                TextButton(
                  onPressed: () => setState(() => active = !active),
                  child: const Text('toggle'),
                ),
                AppTabPresence(
                  active: active,
                  child: const Text('tab-body'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.text('tab-body'), findsOneWidget);
    await tester.tap(find.text('toggle'));
    await tester.pumpAndSettle();
    expect(find.text('tab-body', skipOffstage: true), findsNothing);
    expect(find.text('tab-body', skipOffstage: false), findsOneWidget);

    await tester.tap(find.text('toggle'));
    await tester.pumpAndSettle();
    expect(find.text('tab-body', skipOffstage: true), findsOneWidget);
  });

  testWidgets('AppRollingSwitch and AppAnimatedProgressBar render smoothly',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              AppRollingSwitch(
                valueKey: ValueKey<int>(3),
                child: Text('第3周'),
              ),
              AppAnimatedProgressBar(
                value: 0.65,
                backgroundColor: Colors.grey,
                color: Colors.blue,
              ),
              AppPressable(child: Text('press-me')),
            ],
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    expect(find.text('第3周'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('press-me'), findsOneWidget);
  });

  testWidgets('AppAnimatedNumber, AppIconMorph, and AppShimmer render cleanly',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              AppAnimatedNumber(
                rawText: '3.85',
                style: TextStyle(fontSize: 20),
              ),
              AppAnimatedNumber(
                rawText: '--',
                style: TextStyle(fontSize: 20),
              ),
              AppIconMorph(
                iconKey: ValueKey('icon-a'),
                child: Icon(Icons.view_agenda),
              ),
              SizedBox(
                width: 120,
                height: 20,
                child: MediaQuery(
                  data: MediaQueryData(disableAnimations: true),
                  child: AppShimmer(
                    child: ColoredBox(color: Colors.grey),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    expect(find.text('3.85'), findsOneWidget);
    expect(find.text('--'), findsOneWidget);
    expect(find.byIcon(Icons.view_agenda), findsOneWidget);
  });

  testWidgets('AppAnimatedNumber and AppAnimatedProgressBar skip animation when animate=false',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              AppAnimatedNumber(
                rawText: '92.5',
                style: TextStyle(fontSize: 20),
                animate: false,
              ),
              AppAnimatedProgressBar(
                value: 0.75,
                backgroundColor: Colors.grey,
                color: Colors.blue,
                animate: false,
              ),
            ],
          ),
        ),
      ),
    );

    // 首帧即直接显示最终数值与进度，无需等待动画
    expect(find.text('92.5'), findsOneWidget);
    final bar = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(bar.value, closeTo(0.75, 1e-6));
  });

  testWidgets('AppTabPresence animates on mount and animates out before offstage',
      (tester) async {
    var active = true;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: Column(
              children: [
                TextButton(
                  onPressed: () => setState(() => active = !active),
                  child: const Text('switch'),
                ),
                AppTabPresence(
                  active: active,
                  duration: const Duration(milliseconds: 240),
                  beginScale: 0.955,
                  animateOnMount: true,
                  animateOut: true,
                  child: const Text('view-body'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    // 首次挂载时启用了 animateOnMount，仍可见但处于过渡中
    expect(find.text('view-body', skipOffstage: true), findsOneWidget);
    await tester.pumpAndSettle();

    // 切出后在动画中途仍不应立即 offstage
    await tester.tap(find.text('switch'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.text('view-body', skipOffstage: true), findsOneWidget);

    // 动画结束后才进入 offstage
    await tester.pumpAndSettle();
    expect(find.text('view-body', skipOffstage: true), findsNothing);
    expect(find.text('view-body', skipOffstage: false), findsOneWidget);

    // 切回后平滑恢复可见
    await tester.tap(find.text('switch'));
    await tester.pumpAndSettle();
    expect(find.text('view-body', skipOffstage: true), findsOneWidget);
  });

  testWidgets('AppTabPresence with animate=false toggles immediately without transitions',
      (tester) async {
    var active = true;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: Column(
              children: [
                TextButton(
                  onPressed: () => setState(() => active = !active),
                  child: const Text('toggle-plain'),
                ),
                AppTabPresence(
                  active: active,
                  animate: false,
                  slideOffset: const Offset(0, 0.05),
                  beginScale: 0.9,
                  animateOnMount: true,
                  child: const Text('plain-tab-body'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.text('plain-tab-body', skipOffstage: true), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AppTabPresence),
        matching: find.byType(FadeTransition),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byType(AppTabPresence),
        matching: find.byType(SlideTransition),
      ),
      findsNothing,
    );

    await tester.tap(find.text('toggle-plain'));
    await tester.pump();
    expect(find.text('plain-tab-body', skipOffstage: true), findsNothing);
    expect(find.text('plain-tab-body', skipOffstage: false), findsOneWidget);

    await tester.tap(find.text('toggle-plain'));
    await tester.pump();
    expect(find.text('plain-tab-body', skipOffstage: true), findsOneWidget);
  });
}
