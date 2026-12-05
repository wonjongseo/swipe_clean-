import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'app/core/theme/swipe_theme.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:get/get.dart';
import 'app/bindings/app_binding.dart';
import 'app/core/services/ads/reward_service.dart';
import 'app/core/services/ads/ad_test_mode.dart';
import 'app/data/database/app_database.dart';
import 'app/data/repositories/cleanup_repository.dart';
import 'app/core/translations/app_languages.dart';
import 'app/core/translations/app_translations.dart';
import 'app/modules/home/views/shell_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // 압축 데이터 캐시와 별도로 Flutter의 디코딩 캐시도 상한을 둔다.
  PaintingBinding.instance.imageCache.maximumSize = 32;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 32 * 1024 * 1024;
  // 화면 크기가 바뀌는 폴더블에서도 시작 시의 방향 제한을 고정하지 않는다.
  runApp(const StartupGate());
}

class StartupGate extends StatefulWidget {
  const StartupGate({super.key});

  @override
  State<StartupGate> createState() => _StartupGateState();
}

class _StartupGateState extends State<StartupGate> {
  late Future<SwipeCleanApp> _startup = _initialize();

  Future<SwipeCleanApp> _initialize() async {
    // 첫 Flutter 프레임을 먼저 표시하고 초기화 실패 시 재시도를 제공한다.
    try {
      await SystemChrome.setPreferredOrientations([]);
    } catch (_) {
      // 화면 방향 설정 실패는 앱 초기화를 막지 않는다.
    }
    final repository = CleanupRepository(await AppDatabase.open());
    final language = await repository.setting('language');
    final theme = await repository.setting('theme');
    final mode = ThemeMode.values.firstWhere(
      (m) => m.name == theme,
      orElse: () => ThemeMode.system,
    );
    Get.put(ThemePreferences(mode));
    return SwipeCleanApp(
      repository: repository,
      locale: AppLanguages.resolve(
        saved: language,
        device: WidgetsBinding.instance.platformDispatcher.locale,
      ),
      mode: mode,
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<SwipeCleanApp>(
    future: _startup,
    builder: (context, snapshot) {
      if (snapshot.hasData) return snapshot.data!;
      final locale = AppLanguages.resolve(device: WidgetsBinding.instance.platformDispatcher.locale);
      final strings = AppTranslations().keys[locale.toString()] ?? AppTranslations().keys['en']!;
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: locale,
        supportedLocales: AppLanguages.locales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: SwipeTheme.build(Brightness.light),
        home: Scaffold(
          backgroundColor: SwipeTheme.forest,
          body: SafeArea(child: Center(child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.swipe_rounded, color: SwipeTheme.mint, size: 72),
              const SizedBox(height: 24),
              if (snapshot.hasError) ...[
                Padding(padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(strings['loadError']!, textAlign: TextAlign.center,
                    style: const TextStyle(color: SwipeTheme.mint))),
                const SizedBox(height: 12),
                FilledButton(onPressed: () => setState(() => _startup = _initialize()),
                  child: Text(strings['retry']!)),
              ] else const CircularProgressIndicator(color: SwipeTheme.mint),
            ],
          ))),
        ),
      );
    },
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
    onGenerateTitle: (_) => 'appName'.tr,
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
        if (!AdTestMode.disabled) const BannerAdSlot(),
      ],
    ),
    initialBinding: AppBinding(repository),
    home: const ShellPage(),
  );
}
