import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:swipe_clean/app/core/services/ads/deletion_interstitial_service.dart';
import 'package:swipe_clean/app/data/database/app_database.dart';
import 'package:swipe_clean/app/data/repositories/cleanup_repository.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  final now = DateTime.utc(2026, 11, 30, 12);

  test('실제 삭제 성공만 허용하고 30분 경계를 검사한다', () {
    bool allowed(int count, DateTime time, String? previous) =>
        DeletionAdCooldown.allows(
          deletedCount: count,
          now: time,
          lastShown: previous,
        );
    final previous = now.millisecondsSinceEpoch.toString();
    expect(allowed(0, now, null), isFalse);
    expect(allowed(-1, now, null), isFalse);
    expect(allowed(1, now, null), isTrue);
    expect(allowed(500, now, previous), isFalse);
    expect(
      allowed(1, now.add(const Duration(minutes: 29, seconds: 59)), previous),
      isFalse,
    );
    expect(allowed(1, now.add(const Duration(minutes: 30)), previous), isTrue);
    expect(allowed(1, now.subtract(const Duration(minutes: 1)), previous), isFalse);
    expect(allowed(1, now, 'invalid'), isFalse);
  });

  test('예약 저장은 중복 호출 및 서비스 재생성 후에도 유지된다', () async {
    final db = await AppDatabase.open(path: inMemoryDatabasePath);
    addTearDown(() => db.db.close());
    final repository = CleanupRepository(db);
    final first = DeletionAdCooldown(repository);
    expect(await first.reserve(0, now), isFalse);
    expect(await repository.setting(DeletionAdCooldown.settingKey), isNull);
    final attempts = await Future.wait([
      first.reserve(5, now),
      DeletionAdCooldown(repository).reserve(1, now),
    ]);
    expect(attempts.where((result) => result).length, 1);

    final shown = now.add(const Duration(seconds: 2));
    await first.markShown(shown);
    // 새 서비스도 같은 SQLite에 저장된 표시 시각을 사용한다.
    final recreated = DeletionAdCooldown(CleanupRepository(db));
    expect(await recreated.reserve(1, now.add(const Duration(minutes: 30))), isFalse);
    expect(await recreated.reserve(1, shown.add(const Duration(minutes: 30))), isTrue);
    await repository.reset();
    expect(await recreated.reserve(1, shown.add(const Duration(minutes: 31))), isFalse);
  });

  test('전면 광고는 출시용 플랫폼 ID와 개발용 테스트 ID를 분리한다', () {
    expect(
      DeletionInterstitialService.unitIdFor(TargetPlatform.iOS, releaseMode: true, iosUnit: ''),
      'ca-app-pub-9712392194582442/8327751305',
    );
    expect(
      DeletionInterstitialService.unitIdFor(TargetPlatform.android, releaseMode: true, androidUnit: ''),
      'ca-app-pub-9712392194582442/3402727681',
    );
    expect(
      DeletionInterstitialService.unitIdFor(TargetPlatform.iOS, releaseMode: false),
      'ca-app-pub-3940256099942544/4411468910',
    );
    expect(
      DeletionInterstitialService.unitIdFor(TargetPlatform.android, releaseMode: false),
      'ca-app-pub-3940256099942544/1033173712',
    );
    expect(
      DeletionInterstitialService.unitIdFor(TargetPlatform.android, releaseMode: true, androidUnit: 'other'),
      'other',
    );
    expect(
      DeletionInterstitialService.unitIdFor(TargetPlatform.macOS, releaseMode: true),
      isEmpty,
    );
  });
}
