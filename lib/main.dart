import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'app/core/theme/swipe_theme.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:get/get.dart';
import 'app/bindings/app_binding.dart';
import 'app/core/services/ads/reward_service.dart';
import 'app/data/database/app_database.dart';
import 'app/data/repositories/cleanup_repository.dart';
import 'app/core/translations/app_languages.dart';
import 'app/core/translations/app_translations.dart';
import 'app/modules/home/views/shell_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 압축 데이터 캐시와 별도로 Flutter의 디코딩 캐시도 상한을 둔다.
  PaintingBinding.instance.imageCache.maximumSize = 32;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 32 * 1024 * 1024;
  final view = WidgetsBinding.instance.platformDispatcher.views.first;
  final logicalSize = view.physicalSize / view.devicePixelRatio;
  if (logicalSize.shortestSide < 600) {
    await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  }
  final repository = CleanupRepository(await AppDatabase.open());
  final language = await repository.setting('language');
  final theme = await repository.setting('theme');
  final mode = ThemeMode.values.firstWhere(
    (m) => m.name == theme,
    orElse: () => ThemeMode.system,
  );
  Get.put(ThemePreferences(mode));
  runApp(
    SwipeCleanApp(
      repository: repository,
      locale: AppLanguages.resolve(
        saved: language,
        device: WidgetsBinding.instance.platformDispatcher.locale,
      ),
      mode: mode,
    ),
  );
}

class SwipeCleanApp extends StatelessWidget {
  const SwipeCleanApp({
    super.key,
    required this.repository,
    this.locale,
    this.mode = ThemeMode.system,
  });
  final CleanupRepository repository;
  final Locale? locale;
  final ThemeMode mode;
  @override
  Widget build(BuildContext context) => GetMaterialApp(
    title: 'SwipeClean',
    debugShowCheckedModeBanner: false,
    translations: AppTranslations(),
    locale: locale ?? AppLanguages.resolve(device: Get.deviceLocale),
    fallbackLocale: const Locale('en'),
    supportedLocales: AppLanguages.locales,
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    themeMode: mode,
    theme: SwipeTheme.build(Brightness.light),
    darkTheme: SwipeTheme.build(Brightness.dark),
    // 한 개의 배너를 Navigator 외부에 유지해 화면 전환 시 다시 로드하지 않는다.
    builder: (context, child) => Column(
      children: [
        Expanded(child: child ?? const SizedBox.shrink()),
        const BannerAdSlot(),
      ],
    ),
    initialBinding: AppBinding(repository),
    home: const ShellPage(),
  );
}
