import 'dart:convert';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Persistent local SQLite database for offline-first ride recording,
/// point segments, transactional sync outbox, and scoped view caching.
class LocalDb {
  static Database? _db;

  /// Account whose copies are read and written. Set at sign-in.
  static String owner = 'owner';
  static const int _version = 1;

  static Future<Database> instance() async {
    if (_db != null) return _db!;
    final dir = await getDatabasesPath();
    final dbPath = p.join(dir, 'my_bike_v2.db');
    _db = await openDatabase(
      dbPath,
      version: _version,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE IF NOT EXISTS rides_local (
            local_id TEXT PRIMARY KEY,
            server_id TEXT,
            bike_id TEXT NOT NULL,
            owner_id TEXT NOT NULL DEFAULT 'owner',
            business_date TEXT NOT NULL,
            ride_purpose TEXT NOT NULL DEFAULT 'personal',
            distance_mode TEXT NOT NULL DEFAULT 'gps_only',
            track_state TEXT NOT NULL DEFAULT 'idle',
            start_odo_m INTEGER,
            end_odo_m INTEGER,
            start_at TEXT NOT NULL,
            end_at TEXT,
            start_place TEXT,
            end_place TEXT,
            destination_lat REAL,
            destination_lng REAL,
            planned_distance_m INTEGER,
            planned_duration_sec INTEGER,
            planned_polyline TEXT,
            gps_distance_m REAL NOT NULL DEFAULT 0,
            moving_ms INTEGER NOT NULL DEFAULT 0,
            idle_ms INTEGER NOT NULL DEFAULT 0,
            paused_ms INTEGER NOT NULL DEFAULT 0,
            gap_count INTEGER NOT NULL DEFAULT 0,
            current_segment INTEGER NOT NULL DEFAULT 0,
            stops_json TEXT NOT NULL DEFAULT '[]',
            note TEXT,
            sync_status TEXT NOT NULL DEFAULT 'saved_local',
            updated_at TEXT NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE IF NOT EXISTS gps_points (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            local_ride_id TEXT NOT NULL,
            segment_index INTEGER NOT NULL,
            seq INTEGER NOT NULL,
            lat REAL NOT NULL,
            lng REAL NOT NULL,
            accuracy_m REAL NOT NULL,
            speed_mps REAL,
            bearing REAL,
            time_ms INTEGER NOT NULL,
            mono_ms INTEGER NOT NULL,
            is_gap_after INTEGER NOT NULL DEFAULT 0
          )
        ''');
        await db.execute(
            'CREATE INDEX IF NOT EXISTS idx_gps_ride_seg ON gps_points(local_ride_id, segment_index, seq)');

        await db.execute('''
          CREATE TABLE IF NOT EXISTS outbox_mutations (
            id TEXT PRIMARY KEY,
            owner_id TEXT NOT NULL DEFAULT 'owner',
            entity_type TEXT NOT NULL,
            entity_id TEXT,
            method TEXT NOT NULL,
            path TEXT NOT NULL,
            body_json TEXT,
            idem_key TEXT NOT NULL,
            depends_on TEXT,
            status TEXT NOT NULL DEFAULT 'pending',
            attempts INTEGER NOT NULL DEFAULT 0,
            last_error TEXT,
            next_retry_at TEXT,
            created_at TEXT NOT NULL
          )
        ''');
        await db.execute(
            'CREATE INDEX IF NOT EXISTS idx_outbox_status ON outbox_mutations(status, created_at)');

        await db.execute('''
          CREATE TABLE IF NOT EXISTS local_cache (
            cache_key TEXT PRIMARY KEY,
            owner_id TEXT NOT NULL DEFAULT 'owner',
            payload_json TEXT NOT NULL,
            updated_at TEXT NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE IF NOT EXISTS saved_places_local (
            id TEXT PRIMARY KEY,
            owner_id TEXT NOT NULL DEFAULT 'owner',
            label TEXT NOT NULL,
            lat REAL NOT NULL,
            lng REAL NOT NULL,
            place_id TEXT,
            kind TEXT NOT NULL DEFAULT 'saved',
            use_count INTEGER NOT NULL DEFAULT 1,
            last_used_at TEXT NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE IF NOT EXISTS drafts (
            draft_key TEXT PRIMARY KEY,
            payload_json TEXT NOT NULL,
            updated_at TEXT NOT NULL
          )
        ''');
      },
    );
    return _db!;
  }

  /// Removes everything of the signed-in person from this phone.
  static Future<void> wipe() async {
    final db = await instance();
    await db.transaction((t) async {
      for (final table in [
        'rides_local',
        'gps_points',
        'outbox_mutations',
        'local_cache',
        'saved_places_local',
        'drafts',
      ]) {
        await t.delete(table);
      }
    });
  }

  // ---------- Active / Local Rides ----------
  static Future<void> upsertLocalRide(Map<String, dynamic> ride) async {
    final db = await instance();
    await db.insert('rides_local', ride,
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  static Future<Map<String, dynamic>?> getActiveLocalRide(
      {String? bikeId}) async {
    final db = await instance();
    final rows = bikeId != null
        ? await db.query(
            'rides_local',
            where: "bike_id = ? AND track_state != 'closed'",
            whereArgs: [bikeId],
            orderBy: 'start_at DESC',
            limit: 1,
          )
        : await db.query(
            'rides_local',
            where: "track_state != 'closed'",
            orderBy: 'start_at DESC',
            limit: 1,
          );
    return rows.isEmpty ? null : Map<String, dynamic>.from(rows.first);
  }

  static Future<List<Map<String, dynamic>>> listLocalRides(
      {String? bikeId, int limit = 50}) async {
    final db = await instance();
    final rows = bikeId != null
        ? await db.query('rides_local',
            where: 'bike_id = ?',
            whereArgs: [bikeId],
            orderBy: 'start_at DESC',
            limit: limit)
        : await db.query('rides_local', orderBy: 'start_at DESC', limit: limit);
    return rows.map((r) => Map<String, dynamic>.from(r)).toList();
  }

  static Future<void> updateLocalRide(
      String localId, Map<String, dynamic> patch) async {
    final db = await instance();
    await db.update('rides_local', patch,
        where: 'local_id = ?', whereArgs: [localId]);
  }

  // ---------- GPS Points ----------
  static Future<void> insertGpsPoint(Map<String, dynamic> pt) async {
    final db = await instance();
    await db.insert('gps_points', pt);
  }

  static Future<List<Map<String, dynamic>>> getGpsPoints(
      String localRideId) async {
    final db = await instance();
    final rows = await db.query(
      'gps_points',
      where: 'local_ride_id = ?',
      whereArgs: [localRideId],
      orderBy: 'segment_index ASC, seq ASC, id ASC',
    );
    return rows.map((r) => Map<String, dynamic>.from(r)).toList();
  }

  static Future<void> deleteGpsPoints(String localRideId) async {
    final db = await instance();
    await db.delete('gps_points',
        where: 'local_ride_id = ?', whereArgs: [localRideId]);
  }

  // ---------- Transactional Outbox ----------
  static Future<void> enqueueMutation({
    required String id,
    required String entityType,
    String? entityId,
    required String method,
    required String path,
    Map<String, dynamic>? body,
    required String idemKey,
    String? dependsOn,
  }) async {
    final db = await instance();
    await db.insert(
      'outbox_mutations',
      {
        'id': id,
        'owner_id': 'owner',
        'entity_type': entityType,
        'entity_id': entityId,
        'method': method,
        'path': path,
        'body_json': body != null ? jsonEncode(body) : null,
        'idem_key': idemKey,
        'depends_on': dependsOn,
        'status': 'pending',
        'attempts': 0,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  static Future<List<Map<String, dynamic>>> pendingMutations(
      {int limit = 30}) async {
    final db = await instance();
    final rows = await db.query(
      'outbox_mutations',
      where: "status IN ('pending', 'retry')",
      orderBy: 'created_at ASC',
      limit: limit,
    );
    return rows.map((r) => Map<String, dynamic>.from(r)).toList();
  }

  static Future<int> pendingCount() async {
    final db = await instance();
    final r = await db.rawQuery(
        "SELECT COUNT(*) AS cnt FROM outbox_mutations WHERE status IN ('pending', 'retry', 'needs_attention')");
    return (r.first['cnt'] as int?) ?? 0;
  }

  static Future<int> attentionCount() async {
    final db = await instance();
    final r = await db.rawQuery(
        "SELECT COUNT(*) AS cnt FROM outbox_mutations WHERE status = 'needs_attention'");
    return (r.first['cnt'] as int?) ?? 0;
  }

  static Future<void> markMutationDone(String id) async {
    final db = await instance();
    await db.delete('outbox_mutations', where: 'id = ?', whereArgs: [id]);
  }

  static Future<void> markMutationRetry(
      String id, int attempts, String error, DateTime nextRetry,
      {bool terminal = false}) async {
    final db = await instance();
    await db.update(
      'outbox_mutations',
      {
        'status': terminal ? 'needs_attention' : 'retry',
        'attempts': attempts,
        'last_error': error,
        'next_retry_at': nextRetry.toUtc().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  static Future<void> resetFailedMutations() async {
    final db = await instance();
    await db.update(
      'outbox_mutations',
      {'status': 'pending', 'attempts': 0, 'next_retry_at': null},
      where: "status = 'needs_attention'",
    );
  }

  // ---------- Scoped Cache ----------
  static Future<void> writeCache(String key, Map<String, dynamic> data,
      {String? ownerId}) async {
    final db = await instance();
    await db.insert(
      'local_cache',
      {
        'cache_key': '${ownerId ?? owner}::$key',
        'owner_id': ownerId ?? owner,
        'payload_json': jsonEncode(data),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    // Now and then, so the copies cannot grow without end.
    if (_writes++ % 20 == 0) {
      await db.delete('local_cache',
          where: 'cache_key NOT IN (SELECT cache_key FROM local_cache '
              'ORDER BY updated_at DESC LIMIT $maxCopies)');
    }
  }

  /// Copies of answers kept on the phone; the least recently used go first.
  static const maxCopies = 120;
  static int _writes = 0;

  static Future<Map<String, dynamic>?> readCache(String key,
      {String? ownerId}) async {
    final db = await instance();
    final rows = await db.query(
      'local_cache',
      where: 'cache_key = ?',
      whereArgs: ['${ownerId ?? owner}::$key'],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final now = DateTime.now().toUtc();
    final used = DateTime.tryParse('${rows.first['updated_at']}');
    if (used == null || now.difference(used).inHours >= 24) {
      await db.update('local_cache', {'updated_at': now.toIso8601String()},
          where: 'cache_key = ?', whereArgs: ['${ownerId ?? owner}::$key']);
    }
    try {
      return jsonDecode(rows.first['payload_json'] as String)
          as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  // ---------- Saved Places (Offline Cache) ----------
  static Future<void> upsertPlace(Map<String, dynamic> place) async {
    final db = await instance();
    await db.insert('saved_places_local', place,
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  static Future<List<Map<String, dynamic>>> listPlaces() async {
    final db = await instance();
    final rows = await db.query('saved_places_local',
        orderBy: 'use_count DESC, last_used_at DESC', limit: 50);
    return rows.map((r) => Map<String, dynamic>.from(r)).toList();
  }

  // ---------- Drafts ----------
  static Future<void> saveDraft(
      String key, Map<String, dynamic> payload) async {
    final db = await instance();
    await db.insert(
      'drafts',
      {
        'draft_key': key,
        'payload_json': jsonEncode(payload),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  static Future<Map<String, dynamic>?> readDraft(String key) async {
    final db = await instance();
    final rows = await db.query('drafts',
        where: 'draft_key = ?', whereArgs: [key], limit: 1);
    if (rows.isEmpty) return null;
    try {
      return jsonDecode(rows.first['payload_json'] as String)
          as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  static Future<void> clearDraft(String key) async {
    final db = await instance();
    await db.delete('drafts', where: 'draft_key = ?', whereArgs: [key]);
  }
}
