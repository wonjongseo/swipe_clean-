#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""SwipeClean 분석 중단 후 현재까지의 결과 공개 패치.

Phase 5 적용 버전 대상. 기존 스와이프, 사진 분류, 실제 삭제를 변경하지 않는다.
실행: python3 swipe_clean_partial_analysis_patch.py --check
      python3 swipe_clean_partial_analysis_patch.py
      python3 swipe_clean_partial_analysis_patch.py --verify
      python3 swipe_clean_partial_analysis_patch.py --project /path/to/swipe_clean-
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import sys
import tempfile

# 생성 시 검토한 원본/변경본. 알려지지 않은 소스 변경은 덮어쓰지 않는다.
FILES = {'lib/app/core/services/analysis/local_analysis_service.dart': {'before': ['ed5ceaba8b13720feb1135c0bc4a3db3761bd6f62cd3cc452b6b4c3f123b73e8'],
                                                                'source': "import 'dart:async';\n"
                                                                          "import 'dart:io';\n"
                                                                          "import 'dart:isolate';\n"
                                                                          "import 'package:flutter/foundation.dart' "
                                                                          'show visibleForTesting;\n'
                                                                          "import 'package:flutter/material.dart';\n"
                                                                          "import 'package:flutter/services.dart';\n"
                                                                          "import 'package:get/get.dart';\n"
                                                                          'import '
                                                                          "'package:photo_manager/photo_manager.dart';\n"
                                                                          "import 'package:sqflite/sqflite.dart';\n"
                                                                          'import '
                                                                          "'../../../data/repositories/cleanup_repository.dart';\n"
                                                                          "import 'image_algorithms.dart';\n"
                                                                          '\n'
                                                                          '/// CPU 분석을 별도의 종료 가능한 Isolate에서 수행한다.\n'
                                                                          'Future<void> _analysisWorker(List<Object?> '
                                                                          'input) async {\n'
                                                                          '  final port = input[0] as SendPort;\n'
                                                                          '  try {\n'
                                                                          '    final Object result;\n'
                                                                          '    switch (input[1]) {\n'
                                                                          "      case 'thumbnail':\n"
                                                                          '        result = analyzeThumbnail(input[2] '
                                                                          'as Uint8List);\n'
                                                                          "      case 'sha':\n"
                                                                          '        result = await hashFile(input[2] as '
                                                                          'String);\n'
                                                                          "      case 'groups':\n"
                                                                          '        result = buildGroups(input[2] as '
                                                                          'Map<String, Object?>);\n'
                                                                          '      default:\n'
                                                                          "        throw ArgumentError('unknown "
                                                                          "analysis');\n"
                                                                          '    }\n'
                                                                          '    port.send([true, result]);\n'
                                                                          '  } catch (error) {\n'
                                                                          '    port.send([false, error.toString()]);\n'
                                                                          '  }\n'
                                                                          '}\n'
                                                                          '\n'
                                                                          'class LocalAnalysisService extends '
                                                                          'GetxController with WidgetsBindingObserver '
                                                                          '{\n'
                                                                          '  LocalAnalysisService(this.repository);\n'
                                                                          '  final CleanupRepository repository;\n'
                                                                          '  final running = false.obs, stopping = '
                                                                          'false.obs;\n'
                                                                          '  final publishingPartial = false.obs;\n'
                                                                          '  bool _scanActive = false;\n'
                                                                          '  bool _publishPartial = false;\n'
                                                                          '  final progress = 0.0.obs, processed = '
                                                                          '0.obs, skipped = 0.obs, total = 0.obs;\n'
                                                                          "  final phase = 'analysisThumbnail'.obs, "
                                                                          "message = ''.obs;\n"
                                                                          '  final distance = 4.obs;\n'
                                                                          '  final blurThreshold = 80.0.obs;\n'
                                                                          '  bool _cancel = false;\n'
                                                                          '  Isolate? _worker;\n'
                                                                          '  Completer<Object?>? _workDone;\n'
                                                                          '  int _token = 0;\n'
                                                                          '  static const channel = '
                                                                          "MethodChannel('swipe_clean/device');\n"
                                                                          '\n'
                                                                          '  @override\n'
                                                                          '  void onInit() {\n'
                                                                          '    super.onInit();\n'
                                                                          '    '
                                                                          'WidgetsBinding.instance.addObserver(this);\n'
                                                                          '    unawaited(loadSettings());\n'
                                                                          '  }\n'
                                                                          '\n'
                                                                          '  Future<void> loadSettings() async {\n'
                                                                          '    distance.value = (int.tryParse(await '
                                                                          "repository.setting('similarDistance') ?? "
                                                                          "'') ?? 4).clamp(0, 7).toInt();\n"
                                                                          '    blurThreshold.value = '
                                                                          '(double.tryParse(await '
                                                                          "repository.setting('blurThreshold') ?? '') "
                                                                          '?? 80).clamp(10, 250).toDouble();\n'
                                                                          '  }\n'
                                                                          '\n'
                                                                          '  @override\n'
                                                                          '  void '
                                                                          'didChangeAppLifecycleState(AppLifecycleState '
                                                                          'state) {\n'
                                                                          '    if (state == AppLifecycleState.paused '
                                                                          '|| state == AppLifecycleState.detached) {\n'
                                                                          '      cancel();\n'
                                                                          '    }\n'
                                                                          '  }\n'
                                                                          '\n'
                                                                          '  /// 사용자 요청은 스캔만 중단하고, 저장된 결과로 그룹을 생성한다.\n'
                                                                          '  void stopAndPublish() {\n'
                                                                          '    if (!running.value || stopping.value) '
                                                                          'return;\n'
                                                                          '    _cancelWork(publishPartial: '
                                                                          '_scanActive);\n'
                                                                          '  }\n'
                                                                          '\n'
                                                                          '  // 백그라운드/종료 시에는 결과 생성도 즉시 중단한다.\n'
                                                                          '  void cancel() => '
                                                                          '_cancelWork(publishPartial: false);\n'
                                                                          '\n'
                                                                          '  void _cancelWork({required bool '
                                                                          'publishPartial}) {\n'
                                                                          '    if (!running.value) return;\n'
                                                                          '    _publishPartial = publishPartial && '
                                                                          '_scanActive;\n'
                                                                          '    _cancel = true;\n'
                                                                          '    stopping.value = true;\n'
                                                                          '    _worker?.kill(priority: '
                                                                          'Isolate.immediate);\n'
                                                                          '    final active = _workDone;\n'
                                                                          '    if (active != null && '
                                                                          '!active.isCompleted) '
                                                                          'active.complete(null);\n'
                                                                          '    unawaited(_cancelNative(_token));\n'
                                                                          '  }\n'
                                                                          '\n'
                                                                          '  Future<void> _cancelNative(int token) '
                                                                          'async {\n'
                                                                          '    try {\n'
                                                                          '      await '
                                                                          "channel.invokeMethod<void>('cancelAnalysis', "
                                                                          "{'token': token});\n"
                                                                          '    } catch (_) {\n'
                                                                          '      // 이미 끝난 요청 또는 종료 중인 엔진은 무시한다.\n'
                                                                          '    }\n'
                                                                          '  }\n'
                                                                          '\n'
                                                                          '  Future<Object?> _work(String kind, Object '
                                                                          'payload) async {\n'
                                                                          '    if (_cancel) return null;\n'
                                                                          '    final done = Completer<Object?>();\n'
                                                                          '    _workDone = done;\n'
                                                                          '    final replies = ReceivePort();\n'
                                                                          '    final subscription = '
                                                                          'replies.listen((message) {\n'
                                                                          '      if (done.isCompleted) return;\n'
                                                                          '      if (message is List && message.length '
                                                                          '== 2 && message[0] == true) {\n'
                                                                          '        done.complete(message[1]);\n'
                                                                          '      } else {\n'
                                                                          "        done.complete(StateError('analysis "
                                                                          "worker failed'));\n"
                                                                          '      }\n'
                                                                          '    });\n'
                                                                          '    try {\n'
                                                                          '      final isolate = await Isolate.spawn(\n'
                                                                          '        _analysisWorker, '
                                                                          '<Object?>[replies.sendPort, kind, '
                                                                          'payload],\n'
                                                                          '        onError: replies.sendPort, onExit: '
                                                                          'replies.sendPort,\n'
                                                                          '      );\n'
                                                                          '      _worker = isolate;\n'
                                                                          '      if (_cancel) {\n'
                                                                          '        isolate.kill(priority: '
                                                                          'Isolate.immediate);\n'
                                                                          '        if (!done.isCompleted) '
                                                                          'done.complete(null);\n'
                                                                          '      }\n'
                                                                          '      final result = await done.future;\n'
                                                                          '      if (result is StateError) throw '
                                                                          'result;\n'
                                                                          '      return result;\n'
                                                                          '    } finally {\n'
                                                                          '      _worker?.kill(priority: '
                                                                          'Isolate.immediate);\n'
                                                                          '      _worker = null;\n'
                                                                          '      _workDone = null;\n'
                                                                          '      await subscription.cancel();\n'
                                                                          '      replies.close();\n'
                                                                          '    }\n'
                                                                          '  }\n'
                                                                          '\n'
                                                                          '  Future<void> clearCache() async {\n'
                                                                          '    if (running.value) return;\n'
                                                                          '    await repository.db.transaction((t) '
                                                                          'async {\n'
                                                                          "      await t.delete('analysis_members');\n"
                                                                          "      await t.delete('analysis_groups');\n"
                                                                          "      await t.delete('analysis_features');\n"
                                                                          "      await t.delete('media_analysis');\n"
                                                                          '    });\n'
                                                                          '    processed.value = 0;\n'
                                                                          '    total.value = 0;\n'
                                                                          '    skipped.value = 0;\n'
                                                                          '    progress.value = 0;\n'
                                                                          "    message.value = '';\n"
                                                                          '  }\n'
                                                                          '\n'
                                                                          '  void _startPhase(String key, int count) '
                                                                          '{\n'
                                                                          '    phase.value = key;\n'
                                                                          '    total.value = count;\n'
                                                                          '    processed.value = 0;\n'
                                                                          '    progress.value = count == 0 ? 1 : 0;\n'
                                                                          '  }\n'
                                                                          '\n'
                                                                          '  void _advance() {\n'
                                                                          '    processed.value++;\n'
                                                                          '    progress.value = total.value == 0 ? 1 : '
                                                                          '(processed.value / total.value).clamp(0, '
                                                                          '1).toDouble();\n'
                                                                          '  }\n'
                                                                          '\n'
                                                                          '  void _begin() {\n'
                                                                          '    _cancel = false;\n'
                                                                          '    _scanActive = false;\n'
                                                                          '    _publishPartial = false;\n'
                                                                          '    publishingPartial.value = false;\n'
                                                                          '    _token = '
                                                                          'DateTime.now().microsecondsSinceEpoch;\n'
                                                                          '    running.value = true;\n'
                                                                          '    stopping.value = false;\n'
                                                                          '    skipped.value = 0;\n'
                                                                          "    message.value = '';\n"
                                                                          "    _startPhase('analysisThumbnail', 0);\n"
                                                                          '    progress.value = 0;\n'
                                                                          '  }\n'
                                                                          '\n'
                                                                          '  void _finish() {\n'
                                                                          '    if (_cancel) message.value = '
                                                                          "'analysisPaused';\n"
                                                                          '    _scanActive = false;\n'
                                                                          '    _publishPartial = false;\n'
                                                                          '    publishingPartial.value = false;\n'
                                                                          '    running.value = false;\n'
                                                                          '    stopping.value = false;\n'
                                                                          '  }\n'
                                                                          '\n'
                                                                          '  /// 실제 권한 확인을 분리해 가상 라이브러리의 중단 흐름도 '
                                                                          '테스트한다.\n'
                                                                          '  @visibleForTesting\n'
                                                                          '  Future<bool> hasAnalysisAccess() async {\n'
                                                                          '    final permission = await '
                                                                          'PhotoManager.getPermissionState(\n'
                                                                          '      requestOption: const '
                                                                          'PermissionRequestOption(),\n'
                                                                          '    );\n'
                                                                          '    return permission.hasAccess;\n'
                                                                          '  }\n'
                                                                          '\n'
                                                                          '  Future<void> run({bool exact = false}) '
                                                                          'async {\n'
                                                                          '    if (running.value) return;\n'
                                                                          '    _begin();\n'
                                                                          '    _scanActive = true;\n'
                                                                          '    try {\n'
                                                                          '      if (!await hasAnalysisAccess()) throw '
                                                                          "StateError('permission');\n"
                                                                          '      final count = '
                                                                          'Sqflite.firstIntValue(await '
                                                                          'repository.db.rawQuery(\n'
                                                                          "        'SELECT COUNT(*) FROM media_assets "
                                                                          "WHERE visible=1',\n"
                                                                          '      )) ?? 0;\n'
                                                                          "      _startPhase('analysisThumbnail', "
                                                                          'count);\n'
                                                                          "      String cursor = '';\n"
                                                                          '      while (!_cancel) {\n'
                                                                          '        final rows = await '
                                                                          'repository.db.rawQuery(\n'
                                                                          "          'SELECT m.*,a.modified "
                                                                          'analyzed_modified,a.version '
                                                                          'analyzed_version FROM media_assets m LEFT '
                                                                          'JOIN analysis_features a ON a.id=m.id WHERE '
                                                                          'm.visible=1 AND m.id>? ORDER BY m.id LIMIT '
                                                                          "100',\n"
                                                                          '          [cursor],\n'
                                                                          '        );\n'
                                                                          '        if (rows.isEmpty) break;\n'
                                                                          '        for (final row in rows) {\n'
                                                                          '          if (_cancel) break;\n'
                                                                          "          cursor = row['id'] as String;\n"
                                                                          "          final changed = row['modified'] "
                                                                          "!= row['analyzed_modified'] || "
                                                                          "row['analyzed_version'] != 2;\n"
                                                                          '          if (changed) {\n'
                                                                          '            try {\n'
                                                                          '              await analyzeOne(row);\n'
                                                                          '            } catch (_) {\n'
                                                                          '              if (!_cancel) '
                                                                          'skipped.value++;\n'
                                                                          '            }\n'
                                                                          '          }\n'
                                                                          '          if (_cancel) break;\n'
                                                                          '          _advance();\n'
                                                                          '          if (changed) {\n'
                                                                          '            await '
                                                                          'Future<void>.delayed(const '
                                                                          'Duration(milliseconds: 8));\n'
                                                                          '          } else if (processed.value % 100 '
                                                                          '== 0) {\n'
                                                                          '            await '
                                                                          'Future<void>.delayed(Duration.zero);\n'
                                                                          '          }\n'
                                                                          '        }\n'
                                                                          '      }\n'
                                                                          '      if (exact && !_cancel) await '
                                                                          'exactDuplicates();\n'
                                                                          '      _scanActive = false;\n'
                                                                          '      if (_cancel && _publishPartial) {\n'
                                                                          '        // 진행 중이던 썸네일/원본 작업은 종료됐다. 저장된 캐시만 '
                                                                          '그룹화한다.\n'
                                                                          '        // 별도의 토큰이나 원본 파일 요청 없이 DB와 '
                                                                          'Isolate만 사용한다.\n'
                                                                          '        _publishPartial = false;\n'
                                                                          '        _cancel = false;\n'
                                                                          '        publishingPartial.value = true;\n'
                                                                          '        await _regroup(partial: true);\n'
                                                                          '        if (!_cancel) message.value = '
                                                                          "'analysisPartialDone';\n"
                                                                          '      } else if (!_cancel) {\n'
                                                                          '        await _regroup();\n'
                                                                          '        if (!_cancel) message.value = '
                                                                          "'analysisDone';\n"
                                                                          '      }\n'
                                                                          '    } catch (_) {\n'
                                                                          '      if (!_cancel) message.value = '
                                                                          "'error';\n"
                                                                          '    } finally {\n'
                                                                          '      _finish();\n'
                                                                          '    }\n'
                                                                          '  }\n'
                                                                          '\n'
                                                                          '  Future<void> analyzeOne(Map<String, '
                                                                          'Object?> row) async {\n'
                                                                          "    final id = row['id'] as String;\n"
                                                                          '    final asset = await '
                                                                          'AssetEntity.fromId(id);\n'
                                                                          '    if (asset == null || '
                                                                          'asset.modifiedDateTime.millisecondsSinceEpoch '
                                                                          "!= row['modified'] || _cancel) {\n"
                                                                          '      if (!_cancel) skipped.value++;\n'
                                                                          '      return;\n'
                                                                          '    }\n'
                                                                          '    final info = await '
                                                                          'channel.invokeMapMethod<String, '
                                                                          "dynamic>('analysisInfo', {\n"
                                                                          "      'id': id, 'analysisToken': _token,\n"
                                                                          '    });\n'
                                                                          '    if (_cancel) return;\n'
                                                                          '    if (info == null) {\n'
                                                                          '      skipped.value++;\n'
                                                                          '      return;\n'
                                                                          '    }\n'
                                                                          '    final values = <String, Object?>{\n'
                                                                          "      'id': id,\n"
                                                                          "      'modified': row['modified'],\n"
                                                                          "      'version': 2,\n"
                                                                          "      'bytes': info['bytes'],\n"
                                                                          "      'screenshot': info['screenshot'] == "
                                                                          'true ? 1 : 0,\n'
                                                                          '    };\n'
                                                                          '    if (asset.type == AssetType.image) {\n'
                                                                          '      final bytes = await '
                                                                          "channel.invokeMethod<Uint8List>('localThumbnail', "
                                                                          '{\n'
                                                                          "        'id': id, 'size': 256, "
                                                                          "'analysisToken': _token,\n"
                                                                          '      });\n'
                                                                          '      if (_cancel) return;\n'
                                                                          '      if (bytes == null) {\n'
                                                                          '        skipped.value++;\n'
                                                                          "        values['version'] = -2;\n"
                                                                          '      } else {\n'
                                                                          '        final computed = await '
                                                                          "_work('thumbnail', bytes);\n"
                                                                          '        if (computed == null) return;\n'
                                                                          '        values.addAll((computed as '
                                                                          'Map).cast<String, Object>());\n'
                                                                          '      }\n'
                                                                          '    }\n'
                                                                          '    if (_cancel) return;\n'
                                                                          '    final fresh = await '
                                                                          'AssetEntity.fromId(id);\n'
                                                                          '    if (fresh == null || '
                                                                          'fresh.modifiedDateTime.millisecondsSinceEpoch '
                                                                          "!= row['modified']) {\n"
                                                                          '      skipped.value++;\n'
                                                                          '      return;\n'
                                                                          '    }\n'
                                                                          '    await repository.db.transaction((txn) '
                                                                          'async {\n'
                                                                          '      final current = await '
                                                                          "txn.query('media_assets', columns: "
                                                                          "['modified'], where: 'id=? AND visible=1', "
                                                                          'whereArgs: [id]);\n'
                                                                          '      if (_cancel || current.isEmpty || '
                                                                          "current.first['modified'] != "
                                                                          "row['modified']) return;\n"
                                                                          '      final existing = await '
                                                                          "txn.query('analysis_features', where: 'id=? "
                                                                          "AND modified=?', whereArgs: [id, "
                                                                          "row['modified']]);\n"
                                                                          '      // 알고리즘 버전 변경 또는 썸네일 재시도 시 이미 검증한 '
                                                                          'SHA는 보존한다.\n'
                                                                          '      if (existing.isNotEmpty) {\n'
                                                                          "        if ((existing.first['version'] as "
                                                                          'int).abs() == 2) {\n'
                                                                          "          values['sha'] = "
                                                                          "existing.first['sha'];\n"
                                                                          '        }\n'
                                                                          "        values['bytes'] ??= "
                                                                          "existing.first['bytes'];\n"
                                                                          '      }\n'
                                                                          "      await txn.insert('analysis_features', "
                                                                          'values, conflictAlgorithm: '
                                                                          'ConflictAlgorithm.replace);\n'
                                                                          "      if (values['bytes'] != null) {\n"
                                                                          "        await txn.update('media_assets', "
                                                                          "{'bytes': values['bytes']}, where: 'id=? "
                                                                          "AND modified=?', whereArgs: [id, "
                                                                          "row['modified']]);\n"
                                                                          '      }\n'
                                                                          '    });\n'
                                                                          '  }\n'
                                                                          '\n'
                                                                          '  Future<void> exactDuplicates() async {\n'
                                                                          '    // 크기를 모르는 사진이 하나라도 있으면 같은 크기 후보를 누락하지 '
                                                                          '않도록\n'
                                                                          '    // 알려진 크기의 사진도 검사한다. 기존 SHA는 다시 읽지 '
                                                                          '않는다.\n'
                                                                          '    final rows = await '
                                                                          "repository.db.rawQuery('''\n"
                                                                          '      WITH current AS (\n'
                                                                          '        SELECT '
                                                                          'm.id,m.modified,a.sha,COALESCE(a.bytes,m.bytes) '
                                                                          'bytes\n'
                                                                          '        FROM media_assets m JOIN '
                                                                          'analysis_features a ON a.id=m.id AND '
                                                                          'a.modified=m.modified\n'
                                                                          '        WHERE m.visible=1 AND m.type=1\n'
                                                                          '      )\n'
                                                                          '      SELECT * FROM current WHERE sha IS '
                                                                          'NULL AND (\n'
                                                                          '        bytes IS NULL OR EXISTS(SELECT 1 '
                                                                          'FROM current WHERE bytes IS NULL)\n'
                                                                          '        OR bytes IN (SELECT bytes FROM '
                                                                          'current GROUP BY bytes HAVING COUNT(*)>1)\n'
                                                                          '      ) ORDER BY id\n'
                                                                          "    ''');\n"
                                                                          "    _startPhase('analysisExact', "
                                                                          'rows.length);\n'
                                                                          '    for (final row in rows) {\n'
                                                                          '      if (_cancel) break;\n'
                                                                          '      String? path;\n'
                                                                          '      try {\n'
                                                                          '        path = await '
                                                                          "channel.invokeMethod<String>('localOriginal', "
                                                                          '{\n'
                                                                          "          'id': row['id'], 'analysisToken': "
                                                                          '_token,\n'
                                                                          '        });\n'
                                                                          '        if (_cancel) break;\n'
                                                                          '        if (path == null) {\n'
                                                                          '          skipped.value++;\n'
                                                                          '          continue;\n'
                                                                          '        }\n'
                                                                          '        final size = await '
                                                                          'File(path).length();\n'
                                                                          "        final digest = await _work('sha', "
                                                                          'path);\n'
                                                                          '        if (_cancel || digest == null) '
                                                                          'break;\n'
                                                                          '        final fresh = await '
                                                                          "AssetEntity.fromId(row['id'] as String);\n"
                                                                          '        if (fresh == null || '
                                                                          'fresh.modifiedDateTime.millisecondsSinceEpoch '
                                                                          "!= row['modified']) {\n"
                                                                          '          skipped.value++;\n'
                                                                          '          continue;\n'
                                                                          '        }\n'
                                                                          '        await '
                                                                          'repository.db.transaction((txn) async {\n'
                                                                          '          final current = await '
                                                                          "txn.query('media_assets', columns: "
                                                                          "['modified'], where: 'id=? AND visible=1', "
                                                                          "whereArgs: [row['id']]);\n"
                                                                          '          if (_cancel || current.isEmpty || '
                                                                          "current.first['modified'] != "
                                                                          "row['modified']) return;\n"
                                                                          "          await txn.rawUpdate('UPDATE "
                                                                          'analysis_features SET sha=?,bytes=? WHERE '
                                                                          "id=? AND modified=?', [digest, size, "
                                                                          "row['id'], row['modified']]);\n"
                                                                          "          await txn.rawUpdate('UPDATE "
                                                                          'media_assets SET bytes=? WHERE id=? AND '
                                                                          "modified=?', [size, row['id'], "
                                                                          "row['modified']]);\n"
                                                                          '        });\n'
                                                                          '      } catch (_) {\n'
                                                                          '        if (!_cancel) skipped.value++;\n'
                                                                          '      } finally {\n'
                                                                          '        if (path != null) {\n'
                                                                          '          try {\n'
                                                                          '            await '
                                                                          "channel.invokeMethod<void>('releaseOriginal', "
                                                                          "{'path': path});\n"
                                                                          '          } catch (_) {}\n'
                                                                          '        }\n'
                                                                          '        if (!_cancel) _advance();\n'
                                                                          '      }\n'
                                                                          '    }\n'
                                                                          '  }\n'
                                                                          '\n'
                                                                          '  // 민감도 변경은 이전 중단 상태와 관계없이 새로운 분석 작업으로 '
                                                                          '처리한다.\n'
                                                                          '  Future<void> regroup() async {\n'
                                                                          '    if (running.value) return;\n'
                                                                          '    _begin();\n'
                                                                          '    try {\n'
                                                                          '      await _regroup();\n'
                                                                          '      if (!_cancel) message.value = '
                                                                          "'analysisDone';\n"
                                                                          '    } catch (_) {\n'
                                                                          '      if (!_cancel) message.value = '
                                                                          "'error';\n"
                                                                          '    } finally {\n'
                                                                          '      _finish();\n'
                                                                          '    }\n'
                                                                          '  }\n'
                                                                          '\n'
                                                                          '  Future<void> _regroup({bool partial = '
                                                                          'false}) async {\n'
                                                                          '    _startPhase(partial ? '
                                                                          "'analysisPartialGrouping' : "
                                                                          "'analysisGroup', 1);\n"
                                                                          '    final rows = await '
                                                                          'repository.db.rawQuery(\n'
                                                                          "      'SELECT "
                                                                          'a.*,m.width,m.height,m.created FROM '
                                                                          'analysis_features a JOIN media_assets m ON '
                                                                          'a.id=m.id AND a.modified=m.modified WHERE '
                                                                          "m.visible=1 ORDER BY m.created,m.id',\n"
                                                                          '    );\n'
                                                                          "    final computed = await _work('groups', "
                                                                          '{\n'
                                                                          "      'rows': rows.map((row) => Map<String, "
                                                                          'Object?>.from(row)).toList(),\n'
                                                                          "      'distance': distance.value.clamp(0, "
                                                                          '7).toInt(),\n'
                                                                          '    });\n'
                                                                          '    if (_cancel || computed == null) '
                                                                          'return;\n'
                                                                          '    final groups = (computed as '
                                                                          'List).cast<Map<String, Object?>>();\n'
                                                                          '    await repository.db.transaction((txn) '
                                                                          'async {\n'
                                                                          '      if (_cancel) return;\n'
                                                                          '      await '
                                                                          "txn.delete('analysis_members');\n"
                                                                          "      await txn.delete('analysis_groups');\n"
                                                                          '      final batch = txn.batch();\n'
                                                                          '      // 새 그룹에는 실행별 ID를 배정해 이전 화면이 다른 그룹을 '
                                                                          '가리키지 않는다.\n'
                                                                          '      var id = '
                                                                          'DateTime.now().millisecondsSinceEpoch * '
                                                                          '100000;\n'
                                                                          '      for (final group in groups) {\n'
                                                                          '        id++;\n'
                                                                          "        batch.insert('analysis_groups', "
                                                                          "{'id': id, 'kind': group['kind'], "
                                                                          "'recommended': group['recommended']});\n"
                                                                          "        for (final member in group['ids'] "
                                                                          'as List) {\n'
                                                                          "          batch.insert('analysis_members', "
                                                                          "{'group_id': id, 'asset_id': member});\n"
                                                                          '        }\n'
                                                                          '      }\n'
                                                                          '      await batch.commit(noResult: true);\n'
                                                                          '      // DB 쓰기 중 중단되면 이전 그룹을 그대로 보존한다.\n'
                                                                          '      if (_cancel) throw '
                                                                          "StateError('cancelled');\n"
                                                                          '    });\n'
                                                                          '    _advance();\n'
                                                                          '  }\n'
                                                                          '\n'
                                                                          '  @override\n'
                                                                          '  void onClose() {\n'
                                                                          '    cancel();\n'
                                                                          '    '
                                                                          'WidgetsBinding.instance.removeObserver(this);\n'
                                                                          '    super.onClose();\n'
                                                                          '  }\n'
                                                                          '}\n'},
 'lib/app/core/services/analysis/analysis_queries.dart': {'before': ['ebe6d518dfea27e1dab31fa27018824400afd23a13c3b914db655e3a27284d1f'],
                                                          'source': "import 'package:sqflite/sqflite.dart';\n"
                                                                    '\n'
                                                                    '/// 그룹 목록과 상세가 동일한 현재 사진/수정 버전만 참조하도록 한다.\n'
                                                                    'class AnalysisQueries {\n'
                                                                    '  AnalysisQueries(this.db);\n'
                                                                    '  final Database db;\n'
                                                                    '\n'
                                                                    "  static const _valid = '''\n"
                                                                    '    SELECT gm.group_id, m.id, f.sharpness, '
                                                                    'm.width, m.height, f.exposure\n'
                                                                    '    FROM analysis_members gm\n'
                                                                    '    JOIN media_assets m ON m.id=gm.asset_id\n'
                                                                    '    JOIN analysis_features f ON f.id=m.id AND '
                                                                    'f.modified=m.modified\n'
                                                                    "    WHERE m.visible=1 AND m.state!='deleted'\n"
                                                                    "  ''';\n"
                                                                    "  static const _recommended = '''\n"
                                                                    '    COALESCE(\n'
                                                                    '      (SELECT v.id FROM valid v WHERE '
                                                                    'v.group_id=g.id AND v.id=g.recommended),\n'
                                                                    '      (SELECT v.id FROM valid v WHERE '
                                                                    'v.group_id=g.id\n'
                                                                    '       ORDER BY '
                                                                    'COALESCE(v.sharpness,0)+v.width*v.height/1000000.0\n'
                                                                    '          - ABS(COALESCE(v.exposure,128)-128) '
                                                                    'DESC, v.id LIMIT 1)\n'
                                                                    '    )\n'
                                                                    "  ''';\n"
                                                                    '\n'
                                                                    '  /// 완료된 캐시와 실제 유효한 결과만 표시한다. 그룹 숫자는 사진 수가 아니다.\n'
                                                                    '  Future<Map<String, Object?>> summary({double '
                                                                    'blurThreshold = 80}) async {\n'
                                                                    "    final rows = await db.rawQuery('''\n"
                                                                    '      WITH valid AS ($_valid),\n'
                                                                    '      group_totals AS (\n'
                                                                    '        SELECT g.kind, COUNT(v.id) member_count\n'
                                                                    '        FROM analysis_groups g JOIN valid v ON '
                                                                    'v.group_id=g.id\n'
                                                                    '        GROUP BY g.id,g.kind HAVING '
                                                                    'COUNT(v.id)>1\n'
                                                                    '      ),\n'
                                                                    '      current AS (\n'
                                                                    '        SELECT m.type,m.state,m.bytes '
                                                                    'media_bytes,\n'
                                                                    '          '
                                                                    'a.version,a.sharpness,a.screenshot,a.bytes '
                                                                    'analysis_bytes\n'
                                                                    '        FROM media_assets m\n'
                                                                    '        LEFT JOIN analysis_features a ON '
                                                                    'a.id=m.id AND a.modified=m.modified\n'
                                                                    "        WHERE m.visible=1 AND m.state!='deleted'\n"
                                                                    '      )\n'
                                                                    '      SELECT COUNT(*) total,\n'
                                                                    '        COALESCE(SUM(version=2),0) analyzed,\n'
                                                                    '        (SELECT COUNT(*) FROM group_totals WHERE '
                                                                    "kind='duplicate') duplicate,\n"
                                                                    '        (SELECT COUNT(*) FROM group_totals WHERE '
                                                                    "kind='similar') similar,\n"
                                                                    '        COALESCE(SUM(type=1 AND sharpness<?),0) '
                                                                    'blurry,\n'
                                                                    '        COALESCE(SUM(type=1 AND screenshot=1),0) '
                                                                    'screenshots,\n'
                                                                    '        COALESCE(SUM(type=2 AND '
                                                                    'COALESCE(media_bytes,analysis_bytes,0)>=100000000),0) '
                                                                    'largeVideos,\n'
                                                                    '        COALESCE(SUM(type=2),0) videos,\n'
                                                                    "        COALESCE(SUM(state='unreviewed'),0) "
                                                                    'unreviewed\n'
                                                                    '      FROM current\n'
                                                                    "    ''', [blurThreshold]);\n"
                                                                    '    return rows.first;\n'
                                                                    '  }\n'
                                                                    '\n'
                                                                    '  Future<List<Map<String, Object?>>> '
                                                                    'groups(String kind, {int offset = 0}) =>\n'
                                                                    "      db.rawQuery('''\n"
                                                                    '        WITH valid AS ($_valid),\n'
                                                                    '        totals AS (SELECT group_id,COUNT(*) total '
                                                                    'FROM valid\n'
                                                                    '                   GROUP BY group_id HAVING '
                                                                    'COUNT(*)>1)\n'
                                                                    '        SELECT g.id,g.kind,t.total,$_recommended '
                                                                    'recommended\n'
                                                                    '        FROM analysis_groups g JOIN totals t ON '
                                                                    't.group_id=g.id\n'
                                                                    '        WHERE g.kind=? ORDER BY g.id LIMIT 60 '
                                                                    'OFFSET ?\n'
                                                                    "      ''', [kind, offset]);\n"
                                                                    '\n'
                                                                    '  Future<List<Map<String, Object?>>> items(\n'
                                                                    '    String kind, {\n'
                                                                    '    int? group,\n'
                                                                    '    int offset = 0,\n'
                                                                    '    double blurThreshold = 80,\n'
                                                                    '    bool all = false,\n'
                                                                    '  }) {\n'
                                                                    "    final paging = all ? '' : ' LIMIT 60 OFFSET "
                                                                    "?';\n"
                                                                    '    if (group != null) {\n'
                                                                    "      return db.rawQuery('''\n"
                                                                    '        WITH valid AS ($_valid AND '
                                                                    'gm.group_id=?),\n'
                                                                    '        chosen AS (\n'
                                                                    '          SELECT g.id,$_recommended recommended '
                                                                    'FROM analysis_groups g\n'
                                                                    '          WHERE g.id=? AND g.kind=? AND (SELECT '
                                                                    'COUNT(*) FROM valid)>1\n'
                                                                    '        )\n'
                                                                    '        SELECT m.*,c.recommended FROM valid v\n'
                                                                    '        JOIN media_assets m ON m.id=v.id JOIN '
                                                                    'chosen c ON c.id=v.group_id\n'
                                                                    '        ORDER BY CASE WHEN m.id=c.recommended '
                                                                    'THEN 0 ELSE 1 END,m.created DESC,m.id$paging\n'
                                                                    "      ''', [group, group, kind, if (!all) "
                                                                    'offset]);\n'
                                                                    '    }\n'
                                                                    '    final args = <Object?>[];\n'
                                                                    "    var condition = '1=1';\n"
                                                                    '    switch (kind) {\n'
                                                                    "      case 'blurry':\n"
                                                                    "        condition = 'm.type=1 AND "
                                                                    "a.sharpness<?';\n"
                                                                    '        args.add(blurThreshold);\n'
                                                                    "      case 'screenshots':\n"
                                                                    "        condition = 'm.type=1 AND "
                                                                    "a.screenshot=1';\n"
                                                                    "      case 'largeVideos':\n"
                                                                    "        condition = 'm.type=2 AND "
                                                                    "COALESCE(m.bytes,a.bytes,0)>=100000000';\n"
                                                                    "      case 'videos':\n"
                                                                    "        condition = 'm.type=2';\n"
                                                                    "      case 'unreviewed':\n"
                                                                    '        condition = "m.state=\'unreviewed\'";\n'
                                                                    '    }\n'
                                                                    '    if (!all) args.add(offset);\n'
                                                                    "    return db.rawQuery('''\n"
                                                                    '      SELECT m.*,NULL recommended FROM '
                                                                    'media_assets m\n'
                                                                    '      LEFT JOIN analysis_features a ON a.id=m.id '
                                                                    'AND a.modified=m.modified\n'
                                                                    "      WHERE m.visible=1 AND m.state!='deleted' "
                                                                    'AND $condition\n'
                                                                    '      ORDER BY m.created DESC,m.id$paging\n'
                                                                    "    ''', args);\n"
                                                                    '  }\n'
                                                                    '}\n'},
 'lib/app/modules/analysis/analysis_page.dart': {'before': ['3adedf6f98ec8d008fe10ed4759f2cc1c06369419dd2009410802f0858ca93b3'],
                                                 'source': "import 'package:flutter/material.dart';\n"
                                                           "import '../../widgets/clean_ui.dart';\n"
                                                           "import 'package:get/get.dart';\n"
                                                           "import 'package:photo_manager/photo_manager.dart';\n"
                                                           'import '
                                                           "'../../core/services/analysis/local_analysis_service.dart';\n"
                                                           'import '
                                                           "'../../core/services/analysis/analysis_queries.dart';\n"
                                                           "import '../trash/views/trash_page.dart';\n"
                                                           "import '../../data/models/media_record.dart';\n"
                                                           "import '../../widgets/media_thumbnail.dart';\n"
                                                           "import '../home/controllers/library_controller.dart';\n"
                                                           "import '../swipe/views/preview_page.dart';\n"
                                                           "import 'compare_page.dart';\n"
                                                           '\n'
                                                           'class AnalysisPage extends StatefulWidget {\n'
                                                           '  const AnalysisPage({super.key});\n'
                                                           '  @override\n'
                                                           '  State<AnalysisPage> createState() => '
                                                           '_AnalysisPageState();\n'
                                                           '}\n'
                                                           '\n'
                                                           'class _AnalysisPageState extends State<AnalysisPage> {\n'
                                                           '  final a = Get.find<LocalAnalysisService>();\n'
                                                           '  final c = Get.find<LibraryController>();\n'
                                                           '  bool exact = false;\n'
                                                           '  late final queries = AnalysisQueries(a.repository.db);\n'
                                                           '  Future<Map<String, Object?>>? _summary;\n'
                                                           '  int _summaryRevision = -1;\n'
                                                           '\n'
                                                           '  Future<Map<String, Object?>> _summaryForRevision(int '
                                                           'revision) {\n'
                                                           '    if (_summary == null || _summaryRevision != revision) '
                                                           '{\n'
                                                           '      _summaryRevision = revision;\n'
                                                           '      _summary = queries.summary(blurThreshold: '
                                                           'a.blurThreshold.value);\n'
                                                           '    }\n'
                                                           '    return _summary!;\n'
                                                           '  }\n'
                                                           '\n'
                                                           '  Widget _resultList(Map<String, Object?> summary) {\n'
                                                           '    int count(String key) => (summary[key] as num? ?? '
                                                           '0).toInt();\n'
                                                           "    final analyzed = count('analyzed');\n"
                                                           "    final total = count('total');\n"
                                                           '    final theme = Theme.of(context);\n'
                                                           '    return Column(\n'
                                                           '      crossAxisAlignment: CrossAxisAlignment.stretch,\n'
                                                           '      children: [\n'
                                                           "        CleanSectionTitle('analysisResults'.tr),\n"
                                                           '        CleanPanel(child: Column(\n'
                                                           '          crossAxisAlignment: CrossAxisAlignment.start,\n'
                                                           '          children: [\n'
                                                           "            Text('${'analyzedItems'.tr} $analyzed / "
                                                           "$total',\n"
                                                           '              style: theme.textTheme.titleMedium),\n'
                                                           '            const SizedBox(height: 8),\n'
                                                           '            CleanProgress(value: total == 0 ? 0.0 : '
                                                           'analyzed / total),\n'
                                                           '            if (analyzed < total) ...[\n'
                                                           '              const SizedBox(height: 8),\n'
                                                           "              Text('analysisPartialNotice'.tr, style: "
                                                           'theme.textTheme.bodySmall),\n'
                                                           '            ],\n'
                                                           '          ],\n'
                                                           '        )),\n'
                                                           '        const SizedBox(height: 8),\n'
                                                           '        for (final kind in [\n'
                                                           "          'duplicate', 'similar', 'blurry', "
                                                           "'screenshots',\n"
                                                           "          'largeVideos', 'videos', 'unreviewed',\n"
                                                           '        ])\n'
                                                           '          Card(\n'
                                                           '            child: ListTile(\n'
                                                           '              leading: CleanIcon(switch (kind) {\n'
                                                           "                'duplicate' => Icons.copy_outlined,\n"
                                                           "                'similar' => Icons.collections_outlined,\n"
                                                           "                'blurry' => Icons.blur_on,\n"
                                                           "                'screenshots' => "
                                                           'Icons.screenshot_monitor,\n'
                                                           "                'largeVideos' || 'videos' => "
                                                           'Icons.videocam_outlined,\n'
                                                           '                _ => Icons.photo_library_outlined,\n'
                                                           '              }),\n'
                                                           '              title: Text(kind.tr),\n'
                                                           '              trailing: Row(mainAxisSize: '
                                                           'MainAxisSize.min, children: [\n'
                                                           "                Text('${count(kind)} ${(['duplicate', "
                                                           "'similar'].contains(kind) ? 'analysisGroups' : "
                                                           "'analysisItems').tr}',\n"
                                                           '                  style: theme.textTheme.bodyMedium),\n'
                                                           '                const Icon(Icons.chevron_right),\n'
                                                           '              ]),\n'
                                                           '              onTap: () => Get.to(() => '
                                                           'AnalysisResultsPage(kind: kind)),\n'
                                                           '            ),\n'
                                                           '          ),\n'
                                                           '      ],\n'
                                                           '    );\n'
                                                           '  }\n'
                                                           '\n'
                                                           '  @override\n'
                                                           '  Widget build(BuildContext context) => Scaffold(\n'
                                                           "    appBar: AppBar(title: Text('analysis'.tr)),\n"
                                                           '    body: Obx(() {\n'
                                                           '      if (!c.ready.value || !c.permission.value.hasAccess) '
                                                           '{\n'
                                                           "        return Center(child: Text('permission'.tr));\n"
                                                           '      }\n'
                                                           '      final revision = c.revision.value;\n'
                                                           '      final analyzing = a.running.value;\n'
                                                           '      return SafeArea(\n'
                                                           '      child: ListView(\n'
                                                           '        padding: const EdgeInsets.all(20),\n'
                                                           '        children: [\n'
                                                           '          CleanPanel(child: Row(crossAxisAlignment: '
                                                           'CrossAxisAlignment.start, children: [\n'
                                                           '            const CleanIcon(Icons.auto_awesome_outlined, '
                                                           'size: 48),\n'
                                                           '            const SizedBox(width: 12),\n'
                                                           '            Expanded(child: Column(crossAxisAlignment: '
                                                           'CrossAxisAlignment.start, children: [\n'
                                                           "              Text('analysis'.tr, style: "
                                                           'Theme.of(context).textTheme.titleLarge),\n'
                                                           '              const SizedBox(height: 6),\n'
                                                           "              Text('analysisNotice'.tr, style: "
                                                           'Theme.of(context).textTheme.bodySmall),\n'
                                                           '            ])),\n'
                                                           '          ])),\n'
                                                           '          const SizedBox(height: 12),\n'
                                                           '          Obx(\n'
                                                           '            () => Column(\n'
                                                           '              children: [\n'
                                                           '                if (a.running.value) ...[\n'
                                                           '                  Text(a.phase.value.tr),\n'
                                                           '                  LinearProgressIndicator(\n'
                                                           '                    value: a.publishingPartial.value ? '
                                                           'null : a.progress.value,\n'
                                                           '                  ),\n'
                                                           '                  if (a.stopping.value && '
                                                           '!a.publishingPartial.value)\n'
                                                           "                    Text('analysisStopping'.tr),\n"
                                                           '                  if (!a.publishingPartial.value && '
                                                           "a.phase.value != 'analysisGroup')\n"
                                                           '                    Text(\n'
                                                           '                      '
                                                           "'${a.processed.value}/${a.total.value} · ${'skipped'.tr}: "
                                                           "${a.skipped.value}',\n"
                                                           '                    ),\n'
                                                           '                ],\n'
                                                           '                if (a.message.value.isNotEmpty) '
                                                           'Text(a.message.value.tr),\n'
                                                           '                SwitchListTile(\n'
                                                           "                  title: Text('exactScan'.tr),\n"
                                                           "                  subtitle: Text('exactNotice'.tr),\n"
                                                           '                  value: exact,\n'
                                                           '                  onChanged: a.running.value\n'
                                                           '                      ? null\n'
                                                           '                      : (v) => setState(() => exact = v),\n'
                                                           '                ),\n'
                                                           '                FilledButton.icon(\n'
                                                           '                  onPressed: a.stopping.value ||\n'
                                                           '                          (a.running.value && '
                                                           "a.phase.value == 'analysisGroup')\n"
                                                           '                      ? null\n'
                                                           '                      : a.running.value\n'
                                                           '                      ? a.stopAndPublish\n'
                                                           '                      : () async {\n'
                                                           '                          await a.run(exact: exact);\n'
                                                           '                          '
                                                           'Get.find<LibraryController>().revision.value++;\n'
                                                           '                          if (mounted) setState(() {});\n'
                                                           '                        },\n'
                                                           '                  icon: Icon(\n'
                                                           '                    a.running.value ? Icons.pause : '
                                                           'Icons.auto_awesome,\n'
                                                           '                  ),\n'
                                                           '                  label: Text(\n'
                                                           '                    (a.publishingPartial.value\n'
                                                           "                        ? 'analysisPartialGrouping'\n"
                                                           '                        : a.running.value && a.phase.value '
                                                           "== 'analysisGroup'\n"
                                                           "                        ? 'analysisGroup'\n"
                                                           '                        : a.running.value\n'
                                                           "                        ? 'pauseAnalysis'\n"
                                                           '                        : (a.message.value == '
                                                           "'analysisPartialDone' ||\n"
                                                           '                           a.message.value == '
                                                           "'analysisPaused')\n"
                                                           "                        ? 'resumeAnalysis'\n"
                                                           "                        : 'startAnalysis').tr,\n"
                                                           '                  ),\n'
                                                           '                ),\n'
                                                           '                ExpansionTile(\n'
                                                           "                  title: Text('settings'.tr),\n"
                                                           '                  children: [\n'
                                                           "                    Text('${'similarDistance'.tr}: "
                                                           "${a.distance.value}'),\n"
                                                           '                    Slider(\n'
                                                           '                      value: a.distance.value.toDouble(),\n'
                                                           '                      min: 0,\n'
                                                           '                      max: 7,\n'
                                                           '                      divisions: 7,\n'
                                                           '                      onChanged: a.running.value\n'
                                                           '                          ? null\n'
                                                           '                          : (v) => a.distance.value = '
                                                           'v.round(),\n'
                                                           '                      onChangeEnd: (v) async {\n'
                                                           '                        await a.repository.setSetting(\n'
                                                           "                          'similarDistance',\n"
                                                           '                          v.round().toString(),\n'
                                                           '                        );\n'
                                                           '                        await a.regroup();\n'
                                                           '                        c.revision.value++;\n'
                                                           '                        if (mounted) setState(() {});\n'
                                                           '                      },\n'
                                                           '                    ),\n'
                                                           "                    Text('${'blurThreshold'.tr}: "
                                                           "${a.blurThreshold.value.round()}'),\n"
                                                           '                    Slider(\n'
                                                           '                      value: a.blurThreshold.value,\n'
                                                           '                      min: 10,\n'
                                                           '                      max: 250,\n'
                                                           '                      divisions: 24,\n'
                                                           '                      onChanged: a.running.value\n'
                                                           '                          ? null\n'
                                                           '                          : (v) => a.blurThreshold.value = '
                                                           'v,\n'
                                                           '                      onChangeEnd: (v) async {\n'
                                                           '                        await '
                                                           "a.repository.setSetting('blurThreshold', v.toString());\n"
                                                           '                        c.revision.value++;\n'
                                                           '                      },\n'
                                                           '                    ),\n'
                                                           '                    TextButton(\n'
                                                           '                      onPressed: a.running.value\n'
                                                           '                          ? null\n'
                                                           '                          : () async {\n'
                                                           '                              await a.clearCache();\n'
                                                           '                              c.revision.value++;\n'
                                                           '                              if (mounted) setState(() '
                                                           '{});\n'
                                                           '                            },\n'
                                                           "                      child: Text('cache'.tr),\n"
                                                           '                    ),\n'
                                                           '                  ],\n'
                                                           '                ),\n'
                                                           '              ],\n'
                                                           '            ),\n'
                                                           '          ),\n'
                                                           '          if (!analyzing)\n'
                                                           '            FutureBuilder<Map<String, Object?>>(\n'
                                                           '              future: _summaryForRevision(revision),\n'
                                                           '              builder: (context, snapshot) {\n'
                                                           '                if (snapshot.connectionState != '
                                                           'ConnectionState.done) {\n'
                                                           '                  return const LinearProgressIndicator();\n'
                                                           '                }\n'
                                                           '                if (snapshot.hasError || '
                                                           '!snapshot.hasData) {\n'
                                                           '                  return CleanEmptyState(\n'
                                                           '                    icon: Icons.error_outline, title: '
                                                           "'loadError'.tr,\n"
                                                           '                    action: TextButton(\n'
                                                           '                      onPressed: () => setState(() => '
                                                           '_summary = null),\n'
                                                           "                      child: Text('retry'.tr),\n"
                                                           '                    ),\n'
                                                           '                  );\n'
                                                           '                }\n'
                                                           '                return _resultList(snapshot.data!);\n'
                                                           '              },\n'
                                                           '            ),\n'
                                                           '        ],\n'
                                                           '      ),\n'
                                                           '    );\n'
                                                           '    }),\n'
                                                           '  );\n'
                                                           '}\n'
                                                           '\n'
                                                           'class AnalysisResultsPage extends StatefulWidget {\n'
                                                           '  const AnalysisResultsPage({super.key, required '
                                                           'this.kind, this.group});\n'
                                                           '  final String kind;\n'
                                                           '  final int? group;\n'
                                                           '  @override\n'
                                                           '  State<AnalysisResultsPage> createState() => '
                                                           '_AnalysisResultsPageState();\n'
                                                           '}\n'
                                                           '\n'
                                                           'class _AnalysisResultsPageState extends '
                                                           'State<AnalysisResultsPage> {\n'
                                                           '  final a = Get.find<LocalAnalysisService>();\n'
                                                           '  final c = Get.find<LibraryController>();\n'
                                                           '  List<Map<String, Object?>> rows = [];\n'
                                                           '  final selected = <String>{};\n'
                                                           '  bool loading = true, more = true, saving = false, '
                                                           'fetching = false;\n'
                                                           '  int _loadGeneration = 0;\n'
                                                           '  late final queries = AnalysisQueries(a.repository.db);\n'
                                                           '  bool get grouped =>\n'
                                                           "      widget.group == null && ['duplicate', "
                                                           "'similar'].contains(widget.kind);\n"
                                                           '  late Worker worker;\n'
                                                           '  @override\n'
                                                           '  void initState() {\n'
                                                           '    super.initState();\n'
                                                           '    worker = ever(c.revision, (_) {\n'
                                                           '      if (!saving) load();\n'
                                                           '    });\n'
                                                           '    load();\n'
                                                           '  }\n'
                                                           '\n'
                                                           '  @override\n'
                                                           '  void dispose() {\n'
                                                           '    worker.dispose();\n'
                                                           '    super.dispose();\n'
                                                           '  }\n'
                                                           '\n'
                                                           '  Future<void> load({bool append = false}) async {\n'
                                                           '    if (append && (fetching || saving)) return;\n'
                                                           '    final generation = ++_loadGeneration;\n'
                                                           '    if (mounted) setState(() => fetching = true);\n'
                                                           '    try {\n'
                                                           '      final offset = append ? rows.length : 0;\n'
                                                           '      final result = grouped\n'
                                                           '          ? await queries.groups(widget.kind, offset: '
                                                           'offset)\n'
                                                           '          : await queries.items(\n'
                                                           '              widget.kind, group: widget.group, offset: '
                                                           'offset,\n'
                                                           '              blurThreshold: a.blurThreshold.value,\n'
                                                           '            );\n'
                                                           '      if (mounted && generation == _loadGeneration) {\n'
                                                           '        setState(() {\n'
                                                           '          rows = append ? [...rows, ...result] : result;\n'
                                                           '          more = result.length == 60;\n'
                                                           '          loading = false;\n'
                                                           '          selected.removeWhere((id) => !rows.any((r) => '
                                                           "r['id'] == id));\n"
                                                           '        });\n'
                                                           '      }\n'
                                                           '    } catch (_) {\n'
                                                           '      if (mounted && generation == _loadGeneration) {\n'
                                                           "        Get.snackbar('SwipeClean', 'loadError'.tr);\n"
                                                           '      }\n'
                                                           '    } finally {\n'
                                                           '      if (mounted && generation == _loadGeneration) {\n'
                                                           '        setState(() {\n'
                                                           '          fetching = false;\n'
                                                           '          loading = false;\n'
                                                           '        });\n'
                                                           '      }\n'
                                                           '    }\n'
                                                           '  }\n'
                                                           '\n'
                                                           '  Future<void> compare() async {\n'
                                                           '    if (saving || fetching || rows.length < 2 || '
                                                           'widget.group == null) return;\n'
                                                           '    final revision = c.revision.value;\n'
                                                           '    final chosen = await Get.to<String>(() => '
                                                           'ComparePage(\n'
                                                           '      items: rows.map(MediaRecord.new).toList(),\n'
                                                           "      recommended: rows.first['recommended'] as String?,\n"
                                                           '      revision: revision,\n'
                                                           '    ));\n'
                                                           '    if (!mounted || chosen == null || revision != '
                                                           'c.revision.value) return;\n'
                                                           "    if (rows.any((row) => row['id'] == chosen)) {\n"
                                                           '      setState(() => selected.add(chosen));\n'
                                                           '    }\n'
                                                           '  }\n'
                                                           '\n'
                                                           '  Future<void> addCandidates() async {\n'
                                                           '    if (saving || !c.ready.value || '
                                                           '!c.permission.value.hasAccess || a.running.value) return;\n'
                                                           '    setState(() => saving = true);\n'
                                                           '    var count = 0;\n'
                                                           '    try {\n'
                                                           '      // 그룹이 재생성되거나 사진이 수정되었으면 이전 선택을 사용하지 않는다.\n'
                                                           '      final current = await queries.items(\n'
                                                           '        widget.kind, group: widget.group, all: true,\n'
                                                           '        blurThreshold: a.blurThreshold.value,\n'
                                                           '      );\n'
                                                           "      final byId = {for (final row in current) row['id']: "
                                                           'row};\n'
                                                           '      for (final row in rows.where((r) => '
                                                           "selected.contains(r['id']))) {\n"
                                                           "        final fresh = byId[row['id']];\n"
                                                           "        if (fresh == null || fresh['modified'] != "
                                                           "row['modified']) continue;\n"
                                                           '        try {\n'
                                                           '          await c.decide(MediaRecord(fresh), '
                                                           'ReviewState.pendingDeletion);\n'
                                                           '          count++;\n'
                                                           '        } catch (_) {\n'
                                                           '          // 중간에 접근 권한이 변경된 항목은 후보로 추가하지 않는다.\n'
                                                           '        }\n'
                                                           '      }\n'
                                                           '      selected.clear();\n'
                                                           "      if (count == 0) Get.snackbar('SwipeClean', "
                                                           "'staleCandidates'.tr);\n"
                                                           '    } catch (_) {\n'
                                                           "      Get.snackbar('SwipeClean', 'error'.tr);\n"
                                                           '    } finally {\n'
                                                           '      if (mounted) {\n'
                                                           '        setState(() => saving = false);\n'
                                                           '        await load();\n'
                                                           '      }\n'
                                                           '    }\n'
                                                           '    if (mounted && count > 0) {\n'
                                                           '      await Get.to(() => Scaffold(\n'
                                                           "        appBar: AppBar(title: Text('trash'.tr)),\n"
                                                           '        body: const SafeArea(child: TrashPage()),\n'
                                                           '      ));\n'
                                                           '    }\n'
                                                           '  }\n'
                                                           '\n'
                                                           '  @override\n'
                                                           '  Widget build(BuildContext context) => Scaffold(\n'
                                                           '    appBar: AppBar(title: Text(widget.kind.tr)),\n'
                                                           '    body: Obx(() {\n'
                                                           '      if (!c.ready.value || !c.permission.value.hasAccess) '
                                                           '{\n'
                                                           "        return Center(child: Text('permission'.tr));\n"
                                                           '      }\n'
                                                           '      return SafeArea(\n'
                                                           '      child: Column(\n'
                                                           '        children: [\n'
                                                           '          Padding(\n'
                                                           '            padding: const EdgeInsets.all(12),\n'
                                                           "            child: Text('analysisNotice'.tr),\n"
                                                           '          ),\n'
                                                           '          if (!grouped)\n'
                                                           '            Wrap(\n'
                                                           '              children: [\n'
                                                           '                if (widget.group != null)\n'
                                                           '                  OutlinedButton.icon(\n'
                                                           '                    onPressed: saving || fetching || '
                                                           'rows.length < 2 ? null : compare,\n'
                                                           '                    icon: const '
                                                           'Icon(Icons.compare_outlined),\n'
                                                           "                    label: Text('comparePhotos'.tr),\n"
                                                           '                  ),\n'
                                                           '                TextButton(\n'
                                                           '                  onPressed: saving\n'
                                                           '                      ? null\n'
                                                           '                      : () => setState(\n'
                                                           '                          () => selected.addAll(\n'
                                                           '                            rows\n'
                                                           '                                .where(\n'
                                                           '                                  (r) =>\n'
                                                           "                                      r['id'] != "
                                                           "r['recommended'] &&\n"
                                                           "                                      r['state'] == "
                                                           "'unreviewed' && r['favorite'] != 1,\n"
                                                           '                                )\n'
                                                           "                                .map((r) => r['id'] as "
                                                           'String),\n'
                                                           '                          ),\n'
                                                           '                        ),\n'
                                                           "                  child: Text('selectExtras'.tr),\n"
                                                           '                ),\n'
                                                           '                TextButton(\n'
                                                           '                  onPressed: saving ? null : () => '
                                                           'setState(selected.clear),\n'
                                                           "                  child: Text('clear'.tr),\n"
                                                           '                ),\n'
                                                           '              ],\n'
                                                           '            ),\n'
                                                           '          Expanded(\n'
                                                           '            child: loading\n'
                                                           '                ? const Center(child: '
                                                           'CircularProgressIndicator())\n'
                                                           '                : rows.isEmpty\n'
                                                           "                ? Center(child: Text('empty'.tr))\n"
                                                           '                : grouped\n'
                                                           '                ? ListView.builder(\n'
                                                           '                    itemCount: rows.length,\n'
                                                           '                    itemBuilder: (context, i) {\n'
                                                           '                      final row = rows[i];\n'
                                                           '                      return ListTile(\n'
                                                           '                        leading: SizedBox(\n'
                                                           '                          width: 56,\n'
                                                           '                          height: 56,\n'
                                                           '                          child: '
                                                           "MediaThumbnail(row['recommended'] as String),\n"
                                                           '                        ),\n'
                                                           "                        title: Text('${widget.kind.tr} · "
                                                           "${row['total']}'),\n"
                                                           "                        subtitle: Text('recommended'.tr),\n"
                                                           '                        onTap: () => Get.to(\n'
                                                           '                          () => AnalysisResultsPage(\n'
                                                           '                            kind: widget.kind,\n'
                                                           "                            group: row['id'] as int,\n"
                                                           '                          ),\n'
                                                           '                        ),\n'
                                                           '                      );\n'
                                                           '                    },\n'
                                                           '                  )\n'
                                                           '                : GridView.builder(\n'
                                                           '                    gridDelegate:\n'
                                                           '                        const '
                                                           'SliverGridDelegateWithMaxCrossAxisExtent(\n'
                                                           '                          maxCrossAxisExtent: 180,\n'
                                                           '                          childAspectRatio: .8,\n'
                                                           '                        ),\n'
                                                           '                    itemCount: rows.length,\n'
                                                           '                    itemBuilder: (context, i) {\n'
                                                           '                      final row = rows[i];\n'
                                                           "                      final id = row['id'] as String;\n"
                                                           '                      return Card(\n'
                                                           '                        child: InkWell(\n'
                                                           '                          onTap: saving\n'
                                                           '                              ? null\n'
                                                           '                              : () => setState(\n'
                                                           '                                  () => '
                                                           'selected.contains(id)\n'
                                                           '                                      ? '
                                                           'selected.remove(id)\n'
                                                           '                                      : selected.add(id),\n'
                                                           '                                ),\n'
                                                           '                          child: Column(\n'
                                                           '                            children: [\n'
                                                           '                              Expanded(\n'
                                                           '                                child: Stack(\n'
                                                           '                                  fit: StackFit.expand,\n'
                                                           '                                  children: [\n'
                                                           '                                    MediaThumbnail(id),\n'
                                                           '                                    Align(\n'
                                                           '                                      alignment: '
                                                           'Alignment.topRight,\n'
                                                           '                                      child: Icon(\n'
                                                           '                                        '
                                                           'selected.contains(id)\n'
                                                           '                                            ? '
                                                           'Icons.check_circle\n'
                                                           '                                            : '
                                                           'Icons.radio_button_unchecked,\n'
                                                           '                                        color: '
                                                           'Colors.white,\n'
                                                           '                                      ),\n'
                                                           '                                    ),\n'
                                                           '                                    if (id == '
                                                           "row['recommended'])\n"
                                                           '                                      Align(\n'
                                                           '                                        alignment: '
                                                           'Alignment.topLeft,\n'
                                                           '                                        child: Chip(\n'
                                                           '                                          label: '
                                                           "Text('recommended'.tr),\n"
                                                           '                                        ),\n'
                                                           '                                      ),\n'
                                                           '                                  ],\n'
                                                           '                                ),\n'
                                                           '                              ),\n'
                                                           "                              Text((row['state'] as "
                                                           'String).tr),\n'
                                                           '                              IconButton(\n'
                                                           "                                tooltip: 'preview'.tr,\n"
                                                           '                                onPressed: () => Get.to(() '
                                                           '=> PreviewPage(id)),\n'
                                                           '                                icon: const '
                                                           'Icon(Icons.zoom_in),\n'
                                                           '                              ),\n'
                                                           '                            ],\n'
                                                           '                          ),\n'
                                                           '                        ),\n'
                                                           '                      );\n'
                                                           '                    },\n'
                                                           '                  ),\n'
                                                           '          ),\n'
                                                           '          if (more)\n'
                                                           '            TextButton(\n'
                                                           '              onPressed: fetching || saving ? null : () => '
                                                           'load(append: true),\n'
                                                           "              child: Text('more'.tr),\n"
                                                           '            ),\n'
                                                           '          if (!grouped)\n'
                                                           '            Padding(\n'
                                                           '              padding: const EdgeInsets.all(12),\n'
                                                           '              child: FilledButton(\n'
                                                           '                onPressed: saving || selected.isEmpty ? '
                                                           'null : addCandidates,\n'
                                                           "                child: Text('${'addCandidates'.tr} "
                                                           "(${selected.length})'),\n"
                                                           '              ),\n'
                                                           '            ),\n'
                                                           '        ],\n'
                                                           '      ),\n'
                                                           '    );\n'
                                                           '    }),\n'
                                                           '  );\n'
                                                           '}\n'},
 'lib/app/core/translations/app_translations.dart': {'before': ['11a9ef2e80e543a99c1c0ed2fdd9791b698ee483f2b0b15792aaafd877d67da1'],
                                                     'source': "import 'package:get/get.dart';\n"
                                                               '\n'
                                                               'class AppTranslations extends Translations {\n'
                                                               '  @override\n'
                                                               '  Map<String, Map<String, String>> get keys => {\n'
                                                               "    'en': {\n"
                                                               '      \'analysisPartialGrouping\': "Preparing results '
                                                               'so far…",\n'
                                                               '      \'analysisPartialDone\': "Stopped · results so '
                                                               'far are ready",\n'
                                                               '      \'analysisResults\': "Analysis results",\n'
                                                               '      \'analysisPartialNotice\': "These are results so '
                                                               'far. Unanalyzed items may not be included.",\n'
                                                               '      \'analyzedItems\': "Analysis completed",\n'
                                                               '      \'analysisGroups\': "groups",\n'
                                                               '      \'analysisItems\': "items",\n'
                                                               '      \'resumeAnalysis\': "Resume analysis",\n'
                                                               '      \'sortOrder\': "Sort order",\n'
                                                               '      \'sortNewest\': "Newest first",\n'
                                                               '      \'sortOldest\': "Oldest first",\n'
                                                               '      \'sortLargest\': "Largest known first",\n'
                                                               '      \'sortMixed\': "Mixed order",\n'
                                                               '      \'savedMediaNotice\': "Tap a photo to preview. '
                                                               'The star toggles the in-app favorite; review again '
                                                               'clears the star and returns it to the review queue.",\n'
                                                               '      \'unfavorite\': "Remove favorite",\n'
                                                               '      \'reviewAgain\': "Review again (clear '
                                                               'favorite)",\n'
                                                               '      \'batchLimit\': "Up to 500 per batch",\n'
                                                               '      \'selectBatch\': "Select first items",\n'
                                                               '      \'favoriteDeleteWarning\': "Your selection '
                                                               'includes starred items. Check them before deleting.",\n'
                                                               '      \'comparePhotos\': "Compare photos",\n'
                                                               '      \'compareNotice\': "Choose two loaded photos. '
                                                               'Pinch to zoom. Selecting a photo only marks it in the '
                                                               'review list.",\n'
                                                               '      \'selectForReview\': "Mark for review",\n'
                                                               '      \'selectedSize\': "Calculate selected sizes (10 '
                                                               'at a time)",\n'
                                                               '      \'sizeCalculated\': "Sizes updated; unknown '
                                                               'sizes may remain.",\n'
                                                               '      \'homeHeading\': "Make room for life",\n'
                                                               '      \'homeSubheading\': "A little progress every '
                                                               'day.",\n'
                                                               '      \'reviewProgress\': "Your review progress",\n'
                                                               '      \'libraryOverview\': "Your library",\n'
                                                               '      \'cleanHeading\': "Organize your library",\n'
                                                               '      \'cleanSubheading\': "Choose a month or an '
                                                               'album.",\n'
                                                               '      \'settingsHeading\': "Make it yours",\n'
                                                               '      \'settingsSubheading\': "Control appearance and '
                                                               'access.",\n'
                                                               '      \'appearanceSection\': "Appearance",\n'
                                                               '      \'accessSection\': "Photo access",\n'
                                                               '      \'toolsSection\': "Tools & support",\n'
                                                               '      \'dataSection\': "Data management",\n'
                                                               '      \'doneSubtitle\': "Everything in this collection '
                                                               'has been reviewed.",\n'
                                                               '      \'swipeSideHint\': "Left: candidate · Right: '
                                                               'keep",\n'
                                                               '      \'trashEmptySubtitle\': "Candidates appear here '
                                                               'after swiping left.",\n'
                                                               "      'analysisThumbnail': 'Analyzing thumbnails and "
                                                               "metadata',\n"
                                                               "      'analysisExact': 'Comparing local originals',\n"
                                                               "      'analysisGroup': 'Building groups',\n"
                                                               "      'analysisStopping': 'Stopping safely…',\n"
                                                               "      'staleCandidates': 'The selected photos changed. "
                                                               "Review them again.',\n"
                                                               "      'adPrivacyUnavailable': 'No privacy form is "
                                                               "available right now.',\n"
                                                               "      'donationPending': 'The store is processing your "
                                                               "purchase.',\n"
                                                               "      'donationCanceled': 'Purchase cancelled.',\n"
                                                               "      'photoAlbums': 'Photo albums',\n"
                                                               "      'videoAlbums': 'Video albums',\n"
                                                               "      'loaded': 'loaded',\n"
                                                               '\n'
                                                               "      'resumeSession': 'Resume last session',\n"
                                                               '      "analysis": "Photo analysis",\n'
                                                               '      "analysisSummary": "Duplicates · similar · '
                                                               'blurry",\n'
                                                               '      "analysisNotice":\n'
                                                               '          "Analysis is a suggestion. Night scenes and '
                                                               'intentional blur may be misclassified. Review before '
                                                               'deletion.",\n'
                                                               '      "skipped": "Skipped",\n'
                                                               '      "exactScan": "Include exact file comparison",\n'
                                                               '      "exactNotice":\n'
                                                               '          "Reads local originals with SHA-256. Uses '
                                                               'time, battery and temporary storage. iCloud originals '
                                                               'are not downloaded.",\n'
                                                               '      "pauseAnalysis": "Stop analysis",\n'
                                                               '      "startAnalysis": "Analyze photos",\n'
                                                               '      "analysisPaused": "Stopped · resume on next '
                                                               'run",\n'
                                                               '      "analysisDone": "Analysis complete",\n'
                                                               '      "similarDistance": "Similarity distance",\n'
                                                               '      "blurThreshold": "Blur sensitivity",\n'
                                                               '      "duplicate": "Duplicate photos",\n'
                                                               '      "similar": "Similar photos",\n'
                                                               '      "blurry": "Blurry photos",\n'
                                                               '      "screenshots": "Screenshots",\n'
                                                               '      "largeVideos": "Videos over 100 MB",\n'
                                                               '      "unreviewed": "Unreviewed",\n'
                                                               '      "kept": "Kept",\n'
                                                               '      "pendingDeletion": "Deletion candidate",\n'
                                                               '      "deleted": "Deleted",\n'
                                                               '      "selectExtras": "Select loaded alternatives",\n'
                                                               '      "recommended": "Recommended",\n'
                                                               '      "addCandidates": "Add candidates",\n'
                                                               '      "adPrivacy": "Ad privacy choices",\n'
                                                               '      "statistics": "Deletion statistics",\n'
                                                               '      "donationTitle": "Support SwipeClean",\n'
                                                               '      "donationShortDescription": "One-time voluntary '
                                                               'support",\n'
                                                               '      "donationDescription":\n'
                                                               '          "SwipeClean is free to use. If it has been '
                                                               'helpful, you can support its development with a '
                                                               'one-time contribution.",\n'
                                                               '      "donationDisclaimer":\n'
                                                               '          "A voluntary one-time purchase. It does not '
                                                               'unlock features or change app behavior.",\n'
                                                               '      "donationRestore": "Restore purchases",\n'
                                                               '      "donationNotConfigured": "Donation options are '
                                                               'not available yet.",\n'
                                                               '      "donationStoreUnavailable": "The store is '
                                                               'currently unavailable.",\n'
                                                               '      "donationProductsNotFound": "Donation products '
                                                               'could not be loaded.",\n'
                                                               '      "donationError": "The purchase could not be '
                                                               'completed. Please try again.",\n'
                                                               '      "donationThankYou": "Thank you for supporting '
                                                               'SwipeClean!",\n'
                                                               '      "donationRestoreStarted": "Checking previous '
                                                               'contributions…",\n'
                                                               '      "daily": "Daily",\n'
                                                               '      "weekly": "Weekly",\n'
                                                               '      "monthly": "Monthly",\n'
                                                               '      "privacyDetails":\n'
                                                               '          "Photos and analysis results stay on the '
                                                               'device and are not sent to external AI or servers. '
                                                               'Google advertising may process device and network '
                                                               'information according to consent settings. Photos, '
                                                               'location and EXIF are not supplied for advertising.",\n'
                                                               '      "terms": "Terms",\n'
                                                               '      "termsText":\n'
                                                               '          "Analysis is advisory; you decide what to '
                                                               'delete. OS trash policies may delay reclaimed space. '
                                                               'Operator and support details must be added to the '
                                                               'published terms before release.",\n'
                                                               "      'measureSize': 'Calculate size (may take "
                                                               "time)',\n"
                                                               "      'home': 'Home',\n"
                                                               "      'clean': 'Clean',\n"
                                                               "      'trash': 'Trash',\n"
                                                               "      'settings': 'Settings',\n"
                                                               "      'start': 'Start cleaning',\n"
                                                               "      'chooseMedia': 'Choose what to organize',\n"
                                                               "      'access': 'Allow photo access',\n"
                                                               "      'permission':\n"
                                                               "          'Photo access is needed to organize your "
                                                               "library. Photos stay on your device.',\n"
                                                               "      'limited': 'Limited photo access',\n"
                                                               "      'manage': 'Manage access',\n"
                                                               "      'empty': 'No photos to display',\n"
                                                               "      'loading': 'Indexing library',\n"
                                                               "      'loadError': 'Could not load the library. Please "
                                                               "retry.',\n"
                                                               "      'retry': 'Retry',\n"
                                                               "      'all': 'All media',\n"
                                                               "      'keep': 'Keep',\n"
                                                               "      'favorite': 'Favorite',\n"
                                                               "      'undo': 'Undo',\n"
                                                               "      'delete': 'Delete selected',\n"
                                                               "      'cancel': 'Cancel',\n"
                                                               "      'confirm': 'Continue',\n"
                                                               "      'warning':\n"
                                                               "          'Only selected candidates will be sent to "
                                                               'the system deletion dialog. Recently Deleted or Trash '
                                                               'may retain files; disk space may not be freed '
                                                               "immediately.',\n"
                                                               "      'result': 'Deletion result',\n"
                                                               "      'success': 'Completed',\n"
                                                               "      'failed': 'Cancelled or unsuccessful',\n"
                                                               "      'unknown': 'Size unknown',\n"
                                                               "      'remaining': 'Remaining',\n"
                                                               "      'reviewed': 'Reviewed',\n"
                                                               "      'photos': 'Photos',\n"
                                                               "      'videos': 'Videos',\n"
                                                               "      'pending': 'Candidates',\n"
                                                               "      'theme': 'Theme',\n"
                                                               "      'system': 'System',\n"
                                                               "      'light': 'Light',\n"
                                                               "      'dark': 'Dark',\n"
                                                               "      'language': 'Language',\n"
                                                               "      'reset': 'Reset review history',\n"
                                                               "      'resetWarning':\n"
                                                               "          'Reset decisions and history? Your actual "
                                                               "photos will not be deleted.',\n"
                                                               "      'cache': 'Clear analysis cache',\n"
                                                               "      'privacy': 'Privacy',\n"
                                                               "      'privacyText':\n"
                                                               "          'Photos and videos are processed on this "
                                                               'device. This version has banner ads but no account or '
                                                               'photo-processing server. Deletion requires your '
                                                               "confirmation.',\n"
                                                               "      'version': 'Version',\n"
                                                               "      'preview': 'Preview',\n"
                                                               "      'unavailable': 'Media unavailable or stored in "
                                                               "iCloud',\n"
                                                               "      'download': 'Load this item from iCloud',\n"
                                                               "      'albums': 'Albums',\n"
                                                               "      'months': 'Months',\n"
                                                               "      'storage': 'Device storage',\n"
                                                               "      'available': 'Available',\n"
                                                               "      'selected': 'Selected',\n"
                                                               "      'remove': 'Remove candidate',\n"
                                                               "      'selectAll': 'Select all loaded',\n"
                                                               "      'clear': 'Clear selection',\n"
                                                               "      'more': 'Load more',\n"
                                                               "      'history': 'Recent deletions',\n"
                                                               "      'noHistory': 'No deletion history',\n"
                                                               "      'year': 'Year',\n"
                                                               "      'done': 'All caught up',\n"
                                                               "      'hint': 'Release on left: candidate · right: "
                                                               "keep · Star: favorite',\n"
                                                               "      'bytesNotice':\n"
                                                               "          'Candidate sizes may be unknown. This is not "
                                                               "freed disk space.',\n"
                                                               "      'error': 'The operation failed. Your candidates "
                                                               "are retained.',\n"
                                                               "      'saved': 'Saved',\n"
                                                               "      'play': 'Play / pause',\n"
                                                               '    },\n'
                                                               "    'ko': {\n"
                                                               '      \'analysisPartialGrouping\': "분석한 사진의 결과 정리 '
                                                               '중…",\n'
                                                               '      \'analysisPartialDone\': "분석 중단 · 현재까지 결과 확인 '
                                                               '가능",\n'
                                                               '      \'analysisResults\': "사진 분석 결과",\n'
                                                               '      \'analysisPartialNotice\': "현재까지의 분석 결과입니다. 아직 '
                                                               '분석하지 않은 사진은 포함되지 않을 수 있습니다.",\n'
                                                               '      \'analyzedItems\': "분석 완료",\n'
                                                               '      \'analysisGroups\': "그룹",\n'
                                                               '      \'analysisItems\': "개",\n'
                                                               '      \'resumeAnalysis\': "분석 이어서 하기",\n'
                                                               '      \'sortOrder\': "정렬 순서",\n'
                                                               '      \'sortNewest\': "최신순",\n'
                                                               '      \'sortOldest\': "오래된순",\n'
                                                               '      \'sortLargest\': "확인된 용량순",\n'
                                                               '      \'sortMixed\': "섞어서 보기",\n'
                                                               '      \'savedMediaNotice\': "사진을 누르면 미리보기, 별 버튼은 앱 내 '
                                                               '즐겨찾기 설정입니다. 다시 정리하면 별 표시도 해제됩니다.",\n'
                                                               '      \'unfavorite\': "즐겨찾기 해제",\n'
                                                               '      \'reviewAgain\': "다시 정리하기 (별 해제)",\n'
                                                               '      \'batchLimit\': "한 번에 최대 500개",\n'
                                                               '      \'selectBatch\': "일괄 선택",\n'
                                                               '      \'favoriteDeleteWarning\': "즐겨찾기 항목이 포함되어 있습니다. '
                                                               '삭제 전 다시 확인하세요.",\n'
                                                               '      \'comparePhotos\': "사진 비교",\n'
                                                               '      \'compareNotice\': "불러온 사진 두 장을 골라 비교하세요. 확대가 '
                                                               '가능하며 선택한 항목은 검토 목록에 표시할 뿐 삭제되지 않습니다.",\n'
                                                               '      \'selectForReview\': "검토 대상으로 선택",\n'
                                                               '      \'selectedSize\': "선택 용량 계산 (최대 10개씩)",\n'
                                                               '      \'sizeCalculated\': "용량을 갱신했습니다. 확인 불가 항목이 남을 수 '
                                                               '있습니다.",\n'
                                                               '      \'homeHeading\': "사진을 가볍게,\\n추억은 오래",\n'
                                                               '      \'homeSubheading\': "소중한 순간만 남겨보세요.",\n'
                                                               '      \'reviewProgress\': "내 정리 현황",\n'
                                                               '      \'libraryOverview\': "내 사진 보관함",\n'
                                                               '      \'cleanHeading\': "나만의 사진 정리",\n'
                                                               '      \'cleanSubheading\': "월별 또는 앨범별로 빠르게 분류하세요.",\n'
                                                               '      \'settingsHeading\': "나에게 맞는 설정",\n'
                                                               '      \'settingsSubheading\': "화면 구성과 접근 권한을 관리하세요.",\n'
                                                               '      \'appearanceSection\': "화면 설정",\n'
                                                               '      \'accessSection\': "사진 접근",\n'
                                                               '      \'toolsSection\': "도구 및 지원",\n'
                                                               '      \'dataSection\': "데이터 관리",\n'
                                                               '      \'doneSubtitle\': "이 범위의 사진을 모두 확인했어요.",\n'
                                                               '      \'swipeSideHint\': "왼쪽으로 놓기 · 삭제 후보 / 오른쪽 · '
                                                               '보존",\n'
                                                               '      \'trashEmptySubtitle\': "왼쪽으로 분류한 사진이 여기에 '
                                                               '표시됩니다.",\n'
                                                               "      'analysisThumbnail': '썸네일·메타데이터 분석 중',\n"
                                                               "      'analysisExact': '로컬 원본 중복 확인 중',\n"
                                                               "      'analysisGroup': '유사·중복 그룹 생성 중',\n"
                                                               "      'analysisStopping': '안전하게 중단 중…',\n"
                                                               "      'staleCandidates': '선택한 사진이 변경되었습니다. 다시 확인해 "
                                                               "주세요.',\n"
                                                               "      'adPrivacyUnavailable': '현재 표시할 광고 개인정보 양식이 "
                                                               "없습니다.',\n"
                                                               "      'donationPending': '스토어에서 결제를 처리 중입니다.',\n"
                                                               "      'donationCanceled': '결제가 취소되었습니다.',\n"
                                                               "      'photoAlbums': '사진 앨범',\n"
                                                               "      'videoAlbums': '동영상 앨범',\n"
                                                               "      'loaded': '불러옴',\n"
                                                               '\n'
                                                               "      'resumeSession': '최근 정리 이어서',\n"
                                                               '      "analysis": "사진 자동 분석",\n'
                                                               '      "analysisSummary": "중복 · 유사 · 흐릿한 사진",\n'
                                                               '      "analysisNotice":\n'
                                                               '          "분석 결과는 참고용입니다. 야간·배경 흐림 사진은 오분류될 수 있습니다. 삭제 '
                                                               '전 직접 확인하세요.",\n'
                                                               '      "skipped": "건너뜀",\n'
                                                               '      "exactScan": "원본 중복 검사 포함",\n'
                                                               '      "exactNotice":\n'
                                                               '          "로컬 원본을 읽어 SHA-256으로 비교합니다. 대량 사진은 시간·배터리·임시 '
                                                               '공간을 사용합니다. iCloud 원본은 다운로드하지 않습니다.",\n'
                                                               '      "pauseAnalysis": "분석 중단",\n'
                                                               '      "startAnalysis": "사진 분석 시작",\n'
                                                               '      "analysisPaused": "중단됨 · 다음 실행에서 이어서 분석",\n'
                                                               '      "analysisDone": "분석 완료",\n'
                                                               '      "similarDistance": "유사도 허용 차이",\n'
                                                               '      "blurThreshold": "흐림 민감도",\n'
                                                               '      "duplicate": "중복 사진",\n'
                                                               '      "similar": "유사 사진",\n'
                                                               '      "blurry": "흐릿한 사진",\n'
                                                               '      "screenshots": "스크린샷",\n'
                                                               '      "largeVideos": "100 MB 이상 동영상",\n'
                                                               '      "unreviewed": "아직 정리하지 않음",\n'
                                                               '      "kept": "보관됨",\n'
                                                               '      "pendingDeletion": "삭제 후보",\n'
                                                               '      "deleted": "삭제 완료",\n'
                                                               '      "selectExtras": "불러온 항목 중 추천 외 선택",\n'
                                                               '      "recommended": "보관 추천",\n'
                                                               '      "addCandidates": "삭제 후보 추가",\n'
                                                               '      "adPrivacy": "광고 개인정보 선택",\n'
                                                               '      "statistics": "삭제 통계",\n'
                                                               '      "donationTitle": "SwipeClean 후원하기",\n'
                                                               '      "donationShortDescription": "원하는 금액으로 일회성 후원",\n'
                                                               '      "donationDescription":\n'
                                                               '          "SwipeClean은 무료로 이용할 수 있습니다. 앱이 도움이 되었다면 원하는 '
                                                               '금액으로 개발을 후원해 주세요.",\n'
                                                               '      "donationDisclaimer": "자발적인 일회성 후원입니다. 기능 잠금 해제나 '
                                                               '앱 동작 변경은 없습니다.",\n'
                                                               '      "donationRestore": "이전 후원 복원",\n'
                                                               '      "donationNotConfigured": "아직 후원 상품이 준비되지 '
                                                               '않았습니다.",\n'
                                                               '      "donationStoreUnavailable": "현재 스토어에 연결할 수 '
                                                               '없습니다.",\n'
                                                               '      "donationProductsNotFound": "후원 상품을 불러오지 '
                                                               '못했습니다.",\n'
                                                               '      "donationError": "후원을 완료하지 못했습니다. 잠시 후 다시 시도해 '
                                                               '주세요.",\n'
                                                               '      "donationThankYou": "SwipeClean을 후원해 주셔서 '
                                                               '감사합니다!",\n'
                                                               '      "donationRestoreStarted": "이전 후원을 확인하고 있습니다…",\n'
                                                               '      "daily": "일별",\n'
                                                               '      "weekly": "주별",\n'
                                                               '      "monthly": "월별",\n'
                                                               '      "privacyDetails":\n'
                                                               '          "사진과 분석 결과는 기기 내부에 저장되며 외부 AI나 서버로 전송하지 '
                                                               '않습니다. 앱 화면 하단에 배너 광고가 표시되며, Google 광고 SDK가 동의 설정에 따라 '
                                                               '네트워크와 기기 정보를 처리할 수 있습니다. 광고에 사진·위치·EXIF를 제공하지 않습니다. 앱 '
                                                               '삭제 시 로컬 기록이 제거됩니다.",\n'
                                                               '      "terms": "이용 안내",\n'
                                                               '      "termsText":\n'
                                                               '          "분석은 참고 정보이며 사진 삭제 결정은 사용자가 합니다. OS 휴지통 정책에 '
                                                               '따라 즉시 공간이 확보되지 않을 수 있습니다. 출시 전 운영자 정보와 고객지원 연락처가 포함된 '
                                                               '정식 약관을 제공할 예정입니다.",\n'
                                                               "      'measureSize': '용량 계산 (시간이 걸릴 수 있음)',\n"
                                                               "      'home': '홈',\n"
                                                               "      'clean': '정리',\n"
                                                               "      'trash': '삭제 후보',\n"
                                                               "      'settings': '설정',\n"
                                                               "      'start': '사진 정리 시작',\n"
                                                               "      'chooseMedia': '정리할 항목을 선택하세요',\n"
                                                               "      'access': '사진 접근 허용',\n"
                                                               "      'permission': '사진을 정리하려면 라이브러리 접근이 필요합니다. 사진은 기기 "
                                                               "안에서만 처리합니다.',\n"
                                                               "      'limited': '선택한 사진만 접근 가능',\n"
                                                               "      'manage': '접근 권한 관리',\n"
                                                               "      'empty': '표시할 사진이 없습니다',\n"
                                                               "      'loading': '사진 목록 동기화 중',\n"
                                                               "      'loadError': '목록을 불러오지 못했습니다. 다시 시도해 주세요.',\n"
                                                               "      'retry': '다시 시도',\n"
                                                               "      'all': '전체 사진·동영상',\n"
                                                               "      'keep': '보존',\n"
                                                               "      'favorite': '즐겨찾기',\n"
                                                               "      'undo': '되돌리기',\n"
                                                               "      'delete': '선택 항목 삭제',\n"
                                                               "      'cancel': '취소',\n"
                                                               "      'confirm': '계속',\n"
                                                               "      'warning':\n"
                                                               "          '선택한 후보만 OS 삭제 확인 절차로 전달합니다. 최근 삭제된 항목 또는 "
                                                               "휴지통에 보관될 수 있어 저장 공간이 즉시 확보되지 않을 수 있습니다.',\n"
                                                               "      'result': '삭제 결과',\n"
                                                               "      'success': '삭제 완료',\n"
                                                               "      'failed': '취소 또는 실패',\n"
                                                               "      'unknown': '용량 확인 불가',\n"
                                                               "      'remaining': '남은 항목',\n"
                                                               "      'reviewed': '정리 완료',\n"
                                                               "      'photos': '사진',\n"
                                                               "      'videos': '동영상',\n"
                                                               "      'pending': '삭제 후보',\n"
                                                               "      'theme': '테마',\n"
                                                               "      'system': '시스템 설정',\n"
                                                               "      'light': '라이트',\n"
                                                               "      'dark': '다크',\n"
                                                               "      'language': '언어',\n"
                                                               "      'reset': '정리 기록 초기화',\n"
                                                               "      'resetWarning': '분류와 정리 기록을 초기화할까요? 실제 사진은 삭제하지 "
                                                               "않습니다.',\n"
                                                               "      'cache': '분석 캐시 삭제',\n"
                                                               "      'privacy': '개인정보 처리 안내',\n"
                                                               "      'privacyText':\n"
                                                               "          '사진과 동영상은 기기 내부에서 처리합니다. 하단 광고가 표시되며 계정이나 사진 "
                                                               "분석 서버는 사용하지 않습니다. 사진 삭제에는 사용자 확인이 필요합니다.',\n"
                                                               "      'version': '버전',\n"
                                                               "      'preview': '미리보기',\n"
                                                               "      'unavailable': '사진에 접근할 수 없거나 iCloud에 저장되어 "
                                                               "있습니다',\n"
                                                               "      'download': '이 항목을 iCloud에서 불러오기',\n"
                                                               "      'albums': '앨범별',\n"
                                                               "      'months': '월별',\n"
                                                               "      'storage': '기기 저장 공간',\n"
                                                               "      'available': '사용 가능',\n"
                                                               "      'selected': '선택됨',\n"
                                                               "      'remove': '후보에서 제거',\n"
                                                               "      'selectAll': '불러온 항목 전체 선택',\n"
                                                               "      'clear': '전체 선택 해제',\n"
                                                               "      'more': '더 불러오기',\n"
                                                               "      'history': '최근 삭제 기록',\n"
                                                               "      'noHistory': '삭제 기록이 없습니다',\n"
                                                               "      'year': '연도',\n"
                                                               "      'done': '정리가 완료되었습니다',\n"
                                                               "      'hint': '왼쪽에서 놓기: 삭제 후보 · 오른쪽: 보존 · 별 버튼: "
                                                               "즐겨찾기',\n"
                                                               "      'bytesNotice': '확인되지 않은 용량이 포함될 수 있습니다. 실제 확보된 "
                                                               "공간이 아닙니다.',\n"
                                                               "      'error': '작업을 완료하지 못했습니다. 삭제 후보는 유지됩니다.',\n"
                                                               "      'saved': '저장했습니다',\n"
                                                               "      'play': '재생 / 일시 정지',\n"
                                                               '    },\n'
                                                               "    'ja': {\n"
                                                               '      \'analysisPartialGrouping\': "分析済み写真の結果を整理中…",\n'
                                                               "      'analysisPartialDone': "
                                                               '"分析を停止しました・途中結果を確認できます",\n'
                                                               '      \'analysisResults\': "分析結果",\n'
                                                               "      'analysisPartialNotice': "
                                                               '"現時点の結果です。未分析の項目は含まれない場合があります。",\n'
                                                               '      \'analyzedItems\': "分析済み",\n'
                                                               '      \'analysisGroups\': "グループ",\n'
                                                               '      \'analysisItems\': "件",\n'
                                                               '      \'resumeAnalysis\': "分析を再開",\n'
                                                               '      \'sortOrder\': "並び順",\n'
                                                               '      \'sortNewest\': "新しい順",\n'
                                                               '      \'sortOldest\': "古い順",\n'
                                                               '      \'sortLargest\': "確認済み容量が大きい順",\n'
                                                               '      \'sortMixed\': "混合順",\n'
                                                               "      'savedMediaNotice': "
                                                               '"写真をタップして確認できます。星はアプリ内のお気に入りを切り替え、再整理すると星も解除されます。",\n'
                                                               '      \'unfavorite\': "お気に入りを解除",\n'
                                                               '      \'reviewAgain\': "再整理（星を解除）",\n'
                                                               '      \'batchLimit\': "一度に最大500件",\n'
                                                               '      \'selectBatch\': "一括選択",\n'
                                                               "      'favoriteDeleteWarning': "
                                                               '"お気に入りが含まれています。削除前に再確認してください。",\n'
                                                               '      \'comparePhotos\': "写真を比較",\n'
                                                               "      'compareNotice': "
                                                               '"読み込み済みの2枚を選択して拡大できます。選択しても確認リストに追加するだけです。",\n'
                                                               '      \'selectForReview\': "確認対象に選択",\n'
                                                               '      \'selectedSize\': "選択項目の容量を計算（最大10件ずつ）",\n'
                                                               "      'sizeCalculated': "
                                                               '"容量を更新しました。不明な項目が残る場合があります。",\n'
                                                               '      \'homeHeading\': "写真をすっきり、\\n思い出はそのまま",\n'
                                                               '      \'homeSubheading\': "大切な瞬間だけを残しましょう。",\n'
                                                               '      \'reviewProgress\': "整理の進み具合",\n'
                                                               '      \'libraryOverview\': "ライブラリ",\n'
                                                               '      \'cleanHeading\': "写真を整理しよう",\n'
                                                               '      \'cleanSubheading\': "月別・アルバム別に整理できます。",\n'
                                                               '      \'settingsHeading\': "自分好みに設定",\n'
                                                               '      \'settingsSubheading\': "表示やアクセス権限を管理します。",\n'
                                                               '      \'appearanceSection\': "表示設定",\n'
                                                               '      \'accessSection\': "写真へのアクセス",\n'
                                                               '      \'toolsSection\': "ツールとサポート",\n'
                                                               '      \'dataSection\': "データ管理",\n'
                                                               '      \'doneSubtitle\': "この範囲の写真をすべて確認しました。",\n'
                                                               '      \'swipeSideHint\': "左側で離す：削除候補 / 右側：保存",\n'
                                                               "      'trashEmptySubtitle': "
                                                               '"左にスワイプした写真がここに表示されます。",\n'
                                                               "      'analysisThumbnail': 'サムネイル・メタデータを分析中',\n"
                                                               "      'analysisExact': 'ローカルの元ファイルを比較中',\n"
                                                               "      'analysisGroup': '類似・重複グループを作成中',\n"
                                                               "      'analysisStopping': '安全に停止中…',\n"
                                                               "      'staleCandidates': "
                                                               "'選択した写真が変更されました。もう一度確認してください。',\n"
                                                               "      'adPrivacyUnavailable': "
                                                               "'現在表示できる広告プライバシーフォームはありません。',\n"
                                                               "      'donationPending': 'ストアで購入を処理しています。',\n"
                                                               "      'donationCanceled': '購入がキャンセルされました。',\n"
                                                               "      'photoAlbums': '写真アルバム',\n"
                                                               "      'videoAlbums': '動画アルバム',\n"
                                                               "      'loaded': '件を読み込み',\n"
                                                               '\n'
                                                               "      'resumeSession': '前回の整理を続ける',\n"
                                                               '      "analysis": "写真の自動分析",\n'
                                                               '      "analysisSummary": "重複・類似・ぼやけた写真",\n'
                                                               '      "analysisNotice": '
                                                               '"分析は参考情報です。夜景や背景ぼけは誤判定される場合があります。削除前に確認してください。",\n'
                                                               '      "skipped": "スキップ",\n'
                                                               '      "exactScan": "元ファイルの重複も検査",\n'
                                                               '      "exactNotice":\n'
                                                               '          '
                                                               '"ローカルの元ファイルをSHA-256で比較します。時間・電池・一時容量を使用します。iCloudはダウンロードしません。",\n'
                                                               '      "pauseAnalysis": "分析を停止",\n'
                                                               '      "startAnalysis": "写真の分析を開始",\n'
                                                               '      "analysisPaused": "停止済み・次回に続行",\n'
                                                               '      "analysisDone": "分析完了",\n'
                                                               '      "similarDistance": "類似度の許容差",\n'
                                                               '      "blurThreshold": "ぼけの感度",\n'
                                                               '      "duplicate": "重複写真",\n'
                                                               '      "similar": "類似写真",\n'
                                                               '      "blurry": "ぼやけた写真",\n'
                                                               '      "screenshots": "スクリーンショット",\n'
                                                               '      "largeVideos": "100 MB以上の動画",\n'
                                                               '      "unreviewed": "未整理",\n'
                                                               '      "kept": "保存済み",\n'
                                                               '      "pendingDeletion": "削除候補",\n'
                                                               '      "deleted": "削除済み",\n'
                                                               '      "selectExtras": "読み込み済みの推奨以外を選択",\n'
                                                               '      "recommended": "保存を推奨",\n'
                                                               '      "addCandidates": "削除候補に追加",\n'
                                                               '      "adPrivacy": "広告プライバシー設定",\n'
                                                               '      "statistics": "削除統計",\n'
                                                               '      "donationTitle": "SwipeCleanを応援",\n'
                                                               '      "donationShortDescription": "任意の金額で一回限りの支援",\n'
                                                               '      "donationDescription": '
                                                               '"SwipeCleanは無料で利用できます。お役に立てた場合は、任意の金額で開発をご支援ください。",\n'
                                                               '      "donationDisclaimer": '
                                                               '"任意の一回限りの購入です。機能の解除やアプリの動作変更はありません。",\n'
                                                               '      "donationRestore": "以前の購入を復元",\n'
                                                               '      "donationNotConfigured": "支援商品はまだ利用できません。",\n'
                                                               '      "donationStoreUnavailable": "現在ストアに接続できません。",\n'
                                                               '      "donationProductsNotFound": "支援商品を読み込めませんでした。",\n'
                                                               '      "donationError": "購入を完了できませんでした。もう一度お試しください。",\n'
                                                               '      "donationThankYou": '
                                                               '"SwipeCleanへのご支援ありがとうございます！",\n'
                                                               '      "donationRestoreStarted": "以前のご支援を確認しています…",\n'
                                                               '      "daily": "日別",\n'
                                                               '      "weekly": "週別",\n'
                                                               '      "monthly": "月別",\n'
                                                               '      "privacyDetails":\n'
                                                               '          '
                                                               '"写真と分析結果は端末内に保存され、外部AIやサーバーに送信しません。画面下部にバナー広告を表示します。Google広告SDKは同意設定に従ってネットワークや端末情報を処理する場合があります。写真・位置・EXIFは広告に提供しません。アプリ削除でローカル履歴が消去されます。",\n'
                                                               '      "terms": "利用案内",\n'
                                                               '      "termsText":\n'
                                                               '          '
                                                               '"分析は参考情報です。削除は利用者が決めます。OSのゴミ箱により空き容量がすぐ増えない場合があります。公開前に運営者・連絡先を含む正式な規約を提供します。",\n'
                                                               "      'measureSize': '容量を計算（時間がかかる場合があります）',\n"
                                                               "      'home': 'ホーム',\n"
                                                               "      'clean': '整理',\n"
                                                               "      'trash': '削除候補',\n"
                                                               "      'settings': '設定',\n"
                                                               "      'start': '写真を整理',\n"
                                                               "      'chooseMedia': '整理する項目を選択してください',\n"
                                                               "      'access': '写真へのアクセスを許可',\n"
                                                               "      'permission': "
                                                               "'整理するには写真へのアクセスが必要です。写真は端末内で処理します。',\n"
                                                               "      'limited': '選択した写真のみアクセス可能',\n"
                                                               "      'manage': 'アクセス権限を管理',\n"
                                                               "      'empty': '表示する写真がありません',\n"
                                                               "      'loading': 'ライブラリを同期中',\n"
                                                               "      'loadError': '読み込めませんでした。再試行してください。',\n"
                                                               "      'retry': '再試行',\n"
                                                               "      'all': 'すべての写真・動画',\n"
                                                               "      'keep': '保存',\n"
                                                               "      'favorite': 'お気に入り',\n"
                                                               "      'undo': '元に戻す',\n"
                                                               "      'delete': '選択項目を削除',\n"
                                                               "      'cancel': 'キャンセル',\n"
                                                               "      'confirm': '続ける',\n"
                                                               "      'warning': "
                                                               "'選択した候補のみシステムの削除確認に送ります。最近削除した項目やゴミ箱に保存され、空き容量がすぐ増えない場合があります。',\n"
                                                               "      'result': '削除結果',\n"
                                                               "      'success': '削除完了',\n"
                                                               "      'failed': 'キャンセルまたは失敗',\n"
                                                               "      'unknown': '容量不明',\n"
                                                               "      'remaining': '残り',\n"
                                                               "      'reviewed': '整理済み',\n"
                                                               "      'photos': '写真',\n"
                                                               "      'videos': '動画',\n"
                                                               "      'pending': '削除候補',\n"
                                                               "      'theme': 'テーマ',\n"
                                                               "      'system': 'システム',\n"
                                                               "      'light': 'ライト',\n"
                                                               "      'dark': 'ダーク',\n"
                                                               "      'language': '言語',\n"
                                                               "      'reset': '整理履歴をリセット',\n"
                                                               "      'resetWarning': "
                                                               "'分類と履歴をリセットしますか？実際の写真は削除されません。',\n"
                                                               "      'cache': '分析キャッシュを削除',\n"
                                                               "      'privacy': 'プライバシー',\n"
                                                               "      'privacyText':\n"
                                                               '          '
                                                               "'写真と動画は端末内で処理します。バナー広告を表示しますが、アカウントや写真分析サーバーは使用しません。削除には確認が必要です。',\n"
                                                               "      'version': 'バージョン',\n"
                                                               "      'preview': 'プレビュー',\n"
                                                               "      'unavailable': 'アクセスできないかiCloudに保存されています',\n"
                                                               "      'download': 'この項目をiCloudから読み込む',\n"
                                                               "      'albums': 'アルバム',\n"
                                                               "      'months': '月別',\n"
                                                               "      'storage': '端末ストレージ',\n"
                                                               "      'available': '空き容量',\n"
                                                               "      'selected': '選択済み',\n"
                                                               "      'remove': '候補から除外',\n"
                                                               "      'selectAll': '読み込み済みをすべて選択',\n"
                                                               "      'clear': '選択を解除',\n"
                                                               "      'more': 'さらに読み込む',\n"
                                                               "      'history': '最近の削除履歴',\n"
                                                               "      'noHistory': '削除履歴はありません',\n"
                                                               "      'year': '年',\n"
                                                               "      'done': '整理が完了しました',\n"
                                                               "      'hint': '左側で離す：削除候補・右側：保存・星：お気に入り',\n"
                                                               "      'bytesNotice': "
                                                               "'不明な容量を含む場合があります。実際に空いた容量ではありません。',\n"
                                                               "      'error': '操作に失敗しました。削除候補は保持されます。',\n"
                                                               "      'saved': '保存しました',\n"
                                                               "      'play': '再生 / 一時停止',\n"
                                                               '    },\n'
                                                               '  };\n'
                                                               '}\n'},
 'test/partial_analysis_test.dart': {'before': [None],
                                     'source': "import 'package:flutter_test/flutter_test.dart';\n"
                                               "import 'package:sqflite_common_ffi/sqflite_ffi.dart';\n"
                                               'import '
                                               "'package:swipe_clean/app/core/services/analysis/analysis_queries.dart';\n"
                                               'import '
                                               "'package:swipe_clean/app/core/services/analysis/local_analysis_service.dart';\n"
                                               "import 'package:swipe_clean/app/data/database/app_database.dart';\n"
                                               'import '
                                               "'package:swipe_clean/app/data/repositories/cleanup_repository.dart';\n"
                                               '\n'
                                               '/// 실제 사진 열기 없이 각 분석 항목이 DB에 저장된 후의 중단 흐름을 시험한다.\n'
                                               'class _FakeAnalysis extends LocalAnalysisService {\n'
                                               '  _FakeAnalysis(super.repository);\n'
                                               '  final inspected = <String>[];\n'
                                               '  int? stopAt;\n'
                                               '  bool backgroundStop = false;\n'
                                               '  bool stopInExact = false;\n'
                                               '\n'
                                               '  @override\n'
                                               '  Future<bool> hasAnalysisAccess() async => true;\n'
                                               '\n'
                                               '  @override\n'
                                               '  Future<void> analyzeOne(Map<String, Object?> row) async {\n'
                                               "    final id = row['id'] as String;\n"
                                               "    await repository.db.insert('analysis_features', {\n"
                                               "      'id': id, 'modified': row['modified'], 'version': 2,\n"
                                               "      'hash': '0123456789abcdef', 'sharpness': 10.0,\n"
                                               "      'exposure': 128.0, 'screenshot': id == 'a' ? 1 : 0,\n"
                                               '    });\n'
                                               '    inspected.add(id);\n'
                                               '    if (inspected.length == stopAt) {\n'
                                               '      if (backgroundStop) {\n'
                                               '        cancel();\n'
                                               '      } else {\n'
                                               '        stopAndPublish();\n'
                                               '      }\n'
                                               '    }\n'
                                               '  }\n'
                                               '\n'
                                               '  @override\n'
                                               '  Future<void> exactDuplicates() async {\n'
                                               '    if (!stopInExact) return;\n'
                                               '    await repository.db.rawUpdate(\n'
                                               '      "UPDATE analysis_features SET sha=\'synthetic-digest\' WHERE id '
                                               'IN (\'a\',\'b\')",\n'
                                               '    );\n'
                                               '    stopAndPublish();\n'
                                               '  }\n'
                                               '}\n'
                                               '\n'
                                               'void main() {\n'
                                               '  TestWidgetsFlutterBinding.ensureInitialized();\n'
                                               '  sqfliteFfiInit();\n'
                                               '  databaseFactory = databaseFactoryFfi;\n'
                                               '  late AppDatabase database;\n'
                                               '  late _FakeAnalysis service;\n'
                                               '  late AnalysisQueries queries;\n'
                                               '\n'
                                               '  setUp(() async {\n'
                                               '    database = await AppDatabase.open(path: inMemoryDatabasePath);\n'
                                               '    service = _FakeAnalysis(CleanupRepository(database));\n'
                                               '    queries = AnalysisQueries(database.db);\n'
                                               "    for (final id in ['a', 'b', 'c', 'd']) {\n"
                                               "      await database.db.insert('media_assets', {\n"
                                               "        'id': id, 'type': 1, 'created': 1, 'modified': 1,\n"
                                               "        'width': 100, 'height': 100, 'duration': 0,\n"
                                               '      });\n'
                                               '    }\n'
                                               '  });\n'
                                               '  tearDown(() async => database.db.close());\n'
                                               '\n'
                                               "  test('수동 중단은 저장된 사진의 유사 그룹을 공개하고 다음 실행에서 캐시를 재사용한다', () async {\n"
                                               '    service.stopAt = 2;\n'
                                               '    await service.run();\n'
                                               "    expect(service.inspected, ['a', 'b']);\n"
                                               '    expect(service.running.value, isFalse);\n'
                                               "    expect(service.message.value, 'analysisPartialDone');\n"
                                               '    final partial = await queries.summary();\n'
                                               "    expect(partial['analyzed'], 2);\n"
                                               "    expect(partial['total'], 4);\n"
                                               "    expect(partial['similar'], 1);\n"
                                               "    expect(partial['duplicate'], 0);\n"
                                               "    expect(partial['blurry'], 2);\n"
                                               "    expect(partial['screenshots'], 1);\n"
                                               "    expect((await queries.groups('similar')).single['total'], 2);\n"
                                               '\n'
                                               '    service.stopAt = null;\n'
                                               '    await service.run();\n'
                                               "    expect(service.inspected, ['a', 'b', 'c', 'd']);\n"
                                               "    expect((await queries.summary())['analyzed'], 4);\n"
                                               "    expect((await queries.groups('similar')).single['total'], 4);\n"
                                               '  });\n'
                                               '\n'
                                               "  test('앱 백그라운드 중단은 새 그룹 계산을 시작하지 않는다', () async {\n"
                                               '    service.stopAt = 2;\n'
                                               '    service.backgroundStop = true;\n'
                                               '    await service.run();\n'
                                               "    expect(service.message.value, 'analysisPaused');\n"
                                               "    expect((await queries.summary())['analyzed'], 2);\n"
                                               "    expect(await queries.groups('similar'), isEmpty);\n"
                                               '  });\n'
                                               '\n'
                                               "  test('원본 중복 검사 중단도 이미 저장된 SHA의 그룹을 공개한다', () async {\n"
                                               '    service.stopInExact = true;\n'
                                               '    await service.run(exact: true);\n'
                                               "    expect(service.message.value, 'analysisPartialDone');\n"
                                               "    final group = (await queries.groups('duplicate')).single;\n"
                                               "    expect(group['total'], 2);\n"
                                               "    expect((await queries.summary())['duplicate'], 1);\n"
                                               '  });\n'
                                               '\n'
                                               "  test('현재 수정 버전과 접근 가능한 사진만 결과 건수에 반영한다', () async {\n"
                                               '    service.stopAt = 2;\n'
                                               '    await service.run();\n'
                                               "    await database.db.update('media_assets', {'visible': 0},\n"
                                               "      where: 'id=?', whereArgs: ['a']);\n"
                                               "    await database.db.update('media_assets', {'modified': 2},\n"
                                               "      where: 'id=?', whereArgs: ['b']);\n"
                                               '    final current = await queries.summary();\n'
                                               "    expect(current['analyzed'], 0);\n"
                                               "    expect(current['total'], 3);\n"
                                               "    expect(current['similar'], 0);\n"
                                               "    expect(current['blurry'], 0);\n"
                                               "    expect(current['screenshots'], 0);\n"
                                               '  });\n'
                                               '}\n'}}
DOCS = {'README.md': '### 분석 중단 후 결과 보기\n'
              '\n'
              '수동 중단 시 새 사진·원본 조회를 멈추고, 이미 저장된 분석 캐시로 중복·유사 그룹을 정리한다. 완료 후 분석한 항목 수와 카테고리별 건수를 확인할 수 있으며, 다음 분석은 기존 '
              '캐시를 재사용한다. 중복 그룹은 원본 중복 검사로 저장된 SHA가 있는 항목에 한한다. 백그라운드/앱 종료 시에는 그룹화도 중단하고 기존 결과를 유지한다. 분류 및 실제 삭제 정책은 '
              '변경하지 않는다.\n'
              '\n'
              '검증: 패치 적용/재적용, 번역 키 일치, 합성 SQLite 결과 집계를 확인했다. Flutter/Dart SDK가 없는 환경이므로 '
              '`test/partial_analysis_test.dart`와 기존 테스트, 포맷/분석/빌드 및 실기기에서 중단·재개를 별도 검증해야 한다.\n',
 'CHANGELOG.md': '### 분석 중단 후 결과 공개 보완 (2026-11-30)\n'
                 '\n'
                 '- 수동 중단 시 이미 저장된 캐시의 중복·유사 그룹을 생성하고 결과 수 및 완료 건수를 보여준다.\n'
                 '- 백그라운드 중단은 추가 그룹 작업을 시작하지 않는다. 이미 저장된 캐시는 다음 실행에서 재사용한다.\n'
                 '- 분석 버튼 문구를 일반 사용자에게 이해하기 쉬운 표현으로 변경하고 상세 설정을 접을 수 있게 했다.\n'
                 '- 합성 SQLite 및 패치 적용 테스트는 수행했다. Flutter/Dart SDK 부재로 Flutter analyze/test/빌드와 실기기 검증은 미실행이다.\n'}


def fingerprint(source):
    """Dart 포맷터의 공백/후행 쉼표 변경만 허용한다."""
    pattern = r"(?:'''[\s\S]*?'''|\"\"\"[\s\S]*?\"\"\"|'(?:\\.|[^'\\])*'|\"(?:\\.|[^\"\\])*\"|[A-Za-z_$]\w*|\d+|[^\s])"
    tokens = re.findall(pattern, source)
    tokens = [t for i, t in enumerate(tokens) if not (
        t == ',' and i + 1 < len(tokens) and tokens[i + 1] in (')', ']', '}')
    )]
    return hashlib.sha256(json.dumps(tokens, ensure_ascii=False).encode()).hexdigest()


def atomic_write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, name = tempfile.mkstemp(prefix='.partial_analysis_', dir=path.parent)
    try:
        with os.fdopen(fd, 'wb') as f:
            f.write(data)
        os.chmod(name, (path.stat().st_mode & 0o777) if path.exists() else 0o644)
        os.replace(name, path)
    finally:
        if os.path.exists(name):
            os.unlink(name)


def preflight(root):
    changes = []
    conflicts = []
    for rel, entry in FILES.items():
        path = root / rel
        if path.is_symlink() or root not in path.resolve().parents:
            conflicts.append(f'{rel}: 심볼릭 링크 또는 프로젝트 외부 경로')
            continue
        old = path.read_bytes() if path.exists() else None
        try:
            actual = fingerprint(old.decode('utf-8')) if old is not None else None
        except UnicodeError:
            conflicts.append(f'{rel}: UTF-8 소스가 아님')
            continue
        source = entry['source']
        if actual == fingerprint(source):
            continue
        if actual not in entry['before']:
            conflicts.append(f'{rel}: 예상 버전과 다름 (사용자 코드 보호)')
            continue
        changes.append((path, old, source.encode('utf-8')))
    for rel, section in DOCS.items():
        path = root / rel
        if path.is_symlink() or root not in path.resolve().parents or not path.is_file():
            conflicts.append(f'{rel}: 문서 경로를 확인할 수 없음')
            continue
        old = path.read_bytes()
        source = old.decode('utf-8')
        if section.strip() in source:
            continue
        marker = section.strip().splitlines()[0]
        if marker in source:
            conflicts.append(f'{rel}: 분석 중단 보완 문서가 이미 존재하지만 내용이 다름')
            continue
        changes.append((path, old, (source.rstrip() + '\n\n' + section.strip() + '\n').encode('utf-8')))
    return changes, conflicts


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--project', type=Path, default=Path.cwd(), help='Flutter 프로젝트 루트')
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--check', action='store_true', help='변경 없이 적용 가능한지 확인')
    mode.add_argument('--verify', action='store_true', help='변경 없이 적용 완료 상태 확인')
    args = parser.parse_args()
    root = args.project.expanduser().resolve()
    if not (root / 'pubspec.yaml').is_file() or not re.search(
        r'(?m)^name:\s*swipe_clean\s*$', (root / 'pubspec.yaml').read_text(encoding='utf-8')
    ):
        print('오류: SwipeClean Flutter 프로젝트 루트에서 실행하세요.', file=sys.stderr)
        return 1
    changes, conflicts = preflight(root)
    if conflicts:
        print('충돌 발견. 어떤 파일도 수정하지 않았습니다.', file=sys.stderr)
        print('\n'.join(conflicts), file=sys.stderr)
        return 1
    if not changes:
        print('분석 중단 결과 패치 적용 완료 상태입니다. 변경할 파일이 없습니다.')
        return 0
    if args.verify:
        print(f'분석 중단 결과 패치 미적용 파일 {len(changes)}개.', file=sys.stderr)
        return 1
    print(f'분석 중단 결과 패치 변경 예정 파일: {len(changes)}개')
    for path, old, _ in changes:
        print(f'  {"추가" if old is None else "수정"}: {path.relative_to(root)}')
    if args.check:
        print('사전 검사 통과. 파일은 수정하지 않았습니다.')
        return 0

    # 쓰기 전 변경 대상 기존 파일을 별도 폴더에 백업하고 모두 재확인한다.
    backup = Path(tempfile.mkdtemp(prefix='swipe_clean_partial_analysis_backup_', dir=root.parent))
    for path, old, _ in changes:
        if old is not None:
            dest = backup / path.relative_to(root)
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(path, dest)
        current = path.read_bytes() if path.exists() else None
        if current != old:
            print(f'충돌: 실행 중 파일이 바뀌었습니다: {path}\n백업: {backup}', file=sys.stderr)
            return 1
    applied = []
    try:
        for path, old, new in changes:
            atomic_write(path, new)
            applied.append((path, old))
        remaining, conflicts = preflight(root)
        if remaining or conflicts:
            raise RuntimeError('적용 후 검증 실패')
    except Exception as exc:
        for path, old in reversed(applied):
            if old is None:
                path.unlink(missing_ok=True)
            else:
                atomic_write(path, old)
        print(f'변경 롤백: {exc}\n백업: {backup}', file=sys.stderr)
        return 1
    print(f'분석 중단 결과 패치 적용 완료. 기존 파일 백업: {backup}')
    print('다음: dart format lib test && flutter analyze && flutter test')
    return 0


if __name__ == '__main__':
    sys.exit(main())
