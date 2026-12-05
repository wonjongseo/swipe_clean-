import 'package:sqflite/sqflite.dart';
import '../database/app_database.dart';
import '../models/media_record.dart';
import '../models/media_scope.dart';

class CleanupRepository {
  CleanupRepository(AppDatabase database) : db = database.db;
  final Database db;
  Future<bool> decide(
    String id,
    ReviewState state, {
    bool favorite = false,
    int? expectedModified,
  }) async {
    if (state == ReviewState.deleted) return false;
    return db.transaction((txn) async {
      final rows = await txn.query(
        'media_assets',
        where: 'id = ? AND visible = 1 AND state != ?',
        whereArgs: [id, 'deleted'],
      );
      if (rows.isEmpty) return false;
      final old = rows.first;
      if (state == ReviewState.pendingDeletion && old['protected'] == 1) return false;
      if (expectedModified != null && old['modified'] != expectedModified) {
        return false;
      }
      if (old['state'] == state.name && (!favorite || old['favorite'] == 1)) {
        return true;
      }
      final now = DateTime.now();
      await txn.insert('review_events', {
        'asset_id': id,
        'state': state.name,
        'created': now.millisecondsSinceEpoch,
      });
      await txn.insert('cleanup_actions', {
        'asset_id': id,
        'previous_state': old['state'],
        'previous_favorite': old['favorite'],
        'created': DateTime.now().millisecondsSinceEpoch,
      });
      await txn.update(
        'media_assets',
        {'state': state.name, 'favorite': favorite ? 1 : old['favorite']},
        where: 'id = ?',
        whereArgs: [id],
      );
      return true;
    });
  }

  /// 선택 시점과 상태/수정 버전이 같은 항목만 변경하고 undo 기록을 남긴다.
  Future<int> updateManaged(
    List<MediaRecord> items, {
    ReviewState? state,
    bool? favorite,
  }) async {
    if (state == ReviewState.deleted) return 0;
    return db.transaction((txn) async {
      var count = 0;
      for (final item in items) {
        final rows = await txn.query(
          'media_assets',
          where: "id=? AND visible=1 AND state!='deleted' AND modified=? AND state=? AND favorite=?",
          whereArgs: [item.id, item.data['modified'], item.state.name, item.favorite ? 1 : 0],
        );
        if (rows.isEmpty) continue;
        if (state == ReviewState.pendingDeletion && rows.first['protected'] == 1) continue;
        final nextState = state?.name ?? item.state.name;
        final nextFavorite = favorite == null ? (item.favorite ? 1 : 0) : (favorite ? 1 : 0);
        if (nextState == item.state.name && nextFavorite == (item.favorite ? 1 : 0)) continue;
        final now = DateTime.now().millisecondsSinceEpoch;
        await txn.insert('cleanup_actions', {
          'asset_id': item.id,
          'previous_state': item.state.name,
          'previous_favorite': item.favorite ? 1 : 0,
          'created': now,
        });
        if (nextState != item.state.name) {
          await txn.insert('review_events', {
            'asset_id': item.id, 'state': nextState, 'created': now,
          });
        }
        await txn.update('media_assets', {'state': nextState, 'favorite': nextFavorite},
          where: 'id=?', whereArgs: [item.id]);
        count++;
      }
      return count;
    });
  }

  /// 보호를 추가하면 기존 삭제 후보와 undo 기록을 해제한다. 원본은 변경하지 않는다.
  Future<bool> setProtected(MediaRecord item, bool value) => db.transaction((txn) async {
    final rows = await txn.query('media_assets',
      where: "id=? AND visible=1 AND state!='deleted' AND modified=?",
      whereArgs: [item.id, item.data['modified']]);
    if (rows.isEmpty) return false;
    final old = rows.first;
    if (!value && old['protected'] == 1 && old['manual_protected'] != 1) return false;
    if (old['manual_protected'] == (value ? 1 : 0)) return true;
    await txn.update('media_assets', {'manual_protected': value ? 1 : 0},
      where: 'id=?', whereArgs: [item.id]);
    return true;
  });

  Future<List<Map<String,Object?>>> protectionRanges() =>
      db.query('protection_ranges',orderBy:'start,end');

  Future<List<Map<String,Object?>>> protectionAlbums() =>
      db.query('protection_albums',orderBy:'label,album_id');

  Future<void> setRangeProtection(int start,int end,bool enabled) async {
    if (end <= start) return;
    await db.transaction((txn) async {
      if (enabled) {
        await txn.rawInsert('INSERT OR IGNORE INTO protection_ranges(start,end) VALUES(?,?)',[start,end]);
      } else {
        await txn.delete('protection_ranges',where:'start=? AND end=?',whereArgs:[start,end]);
      }
    });
  }

  Future<void> setAlbumProtection(String id,String label,bool enabled) async {
    if (id.isEmpty) return;
    await db.transaction((txn) async {
      if (enabled) {
        await txn.rawInsert('INSERT OR IGNORE INTO protection_albums(album_id,label) VALUES(?,?)',[id,label]);
      } else {
        await txn.delete('protection_albums',where:'album_id=?',whereArgs:[id]);
      }
    });
  }

  /// 현재 정리 범위에서 실제로 분류한 사진을 최근 결정 순으로 페이지 조회한다.
  /// 되돌리기·수정·권한 변경·실제 삭제 이후의 현재 상태만 사용한다.
  Future<List<MediaRecord>> reviewedRecords({
    required MediaScope scope,
    int limit = 60,
    int offset = 0,
  }) async {
    final args = <Object?>[];
    final filter = scope.where(args, alias: 'm');
    final rows = await db.rawQuery(
      "SELECT m.*, MAX(a.seq) review_seq FROM cleanup_actions a "
      "JOIN media_assets m ON m.id=a.asset_id "
      "WHERE m.visible=1 AND m.state IN ('kept','pendingDeletion') AND $filter "
      "GROUP BY m.id ORDER BY review_seq DESC,m.id LIMIT ? OFFSET ?",
      [...args, limit.clamp(1, 60).toInt(), offset < 0 ? 0 : offset],
    );
    return rows.map(MediaRecord.new).toList();
  }

  /// 미리보기 중 사진이 수정되거나 삭제·권한 해제됐는지 현재 DB에서 재확인한다.
  Future<MediaRecord?> reviewableRecord(String id, {required MediaScope scope}) async {
    final args = <Object?>[id];
    final filter = scope.where(args, alias: 'm');
    final rows = await db.rawQuery(
      "SELECT m.* FROM media_assets m WHERE m.id=? AND m.visible=1 "
      "AND m.state!='deleted' AND $filter LIMIT 1",
      args,
    );
    return rows.isEmpty ? null : MediaRecord(rows.first);
  }

  Future<String?> undo({MediaScope scope = const MediaScope()}) =>
      db.transaction((txn) async {
    final args = <Object?>['deleted'];
    final filter = scope.where(args, alias: 'm');
    final rows = await txn.rawQuery(
      "SELECT a.* FROM cleanup_actions a JOIN media_assets m ON m.id=a.asset_id WHERE m.visible=1 AND m.state != ? AND (m.protected=0 OR a.previous_state!='pendingDeletion') AND $filter ORDER BY a.seq DESC LIMIT 1",
      args,
    );
    if (rows.isEmpty) return null;
    final a = rows.first;
    await txn.update(
      'media_assets',
      {'state': a['previous_state'], 'favorite': a['previous_favorite']},
      where: 'id = ?',
      whereArgs: [a['asset_id']],
    );
    await txn.delete(
      'cleanup_actions',
      where: 'seq = ?',
      whereArgs: [a['seq']],
    );
    return a['asset_id'] as String;
  });
  // OS가 실제 성공했다고 반환한 ID만 완료 처리한다.
  Future<void> completeDeletion(Iterable<String> ids) =>
      db.transaction((txn) async {
        for (final id in ids) {
          final rows = await txn.query(
            'media_assets',
            where: 'id = ? AND state = ?',
            whereArgs: [id, 'pendingDeletion'],
          );
          if (rows.isEmpty) continue;
          await txn.insert('cleanup_history', {
            'asset_id': id,
            'bytes': rows.first['bytes'],
            'created': DateTime.now().millisecondsSinceEpoch,
          });
          await txn.update(
            'media_assets',
            {'state': 'deleted', 'visible': 0, 'deleted_missing': 0},
            where: 'id = ?',
            whereArgs: [id],
          );
          await txn.delete(
            'cleanup_actions',
            where: 'asset_id = ?',
            whereArgs: [id],
          );
        }
      });
  /// 확인 이후 편집된 후보는 재검토해야 한다.
  Future<void> invalidateCandidate(String id, int modified) =>
      db.transaction((txn) async {
    final changed = await txn.update(
      'media_assets',
      {'state': 'unreviewed'},
      where: "id=? AND modified=? AND state='pendingDeletion'",
      whereArgs: [id, modified],
    );
    if (changed != 0) {
      await txn.delete('cleanup_actions', where: 'asset_id=?', whereArgs: [id]);
    }
  });

  Future<void> reset() => db.transaction((txn) async {
    await txn.update(
      'media_assets',
      {'state': 'unreviewed', 'favorite': 0},
      where: 'state != ?',
      whereArgs: ['deleted'],
    );
    await txn.delete('cleanup_actions');
    await txn.delete('cleanup_history');
    await txn.delete('review_events');
    await txn.delete('app_settings', where: 'key=?', whereArgs: ['routineSession']);
  });
  // A review is a current, distinct classified asset, not a count of button
  // presses. The undo stack identifies the start of the active review cycle.
  // If a kept photo's undo stack was cleared (protection/content changes),
  // retain its last known valid review event as a legacy fallback.
  // Successfully deleted assets remain reviewed once, on their deletion date.
  static const _reviewCompletionCte = '''
    WITH active_cycles AS (
      SELECT asset_id, MAX(seq) seq
      FROM cleanup_actions WHERE previous_state='unreviewed'
      GROUP BY asset_id
    ), known_reviews AS (
      SELECT asset_id, MAX(created) created
      FROM review_events WHERE state IN ('kept','pendingDeletion')
      GROUP BY asset_id
    ), last_deletions AS (
      SELECT asset_id, MAX(created) created FROM cleanup_history
      GROUP BY asset_id
    ), current_reviews AS (
      SELECT m.id, m.type,
        CASE WHEN m.state='deleted' THEN d.created
          ELSE COALESCE(a.created, e.created) END AS created
      FROM media_assets m
      LEFT JOIN active_cycles c ON c.asset_id=m.id
      LEFT JOIN cleanup_actions a ON a.seq=c.seq
      LEFT JOIN known_reviews e ON e.asset_id=m.id
      LEFT JOIN last_deletions d ON d.asset_id=m.id
      WHERE (m.visible=1 AND m.state IN ('kept','pendingDeletion'))
        OR (m.state='deleted' AND d.asset_id IS NOT NULL)
    )
  ''';

  /// Daily/weekly goals count photos only; no double counting after reclassification.
  Future<int> reviewedSince(DateTime from, DateTime until, {int? type}) async {
    final rows = await db.rawQuery(
      "$_reviewCompletionCte SELECT COUNT(*) count FROM current_reviews "
      "WHERE created>=? AND created<?${type == null ? '' : ' AND type=?'}",
      [from.millisecondsSinceEpoch, until.millisecondsSinceEpoch, if (type != null) type],
    );
    return (rows.single['count'] as num).toInt();
  }

  /// Review totals show current completed assets. Actual OS deletion history
  /// (including known size and unknown-size counts) remains a separate metric.
  Future<List<Map<String, Object?>>> statistics(String period) {
    final format = const {
      'daily': '%Y-%m-%d',
      'weekly': '%Y-W%W',
      'monthly': '%Y-%m',
    }[period];
    if (format == null) throw ArgumentError.value(period, 'period');
    return db.rawQuery("""
      $_reviewCompletionCte
      SELECT strftime('$format',created/1000,'unixepoch','localtime') period,
        SUM(deleted) count, SUM(reviewed) reviewed,
        COALESCE(SUM(bytes),0) bytes, SUM(unknown) unknown
      FROM (
        SELECT created,1 deleted,0 reviewed,bytes,bytes IS NULL unknown
        FROM cleanup_history
        UNION ALL
        SELECT created,0 deleted,1 reviewed,0 bytes,0 unknown
        FROM current_reviews WHERE created IS NOT NULL
      )
      GROUP BY period ORDER BY period DESC LIMIT 100
    """);
  }

  Future<String?> setting(String key) async {
    final rows = await db.query(
      'app_settings',
      where: 'key = ?',
      whereArgs: [key],
    );
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  Future<void> setSetting(String key, String value) async {
    await db.insert('app_settings', {
      'key': key,
      'value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }
}
