/// 목록 순서는 미리 정의한 SQL만 사용한다. 크기 미확인 항목은 마지막에 둔다.
enum MediaOrder {
  newest('sortNewest', 'created DESC, id'),
  oldest('sortOldest', 'created ASC, id'),
  largest('sortLargest', 'bytes IS NULL, bytes DESC, created DESC, id'),
  mixed('sortMixed', '(rowid * 1103515245 + 12345) % 2147483647, id');

  const MediaOrder(this.label, this.sql);
  final String label;
  final String sql;
}
