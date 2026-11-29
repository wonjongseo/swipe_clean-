import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:swipe_clean/app/core/services/media/media_service.dart';
import 'package:swipe_clean/app/data/database/app_database.dart';
import 'package:swipe_clean/app/data/models/media_order.dart';
import 'package:swipe_clean/app/data/models/media_record.dart';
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
  late LibraryController c;

  Future<void> insert(String id, {int created = 1, int type = 1, int? bytes, int visible = 1}) async {
    await database.db.insert('media_assets', {
      'id': id, 'type': type, 'created': created, 'modified': 1,
      'width': 100, 'height': 100, 'duration': 0, 'visible': visible, 'bytes': bytes,
    });
  }

  setUp(() async {
    database = await AppDatabase.open(path: inMemoryDatabasePath);
    repository = CleanupRepository(database);
    c = LibraryController(repository, DeletionService(_FakeMedia()));
  });
  tearDown(() => database.db.close());

  test('실제 성공한 삭제만 진행률에 유지하며 중복 이력은 한 번만 센다', () async {
    await insert('a');
    await insert('b');
    await insert('hidden', visible: 0);
    await repository.decide('a', ReviewState.pendingDeletion);
    final before = await c.statsForType(1);
    expect(before['reviewTotal'], 2);
    expect(before['remaining'], 1);
    await repository.completeDeletion(['a']);
    await database.db.insert('cleanup_history', {'asset_id': 'a', 'created': 2});
    final after = await c.statsForType(1);
    expect(after['total'], 1);
    expect(after['reviewTotal'], 2);
    expect(after['remaining'], 1);
    expect((await c.stats())['completed'], 1);
    await repository.reset();
    expect((await c.statsForType(1))['reviewTotal'], 1);
  });

  test('보존 즐겨찾기 해제 및 재분류는 수정/상태를 검증하고 undo 가능하다', () async {
    await insert('a');
    await repository.decide('a', ReviewState.kept, favorite: true);
    final item = (await c.records(favoritesOnly: true)).single;
    expect(await repository.updateManaged([item], favorite: false), 1);
    expect(await c.recordCount(favoritesOnly: true), 0);
    expect(await repository.updateManaged([item], state: ReviewState.unreviewed), 0);
    await repository.undo();
    expect(await c.recordCount(favoritesOnly: true), 1);
    expect(await repository.updateManaged([item], state: ReviewState.unreviewed, favorite: false), 1);
    expect((await c.records()).single.state, ReviewState.unreviewed);
    await repository.undo();
    expect((await c.records()).single.state, ReviewState.kept);
  });

  test('삭제 후보 필터/정렬/일괄 선택 한도는 사진 접근과 무관한 DB 조회다', () async {
    await insert('small', bytes: 10, created: 1);
    await insert('large', bytes: 100, created: 2);
    await insert('unknown', created: 3);
    await insert('video', type: 2, bytes: 999);
    for (final id in ['small', 'large', 'unknown', 'video']) {
      await repository.decide(id, ReviewState.pendingDeletion);
    }
    final rows = await c.records(state: 'pendingDeletion', type: 1, order: MediaOrder.largest);
    expect(rows.map((a) => a.id).toList(), ['large', 'small', 'unknown']);
    expect(await c.recordCount(state: 'pendingDeletion', type: 1), 3);
    final batch = database.db.batch();
    for (var i = 0; i < 510; i++) {
      batch.insert('media_assets', {
        'id': 'item-$i', 'created': i, 'modified': 1, 'type': 1,
        'width': 1, 'height': 1, 'duration': 0, 'state': 'pendingDeletion',
      });
    }
    await batch.commit(noResult: true);
    expect((await c.records(state: 'pendingDeletion', type: 1, limit: 1000)).length, 500);
    expect(await c.recordCount(state: 'pendingDeletion', type: 1), 513);
    expect((await c.records(state: 'pendingDeletion', type: 1, limit: 500, offset: 500)).length, 13);
  });
}
