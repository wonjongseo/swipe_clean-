import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

class AppDatabase {
  AppDatabase(this.db);
  final Database db;
  static Future<AppDatabase> open({String? path}) async => AppDatabase(
    await openDatabase(
      path ?? p.join(await getDatabasesPath(), 'swipe_clean.db'),
      version: 6,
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
      },
    ),
  );
  static Future<void> _addProtection(Database db) async {
    final columns = await db.rawQuery('PRAGMA table_info(media_assets)');
    if (!columns.any((column) => column['name'] == 'protected')) {
      await db.execute('ALTER TABLE media_assets ADD COLUMN protected INTEGER NOT NULL DEFAULT 0');
    }
    await db.execute('CREATE INDEX IF NOT EXISTS media_protected_page ON media_assets(visible,protected,created DESC,id)');
    await db.execute('CREATE INDEX IF NOT EXISTS media_goal_size ON media_assets(visible,protected,bytes DESC,id)');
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
