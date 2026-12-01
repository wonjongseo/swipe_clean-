import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swipe_clean/app/modules/swipe/widgets/swipe_gesture_card.dart';
import 'package:swipe_clean/app/modules/swipe/widgets/swipe_review_layout.dart';

const _headerKey = ValueKey('header');
const _photoKey = ValueKey('photo');
const _detailsKey = ValueKey('details');
const _filmstripKey = ValueKey('filmstrip');
const _decisionsKey = ValueKey('decisions');
const _hintKey = ValueKey('hint');

Future<void> _pump(
  WidgetTester tester, {
  required Size size,
  bool expanded = false,
  bool hasDetails = true,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: size.width,
            height: size.height,
            child: SwipeReviewLayout(
              header: const SizedBox(key: _headerKey, height: 52),
              photo: SwipeGestureCard(
                key: _photoKey,
                enabled: true,
                onDecision: (_) async {},
                onInteractionChanged: (_) {},
                onTap: () {},
                nextCard: const ColoredBox(color: Colors.green),
                child: const ColoredBox(color: Colors.blue),
              ),
              details: hasDetails
                  ? const SizedBox(key: _detailsKey, height: 48)
                  : null,
              filmstrip: SizedBox(
                key: _filmstripKey,
                height: expanded ? 124 : 48,
              ),
              decisions: const SizedBox(key: _decisionsKey, height: 54),
              hint: const SizedBox(key: _hintKey, height: 20),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('사진만 남은 높이와 안전 영역 전체 가로폭을 사용한다', (tester) async {
    for (final size in [const Size(360, 580), const Size(320, 460)]) {
      await _pump(tester, size: size);
      final photo = find.byKey(_photoKey);
      final photoRect = tester.getRect(photo);
      expect(tester.getSize(photo), Size(size.width, size.height - 240));
      expect(tester.getSize(find.byKey(_headerKey)).width, size.width - 32);
      expect(tester.getSize(find.byKey(_detailsKey)).width, size.width - 34);
      expect(tester.getSize(find.byKey(_filmstripKey)).width, size.width - 24);
      expect(
        tester.getSize(find.byKey(_decisionsKey)),
        Size(size.width - 24, 54),
      );
      expect(
        photoRect.top - tester.getRect(find.byKey(_headerKey)).bottom,
        4,
      );
      expect(
        tester.getRect(find.byKey(_detailsKey)).top - photoRect.bottom,
        2,
      );
      final controls = [
        _detailsKey,
        _filmstripKey,
        _decisionsKey,
        _hintKey,
      ];
      for (var i = 1; i < controls.length; i++) {
        expect(
          tester.getRect(find.byKey(controls[i])).top,
          greaterThanOrEqualTo(tester.getRect(find.byKey(controls[i - 1])).bottom),
        );
      }
      expect(
        find.descendant(of: photo, matching: find.byType(ClipRRect)),
        findsNothing,
      );
      expect(
        find.descendant(of: photo, matching: find.byType(ClipRect)),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('필름스트립 확장과 정보 행 유무에 따라 사진 높이만 조정한다', (tester) async {
    const size = Size(360, 580);
    await _pump(tester, size: size);
    final initial = tester.getSize(find.byKey(_photoKey));
    final decisionRect = tester.getRect(find.byKey(_decisionsKey));

    await _pump(tester, size: size, expanded: true);
    expect(
      tester.getSize(find.byKey(_photoKey)),
      Size(initial.width, initial.height - 76),
    );
    expect(tester.getRect(find.byKey(_decisionsKey)), decisionRect);

    await _pump(tester, size: size, hasDetails: false);
    expect(find.byKey(_detailsKey), findsNothing);
    expect(
      tester.getSize(find.byKey(_photoKey)),
      Size(initial.width, initial.height + 50),
    );
    expect(tester.getRect(find.byKey(_decisionsKey)), decisionRect);
    expect(tester.takeException(), isNull);
  });
}
