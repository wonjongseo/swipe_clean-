import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:swipe_clean/app/core/services/analysis/analysis_queries.dart';
import 'package:swipe_clean/app/core/services/analysis/local_analysis_service.dart';
import 'package:swipe_clean/app/data/database/app_database.dart';
import 'package:swipe_clean/app/data/repositories/cleanup_repository.dart';

/// 실제 사진 열기 없이 각 분석 항목이 DB에 저장된 후의 중단 흐름을 시험한다.
class _FakeAnalysis extends LocalAnalysisService {
  _FakeAnalysis(super.repository);
  final inspected = <String>[];
  int? stopAt;
  bool backgroundStop = false;
  bool stopInExact = false;
  bool access = true;

  @override
  Future<bool> hasAnalysisAccess() async => access;

  @override
  Future<void> analyzeOne(Map<String, Object?> row) async {
    final id = row['id'] as String;
    await repository.db.insert('analysis_features', {
      'id': id, 'modified': row['modified'], 'version': 2,
      'hash': '0123456789abcdef', 'sharpness': 10.0,
      'exposure': 128.0, 'screenshot': id == 'a' ? 1 : 0,
    });
    inspected.add(id);
    if (inspected.length == stopAt) {
      if (backgroundStop) {
        didChangeAppLifecycleState(AppLifecycleState.paused);
      } else {
        stopAndPublish();
      }
    }
  }

  @override
  Future<void> exactDuplicates() async {
    if (!stopInExact) return;
    await repository.db.rawUpdate(
      "UPDATE analysis_features SET sha='synthetic-digest' WHERE id IN ('a','b')",
    );
    stopAndPublish();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late AppDatabase database;
  late _FakeAnalysis service;
  late AnalysisQueries queries;
  late List<bool> screenFlags;
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() async {
    screenFlags = [];
    messenger.setMockMethodCallHandler(LocalAnalysisService.channel, (call) async {
      if (call.method == 'setAnalysisAwake') {
        screenFlags.add((call.arguments as Map)['enabled'] as bool);
      }
      return null;
    });
    database = await AppDatabase.open(path: inMemoryDatabasePath);
    service = _FakeAnalysis(CleanupRepository(database));
    queries = AnalysisQueries(database.db);
    for (final id in ['a', 'b', 'c', 'd']) {
      await database.db.insert('media_assets', {
        'id': id, 'type': 1, 'created': 1, 'modified': 1,
        'width': 100, 'height': 100, 'duration': 0,
      });
    }
  });
  tearDown(() async {
    messenger.setMockMethodCallHandler(LocalAnalysisService.channel, null);
    await database.db.close();
  });

  test('수동 중단은 저장된 사진의 유사 그룹을 공개하고 다음 실행에서 캐시를 재사용한다', () async {
    service.stopAt = 2;
    await service.run();
    expect(service.inspected, ['a', 'b']);
    expect(service.running.value, isFalse);
    expect(service.message.value, 'analysisPartialDone');
    expect(screenFlags, [true, false]);
    expect(service.keepingScreenOn.value, isFalse);
    final partial = await queries.summary();
    expect(partial['analyzed'], 2);
    expect((await queries.items('analyzedItems')).map((r) => r['id']).toSet(),
      {'a', 'b'});
    expect(partial['total'], 4);
    expect(partial['similar'], 1);
    expect(partial['duplicate'], 0);
    expect(partial['blurry'], 2);
    expect(partial['screenshots'], 1);
    expect((await queries.groups('similar')).single['total'], 2);

    service.stopAt = null;
    await service.run();
    expect(service.inspected, ['a', 'b', 'c', 'd']);
    expect((await queries.summary())['analyzed'], 4);
    expect((await queries.groups('similar')).single['total'], 4);
  });

  test('앱 백그라운드 중단은 새 그룹 계산을 시작하지 않는다', () async {
    service.stopAt = 2;
    service.backgroundStop = true;
    await service.run();
    expect(service.message.value, 'analysisPaused');
    expect(screenFlags.first, isTrue);
    expect(screenFlags.skip(1), everyElement(isFalse));
    expect(service.keepingScreenOn.value, isFalse);
    expect((await queries.summary())['analyzed'], 2);
    expect(await queries.groups('similar'), isEmpty);
  });

  test('원본 중복 검사 중단도 이미 저장된 SHA의 그룹을 공개한다', () async {
    service.stopInExact = true;
    await service.run(exact: true);
    expect(service.message.value, 'analysisPartialDone');
    final group = (await queries.groups('duplicate')).single;
    expect(group['total'], 2);
    expect((await queries.summary())['duplicate'], 1);
  });

  test('완료·권한 오류·재그룹에서도 화면 유지 설정을 원래대로 돌린다', () async {
    await service.run();
    expect(screenFlags, [true, false]);
    expect(service.keepingScreenOn.value, isFalse);
    screenFlags.clear();
    await service.regroup();
    expect(screenFlags, [true, false]);
    screenFlags.clear();
    service.access = false;
    await service.run();
    expect(service.message.value, 'error');
    expect(screenFlags, [true, false]);
    expect(service.keepingScreenOn.value, isFalse);
  });

  test('현재 수정 버전과 접근 가능한 사진만 결과 건수에 반영한다', () async {
    service.stopAt = 2;
    await service.run();
    await database.db.update('media_assets', {'visible': 0},
      where: 'id=?', whereArgs: ['a']);
    await database.db.update('media_assets', {'modified': 2},
      where: 'id=?', whereArgs: ['b']);
    final current = await queries.summary();
    expect(current['analyzed'], 0);
    expect(await queries.items('analyzedItems'), isEmpty);
    expect(current['total'], 3);
    expect(current['similar'], 0);
    expect(current['blurry'], 0);
    expect(current['screenshots'], 0);
  });
}
