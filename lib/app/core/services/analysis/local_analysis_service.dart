import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:sqflite/sqflite.dart';
import '../../../data/repositories/cleanup_repository.dart';
import 'image_algorithms.dart';

/// CPU 분석을 별도의 종료 가능한 Isolate에서 수행한다.
Future<void> _analysisWorker(List<Object?> input) async {
  final port = input[0] as SendPort;
  try {
    final Object result;
    switch (input[1]) {
      case 'thumbnail':
        result = analyzeThumbnail(input[2] as Uint8List);
      case 'sha':
        result = await hashFile(input[2] as String);
      case 'groups':
        result = buildGroups(input[2] as Map<String, Object?>);
      default:
        throw ArgumentError('unknown analysis');
    }
    port.send([true, result]);
  } catch (error) {
    port.send([false, error.toString()]);
  }
}

class LocalAnalysisService extends GetxController with WidgetsBindingObserver {
  LocalAnalysisService(this.repository);
  final CleanupRepository repository;
  final running = false.obs, stopping = false.obs;
  final publishingPartial = false.obs;
  final keepingScreenOn = false.obs;
  bool _scanActive = false;
  bool _publishPartial = false;
  final progress = 0.0.obs, processed = 0.obs, skipped = 0.obs, total = 0.obs;
  final phase = 'analysisThumbnail'.obs, message = ''.obs;
  final distance = 4.obs;
  final blurThreshold = 80.0.obs;
  bool _cancel = false;
  Isolate? _worker;
  Completer<Object?>? _workDone;
  int _token = 0;
  static const channel = MethodChannel('swipe_clean/device');

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    unawaited(loadSettings());
  }

  Future<void> loadSettings() async {
    distance.value = (int.tryParse(await repository.setting('similarDistance') ?? '') ?? 4).clamp(0, 7).toInt();
    blurThreshold.value = (double.tryParse(await repository.setting('blurThreshold') ?? '') ?? 80).clamp(10, 250).toDouble();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      cancel();
    }
  }

  /// 사용자 요청은 스캔만 중단하고, 저장된 결과로 그룹을 생성한다.
  void stopAndPublish() {
    if (!running.value || stopping.value) return;
    _cancelWork(publishPartial: _scanActive);
  }

  // 백그라운드/종료 시에는 결과 생성도 즉시 중단한다.
  void cancel() {
    if (!running.value) return;
    _cancelWork(publishPartial: false);
    unawaited(_setAnalysisAwake(false));
  }

  /// 네이티브 화면 유지에는 추가 권한이나 백그라운드 실행 권한이 필요 없다.
  Future<void> _setAnalysisAwake(bool enabled) async {
    if (!enabled) keepingScreenOn.value = false;
    try {
      await channel.invokeMethod<void>('setAnalysisAwake', {
        'enabled': enabled,
      }).timeout(const Duration(seconds: 2));
      if (enabled && !_cancel) keepingScreenOn.value = true;
    } catch (_) {
      // 미지원 플랫폼/종료 중인 엔진에서도 분석 자체는 계속한다.
    }
  }

  void _cancelWork({required bool publishPartial}) {
    if (!running.value) return;
    _publishPartial = publishPartial && _scanActive;
    _cancel = true;
    stopping.value = true;
    _worker?.kill(priority: Isolate.immediate);
    final active = _workDone;
    if (active != null && !active.isCompleted) active.complete(null);
    unawaited(_cancelNative(_token));
  }

  Future<void> _cancelNative(int token) async {
    try {
      await channel.invokeMethod<void>('cancelAnalysis', {'token': token});
    } catch (_) {
      // 이미 끝난 요청 또는 종료 중인 엔진은 무시한다.
    }
  }

  Future<Object?> _work(String kind, Object payload) async {
    if (_cancel) return null;
    final done = Completer<Object?>();
    _workDone = done;
    final replies = ReceivePort();
    final subscription = replies.listen((message) {
      if (done.isCompleted) return;
      if (message is List && message.length == 2 && message[0] == true) {
        done.complete(message[1]);
      } else {
        done.complete(StateError('analysis worker failed'));
      }
    });
    try {
      final isolate = await Isolate.spawn(
        _analysisWorker, <Object?>[replies.sendPort, kind, payload],
        onError: replies.sendPort, onExit: replies.sendPort,
      );
      _worker = isolate;
      if (_cancel) {
        isolate.kill(priority: Isolate.immediate);
        if (!done.isCompleted) done.complete(null);
      }
      final result = await done.future;
      if (result is StateError) throw result;
      return result;
    } finally {
      _worker?.kill(priority: Isolate.immediate);
      _worker = null;
      _workDone = null;
      await subscription.cancel();
      replies.close();
    }
  }

  Future<void> clearCache() async {
    if (running.value) return;
    await repository.db.transaction((t) async {
      await t.delete('analysis_members');
      await t.delete('analysis_groups');
      await t.delete('analysis_features');
      await t.delete('smart_categories');
      await t.delete('analysis_preferred');
      await t.delete('media_analysis');
    });
    processed.value = 0;
    total.value = 0;
    skipped.value = 0;
    progress.value = 0;
    message.value = '';
  }

  void _startPhase(String key, int count) {
    phase.value = key;
    total.value = count;
    processed.value = 0;
    progress.value = count == 0 ? 1 : 0;
  }

  void _advance() {
    processed.value++;
    progress.value = total.value == 0 ? 1 : (processed.value / total.value).clamp(0, 1).toDouble();
  }

  void _begin() {
    _cancel = false;
    _scanActive = false;
    _publishPartial = false;
    publishingPartial.value = false;
    _token = DateTime.now().microsecondsSinceEpoch;
    running.value = true;
    stopping.value = false;
    skipped.value = 0;
    message.value = '';
    _startPhase('analysisThumbnail', 0);
    progress.value = 0;
  }

  Future<void> _finish() async {
    await _setAnalysisAwake(false);
    if (_cancel) message.value = 'analysisPaused';
    _scanActive = false;
    _publishPartial = false;
    publishingPartial.value = false;
    running.value = false;
    stopping.value = false;
  }

  /// 실제 권한 확인을 분리해 가상 라이브러리의 중단 흐름도 테스트한다.
  @visibleForTesting
  Future<bool> hasAnalysisAccess() async {
    final permission = await PhotoManager.getPermissionState(
      requestOption: const PermissionRequestOption(),
    );
    return permission.hasAccess;
  }

  Future<void> run({bool exact = false}) async {
    if (running.value) return;
    _begin();
    _scanActive = true;
    try {
      await _setAnalysisAwake(true);
      if (_cancel && !_publishPartial) return;
      if (!await hasAnalysisAccess()) throw StateError('permission');
      final count = Sqflite.firstIntValue(await repository.db.rawQuery(
        'SELECT COUNT(*) FROM media_assets WHERE visible=1',
      )) ?? 0;
      _startPhase('analysisThumbnail', count);
      final cached = Sqflite.firstIntValue(await repository.db.rawQuery(
        'SELECT COUNT(*) FROM media_assets m JOIN analysis_features a ON a.id=m.id AND a.modified=m.modified AND a.version=2 WHERE m.visible=1',
      )) ?? 0;
      processed.value = cached;
      progress.value = count == 0 ? 1 : (cached / count).clamp(0, 1).toDouble();
      String cursor = '';
      while (!_cancel) {
        final rows = await repository.db.rawQuery(
          'SELECT m.*,a.modified analyzed_modified,a.version analyzed_version FROM media_assets m LEFT JOIN analysis_features a ON a.id=m.id WHERE m.visible=1 AND m.id>? AND (a.id IS NULL OR a.modified!=m.modified OR a.version!=2) ORDER BY m.id LIMIT 100',
          [cursor],
        );
        if (rows.isEmpty) break;
        for (final row in rows) {
          if (_cancel) break;
          cursor = row['id'] as String;
          try {
            await analyzeOne(row);
          } catch (_) {
            if (!_cancel) skipped.value++;
          }
          if (_cancel) break;
          _advance();
          await Future<void>.delayed(const Duration(milliseconds: 8));
        }
      }
      if (exact && !_cancel) await exactDuplicates();
      _scanActive = false;
      if (_cancel && _publishPartial) {
        // 진행 중이던 썸네일/원본 작업은 종료됐다. 저장된 캐시만 그룹화한다.
        // 별도의 토큰이나 원본 파일 요청 없이 DB와 Isolate만 사용한다.
        _publishPartial = false;
        _cancel = false;
        publishingPartial.value = true;
        await _regroup(partial: true);
        if (!_cancel) message.value = 'analysisPartialDone';
      } else if (!_cancel) {
        await _regroup();
        if (!_cancel) message.value = 'analysisDone';
      }
    } catch (_) {
      if (!_cancel) message.value = 'error';
    } finally {
      await _finish();
    }
  }

  Future<void> analyzeOne(Map<String, Object?> row) async {
    final id = row['id'] as String;
    final asset = await AssetEntity.fromId(id);
    if (asset == null || asset.modifiedDateTime.millisecondsSinceEpoch != row['modified'] || _cancel) {
      if (!_cancel) skipped.value++;
      return;
    }
    final info = await channel.invokeMapMethod<String, dynamic>('analysisInfo', {
      'id': id, 'analysisToken': _token,
    });
    if (_cancel) return;
    if (info == null) {
      skipped.value++;
      return;
    }
    final values = <String, Object?>{
      'id': id,
      'modified': row['modified'],
      'version': 2,
      'bytes': info['bytes'],
      'screenshot': info['screenshot'] == true ? 1 : 0,
    };
    if (asset.type == AssetType.image) {
      final bytes = await channel.invokeMethod<Uint8List>('localThumbnail', {
        'id': id, 'size': 256, 'analysisToken': _token,
      });
      if (_cancel) return;
      if (bytes == null) {
        skipped.value++;
        values['version'] = -2;
      } else {
        final computed = await _work('thumbnail', bytes);
        if (computed == null) return;
        values.addAll((computed as Map).cast<String, Object>());
      }
    }
    if (_cancel) return;
    final fresh = await AssetEntity.fromId(id);
    if (fresh == null || fresh.modifiedDateTime.millisecondsSinceEpoch != row['modified']) {
      skipped.value++;
      return;
    }
    await repository.db.transaction((txn) async {
      final current = await txn.query('media_assets', columns: ['modified'], where: 'id=? AND visible=1', whereArgs: [id]);
      if (_cancel || current.isEmpty || current.first['modified'] != row['modified']) return;
      final existing = await txn.query('analysis_features', where: 'id=? AND modified=?', whereArgs: [id, row['modified']]);
      // 알고리즘 버전 변경 또는 썸네일 재시도 시 이미 검증한 SHA는 보존한다.
      if (existing.isNotEmpty) {
        if ((existing.first['version'] as int).abs() == 2) {
          values['sha'] = existing.first['sha'];
        }
        values['bytes'] ??= existing.first['bytes'];
      }
      await txn.insert('analysis_features', values, conflictAlgorithm: ConflictAlgorithm.replace);
      if (values['bytes'] != null) {
        await txn.update('media_assets', {'bytes': values['bytes']}, where: 'id=? AND modified=?', whereArgs: [id, row['modified']]);
      }
    });
  }

  Future<void> exactDuplicates() async {
    // 크기를 모르는 사진이 하나라도 있으면 같은 크기 후보를 누락하지 않도록
    // 알려진 크기의 사진도 검사한다. 기존 SHA는 다시 읽지 않는다.
    final rows = await repository.db.rawQuery('''
      WITH current AS (
        SELECT m.id,m.modified,a.sha,COALESCE(a.bytes,m.bytes) bytes
        FROM media_assets m JOIN analysis_features a ON a.id=m.id AND a.modified=m.modified
        WHERE m.visible=1 AND m.type=1
      )
      SELECT * FROM current WHERE sha IS NULL AND (
        bytes IS NULL OR EXISTS(SELECT 1 FROM current WHERE bytes IS NULL)
        OR bytes IN (SELECT bytes FROM current GROUP BY bytes HAVING COUNT(*)>1)
      ) ORDER BY id
    ''');
    _startPhase('analysisExact', rows.length);
    for (final row in rows) {
      if (_cancel) break;
      String? path;
      try {
        path = await channel.invokeMethod<String>('localOriginal', {
          'id': row['id'], 'analysisToken': _token,
        });
        if (_cancel) break;
        if (path == null) {
          skipped.value++;
          continue;
        }
        final size = await File(path).length();
        final digest = await _work('sha', path);
        if (_cancel || digest == null) break;
        final fresh = await AssetEntity.fromId(row['id'] as String);
        if (fresh == null || fresh.modifiedDateTime.millisecondsSinceEpoch != row['modified']) {
          skipped.value++;
          continue;
        }
        await repository.db.transaction((txn) async {
          final current = await txn.query('media_assets', columns: ['modified'], where: 'id=? AND visible=1', whereArgs: [row['id']]);
          if (_cancel || current.isEmpty || current.first['modified'] != row['modified']) return;
          await txn.rawUpdate('UPDATE analysis_features SET sha=?,bytes=? WHERE id=? AND modified=?', [digest, size, row['id'], row['modified']]);
          await txn.rawUpdate('UPDATE media_assets SET bytes=? WHERE id=? AND modified=?', [size, row['id'], row['modified']]);
        });
      } catch (_) {
        if (!_cancel) skipped.value++;
      } finally {
        if (path != null) {
          try {
            await channel.invokeMethod<void>('releaseOriginal', {'path': path});
          } catch (_) {}
        }
        if (!_cancel) _advance();
      }
    }
  }

  // 민감도 변경은 이전 중단 상태와 관계없이 새로운 분석 작업으로 처리한다.
  Future<void> regroup() async {
    if (running.value) return;
    _begin();
    try {
      await _setAnalysisAwake(true);
      if (_cancel) return;
      await _regroup();
      if (!_cancel) message.value = 'analysisDone';
    } catch (_) {
      if (!_cancel) message.value = 'error';
    } finally {
      await _finish();
    }
  }

  Future<void> _regroup({bool partial = false}) async {
    _startPhase(partial ? 'analysisPartialGrouping' : 'analysisGroup', 1);
    final rows = await repository.db.rawQuery(
      'SELECT a.*,m.width,m.height,m.created,m.protected,m.favorite,m.state FROM analysis_features a JOIN media_assets m ON a.id=m.id AND a.modified=m.modified WHERE m.visible=1 ORDER BY m.created,m.id',
    );
    final computed = await _work('groups', {
      'rows': rows.map((row) => Map<String, Object?>.from(row)).toList(),
      'distance': distance.value.clamp(0, 7).toInt(),
    });
    if (_cancel || computed == null) return;
    final groups = (computed as List).cast<Map<String, Object?>>();
    await repository.db.transaction((txn) async {
      if (_cancel) return;
      await txn.delete('analysis_members');
      await txn.delete('analysis_groups');
      final batch = txn.batch();
      // 새 그룹에는 실행별 ID를 배정해 이전 화면이 다른 그룹을 가리키지 않는다.
      var id = DateTime.now().millisecondsSinceEpoch * 100000;
      for (final group in groups) {
        id++;
        batch.insert('analysis_groups', {'id': id, 'kind': group['kind'], 'recommended': group['recommended']});
        for (final member in group['ids'] as List) {
          batch.insert('analysis_members', {'group_id': id, 'asset_id': member});
        }
      }
      await batch.commit(noResult: true);
      // DB 쓰기 중 중단되면 이전 그룹을 그대로 보존한다.
      if (_cancel) throw StateError('cancelled');
    });
    _advance();
  }

  @override
  void onClose() {
    cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.onClose();
  }
}
