import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:swipe_clean/app/core/services/analysis/local_analysis_service.dart';
import 'package:swipe_clean/app/core/services/media/media_service.dart';
import 'package:swipe_clean/app/core/services/media/thumbnail_cache.dart';
import 'package:swipe_clean/app/core/translations/app_translations.dart';
import 'package:swipe_clean/app/data/database/app_database.dart';
import 'package:swipe_clean/app/data/repositories/cleanup_repository.dart';
import 'package:swipe_clean/app/modules/analysis/analysis_page.dart';
import 'package:swipe_clean/app/modules/home/controllers/library_controller.dart';
import 'package:swipe_clean/app/modules/swipe/views/review_preview_page.dart';

class _FakeMedia implements MediaRepository {
  @override
  Future<List<String>> delete(List<String> ids) async => [];
}

class _Library extends LibraryController {
  _Library(super.repository, super.deletion);

  @override
  // 실제 라이브러리 및 플랫폼 이벤트를 요청하지 않는다.
  // ignore: must_call_super
  void onInit() {}

  @override
  void onClose() {}
}

class _Analysis extends LocalAnalysisService {
  _Analysis(super.repository);

  @override
  // 테스트 DB만 사용한다.
  // ignore: must_call_super
  void onInit() {}

  @override
  void onClose() {}
}

/// FFI DB 응답과 화면 전환이 반영될 때까지 기다린다.
Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 80; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await tester.pump(const Duration(milliseconds: 50));
    if (finder.evaluate().isNotEmpty) return;
  }
  expect(finder, findsWidgets);
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  testWidgets('분석 결과 → 중복 그룹 → 사진 미리보기 → 선택으로 이동한다', (tester) async {
    const channel = MethodChannel('swipe_clean/device');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    ThumbnailCache.clear();
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      ThumbnailCache.clear();
    });
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final database = (await tester.runAsync(() async {
      final db = await AppDatabase.open(path: inMemoryDatabasePath);
      for (final id in ['a', 'b']) {
        await db.db.insert('media_assets', {
          'id': id, 'type': 1, 'created': 1, 'modified': 1,
          'width': 100, 'height': 100, 'duration': 0,
        });
        await db.db.insert('analysis_features', {
          'id': id, 'modified': 1, 'version': 2, 'sha': 'same',
        });
      }
      await db.db.insert('analysis_groups', {
        'id': 1, 'kind': 'duplicate', 'recommended': 'a',
      });
      for (final id in ['a', 'b']) {
        await db.db.insert('analysis_members', {'group_id': 1, 'asset_id': id});
      }
      return db;
    }))!;
    final repository = CleanupRepository(database);
    final library = _Library(repository, DeletionService(_FakeMedia()));
    library.ready.value = true;
    library.permission.value = PermissionState.authorized;
    Get.put<LibraryController>(library, permanent: true);
    Get.put<LocalAnalysisService>(_Analysis(repository), permanent: true);

    try {
      await tester.pumpWidget(GetMaterialApp(
        translations: AppTranslations(),
        locale: const Locale('ko'),
        home: const AnalysisPage(),
      ));
      final result = find.byKey(const ValueKey('analysis-result-duplicate'));
      await _waitFor(tester, result);
      await tester.ensureVisible(result);
      await tester.tap(result);
      await tester.pump();
      final group = find.byKey(const ValueKey('analysis-group-1'));
      await _waitFor(tester, group);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      await tester.tap(group);
      await tester.pump();
      final photo = find.byKey(const ValueKey('analysis-preview-b'));
      await _waitFor(tester, photo);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      final currentGroup = find.byWidgetPredicate((widget) {
        return widget is AnalysisResultsPage && widget.group == 1;
      });
      expect(currentGroup, findsOneWidget);
      expect(ModalRoute.of(tester.element(currentGroup))?.isCurrent, isTrue);
      expect(tester.widget<AnalysisResultsPage>(currentGroup).kind, 'duplicate');
      // 체크박스가 아닌 사진 중앙을 누르면 미리보기로만 이동한다.
      await tester.ensureVisible(photo);
      await tester.tap(photo);
      await tester.pump();
      await _waitFor(tester, find.byType(ReviewPreviewPage));
      await _waitFor(tester, find.byKey(const ValueKey('review-b:1')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(ReviewPreviewPage), findsOneWidget);
      await _waitFor(tester, find.text('2 / 2'));
      await tester.tap(find.byTooltip('reviewPrevious'.tr));
      await tester.pump();
      await _waitFor(tester, find.byKey(const ValueKey('review-a:1')));
      expect(find.text('1 / 2'), findsOneWidget);
      Navigator.of(tester.element(find.byType(ReviewPreviewPage))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(ModalRoute.of(tester.element(currentGroup))?.isCurrent, isTrue);
      final select = find.byKey(const ValueKey('analysis-select-b'));
      expect(tester.widget<Checkbox>(select).value, isFalse);
      await tester.tap(select);
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.widget<Checkbox>(select).value, isTrue);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox());
      Get.reset();
      await tester.runAsync(() => database.db.close());
    }
  });
}
