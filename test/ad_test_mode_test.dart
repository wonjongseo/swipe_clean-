import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swipe_clean/app/core/services/ads/ad_test_mode.dart';
import 'package:swipe_clean/app/core/services/ads/deletion_interstitial_service.dart';
import 'package:swipe_clean/app/core/services/ads/reward_service.dart';

void main() {
  test('dedicated schemes separate test ads from hidden ads', () {
    addTearDown(() => AdTestMode.configureForScheme());
    AdTestMode.configureForScheme(testAds: true);
    expect(AdTestMode.forced, isTrue);
    expect(AdTestMode.disabled, isFalse);
    AdTestMode.configureForScheme(hideAds: true);
    expect(AdTestMode.disabled, isTrue);
    expect(AdTestMode.enabled, isFalse);
    expect(AdTestMode.available, isFalse);
  });

  test('개발 빌드는 항상 테스트, 출시 기본값은 실제 광고를 사용한다', () {
    expect(AdTestMode.enabledFor(releaseMode: false), isTrue);
    expect(AdTestMode.enabledFor(releaseMode: true), isFalse);
    expect(
      AdTestMode.enabledFor(releaseMode: true, forceTestMode: true),
      isTrue,
    );
  });

  test('명시적 테스트 모드는 출시 빌드의 실제 광고 단위도 무시한다', () {
    for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
      expect(
        BannerAdService.bannerUnitIdFor(
          platform,
          releaseMode: true,
          forceTestMode: true,
          androidUnit: 'live-android',
          iosUnit: 'live-ios',
        ),
        BannerAdService.bannerUnitIdFor(platform, releaseMode: false),
      );
      expect(
        DeletionInterstitialService.unitIdFor(
          platform,
          releaseMode: true,
          forceTestMode: true,
          androidUnit: 'live-android',
          iosUnit: 'live-ios',
        ),
        DeletionInterstitialService.unitIdFor(platform, releaseMode: false),
      );
    }
    expect(
      BannerAdService.bannerUnitIdFor(
        TargetPlatform.macOS,
        releaseMode: true,
        forceTestMode: true,
      ),
      isEmpty,
    );
    expect(
      DeletionInterstitialService.unitIdFor(
        TargetPlatform.macOS,
        releaseMode: true,
        forceTestMode: true,
      ),
      isEmpty,
    );
  });
}
