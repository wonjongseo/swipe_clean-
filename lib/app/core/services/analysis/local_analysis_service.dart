import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:sqflite/sqflite.dart';
import '../../../data/repositories/cleanup_repository.dart';
import 'image_algorithms.dart';

class LocalAnalysisService extends GetxController with WidgetsBindingObserver {
  LocalAnalysisService(this.repository);
  final CleanupRepository repository;
  final running = false.obs,
      progress = 0.0.obs,
      processed = 0.obs,
      skipped = 0.obs;
  final message = ''.obs;
  final distance = 4.obs;
  final blurThreshold = 80.0.obs;
  bool _cancel = false;
  static const channel = MethodChannel('swipe_clean/device');
  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    unawaited(loadSettings());
  }

  Future<void> loadSettings() async {
    distance.value =
        int.tryParse(await repository.setting('similarDistance') ?? '') ?? 4;
    blurThreshold.value =
        double.tryParse(await repository.setting('blurThreshold') ?? '') ?? 80;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      cancel();
    }
  }

  void cancel() {
    _cancel = true;
  }

  Future<void> clearCache() async {
    if (running.value) return;
    await repository.db.transaction((t) async {
      await t.delete('analysis_features');
      await t.delete('analysis_groups');
      await t.delete('analysis_members');
    });
    processed.value = 0;
    progress.value = 0;
  }

  Future<void> run({bool exact = false}) async {
    if (running.value) return;
    running.value = true;
    _cancel = false;
    processed.value = 0;
    skipped.value = 0;
    message.value = '';
    try {
      final total =
          Sqflite.firstIntValue(
            await repository.db.rawQuery(
              'SELECT COUNT(*) FROM media_assets WHERE visible=1',
            ),
          ) ??
          0;
      String cursor = '';
      while (!_cancel) {
        final rows = await repository.db.rawQuery(
          'SELECT m.*,a.modified analyzed_modified,a.version analyzed_version FROM media_assets m LEFT JOIN analysis_features a ON a.id=m.id WHERE m.visible=1 AND m.id>? ORDER BY m.id LIMIT 100',
          [cursor],
        );
        if (rows.isEmpty) break;
        for (final row in rows) {
          if (_cancel) break;
          cursor = row['id'] as String;
          if (row['modified'] != row['analyzed_modified'] ||
              row['analyzed_version'] != 1) {
            try {
              await analyzeOne(row);
            } catch (_) {
              skipped.value++;
            }
          }
          processed.value++;
          progress.value = total == 0 ? 1 : processed.value / total;
          if (row['modified'] != row['analyzed_modified'] ||
              row['analyzed_version'] != 1) {
            await Future<void>.delayed(const Duration(milliseconds: 8));
          } else if (processed.value % 100 == 0) {
            await Future<void>.delayed(Duration.zero);
          }
        }
      }
      if (exact && !_cancel) await exactDuplicates();
      if (!_cancel) await regroup();
      message.value = _cancel ? 'analysisPaused' : 'analysisDone';
    } catch (_) {
      message.value = 'error';
    } finally {
      running.value = false;
    }
  }

  Future<void> analyzeOne(Map<String, Object?> row) async {
    final id = row['id'] as String;
    final asset = await AssetEntity.fromId(id);
    if (asset == null) {
      skipped.value++;
      return;
    }
    final info =
        await channel.invokeMapMethod<String, dynamic>('analysisInfo', {
          'id': id,
        }) ??
        {};
    final values = <String, Object?>{
      'id': id,
      'modified': row['modified'],
      'version': 1,
      'bytes': info['bytes'],
      'screenshot': info['screenshot'] == true ? 1 : 0,
    };
    if (asset.type == AssetType.image) {
      // 원본 다운로드 없이 로컬 썸네일만 사용한다.
      final bytes = await channel.invokeMethod<Uint8List>('localThumbnail', {
        'id': id,
      });
      if (bytes == null) {
        skipped.value++;
        values['version'] = 0;
      } else {
        values.addAll(await compute(analyzeThumbnail, bytes));
      }
    }
    if (_cancel) return;
    await repository.db.transaction((txn) async {
      final current = await txn.query(
        'media_assets',
        columns: ['modified'],
        where: 'id=? AND visible=1',
        whereArgs: [id],
      );
      if (current.isEmpty || current.first['modified'] != row['modified']) {
        return;
      }
      await txn.insert(
        'analysis_features',
        values,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      if (values['bytes'] != null) {
        await txn.update(
          'media_assets',
          {'bytes': values['bytes']},
          where: 'id=?',
          whereArgs: [id],
        );
      }
    });
  }

  Future<void> exactDuplicates() async {
    // 같은 파일 크기인 로컬 사진만 SHA-256 후보로 사용한다. iOS는 공개 API로 크기를 미리 알 수 없는 경우 원본 검사를 생략하지 않는다.
    final rows = await repository.db.rawQuery(
      "SELECT m.* FROM media_assets m JOIN analysis_features a ON a.id=m.id AND a.modified=m.modified WHERE m.visible=1 AND m.type=1 AND a.sha IS NULL AND (a.bytes IS NULL OR a.bytes IN (SELECT bytes FROM analysis_features WHERE bytes IS NOT NULL GROUP BY bytes HAVING COUNT(*)>1)) ORDER BY m.id",
    );
    for (final row in rows) {
      if (_cancel) break;
      String? path;
      try {
        path = await channel.invokeMethod<String>('localOriginal', {
          'id': row['id'],
        });
        if (path == null) {
          skipped.value++;
          continue;
        }
        final size = await File(path).length();
        final digest = await compute(hashFile, path);
        if (_cancel) break;
        await repository.db.rawUpdate(
          'UPDATE analysis_features SET sha=?,bytes=? WHERE id=? AND modified=?',
          [digest, size, row['id'], row['modified']],
        );
        await repository.db.rawUpdate(
          'UPDATE media_assets SET bytes=? WHERE id=? AND modified=?',
          [size, row['id'], row['modified']],
        );
      } catch (_) {
        skipped.value++;
      } finally {
        // 네이티브가 만든 임시 사본만 정리한다. 원본 파일은 삭제하지 않는다.
        if (path != null) {
          await channel.invokeMethod<void>('releaseOriginal', {'path': path});
        }
      }
    }
  }

  Future<void> regroup() async {
    final rows = await repository.db.rawQuery(
      'SELECT a.*,m.width,m.height,m.created FROM analysis_features a JOIN media_assets m ON a.id=m.id AND a.modified=m.modified WHERE m.visible=1 ORDER BY m.created,m.id',
    );
    final groups = await compute(buildGroups, {
      'rows': rows,
      'distance': distance.value.clamp(0, 7),
    });
    if (_cancel) return;
    await repository.db.transaction((txn) async {
      await txn.delete('analysis_members');
      await txn.delete('analysis_groups');
      final batch = txn.batch();
      var id = 0;
      for (final group in groups) {
        id++;
        batch.insert('analysis_groups', {
          'id': id,
          'kind': group['kind'],
          'recommended': group['recommended'],
        });
        for (final member in group['ids'] as List) {
          batch.insert('analysis_members', {
            'group_id': id,
            'asset_id': member,
          });
        }
      }
      await batch.commit(noResult: true);
    });
  }

  @override
  void onClose() {
    cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.onClose();
  }
}
