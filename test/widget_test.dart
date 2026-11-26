import 'package:flutter_test/flutter_test.dart';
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
  test('세 언어의 번역 키가 동일하다', () {
    final maps = AppTranslations().keys;
    expect(maps['ko']!.keys.toSet(), maps['en']!.keys.toSet());
    expect(maps['ja']!.keys.toSet(), maps['en']!.keys.toSet());
  });
}
