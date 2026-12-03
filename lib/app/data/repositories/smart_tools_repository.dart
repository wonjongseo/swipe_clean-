import 'dart:convert';

import '../models/media_record.dart';
import 'cleanup_repository.dart';

/// 로컬 메타데이터만 사용하며 자동 분류·삭제는 하지 않는다.
class SmartToolsRepository {
  SmartToolsRepository(this.repository);
  final CleanupRepository repository;

  Future<List<MediaRecord>> search({
    int? type,
    String? state,
    DateTime? day,
    DateTime? endDay,
    String? tag,
    int minimumBytes = 0,
    bool protectedOnly = false,
    bool goalMode = false,
    int offset = 0,
  }) async {
    final conditions = <String>["visible=1", "state!='deleted'"];
    final args = <Object?>[];
    if (type != null) {
      conditions.add('type=?');
      args.add(type);
    }
    if (state != null) {
      conditions.add('state=?');
      args.add(state);
    }
    if (day != null) {
      final start = DateTime(day.year, day.month, day.day);
      final last = endDay ?? day;
      final end = DateTime(last.year, last.month, last.day + 1);
      conditions.add('created>=? AND created<?');
      args.addAll([start.millisecondsSinceEpoch, end.millisecondsSinceEpoch]);
    }
    if (tag != null && tag.isNotEmpty) {
      await _ensureTags();
      conditions.add('EXISTS (SELECT 1 FROM smart_tags t WHERE t.asset_id=media_assets.id AND t.tag=?)');
      args.add(tag);
    }
    if (minimumBytes > 0) {
      conditions.add('bytes>=?');
      args.add(minimumBytes);
    }
    if (protectedOnly) conditions.add('protected=1');
    if (goalMode) {
      conditions.add("protected=0 AND favorite=0 AND state='unreviewed' AND bytes>0");
    }
    final rows = await repository.db.query(
      'media_assets',
      where: conditions.join(' AND '),
      whereArgs: args,
      orderBy: goalMode ? 'bytes DESC,id' : 'created DESC,id',
      limit: 60,
      offset: offset < 0 ? 0 : offset,
    );
    return rows.map(MediaRecord.new).toList();
  }

  Future<void> _ensureTags() async {
    await repository.db.execute('CREATE TABLE IF NOT EXISTS smart_tags(asset_id TEXT NOT NULL, tag TEXT NOT NULL, PRIMARY KEY(asset_id,tag))');
    await repository.db.execute('CREATE INDEX IF NOT EXISTS smart_tags_name ON smart_tags(tag,asset_id)');
  }

  Future<List<String>> tags({String? assetId}) async {
    await _ensureTags();
    final rows = await repository.db.query('smart_tags', distinct: true,
      columns: ['tag'], where: assetId == null ? null : 'asset_id=?',
      whereArgs: assetId == null ? null : [assetId], orderBy: 'tag', limit: 200);
    return rows.map((r) => r['tag'] as String).toList();
  }

  Future<void> setTag(String id, String tag, bool enabled) async {
    final name = tag.trim();
    if (name.isEmpty || name.length > 40) return;
    await _ensureTags();
    await repository.db.transaction((txn) async {
      final rows = await txn.query('media_assets', columns: ['id'],
        where: "id=? AND visible=1 AND state!='deleted'", whereArgs: [id]);
      if (rows.isEmpty) return;
      if (enabled) {
        await txn.rawInsert('INSERT OR IGNORE INTO smart_tags(asset_id,tag) VALUES(?,?)', [id,name]);
      } else {
        await txn.delete('smart_tags', where:'asset_id=? AND tag=?',whereArgs:[id,name]);
      }
    });
  }

  Future<Map<String, Map<String, dynamic>>> savedFilters() async {
    try {
      final raw = jsonDecode(await repository.setting('smartFilters') ?? '{}') as Map<String,dynamic>;
      return raw.map((key,value) => MapEntry(key, Map<String,dynamic>.from(value as Map)));
    } catch (_) { return {}; }
  }

  Future<void> saveFilter(String name, Map<String, dynamic>? filter) async {
    final label = name.trim();
    if (label.isEmpty || label.length > 40) return;
    final all = await savedFilters();
    if (filter == null) {
      all.remove(label);
    } else if (all.length < 100 || all.containsKey(label)) {
      all[label] = filter;
    }
    await repository.setSetting('smartFilters',jsonEncode(all));
  }

  static int selectedBytes(Iterable<MediaRecord> items) {
    final unique = <String, int>{};
    for (final item in items) {
      if (item.data['protected'] != 1 && !item.favorite &&
          item.state == ReviewState.unreviewed && (item.bytes ?? 0) > 0) {
        unique[item.id] = item.bytes!;
      }
    }
    return unique.values.fold(0, (sum, bytes) => sum + bytes);
  }
}
