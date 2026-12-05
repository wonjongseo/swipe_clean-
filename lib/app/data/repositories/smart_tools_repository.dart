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
    String? aspect,
    String? category,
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
      conditions.add('EXISTS (SELECT 1 FROM smart_tags t WHERE t.asset_id=media_assets.id AND t.tag=?)');
      args.add(tag);
    }
    switch (aspect) {
      case 'landscape': conditions.add('width>height AND height>0');
      case 'portrait': conditions.add('height>width AND width>0');
      case 'square': conditions.add('width=height AND width>0');
    }
    if (category != null && categories.contains(category)) {
      conditions.add('EXISTS(SELECT 1 FROM smart_categories s WHERE s.asset_id=media_assets.id AND s.modified=media_assets.modified AND s.category=?)');
      args.add(category);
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
      // 정확한 원본 SHA와 현재 보존/보호 사본이 확인된 경우에만 우선 추천한다.
      orderBy: goalMode ? """CASE WHEN EXISTS(
        SELECT 1 FROM analysis_features a JOIN analysis_features b ON a.sha=b.sha AND a.id!=b.id
        JOIN media_assets p ON p.id=b.id AND p.modified=b.modified
        WHERE a.id=media_assets.id AND a.modified=media_assets.modified AND a.sha IS NOT NULL
          AND a.version=2 AND b.version=2 AND p.visible=1 AND p.state NOT IN ('deleted','pendingDeletion')
          AND (p.protected=1 OR p.favorite=1 OR p.state='kept')
        ) THEN 0 ELSE 1 END,bytes DESC,id""" : 'created DESC,id',
      limit: 60,
      offset: offset < 0 ? 0 : offset,
    );
    return rows.map(MediaRecord.new).toList();
  }

  static const categories = ['receipt','coupon','delivery','reservation','document','other'];

  Future<void> setCategory(MediaRecord item,String category) async {
    if (!categories.contains(category)) return;
    await repository.db.rawInsert(
      "INSERT OR REPLACE INTO smart_categories(asset_id,modified,category) SELECT id,modified,? FROM media_assets WHERE id=? AND modified=? AND visible=1 AND state!='deleted'",
      [category,item.id,item.data['modified']]);
  }

  Future<void> clearCategories() async => repository.db.delete('smart_categories');

  Future<List<String>> tags({String? assetId}) async {
    final rows = await repository.db.query('smart_tags', distinct: true,
      columns: ['tag'], where: assetId == null ? null : 'asset_id=?',
      whereArgs: assetId == null ? null : [assetId], orderBy: 'tag', limit: 200);
    return rows.map((r) => r['tag'] as String).toList();
  }

  Future<void> setTag(String id, String tag, bool enabled) async {
    final name = tag.trim();
    if (name.isEmpty || name.length > 40) return;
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

  Future<bool> saveFilter(String name, Map<String, dynamic>? filter) async {
    final label = name.trim();
    if (label.isEmpty || label.length > 40) return false;
    final all = await savedFilters();
    if (filter == null) {
      all.remove(label);
    } else if (all.length < 100 || all.containsKey(label)) {
      all[label] = filter;
    } else {
      return false;
    }
    await repository.setSetting('smartFilters',jsonEncode(all));
    return true;
  }

  /// 500장씩 조회하며 촬영 간격 2시간을 넘으면 다른 묶음으로 분리한다.
  /// 위치/인물 추정 없이 사용자가 직접 검토하는 사진 세션이다.
  Future<List<List<MediaRecord>>> captureSessions({int type=1,int offset=0}) async {
    final rows=await repository.db.query('media_assets',
      where:"visible=1 AND state='unreviewed' AND type=?",whereArgs:[type],
      orderBy:'created DESC,id',limit:500,offset:offset<0?0:offset);
    final groups=<List<MediaRecord>>[];
    for(final row in rows) {
      final item=MediaRecord(row);
      if(groups.isEmpty || groups.last.last.created.difference(item.created)>const Duration(hours:2)) {
        groups.add(<MediaRecord>[]);
      }
      groups.last.add(item);
    }
    return groups;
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
