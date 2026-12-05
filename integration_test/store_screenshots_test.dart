import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:integration_test/integration_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:swipe_clean/main.dart' as app;
import 'package:swipe_clean/app/core/services/analysis/analysis_queries.dart';
import 'package:swipe_clean/app/core/services/analysis/local_analysis_service.dart';
import 'package:swipe_clean/app/data/models/media_record.dart';
import 'package:swipe_clean/app/modules/analysis/analysis_page.dart';
import 'package:swipe_clean/app/modules/home/controllers/library_controller.dart';
import 'package:swipe_clean/app/modules/home/views/shell_page.dart';
import 'package:swipe_clean/app/modules/routine/routine_page.dart';
import 'package:swipe_clean/app/modules/swipe/views/swipe_page.dart';
import 'package:swipe_clean/app/modules/swipe/widgets/swipe_gesture_card.dart';
import 'package:swipe_clean/app/modules/tools/smart_tools_page.dart';
import 'package:swipe_clean/app/modules/trash/views/trash_page.dart';
import 'package:swipe_clean/app/widgets/media_thumbnail.dart';

/// 실제 앱, 실제 PhotoKit, 실제 분석을 사용한다. 전용 새 시뮬레이터에서만 실행.
/// 사진은 후보로 분류할 뿐 삭제 API나 결제 API를 호출하지 않는다.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('five localized store captures', (tester) async {
    expect(Platform.isIOS, isTrue);
    expect(const bool.fromEnvironment('STORE_SCREENSHOT_CAPTURE'), isTrue);
    app.main();

    Future<void> waitFor(bool Function() predicate, String message) async {
      final stop = DateTime.now().add(const Duration(seconds: 120));
      while (!predicate()) {
        if (DateTime.now().isAfter(stop)) fail(message);
        await tester.pump(const Duration(milliseconds: 150));
      }
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.takeException(), isNull);
    }

    await waitFor(() => find.byType(ShellPage).evaluate().isNotEmpty,
        'App failed to reach ShellPage');
    final library = Get.find<LibraryController>();
    await waitFor(() => library.ready.value && !library.busy.value,
        'Photo library unavailable. Grant permission on the dedicated simulator.');
    expect(library.permission.value, PermissionState.authorized);
    final assets = await PhotoManager.getAssetListRange(start: 0, end: 100, type: RequestType.image);
    expect(assets.length, greaterThanOrEqualTo(8));
    // 임의의 개인 사진 라이브러리에서 캡처되지 않도록 원본 이름을 전부 검사한다.
    for (final item in assets) {
      expect(await item.titleAsync, startsWith('SwipeCleanSample-'));
    }
    final records = await library.records(type: 1, limit: 60);
    expect(records.length, greaterThanOrEqualTo(8));
    final analysis = Get.find<LocalAnalysisService>();
    unawaited(analysis.run(exact: true));
    await waitFor(() => !analysis.running.value, 'Local analysis did not complete');
    final summary = await AnalysisQueries(library.repository.db).summary();
    expect(summary['analyzed'] as int, greaterThan(0));
    for (final item in records.take(3)) {
      await library.decide(item, ReviewState.pendingDeletion);
    }
    final output = Directory('${Directory.systemTemp.path}/swipeclean-store-captures');
    await output.create(recursive: true);

    Future<void> capture(String locale, String name, Finder expected) async {
      await waitFor(() => expected.evaluate().isNotEmpty, '$locale / $name not visible');
      await tester.pump(const Duration(seconds: 2));
      expect(tester.takeException(), isNull);
      // 같은 native screenshot key를 재사용하고 전송 payload를 비워 메모리 누적을 방지한다.
      final bytes = await binding.takeScreenshot('store-capture');
      binding.reportData?['screenshots'] = <dynamic>[];
      final path = File('${output.path}/$locale/$name.png');
      await path.parent.create(recursive: true);
      await path.writeAsBytes(bytes, flush: true);
    }

    Future<void> visit(Widget page, Finder expected, String locale, String name) async {
      final home = tester.element(find.byType(ShellPage));
      unawaited(Navigator.of(home).push<void>(MaterialPageRoute(builder: (_) => page)));
      await waitFor(() => find.byType(page.runtimeType).evaluate().isNotEmpty,
          '$locale / $name route did not open');
      if (page is AnalysisPage) {
        await waitFor(() => find.text('analysisResults'.tr).evaluate().isNotEmpty ||
            find.byType(Scrollable).evaluate().isNotEmpty, 'Analysis view unavailable');
        final scrollable = find.descendant(
          of: find.byType(AnalysisPage),
          matching: find.byType(Scrollable),
        ).first;
        await tester.scrollUntilVisible(expected, 250, scrollable: scrollable, maxScrolls: 20);
        await tester.ensureVisible(expected);
      }
      if (page is SmartToolsPage || name == '05-deletion-candidates') {
        await waitFor(() => find.byType(MediaThumbnail).evaluate().isNotEmpty,
            '$locale / $name did not load real photos');
      }
      await capture(locale, name, expected);
      Navigator.of(tester.element(expected.first)).pop();
      await waitFor(() => find.byType(ShellPage).evaluate().isNotEmpty, 'Return home failed');
    }

    for (final entry in const <String, Locale>{
      'en-US': Locale('en'), 'ja': Locale('ja'), 'ko': Locale('ko'),
      'zh-Hans': Locale('zh', 'CN'), 'es-ES': Locale('es'),
    }.entries) {
      await library.repository.setSetting('language', entry.value.languageCode);
      await Get.updateLocale(entry.value);
      await capture(entry.key, '01-home', find.text('homeHeading'.tr));
      await visit(const SwipePage(), find.byType(SwipeGestureCard), entry.key, '02-swipe');
      await visit(const AnalysisPage(), find.byKey(const ValueKey('analysis-result-duplicate')),
          entry.key, '03-analysis');
      await visit(const SmartToolsPage(), find.byType(SmartToolsPage), entry.key, '04-smart-tools');
      await visit(Scaffold(appBar: AppBar(title: Text('trash'.tr)), body: const SafeArea(child: TrashPage())),
          find.byType(TrashPage), entry.key, '05-deletion-candidates');
      await visit(const RoutinePage(), find.byType(RoutinePage), entry.key, '06-daily-goal');
    }
  }, timeout: const Timeout(Duration(minutes: 20)));
}
