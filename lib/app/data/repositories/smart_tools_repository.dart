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
      final end = DateTime(day.year, day.month, day.day + 1);
      conditions.add('created>=? AND created<?');
      args.addAll([start.millisecondsSinceEpoch, end.millisecondsSinceEpoch]);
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
