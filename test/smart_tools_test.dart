import 'package:flutter_test/flutter_test.dart';
import 'package:swipe_clean/app/core/services/analysis/analysis_queries.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:swipe_clean/app/data/database/app_database.dart';
import 'package:swipe_clean/app/data/models/media_record.dart';
import 'package:swipe_clean/app/data/repositories/cleanup_repository.dart';
import 'package:swipe_clean/app/data/repositories/smart_tools_repository.dart';
import 'package:swipe_clean/app/data/repositories/routine_repository.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late AppDatabase db;
  late CleanupRepository repository;
  late SmartToolsRepository tools;

  setUp(() async {
    db = await AppDatabase.open(path: inMemoryDatabasePath);
    repository = CleanupRepository(db);
    tools = SmartToolsRepository(repository);
    for (final id in ['a','b','c']) {
      await db.db.insert('media_assets', {
        'id': id, 'type': 1, 'created': 1, 'modified': 1,
        'width': 100, 'height': 100, 'duration': 0, 'bytes': 1000000,
      });
    }
  });
  tearDown(() async => db.db.close());

  test('대표를 수동 지정하고 일괄 후보에서 제외한다', () async {
    await db.db.insert('analysis_groups',{'id':1,'kind':'similar','recommended':'a'});
    for(final id in ['a','b','c']) {
      await db.db.insert('analysis_members',{'group_id':1,'asset_id':id});
      await db.db.insert('analysis_features',{'id':id,'modified':1,'version':2});
    }
    final queries=AnalysisQueries(db.db);
    expect(await queries.chooseRepresentative('similar',1,'b',1),isTrue);
    final rows=await queries.items('similar',group:1,all:true);
    expect(rows.first['id'],'b');
    expect(AnalysisQueries.safeGroupSelection(rows,{'a','b','c'}),{'a','c'});
    expect(await queries.chooseRepresentative('similar',1,'b',2),isFalse);
  });

  test('촬영 간격 두 시간 초과로 묶음을 분리하고 처리한 사진은 제외한다', () async {
    await db.db.update('media_assets',{'created':3*60*60*1000},where:'id=?',whereArgs:['a']);
    final sessions=await tools.captureSessions();
    expect(sessions.map((g)=>g.length).toList(),[1,2]);
    await repository.decide('a',ReviewState.kept);
    expect((await tools.captureSessions()).single.length,2);
  });

  test('보호된 항목은 후보 추가, 일괄 분류, undo로 다시 후보가 되지 않는다', () async {
    final item = (await tools.search()).first;
    expect(await repository.decide(item.id, ReviewState.pendingDeletion), isTrue);
    expect(await repository.setProtected(item, true), isTrue);
    final protected = (await tools.search(protectedOnly: true)).single;
    expect(protected.state, ReviewState.unreviewed);
    expect(await repository.decide(item.id, ReviewState.pendingDeletion), isFalse);
    expect(await repository.updateManaged([protected], state: ReviewState.pendingDeletion), 0);
    expect(await repository.undo(), isNull);
    expect(await repository.setProtected(protected, false), isTrue);
    expect(await repository.decide(item.id, ReviewState.pendingDeletion), isTrue);
  });

  test('용량 목표는 보호, 즐겨찾기, 보존, 미확인 용량을 제외하고 중복 합산하지 않는다', () async {
    final items = await tools.search();
    await repository.setProtected(items[0], true);
    await repository.decide(items[1].id, ReviewState.kept, favorite: true);
    final eligible = (await tools.search(goalMode: true)).single;
    expect(eligible.id, items[2].id);
    expect(SmartToolsRepository.selectedBytes([eligible, eligible]), 1000000);
    expect(SmartToolsRepository.selectedBytes(await tools.search(protectedOnly: true)), 0);
    expect(await tools.search(minimumBytes: 2000000), isEmpty);
    await db.db.update('media_assets', {'bytes': null}, where: 'id=?', whereArgs: [eligible.id]);
    expect(await tools.search(goalMode: true), isEmpty);
  });

  test('기간 및 앨범 규칙은 개별 보호와 독립적으로 후보를 차단한다', () async {
    await repository.decide('a',ReviewState.pendingDeletion);
    await repository.setRangeProtection(0,2,true);
    expect(await tools.search(protectedOnly:true),hasLength(3));
    expect(await repository.decide('a',ReviewState.pendingDeletion),isFalse);
    await db.db.insert('media_assets',{'id':'new','type':1,'created':1,'modified':1,'width':100,'height':100,'duration':0});
    expect(await repository.decide('new',ReviewState.pendingDeletion),isFalse);
    final a=(await tools.search()).firstWhere((x)=>x.id=='a');
    await repository.setProtected(a,true);
    await repository.setRangeProtection(0,2,false);
    expect((await tools.search(protectedOnly:true)).map((x)=>x.id),['a']);
    await repository.setAlbumProtection('album','Album',true);
    await db.db.insert('album_members',{'album_id':'album','asset_id':'b'});
    expect(await repository.decide('b',ReviewState.pendingDeletion),isFalse);
    await db.db.delete('album_members',where:'album_id=?',whereArgs:['album']);
    expect(await repository.decide('b',ReviewState.pendingDeletion),isTrue);
  });

  test('비율 및 OCR 파생 분류는 현재 버전에만 적용한다', () async {
    await db.db.update('media_assets',{'width':200},where:'id=?',whereArgs:['a']);
    await db.db.update('media_assets',{'height':200},where:'id=?',whereArgs:['b']);
    expect((await tools.search(aspect:'landscape')).single.id,'a');
    expect((await tools.search(aspect:'portrait')).single.id,'b');
    expect((await tools.search(aspect:'square')).single.id,'c');
    final a=(await tools.search(aspect:'landscape')).single;
    await tools.setCategory(a,'document');
    expect((await tools.search(category:'document')).single.id,'a');
    await db.db.update('media_assets',{'modified':2},where:'id=?',whereArgs:['a']);
    expect(await tools.search(category:'document'),isEmpty);
  });

  test('스마트 앨범과 태그는 로컬에서 저장하고 필터링한다', () async {
    await tools.saveFilter('Album', {'type':1,'minimumMb':1});
    expect((await tools.savedFilters())['Album']?['type'],1);
    await tools.setTag('a','trip',true);
    expect(await tools.tags(assetId:'a'),['trip']);
    expect((await tools.search(tag:'trip')).map((i)=>i.id),['a']);
    await tools.setTag('a','trip',false);
    expect(await tools.search(tag:'trip'),isEmpty);
    await tools.saveFilter('Album',null);
    expect(await tools.savedFilters(),isEmpty);
  });

  test('saved filter limit and invalid names report failure', () async {
    expect(await tools.saveFilter(' ', {'type': 1}), isFalse);
    for (var i = 0; i < 100; i++) {
      expect(await tools.saveFilter('filter-$i', {'type': 1}), isTrue);
    }
    expect(await tools.saveFilter('overflow', {'type': 1}), isFalse);
    expect((await tools.savedFilters()).length, 100);
    expect(await tools.saveFilter('filter-0', {'type': 2}), isTrue);
    expect((await tools.savedFilters())['filter-0']?['type'], 2);
    expect(await tools.saveFilter('filter-0', null), isTrue);
    expect(await tools.saveFilter('overflow', {'type': 1}), isTrue);
  });

  test('주간 목표는 일일 목표와 독립적으로 저장된다', () async {
    final routine = RoutineRepository(repository);
    expect(await routine.weeklyGoal(), 140);
    await routine.setWeeklyGoal(350);
    expect(await routine.weeklyGoal(), 350);
    expect(await routine.goal(), 20);
    await routine.setWeeklyGoal(0);
    expect(await routine.weeklyGoal(), 350);
  });
}
