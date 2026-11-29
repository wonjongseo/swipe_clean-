import 'package:sqflite/sqflite.dart';

/// 그룹 목록과 상세가 동일한 현재 사진/수정 버전만 참조하도록 한다.
class AnalysisQueries {
  AnalysisQueries(this.db);
  final Database db;

  static const _valid = '''
    SELECT gm.group_id, m.id, f.sharpness, m.width, m.height, f.exposure
    FROM analysis_members gm
    JOIN media_assets m ON m.id=gm.asset_id
    JOIN analysis_features f ON f.id=m.id AND f.modified=m.modified
    WHERE m.visible=1 AND m.state!='deleted'
  ''';
  static const _recommended = '''
    COALESCE(
      (SELECT v.id FROM valid v WHERE v.group_id=g.id AND v.id=g.recommended),
      (SELECT v.id FROM valid v WHERE v.group_id=g.id
       ORDER BY COALESCE(v.sharpness,0)+v.width*v.height/1000000.0
          - ABS(COALESCE(v.exposure,128)-128) DESC, v.id LIMIT 1)
    )
  ''';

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
        SELECT m.*,c.recommended FROM valid v
        JOIN media_assets m ON m.id=v.id JOIN chosen c ON c.id=v.group_id
        ORDER BY m.created DESC,m.id$paging
      ''', [group, group, kind, if (!all) offset]);
    }
    final args = <Object?>[];
    var condition = '1=1';
    switch (kind) {
      case 'blurry':
        condition = 'm.type=1 AND a.sharpness<?';
        args.add(blurThreshold);
      case 'screenshots':
        condition = 'm.type=1 AND a.screenshot=1';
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
