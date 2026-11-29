import 'dart:async';
import '../../../core/services/media/thumbnail_cache.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:photo_manager/photo_manager.dart';
import '../../../data/models/media_record.dart';
import '../../../data/models/media_scope.dart';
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
  bool _requestOnResync = false;
  bool _albumLoading = false;
  final ready = false.obs;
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
    if (busy.value || deleting.value || _albumLoading) {
      _resync = true;
      _requestOnResync = _requestOnResync || request;
      return;
    }
    busy.value = true;
    error.value = '';
    try {
      final previous = permission.value;
      permission.value = request
          ? await PhotoManager.requestPermissionExtend()
          : await PhotoManager.getPermissionState(
              requestOption: const PermissionRequestOption(),
            );
      if (!permission.value.hasAccess) {
        ready.value = false;
        await repository.db.update('media_assets', {'visible': 0});
        ThumbnailCache.clear();
        albums.clear();
        revision.value++;
        return;
      }
      // 권한이 바뀌거나 처음 실행했다면 완료될 때까지 이전 목록을 사용하지 않는다.
      if (permission.value != previous || permission.value == PermissionState.limited) {
        ready.value = false;
      }
      await repository.db.execute(
        'CREATE TEMP TABLE IF NOT EXISTS scan_assets(id TEXT PRIMARY KEY,type INTEGER,created INTEGER,modified INTEGER,width INTEGER,height INTEGER,duration INTEGER)',
      );
      await repository.db.delete('scan_assets');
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
              'INSERT OR REPLACE INTO scan_assets VALUES(?,?,?,?,?,?,?)',
              [
                a.id, a.typeInt,
                a.createDateTime.millisecondsSinceEpoch,
                a.modifiedDateTime.millisecondsSinceEpoch,
                a.width, a.height, a.duration,
              ],
            );
          }
          await batch.commit(noResult: true);
        });
        indexed.value += items.length;
        if (items.length < 500) break;
        await Future<void>.delayed(Duration.zero);
      }
      final after = await PhotoManager.getPermissionState(
        requestOption: const PermissionRequestOption(),
      );
      if (after != permission.value) {
        permission.value = after;
        ready.value = false;
        await repository.db.update('media_assets', {'visible': 0});
        ThumbnailCache.clear();
        revision.value++;
        _resync = true;
        return;
      }
      // 전체 스캔 성공 후 한 트랜잭션에서 메타데이터/가시성을 반영한다.
      final changed = await repository.db.transaction((txn) async {
        final changedIds = await txn.rawQuery(
          "SELECT s.id FROM scan_assets s LEFT JOIN media_assets m ON s.id=m.id WHERE m.id IS NULL OR m.modified!=s.modified OR m.created!=s.created OR m.width!=s.width OR m.height!=s.height OR m.duration!=s.duration OR m.type!=s.type OR (m.visible=0 AND m.state!='deleted') OR (m.state='deleted' AND m.deleted_missing=1) UNION SELECT m.id FROM media_assets m WHERE m.visible=1 AND m.id NOT IN (SELECT id FROM scan_assets)",
        );
        // 변경된 사진은 기존 삭제 후보 및 해당 사진의 undo 기록을 무효화한다.
        const changedContent =
            'id IN (SELECT m.id FROM media_assets m JOIN scan_assets s ON s.id=m.id WHERE m.modified!=s.modified OR m.type!=s.type OR m.width!=s.width OR m.height!=s.height OR m.duration!=s.duration)';
        await txn.rawDelete(
          'DELETE FROM cleanup_actions WHERE asset_id IN (SELECT id FROM media_assets WHERE $changedContent)',
        );
        await txn.rawDelete(
          'DELETE FROM analysis_members WHERE asset_id IN (SELECT id FROM media_assets WHERE $changedContent)',
        );
        await txn.rawDelete(
          'DELETE FROM analysis_features WHERE $changedContent',
        );
        await txn.rawUpdate(
          "UPDATE media_assets SET state=CASE WHEN state='pendingDeletion' THEN 'unreviewed' ELSE state END,bytes=NULL WHERE $changedContent",
        );
        // 휴지통에서 복원된 사진은 새로 정리할 수 있게 한다.
        if (permission.value != PermissionState.limited) {
          await txn.rawUpdate(
            "UPDATE media_assets SET deleted_missing=1 WHERE state='deleted' AND id NOT IN (SELECT id FROM scan_assets) AND deleted_missing=0",
          );
        }
        await txn.rawUpdate(
          "UPDATE media_assets SET state='unreviewed',deleted_missing=0 WHERE state='deleted' AND deleted_missing=1 AND id IN (SELECT id FROM scan_assets)",
        );
        // 구형 SQLite에서도 작동하도록 UPSERT 대신 INSERT OR IGNORE + UPDATE를 사용한다.
        await txn.execute(
          'INSERT OR IGNORE INTO media_assets(id,type,created,modified,width,height,duration) SELECT id,type,created,modified,width,height,duration FROM scan_assets',
        );
        final fields = ['type', 'created', 'modified', 'width', 'height', 'duration'];
        final assignments = fields.map((field) =>
            '$field=(SELECT s.$field FROM scan_assets s WHERE s.id=media_assets.id)').join(',');
        final differences = fields.map((field) =>
            's.$field!=m.$field').join(' OR ');
        await txn.rawUpdate(
          'UPDATE media_assets SET $assignments WHERE id IN (SELECT m.id FROM media_assets m JOIN scan_assets s ON s.id=m.id WHERE $differences)',
        );
        await txn.rawUpdate(
          "UPDATE media_assets SET visible=CASE WHEN id IN (SELECT id FROM scan_assets) AND state!='deleted' THEN 1 ELSE 0 END WHERE visible!=CASE WHEN id IN (SELECT id FROM scan_assets) AND state!='deleted' THEN 1 ELSE 0 END",
        );
        return changedIds.isNotEmpty;
      });
      if (changed || permission.value != previous) ThumbnailCache.clear();
      ready.value = true;
      if (changed || permission.value != previous || revision.value == 0) {
        revision.value++;
      }
      try {
        final beforeAlbums = albums.map((a) => '${a.id}:${a.name}').join('|');
        final updated = await PhotoManager.getAssetPathList(
          type: RequestType.common, hasAll: false,
        );
        albums.assignAll(updated);
        if (beforeAlbums != updated.map((a) => '${a.id}:${a.name}').join('|')) {
          revision.value++;
        }
      } catch (_) {
        // 앨범이 일시적으로 실패해도 완료된 메타데이터 스캔은 유지한다.
      }
      try {
        storage.assignAll(
          await const MethodChannel('swipe_clean/device')
              .invokeMapMethod<String, dynamic>('storage') ?? {},
        );
      } catch (_) {}
    } catch (_) {
      error.value = 'loadError';
      // 실패한 스캔에서 삭제 여부를 추정하지 않는다.
    } finally {
      busy.value = false;
      _drainSync();
    }
  }

  void _drainSync() {
    if (_resync && !busy.value && !deleting.value && !_albumLoading) {
      final request = _requestOnResync;
      _requestOnResync = false;
      _resync = false;
      unawaited(sync(request: request));
    }
  }

  /// 앨범의 모든 ID를 페이지별로 임시 테이블에 저장하고 완료 시 교체한다.
  Future<void> prepareAlbum(AssetPathEntity album) async {
    if (_albumLoading || busy.value || deleting.value || !ready.value) {
      throw StateError('library busy');
    }
    _albumLoading = true;
    try {
      await repository.db.execute(
        'CREATE TEMP TABLE IF NOT EXISTS album_scan(asset_id TEXT PRIMARY KEY)',
      );
      await repository.db.delete('album_scan');
      for (var page = 0; ; page++) {
        final list = await album.getAssetListPaged(page: page, size: 200);
        final batch = repository.db.batch();
        for (final asset in list) {
          batch.rawInsert('INSERT OR IGNORE INTO album_scan VALUES(?)', [asset.id]);
        }
        await batch.commit(noResult: true);
        if (list.length < 200) break;
        await Future<void>.delayed(Duration.zero);
      }
      await repository.db.transaction((txn) async {
        await txn.delete('album_members', where: 'album_id=?', whereArgs: [album.id]);
        await txn.rawInsert(
          'INSERT INTO album_members(album_id,asset_id) SELECT ?,asset_id FROM album_scan',
          [album.id],
        );
      });
    } finally {
      _albumLoading = false;
      _drainSync();
    }
  }

  Future<List<MediaRecord>> records({
    String? month,
    String? state,
    int? type,
    int offset = 0,
    String? albumId,
  }) async {
    final args = <Object?>[];
    final filter = MediaScope(month: month, type: type, albumId: albumId).where(args);
    final conditions = <String>['visible=1', filter];
    if (state != null) {
      conditions.add('state=?');
      args.add(state);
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

  // 동일 revision과 타입에만 집계 결과를 재사용한다.
  Future<List<Map<String, Object?>>> months({int? type}) {
    if (_months == null || _monthsRevision != revision.value || type != _monthsType) {
      _monthsRevision = revision.value;
      _monthsType = type;
      _months = _loadMonths(type);
    }
    return _months!;
  }

  int? _monthsType;

  Future<List<Map<String, Object?>>> _loadMonths(int? type) =>
      repository.db.rawQuery(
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
    int type, {String? month, String? albumId}
  ) async {
    final args = <Object?>[];
    final filter = MediaScope(type: type, month: month, albumId: albumId).where(args);
    return (await repository.db.rawQuery(
      "SELECT COUNT(*) total, COALESCE(SUM(state='unreviewed'),0) remaining FROM media_assets WHERE visible=1 AND $filter",
      args,
    )).first;
  }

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
    if (deleting.value || !ready.value || !permission.value.hasAccess) {
      throw StateError('media unavailable');
    }
    final applied = await repository.decide(
      item.id, state, favorite: favorite,
      expectedModified: item.data['modified'] as int?,
    );
    if (!applied) throw StateError('asset changed');
    HapticFeedback.lightImpact();
    revision.value++;
  }

  Future<void> undo({MediaScope scope = const MediaScope()}) async {
    if (deleting.value || !ready.value || !permission.value.hasAccess) return;
    await repository.undo(scope: scope);
    revision.value++;
  }

  Future<int> deleteSelected(List<MediaRecord> items, {required bool confirmed}) async {
    if (!confirmed || items.isEmpty || deleting.value || busy.value || !ready.value) return 0;
    deleting.value = true;
    try {
      final current = await PhotoManager.getPermissionState(
        requestOption: const PermissionRequestOption(),
      );
      if (!current.hasAccess) return 0;
      final eligible = <String>[];
      for (final item in items) {
        final rows = await repository.db.query(
          'media_assets',
          where: "id=? AND state='pendingDeletion' AND visible=1 AND modified=?",
          whereArgs: [item.id, item.data['modified']],
        );
        if (rows.isEmpty) continue;
        // 최종 확인 후에도 접근/수정 상태를 검사한다. 변경된 후보는 다시 정리한다.
        AssetEntity? asset;
        try {
          asset = await AssetEntity.fromId(item.id);
        } catch (_) {
          continue;
        }
        if (asset == null) continue;
        if (asset.modifiedDateTime.millisecondsSinceEpoch != item.data['modified'] ||
            asset.typeInt != item.type ||
            asset.width != item.data['width'] ||
            asset.height != item.data['height'] ||
            asset.duration != item.data['duration']) {
          await repository.invalidateCandidate(item.id, item.data['modified'] as int);
          continue;
        }
        eligible.add(item.id);
      }
      final successful = await deletion.execute(eligible, confirmed: confirmed);
      await repository.completeDeletion(successful);
      revision.value++;
      return successful.length;
    } finally {
      deleting.value = false;
      final request = _requestOnResync;
      _requestOnResync = false;
      _resync = false;
      unawaited(sync(request: request));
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
