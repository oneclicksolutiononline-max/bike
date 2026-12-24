import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Persistent local SQLite database for offline-first ride recording,
/// point segments, transactional sync outbox, and scoped view caching.
class LocalDb {
  static Future<Database>? _db;

  @visibleForTesting
  static String? file;

  /// Account whose copies are read and written. Set at sign-in.
  static String owner = 'owner';
  static const int _version = 2;

  /// Opened once, also when two ask at the same time.
  static Future<Database> instance() =>
      _db ??= _open().onError((Object e, StackTrace at) {
        _db = null;
        Error.throwWithStackTrace(e, at);
      });

  static Future<Database> _open() async {
    final dbPath = file ?? p.join(await getDatabasesPath(), 'my_bike_v2.db');
    return openDatabase(
      dbPath,
      version: _version,
      // Every test gets its own.
      singleInstance: file == null,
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
            created_at TEXT NOT NULL,
            files_json TEXT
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
      },
      onUpgrade: (db, from, to) async {
        if (from < 2) {
          // Photos that wait together with their entry.
          await db.execute(
              'ALTER TABLE outbox_mutations ADD COLUMN files_json TEXT');
        }
      },
    );
  }

  @visibleForTesting
  static Future<void> close() async {
    final db = _db;
    _db = null;
    await (await db)?.close();
  }

  /// Until version 3.7 a phone held the records of one person, without a name
  /// on them. They get the name of the one who was signed in.
  static Future<void> claim(String person) async {
    final db = await instance();
    for (final table in ['rides_local', 'outbox_mutations']) {
      await db.update(table, {'owner_id': person}, where: "owner_id = 'owner'");
    }
  }

  /// Removes what [person] can read again from the server. What was not sent
  /// yet stays, locked, until the same person signs in again.
  static Future<void> forget(String person) async {
    final db = await instance();
    const waits = 'SELECT entity_id FROM outbox_mutations '
        'WHERE owner_id = ? AND entity_id IS NOT NULL';
    await db.transaction((t) async {
      await t.delete('local_cache', where: 'owner_id = ?', whereArgs: [person]);
      const gone = "owner_id = ? AND track_state = 'closed' "
          'AND local_id NOT IN ($waits)';
      await t.rawDelete(
          'DELETE FROM gps_points WHERE local_ride_id IN '
          '(SELECT local_id FROM rides_local WHERE $gone)',
          [person, person]);
      await t.delete('rides_local', where: gone, whereArgs: [person, person]);
    });
  }

  /// Everything of [person] on this phone, also what was not sent: they have
  /// deleted it.
  static Future<void> wipe(String person) async {
    final db = await instance();
    await db.transaction((t) async {
      await t.rawDelete(
          'DELETE FROM gps_points WHERE local_ride_id IN '
          '(SELECT local_id FROM rides_local WHERE owner_id = ?)',
          [person]);
      for (final table in ['rides_local', 'outbox_mutations', 'local_cache']) {
        await t.delete(table, where: 'owner_id = ?', whereArgs: [person]);
      }
    });
  }

  // ---------- Active / Local Rides ----------
  static Future<void> upsertLocalRide(Map<String, dynamic> ride) async {
    final db = await instance();
    await db.insert('rides_local', ride,
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// The trip and the entry that tells the server about it, both or neither.
  static Future<void> saveRide(String localId,
      {Map<String, Object?>? start,
      Map<String, Object?>? patch,
      Map<String, Object?>? mutation}) async {
    final db = await instance();
    await db.transaction((t) async {
      if (start != null) {
        await t.insert('rides_local', start,
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      if (patch != null) {
        await t.update('rides_local', patch,
            where: 'local_id = ?', whereArgs: [localId]);
      }
      if (mutation != null) {
        await t.insert('outbox_mutations', mutation,
            conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    });
  }

  static Future<Map<String, dynamic>?> _one(
      String table, String where, List<Object?> args,
      {String? orderBy}) async {
    final rows = await (await instance()).query(table,
        where: where, whereArgs: args, orderBy: orderBy, limit: 1);
    return rows.isEmpty ? null : Map<String, dynamic>.from(rows.first);
  }

  static Future<Map<String, dynamic>?> getActiveLocalRide() =>
      _one('rides_local', "owner_id = ? AND track_state != 'closed'", [owner],
          orderBy: 'start_at DESC');

  /// By the phone's id or the server's.
  static Future<Map<String, dynamic>?> ride(String id) =>
      _one('rides_local', 'local_id = ? OR server_id = ?', [id, id]);

  /// Trips that ended on this phone without the server being told.
  static Future<List<Map<String, dynamic>>> unfinishedRides() async => [
        for (final r in await (await instance()).query('rides_local',
            where: "owner_id = ? AND track_state = 'closed' "
                "AND sync_status != 'synced' AND local_id NOT IN "
                "(SELECT entity_id FROM outbox_mutations WHERE entity_type = 'ride_close' AND entity_id IS NOT NULL)",
            whereArgs: [owner],
            orderBy: 'start_at'))
          Map<String, dynamic>.from(r)
      ];

  /// Every point of a trip the server has is only needed for a while: the
  /// route, its speeds and all figures are kept there.
  static Future<int> tidyTrips({int days = 14, DateTime? now}) async {
    final db = await instance();
    final before = (now ?? DateTime.now())
        .toUtc()
        .subtract(Duration(days: days))
        .toIso8601String();
    return db.rawDelete(
        'DELETE FROM gps_points WHERE local_ride_id IN (SELECT local_id FROM rides_local '
        "WHERE track_state = 'closed' AND sync_status = 'synced' AND COALESCE(end_at, start_at) < ?)",
        [before]);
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

  /// A deleted trip leaves nothing of where it went.
  static Future<void> deleteRide(String localRideId) async {
    final db = await instance();
    await db.transaction((t) async {
      await t.delete('gps_points',
          where: 'local_ride_id = ?', whereArgs: [localRideId]);
      await t.delete('rides_local',
          where: 'local_id = ?', whereArgs: [localRideId]);
      await t.delete('outbox_mutations',
          where: 'entity_id = ?', whereArgs: [localRideId]);
    });
  }

  // ---------- Entries that wait to be sent ----------
  static Future<void> putMutation(Map<String, Object?> row) async =>
      (await instance()).insert('outbox_mutations', row,
          conflictAlgorithm: ConflictAlgorithm.replace);

  static Future<Map<String, dynamic>?> mutation(String id) =>
      _one('outbox_mutations', 'id = ?', [id]);

  static Future<List<Map<String, dynamic>>> mutations(String person) async => [
        for (final r in await (await instance()).query('outbox_mutations',
            where: 'owner_id = ?',
            whereArgs: [person],
            orderBy: 'created_at, rowid'))
          Map<String, dynamic>.from(r)
      ];

  static Future<int> _count(String where, String person) async {
    final r = await (await instance()).rawQuery(
        'SELECT COUNT(*) AS n FROM outbox_mutations WHERE owner_id = ? AND $where',
        [person]);
    return (r.firstOrNull?['n'] as int?) ?? 0;
  }

  static Future<int> pendingCount(String person) => _count('1 = 1', person);
  static Future<bool> hasPhotos(String person) async =>
      await _count("entity_type = 'photo'", person) > 0;
  static Future<int> attentionCount(String person) =>
      _count("status = 'needs_attention'", person);

  /// Whether a trip entry made before [item] is still on its way.
  static Future<bool> hasEarlierTrip(String person, Map item) async =>
      await _count(
          "entity_type LIKE 'ride!_%' ESCAPE '!' AND status != 'needs_attention' "
          "AND rowid < (SELECT rowid FROM outbox_mutations WHERE id = "
          "'${'${item['id']}'.replaceAll("'", "''")}')",
          person) >
      0;

  static Future<void> updateMutation(
          String id, Map<String, Object?> patch) async =>
      (await instance())
          .update('outbox_mutations', patch, where: 'id = ?', whereArgs: [id]);

  static Future<void> markMutationDone(String id) async => (await instance())
      .delete('outbox_mutations', where: 'id = ?', whereArgs: [id]);

  static Future<void> resetFailedMutations(String person) async =>
      (await instance()).update('outbox_mutations',
          {'status': 'pending', 'attempts': 0, 'next_retry_at': null},
          where: "status = 'needs_attention' AND owner_id = ?",
          whereArgs: [person]);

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
      var chars = 0;
      final rows = await db.rawQuery(
          'SELECT cache_key, LENGTH(payload_json) AS n FROM local_cache '
          'ORDER BY updated_at DESC');
      for (final (i, r) in rows.indexed) {
        chars += (r['n'] as int?) ?? 0;
        if (i >= maxCopies || (i > 0 && chars > maxChars)) {
          await db.delete('local_cache',
              where: 'cache_key = ?', whereArgs: [r['cache_key']]);
        }
      }
    }
  }

  /// Copies of answers kept on the phone; the least recently used go first.
  static const maxCopies = 120;
  static const maxChars = 12000000;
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
}
