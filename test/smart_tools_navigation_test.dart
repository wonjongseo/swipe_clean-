import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swipe_clean/app/modules/tools/smart_tools_page.dart';
import 'package:swipe_clean/app/widgets/clean_ui.dart';

void main() {
  testWidgets('smart tool hub opens without a library controller', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SmartToolsPage()));
    expect(find.byType(CleanToolTile), findsWidgets);
    expect(find.text('searchTitle'), findsOneWidget);
    expect(find.text('goalTitle'), findsOneWidget);
    final list = find.byType(ListView);
    await tester.scrollUntilVisible(find.text('smartAlbumsTitle'), 200, scrollable: find.descendant(of: list, matching: find.byType(Scrollable)));
    expect(find.text('smartAlbumsTitle'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
