import 'package:get/get.dart';
import '../core/services/analysis/local_analysis_service.dart';
import '../core/services/ads/reward_service.dart';
import '../core/services/ads/deletion_interstitial_service.dart';
import '../core/services/purchase/donation_service.dart';
import '../data/repositories/cleanup_repository.dart';
import '../core/services/media/media_service.dart';
import '../modules/home/controllers/library_controller.dart';

class AppBinding extends Bindings {
  AppBinding(this.repository);
  final CleanupRepository repository;
  @override
  void dependencies() {
    Get.put(repository);
    final ads = Get.put(BannerAdService());
    Get.put(DeletionInterstitialService(ads, DeletionAdCooldown(repository)));
    Get.put(DonationService(repository));
    Get.put(LocalAnalysisService(repository));
    Get.lazyPut(
      () => LibraryController(
        repository,
        DeletionService(DeviceMediaRepository()),
      ),
    );
  }
}
