import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

/// 배포 기본값은 실제 광고이며, 개발/프로파일은 항상 테스트 광고를 사용한다.
class AdTestMode {
  const AdTestMode._();

  static const _defineForced = bool.fromEnvironment(
    'ADMOB_TEST_MODE',
    defaultValue: false,
  );

  static const _defineDisabled = bool.fromEnvironment('ADMOB_DISABLED');
  static const _capture = bool.fromEnvironment('STORE_SCREENSHOT_CAPTURE');
  static bool _schemeTest = false;
  static bool _schemeHidden = false;

  /// Called only by dedicated development entrypoints before app startup.
  static void configureForScheme({bool testAds = false, bool hideAds = false}) {
    _schemeTest = testAds;
    _schemeHidden = hideAds;
  }

  static bool get disabled => _defineDisabled || _capture || _schemeHidden;
  static bool get forced => _defineForced || _schemeTest;

  static bool enabledFor({
    required bool releaseMode,
    bool forceTestMode = false,
  }) => !releaseMode || forceTestMode;

  static bool get enabled =>
      !disabled && enabledFor(releaseMode: kReleaseMode, forceTestMode: forced);

  static bool get available =>
      enabled &&
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);
}

enum AdTestPhase { waiting, loading, ready, failed, showing }

/// 테스트 화면에서만 광고 상태와 최근 오류를 갱신한다.
class AdTestStatus {
  final phase = AdTestPhase.waiting.obs;
  final lastError = ''.obs;

  void update(AdTestPhase value, {String? error}) {
    if (!AdTestMode.available) return;
    phase.value = value;
    if (error != null) {
      lastError.value = error;
    } else if (value == AdTestPhase.ready || value == AdTestPhase.waiting) {
      lastError.value = '';
    }
  }
}
