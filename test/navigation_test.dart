import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:swipe_clean/app/data/database/app_database.dart';
import 'package:swipe_clean/app/data/repositories/cleanup_repository.dart';
import 'package:swipe_clean/app/core/services/media/media_service.dart';
import 'package:swipe_clean/app/core/translations/app_translations.dart';
import 'package:swipe_clean/app/modules/home/controllers/library_controller.dart';
import 'package:swipe_clean/app/modules/home/views/shell_page.dart';

class TestController extends LibraryController {
  TestController(super.repository, super.deletion);
  @override
  // 플랫폼 감시 없이 화면만 검증하는 테스트 컨트롤러다.
  // ignore: must_call_super
  void onInit() {}
  @override
  void onClose() {}
}

// UI navigation tests use immediate settings responses; SQLite persistence is
// covered separately by repository tests. No real FFI work enters FakeAsync.
class NavigationRepository extends CleanupRepository {
  NavigationRepository(AppDatabase database) : super(database);

  final settings = <String, String>{};

  @override
  Future<String?> setting(String key) async => settings[key];

  @override
  Future<void> setSetting(String key, String value) async {
    settings[key] = value;
  }
}

class FakeMedia implements MediaRepository {
  @override
  Future<List<String>> delete(List<String> ids) async => [];
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  testWidgets('권한 거부 화면과 설정 탭이 오류 없이 열린다', (tester) async {
    final db = (await tester.runAsync(
      () => AppDatabase.open(path: inMemoryDatabasePath),
    ))!;
    Get.testMode = true;
    Get.put(ThemePreferences(ThemeMode.system));
    final c = TestController(
      NavigationRepository(db),
      DeletionService(FakeMedia()),
    );
    c.permission.value = PermissionState.denied;
    Get.put<LibraryController>(c);
    await tester.pumpWidget(
      GetMaterialApp(
        translations: AppTranslations(),
        locale: const Locale('ko'),
        home: const ShellPage(),
      ),
    );
    await tester.pumpAndSettle();
    final access = find.byKey(const ValueKey('request-photo-access'));
    expect(access, findsOneWidget);
    expect(find.descendant(of: access, matching: find.text('사진 접근 허용')), findsOneWidget);
    expect(tester.widget<FilledButton>(access).onPressed, isNotNull);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    expect(find.text('언어'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    Get.reset();
    await tester.runAsync(() => db.db.close());
  });
}
