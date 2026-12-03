import 'package:sqflite/sqflite.dart';

/// 그룹 목록과 상세가 동일한 현재 사진/수정 버전만 참조하도록 한다.
class AnalysisQueries {
  AnalysisQueries(this.db);
  final Database db;

  static const _valid = '''
    SELECT gm.group_id, m.id, m.modified, f.sharpness, m.width, m.height, f.exposure, m.protected, m.favorite, m.state
    FROM analysis_members gm
    JOIN media_assets m ON m.id=gm.asset_id
    JOIN analysis_features f ON f.id=m.id AND f.modified=m.modified
    WHERE m.visible=1 AND m.state!='deleted'
  ''';
  static const _recommended = '''
    COALESCE(
      (SELECT v.id FROM valid v JOIN analysis_preferred p ON p.asset_id=v.id AND p.modified=v.modified AND p.kind=g.kind
       WHERE v.group_id=g.id AND v.state!='pendingDeletion' ORDER BY p.chosen_at DESC,v.id LIMIT 1),
      (SELECT v.id FROM valid v WHERE v.group_id=g.id AND (v.protected=1 OR v.favorite=1 OR v.state='kept')
       ORDER BY v.protected DESC, v.favorite DESC, (v.state='kept') DESC,
         COALESCE(v.sharpness,0)+v.width*v.height/1000000.0
           - ABS(COALESCE(v.exposure,128)-128) DESC, v.id LIMIT 1),
      (SELECT v.id FROM valid v WHERE v.group_id=g.id AND v.id=g.recommended AND v.state!='pendingDeletion'),
      (SELECT v.id FROM valid v WHERE v.group_id=g.id
       ORDER BY (v.state!='pendingDeletion') DESC, COALESCE(v.sharpness,0)+v.width*v.height/1000000.0
          - ABS(COALESCE(v.exposure,128)-128) DESC, v.id LIMIT 1)
    )
  ''';

  /// 사용자 선택은 수정되지 않은 현재 그룹 구성원에게만 적용한다.
  Future<bool> chooseRepresentative(String kind, int group, String id, int modified) async {
    return db.transaction((tx) async {
      final rows = await tx.rawQuery("""
        WITH valid AS ($_valid AND gm.group_id=?)
        SELECT v.id FROM valid v JOIN analysis_groups g ON g.id=v.group_id
        WHERE g.kind=? AND v.id=? AND v.modified=? AND v.state!='pendingDeletion'
          AND (SELECT COUNT(*) FROM valid)>1
      """, [group,kind,id,modified]);
      if (rows.isEmpty) return false;
      await tx.rawDelete('DELETE FROM analysis_preferred WHERE kind=? AND asset_id IN (SELECT asset_id FROM analysis_members WHERE group_id=?)',[kind,group]);
      await tx.insert('analysis_preferred', {'kind':kind,'asset_id':id,'modified':modified,'chosen_at':DateTime.now().millisecondsSinceEpoch}, conflictAlgorithm:ConflictAlgorithm.replace);
      return true;
    });
  }

  /// 그룹 일괄 선택은 대표 한 장을 항상 제외한다.
  static Set<String> safeGroupSelection(List<Map<String,Object?>> current, Set<String> selected) {
    final representative = current.isEmpty ? null : current.first['recommended'];
    if (representative == null || !current.any((r)=>r['id']==representative && r['state']!='pendingDeletion')) return {};
    return current.where((r)=>selected.contains(r['id']) && r['id']!=representative &&
      r['protected']!=1 && r['favorite']!=1 && r['state']=='unreviewed').map((r)=>r['id'] as String).toSet();
  }

  /// 완료된 캐시와 실제 유효한 결과만 표시한다. 그룹 숫자는 사진 수가 아니다.
  Future<Map<String, Object?>> summary({double blurThreshold = 80}) async {
    final rows = await db.rawQuery('''
      WITH valid AS ($_valid),
      group_totals AS (
        SELECT g.kind, COUNT(v.id) member_count
        FROM analysis_groups g JOIN valid v ON v.group_id=g.id
        GROUP BY g.id,g.kind HAVING COUNT(v.id)>1
      ),
      current AS (
        SELECT m.type,m.state,m.bytes media_bytes,
          a.version,a.sharpness,a.screenshot,a.bytes analysis_bytes
        FROM media_assets m
        LEFT JOIN analysis_features a ON a.id=m.id AND a.modified=m.modified
        WHERE m.visible=1 AND m.state!='deleted'
      )
      SELECT COUNT(*) total,
        COALESCE(SUM(version=2),0) analyzed,
        (SELECT COUNT(*) FROM group_totals WHERE kind='duplicate') duplicate,
        (SELECT COUNT(*) FROM group_totals WHERE kind='similar') similar,
        COALESCE(SUM(type=1 AND sharpness<?),0) blurry,
        COALESCE(SUM(type=1 AND screenshot=1),0) screenshots,
        COALESCE(SUM(type=2 AND COALESCE(media_bytes,analysis_bytes,0)>=100000000),0) largeVideos,
        COALESCE(SUM(type=2),0) videos,
        COALESCE(SUM(state='unreviewed'),0) unreviewed
      FROM current
    ''', [blurThreshold]);
    return rows.first;
  }

  Future<List<Map<String, Object?>>> groups(String kind, {int offset = 0}) =>
      db.rawQuery('''
        WITH valid AS ($_valid),
        totals AS (SELECT group_id,COUNT(*) total FROM valid
                   GROUP BY group_id HAVING COUNT(*)>1)
        SELECT g.id,g.kind,t.total,$_recommended recommended
        FROM analysis_groups g JOIN totals t ON t.group_id=g.id
        WHERE g.kind=? ORDER BY g.id LIMIT 60 OFFSET ?
      ''', [kind, offset]);

  Future<List<Map<String, Object?>>> items(
    String kind, {
    int? group,
    int offset = 0,
    double blurThreshold = 80,
    bool all = false,
  }) {
    final paging = all ? '' : ' LIMIT 60 OFFSET ?';
    if (group != null) {
      return db.rawQuery('''
        WITH valid AS ($_valid AND gm.group_id=?),
        chosen AS (
          SELECT g.id,$_recommended recommended FROM analysis_groups g
          WHERE g.id=? AND g.kind=? AND (SELECT COUNT(*) FROM valid)>1
        )
        SELECT m.*,c.recommended,v.sharpness,v.exposure,
          CASE WHEN EXISTS(SELECT 1 FROM analysis_preferred p WHERE p.kind=? AND p.asset_id=m.id AND p.modified=m.modified) THEN 'reasonManual'
            WHEN m.protected=1 THEN 'reasonProtected' WHEN m.favorite=1 THEN 'reasonFavorite'
            WHEN m.state='kept' THEN 'reasonKept' ELSE 'reasonQuality' END recommendation_reason
        FROM valid v
        JOIN media_assets m ON m.id=v.id JOIN chosen c ON c.id=v.group_id
        ORDER BY CASE WHEN m.id=c.recommended THEN 0 ELSE 1 END,m.created DESC,m.id$paging
      ''', [group, group, kind, kind, if (!all) offset]);
    }
    final args = <Object?>[];
    var condition = '1=1';
    switch (kind) {
      case 'analyzedItems':
        condition = 'a.version=2';
      case 'blurry':
        condition = 'm.type=1 AND a.sharpness<?';
        args.add(blurThreshold);
      case 'screenshots':
        condition = 'm.type=1 AND a.screenshot=1';
      case 'oldScreenshots':
        condition = 'm.type=1 AND a.screenshot=1 AND m.created<?';
        args.add(DateTime.now().subtract(const Duration(days: 90)).millisecondsSinceEpoch);
      case 'largeVideos':
        condition = 'm.type=2 AND COALESCE(m.bytes,a.bytes,0)>=100000000';
      case 'videos':
        condition = 'm.type=2';
      case 'unreviewed':
        condition = "m.state='unreviewed'";
    }
    if (!all) args.add(offset);
    return db.rawQuery('''
      SELECT m.*,NULL recommended FROM media_assets m
      LEFT JOIN analysis_features a ON a.id=m.id AND a.modified=m.modified
      WHERE m.visible=1 AND m.state!='deleted' AND $condition
      ORDER BY m.created DESC,m.id$paging
    ''', args);
  }
}
