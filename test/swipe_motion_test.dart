import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swipe_clean/app/modules/swipe/widgets/swipe_gesture_card.dart';

void main() {
  test('각도 및 속도와 무관하게 화면 절반으로 분류한다', () {
    for (final dy in [-1000.0, -120.0, -40.0, 0.0, 40.0, 120.0, 1000.0]) {
      expect(
        SwipeMotion.resolve(Offset(-10, dy), 179.9, 360),
        SwipeAction.pendingDeletion,
      );
      expect(
        SwipeMotion.resolve(Offset(10, dy), 180.1, 360),
        SwipeAction.keep,
      );
    }
  });

  test('시작점과 이동 방향이 아닌 손을 뗀 화면 위치가 기준이다', () {
    // 오른쪽으로 이동했어도 왼쪽 절반에서 끝나면 삭제 후보.
    expect(SwipeMotion.resolve(const Offset(20, 90), 100, 360),
        SwipeAction.pendingDeletion);
    // 왼쪽으로 이동했어도 오른쪽 절반에서 끝나면 보존.
    expect(SwipeMotion.resolve(const Offset(-20, 90), 250, 360),
        SwipeAction.keep);
    expect(SwipeMotion.resolve(const Offset(20, 90), 180, 360), isNull);
    expect(SwipeMotion.resolve(const Offset(20, 90), 300, 800),
        SwipeAction.pendingDeletion);
  });

  test('탭, 가로로 거의 움직이지 않은 세로 드래그는 취소한다', () {
    expect(SwipeMotion.resolve(Offset.zero, 20, 360), isNull);
    expect(SwipeMotion.resolve(const Offset(9, 100), 200, 360), isNull);
    expect(SwipeMotion.resolve(const Offset(0, -100), 200, 360), isNull);
    expect(SwipeMotion.resolve(const Offset(10, 100), 200, 360),
        SwipeAction.keep);
  });

  testWidgets('카드 드래그가 사진 위젯을 프레임마다 재빌드하지 않는다', (tester) async {
    var builds = 0;
    final actions = <SwipeAction>[];
    final interactions = <bool>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Center(
        child: SizedBox(
          width: 360,
          height: 450,
          child: SwipeGestureCard(
            enabled: true,
            onDecision: (action) async { actions.add(action); },
            onInteractionChanged: interactions.add,
            onTap: () {},
            child: Builder(builder: (_) {
              builds++;
              return const ColoredBox(color: Colors.blue);
            }),
          ),
        ),
      )),
    ));
    final card = find.byKey(const ValueKey('swipe-gesture-surface'));
    final gesture = await tester.startGesture(tester.getCenter(card));
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(const Offset(10, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(builds, 1);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(actions, [SwipeAction.keep]);
    expect(interactions, [true, false]);
    expect(builds, 1);
  });

  testWidgets('짧은 이동 취소 후 왼쪽 분류를 한 번만 전달한다', (tester) async {
    final actions = <SwipeAction>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Center(
        child: SizedBox(
          width: 360,
          height: 450,
          child: SwipeGestureCard(
            enabled: true,
            onDecision: (action) async { actions.add(action); },
            onInteractionChanged: (_) {},
            onTap: () {},
            child: const ColoredBox(color: Colors.blue),
          ),
        ),
      )),
    ));
    final card = find.byKey(const ValueKey('swipe-gesture-surface'));
    final short = await tester.startGesture(tester.getCenter(card));
    await short.moveBy(const Offset(-20, 0));
    await tester.pump(const Duration(milliseconds: 100));
    await short.cancel();
    await tester.pumpAndSettle();
    expect(actions, isEmpty);
    final tiny = await tester.startGesture(tester.getCenter(card));
    await tiny.moveBy(const Offset(-9, 0));
    await tester.pump(const Duration(milliseconds: 16));
    await tiny.up();
    await tester.pumpAndSettle();
    expect(actions, isEmpty);
    final left = await tester.startGesture(tester.getCenter(card));
    for (var i = 0; i < 5; i++) {
      await left.moveBy(const Offset(-10, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await left.up();
    await tester.pumpAndSettle();
    expect(actions, [SwipeAction.pendingDeletion]);
  });

  testWidgets('아래쪽 대각선과 화면 중심선 기준을 실제 드래그에서 확인한다', (tester) async {
    final actions = <SwipeAction>[];
    final interactions = <bool>[];
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Align(
        alignment: Alignment.centerLeft,
        child: SizedBox(
          width: 360,
          height: 450,
          child: SwipeGestureCard(
            enabled: true,
            onDecision: (action) async { actions.add(action); },
            onInteractionChanged: interactions.add,
            onTap: () { taps++; },
            child: const ColoredBox(color: Colors.blue),
          ),
        ),
      )),
    ));
    final card = find.byKey(const ValueKey('swipe-gesture-surface'));
    final screenCenter = tester.view.physicalSize.width /
        tester.view.devicePixelRatio / 2;
    final start = tester.getCenter(card);
    // 카드 센터보다 오른쪽이지만 화면 센터보다 왼쪽이다.
    expect(start.dx + 20, lessThan(screenCenter));
    final diagonal = await tester.startGesture(start);
    await diagonal.moveBy(const Offset(10, 60));
    await tester.pump(const Duration(milliseconds: 16));
    await diagonal.moveBy(const Offset(10, 60));
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.text('pending'), findsOneWidget);
    await diagonal.up();
    await tester.pumpAndSettle();
    expect(actions, [SwipeAction.pendingDeletion]);
    expect(interactions, [true, false]);

    // 시작점은 왼쪽, 종료점은 화면 오른쪽 절반.
    final cross = await tester.startGesture(start);
    await cross.moveBy(Offset(screenCenter - start.dx + 20, 90));
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.text('keep'), findsOneWidget);
    await cross.up();
    await tester.pumpAndSettle();
    expect(actions, [SwipeAction.pendingDeletion, SwipeAction.keep]);

    final vertical = await tester.startGesture(start);
    await vertical.moveBy(const Offset(0, 100));
    await vertical.up();
    await tester.pumpAndSettle();
    expect(actions.length, 2);

    await tester.tap(card);
    expect(taps, 1);
  });

  testWidgets('right-side touch flips at the exact screen midpoint in both directions', (tester) async {
    final actions = <SwipeAction>[];
    final interactions = <bool>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Center(child: SizedBox(
        width: 360, height: 450,
        child: SwipeGestureCard(
          enabled: true,
          onDecision: (action) async { actions.add(action); },
          onInteractionChanged: interactions.add,
          onTap: () {},
          child: const ColoredBox(color: Colors.blue),
        ),
      ))),
    ));
    final card = find.byKey(const ValueKey('swipe-gesture-surface'));
    final center = tester.view.physicalSize.width / tester.view.devicePixelRatio / 2;
    final y = tester.getCenter(card).dy;
    final finger = await tester.startGesture(Offset(center + 70, y));
    await finger.moveTo(Offset(center + 1, y));
    await tester.pump();
    expect(find.text('keep'), findsOneWidget);
    await finger.moveTo(Offset(center, y));
    await tester.pump();
    expect(find.text('keep'), findsNothing);
    expect(find.text('pending'), findsNothing);
    await finger.moveTo(Offset(center - 1, y));
    await tester.pump();
    expect(find.text('pending'), findsOneWidget);
    expect(find.text('keep'), findsNothing);
    await finger.moveTo(Offset(center + 1, y));
    await tester.pump();
    expect(find.text('keep'), findsOneWidget);
    await finger.moveTo(Offset(center - 1, y));
    await tester.pump();
    expect(find.text('pending'), findsOneWidget);
    await finger.up();
    await tester.pumpAndSettle();
    expect(actions, [SwipeAction.pendingDeletion]);
    expect(interactions, [true, false]);

    final reverse = await tester.startGesture(Offset(center - 70, y));
    await reverse.moveTo(Offset(center + 1, y));
    await tester.pump();
    expect(find.text('keep'), findsOneWidget);
    await reverse.up();
    await tester.pumpAndSettle();
    expect(actions, [SwipeAction.pendingDeletion, SwipeAction.keep]);
  });

  testWidgets('raw pointer cancellation never saves a decision', (tester) async {
    final actions = <SwipeAction>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: Center(child: SizedBox(width: 360, height: 450,
        child: SwipeGestureCard(
          enabled: true,
          onDecision: (action) async { actions.add(action); },
          onInteractionChanged: (_) {},
          onTap: () {},
          child: const ColoredBox(color: Colors.blue),
        ),
      )),
    )));
    final card = find.byKey(const ValueKey('swipe-gesture-surface'));
    final finger = await tester.startGesture(tester.getCenter(card));
    await finger.moveBy(const Offset(-40, 0));
    await tester.pump();
    expect(find.text('pending'), findsOneWidget);
    await finger.cancel();
    await tester.pumpAndSettle();
    expect(actions, isEmpty);
  });

}
