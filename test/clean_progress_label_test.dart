import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swipe_clean/app/widgets/clean_ui.dart';

void main() {
  testWidgets('progress track has shared 8dp gap below count', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: CleanPanel(
        child: CleanProgressLabel(label: '2 / 20', value: .1),
      )),
    ));
    final text = tester.getRect(find.text('2 / 20'));
    final track = tester.getRect(find.byType(CleanProgress));
    expect(track.top - text.bottom, UiSpace.sm);
    expect(tester.takeException(), isNull);
  });
}
