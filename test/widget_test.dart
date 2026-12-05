import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swipe_clean/app/core/translations/app_languages.dart';
import 'package:swipe_clean/app/core/services/media/media_service.dart';
import 'package:swipe_clean/app/core/translations/app_translations.dart';
import 'package:swipe_clean/app/data/models/media_record.dart';

class MockMediaRepository implements MediaRepository {
  int calls = 0;
  @override
  Future<List<String>> delete(List<String> ids) async {
    calls++;
    return ['a', 'a', 'unexpected'];
  }
}

void main() {
  test('명시적 확인 없이는 OS 삭제를 호출하지 않는다', () async {
    final media = MockMediaRepository();
    expect(
      await DeletionService(media).execute(['a'], confirmed: false),
      isEmpty,
    );
    expect(media.calls, 0);
  });
  test('OS 성공 항목만 중복 없이 반환한다', () async {
    final media = MockMediaRepository();
    expect(
      await DeletionService(media).execute(['a', 'b', 'a'], confirmed: true),
      ['a'],
    );
    expect(media.calls, 1);
  });
  test('빈 선택은 OS에 전달하지 않는다', () async {
    final media = MockMediaRepository();
    expect(await DeletionService(media).execute([], confirmed: true), isEmpty);
    expect(media.calls, 0);
  });
  test('즐겨찾기는 정리 상태와 독립적이다', () {
    const media = MediaRecord({
      'id': 'a',
      'state': 'pendingDeletion',
      'favorite': 1,
    });
    expect(media.favorite, isTrue);
    expect(media.state, ReviewState.pendingDeletion);
  });
  test('지원하는 다섯 언어의 번역 키가 동일하고 비어 있지 않다', () {
    final maps = AppTranslations().keys;
    expect(maps.keys.toSet(), AppLanguages.locales.map((l) => l.toString()).toSet());
    final expected = maps['en']!.keys.toSet();
    for (final locale in AppLanguages.locales) {
      final map = maps[locale.toString()]!;
      expect(map.keys.toSet(), expected, reason: locale.toString());
      expect(map.values.every((value) => value.trim().isNotEmpty), isTrue);
    }
  });

  test('localized app name and operation feedback', () {
    final maps = AppTranslations().keys;
    expect(maps['en']!['appName'], 'JgSwipeClean');
    expect(maps['ko']!['appName'], 'JgSwipeClean');
    for (final lang in ['ja', 'zh_CN', 'es']) {
      expect(maps[lang]!['appName'], 'SwipeClean');
    }
    expect(maps['ko']!['cacheCleared'], '분석 캐시를 삭제했습니다.');
    expect(maps['ko']!['historyResetDone'], '정리 기록을 초기화했습니다.');
    for (final map in maps.values) {
      expect(map['cacheCleared'], isNot(map['saved']));
      expect(map['historyResetDone'], isNot(map['saved']));
      expect(map['ocrCleared'], isNot(map['saved']));
      expect(map['cacheClearFailed'], isNot(map['cacheCleared']));
    }
  });

  test('앱 언어 저장 및 지역 변형은 지원 Locale로 정규화한다', () {
    expect(AppLanguages.resolve(saved: 'ja', device: const Locale('es', 'MX')),
        const Locale('ja'));
    expect(AppLanguages.resolve(device: const Locale('es', 'MX')),
        const Locale('es'));
    expect(AppLanguages.resolve(saved: 'zh'), const Locale('zh', 'CN'));
    expect(AppLanguages.resolve(device: const Locale('zh', 'SG')),
        const Locale('zh', 'CN'));
    expect(AppLanguages.resolve(
        device: const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant')),
        const Locale('en'));
    expect(AppLanguages.resolve(device: const Locale('zh', 'TW')),
        const Locale('en'));
    expect(AppLanguages.resolve(saved: 'invalid', device: const Locale('fr')),
        const Locale('en'));
    expect(AppLanguages.resolve(saved: 'en', device: const Locale('ko')),
        const Locale('en'));
  });
}
