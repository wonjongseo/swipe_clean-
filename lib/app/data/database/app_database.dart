import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

class AppDatabase {
  AppDatabase(this.db);
  final Database db;
  static Future<AppDatabase> open({String? path}) async => AppDatabase(
    await openDatabase(
      path ?? p.join(await getDatabasesPath(), 'swipe_clean.db'),
      version: 9,
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) await _addPagingIndexes(db);
        if (oldVersion < 3) await _addAnalysis(db);
        if (oldVersion < 4) {
          await _addAlbumMembership(db);
          // 구버전 스크린샷/원본 분석 결과만 새 알고리즘으로 재생성한다.
          await db.delete('analysis_members');
          await db.delete('analysis_groups');
          await db.delete('analysis_features');
        }
        if (oldVersion < 5) await _addDiscovery(db);
        if (oldVersion < 6) await _addProtection(db);
        if (oldVersion < 7) await _addProtectionRules(db);
        if (oldVersion < 8) await _addRepresentatives(db);
        if (oldVersion < 9) await _addDerivedCategories(db);
      },
      onCreate: (db, version) async {
        await db.execute(
          "CREATE TABLE media_assets(id TEXT PRIMARY KEY, type INTEGER NOT NULL, created INTEGER NOT NULL, modified INTEGER NOT NULL, width INTEGER NOT NULL, height INTEGER NOT NULL, duration INTEGER NOT NULL, bytes INTEGER, state TEXT NOT NULL DEFAULT 'unreviewed', favorite INTEGER NOT NULL DEFAULT 0, visible INTEGER NOT NULL DEFAULT 1)",
        );
        await db.execute(
          'CREATE INDEX media_month ON media_assets(visible, created)',
        );
        await db.execute(
          'CREATE INDEX media_state ON media_assets(state, visible)',
        );
        await db.execute(
          'CREATE TABLE cleanup_actions(seq INTEGER PRIMARY KEY AUTOINCREMENT, asset_id TEXT NOT NULL, previous_state TEXT NOT NULL, previous_favorite INTEGER NOT NULL, created INTEGER NOT NULL)',
        );
        await db.execute(
          'CREATE TABLE cleanup_history(seq INTEGER PRIMARY KEY AUTOINCREMENT, asset_id TEXT NOT NULL, bytes INTEGER, created INTEGER NOT NULL)',
        );
        await db.execute(
          'CREATE TABLE app_settings(key TEXT PRIMARY KEY, value TEXT NOT NULL)',
        );
        await db.execute(
          'CREATE TABLE media_analysis(asset_id TEXT PRIMARY KEY, modified INTEGER NOT NULL, payload TEXT NOT NULL)',
        );
        await _addPagingIndexes(db);
        await _addAnalysis(db);
        await _addAlbumMembership(db);
        await _addDiscovery(db);
        await _addProtection(db);
        await _addProtectionRules(db);
        await _addRepresentatives(db);
        await _addDerivedCategories(db);
      },
    ),
  );
  static Future<void> _addDerivedCategories(Database db) async {
    await db.execute('CREATE TABLE IF NOT EXISTS smart_categories(asset_id TEXT PRIMARY KEY,modified INTEGER NOT NULL,category TEXT NOT NULL)');
    await db.execute('CREATE INDEX IF NOT EXISTS smart_category_name ON smart_categories(category,asset_id)');
    await db.execute('CREATE INDEX IF NOT EXISTS analysis_sha ON analysis_features(sha,modified,id)');
    await db.execute('CREATE TRIGGER IF NOT EXISTS smart_category_modified AFTER UPDATE OF modified ON media_assets WHEN OLD.modified!=NEW.modified BEGIN DELETE FROM smart_categories WHERE asset_id=NEW.id; END');
    await db.execute("CREATE TRIGGER IF NOT EXISTS smart_category_deleted AFTER UPDATE OF state ON media_assets WHEN NEW.state='deleted' BEGIN DELETE FROM smart_categories WHERE asset_id=NEW.id; DELETE FROM smart_tags WHERE asset_id=NEW.id; END");
  }

  static Future<void> _addRepresentatives(Database db) async {
    await db.execute('CREATE TABLE IF NOT EXISTS analysis_preferred(kind TEXT NOT NULL, asset_id TEXT NOT NULL, modified INTEGER NOT NULL, chosen_at INTEGER NOT NULL, PRIMARY KEY(kind,asset_id))');
  }

  static Future<void> _addProtection(Database db) async {
    final columns = await db.rawQuery('PRAGMA table_info(media_assets)');
    if (!columns.any((column) => column['name'] == 'protected')) {
      await db.execute('ALTER TABLE media_assets ADD COLUMN protected INTEGER NOT NULL DEFAULT 0');
    }
    await db.execute('CREATE INDEX IF NOT EXISTS media_protected_page ON media_assets(visible,protected,created DESC,id)');
    await db.execute('CREATE INDEX IF NOT EXISTS media_goal_size ON media_assets(visible,protected,bytes DESC,id)');
  }

  /// 개별 보호와 규칙 보호를 분리한다. 유효 보호 플래그는 기존 모든 삭제 경로에서 사용한다.
  static Future<void> _addProtectionRules(Database db) async {
    final columns = await db.rawQuery('PRAGMA table_info(media_assets)');
    if (!columns.any((column) => column['name'] == 'manual_protected')) {
      await db.execute('ALTER TABLE media_assets ADD COLUMN manual_protected INTEGER NOT NULL DEFAULT 0');
      await db.execute('UPDATE media_assets SET manual_protected=protected');
    }
    await db.execute('CREATE TABLE IF NOT EXISTS protection_ranges(start INTEGER NOT NULL,end INTEGER NOT NULL,PRIMARY KEY(start,end),CHECK(start<end))');
    await db.execute('CREATE TABLE IF NOT EXISTS protection_albums(album_id TEXT PRIMARY KEY,label TEXT NOT NULL)');
    await db.execute('CREATE TABLE IF NOT EXISTS smart_tags(asset_id TEXT NOT NULL,tag TEXT NOT NULL,PRIMARY KEY(asset_id,tag))');
    await db.execute('CREATE INDEX IF NOT EXISTS smart_tags_name ON smart_tags(tag,asset_id)');
    const effective = '''CASE WHEN manual_protected=1 OR EXISTS(
      SELECT 1 FROM protection_ranges r WHERE media_assets.created>=r.start AND media_assets.created<r.end)
      OR EXISTS(SELECT 1 FROM album_members a JOIN protection_albums p ON p.album_id=a.album_id
        WHERE a.asset_id=media_assets.id) THEN 1 ELSE 0 END''';
    // 규칙 추가, 신규/수정 사진, 앨범 소속 변경 모두 동일한 보호 상태를 계산한다.
    await db.execute('''CREATE TRIGGER IF NOT EXISTS protection_media_insert AFTER INSERT ON media_assets BEGIN
      UPDATE media_assets SET manual_protected=CASE WHEN NEW.protected=1 THEN 1 ELSE NEW.manual_protected END WHERE id=NEW.id;
      UPDATE media_assets SET protected=$effective WHERE id=NEW.id AND protected!=$effective;
    END''');
    await db.execute('''CREATE TRIGGER IF NOT EXISTS protection_media_update AFTER UPDATE OF created,manual_protected ON media_assets BEGIN
      UPDATE media_assets SET protected=$effective WHERE id=NEW.id AND protected!=$effective;
    END''');
    await db.execute("""CREATE TRIGGER IF NOT EXISTS protection_candidate_guard AFTER UPDATE OF protected ON media_assets
      WHEN NEW.protected=1 AND OLD.protected!=1 BEGIN
      UPDATE media_assets SET state='unreviewed' WHERE id=NEW.id AND state='pendingDeletion';
      DELETE FROM cleanup_actions WHERE asset_id=NEW.id;
    END""");
    await db.execute("""CREATE TRIGGER IF NOT EXISTS protection_pending_guard BEFORE UPDATE OF state ON media_assets
      WHEN NEW.state='pendingDeletion' AND NEW.protected=1 BEGIN
      SELECT RAISE(ABORT,'protected media');
    END""");
    for (final op in ['INSERT','DELETE']) {
      final row = op == 'INSERT' ? 'NEW' : 'OLD';
      await db.execute('''CREATE TRIGGER IF NOT EXISTS protection_range_${op.toLowerCase()} AFTER $op ON protection_ranges BEGIN
        UPDATE media_assets SET protected=$effective WHERE created>=$row.start AND created<$row.end AND protected!=$effective;
      END''');
      await db.execute('''CREATE TRIGGER IF NOT EXISTS protection_album_${op.toLowerCase()} AFTER $op ON protection_albums BEGIN
        UPDATE media_assets SET protected=$effective WHERE id IN (SELECT asset_id FROM album_members WHERE album_id=$row.album_id) AND protected!=$effective;
      END''');
      await db.execute('''CREATE TRIGGER IF NOT EXISTS protection_member_${op.toLowerCase()} AFTER $op ON album_members
        WHEN EXISTS(SELECT 1 FROM protection_albums WHERE album_id=$row.album_id) BEGIN
        UPDATE media_assets SET protected=$effective WHERE id=$row.asset_id AND protected!=$effective;
      END''');
    }
  }

  static Future<void> _addDiscovery(Database db) async {
    final columns = await db.rawQuery('PRAGMA table_info(media_assets)');
    if (!columns.any((column) => column['name'] == 'first_seen')) {
      await db.execute('ALTER TABLE media_assets ADD COLUMN first_seen INTEGER NOT NULL DEFAULT 0');
    }
    await db.execute('CREATE INDEX IF NOT EXISTS media_discovered ON media_assets(visible, first_seen)');
    await db.execute('CREATE INDEX IF NOT EXISTS cleanup_actions_created ON cleanup_actions(created, asset_id)');
    await db.execute('CREATE INDEX IF NOT EXISTS cleanup_history_created ON cleanup_history(created, asset_id)');
  }

  static Future<void> _addAlbumMembership(Database db) async {
    await db.execute(
      'CREATE TABLE IF NOT EXISTS album_members(album_id TEXT NOT NULL, asset_id TEXT NOT NULL, PRIMARY KEY(album_id,asset_id))',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS album_asset ON album_members(asset_id)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS analysis_member_asset ON analysis_members(asset_id)',
    );
    final columns = await db.rawQuery('PRAGMA table_info(media_assets)');
    if (!columns.any((column) => column['name'] == 'deleted_missing')) {
      await db.execute(
        'ALTER TABLE media_assets ADD COLUMN deleted_missing INTEGER NOT NULL DEFAULT 0',
      );
    }
  }

  static Future<void> _addPagingIndexes(Database db) async {
    await db.execute(
      'CREATE INDEX IF NOT EXISTS media_review_page ON media_assets(visible, state, created DESC, id)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS media_all_page ON media_assets(visible, created DESC, id)',
    );
  }

  static Future<void> _addAnalysis(Database db) async {
    await db.execute(
      'CREATE TABLE IF NOT EXISTS analysis_features(id TEXT PRIMARY KEY,modified INTEGER NOT NULL,version INTEGER NOT NULL,hash TEXT,sharpness REAL,exposure REAL,sha TEXT,bytes INTEGER,screenshot INTEGER NOT NULL DEFAULT 0)',
    );
    await db.execute(
      'CREATE TABLE IF NOT EXISTS analysis_groups(id INTEGER PRIMARY KEY,kind TEXT NOT NULL,recommended TEXT NOT NULL)',
    );
    await db.execute(
      'CREATE TABLE IF NOT EXISTS analysis_members(group_id INTEGER NOT NULL,asset_id TEXT NOT NULL,PRIMARY KEY(group_id,asset_id))',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS analysis_size ON analysis_features(bytes)',
    );
    await db.execute(
      'CREATE TABLE IF NOT EXISTS daily_usage(day TEXT PRIMARY KEY,used INTEGER NOT NULL DEFAULT 0,bonus INTEGER NOT NULL DEFAULT 0)',
    );
    await db.execute(
      'CREATE TABLE IF NOT EXISTS review_events(id INTEGER PRIMARY KEY AUTOINCREMENT,asset_id TEXT NOT NULL,state TEXT NOT NULL,created INTEGER NOT NULL)',
    );
  }
}
