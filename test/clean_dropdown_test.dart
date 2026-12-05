import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swipe_clean/app/widgets/clean_ui.dart';

void main() {
  testWidgets('null selection is not confused with dismissal', (tester) async {
    String? value = '2026';
    var calls = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: StatefulBuilder(builder: (context, setState) {
        return SizedBox(width: 140, child: CleanDropdown<String>(
          value: value,
          items: const [
            DropdownMenuItem<String>(value: null, child: Text('All years')),
            DropdownMenuItem<String>(value: '2026', child: Text('2026')),
          ],
          onChanged: (v) => setState(() { value = v; calls++; }),
        ));
      })),
    ));
    await tester.tap(find.byType(OutlinedButton));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    await tester.tap(find.text('All years'));
    await tester.pumpAndSettle();
    expect(value, isNull);
    expect(calls, 1);
    expect(find.text('All years'), findsOneWidget);
    await tester.tap(find.byType(OutlinedButton));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(calls, 1);
  });

  testWidgets('disabled option and narrow dark layout', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(body: SizedBox(width: 120, child: CleanDropdown<int>(
        value: 1,
        items: const [
          DropdownMenuItem(value: 1, child: Text('Very long translated option')),
          DropdownMenuItem(value: 2, enabled: false, child: Text('Unavailable')),
        ],
        onChanged: (_) => fail('disabled option must not be selected'),
      ))),
    ));
    expect(tester.takeException(), isNull);
    await tester.tap(find.byType(OutlinedButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unavailable'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
