import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swipe_clean/app/core/theme/swipe_theme.dart';
import 'package:swipe_clean/app/widgets/clean_ui.dart';

void main() {
  testWidgets('좁은 화면의 라이트·다크 테마에서도 좌우 버튼이 조작 가능하다', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final brightness in Brightness.values) {
      var keep = 0;
      var remove = 0;
      await tester.pumpWidget(MaterialApp(
        theme: SwipeTheme.build(brightness),
        home: Scaffold(body: Center(child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Expanded(child: CleanDecisionButton(
              label: '삭제 후보', icon: Icons.delete_outline,
              danger: true, onPressed: () { remove++; },
            )),
            const SizedBox(width: 10),
            Expanded(child: CleanDecisionButton(
              label: '보존', icon: Icons.check, onPressed: () { keep++; },
            )),
          ]),
        ))),
      ));
      await tester.tap(find.byTooltip('삭제 후보'));
      await tester.tap(find.byTooltip('보존'));
      await tester.pumpAndSettle();
      expect(remove, 1);
      expect(keep, 1);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('진행률은 범위를 벗어나거나 비정상 수치여도 안전하다', (tester) async {
    for (final value in [-1.0, 2.0, double.nan]) {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: CleanProgress(value: value)),
      ));
      final progress = tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator));
      expect(progress.value, value == 2.0 ? 1.0 : 0.0);
      expect(tester.takeException(), isNull);
    }
  });
}
