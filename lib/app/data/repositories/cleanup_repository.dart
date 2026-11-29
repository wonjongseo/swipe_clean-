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

  Future<String?> undo({MediaScope scope = const MediaScope()}) =>
      db.transaction((txn) async {
    final args = <Object?>['deleted'];
    final filter = scope.where(args, alias: 'm');
    final rows = await txn.rawQuery(
      'SELECT a.* FROM cleanup_actions a JOIN media_assets m ON m.id=a.asset_id WHERE m.visible=1 AND m.state != ? AND $filter ORDER BY a.seq DESC LIMIT 1',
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
  });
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
