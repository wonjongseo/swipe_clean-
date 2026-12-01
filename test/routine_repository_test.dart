import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:swipe_clean/app/core/services/platform/system_bridge.dart';
import 'package:swipe_clean/app/data/database/app_database.dart';
import 'package:swipe_clean/app/data/models/media_record.dart';
import 'package:swipe_clean/app/data/models/media_scope.dart';
import 'package:swipe_clean/app/data/repositories/cleanup_repository.dart';
import 'package:swipe_clean/app/data/repositories/routine_repository.dart';
import 'package:swipe_clean/app/modules/routine/smart_screenshot_page.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late AppDatabase database;
  late CleanupRepository cleanup;
  late RoutineRepository routine;
  final now = DateTime.now();

  Future<void> insert(String id, {int type = 1, int visible = 1, int firstSeen = 0, DateTime? created}) =>
      database.db.insert('media_assets', {
        'id': id, 'type': type, 'created': (created ?? now).millisecondsSinceEpoch,
        'modified': 1, 'width': 100, 'height': 100, 'duration': 0,
        'visible': visible, 'first_seen': firstSeen,
      }).then((_) {});

  setUp(() async {
    database = await AppDatabase.open(path: inMemoryDatabasePath);
    cleanup = CleanupRepository(database);
    routine = RoutineRepository(cleanup);
  });
  tearDown(() => database.db.close());

  test('오늘 목표 세션은 실제 미정리 사진만 포함하며 무제한 일반 정리를 막지 않는다', () async {
    await routine.setGoal(10);
    for (var i = 0; i < 15; i++) {
      await insert('photo$i');
    }
    await insert('hidden', visible: 0);
    await insert('video', type: 2);
    final first = await routine.todaySession(now);
    expect(first.length, 10);
    expect(first, isNot(contains('hidden')));
    expect(first, isNot(contains('video')));
    await cleanup.decide(first.first, ReviewState.kept);
    final resumed = await routine.todaySession(now);
    expect(resumed.toSet(), first.skip(1).toSet());
    expect((await routine.progress(now))['today'], 1);
    await cleanup.decide(first.first, ReviewState.pendingDeletion);
    expect((await routine.progress(now))['today'], 1);
    await cleanup.undo(scope: MediaScope(ids: first));
    await cleanup.undo(scope: MediaScope(ids: first));
    expect((await routine.progress(now))['today'], 0);
  });

  test('신규 사진과 과거의 오늘은 가시성/미정리 상태/기준일을 적용한다', () async {
    final day = DateTime(2026, 12, 1);
    await insert('memory', created: DateTime(2024, 12, 1));
    await insert('new', firstSeen: 200, created: day);
    await insert('hidden', visible: 0, firstSeen: 200, created: DateTime(2024, 12, 1));
    await insert('old', firstSeen: 50, created: DateTime(2024, 12, 2));
    expect(await routine.photoBatch('memory', day), ['memory']);
    expect(await routine.photoBatch('new', day, since: 100), ['new']);
    expect(await routine.photoBatch('new', day), isEmpty);
  });

  test('세션 밖 사진은 되돌리지 않고 빈/과도한 범위는 조회하지 않는다', () async {
    await insert('one');
    await insert('two');
    await cleanup.decide('one', ReviewState.kept);
    await cleanup.decide('two', ReviewState.pendingDeletion);
    expect(await cleanup.undo(scope: const MediaScope(ids: ['one'])), 'one');
    final two = await cleanup.reviewableRecord('two', scope: const MediaScope());
    expect(two!.state, ReviewState.pendingDeletion);
    expect(await cleanup.undo(scope: const MediaScope(ids: [])), isNull);
    expect(await cleanup.undo(scope: MediaScope(ids: List.filled(501, 'two'))), isNull);
  });

  test('외부 route는 허용된 화면만 수용하며 OCR은 추정 분류만 반환한다', () {
    expect(SystemBridge.validRoute('today_review'), 'today_review');
    expect(SystemBridge.validRoute('delete'), isNull);
    expect(SystemBridge.validRoute({'id': 'one'}), isNull);
    expect(screenshotCategory('クーポン'), 'coupon');
    expect(screenshotCategory('영수증'), 'receipt');
    expect(screenshotCategory('boarding pass'), 'reservation');
    expect(screenshotCategory('abc'), 'other');
  });
}
