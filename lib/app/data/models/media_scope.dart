/// 동일한 정리 범위를 목록, 집계, 되돌리기에 공통 적용한다.
class MediaScope {
  const MediaScope({this.month, this.type, this.albumId});
  final String? month;
  final int? type;
  final String? albumId;

  String where(List<Object?> args, {String alias = ''}) {
    final p = alias.isEmpty ? '' : '$alias.';
    final conditions = <String>[];
    if (month != null) {
      final parts = month!.split('-').map(int.parse).toList();
      conditions.add('${p}created >= ? AND ${p}created < ?');
      args.addAll([
        DateTime(parts[0], parts[1]).millisecondsSinceEpoch,
        DateTime(parts[0], parts[1] + 1).millisecondsSinceEpoch,
      ]);
    }
    if (type != null) {
      conditions.add('${p}type=?');
      args.add(type);
    }
    if (albumId != null) {
      conditions.add(
        '${p}id IN (SELECT asset_id FROM album_members WHERE album_id=?)',
      );
      args.add(albumId);
    }
    return conditions.isEmpty ? '1=1' : conditions.join(' AND ');
  }
}
