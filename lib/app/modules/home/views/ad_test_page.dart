import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/services/ads/ad_test_mode.dart';
import '../../../core/services/ads/deletion_interstitial_service.dart';
import '../../../core/services/ads/reward_service.dart';
import '../../../widgets/clean_ui.dart';

/// 실제 광고가 절대로 표시되지 않는 테스트 전용 진단 화면.
class AdTestPage extends StatelessWidget {
  const AdTestPage({super.key});

  Widget _status(String label, AdTestStatus status) => Obx(() {
    final phase = status.phase.value;
    final error = status.lastError.value;
    return ListTile(
      leading: Icon(switch (phase) {
        AdTestPhase.ready => Icons.check_circle_outline,
        AdTestPhase.failed => Icons.error_outline,
        AdTestPhase.loading => Icons.hourglass_top,
        AdTestPhase.showing => Icons.fullscreen,
        AdTestPhase.waiting => Icons.schedule,
      }),
      title: Text(label.tr),
      subtitle: Text([
        'adTestPhase_${phase.name}'.tr,
        if (error.isNotEmpty) error,
      ].join('\n')),
    );
  });

  @override
  Widget build(BuildContext context) {
    // 출시 기본 빌드에는 진단 화면을 노출하지 않는다.
    if (!AdTestMode.available ||
        !Get.isRegistered<BannerAdService>() ||
        !Get.isRegistered<DeletionInterstitialService>()) {
      return const SizedBox.shrink();
    }
    final banner = Get.find<BannerAdService>();
    final interstitial = Get.find<DeletionInterstitialService>();
    return Scaffold(
      appBar: AppBar(title: Text('adTestTitle'.tr)),
      body: SafeArea(
        child: ListView(
          padding: UiSpace.panel,
          children: [
            CleanPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'adTestTitle'.tr,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: UiSpace.sm),
                  Text('adTestNotice'.tr),
                ],
              ),
            ),
            const SizedBox(height: UiSpace.md),
            CleanPanel(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  _status('adTestConsent', banner.consentStatus),
                  const Divider(height: 1),
                  _status('adTestBanner', banner.bannerStatus),
                  const Divider(height: 1),
                  _status('adTestInterstitial', interstitial.testStatus),
                ],
              ),
            ),
            const SizedBox(height: UiSpace.lg),
            Obx(() {
              final phase = interstitial.testStatus.phase.value;
              return FilledButton.icon(
                onPressed: phase == AdTestPhase.ready
                    ? () async {
                        if (!await interstitial.showTestInterstitial() &&
                            context.mounted) {
                          Get.snackbar('SwipeClean', 'adTestNotReady'.tr);
                        }
                      }
                    : null,
                icon: const Icon(Icons.fullscreen),
                label: Text('adTestShow'.tr),
              );
            }),
            const SizedBox(height: UiSpace.sm),
            Obx(() {
              final phase = banner.consentStatus.phase.value;
              final bannerPhase = banner.bannerStatus.phase.value;
              final interstitialPhase = interstitial.testStatus.phase.value;
              return OutlinedButton.icon(
                onPressed: phase == AdTestPhase.loading ||
                        bannerPhase == AdTestPhase.loading ||
                        interstitialPhase == AdTestPhase.loading ||
                        interstitialPhase == AdTestPhase.showing
                    ? null
                    : () async {
                        await banner.retryConsentForTest();
                      },
                icon: const Icon(Icons.refresh),
                label: Text('adTestRetry'.tr),
              );
            }),
          ],
        ),
      ),
    );
  }
}
