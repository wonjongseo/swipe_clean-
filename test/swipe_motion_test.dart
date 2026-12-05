import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swipe_clean/app/modules/swipe/widgets/swipe_gesture_card.dart';

void main() {
  test('net horizontal direction determines the decision regardless of angle', () {
    for (final dy in [-1000.0, -120.0, 0.0, 120.0, 1000.0]) {
      expect(SwipeMotion.resolve(Offset(-10, dy)), SwipeAction.pendingDeletion);
      expect(SwipeMotion.resolve(Offset(10, dy)), SwipeAction.keep);
    }
  });

  test('tap, vertical movement, return to start and tiny movement cancel', () {
    for (final dx in [-9.9, 0.0, 9.9]) {
      expect(SwipeMotion.resolve(Offset(dx, 100)), isNull);
    }
    expect(SwipeMotion.resolve(Offset.zero), isNull);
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

  testWidgets('left and right movements work at every starting position', (tester) async {
    final actions = <SwipeAction>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Center(child: SizedBox(
        width: 360, height: 450,
        child: SwipeGestureCard(
          enabled: true,
          onDecision: (action) async { actions.add(action); },
          onInteractionChanged: (_) {},
          onTap: () {},
          child: const ColoredBox(color: Colors.blue),
        ),
      ))),
    ));
    final card = find.byKey(const ValueKey('swipe-gesture-surface'));
    final center = tester.getCenter(card);
    for (final startX in [-100.0, 0.0, 100.0]) {
      for (final dx in [-24.0, 24.0]) {
        final finger = await tester.startGesture(center + Offset(startX, 0));
        await finger.moveBy(Offset(dx, 30));
        await tester.pump();
        final left = dx < 0;
        expect(find.text(left ? 'pending' : 'keep'), findsOneWidget);
        await finger.up();
        await tester.pumpAndSettle();
        expect(actions.last, left ? SwipeAction.pendingDeletion : SwipeAction.keep);
      }
    }
    expect(actions.length, 6);
  });

  testWidgets('reversal uses net displacement, returning to touch origin cancels', (tester) async {
    final actions = <SwipeAction>[];
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Center(child: SizedBox(
        width: 360, height: 450,
        child: SwipeGestureCard(
          enabled: true,
          onDecision: (action) async { actions.add(action); },
          onInteractionChanged: (_) {},
          onTap: () { taps++; },
          child: const ColoredBox(color: Colors.blue),
        ),
      ))),
    ));
    final card = find.byKey(const ValueKey('swipe-gesture-surface'));
    final start = tester.getCenter(card) + const Offset(70, 0);
    final finger = await tester.startGesture(start);
    await finger.moveBy(const Offset(-30, 0));
    await tester.pump();
    expect(find.text('pending'), findsOneWidget);
    await finger.moveTo(start);
    await tester.pump();
    expect(find.text('pending'), findsNothing);
    expect(find.text('keep'), findsNothing);
    await finger.moveBy(const Offset(30, 0));
    await tester.pump();
    expect(find.text('keep'), findsOneWidget);
    await finger.up();
    await tester.pumpAndSettle();
    expect(actions, [SwipeAction.keep]);

    final cancel = await tester.startGesture(start);
    await cancel.moveBy(const Offset(-40, 0));
    await cancel.moveTo(start);
    await cancel.up();
    await tester.pumpAndSettle();
    expect(actions.length, 1);
    final vertical = await tester.startGesture(start);
    await vertical.moveBy(const Offset(0, 100));
    await vertical.up();
    await tester.pumpAndSettle();
    expect(actions.length, 1);
    await tester.tap(card);
    expect(taps, 1);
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
