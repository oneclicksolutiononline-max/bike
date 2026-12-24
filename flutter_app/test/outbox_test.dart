// Entries and trips made without a connection, or when the app was stopped.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_bike/api_client.dart';
import 'package:my_bike/data/local_db.dart';
import 'package:my_bike/services/gps_tracker.dart';
import 'package:my_bike/services/sync_engine.dart';
import 'package:my_bike/services/vault.dart';
import 'package:my_bike/state/account.dart';
import 'package:my_bike/state/bike_store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'support/app.dart';
import 'support/fakes.dart';

/// A server that saves an entry once per key and can lose its answer.
class _Server extends FakeApi {
  /// While set, a photo is on its way and does not arrive.
  Completer<ApiResult>? slowPhoto, slowEntry;
  @override
  Future<ApiResult> upload(File file, String category,
      {String? bikeId, String? uploadId}) async {
    final r =
        await super.upload(file, category, bikeId: bikeId, uploadId: uploadId);
    return offline ? r : await (slowPhoto?.future ?? Future.value(r));
  }

  final saved = <String, Map<String, dynamic>>{};
  bool loseAnswer = false;
  int status = 200;
  var rides = 0;

  @override
  Future<ApiResult> send(String method, String path,
      {Map<String, dynamic>? body,
      String? idemKey,
      Duration timeout = const Duration(seconds: 25)}) async {
    if (offline) return ApiResult(0, false, {'offline': true, 'error': 'x'});
    if (slowEntry != null) await slowEntry!.future;
    writes.add('$method $path');
    keys.add(idemKey);
    bodies[path] = jsonDecode(jsonEncode(body)) as Map<String, dynamic>;
    if (status != 200) {
      return ApiResult(status, false, {'error': 'Refused $status'});
    }
    saved.putIfAbsent(
        idemKey!,
        () => {
              'path': path,
              if (path.endsWith('/start')) 'ride': {'id': 'srv_${++rides}'},
              ...?body,
            });
    if (loseAnswer) return ApiResult(0, false, {'offline': true});
    return ApiResult(200, true, saved[idemKey]!);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late _Server server;
  setUp(() async {
    mockPlugins();
    dir = await Directory.systemTemp.createTemp('outbox');
    LocalDb.file = '${dir.path}/phone.db';
    LocalDb.owner = 'asha';
    server = _Server();
  });
  tearDown(() async {
    await LocalDb.close();
    await dir.delete(recursive: true);
  });

  /// The app was stopped and opened again.
  Future<SyncEngine> reopen() async {
    await LocalDb.close();
    return SyncEngine(server);
  }

  Future<Outcome> bill(SyncEngine s,
          {String id = 'bill-1', num amount = 500}) =>
      s.submit(
          id: id,
          type: 'maintenance',
          path: '/api/maintenance',
          body: {'client_id': id, 'labour': amount, 'vendor_name': 'Garage'});

  test('a bill whose answer was lost is sent again under the same id',
      () async {
    var sync = SyncEngine(server);
    server.loseAnswer = true;
    final first = await bill(sync);
    expect((first.sent, first.kept), (false, true));
    sync = await reopen();
    await sync.refreshCounts();
    expect(sync.pendingCount, 1);
    server.loseAnswer = false;
    await sync.flush(force: true);
    expect(server.keys, ['bill-1', 'bill-1']);
    expect(server.saved.length, 1);
    expect(sync.pendingCount, 0);
  });

  test('"saved on this phone" is only said when it really is', () async {
    final sync = SyncEngine(server);
    server.offline = true;
    expect((await bill(sync)).kept, true);
    expect((await LocalDb.mutation('bill-1')), isNotNull);
    await LocalDb.close();
    LocalDb.file = '${dir.path}/missing/phone.db/x';
    File('${dir.path}/missing').writeAsStringSync('no folder');
    final r = await bill(sync, id: 'bill-2');
    expect((r.ok, r.error), (false, 'It could not be saved on this phone.'));
    LocalDb.file = '${dir.path}/phone.db';
  });

  test('a refused entry can be corrected; one refused later is kept', () async {
    final sync = SyncEngine(server);
    server.status = 422;
    final r = await bill(sync);
    expect((r.ok, r.error), (false, 'Refused 422'));
    expect(sync.pendingCount, 0);
    server.offline = true;
    await bill(sync);
    server.offline = false;
    await sync.flush(force: true);
    await sync.refreshCounts();
    expect((sync.pendingCount, sync.attentionCount), (1, 1));
    expect((await sync.waiting()).single.problem, 'Refused 422');
    // Nothing gives up by itself, however long the server is down.
    server.status = 503;
    for (var i = 0; i < 12; i++) {
      await sync.flush(force: true);
    }
    expect((sync.pendingCount, sync.attentionCount), (1, 0));
    server.status = 200;
    await sync.flush(force: true);
    expect((sync.pendingCount, server.saved.length), (0, 1));
  });

  test('waits longer after each try and stops when signed out', () async {
    final sync = SyncEngine(server);
    server.status = 401;
    await bill(sync);
    await bill(sync, id: 'bill-2');
    server.writes.clear();
    await sync.flush();
    expect(server.writes, isEmpty, reason: 'it is not time yet');
    await sync.flush(force: true);
    expect(server.writes.length, 1, reason: 'the second would fail as well');
    final wait = DateTime.parse(
            '${(await LocalDb.mutation('bill-1'))!['next_retry_at']}')
        .difference(DateTime.now());
    expect(wait.inSeconds, inInclusiveRange(28, 40));
    expect(sync.pendingCount, 2);
  });

  test('what waits is locked on the phone', () async {
    server.offline = true;
    await bill(SyncEngine(server));
    await LocalDb.close();
    final raw = latin1.decode(File('${dir.path}/phone.db').readAsBytesSync());
    expect(raw.contains('Garage'), false);
    expect(raw.contains('/api/maintenance'), true);
    Vault.forgetKey();
    expect((await (await reopen()).waiting()).single.body['vendor_name'],
        'Garage');
  });

  test('entries stay with the person who made them', () async {
    final account = Account(server);
    await account.set({...sampleUser, 'id': 'asha'});
    server.offline = true;
    await bill(SyncEngine(server));
    // Someone else signs in on the same phone.
    await account.set({...sampleUser, 'id': 'ravi'});
    server.offline = false;
    final his = SyncEngine(server);
    await his.flush(force: true);
    expect(his.pendingCount, 0);
    expect(await his.waiting(), isEmpty);
    expect(server.saved, isEmpty);
    await account.clear();
    expect(LocalDb.owner, 'owner');
    await account.set({...sampleUser, 'id': 'asha'});
    final hers = SyncEngine(server);
    // An engine from before the change of person sends nothing any more.
    await his.flush(force: true);
    expect(server.saved, isEmpty);
    await hers.flush(force: true);
    expect(server.saved.keys, ['bill-1']);
  });

  test('entries of version 3.7 are taken over and sent', () async {
    final old =
        await openDatabase(LocalDb.file!, version: 1, onCreate: (db, _) async {
      await db.execute(
          'CREATE TABLE outbox_mutations (id TEXT PRIMARY KEY, owner_id TEXT NOT NULL, entity_type TEXT NOT NULL, entity_id TEXT, method TEXT NOT NULL, path TEXT NOT NULL, body_json TEXT, idem_key TEXT NOT NULL, depends_on TEXT, status TEXT NOT NULL, attempts INTEGER NOT NULL DEFAULT 0, last_error TEXT, next_retry_at TEXT, created_at TEXT NOT NULL)');
      await db.execute(
          'CREATE TABLE rides_local (local_id TEXT PRIMARY KEY, server_id TEXT, owner_id TEXT NOT NULL, track_state TEXT, sync_status TEXT, start_at TEXT)');
    });
    await old.insert('outbox_mutations', {
      'id': 'mut_1',
      'owner_id': 'owner',
      'entity_type': 'money',
      'entity_id': 'c1',
      'method': 'POST',
      'path': '/api/fuel',
      'body_json': '{"client_id":"c1","amount":300}',
      'idem_key': 'mut_1',
      'status': 'retry',
      'created_at': '2026-12-01T00:00:00Z',
    });
    await old.close();
    LocalDb.owner = 'owner';
    await Account(server).set({...sampleUser, 'id': 'asha'});
    final sync = SyncEngine(server);
    await sync.flush(force: true);
    expect(server.saved['mut_1']!['amount'], 300);
    expect(sync.pendingCount, 0);
  });

  test('a photo goes along with its entry and is uploaded once', () async {
    final photo = File('${dir.path}/camera.jpg')..writeAsBytesSync([1, 2, 3]);
    final sync = SyncEngine(server);
    server.offline = true;
    final r = await sync.submit(
        id: 'e1',
        type: 'expense',
        path: '/api/expenses',
        body: {'receipt_photo_key': 'file:p1', 'amount': 20},
        files: [PendingFile('p1', photo.path, 'receipt', 'b1')]);
    expect(r.kept, true);
    // Android cleans up what the camera left behind.
    photo.deleteSync();
    server
      ..offline = false
      ..status = 503;
    await sync.flush(force: true);
    expect(server.uploads, ['receipt/p1']);
    server.status = 200;
    await (await reopen()).flush(force: true);
    expect(server.uploads.length, 1);
    expect(server.saved['e1']!['receipt_photo_key'], 'receipt/p1.jpg');
  });

  group('petrol where the internet is weak', () {
    const id = '0f8fad5b-d9cb-469f-a165-70867728950e';
    late File photo;
    setUp(() => photo = File('${dir.path}/camera.jpg')
      ..writeAsBytesSync([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3]));
    Future<Outcome> fill(SyncEngine s, {bool withPhoto = true}) =>
        s.submit(id: 'f1', type: 'fuel', path: '/api/fuel', body: {
          'bike_id': 'b1',
          'qty_l': 2.78,
          'filled_at': DateTime.now().toUtc().toIso8601String(),
          if (withPhoto) 'receipt_photo_key': 'file:$id',
        }, files: [
          if (withPhoto) PendingFile(id, photo.path, 'receipt', 'b1')
        ]);

    test('the entry never waits for its photo', () async {
      final sync = SyncEngine(server);
      server.slowPhoto = Completer();
      final r = await fill(sync);
      expect(r.sent, true);
      expect(server.saved['f1']!['receipt_photo_key'], 'receipt/$id.jpg');
      expect(sync.pendingCount, 1, reason: 'the photo');
      expect((await sync.waiting()).single.type, 'photo');
      // It breaks off, the app is closed, and it still arrives.
      server.slowPhoto!.complete(ApiResult(0, false, {'offline': true}));
      while (sync.isSyncing) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      server.slowPhoto = null;
      photo.deleteSync();
      final again = await reopen();
      await again.flush(force: true);
      expect(server.uploads.toSet(), {'receipt/$id'});
      expect(again.pendingCount, 0);
      expect(server.saved.length, 1);
    });

    test('photos go after every entry', () async {
      final sync = SyncEngine(server);
      server.offline = true;
      await fill(sync);
      await bill(sync);
      server
        ..offline = false
        ..slowPhoto = Completer();
      final round = sync.flush(force: true);
      while (server.uploads.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(server.saved.keys, ['f1', 'bill-1']);
      // What comes meanwhile does not wait for it either.
      server.offline = true;
      await bill(sync, id: 'bill-2');
      server.offline = false;
      await sync.flush(early: true);
      expect(server.saved.keys, contains('bill-2'));
      server.slowPhoto!.complete(ApiResult(201, true, {'ok': true}));
      await round;
      expect(sync.pendingCount, 0);
    });

    test('a refused fill can be corrected and takes its photo along', () async {
      final sync = SyncEngine(server);
      server.status = 422;
      expect((await fill(sync)).ok, false);
      expect(sync.pendingCount, 0);
      server.status = 200;
      expect((await fill(sync)).sent, true);
      await sync.flush(force: true);
      expect(server.uploads, ['receipt/$id']);
    });

    test('the form closes after a few seconds and the entry goes on', () async {
      final sync = SyncEngine(server);
      server.slowEntry = Completer();
      final clock = Stopwatch()..start();
      final r = await fill(sync, withPhoto: false);
      expect((r.sent, r.kept), (false, true));
      expect(clock.elapsed, lessThan(const Duration(seconds: 7)));
      expect(sync.waitingFuel.single['qty_l'], 2.78);
      // Refused only now: nobody can correct it in the form any more.
      server.status = 422;
      server.slowEntry!.complete(ApiResult(200, true, {}));
      while (sync.attentionCount == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect((await sync.waiting()).single.problem, 'Refused 422');
    });

    test('what waits is in the tank already', () async {
      final sync = FakeSync(server), store = BikeStore(api: server, sync: sync);
      await store.init();
      final before = store.fuelAnalytics['estimated_fuel_ml'] as num;
      final km = store.rangeKm!;
      server.offline = true;
      await sync.submit(id: 'f1', type: 'fuel', path: '/api/fuel', body: {
        'bike_id': store.bikeId,
        'qty_l': 1.5,
        'filled_at': DateTime.now().toUtc().toIso8601String(),
      });
      expect(store.fuelAnalytics['estimated_fuel_ml'], before + 1500);
      expect(store.rangeKm, greaterThan(km));
      // Once it is there the server's own figure counts.
      server.offline = false;
      await store.pollNow();
      await sync.flush(early: true);
      await store.refresh();
      expect(sync.pendingCount, 0);
      expect(store.fuelAnalytics['estimated_fuel_ml'], before);
      store.dispose();
    });
  });

  test('a trip is safe from the moment it ends', () async {
    server.offline = true;
    final gps = GpsTracker();
    await gps.startRide(
        targetBikeId: 'b1',
        purpose: 'personal',
        mode: 'gps_only',
        localId: 'lride_1',
        announcement: await SyncEngine.row(
            id: 'lride_1',
            type: 'ride_start',
            entityId: 'lride_1',
            path: '/api/rides/start',
            body: {'client_ride_id': 'lride_1'}));
    final now = DateTime.now().millisecondsSinceEpoch;
    pendingFixes = [
      for (var i = 0; i < 60; i++)
        {
          'ride_id': 'lride_1',
          'time_ms': now + i * 2000,
          'mono_ms': 1000 + i * 2000,
          'lat': 18.5 + i * 0.0002,
          'lng': 73.8,
          'accuracy': 6.0,
          'speed': 11.0
        }
    ];
    addTearDown(() => pendingFixes = []);
    await gps.stopAndFinalize();
    final m = gps.distanceM.round();
    expect(m, greaterThan(1000));
    // Stopped right here: no place names, no answer from the server.
    gps.dispose();
    final sync = await reopen();
    final again = GpsTracker();
    await again.initAndRecover();
    expect(again.localRideId, isNull, reason: 'the trip has ended');
    expect(await GpsTracker.finishInterrupted(), 0);
    server.offline = false;
    await sync.flush(force: true);
    expect(server.writes,
        ['POST /api/rides/start', 'POST /api/rides/srv_1/close']);
    expect(server.bodies['/api/rides/srv_1/close']!['gps_distance_m'], m);
    expect(sync.pendingCount, 0);
    expect((await LocalDb.ride('lride_1'))!['sync_status'], 'synced');
    again.dispose();
  });

  test('a trip that an older version left unfinished is sent', () async {
    final db = await LocalDb.instance();
    await db.insert('rides_local', {
      'local_id': 'lride_7',
      'server_id': 'srv_7',
      'bike_id': 'b1',
      'owner_id': 'asha',
      'business_date': '2026-12-01',
      'track_state': 'closed',
      'start_at': '2026-12-01T03:00:00.000Z',
      'end_at': '2026-12-01T03:20:00.000Z',
      'gps_distance_m': 4200.0,
      'sync_status': 'saved_local',
      'updated_at': '',
    });
    expect(await GpsTracker.finishInterrupted(), 1);
    expect(await GpsTracker.finishInterrupted(), 0);
    final sync = SyncEngine(server);
    await sync.flush();
    final body = server.bodies['/api/rides/srv_7/close']!;
    expect((body['gps_distance_m'], body['elapsed_sec']), (4200, 1200));
  });

  test('trips reach the server in the order they were made', () async {
    final sync = SyncEngine(server);
    server.offline = true;
    for (final n in [1, 2]) {
      for (final (type, path) in [
        ('ride_start', '/api/rides/start'),
        ('ride_close', '/api/rides/{{RIDE_ID:l$n}}/close')
      ]) {
        await LocalDb.saveRide('l$n',
            start: type == 'ride_close'
                ? null
                : {
                    'local_id': 'l$n',
                    'bike_id': 'b1',
                    'owner_id': 'asha',
                    'business_date': '2026-12-01',
                    'track_state': 'closed',
                    'start_at': '2026-12-01T0$n:00:00Z',
                    'updated_at': ''
                  },
            mutation: await SyncEngine.row(
                id: '$type$n',
                type: type,
                entityId: 'l$n',
                path: path,
                body: {}));
      }
    }
    server.offline = false;
    // Asked for the second one first.
    expect((await sync.sendNow('ride_start2')).kept, true);
    await sync.flush(force: true);
    expect(server.writes, [
      'POST /api/rides/start',
      'POST /api/rides/srv_1/close',
      'POST /api/rides/start',
      'POST /api/rides/srv_2/close',
    ]);
  });

  test('points of trips the server has are kept for two weeks', () async {
    final db = await LocalDb.instance();
    Future<void> trip(String id, String end, String sync) async {
      await db.insert('rides_local', {
        'local_id': id,
        'bike_id': 'b1',
        'owner_id': 'asha',
        'business_date': '',
        'track_state': 'closed',
        'start_at': end,
        'end_at': end,
        'sync_status': sync,
        'updated_at': ''
      });
      await db.insert('gps_points', {
        'local_ride_id': id,
        'segment_index': 0,
        'seq': 1,
        'lat': 1.0,
        'lng': 1.0,
        'accuracy_m': 5.0,
        'time_ms': 1,
        'mono_ms': 1
      });
    }

    await trip('old', '2026-11-01T00:00:00Z', 'synced');
    await trip('unsent', '2026-11-01T00:00:00Z', 'open');
    await trip('new', '2026-12-10T00:00:00Z', 'synced');
    expect(await LocalDb.tidyTrips(now: DateTime.utc(2026, 12, 20)), 1);
    expect(await LocalDb.getGpsPoints('old'), isEmpty);
    expect(await LocalDb.getGpsPoints('unsent'), isNotEmpty);
    expect(await LocalDb.ride('old'), isNotNull);
    await LocalDb.deleteRide('new');
    expect(await LocalDb.getGpsPoints('new'), isEmpty);
    expect(await LocalDb.ride('new'), isNull);
  });
}
