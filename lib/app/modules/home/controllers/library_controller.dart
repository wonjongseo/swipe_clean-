import 'dart:async';
import '../../../core/services/media/thumbnail_cache.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:photo_manager/photo_manager.dart';
import '../../../data/models/media_record.dart';
import '../../../data/models/media_scope.dart';
import '../../../data/models/media_order.dart';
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
  // 첫 동기화는 기준선으로만 사용하고, 이후 발견한 사진을 새 사진으로 분류한다.
  int? discoverySince;
  bool _discoveryLoaded = false;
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
  int _libraryGeneration = 0;
  String? _completedLibraryToken;
  int _completedGeneration = -1;
  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    PhotoManager.addChangeCallback(_changed);
    unawaited(PhotoManager.startChangeNotify().catchError((Object _) {}));
    unawaited(sync());
  }

  void _changed(MethodCall call) {
    _libraryGeneration++;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 600), () => sync());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(sync());
  }

  Future<String?> _nativeLibraryToken() async {
    try {
      return await const MethodChannel('swipe_clean/device').invokeMethod<String>('libraryToken');
    } catch (_) {
      return null;
    }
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
        _completedLibraryToken = null;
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
      final scanGeneration = _libraryGeneration;
      final token = permission.value == PermissionState.authorized ? await _nativeLibraryToken() : null;
      // Android 11+의 모든 외부 볼륨 version/generation이 동일할 때만 전체 재조회를 생략한다.
      // 권한 요청, 제한 권한, 변경 알림, 첫 실행, 네이티브 오류는 항상 전체 스캔으로 돌아간다.
      if (!request && ready.value && previous == permission.value && token != null &&
          token == _completedLibraryToken && scanGeneration == _completedGeneration &&
          scanGeneration == _libraryGeneration) {
        try {
          storage.assignAll(await const MethodChannel('swipe_clean/device')
              .invokeMapMethod<String,dynamic>('storage') ?? {});
        } catch (_) {}
        return;
      }
      _completedLibraryToken = null;
      final previousScan = int.tryParse(await repository.setting('lastDiscoverySync') ?? '');
      if (!_discoveryLoaded) {
        discoverySince = previousScan;
        _discoveryLoaded = true;
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      final scanTime = previousScan != null && previousScan >= now ? previousScan + 1 : now;
      await repository.db.execute(
        'CREATE TEMP TABLE IF NOT EXISTS scan_assets(id TEXT PRIMARY KEY,type INTEGER,created INTEGER,modified INTEGER,width INTEGER,height INTEGER,duration INTEGER)',
      );
      await repository.db.delete('scan_assets');
      indexed.value = 0;
      for (var page = 0; ; page++) {
        if (scanGeneration != _libraryGeneration) {
          ready.value=false;
          _resync=true;
          return;
        }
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
      final afterToken = token == null ? null : await _nativeLibraryToken();
      if (scanGeneration != _libraryGeneration || (token != null && token != afterToken)) {
        ready.value=false;
        _resync=true;
        return;
      }
      // 전체 스캔 성공 후 한 트랜잭션에서 메타데이터/가시성을 반영한다.
      final changed = await repository.db.transaction((txn) async {
        final changedIds = await txn.rawQuery(
          "SELECT id FROM (SELECT s.id FROM scan_assets s LEFT JOIN media_assets m ON s.id=m.id WHERE m.id IS NULL OR m.modified!=s.modified OR m.created!=s.created OR m.width!=s.width OR m.height!=s.height OR m.duration!=s.duration OR m.type!=s.type OR (m.visible=0 AND m.state!='deleted') OR (m.state='deleted' AND m.deleted_missing=1) UNION ALL SELECT m.id FROM media_assets m WHERE m.visible=1 AND m.id NOT IN (SELECT id FROM scan_assets)) LIMIT 1",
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
          'INSERT OR IGNORE INTO media_assets(id,type,created,modified,width,height,duration,first_seen) SELECT id,type,created,modified,width,height,duration,? FROM scan_assets',
          [previousScan == null ? 0 : scanTime],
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
        await txn.rawInsert(
          "INSERT OR REPLACE INTO app_settings(key,value) VALUES('lastDiscoverySync',?)",
          [scanTime.toString()],
        );
        return changedIds.isNotEmpty;
      });
      if (scanGeneration != _libraryGeneration) {
        ready.value=false;
        ThumbnailCache.clear();
        _resync=true;
        return;
      }
      if (changed || permission.value != previous) ThumbnailCache.clear();
      discoverySince ??= scanTime;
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
        // 보호 앨범 소속은 동기화마다 최신 상태를 확인한다.
        if (await _refreshProtectedAlbums(updated)) revision.value++;
        if (beforeAlbums != updated.map((a) => '${a.id}:${a.name}').join('|')) {
          revision.value++;
        }
        final finalToken = token == null ? null : await _nativeLibraryToken();
        if (token != null && token == finalToken && scanGeneration == _libraryGeneration) {
          _completedLibraryToken = token;
          _completedGeneration = scanGeneration;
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
      await _scanAlbum(album);
    } finally {
      _albumLoading = false;
      _drainSync();
    }
  }

  Future<void> _scanAlbum(AssetPathEntity album) async {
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
        // 이번 앱 정리에서 실제 삭제한 항목의 마지막 앨범 범위는 진행률용으로 보존한다.
        await txn.delete(
          'album_members',
          where: "album_id=? AND asset_id NOT IN (SELECT asset_id FROM album_scan) AND asset_id NOT IN (SELECT id FROM media_assets WHERE $_completed)",
          whereArgs: [album.id],
        );
        await txn.rawInsert(
          'INSERT OR IGNORE INTO album_members(album_id,asset_id) SELECT ?,asset_id FROM album_scan',
          [album.id],
        );
      });
  }

  // 누락된 보호 앨범은 안전하게 실패 처리한다. 실제 삭제 직전에 반드시 성공해야 한다.
  Future<bool> _refreshProtectedAlbums(List<AssetPathEntity> available) async {
    final rules = await repository.protectionAlbums();
    if (rules.isEmpty) return false;
    final map = {for (final album in available) album.id:album};
    for (final rule in rules) {
      final album = map[rule['album_id']];
      if (album == null) throw StateError('protected album unavailable');
      await _scanAlbum(album);
    }
    return true;
  }

  Future<bool> protectAlbum(AssetPathEntity album) async {
    if (busy.value || deleting.value || _albumLoading || !ready.value || !permission.value.hasAccess) return false;
    _albumLoading=true;
    try {
      await _scanAlbum(album);
      await repository.setAlbumProtection(album.id,album.name,true);
      revision.value++;
      return true;
    } finally {
      _albumLoading=false;
      _drainSync();
    }
  }

  Future<List<MediaRecord>> records({
    String? month,
    String? state,
    int? type,
    int offset = 0,
    String? albumId,
    bool favoritesOnly = false,
    MediaOrder order = MediaOrder.newest,
    int limit = 60,
    List<String>? ids,
  }) async {
    final args = <Object?>[];
    final filter = MediaScope(month: month, type: type, albumId: albumId, ids: ids).where(args);
    final conditions = <String>['visible=1', filter];
    if (state != null) {
      conditions.add('state=?');
      args.add(state);
    }
    if (favoritesOnly) conditions.add('favorite=1');
    return (await repository.db.query(
      'media_assets',
      where: conditions.join(' AND '),
      whereArgs: args,
      orderBy: order.sql,
      limit: limit.clamp(1, 500).toInt(),
      offset: offset,
    )).map(MediaRecord.new).toList();
  }

  Future<int> recordCount({String? state, int? type, bool favoritesOnly = false}) async {
    final conditions = <String>['visible=1'];
    final args = <Object?>[];
    if (state != null) {
      conditions.add('state=?');
      args.add(state);
    }
    if (type != null) {
      conditions.add('type=?');
      args.add(type);
    }
    if (favoritesOnly) conditions.add('favorite=1');
    final rows = await repository.db.rawQuery(
      'SELECT COUNT(*) total FROM media_assets WHERE ${conditions.join(' AND ')}', args,
    );
    return (rows.first['total'] as num).toInt();
  }

  // 실제 OS 성공 기록이 있고 현재 삭제 상태인 항목만 한 번씩 반영한다.
  static const _completed =
      "state='deleted' AND id IN (SELECT asset_id FROM cleanup_history)";
  static const _reviewScope = "(visible=1 OR ($_completed))";
  static const _reviewed =
      "(visible=1 AND state IN ('kept','pendingDeletion')) OR ($_completed)";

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
        "SELECT strftime('%Y-%m',created/1000,'unixepoch','localtime') month, COUNT(*) total, SUM($_reviewed) reviewed, MAX(CASE WHEN visible=1 THEN id END) cover FROM media_assets WHERE $_reviewScope${type == null ? '' : ' AND type=?'} GROUP BY month HAVING SUM(visible=1)>0 ORDER BY month DESC",
        type == null ? [] : [type],
      );

  Future<Map<String, Object?>> stats() {
    if (_stats == null || _statsRevision != revision.value) {
      _statsRevision = revision.value;
      _stats = repository.db
          .rawQuery(
            "SELECT COALESCE(SUM(visible=1),0) total, COUNT(*) reviewTotal, COALESCE(SUM($_reviewed),0) reviewed, COALESCE(SUM($_completed),0) completed, COALESCE(SUM(visible=1 AND type=1),0) photos, COALESCE(SUM(visible=1 AND type=2),0) videos, COALESCE(SUM(visible=1 AND favorite=1),0) favorites, COALESCE(SUM(visible=1 AND state='kept'),0) kept, COALESCE(SUM(visible=1 AND state='unreviewed'),0) remaining, COALESCE(SUM(visible=1 AND state='pendingDeletion'),0) pending, COALESCE(SUM(CASE WHEN visible=1 AND state='pendingDeletion' THEN bytes ELSE 0 END),0) bytes FROM media_assets WHERE $_reviewScope",
          )
          .then((rows) => rows.first);
    }
    return _stats!;
  }

  Future<Map<String, Object?>> statsForType(
    int type, {String? month, String? albumId, List<String>? ids}
  ) async {
    final args = <Object?>[];
    final filter = MediaScope(type: type, month: month, albumId: albumId, ids: ids).where(args);
    return (await repository.db.rawQuery(
      "SELECT COALESCE(SUM(visible=1),0) total, COUNT(*) reviewTotal, COALESCE(SUM($_reviewed),0) reviewed, COALESCE(SUM(visible=1 AND state='unreviewed'),0) remaining FROM media_assets WHERE $_reviewScope AND $filter",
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
    if (!applied) throw StateError('asset changed or protected');
    HapticFeedback.lightImpact();
    revision.value++;
  }

  /// 보존 목록 및 삭제 후보의 일괄 재분류는 DB에서만 처리한다.
  Future<int> updateManaged(
    List<MediaRecord> items, {
    ReviewState? state,
    bool? favorite,
  }) async {
    if (deleting.value || busy.value || !ready.value || !permission.value.hasAccess) {
      throw StateError('media unavailable');
    }
    final count = await repository.updateManaged(items, state: state, favorite: favorite);
    if (count > 0) revision.value++;
    return count;
  }

  Future<bool> setProtected(MediaRecord item, bool value) async {
    if (deleting.value || busy.value || !ready.value || !permission.value.hasAccess) return false;
    final applied = await repository.setProtected(item, value);
    if (applied) revision.value++;
    return applied;
  }

  Future<void> undo({MediaScope scope = const MediaScope()}) async {
    if (deleting.value || !ready.value || !permission.value.hasAccess) return;
    await repository.undo(scope: scope);
    revision.value++;
  }

  Future<int> deleteSelected(List<MediaRecord> items, {required bool confirmed}) async {
    if (!confirmed || items.isEmpty || items.length > 500 || deleting.value || busy.value || _albumLoading || !ready.value) return 0;
    deleting.value = true;
    final deleteGeneration = _libraryGeneration;
    try {
      final current = await PhotoManager.getPermissionState(
        requestOption: const PermissionRequestOption(),
      );
      if (!current.hasAccess || current != permission.value) return 0;
      // 보호 앨범을 현재 OS에서 전부 읽을 수 없다면 실제 삭제를 요청하지 않는다.
      try {
        if ((await repository.protectionAlbums()).isNotEmpty) {
          final available = await PhotoManager.getAssetPathList(type:RequestType.common,hasAll:false);
          await _refreshProtectedAlbums(available);
        }
      } catch (_) {
        Get.snackbar('appName'.tr,'protectedAlbumUnavailable'.tr);
        return 0;
      }
      final eligible = <String>[];
      for (final item in items) {
        final rows = await repository.db.query(
          'media_assets',
          where: "id=? AND state='pendingDeletion' AND visible=1 AND protected=0 AND modified=?",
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
        if (asset.createDateTime.millisecondsSinceEpoch != item.data['created'] ||
            asset.modifiedDateTime.millisecondsSinceEpoch != item.data['modified'] ||
            asset.typeInt != item.type ||
            asset.width != item.data['width'] ||
            asset.height != item.data['height'] ||
            asset.duration != item.data['duration']) {
          await repository.invalidateCandidate(item.id, item.data['modified'] as int);
          continue;
        }
        eligible.add(item.id);
      }
      // 네이티브 확인 직전에도 권한과 보호/분류 상태를 다시 확인한다.
      final finalPermission = await PhotoManager.getPermissionState(
        requestOption: const PermissionRequestOption(),
      );
      if (!finalPermission.hasAccess || finalPermission != current) return 0;
      final verified = <String>[];
      for (final id in eligible.toSet()) {
        final rows = await repository.db.query('media_assets',
          columns: ['id'],
          where: "id=? AND visible=1 AND protected=0 AND state='pendingDeletion'",
          whereArgs: [id], limit: 1);
        if (rows.isNotEmpty) verified.add(id);
      }
      if (deleteGeneration != _libraryGeneration) return 0;
      final successful = await deletion.execute(verified, confirmed: confirmed);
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
