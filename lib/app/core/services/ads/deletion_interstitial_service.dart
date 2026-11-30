import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:sqflite/sqflite.dart';

import '../../../data/repositories/cleanup_repository.dart';
import 'reward_service.dart';

/// 앱을 재실행해도 실제 삭제 후 전면 광고의 최소 간격을 유지한다.
class DeletionAdCooldown {
  DeletionAdCooldown(this.repository);

  final CleanupRepository repository;
  static const interval = Duration(minutes: 30);
  static const settingKey = 'deletionInterstitialLastShownMs';

  static bool allows({
    required int deletedCount,
    required DateTime now,
    required String? lastShown,
  }) {
    if (deletedCount <= 0) return false;
    if (lastShown == null) return true;
    final last = int.tryParse(lastShown);
    return last != null &&
        last >= 0 &&
        now.millisecondsSinceEpoch - last >= interval.inMilliseconds;
  }

  /// 네이티브 광고 요청 전에 예약한다. 강제 종료/중복 호출에도 보수적으로 제한한다.
  /// 실패하거나 표시 직전 화면을 떠난 경우에도 예약을 유지한다.
  Future<bool> reserve(int deletedCount, DateTime now) async {
    if (deletedCount <= 0) return false;
    return repository.db.transaction((txn) async {
      final rows = await txn.query(
        'app_settings',
        columns: ['value'],
        where: 'key = ?',
        whereArgs: [settingKey],
      );
      final last = rows.isEmpty ? null : rows.first['value'] as String?;
      if (!allows(deletedCount: deletedCount, now: now, lastShown: last)) {
        return false;
      }
      await txn.insert('app_settings', {
        'key': settingKey,
        'value': now.millisecondsSinceEpoch.toString(),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      return true;
    });
  }

  /// 실제 표시 시각으로 갱신하여 다음 광고까지 30분을 확보한다.
  Future<void> markShown(DateTime now) => repository.setSetting(
    settingKey,
    now.millisecondsSinceEpoch.toString(),
  );
}

/// UMP 동의를 공유하고, 광고 로드와 삭제 처리를 분리한다.
class DeletionInterstitialService extends GetxService
    with WidgetsBindingObserver {
  DeletionInterstitialService(this.consentService, this.cooldown);

  final BannerAdService consentService;
  final DeletionAdCooldown cooldown;

  static const defaultIosId = 'ca-app-pub-9712392194582442/8327751305';
  static const defaultAndroidId = 'ca-app-pub-9712392194582442/3402727681';
  static const iosId = String.fromEnvironment(
    'ADMOB_INTERSTITIAL_IOS',
    defaultValue: defaultIosId,
  );
  static const androidId = String.fromEnvironment(
    'ADMOB_INTERSTITIAL_ANDROID',
    defaultValue: defaultAndroidId,
  );

  static String unitIdFor(
    TargetPlatform platform, {
    required bool releaseMode,
    String iosUnit = iosId,
    String androidUnit = androidId,
  }) {
    switch (platform) {
      case TargetPlatform.iOS:
        return releaseMode
            ? (iosUnit.trim().isEmpty ? defaultIosId : iosUnit.trim())
            : 'ca-app-pub-3940256099942544/4411468910';
      case TargetPlatform.android:
        return releaseMode
            ? (androidUnit.trim().isEmpty ? defaultAndroidId : androidUnit.trim())
            : 'ca-app-pub-3940256099942544/1033173712';
      default:
        return '';
    }
  }

  static const _adLifetime = Duration(minutes: 50);
  static const _transitionLimit = Duration(milliseconds: 750);

  Worker? _consentWorker;
  Timer? _timer;
  InterstitialAd? _readyAd;
  InterstitialAd? _presentingAd;
  Stopwatch? _adAge;
  int _generation = 0;
  bool _loading = false;
  bool _reserving = false;
  bool _closed = false;

  String get _unit => kIsWeb
      ? ''
      : unitIdFor(defaultTargetPlatform, releaseMode: kReleaseMode);

  bool get _foreground =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  bool get _eligible =>
      !_closed && consentService.canShow && _foreground && _unit.isNotEmpty;
  bool get _fresh =>
      _readyAd != null && (_adAge?.elapsed ?? _adLifetime) < _adLifetime;

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    _consentWorker = ever(consentService.revision, (_) {
      _invalidate();
      _preload();
    });
    _preload();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _preload();
    } else {
      // 백그라운드에서는 새로운 요청이나 표시를 하지 않는다.
      _timer?.cancel();
    }
  }

  void _invalidate() {
    _generation++;
    _loading = false;
    _timer?.cancel();
    final old = _readyAd;
    _readyAd = null;
    _adAge = null;
    if (old != null) unawaited(_disposeAd(old));
  }

  Future<void> _disposeAd(InterstitialAd ad) async {
    try {
      await ad.dispose();
    } catch (_) {
      // 광고 SDK 오류가 사진 정리에 영향을 주지 않는다.
    }
  }

  void _schedule(Duration delay) {
    _timer?.cancel();
    if (_eligible) {
      _timer = Timer(delay, _preload);
    }
  }

  void _preload() {
    if (!_eligible || _loading || _reserving || _presentingAd != null) {
      return;
    }
    if (_fresh) {
      _schedule(_adLifetime - _adAge!.elapsed);
      return;
    }
    _invalidate();
    final generation = _generation;
    _loading = true;
    unawaited(_load(generation));
  }

  Future<void> _load(int generation) async {
    void failed() {
      if (_closed || generation != _generation) return;
      _loading = false;
      _schedule(const Duration(minutes: 1));
    }

    try {
      await InterstitialAd.load(
        adUnitId: _unit,
        request: const AdRequest(nonPersonalizedAds: true),
        adLoadCallback: InterstitialAdLoadCallback(
          onAdLoaded: (ad) {
            if (_closed || generation != _generation ||
                !consentService.canShow) {
              unawaited(_disposeAd(ad));
              return;
            }
            _loading = false;
            _readyAd = ad;
            _adAge = Stopwatch()..start();
            _schedule(_adLifetime);
          },
          onAdFailedToLoad: (_) => failed(),
        ),
      );
    } catch (_) {
      failed();
    }
  }

  Future<void> _recordShown() async {
    try {
      await cooldown.markShown(DateTime.now());
    } catch (_) {
      // 표시 전에 저장한 예약 시각은 그대로 유지된다.
    }
  }

  void _finish(InterstitialAd ad) {
    if (!identical(_presentingAd, ad)) return;
    _presentingAd = null;
    unawaited(_disposeAd(ad));
    _preload();
  }

  /// 삭제 결과의 완료 버튼에서만 호출한다. 준비되지 않은 광고를 기다리지 않는다.
  /// 삭제 결과와 광고 성공 여부는 독립적이며, 나중에 지연 표시하지 않는다.
  Future<void> showAfterDeletion({
    required int deletedCount,
    required bool Function() isStillAtTransition,
  }) async {
    if (deletedCount <= 0 || !_eligible || _reserving ||
        _presentingAd != null || !isStillAtTransition()) {
      return;
    }
    if (!_fresh) {
      _preload();
      return;
    }
    final ad = _readyAd!;
    final age = _adAge!;
    final generation = _generation;
    final transition = Stopwatch()..start();
    _reserving = true;
    try {
      if (!await cooldown.reserve(deletedCount, DateTime.now())) return;
      if (!_eligible || generation != _generation ||
          !identical(_readyAd, ad) || age.elapsed >= _adLifetime ||
          transition.elapsed > _transitionLimit ||
          !isStillAtTransition()) {
        return;
      }
      _timer?.cancel();
      _readyAd = null;
      _adAge = null;
      _presentingAd = ad;
      ad.fullScreenContentCallback = FullScreenContentCallback<InterstitialAd>(
        onAdShowedFullScreenContent: (_) => unawaited(_recordShown()),
        onAdDismissedFullScreenContent: _finish,
        onAdFailedToShowFullScreenContent: (ad, _) => _finish(ad),
      );
      await ad.show();
    } catch (_) {
      _finish(ad);
    } finally {
      _reserving = false;
      _preload();
    }
  }

  @override
  void onClose() {
    _closed = true;
    _consentWorker?.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _invalidate();
    // 표시 중인 광고는 네이티브 종료 콜백에서 해제한다.
    super.onClose();
  }
}
