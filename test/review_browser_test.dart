import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:swipe_clean/app/data/database/app_database.dart';
import 'package:swipe_clean/app/data/models/media_record.dart';
import 'package:swipe_clean/app/data/models/media_scope.dart';
import 'package:swipe_clean/app/data/repositories/cleanup_repository.dart';
import 'package:swipe_clean/app/modules/swipe/widgets/review_filmstrip.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late AppDatabase database;
  late CleanupRepository repository;

  Future<void> insert(String id, {int month = 1, int type = 1}) async {
    await database.db.insert('media_assets', {
      'id': id, 'type': type, 'created': DateTime(2026, month, 1).millisecondsSinceEpoch,
      'modified': 1, 'width': 100, 'height': 100, 'duration': 0,
    });
  }

  setUp(() async {
    database = await AppDatabase.open(path: inMemoryDatabasePath);
    repository = CleanupRepository(database);
  });
  tearDown(() async => database.db.close());

  test('이전 목록은 범위 내 최근 결정 순으로 중복 없이 조회하고 undo를 반영한다', () async {
    await insert('a');
    await insert('b');
    await insert('upcoming');
    await insert('otherMonth', month: 2);
    await insert('video', type: 2);
    for (final id in ['a', 'b', 'otherMonth', 'video']) {
      await repository.decide(id, ReviewState.kept);
    }
    await repository.decide('a', ReviewState.pendingDeletion);
    final scope = const MediaScope(month: '2026-01', type: 1);
    final recent = await repository.reviewedRecords(scope: scope);
    expect(recent.map((a) => a.id).toList(), ['a', 'b']);
    expect(recent.first.state, ReviewState.pendingDeletion);
    expect((await repository.reviewedRecords(scope: scope, limit: 1, offset: 1)).single.id, 'b');
    await repository.undo(scope: scope);
    expect((await repository.reviewedRecords(scope: scope)).map((a) => a.id).toList(), ['b', 'a']);
    await database.db.insert('album_members', {'album_id': 'album', 'asset_id': 'a'});
    expect((await repository.reviewedRecords(scope: const MediaScope(albumId: 'album', type: 1))).single.id, 'a');
  });

  test('미리보기 조회만으로는 분류 및 정리 기록이 변경되지 않는다', () async {
    await insert('old');
    await insert('current');
    await repository.decide('old', ReviewState.kept);
    const scope = MediaScope(type: 1);
    final old = (await repository.reviewableRecord('old', scope: scope))!;
    final current = (await repository.reviewableRecord('current', scope: scope))!;
    expect(old.state, ReviewState.kept);
    expect(current.state, ReviewState.unreviewed);
    expect((await database.db.query('cleanup_actions')).length, 1);
    expect(await repository.updateManaged([old], state: ReviewState.pendingDeletion), 1);
    expect((await repository.reviewableRecord('current', scope: scope))!.state, ReviewState.unreviewed);
    expect((await repository.reviewableRecord('old', scope: scope))!.state, ReviewState.pendingDeletion);
    expect((await database.db.query('cleanup_history')), isEmpty);
  });

  test('접근 불가·삭제 완료·수정으로 무효화된 과거 후보는 조회나 변경 대상이 아니다', () async {
    await insert('hidden');
    await insert('deleted');
    await insert('changed');
    for (final id in ['hidden', 'deleted', 'changed']) {
      await repository.decide(id, ReviewState.pendingDeletion);
    }
    const scope = MediaScope(type: 1);
    final changed = (await repository.reviewableRecord('changed', scope: scope))!;
    await database.db.update('media_assets', {'visible': 0}, where: 'id=?', whereArgs: ['hidden']);
    await repository.completeDeletion(['deleted']);
    await database.db.update('media_assets', {'modified': 2}, where: 'id=?', whereArgs: ['changed']);
    await repository.invalidateCandidate('changed', 2);
    expect(await repository.reviewedRecords(scope: scope), isEmpty);
    expect(await repository.reviewableRecord('hidden', scope: scope), isNull);
    expect(await repository.reviewableRecord('deleted', scope: scope), isNull);
    expect(await repository.updateManaged([changed], state: ReviewState.kept), 0);
  });

  testWidgets('접힌 썸네일은 로드하지 않으며 펼친 썸네일 선택은 미리보기 콜백만 호출한다', (tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('swipe_clean/device'), (_) async => null);
    MediaRecord make(String id, String state) => MediaRecord({
      'id': id, 'type': 1, 'state': state, 'favorite': 0,
    });
    final records = [make('old', 'kept'), make('current', 'unreviewed'), make('next', 'unreviewed')];
    var expanded = false;
    String? preview;
    await tester.pumpWidget(GetMaterialApp(
      home: Scaffold(body: StatefulBuilder(builder: (context, setState) {
        return ReviewFilmstrip(
          expanded: expanded, enabled: true, loading: false, failed: false,
          records: records, currentId: 'current',
          onToggle: () => setState(() => expanded = !expanded),
          onShowAll: () {},
          onPreview: (item) => preview = item.id,
        );
      })),
    ));
    expect(find.byKey(const ValueKey('review-filmstrip')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('review-filmstrip-toggle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('strip-old')));
    expect(preview, 'old');
    expect(records.first.state, ReviewState.kept);
    expect(records[1].state, ReviewState.unreviewed);
    await tester.pumpWidget(const SizedBox());
  });
}
