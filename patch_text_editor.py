#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""SwipeClean — iOS/Android 삭제 완료 전면 광고, 최소 30분 간격.

기준: GitHub main 3b1e4f2 (Android AdMob 배너 광고 연동).
기존 소스 파일을 통째로 덮어쓰지 않고 관련 부분만 수정한다.
실행: python3 swipe_clean_deletion_interstitial_patch_v2.py --check
      python3 swipe_clean_deletion_interstitial_patch_v2.py
      python3 swipe_clean_deletion_interstitial_patch_v2.py --verify
기존 배너/OS 삭제/후원 설정 유지. 사진 삭제, 광고 요청 및 빌드는 실행하지 않는다.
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

# 새 파일 및 검토한 변경 구간. 다른 코드는 보존한다.
FILES = {'lib/app/core/services/ads/deletion_interstitial_service.dart': {'before': [None],
                                                                  'source': "import 'dart:async';\n"
                                                                            '\n'
                                                                            'import '
                                                                            "'package:flutter/foundation.dart';\n"
                                                                            'import '
                                                                            "'package:flutter/widgets.dart';\n"
                                                                            "import 'package:get/get.dart';\n"
                                                                            'import '
                                                                            "'package:google_mobile_ads/google_mobile_ads.dart';\n"
                                                                            'import '
                                                                            "'package:sqflite/sqflite.dart';\n"
                                                                            '\n'
                                                                            'import '
                                                                            "'../../../data/repositories/cleanup_repository.dart';\n"
                                                                            "import 'reward_service.dart';\n"
                                                                            '\n'
                                                                            '/// 앱을 재실행해도 실제 삭제 후 전면 광고의 최소 간격을 '
                                                                            '유지한다.\n'
                                                                            'class DeletionAdCooldown {\n'
                                                                            '  '
                                                                            'DeletionAdCooldown(this.repository);\n'
                                                                            '\n'
                                                                            '  final CleanupRepository '
                                                                            'repository;\n'
                                                                            '  static const interval = '
                                                                            'Duration(minutes: 30);\n'
                                                                            '  static const settingKey = '
                                                                            "'deletionInterstitialLastShownMs';\n"
                                                                            '\n'
                                                                            '  static bool allows({\n'
                                                                            '    required int deletedCount,\n'
                                                                            '    required DateTime now,\n'
                                                                            '    required String? lastShown,\n'
                                                                            '  }) {\n'
                                                                            '    if (deletedCount <= 0) return '
                                                                            'false;\n'
                                                                            '    if (lastShown == null) return '
                                                                            'true;\n'
                                                                            '    final last = '
                                                                            'int.tryParse(lastShown);\n'
                                                                            '    return last != null &&\n'
                                                                            '        last >= 0 &&\n'
                                                                            '        now.millisecondsSinceEpoch - '
                                                                            'last >= interval.inMilliseconds;\n'
                                                                            '  }\n'
                                                                            '\n'
                                                                            '  /// 네이티브 광고 요청 전에 예약한다. 강제 종료/중복 '
                                                                            '호출에도 보수적으로 제한한다.\n'
                                                                            '  /// 실패하거나 표시 직전 화면을 떠난 경우에도 예약을 '
                                                                            '유지한다.\n'
                                                                            '  Future<bool> reserve(int '
                                                                            'deletedCount, DateTime now) async {\n'
                                                                            '    if (deletedCount <= 0) return '
                                                                            'false;\n'
                                                                            '    return '
                                                                            'repository.db.transaction((txn) async '
                                                                            '{\n'
                                                                            '      final rows = await txn.query(\n'
                                                                            "        'app_settings',\n"
                                                                            "        columns: ['value'],\n"
                                                                            "        where: 'key = ?',\n"
                                                                            '        whereArgs: [settingKey],\n'
                                                                            '      );\n'
                                                                            '      final last = rows.isEmpty ? '
                                                                            "null : rows.first['value'] as "
                                                                            'String?;\n'
                                                                            '      if (!allows(deletedCount: '
                                                                            'deletedCount, now: now, lastShown: '
                                                                            'last)) {\n'
                                                                            '        return false;\n'
                                                                            '      }\n'
                                                                            '      await '
                                                                            "txn.insert('app_settings', {\n"
                                                                            "        'key': settingKey,\n"
                                                                            "        'value': "
                                                                            'now.millisecondsSinceEpoch.toString(),\n'
                                                                            '      }, conflictAlgorithm: '
                                                                            'ConflictAlgorithm.replace);\n'
                                                                            '      return true;\n'
                                                                            '    });\n'
                                                                            '  }\n'
                                                                            '\n'
                                                                            '  /// 실제 표시 시각으로 갱신하여 다음 광고까지 30분을 '
                                                                            '확보한다.\n'
                                                                            '  Future<void> markShown(DateTime '
                                                                            'now) => repository.setSetting(\n'
                                                                            '    settingKey,\n'
                                                                            '    '
                                                                            'now.millisecondsSinceEpoch.toString(),\n'
                                                                            '  );\n'
                                                                            '}\n'
                                                                            '\n'
                                                                            '/// UMP 동의를 공유하고, 광고 로드와 삭제 처리를 '
                                                                            '분리한다.\n'
                                                                            'class DeletionInterstitialService '
                                                                            'extends GetxService\n'
                                                                            '    with WidgetsBindingObserver {\n'
                                                                            '  '
                                                                            'DeletionInterstitialService(this.consentService, '
                                                                            'this.cooldown);\n'
                                                                            '\n'
                                                                            '  final BannerAdService '
                                                                            'consentService;\n'
                                                                            '  final DeletionAdCooldown cooldown;\n'
                                                                            '\n'
                                                                            '  static const defaultIosId = '
                                                                            "'ca-app-pub-9712392194582442/8327751305';\n"
                                                                            '  static const defaultAndroidId = '
                                                                            "'ca-app-pub-9712392194582442/3402727681';\n"
                                                                            '  static const iosId = '
                                                                            'String.fromEnvironment(\n'
                                                                            "    'ADMOB_INTERSTITIAL_IOS',\n"
                                                                            '    defaultValue: defaultIosId,\n'
                                                                            '  );\n'
                                                                            '  static const androidId = '
                                                                            'String.fromEnvironment(\n'
                                                                            "    'ADMOB_INTERSTITIAL_ANDROID',\n"
                                                                            '    defaultValue: defaultAndroidId,\n'
                                                                            '  );\n'
                                                                            '\n'
                                                                            '  static String unitIdFor(\n'
                                                                            '    TargetPlatform platform, {\n'
                                                                            '    required bool releaseMode,\n'
                                                                            '    String iosUnit = iosId,\n'
                                                                            '    String androidUnit = androidId,\n'
                                                                            '  }) {\n'
                                                                            '    switch (platform) {\n'
                                                                            '      case TargetPlatform.iOS:\n'
                                                                            '        return releaseMode\n'
                                                                            '            ? (iosUnit.trim().isEmpty '
                                                                            '? defaultIosId : iosUnit.trim())\n'
                                                                            '            : '
                                                                            "'ca-app-pub-3940256099942544/4411468910';\n"
                                                                            '      case TargetPlatform.android:\n'
                                                                            '        return releaseMode\n'
                                                                            '            ? '
                                                                            '(androidUnit.trim().isEmpty ? '
                                                                            'defaultAndroidId : '
                                                                            'androidUnit.trim())\n'
                                                                            '            : '
                                                                            "'ca-app-pub-3940256099942544/1033173712';\n"
                                                                            '      default:\n'
                                                                            "        return '';\n"
                                                                            '    }\n'
                                                                            '  }\n'
                                                                            '\n'
                                                                            '  static const _adLifetime = '
                                                                            'Duration(minutes: 50);\n'
                                                                            '  static const _transitionLimit = '
                                                                            'Duration(milliseconds: 750);\n'
                                                                            '\n'
                                                                            '  Worker? _consentWorker;\n'
                                                                            '  Timer? _timer;\n'
                                                                            '  InterstitialAd? _readyAd;\n'
                                                                            '  InterstitialAd? _presentingAd;\n'
                                                                            '  Stopwatch? _adAge;\n'
                                                                            '  int _generation = 0;\n'
                                                                            '  bool _loading = false;\n'
                                                                            '  bool _reserving = false;\n'
                                                                            '  bool _closed = false;\n'
                                                                            '\n'
                                                                            '  String get _unit => kIsWeb\n'
                                                                            "      ? ''\n"
                                                                            '      : '
                                                                            'unitIdFor(defaultTargetPlatform, '
                                                                            'releaseMode: kReleaseMode);\n'
                                                                            '\n'
                                                                            '  bool get _foreground =>\n'
                                                                            '      '
                                                                            'WidgetsBinding.instance.lifecycleState '
                                                                            '== AppLifecycleState.resumed;\n'
                                                                            '  bool get _eligible =>\n'
                                                                            '      !_closed && '
                                                                            'consentService.canShow && _foreground '
                                                                            '&& _unit.isNotEmpty;\n'
                                                                            '  bool get _fresh =>\n'
                                                                            '      _readyAd != null && '
                                                                            '(_adAge?.elapsed ?? _adLifetime) < '
                                                                            '_adLifetime;\n'
                                                                            '\n'
                                                                            '  @override\n'
                                                                            '  void onInit() {\n'
                                                                            '    super.onInit();\n'
                                                                            '    '
                                                                            'WidgetsBinding.instance.addObserver(this);\n'
                                                                            '    _consentWorker = '
                                                                            'ever(consentService.revision, (_) {\n'
                                                                            '      _invalidate();\n'
                                                                            '      _preload();\n'
                                                                            '    });\n'
                                                                            '    _preload();\n'
                                                                            '  }\n'
                                                                            '\n'
                                                                            '  @override\n'
                                                                            '  void '
                                                                            'didChangeAppLifecycleState(AppLifecycleState '
                                                                            'state) {\n'
                                                                            '    if (state == '
                                                                            'AppLifecycleState.resumed) {\n'
                                                                            '      _preload();\n'
                                                                            '    } else {\n'
                                                                            '      // 백그라운드에서는 새로운 요청이나 표시를 하지 '
                                                                            '않는다.\n'
                                                                            '      _timer?.cancel();\n'
                                                                            '    }\n'
                                                                            '  }\n'
                                                                            '\n'
                                                                            '  void _invalidate() {\n'
                                                                            '    _generation++;\n'
                                                                            '    _loading = false;\n'
                                                                            '    _timer?.cancel();\n'
                                                                            '    final old = _readyAd;\n'
                                                                            '    _readyAd = null;\n'
                                                                            '    _adAge = null;\n'
                                                                            '    if (old != null) '
                                                                            'unawaited(_disposeAd(old));\n'
                                                                            '  }\n'
                                                                            '\n'
                                                                            '  Future<void> '
                                                                            '_disposeAd(InterstitialAd ad) async '
                                                                            '{\n'
                                                                            '    try {\n'
                                                                            '      await ad.dispose();\n'
                                                                            '    } catch (_) {\n'
                                                                            '      // 광고 SDK 오류가 사진 정리에 영향을 주지 '
                                                                            '않는다.\n'
                                                                            '    }\n'
                                                                            '  }\n'
                                                                            '\n'
                                                                            '  void _schedule(Duration delay) {\n'
                                                                            '    _timer?.cancel();\n'
                                                                            '    if (_eligible) {\n'
                                                                            '      _timer = Timer(delay, '
                                                                            '_preload);\n'
                                                                            '    }\n'
                                                                            '  }\n'
                                                                            '\n'
                                                                            '  void _preload() {\n'
                                                                            '    if (!_eligible || _loading || '
                                                                            '_reserving || _presentingAd != null) '
                                                                            '{\n'
                                                                            '      return;\n'
                                                                            '    }\n'
                                                                            '    if (_fresh) {\n'
                                                                            '      _schedule(_adLifetime - '
                                                                            '_adAge!.elapsed);\n'
                                                                            '      return;\n'
                                                                            '    }\n'
                                                                            '    _invalidate();\n'
                                                                            '    final generation = _generation;\n'
                                                                            '    _loading = true;\n'
                                                                            '    unawaited(_load(generation));\n'
                                                                            '  }\n'
                                                                            '\n'
                                                                            '  Future<void> _load(int generation) '
                                                                            'async {\n'
                                                                            '    void failed() {\n'
                                                                            '      if (_closed || generation != '
                                                                            '_generation) return;\n'
                                                                            '      _loading = false;\n'
                                                                            '      _schedule(const '
                                                                            'Duration(minutes: 1));\n'
                                                                            '    }\n'
                                                                            '\n'
                                                                            '    try {\n'
                                                                            '      await InterstitialAd.load(\n'
                                                                            '        adUnitId: _unit,\n'
                                                                            '        request: const '
                                                                            'AdRequest(nonPersonalizedAds: true),\n'
                                                                            '        adLoadCallback: '
                                                                            'InterstitialAdLoadCallback(\n'
                                                                            '          onAdLoaded: (ad) {\n'
                                                                            '            if (_closed || generation '
                                                                            '!= _generation ||\n'
                                                                            '                '
                                                                            '!consentService.canShow) {\n'
                                                                            '              '
                                                                            'unawaited(_disposeAd(ad));\n'
                                                                            '              return;\n'
                                                                            '            }\n'
                                                                            '            _loading = false;\n'
                                                                            '            _readyAd = ad;\n'
                                                                            '            _adAge = '
                                                                            'Stopwatch()..start();\n'
                                                                            '            _schedule(_adLifetime);\n'
                                                                            '          },\n'
                                                                            '          onAdFailedToLoad: (_) => '
                                                                            'failed(),\n'
                                                                            '        ),\n'
                                                                            '      );\n'
                                                                            '    } catch (_) {\n'
                                                                            '      failed();\n'
                                                                            '    }\n'
                                                                            '  }\n'
                                                                            '\n'
                                                                            '  Future<void> _recordShown() async '
                                                                            '{\n'
                                                                            '    try {\n'
                                                                            '      await '
                                                                            'cooldown.markShown(DateTime.now());\n'
                                                                            '    } catch (_) {\n'
                                                                            '      // 표시 전에 저장한 예약 시각은 그대로 유지된다.\n'
                                                                            '    }\n'
                                                                            '  }\n'
                                                                            '\n'
                                                                            '  void _finish(InterstitialAd ad) {\n'
                                                                            '    if (!identical(_presentingAd, '
                                                                            'ad)) return;\n'
                                                                            '    _presentingAd = null;\n'
                                                                            '    unawaited(_disposeAd(ad));\n'
                                                                            '    _preload();\n'
                                                                            '  }\n'
                                                                            '\n'
                                                                            '  /// 삭제 결과의 완료 버튼에서만 호출한다. 준비되지 않은 '
                                                                            '광고를 기다리지 않는다.\n'
                                                                            '  /// 삭제 결과와 광고 성공 여부는 독립적이며, 나중에 지연 '
                                                                            '표시하지 않는다.\n'
                                                                            '  Future<void> showAfterDeletion({\n'
                                                                            '    required int deletedCount,\n'
                                                                            '    required bool Function() '
                                                                            'isStillAtTransition,\n'
                                                                            '  }) async {\n'
                                                                            '    if (deletedCount <= 0 || '
                                                                            '!_eligible || _reserving ||\n'
                                                                            '        _presentingAd != null || '
                                                                            '!isStillAtTransition()) {\n'
                                                                            '      return;\n'
                                                                            '    }\n'
                                                                            '    if (!_fresh) {\n'
                                                                            '      _preload();\n'
                                                                            '      return;\n'
                                                                            '    }\n'
                                                                            '    final ad = _readyAd!;\n'
                                                                            '    final age = _adAge!;\n'
                                                                            '    final generation = _generation;\n'
                                                                            '    final transition = '
                                                                            'Stopwatch()..start();\n'
                                                                            '    _reserving = true;\n'
                                                                            '    try {\n'
                                                                            '      if (!await '
                                                                            'cooldown.reserve(deletedCount, '
                                                                            'DateTime.now())) return;\n'
                                                                            '      if (!_eligible || generation != '
                                                                            '_generation ||\n'
                                                                            '          !identical(_readyAd, ad) || '
                                                                            'age.elapsed >= _adLifetime ||\n'
                                                                            '          transition.elapsed > '
                                                                            '_transitionLimit ||\n'
                                                                            '          !isStillAtTransition()) {\n'
                                                                            '        return;\n'
                                                                            '      }\n'
                                                                            '      _timer?.cancel();\n'
                                                                            '      _readyAd = null;\n'
                                                                            '      _adAge = null;\n'
                                                                            '      _presentingAd = ad;\n'
                                                                            '      ad.fullScreenContentCallback = '
                                                                            'FullScreenContentCallback<InterstitialAd>(\n'
                                                                            '        onAdShowedFullScreenContent: '
                                                                            '(_) => unawaited(_recordShown()),\n'
                                                                            '        '
                                                                            'onAdDismissedFullScreenContent: '
                                                                            '_finish,\n'
                                                                            '        '
                                                                            'onAdFailedToShowFullScreenContent: '
                                                                            '(ad, _) => _finish(ad),\n'
                                                                            '      );\n'
                                                                            '      await ad.show();\n'
                                                                            '    } catch (_) {\n'
                                                                            '      _finish(ad);\n'
                                                                            '    } finally {\n'
                                                                            '      _reserving = false;\n'
                                                                            '      _preload();\n'
                                                                            '    }\n'
                                                                            '  }\n'
                                                                            '\n'
                                                                            '  @override\n'
                                                                            '  void onClose() {\n'
                                                                            '    _closed = true;\n'
                                                                            '    _consentWorker?.dispose();\n'
                                                                            '    '
                                                                            'WidgetsBinding.instance.removeObserver(this);\n'
                                                                            '    _invalidate();\n'
                                                                            '    // 표시 중인 광고는 네이티브 종료 콜백에서 해제한다.\n'
                                                                            '    super.onClose();\n'
                                                                            '  }\n'
                                                                            '}\n'},
 'test/deletion_interstitial_test.dart': {'before': [None],
                                          'source': "import 'package:flutter/foundation.dart';\n"
                                                    "import 'package:flutter_test/flutter_test.dart';\n"
                                                    "import 'package:sqflite_common_ffi/sqflite_ffi.dart';\n"
                                                    'import '
                                                    "'package:swipe_clean/app/core/services/ads/deletion_interstitial_service.dart';\n"
                                                    'import '
                                                    "'package:swipe_clean/app/data/database/app_database.dart';\n"
                                                    'import '
                                                    "'package:swipe_clean/app/data/repositories/cleanup_repository.dart';\n"
                                                    '\n'
                                                    'void main() {\n'
                                                    '  sqfliteFfiInit();\n'
                                                    '  databaseFactory = databaseFactoryFfi;\n'
                                                    '  final now = DateTime.utc(2026, 11, 30, 12);\n'
                                                    '\n'
                                                    "  test('실제 삭제 성공만 허용하고 30분 경계를 검사한다', () {\n"
                                                    '    bool allowed(int count, DateTime time, String? previous) '
                                                    '=>\n'
                                                    '        DeletionAdCooldown.allows(\n'
                                                    '          deletedCount: count,\n'
                                                    '          now: time,\n'
                                                    '          lastShown: previous,\n'
                                                    '        );\n'
                                                    '    final previous = now.millisecondsSinceEpoch.toString();\n'
                                                    '    expect(allowed(0, now, null), isFalse);\n'
                                                    '    expect(allowed(-1, now, null), isFalse);\n'
                                                    '    expect(allowed(1, now, null), isTrue);\n'
                                                    '    expect(allowed(500, now, previous), isFalse);\n'
                                                    '    expect(\n'
                                                    '      allowed(1, now.add(const Duration(minutes: 29, seconds: '
                                                    '59)), previous),\n'
                                                    '      isFalse,\n'
                                                    '    );\n'
                                                    '    expect(allowed(1, now.add(const Duration(minutes: 30)), '
                                                    'previous), isTrue);\n'
                                                    '    expect(allowed(1, now.subtract(const Duration(minutes: '
                                                    '1)), previous), isFalse);\n'
                                                    "    expect(allowed(1, now, 'invalid'), isFalse);\n"
                                                    '  });\n'
                                                    '\n'
                                                    "  test('예약 저장은 중복 호출 및 서비스 재생성 후에도 유지된다', () async {\n"
                                                    '    final db = await AppDatabase.open(path: '
                                                    'inMemoryDatabasePath);\n'
                                                    '    addTearDown(() => db.db.close());\n'
                                                    '    final repository = CleanupRepository(db);\n'
                                                    '    final first = DeletionAdCooldown(repository);\n'
                                                    '    expect(await first.reserve(0, now), isFalse);\n'
                                                    '    expect(await '
                                                    'repository.setting(DeletionAdCooldown.settingKey), isNull);\n'
                                                    '    final attempts = await Future.wait([\n'
                                                    '      first.reserve(5, now),\n'
                                                    '      DeletionAdCooldown(repository).reserve(1, now),\n'
                                                    '    ]);\n'
                                                    '    expect(attempts.where((result) => result).length, 1);\n'
                                                    '\n'
                                                    '    final shown = now.add(const Duration(seconds: 2));\n'
                                                    '    await first.markShown(shown);\n'
                                                    '    // 새 서비스도 같은 SQLite에 저장된 표시 시각을 사용한다.\n'
                                                    '    final recreated = '
                                                    'DeletionAdCooldown(CleanupRepository(db));\n'
                                                    '    expect(await recreated.reserve(1, now.add(const '
                                                    'Duration(minutes: 30))), isFalse);\n'
                                                    '    expect(await recreated.reserve(1, shown.add(const '
                                                    'Duration(minutes: 30))), isTrue);\n'
                                                    '    await repository.reset();\n'
                                                    '    expect(await recreated.reserve(1, shown.add(const '
                                                    'Duration(minutes: 31))), isFalse);\n'
                                                    '  });\n'
                                                    '\n'
                                                    "  test('전면 광고는 출시용 플랫폼 ID와 개발용 테스트 ID를 분리한다', () {\n"
                                                    '    expect(\n'
                                                    '      '
                                                    'DeletionInterstitialService.unitIdFor(TargetPlatform.iOS, '
                                                    "releaseMode: true, iosUnit: ''),\n"
                                                    "      'ca-app-pub-9712392194582442/8327751305',\n"
                                                    '    );\n'
                                                    '    expect(\n'
                                                    '      '
                                                    'DeletionInterstitialService.unitIdFor(TargetPlatform.android, '
                                                    "releaseMode: true, androidUnit: ''),\n"
                                                    "      'ca-app-pub-9712392194582442/3402727681',\n"
                                                    '    );\n'
                                                    '    expect(\n'
                                                    '      '
                                                    'DeletionInterstitialService.unitIdFor(TargetPlatform.iOS, '
                                                    'releaseMode: false),\n'
                                                    "      'ca-app-pub-3940256099942544/4411468910',\n"
                                                    '    );\n'
                                                    '    expect(\n'
                                                    '      '
                                                    'DeletionInterstitialService.unitIdFor(TargetPlatform.android, '
                                                    'releaseMode: false),\n'
                                                    "      'ca-app-pub-3940256099942544/1033173712',\n"
                                                    '    );\n'
                                                    '    expect(\n'
                                                    '      '
                                                    'DeletionInterstitialService.unitIdFor(TargetPlatform.android, '
                                                    "releaseMode: true, androidUnit: 'other'),\n"
                                                    "      'other',\n"
                                                    '    );\n'
                                                    '    expect(\n'
                                                    '      '
                                                    'DeletionInterstitialService.unitIdFor(TargetPlatform.macOS, '
                                                    'releaseMode: true),\n'
                                                    '      isEmpty,\n'
                                                    '    );\n'
                                                    '  });\n'
                                                    '}\n'}}

EDITS = {'lib/app/bindings/app_binding.dart': [("import '../core/services/ads/reward_service.dart';",
                                        "import '../core/services/ads/reward_service.dart';\n"
                                        "import '../core/services/ads/deletion_interstitial_service.dart';"),
                                       ('Get.put(BannerAdService());',
                                        'final ads = Get.put(BannerAdService());\n'
                                        '    Get.put(DeletionInterstitialService(ads, '
                                        'DeletionAdCooldown(repository)));')],
 'lib/app/modules/trash/views/trash_page.dart': [("import '../../../data/models/media_record.dart';",
                                                  'import '
                                                  "'../../../core/services/ads/deletion_interstitial_service.dart';\n"
                                                  "import '../../../data/models/media_record.dart';"),
                                                 ('await Get.to(\n'
                                                  '        () => Scaffold(\n'
                                                  "          appBar: AppBar(title: Text('result'.tr)),\n"
                                                  '          body: Center(\n'
                                                  '            child: Padding(\n'
                                                  '              padding: const EdgeInsets.all(24),\n'
                                                  '              child: Column(\n'
                                                  '                mainAxisSize: MainAxisSize.min,\n'
                                                  '                children: [\n'
                                                  '                  const Icon(Icons.task_alt, size: 72),\n'
                                                  '                  Text(\n'
                                                  "                    '${'success'.tr}: $count',\n"
                                                  '                    style: Get.textTheme.headlineMedium,\n'
                                                  '                  ),\n'
                                                  "                  Text('${'failed'.tr}: ${candidates.length - "
                                                  "count}'),\n"
                                                  '                  const SizedBox(height: 20),\n'
                                                  "                  Text('warning'.tr),\n"
                                                  '                ],\n'
                                                  '              ),\n'
                                                  '            ),\n'
                                                  '          ),\n'
                                                  '        ),\n'
                                                  '      );',
                                                  '// 명시적으로 결과를 확인하고 완료한 경우에만 화면 전환에서 광고를 검토한다.\n'
                                                  '      final completed = await '
                                                  'Navigator.of(context).push<bool>(\n'
                                                  '        MaterialPageRoute<bool>(\n'
                                                  '          builder: (resultContext) => Scaffold(\n'
                                                  "            appBar: AppBar(title: Text('result'.tr)),\n"
                                                  '            body: Center(\n'
                                                  '              child: Padding(\n'
                                                  '                padding: const EdgeInsets.all(24),\n'
                                                  '                child: Column(\n'
                                                  '                  mainAxisSize: MainAxisSize.min,\n'
                                                  '                  children: [\n'
                                                  '                    const Icon(Icons.task_alt, size: 72),\n'
                                                  '                    Text(\n'
                                                  "                      '${'success'.tr}: $count',\n"
                                                  '                      style: Get.textTheme.headlineMedium,\n'
                                                  '                    ),\n'
                                                  "                    Text('${'failed'.tr}: ${candidates.length - "
                                                  "count}'),\n"
                                                  '                    const SizedBox(height: 20),\n'
                                                  "                    Text('warning'.tr),\n"
                                                  '                    const SizedBox(height: 24),\n'
                                                  '                    FilledButton(\n'
                                                  '                      onPressed: () {\n'
                                                  '                        if '
                                                  '(ModalRoute.of(resultContext)?.isCurrent == true) {\n'
                                                  '                          '
                                                  'Navigator.of(resultContext).pop(true);\n'
                                                  '                        }\n'
                                                  '                      },\n'
                                                  "                      child: Text('deletionFinish'.tr),\n"
                                                  '                    ),\n'
                                                  '                  ],\n'
                                                  '                ),\n'
                                                  '              ),\n'
                                                  '            ),\n'
                                                  '          ),\n'
                                                  '        ),\n'
                                                  '      );\n'
                                                  '      if (completed == true &&\n'
                                                  '          count > 0 &&\n'
                                                  '          mounted &&\n'
                                                  '          Get.isRegistered<DeletionInterstitialService>()) {\n'
                                                  '        // OS 삭제 결과가 확정된 뒤만 호출한다. 홈/설정 이동 또는 다른 화면은 제외한다.\n'
                                                  '        await '
                                                  'Get.find<DeletionInterstitialService>().showAfterDeletion(\n'
                                                  '          deletedCount: count,\n'
                                                  '          isStillAtTransition: () =>\n'
                                                  '              mounted && ModalRoute.of(context)?.isCurrent == '
                                                  'true,\n'
                                                  '        );\n'
                                                  '      }')],
 'lib/app/core/translations/app_translations.dart': [("'result': 'Deletion result',",
                                                      "'result': 'Deletion result',\n"
                                                      "      'deletionFinish': 'Done',"),
                                                     ("'result': '삭제 결과',",
                                                      "'result': '삭제 결과',\n      'deletionFinish': '완료',"),
                                                     ("'result': '削除結果',",
                                                      "'result': '削除結果',\n      'deletionFinish': '完了',")],
 'tool/check_release.py': [("(('APP_ID', '~'), ('BANNER', '/'))",
                            "(('APP_ID', '~'), ('BANNER', '/'), ('INTERSTITIAL', '/'))")]}

DOCS = {'README.md': '### 삭제 완료 전면 광고 — 최소 30분 간격 (2026-11-30)\n'
              '\n'
              '- iOS/Android의 실제 전면 광고 단위 ID를 Release 기본값으로 연결한다. 별도 Dart define 없이 동작하며 필요한 경우에만 '
              '`ADMOB_INTERSTITIAL_IOS`, `ADMOB_INTERSTITIAL_ANDROID`로 덮어쓴다. Debug/Profile은 Google 전면 광고 테스트 ID만 '
              '사용한다. 기존 앱 ID/배너 ID 및 UMP 동의 설정은 유지한다.\n'
              '- 실제 OS 삭제 결과에서 성공 건수가 1개 이상이고 사용자가 결과 화면의 완료 버튼을 누른 경우에만 다음 전면 광고를 검토한다. 뒤로 가기, 삭제 취소, 성공 0건, 단순 '
              '스와이프, 분석, 앱 시작/복귀에는 표시하지 않는다.\n'
              '- 30분은 자동 반복 시간이 아닌 최소 표시 간격이다. 첫 삭제 완료 시에는 광고가 준비되면 한 번만 표시하고, 이후 30분 이상 지난 다음 삭제 완료에서만 다시 표시한다. '
              'SQLite 설정에 표시 시각을 저장해 앱 재실행/정리 기록 초기화에도 유지한다. 앱 데이터 자체 삭제 시에는 초기화될 수 있다.\n'
              '- UMP 동의 후 광고를 미리 로드하며, 준비되지 않거나 화면이 바뀌거나 앱이 백그라운드인 경우 그대로 넘어간다. 표시 실패/중단에도 예약 시각을 보수적으로 유지해 지나치게 '
              '자주 나타나지 않도록 한다. 실제 삭제 권한/성공 처리와 광고는 독립적이다.\n'
              '- 출시 예시 및 존재하는 로컬 설정의 전면 광고 ID만 추가한다. 실제 광고는 등록/게재 상태, 네트워크 및 동의 여부에 따라 달라진다. 테스트에는 별도 샘플 사진과 테스트 '
              '광고/기기를 사용한다.\n'
              '- Python 패치 적용·재적용·충돌 방지·설정 보존, 합성 SQLite 간격 검증을 수행했다. Flutter/Dart SDK와 플랫폼 빌드 환경이 없어 dart format, '
              'flutter analyze/test, iOS/Android 빌드 및 실기기 광고 노출은 미실행이다.',
 'CHANGELOG.md': '### iOS/Android 삭제 완료 전면 광고 (2026-11-30)\n'
                 '\n'
                 '- 발급받은 양쪽 전면 광고 ID, Debug/Profile 테스트 광고, 기존 앱/배너 ID 및 UMP 동의 연동.\n'
                 '- OS 삭제 성공 후 결과 화면 완료에서만 광고 표시를 시도한다. 30분 최소 간격을 SQLite에 저장하며, 로드 실패·미동의·취소·성공 0건·백그라운드에서는 표시하지 '
                 '않는다.\n'
                 '- 실제 삭제 절차는 그대로 유지한다. 단위 테스트, 출시 설정 및 점검 항목을 추가했다.\n'
                 '- Python 패치/설정/합성 SQLite 검증은 수행했다. Flutter SDK 부재로 Flutter 분석/테스트/빌드 및 실기기 검증은 미실행이다.',
 'docs/RELEASE_CHECKLIST.md': '## 삭제 완료 전면 광고 QA\n'
                              '\n'
                              '- [x] iOS/Android 출시용 전면 광고 ID를 Dart 기본값과 출시 설정에 연결.\n'
                              '- [ ] 테스트 광고로 샘플 사진 삭제 성공 후 결과의 완료 버튼에서 최대 1회 표시되는지 확인한다.\n'
                              '- [ ] 30분 이내 반복 삭제·재실행·기록 초기화, 삭제 취소/실패, 뒤로 가기, 앱 복귀에서는 표시하지 않는지 확인한다.\n'
                              '- [ ] 30분 이상 지난 다음 삭제 성공에서 다시 표시 가능하며, 광고 미로드/네트워크 실패/UMP 철회 시 삭제와 화면 이동이 계속되는지 '
                              '확인한다.\n'
                              '- [ ] 실제 광고 단위 등록과 게재 상태, 별도 테스트 기기, AdMob 전면 광고 게재 정책을 확인한다.'}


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
    fd, name = tempfile.mkstemp(prefix='.deletion_interstitial_', dir=path.parent)
    try:
        with os.fdopen(fd, 'wb') as f:
            f.write(data)
        os.chmod(name, (path.stat().st_mode & 0o777) if path.exists() else 0o644)
        os.replace(name, path)
    finally:
        if os.path.exists(name):
            os.unlink(name)




INTERSTITIAL_IDS = {
    'ADMOB_INTERSTITIAL_IOS': 'ca-app-pub-9712392194582442/8327751305',
    'ADMOB_INTERSTITIAL_ANDROID': 'ca-app-pub-9712392194582442/3402727681',
}


def configured_files(root, changes, conflicts):
    """전면 광고 항목만 갱신하고 기존 앱/배너/후원 설정을 보존한다."""
    for rel in ('config/store.example.json', 'config/store.local.json'):
        path = root / rel
        if path.is_symlink() or root not in path.resolve().parents:
            conflicts.append(f'{rel}: 안전한 프로젝트 경로가 아님')
            continue
        if not path.exists():
            if rel != 'config/store.local.json':
                conflicts.append(f'{rel}: 설정 파일 없음')
            continue
        if not path.is_file():
            conflicts.append(f'{rel}: 설정 파일이 아님')
            continue
        try:
            old = path.read_bytes()
            values = json.loads(old.decode('utf-8'))
            if not isinstance(values, dict):
                raise ValueError('JSON 객체가 아님')
            if all(values.get(k) == v for k, v in INTERSTITIAL_IDS.items()):
                continue
            values.update(INTERSTITIAL_IDS)
            new = (json.dumps(values, ensure_ascii=False, indent=2) + '\n').encode('utf-8')
            changes.append((path, old, new))
        except (OSError, ValueError) as exc:
            conflicts.append(f'{rel}: 설정 파일 형식 또는 접근 오류 ({type(exc).__name__})')



def token_spans(source):
    """Dart 포맷터가 수정한 공백/후행 쉼표만 무시하고 원본 위치를 유지한다."""
    pattern = r"(?:'''[\s\S]*?'''|\"\"\"[\s\S]*?\"\"\"|'(?:\\.|[^'\\])*'|\"(?:\\.|[^\"\\])*\"|[A-Za-z_$]\w*|\d+|[^\s])"
    matches = list(re.finditer(pattern, source))
    return [
        (m.group(), m.start(), m.end())
        for i, m in enumerate(matches)
        if not (m.group() == ',' and i + 1 < len(matches)
                and matches[i + 1].group() in (')', ']', '}'))
    ]


def match_spans(source, fragment):
    """변경 구간이 유일한지 검사하며 소스 나머지는 변경하지 않는다."""
    target = [t[0] for t in token_spans(fragment)]
    if not target:
        return []
    tokens = token_spans(source)
    values = [t[0] for t in tokens]
    size = len(target)
    return [
        (tokens[i][1], tokens[i + size - 1][2])
        for i, value in enumerate(values)
        if value == target[0] and values[i:i+size] == target
    ]


def edited_files(root, changes, conflicts):
    for rel, replacements in EDITS.items():
        path = root / rel
        if path.is_symlink() or root not in path.resolve().parents or not path.is_file():
            conflicts.append(f'{rel}: 안전한 소스 파일 경로를 확인할 수 없음')
            continue
        try:
            old = path.read_bytes()
            source = old.decode('utf-8')
            if source.startswith('\ufeff'):
                raise ValueError('UTF-8 BOM이 있어 별도 확인이 필요합니다.')
            for index, (before, after) in enumerate(replacements, 1):
                # 먼저 변경 후 코드를 검사해 재실행/부분 적용을 지원한다.
                already = match_spans(source, after)
                if len(already) == 1:
                    continue
                if already:
                    raise ValueError(f'변경 구간 {index}: 적용된 코드가 여러 개')
                spans = match_spans(source, before)
                if len(spans) != 1:
                    raise ValueError(f'변경 구간 {index}: 일치하는 원본 코드 {len(spans)}개 (사용자 코드 보호)')
                start, end = spans[0]
                replacement = after.strip()
                if '\r\n' in source and '\n' not in source.replace('\r\n', ''):
                    replacement = replacement.replace('\n', '\r\n')
                source = source[:start] + replacement + source[end:]
            if rel.endswith('app_translations.dart'):
                if len(re.findall(r"['\"]deletionFinish['\"]\s*:", source)) != 3:
                    raise ValueError('완료 버튼 번역 키 중복 또는 누락')
            new = source.encode('utf-8')
            if old != new:
                changes.append((path, old, new))
        except (OSError, ValueError) as exc:
            conflicts.append(f'{rel}: {exc}')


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
    edited_files(root, changes, conflicts)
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
            conflicts.append(f'{rel}: 삭제 완료 전면 광고 문서가 이미 존재하지만 내용이 다름')
            continue
        changes.append((path, old, (source.rstrip() + '\n\n' + section.strip() + '\n').encode('utf-8')))
    configured_files(root, changes, conflicts)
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
        print('삭제 완료 전면 광고 적용 완료 상태입니다. 변경할 파일이 없습니다.')
        return 0
    if args.verify:
        print(f'삭제 완료 전면 광고 미적용 파일 {len(changes)}개.', file=sys.stderr)
        return 1
    print(f'삭제 완료 전면 광고 변경 예정 파일: {len(changes)}개')
    for path, old, _ in changes:
        print(f'  {"추가" if old is None else "수정"}: {path.relative_to(root)}')
    if args.check:
        print('사전 검사 통과. 파일은 수정하지 않았습니다.')
        return 0

    # 쓰기 전 변경 대상 기존 파일을 별도 폴더에 백업하고 모두 재확인한다.
    backup = Path(tempfile.mkdtemp(prefix='swipe_clean_deletion_interstitial_backup_', dir=root.parent))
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
    print(f'삭제 완료 전면 광고 적용 완료. 기존 파일 백업: {backup}')
    print('다음: dart format lib test && flutter analyze && flutter test')
    return 0


if __name__ == '__main__':
    sys.exit(main())
