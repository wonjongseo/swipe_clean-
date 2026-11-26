enum ReviewState { unreviewed, kept, pendingDeletion, deleted }

class MediaRecord {
  const MediaRecord(this.data);
  final Map<String, Object?> data;
  String get id => data['id'] as String;
  int get type => data['type'] as int;
  int? get bytes => data['bytes'] as int?;
  DateTime get created =>
      DateTime.fromMillisecondsSinceEpoch(data['created'] as int);
  String get month =>
      '${created.year}-${created.month.toString().padLeft(2, '0')}';
  ReviewState get state => ReviewState.values.byName(data['state'] as String);
  bool get favorite => data['favorite'] == 1;
}
