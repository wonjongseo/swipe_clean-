import 'dart:convert';

import 'cleanup_repository.dart';

/// 정리 목표는 제한이 아니라 동기 부여용이다. 이미 본 사진을 다시 세지 않는다.
class RoutineRepository {
  RoutineRepository(this.repository);
  final CleanupRepository repository;

  static String dayKey(DateTime day) =>
      '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

  Future<int> goal() async {
    final value = int.tryParse(await repository.setting('dailyGoal') ?? '');
    return [10, 20, 50].contains(value) ? value! : 20;
  }

  Future<void> setGoal(int value) async {
    if (![10, 20, 50].contains(value)) return;
    await repository.setSetting('dailyGoal', '$value');
    await repository.setSetting('routineSession', '');
  }

  /// 되돌려서 미정리 상태인 항목과 접근 불가 항목은 집계하지 않는다.
  Future<int> reviewedSince(DateTime from, DateTime until) async {
    final rows = await repository.db.rawQuery('''
      SELECT COUNT(DISTINCT m.id) count FROM media_assets m
      JOIN (
        SELECT asset_id,created FROM cleanup_actions
        UNION ALL SELECT asset_id,created FROM cleanup_history
      ) events ON events.asset_id=m.id
      WHERE m.type=1 AND events.created>=? AND events.created<?
        AND ((m.visible=1 AND m.state IN ('kept','pendingDeletion'))
          OR (m.state='deleted' AND m.id IN (SELECT asset_id FROM cleanup_history)))
    ''', [from.millisecondsSinceEpoch, until.millisecondsSinceEpoch]);
    return (rows.first['count'] as num).toInt();
  }

  Future<int> weeklyGoal() async {
    final value = int.tryParse(await repository.setting('weeklyGoal') ?? '');
    return [70, 140, 350].contains(value) ? value! : 140;
  }

  Future<void> setWeeklyGoal(int value) async {
    if ([70, 140, 350].contains(value)) {
      await repository.setSetting('weeklyGoal', '$value');
    }
  }

  Future<Map<String, int>> progress(DateTime now) async {
    final day = DateTime(now.year, now.month, now.day);
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    return {
      'goal': await goal(),
      'weeklyGoal': await weeklyGoal(),
      'today': await reviewedSince(day, tomorrow),
      'week': await reviewedSince(
        DateTime(now.year, now.month, now.day - now.weekday + 1),
        tomorrow,
      ),
    };
  }

  Future<List<String>> todaySession(DateTime now) async {
    final day = dayKey(now);
    final stats = await progress(now);
    final remaining = stats['goal']! - stats['today']!;
    if (remaining <= 0) return [];
    final encoded = await repository.setting('routineSession');
    try {
      final saved = jsonDecode(encoded ?? '') as Map<String, dynamic>;
      if (saved['day'] == day && saved['goal'] == stats['goal']) {
        final ids = (saved['ids'] as List).whereType<String>().take(50).toList();
        if (ids.isNotEmpty) {
          final rows = await repository.db.query(
            'media_assets',
            columns: ['id'],
            where: "visible=1 AND type=1 AND state='unreviewed' AND id IN (${List.filled(ids.length, '?').join(',')})",
            whereArgs: ids,
            limit: remaining,
          );
          if (rows.isNotEmpty) return rows.map((r) => r['id'] as String).toList();
        }
      }
    } catch (_) {
      // 이전 설정이 없거나 손상된 경우 새 세션을 구성한다.
    }
    final rows = await repository.db.query(
      'media_assets',
      columns: ['id'],
      where: "visible=1 AND type=1 AND state='unreviewed'",
      orderBy: 'created DESC,id',
      limit: remaining,
    );
    final ids = rows.map((r) => r['id'] as String).toList();
    await repository.setSetting('routineSession', jsonEncode({
      'day': day, 'goal': stats['goal'], 'ids': ids,
    }));
    return ids;
  }

  /// 범위 선택은 사용자의 현재 접근 가능한 미정리 사진만 대상으로 한다.
  Future<List<String>> photoBatch(String mode, DateTime now, {int? since}) async {
    final args = <Object?>[];
    String condition;
    switch (mode) {
      case 'memory':
        condition = "strftime('%m-%d',created/1000,'unixepoch','localtime')=? "
            'AND created<?';
        args.add(dayKey(now).substring(5));
        args.add(DateTime(now.year).millisecondsSinceEpoch);
      case 'new':
        if (since == null) return [];
        condition = 'first_seen>?';
        args.add(since);
      default:
        return [];
    }
    final rows = await repository.db.query(
      'media_assets',
      columns: ['id'],
      where: "visible=1 AND type=1 AND state='unreviewed' AND ($condition)",
      whereArgs: args,
      orderBy: 'created DESC,id',
      limit: 500,
    );
    return rows.map((r) => r['id'] as String).toList();
  }
}
