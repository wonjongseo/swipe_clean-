import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:swipe_clean/app/core/services/media/media_service.dart';
import 'package:swipe_clean/app/data/database/app_database.dart';
import 'package:swipe_clean/app/data/models/media_record.dart';
import 'package:swipe_clean/app/data/repositories/cleanup_repository.dart';
import 'package:swipe_clean/app/data/repositories/routine_repository.dart';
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
  late RoutineRepository routine;
  late LibraryController controller;
  final now = DateTime.now();
  final day = DateTime(now.year, now.month, now.day);
  final tomorrow = DateTime(now.year, now.month, now.day + 1);

  setUp(() async {
    database = await AppDatabase.open(path: inMemoryDatabasePath);
    repository = CleanupRepository(database);
    routine = RoutineRepository(repository);
    controller = LibraryController(repository, DeletionService(_FakeMedia()));
    for (final id in ['a', 'b', 'video']) {
      await database.db.insert('media_assets', {
        'id': id, 'type': id == 'video' ? 2 : 1,
        'created': day.millisecondsSinceEpoch, 'modified': 1,
        'width': 100, 'height': 100, 'duration': 0, 'bytes': 1000,
      });
    }
  });
  tearDown(() async => database.db.close());

  Future<MediaRecord> record(String id) async => MediaRecord(
    (await database.db.query('media_assets', where: 'id=?', whereArgs: [id])).single,
  );

  Future<int> statisticCount(String period) async =>
      (await repository.statistics(period)).fold<int>(
        0, (sum, row) => sum + (row['reviewed'] as num).toInt(),
      );

  Future<void> expectCounts(int expected) async {
    controller.revision.value++;
    final stats = await controller.stats();
    expect(stats['reviewed'], expected);
    expect(stats['reviewTotal'], 3);
    expect(stats['remaining'], 3 - expected);
    expect((await controller.months()).single['reviewed'], expected);
    expect((await controller.statsForType(1))['reviewed'], expected);
    expect(await routine.reviewedSince(day, tomorrow), expected);
    for (final period in ['daily', 'weekly', 'monthly']) {
      expect(await statisticCount(period), expected, reason: period);
    }
  }

  test('removing candidates decreases all review counts, re-review and undo count once', () async {
    await repository.decide('a', ReviewState.pendingDeletion);
    await repository.decide('b', ReviewState.kept);
    await expectCounts(2);
    expect(await repository.updateManaged([await record('a')],
        state: ReviewState.unreviewed), 1);
    await expectCounts(1);
    await repository.undo();
    await expectCounts(2);
    await repository.updateManaged([await record('a')],
        state: ReviewState.unreviewed);
    await expectCounts(1);
    await repository.decide('a', ReviewState.kept);
    await expectCounts(2);
    await repository.updateManaged([await record('a')], favorite: true);
    await repository.updateManaged([await record('a')],
        state: ReviewState.pendingDeletion);
    await expectCounts(2);
    await repository.completeDeletion(['a', 'a']);
    await expectCounts(2);
    expect((await repository.statistics('daily')).single['count'], 1);
    await repository.reset();
    expect(await statisticCount('monthly'), 0);
    expect(await routine.reviewedSince(day, tomorrow), 0);
  });

  test('reclassification or favorite changes do not count yesterday’s photo again today', () async {
    final yesterday = DateTime(now.year, now.month, now.day - 1, 12);
    await repository.decide('a', ReviewState.kept);
    for (final table in ['cleanup_actions', 'review_events']) {
      await database.db.update(table, {'created': yesterday.millisecondsSinceEpoch},
        where: 'asset_id=?', whereArgs: ['a']);
    }
    await repository.updateManaged([await record('a')], favorite: true);
    await repository.updateManaged([await record('a')],
        state: ReviewState.pendingDeletion);
    expect(await routine.reviewedSince(day, tomorrow), 0);
    expect(await routine.reviewedSince(yesterday, day), 1);
    expect(await statisticCount('daily'), 1);
    await repository.updateManaged([await record('a')],
        state: ReviewState.unreviewed);
    expect(await statisticCount('daily'), 0);
    await repository.decide('a', ReviewState.kept);
    expect(await routine.reviewedSince(day, tomorrow), 1);
    expect(await routine.reviewedSince(yesterday, day), 0);
    expect(await statisticCount('daily'), 1);
    await repository.undo();
    expect(await statisticCount('daily'), 0);
    await repository.undo();
    expect(await routine.reviewedSince(yesterday, day), 1);
    expect(await routine.reviewedSince(day, tomorrow), 0);
  });

  test('legacy duplicate events and removed items do not inflate counts', () async {
    await repository.decide('a', ReviewState.pendingDeletion);
    await repository.updateManaged([await record('a')], state: ReviewState.unreviewed);
    await repository.decide('b', ReviewState.kept);
    await repository.decide('video', ReviewState.kept);
    await database.db.insert('review_events', {
      'asset_id': 'b', 'state': 'kept', 'created': now.millisecondsSinceEpoch,
    });
    await database.db.insert('review_events', {
      'asset_id': 'a', 'state': 'unreviewed', 'created': now.millisecondsSinceEpoch,
    });
    expect(await statisticCount('monthly'), 2);
    expect(await routine.reviewedSince(day, tomorrow), 1);
    await database.db.update('media_assets', {'visible': 0},
      where: 'id=?', whereArgs: ['b']);
    expect(await statisticCount('monthly'), 1);
    expect(await routine.reviewedSince(day, tomorrow), 0);
  });
}
