import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:swipe_clean/app/data/database/app_database.dart';
import 'package:swipe_clean/app/data/repositories/cleanup_repository.dart';
import 'package:swipe_clean/app/data/models/media_record.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Directory dir;
  late AppDatabase database;
  late CleanupRepository repository;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('swipe_test');
    database = await AppDatabase.open(path: '${dir.path}/test.db');
    repository = CleanupRepository(database);
    for (final id in ['a', 'b']) {
      await database.db.insert('media_assets', {
        'id': id,
        'type': 1,
        'created': 1,
        'modified': 1,
        'width': 100,
        'height': 100,
        'duration': 0,
        'bytes': 1000,
      });
    }
  });
  tearDown(() async {
    await database.db.close();
    await dir.delete(recursive: true);
  });
  test('재시작 후 분류와 즐겨찾기를 복원하고 되돌린다', () async {
    await repository.decide('a', ReviewState.kept, favorite: true);
    await repository.decide('a', ReviewState.pendingDeletion);
    await database.db.close();
    database = await AppDatabase.open(path: '${dir.path}/test.db');
    repository = CleanupRepository(database);
    expect(
      (await database.db.query(
        'media_assets',
        where: 'id=?',
        whereArgs: ['a'],
      )).first['state'],
      'pendingDeletion',
    );
    await repository.undo();
    final row = (await database.db.query(
      'media_assets',
      where: 'id=?',
      whereArgs: ['a'],
    )).first;
    expect(row['state'], 'kept');
    expect(row['favorite'], 1);
    await repository.undo();
    expect(
      (await database.db.query(
        'media_assets',
        where: 'id=?',
        whereArgs: ['a'],
      )).first['state'],
      'unreviewed',
    );
  });
  test('성공 ID만 완료 처리하고 중복 결과를 기록하지 않는다', () async {
    await repository.decide('a', ReviewState.pendingDeletion);
    await repository.decide('b', ReviewState.pendingDeletion);
    await repository.completeDeletion(['a', 'a']);
    expect((await database.db.query('cleanup_history')).length, 1);
    expect(
      (await database.db.query(
        'media_assets',
        where: 'id=?',
        whereArgs: ['b'],
      )).first['state'],
      'pendingDeletion',
    );
    expect(
      (await database.db.query(
        'media_assets',
        where: 'id=?',
        whereArgs: ['a'],
      )).first['visible'],
      0,
    );
  });
  test('제한 접근으로 숨겨진 항목은 삭제로 바뀌지 않는다', () async {
    await repository.decide('a', ReviewState.pendingDeletion);
    await database.db.update(
      'media_assets',
      {'visible': 0},
      where: 'id=?',
      whereArgs: ['a'],
    );
    await repository.decide('a', ReviewState.kept);
    expect(
      (await database.db.query(
        'media_assets',
        where: 'id=?',
        whereArgs: ['a'],
      )).first['state'],
      'pendingDeletion',
    );
  });
  test('초기화는 원본 삭제 없이 정리와 즐겨찾기만 초기화한다', () async {
    await repository.decide('a', ReviewState.kept, favorite: true);
    await repository.reset();
    final rows = await database.db.query('media_assets');
    expect(rows.length, 2);
    expect(rows.first['state'], 'unreviewed');
    expect(rows.first['favorite'], 0);
  });
  test('v1 업그레이드는 정리 상태를 보존하고 조회 인덱스를 추가한다', () async {
    await repository.decide('a', ReviewState.pendingDeletion, favorite: true);
    await database.db.execute('DROP INDEX media_review_page');
    await database.db.execute('DROP INDEX media_all_page');
    await database.db.setVersion(1);
    await database.db.close();
    database = await AppDatabase.open(path: '${dir.path}/test.db');
    expect(await database.db.getVersion(), 6);
    final row = (await database.db.query(
      'media_assets',
      where: 'id=?',
      whereArgs: ['a'],
    )).first;
    expect(row['state'], 'pendingDeletion');
    expect(row['favorite'], 1);
    expect(
      (await database.db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='index'",
      )).toString(),
      contains('media_review_page'),
    );
  });

  test('정리 횟수 제한 없이 사진 분류를 저장한다', () async {
    await repository.decide('a', ReviewState.kept);
    await repository.decide('b', ReviewState.pendingDeletion);
    expect(
      (await database.db.query(
        'media_assets',
        where: 'id=?',
        whereArgs: ['a'],
      )).first['state'],
      'kept',
    );
    expect(
      (await database.db.query(
        'media_assets',
        where: 'id=?',
        whereArgs: ['b'],
      )).first['state'],
      'pendingDeletion',
    );
  });
}
