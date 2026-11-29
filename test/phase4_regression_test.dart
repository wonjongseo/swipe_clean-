import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:swipe_clean/app/core/services/analysis/analysis_queries.dart';
import 'package:swipe_clean/app/core/services/media/media_service.dart';
import 'package:swipe_clean/app/data/database/app_database.dart';
import 'package:swipe_clean/app/data/models/media_record.dart';
import 'package:swipe_clean/app/data/models/media_scope.dart';
import 'package:swipe_clean/app/data/repositories/cleanup_repository.dart';
import 'package:swipe_clean/app/modules/home/controllers/library_controller.dart';

class _FakeMedia implements MediaRepository {
  @override
  Future<List<String>> delete(List<String> ids) async => [];
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late AppDatabase database;
  late CleanupRepository repository;
  late LibraryController controller;

  Future<void> insert(String id, {int type = 1, int month = 1, int modified = 1, int visible = 1}) async {
    await database.db.insert('media_assets', {
      'id': id, 'type': type, 'created': DateTime(2026, month, 1).millisecondsSinceEpoch,
      'modified': modified, 'width': 100, 'height': 100, 'duration': 0, 'visible': visible,
    });
  }

  setUp(() async {
    database = await AppDatabase.open(path: inMemoryDatabasePath);
    repository = CleanupRepository(database);
    controller = LibraryController(repository, DeletionService(_FakeMedia()));
  });
  tearDown(() async => database.db.close());

  test('월별·앨범별 통계와 카드 조회는 동일한 범위를 사용한다', () async {
    await insert('a');
    await insert('b', month: 2);
    await insert('c', type: 2);
    await database.db.insert('album_members', {'album_id': 'test', 'asset_id': 'a'});
    await database.db.insert('album_members', {'album_id': 'test', 'asset_id': 'c'});
    final january = await controller.statsForType(1, month: '2026-01');
    expect(january['total'], 1);
    final album = await controller.statsForType(1, albumId: 'test');
    expect(album['total'], 1);
    expect((await controller.records(month: '2026-01', type: 1)).single.id, 'a');
    expect((await controller.records(albumId: 'test', type: 1)).single.id, 'a');
    await repository.decide('a', ReviewState.kept);
    expect((await controller.statsForType(1, albumId: 'test'))['remaining'], 0);
  });

  test('revision 변경 후 사진·동영상 집계 캐시를 혼용하지 않는다', () async {
    await insert('photo', month: 1);
    await insert('video', type: 2, month: 2);
    expect((await controller.months(type: 1)).single['month'], '2026-01');
    expect((await controller.months(type: 2)).single['month'], '2026-02');
    controller.revision.value++;
    expect((await controller.months(type: 1)).single['month'], '2026-01');
    expect((await controller.months(type: 2)).single['month'], '2026-02');
  });

  test('변경된 후보는 재검토해야 하고 다른 범위의 undo는 실행하지 않는다', () async {
    await insert('a');
    await insert('b', month: 2);
    expect(await repository.decide('a', ReviewState.pendingDeletion, expectedModified: 9), isFalse);
    expect(await repository.decide('a', ReviewState.pendingDeletion, expectedModified: 1), isTrue);
    await repository.decide('b', ReviewState.kept);
    expect(await repository.undo(scope: const MediaScope(month: '2026-01', type: 1)), 'a');
    expect((await database.db.query('media_assets', where: 'id=?', whereArgs: ['b'])).single['state'], 'kept');
    await repository.decide('a', ReviewState.pendingDeletion);
    await repository.invalidateCandidate('a', 1);
    expect((await database.db.query('media_assets', where: 'id=?', whereArgs: ['a'])).single['state'], 'unreviewed');
    expect(await repository.undo(scope: const MediaScope(month: '2026-01')), isNull);
  });

  test('수정·접근 불가 사진은 그룹 상세에서도 제외하고 추천을 다시 선정한다', () async {
    await insert('a', visible: 0);
    await insert('b');
    await insert('c');
    await insert('changed', modified: 2);
    for (final id in ['a', 'b', 'c', 'changed']) {
      await database.db.insert('analysis_features', {'id': id, 'modified': 1, 'version': 2, 'sharpness': id == 'c' ? 100 : 10});
    }
    await database.db.insert('analysis_groups', {'id': 1, 'kind': 'similar', 'recommended': 'a'});
    for (final id in ['a', 'b', 'c', 'changed']) {
      await database.db.insert('analysis_members', {'group_id': 1, 'asset_id': id});
    }
    final q = AnalysisQueries(database.db);
    final first = (await q.groups('similar')).single;
    expect(first['total'], 2);
    expect(first['recommended'], 'c');
    final details = await q.items('similar', group: 1);
    expect(details.map((row) => row['id']).toSet(), {'b', 'c'});
    expect(details.every((row) => row['recommended'] == 'c'), isTrue);
    await database.db.update('media_assets', {'modified': 2}, where: 'id=?', whereArgs: ['b']);
    expect(await q.groups('similar'), isEmpty);
    expect(await q.items('similar', group: 1), isEmpty);
  });

  test('대량 앨범은 ID 바인딩 한도 없이 60개씩 조회한다', () async {
    final batch = database.db.batch();
    for (var i = 0; i < 3000; i++) {
      final id = 'item-$i';
      batch.insert('media_assets', {'id': id, 'type': 1, 'created': i, 'modified': 1, 'width': 1, 'height': 1, 'duration': 0});
      batch.insert('album_members', {'album_id': 'large', 'asset_id': id});
    }
    await batch.commit(noResult: true);
    expect((await controller.records(albumId: 'large', type: 1)).length, 60);
    expect((await controller.statsForType(1, albumId: 'large'))['total'], 3000);
  });
}
