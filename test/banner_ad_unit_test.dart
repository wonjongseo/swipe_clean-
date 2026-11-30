import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swipe_clean/app/core/services/ads/reward_service.dart';

void main() {
  test('iOS 출시 빌드는 실제 광고 ID를 사용하고 Debug/Profile은 테스트 ID를 사용한다', () {
    expect(
      BannerAdService.bannerUnitIdFor(TargetPlatform.iOS, releaseMode: true, iosUnit: ''),
      'ca-app-pub-9712392194582442/4004740796',
    );
    expect(
      BannerAdService.bannerUnitIdFor(
        TargetPlatform.iOS, releaseMode: false,
        iosUnit: 'ca-app-pub-9712392194582442/4004740796',
      ),
      'ca-app-pub-3940256099942544/2934735716',
    );
    expect(
      BannerAdService.bannerUnitIdFor(
        TargetPlatform.iOS, releaseMode: true, iosUnit: 'override-ios-id',
      ),
      'override-ios-id',
    );
  });

  test('Android 출시 기본값, 테스트 광고 및 데스크톱 요청 방지', () {
    expect(
      BannerAdService.bannerUnitIdFor(
        TargetPlatform.android, releaseMode: false, androidUnit: 'override-android-id',
      ),
      'ca-app-pub-3940256099942544/6300978111',
    );
    expect(
      BannerAdService.bannerUnitIdFor(
        TargetPlatform.android, releaseMode: true, androidUnit: 'override-android-id',
      ),
      'override-android-id',
    );
    expect(
      BannerAdService.bannerUnitIdFor(
        TargetPlatform.android, releaseMode: true, androidUnit: '',
      ),
      'ca-app-pub-9712392194582442/9240222770',
    );
    expect(
      BannerAdService.bannerUnitIdFor(
        TargetPlatform.android, releaseMode: true,
        androidUnit: '  ',
      ),
      'ca-app-pub-9712392194582442/9240222770',
    );
    expect(
      BannerAdService.bannerUnitIdFor(TargetPlatform.macOS, releaseMode: true),
      '',
    );
  });
}
