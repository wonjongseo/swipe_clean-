import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:swipe_clean/app/core/services/media/media_service.dart';
import 'package:swipe_clean/app/data/database/app_database.dart';
import 'package:swipe_clean/app/data/models/media_record.dart';
import 'package:swipe_clean/app/data/models/media_order.dart';
import 'package:swipe_clean/app/data/repositories/cleanup_repository.dart';
import 'package:swipe_clean/app/modules/home/controllers/library_controller.dart';
import 'package:swipe_clean/app/modules/swipe/views/swipe_page.dart';

class NoMedia implements MediaRepository {
  @override
  Future<List<String>> delete(List<String> ids) async => [];
}

class MemorySettingsRepository extends CleanupRepository {
  MemorySettingsRepository(super.database);
  @override
  Future<void> setSetting(String key, String value) async {}
}

class SwipeTestController extends LibraryController {
  SwipeTestController(CleanupRepository repository)
    : super(repository, DeletionService(NoMedia()));
  int reads = 0;
  int aggregates = 0;
  int measurements = 0;
  @override
  Future<Map<String, Object?>> statsForType(int type, {String? month, String? albumId, List<String>? ids}) async {
    aggregates++;
    return {'total': 20000, 'remaining': 20000};
  }

  @override
  // 플랫폼 감시 없이 조회 횟수를 검증한다.
  // ignore: must_call_super
  void onInit() {}
  @override
  void onClose() {}
  @override
  Future<List<MediaRecord>> records({
    String? month,
    String? state,
    int? type,
    int offset = 0,
    String? albumId,
    bool favoritesOnly = false,
    MediaOrder order = MediaOrder.newest,
    int limit = 60,
    List<String>? ids,
  }) async {
    reads++;
    return List.generate(
      3,
      (i) => MediaRecord({
        'id': 'test-$i',
        'type': 1,
        'created': 1,
        'modified': 1,
        'width': 100,
        'height': 100,
        'state': 'unreviewed',
        'favorite': 0,
      }),
    );
  }

  @override
  Future<Map<String, Object?>> stats() async {
    aggregates++;
    return {'total': 20000, 'remaining': 20000};
  }

  @override
  Future<void> measureSize(MediaRecord item) async {
    measurements++;
  }

  @override
  Future<void> decide(
    MediaRecord item,
    ReviewState state, {
    bool favorite = false,
  }) async {
    revision.value++;
  }
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late AppDatabase db;
  setUp(() async {
    db = await AppDatabase.open(path: inMemoryDatabasePath);
  });
  tearDown(() async {
    Get.reset();
    await db.db.close();
  });
  testWidgets('드래그와 연속 정리는 추가 집계 및 원본 크기 계산을 하지 않는다', (tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('swipe_clean/device'),
          (_) async => null,
        );
    final c = SwipeTestController(MemorySettingsRepository(db));
    c.permission.value = PermissionState.authorized;
    c.ready.value = true;
    Get.put<LibraryController>(c);
    await tester.pumpWidget(const GetMaterialApp(home: SwipePage()));
    await tester.pump(const Duration(seconds: 1));
    expect(c.reads, 1);
    expect(c.aggregates, 1);
    expect(c.measurements, 0);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('swipe-gesture-surface'))),
    );
    for (var i = 0; i < 8; i++) {
      await gesture.moveBy(const Offset(1, 0));
      await tester.pump(const Duration(milliseconds: 40));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(c.reads, 1);
    expect(c.aggregates, 1);
    await tester.tap(find.byTooltip('keep'));
    await tester.pumpAndSettle();
    expect(c.reads, 1);
    expect(c.aggregates, 1);
    expect(c.measurements, 0);
    expect(find.textContaining('19999'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  test('2만 개 날짜 범위 조회는 인덱스를 사용하고 집계 캐시를 갱신한다', () async {
    final batch = db.db.batch();
    for (var i = 0; i < 20000; i++) {
      batch.insert('media_assets', {
        'id': '$i',
        'type': 1,
        'created': DateTime(
          2025,
          1,
          1,
        ).add(Duration(hours: i)).millisecondsSinceEpoch,
        'modified': 1,
        'width': 100,
        'height': 100,
        'duration': 0,
      });
    }
    await batch.commit(noResult: true);
    final c = LibraryController(
      CleanupRepository(db),
      DeletionService(NoMedia()),
    );
    final watch = Stopwatch()..start();
    final rows = await c.records(month: '2026-01', state: 'unreviewed');
    watch.stop();
    expect(rows.length, 60);
    expect(rows.every((a) => a.month == '2026-01'), isTrue);
    final plan = await db.db.rawQuery(
      'EXPLAIN QUERY PLAN SELECT * FROM media_assets WHERE visible=1 AND state=? AND created>=? AND created<? ORDER BY created DESC,id LIMIT 60',
      [
        'unreviewed',
        DateTime(2026, 1).millisecondsSinceEpoch,
        DateTime(2026, 2).millisecondsSinceEpoch,
      ],
    );
    expect(plan.toString(), contains('media_review_page'));
    expect(plan.toString(), isNot(contains('TEMP B-TREE')));
    final first = c.stats();
    expect(identical(first, c.stats()), isTrue);
    expect((await first)['total'], 20000);
    await c.repository.decide(rows.first.id, ReviewState.kept);
    c.revision.value++;
    expect(identical(first, c.stats()), isFalse);
    expect((await c.stats())['remaining'], 19999);
    debugPrint(
      '20,000-row indexed query: ${watch.elapsedMicroseconds / 1000} ms (host SQLite, not device FPS)',
    );
  });
}
