import 'dart:async';
import '../../../core/services/media/thumbnail_cache.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:photo_manager/photo_manager.dart';
import '../../../data/models/media_record.dart';
import '../../../data/repositories/cleanup_repository.dart';
import '../../../core/services/media/media_service.dart';

class LibraryController extends GetxController with WidgetsBindingObserver {
  LibraryController(this.repository, this.deletion);
  final CleanupRepository repository;
  final DeletionService deletion;
  final busy = false.obs;
  final deleting = false.obs;
  final permission = PermissionState.notDetermined.obs;
  final error = ''.obs;
  final revision = 0.obs;
  final indexed = 0.obs;
  final storage = <String, dynamic>{}.obs;
  final albums = <AssetPathEntity>[].obs;
  bool _resync = false;
  int _statsRevision = -1;
  Future<Map<String, Object?>>? _stats;
  int _monthsRevision = -1;
  Future<List<Map<String, Object?>>>? _months;
  Future<void>? _sizeTask;
  Timer? _debounce;
  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    PhotoManager.addChangeCallback(_changed);
    unawaited(PhotoManager.startChangeNotify().catchError((Object _) {}));
    unawaited(sync());
  }

  void _changed(MethodCall call) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 600), () => sync());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(sync());
  }

  Future<void> sync({bool request = false}) async {
    if (busy.value || deleting.value) {
      _resync = true;
      return;
    }
    busy.value = true;
    error.value = '';
    try {
      permission.value = request
          ? await PhotoManager.requestPermissionExtend()
          : await PhotoManager.getPermissionState(
              requestOption: const PermissionRequestOption(),
            );
      if (!permission.value.hasAccess) {
        await repository.db.update('media_assets', {'visible': 0});
        revision.value++;
        return;
      }
      // 완료된 스캔만 공개하고 제한된 접근을 실제 삭제로 오인하지 않는다.
      await repository.db.execute(
        'CREATE TEMP TABLE IF NOT EXISTS scan_ids(id TEXT PRIMARY KEY)',
      );
      await repository.db.delete('scan_ids');
      indexed.value = 0;
      for (var page = 0; ; page++) {
        final items = await PhotoManager.getAssetListRange(
          start: page * 500,
          end: (page + 1) * 500,
          type: RequestType.common,
        );
        await repository.db.transaction((txn) async {
          final batch = txn.batch();
          for (final a in items) {
            batch.rawInsert(
              'INSERT INTO media_assets(id,type,created,modified,width,height,duration) VALUES(?,?,?,?,?,?,?) ON CONFLICT(id) DO UPDATE SET type=excluded.type,created=excluded.created,bytes=CASE WHEN media_assets.modified=excluded.modified THEN media_assets.bytes ELSE NULL END,modified=excluded.modified,width=excluded.width,height=excluded.height,duration=excluded.duration WHERE media_assets.modified != excluded.modified OR media_assets.created != excluded.created OR media_assets.type != excluded.type OR media_assets.width != excluded.width OR media_assets.height != excluded.height OR media_assets.duration != excluded.duration',
              [
                a.id,
                a.typeInt,
                a.createDateTime.millisecondsSinceEpoch,
                a.modifiedDateTime.millisecondsSinceEpoch,
                a.width,
                a.height,
                a.duration,
              ],
            );
            batch.rawInsert('INSERT OR IGNORE INTO scan_ids(id) VALUES(?)', [
              a.id,
            ]);
          }
          await batch.commit(noResult: true);
        });
        indexed.value += items.length;
        // 첫 페이지부터 기존 상태와 새 항목을 표시한다. 전체 집계는 매 페이지 하지 않는다.
        if (page == 0) revision.value++;
        if (items.length < 500) break;
        await Future<void>.delayed(Duration.zero);
      }
      await repository.db.rawUpdate(
        "UPDATE media_assets SET visible = CASE WHEN id IN (SELECT id FROM scan_ids) AND state != 'deleted' THEN 1 ELSE 0 END WHERE visible != CASE WHEN id IN (SELECT id FROM scan_ids) AND state != 'deleted' THEN 1 ELSE 0 END",
      );
      ThumbnailCache.clear();
      albums.assignAll(
        await PhotoManager.getAssetPathList(
          type: RequestType.common,
          hasAll: false,
        ),
      );
      try {
        storage.assignAll(
          await const MethodChannel(
                'swipe_clean/device',
              ).invokeMapMethod<String, dynamic>('storage') ??
              {},
        );
      } catch (_) {}
      revision.value++;
    } catch (_) {
      error.value = 'loadError';
    } finally {
      busy.value = false;
      if (_resync) {
        _resync = false;
        unawaited(sync());
      }
    }
  }

  Future<List<MediaRecord>> records({
    String? month,
    String? state,
    int? type,
    int offset = 0,
    List<String>? ids,
  }) async {
    final conditions = <String>['visible=1'];
    final args = <Object?>[];
    if (month != null) {
      final parts = month.split('-').map(int.parse).toList();
      // 컬럼별 날짜 함수 대신 범위를 사용하여 복합 인덱스로 조회한다.
      conditions.add('created >= ? AND created < ?');
      args.addAll([
        DateTime(parts[0], parts[1]).millisecondsSinceEpoch,
        DateTime(parts[0], parts[1] + 1).millisecondsSinceEpoch,
      ]);
    }
    if (state != null) {
      conditions.add('state=?');
      args.add(state);
    }
    if (type != null) {
      conditions.add('type=?');
      args.add(type);
    }
    if (ids != null) {
      if (ids.isEmpty) return [];
      conditions.add('id IN (${List.filled(ids.length, '?').join(',')})');
      args.addAll(ids);
    }
    return (await repository.db.query(
      'media_assets',
      where: conditions.join(' AND '),
      whereArgs: args,
      orderBy: 'created DESC, id',
      limit: 60,
      offset: offset,
    )).map(MediaRecord.new).toList();
  }

  // 같은 데이터 버전에서는 재빌드와 드래그가 새 집계 쿼리를 만들지 않는다.
  Future<List<Map<String, Object?>>> months({int? type}) {
    if (_months == null || _monthsRevision != revision.value) {
      _monthsRevision = revision.value;
      _months = _loadMonths(type);
    } else if (type != _monthsType) {
      _monthsType = type;
      _months = _loadMonths(type);
    }
    return _months!;
  }

  int? _monthsType;

  Future<List<Map<String, Object?>>> _loadMonths(
    int? type,
  ) => repository.db.rawQuery(
    "SELECT strftime('%Y-%m',created/1000,'unixepoch','localtime') month, COUNT(*) total, SUM(state != 'unreviewed') reviewed, MAX(id) cover FROM media_assets WHERE visible=1${type == null ? '' : ' AND type=?'} GROUP BY month ORDER BY month DESC",
    type == null ? [] : [type],
  );

  Future<Map<String, Object?>> stats() {
    if (_stats == null || _statsRevision != revision.value) {
      _statsRevision = revision.value;
      _stats = repository.db
          .rawQuery(
            "SELECT COUNT(*) total, COALESCE(SUM(type=1),0) photos, COALESCE(SUM(type=2),0) videos, COALESCE(SUM(state='kept'),0) kept, COALESCE(SUM(state='unreviewed'),0) remaining, COALESCE(SUM(state='pendingDeletion'),0) pending, COALESCE(SUM(CASE WHEN state='pendingDeletion' THEN bytes ELSE 0 END),0) bytes FROM media_assets WHERE visible=1",
          )
          .then((rows) => rows.first);
    }
    return _stats!;
  }

  Future<Map<String, Object?>> statsForType(
    int type,
  ) async => (await repository.db.rawQuery(
    "SELECT COUNT(*) total, COALESCE(SUM(state='unreviewed'),0) remaining FROM media_assets WHERE visible=1 AND type=?",
    [type],
  )).first;

  // 용량은 명시적으로 요청할 때만 계산하고 동시에 원본을 여러 개 읽지 않는다.
  Future<void> measureSize(MediaRecord item) async {
    if (_sizeTask != null) return;
    final task = _measureSize(item);
    _sizeTask = task;
    try {
      await task;
    } finally {
      _sizeTask = null;
    }
  }

  Future<void> _measureSize(MediaRecord item) async {
    if (item.bytes != null) return;
    try {
      final bytes = await const MethodChannel(
        'swipe_clean/device',
      ).invokeMethod<int>('size', {'id': item.id});
      if (bytes != null) {
        await repository.db.update(
          'media_assets',
          {'bytes': bytes},
          where: 'id=? AND modified=?',
          whereArgs: [item.id, item.data['modified']],
        );
        revision.value++;
      }
    } catch (_) {
      /* 클라우드 전용 또는 접근 불가 항목은 용량 미확인으로 유지한다. */
    }
  }

  Future<void> decide(
    MediaRecord item,
    ReviewState state, {
    bool favorite = false,
  }) async {
    await repository.decide(item.id, state, favorite: favorite);
    HapticFeedback.lightImpact();
    revision.value++;
  }

  Future<void> undo() async {
    await repository.undo();
    revision.value++;
  }

  Future<int> deleteSelected(List<String> ids) async {
    if (deleting.value || busy.value) return 0;
    deleting.value = true;
    try {
      final eligible = <String>[];
      for (final id in ids) {
        final rows = await repository.db.query(
          'media_assets',
          where: 'id=? AND state=? AND visible=1',
          whereArgs: [id, 'pendingDeletion'],
        );
        if (rows.isNotEmpty) eligible.add(id);
      }
      final successful = await deletion.execute(eligible, confirmed: true);
      await repository.completeDeletion(successful);
      revision.value++;
      return successful.length;
    } finally {
      deleting.value = false;
      unawaited(sync());
    }
  }

  @override
  void onClose() {
    _debounce?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    PhotoManager.removeChangeCallback(_changed);
    PhotoManager.stopChangeNotify();
    super.onClose();
  }
}
