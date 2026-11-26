import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:get/get.dart';
import 'app/bindings/app_binding.dart';
import 'app/data/database/app_database.dart';
import 'app/data/repositories/cleanup_repository.dart';
import 'app/core/translations/app_translations.dart';
import 'app/modules/home/views/shell_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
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
      locale: language == null ? null : Locale(language),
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
    locale: locale ?? Get.deviceLocale,
    fallbackLocale: const Locale('en'),
    supportedLocales: const [Locale('ko'), Locale('ja'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    themeMode: mode,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff21786a)),
      scaffoldBackgroundColor: const Color(0xfff7faf8),
    ),
    darkTheme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xff69dac0),
        brightness: Brightness.dark,
      ),
    ),
    initialBinding: AppBinding(repository),
    home: const ShellPage(),
  );
}
