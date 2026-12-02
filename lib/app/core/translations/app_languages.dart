import 'package:flutter/widgets.dart';

/// 저장 값은 언어 코드만 사용하고 실제 Locale과 GetX 키를 하나로 정규화한다.
abstract final class AppLanguages {
  static const locales = <Locale>[
    Locale('ko'),
    Locale('ja'),
    Locale('en'),
    Locale('zh', 'CN'),
    Locale('es'),
  ];

  static const names = <String, String>{
    'ko': '한국어',
    'ja': '日本語',
    'en': 'English',
    'zh': '简体中文',
    'es': 'Español',
  };

  static Locale? forCode(String? code) {
    for (final locale in locales) {
      if (code == locale.languageCode || code == locale.toString()) {
        return locale;
      }
    }
    return null;
  }

  static Locale resolve({String? saved, Locale? device}) {
    final selected = forCode(saved);
    if (selected != null) return selected;

    // 번체 중국어는 간체로 자동 치환하지 않는다. 사용자가 직접 선택할 수 있다.
    if (device?.languageCode == 'zh' &&
        (device?.scriptCode == 'Hant' ||
            (device?.scriptCode == null &&
                const {'TW', 'HK', 'MO'}.contains(device?.countryCode)))) {
      return const Locale('en');
    }
    return forCode(device?.languageCode) ?? const Locale('en');
  }
}
