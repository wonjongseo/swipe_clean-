import 'app/core/services/ads/ad_test_mode.dart';
import 'main.dart' as app;

void main() {
  AdTestMode.configureForScheme(testAds: true);
  app.main();
}
