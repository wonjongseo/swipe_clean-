import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

class BannerAdService {
  static const androidId = String.fromEnvironment('ADMOB_BANNER_ANDROID');
  static const iosId = String.fromEnvironment('ADMOB_BANNER_IOS');
  bool _consentReady = false;
  bool _mobileAdsInitialized = false;
  Future<bool> consent() async {
    try {
      final ready = Completer<void>();
      ConsentInformation.instance.requestConsentInfoUpdate(
        ConsentRequestParameters(),
        () => ready.complete(),
        (_) => ready.complete(),
      );
      await ready.future.timeout(const Duration(seconds: 20));
      final form = Completer<void>();
      ConsentForm.loadAndShowConsentFormIfRequired((_) {
        if (!form.isCompleted) form.complete();
      });
      await form.future.timeout(const Duration(seconds: 20));
      _consentReady = await ConsentInformation.instance.canRequestAds();
      return _consentReady;
    } catch (_) {
      return false;
    }
  }

  Future<void> privacyOptions() async {
    final done = Completer<void>();
    ConsentForm.showPrivacyOptionsForm((_) {
      if (!done.isCompleted) done.complete();
    });
    await done.future.timeout(const Duration(seconds: 20));
  }
}

class BannerAdSlot extends StatefulWidget {
  const BannerAdSlot({super.key});
  @override
  State<BannerAdSlot> createState() => _BannerAdSlotState();
}

class _BannerAdSlotState extends State<BannerAdSlot> {
  BannerAd? _ad;
  bool _loaded = false;
  bool _started = false;
  String get _unitId {
    final ios = defaultTargetPlatform == TargetPlatform.iOS;
    if (!const bool.fromEnvironment('dart.vm.product')) {
      return ios
          ? 'ca-app-pub-3940256099942544/2934735716'
          : 'ca-app-pub-3940256099942544/6300978111';
    }
    return ios ? BannerAdService.iosId : BannerAdService.androidId;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _initialize());
    }
  }

  Future<void> _initialize() async {
    if (!mounted ||
        _unitId.isEmpty ||
        ![
          TargetPlatform.iOS,
          TargetPlatform.android,
        ].contains(defaultTargetPlatform)) {
      return;
    }
    try {
      final service = Get.find<BannerAdService>();
      if (!service._mobileAdsInitialized) {
        await MobileAds.instance.initialize();
        service._mobileAdsInitialized = true;
      }
      if (!service._consentReady && !await service.consent()) return;
      final ad = BannerAd(
        adUnitId: _unitId,
        size: AdSize.banner,
        request: const AdRequest(nonPersonalizedAds: true),
        listener: BannerAdListener(
          onAdLoaded: (_) {
            if (mounted) setState(() => _loaded = true);
          },
          onAdFailedToLoad: (ad, _) {
            ad.dispose();
          },
        ),
      );
      _ad = ad;
      await ad.load();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded || _ad == null) return const SizedBox.shrink();
    return SizedBox(
      height: _ad!.size.height.toDouble(),
      width: _ad!.size.width.toDouble(),
      child: AdWidget(ad: _ad!),
    );
  }

  @override
  void dispose() {
    _ad?.dispose();
    super.dispose();
  }
}
