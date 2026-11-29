import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

/// UMP 동의 결과가 확정된 뒤만 배너를 요청한다.
class BannerAdService extends GetxService {
  static const androidId = String.fromEnvironment('ADMOB_BANNER_ANDROID');
  static const iosId = String.fromEnvironment('ADMOB_BANNER_IOS');
  final revision = 0.obs;
  final privacyRequired = false.obs;
  bool canShow = false;
  Future<bool>? _consentTask;
  Future<InitializationStatus>? _initialization;

  Future<bool> consent() => _consentTask ??= _requestConsent();

  Future<void> _refreshConsent() async {
    final info = ConsentInformation.instance;
    canShow = await info.canRequestAds();
    privacyRequired.value = await info.getPrivacyOptionsRequirementStatus() ==
        PrivacyOptionsRequirementStatus.required;
    if (canShow) {
      await (_initialization ??= MobileAds.instance.initialize());
    }
    revision.value++;
  }

  Future<bool> _requestConsent() async {
    try {
      final ready = Completer<void>();
      ConsentInformation.instance.requestConsentInfoUpdate(
        ConsentRequestParameters(),
        () { if (!ready.isCompleted) ready.complete(); },
        (_) { if (!ready.isCompleted) ready.complete(); },
      );
      await ready.future.timeout(const Duration(seconds: 30));
      final form = Completer<void>();
      ConsentForm.loadAndShowConsentFormIfRequired((_) {
        if (!form.isCompleted) form.complete();
      });
      await form.future.timeout(const Duration(minutes: 5));
      await _refreshConsent();
      return canShow;
    } catch (_) {
      canShow = false;
      revision.value++;
      return false;
    }
  }

  Future<bool> privacyOptions() async {
    await consent();
    if (!privacyRequired.value) return false;
    canShow = false;
    revision.value++;
    var success = false;
    try {
      final done = Completer<bool>();
      ConsentForm.showPrivacyOptionsForm((error) {
        if (!done.isCompleted) done.complete(error == null);
      });
      success = await done.future.timeout(const Duration(minutes: 5));
    } catch (_) {
      success = false;
    } finally {
      try {
        await _refreshConsent();
      } catch (_) {
        canShow = false;
        revision.value++;
      }
    }
    return success;
  }
}

/// Navigator 외부에 한 슬롯을 유지한다. 화면마다 다시 광고를 만들지 않는다.
class BannerAdSlot extends StatefulWidget {
  const BannerAdSlot({super.key});
  @override
  State<BannerAdSlot> createState() => _BannerAdSlotState();
}

class _BannerAdSlotState extends State<BannerAdSlot> {
  BannerAd? _ad;
  bool _loaded = false;
  Worker? _worker;
  Timer? _retry;
  int _generation = 0;
  String get _unitId {
    final ios = defaultTargetPlatform == TargetPlatform.iOS;
    if (!kReleaseMode) {
      return ios
          ? 'ca-app-pub-3940256099942544/2934735716'
          : 'ca-app-pub-3940256099942544/6300978111';
    }
    return ios ? BannerAdService.iosId : BannerAdService.androidId;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _unitId.isEmpty ||
          ![TargetPlatform.iOS, TargetPlatform.android].contains(defaultTargetPlatform) ||
          !Get.isRegistered<BannerAdService>()) return;
      final service = Get.find<BannerAdService>();
      _worker = ever(service.revision, (_) => _reload());
      if (service.canShow) _reload();
      unawaited(service.consent());
    });
  }

  void _reload() {
    if (!mounted) return;
    _generation++;
    _retry?.cancel();
    final old = _ad;
    setState(() {
      _ad = null;
      _loaded = false;
    });
    // AdWidget 제거 뒤 기존 배너를 해제한다.
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
    if (Get.find<BannerAdService>().canShow) {
      unawaited(_load(_generation));
    }
  }

  Future<void> _load(int generation) async {
    if (!mounted || generation != _generation || _ad != null ||
        !Get.find<BannerAdService>().canShow) return;
    try {
      final ad = BannerAd(
        adUnitId: _unitId,
        size: AdSize.banner,
        request: const AdRequest(nonPersonalizedAds: true),
        listener: BannerAdListener(
          onAdLoaded: (ad) {
            if (mounted && generation == _generation && identical(_ad, ad)) {
              setState(() => _loaded = true);
            }
          },
          onAdFailedToLoad: (ad, _) {
            if (identical(_ad, ad)) {
              _ad = null;
              ad.dispose();
              _scheduleRetry(generation);
            }
          },
        ),
      );
      _ad = ad;
      await ad.load();
    } catch (_) {
      if (generation != _generation || !mounted) return;
      _ad?.dispose();
      _ad = null;
      _scheduleRetry(generation);
    }
  }

  void _scheduleRetry(int generation) {
    _retry?.cancel();
    if (!mounted || generation != _generation) return;
    _retry = Timer(const Duration(seconds: 45), () => _load(generation));
  }

  @override
  Widget build(BuildContext context) {
    final ad = _ad;
    if (!_loaded || ad == null || MediaQuery.sizeOf(context).width < ad.size.width) {
      return const SizedBox.shrink();
    }
    return ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: ad.size.height.toDouble(),
          width: ad.size.width.toDouble(),
          child: AdWidget(ad: ad),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _worker?.dispose();
    _retry?.cancel();
    _ad?.dispose();
    super.dispose();
  }
}
