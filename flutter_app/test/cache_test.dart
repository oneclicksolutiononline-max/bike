import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_bike/api_client.dart';
import 'package:my_bike/data/answer_cache.dart';
import 'package:my_bike/data/local_db.dart';
import 'package:my_bike/state/bike_store.dart';
import 'package:my_bike/utils.dart';
import 'support/app.dart';
import 'support/fakes.dart';

/// A small server with the rules of app/sync.js: numbered changes, answers
/// that name what they were made from, and news of what changed.
class _Server {
  late final HttpServer http;
  final sockets = <WebSocket>[];
  final scopes = <String, int>{};
  int rev = 1;
  bool reachable = true;
  int broken = 0;
  final asked = <String>[];
  int whole = 0, same = 0, parts = 0;

  /// Holds the next answer to a path until it is completed.
  final hold = <String, Completer<void>>{};
  final _bodies = <String, Map<String, dynamic>>{};
  String who = 'a';

  static const _deps = {
    '/api/dashboard': 'B|rides|* B|fuel|* *|documents|* @day',
    '/api/history': 'B|rides|M B|fuel|M',
    '/api/transactions': 'B|fuel|M',
    '/api/reports': 'B|rides|* B|fuel|* @day',
    '/api/documents': 'B|documents|* @day',
    '/api/services': 'B|services|* @day',
    '/api/items': '-|items|*',
    '/api/vendors': '-|vendors|*',
  };

  int _newest(List<String> deps) => scopes.entries
      .where((e) => deps.any((d) {
            final a = d.split('|'), b = e.key.split('|');
            return a.length == 3 &&
                [0, 1, 2].every((i) => a[i] == '*' || a[i] == b[i]);
          }))
      .fold(0, (n, e) => e.value > n ? e.value : n);

  String news(int? from, List<String>? changed) => jsonEncode({
        'ok': true,
        'rev': rev,
        'from': from,
        'version': 'v1',
        'changed': changed
      });

  String _since(Uri u) {
    final n = int.tryParse(u.queryParameters['since'] ?? '');
    return n == null || u.queryParameters['version'] != 'v1'
        ? news(null, null)
        : news(n, [
            for (final e in scopes.entries)
              if (e.value > n) e.key
          ]);
  }

  /// Somebody changed something. Returns the message about it.
  String change(List<String> what, {bool tell = true}) {
    final from = rev++;
    for (final s in what) {
      scopes[s] = rev;
    }
    final text = news(from, what);
    if (tell) {
      for (final s in sockets) {
        s.add(text);
      }
    }
    return text;
  }

  Future<void> start() async {
    http = await HttpServer.bind('127.0.0.1', 0);
    http.listen(_serve);
  }

  Future<void> _serve(HttpRequest r) async {
    final u = r.uri, out = r.response;
    if (!reachable) {
      (await out.detachSocket(writeHeaders: false)).destroy();
      return;
    }
    if (u.path == '/api/live') {
      final ws = await WebSocketTransformer.upgrade(r);
      sockets.add(ws);
      ws.listen((_) {}, onDone: () => sockets.remove(ws));
      ws.add(_since(u));
      return;
    }
    asked.add('$u');
    if (broken != 0) {
      out.statusCode = broken;
      out.write('{"ok":false,"error":"x"}');
      return out.close();
    }
    if (r.method != 'GET') {
      if (u.path == '/api/auth/login') {
        who = 'b';
        out.headers.set('set-cookie', 'mb_session=b; Path=/');
      } else {
        out.headers.set('x-news', change(['b1|fuel|${Fmt.thisMonth()}']));
      }
      out.write('{"ok":true}');
      return out.close();
    }
    if (u.path == '/api/sync') {
      out.write(_since(u));
      return out.close();
    }
    final deps = (_deps[u.path] ?? '')
        .replaceAll('B|', '${u.queryParameters['bike_id'] ?? '*'}|')
        .replaceAll('|M', '|${u.queryParameters['month'] ?? '*'}');
    final tag = '${_newest(deps.split(' '))}.${indiaToday()}.v1';
    final at = rev;
    final body = {
      'ok': true,
      'who': who,
      'made_at': at,
      'fixed': List.filled(50, 'the same text every time'),
      'selected_bike': {'id': u.queryParameters['bike_id'] ?? 'b1'},
      'today': indiaToday(),
      'groups': [
        {'date': u.queryParameters['month'], 'rev': at}
      ],
    };
    await hold.remove('$u')?.future;
    out.headers
      ..set('etag', tag)
      ..set('x-rev', at)
      ..set('x-deps', deps);
    final has = r.headers.value('if-none-match');
    if (has == tag) {
      same++;
      out.statusCode = 304;
    } else if (_bodies['$u$has'] case final old?) {
      parts++;
      out.headers.set('x-change-of', has!);
      out.write(jsonEncode({
        'o': {
          for (final k in ['who', 'made_at', 'groups'])
            if (jsonEncode(old[k]) != jsonEncode(body[k])) k: {'v': body[k]}
        }
      }));
    } else {
      whole++;
      out.write(jsonEncode(body));
    }
    if (has != tag) _bodies['$u$tag'] = body;
    await out.close();
  }
}

Future<List<String>> _copies() async => [
      for (final r in await (await LocalDb.instance()).query('local_cache'))
        '${r['cache_key']}'
    ];

Future<void> _until(bool Function() done) async {
  for (var i = 0; i < 900 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  expect(done(), true);
}

Future<void> _settle() => Future.delayed(const Duration(milliseconds: 60));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Server server;
  final month = Fmt.thisMonth();
  BikeApi phone() => BikeApi(server: 'http://127.0.0.1:${server.http.port}')
    ..useSession('mb_session=a');
  Future<(BikeApi, BikeStore)> open({bool live = true}) async {
    final api = phone();
    final store = BikeStore(api: api, sync: FakeSync(api));
    if (live) {
      await store.init();
      await _until(() => api.isLive);
      await _settle();
    } else {
      await store.refresh();
    }
    addTearDown(store.dispose);
    return (api, store);
  }

  setUp(() async {
    mockPlugins();
    HttpOverrides.global = null;
    server = _Server();
    await server.start();
  });
  tearDown(() => server.http.close(force: true));

  test('30 refreshes and fast tab changes ask nothing while nothing changes',
      () async {
    final (_, store) = await open();
    for (final s in DataSection.values) {
      store.open(s);
      await store.load(s);
    }
    server.asked.clear();
    var redraws = 0;
    store.addListener(() => redraws++);
    for (var i = 0; i < 30; i++) {
      await store.pollNow();
    }
    for (var i = 0; i < 200; i++) {
      store.open(DataSection.values[i % 5]);
    }
    final w = Stopwatch()..start();
    await store.load(DataSection.trips);
    expect(w.elapsedMilliseconds, lessThan(100));
    await _settle();
    expect(server.asked, isEmpty);
    expect(redraws, 0);
  });

  test('a change on another phone reads only what it touches', () async {
    final (api, store) = await open();
    for (final s in DataSection.values) {
      store.open(s);
      await store.load(s);
    }
    store.open(DataSection.money);
    server.asked.clear();
    server.change(['b1|fuel|$month', '-|vendors|']);
    await _until(() => store.dash!['made_at'] == server.rev);
    await _settle();
    expect(server.asked.map((u) => u.split('?').first).toSet(),
        {'/api/dashboard', '/api/transactions'});
    expect(server.parts, 2);
    // Another month, another bike: nothing on this screen.
    server.asked.clear();
    server.change(['b1|income|2020-01', 'b2|fuel|$month']);
    await _settle();
    expect(server.asked, isEmpty);
    // The rest is read when it is opened, and only what was touched.
    await store.load(DataSection.garage);
    expect(server.asked, ['/api/vendors']);
    expect(api.isLive, true);
  });

  test('an own entry shows after one more question', () async {
    final (api, store) = await open();
    server.asked.clear();
    await api.send('POST', '/api/fuel', body: {});
    await store.refresh();
    expect(store.dash!['made_at'], server.rev);
    await _settle();
    expect(server.asked.length, 2);
  });

  test('changes missed while out of reach are found, nothing else is read',
      () async {
    final (api, store) = await open();
    store.open(DataSection.garage);
    await _settle();
    store.stopLive();
    await _until(() => server.sockets.isEmpty);
    server.change(['b1|documents|']);
    server.change(['-|items|']);
    server.asked.clear();
    store.startLive();
    await _until(() => api.isLive);
    await _until(() => store.dash!['made_at'] == server.rev);
    await _settle();
    expect(server.asked.map((u) => u.split('?').first).toSet(),
        {'/api/dashboard', '/api/documents', '/api/items'});
  });

  test('a lost connection comes back by itself; until then it is asked',
      () async {
    final (api, store) = await open();
    await server.sockets.single.close();
    await _until(() => !api.isLive);
    server.change(['b1|rides|$month']);
    server.asked.clear();
    await store.pollNow();
    expect(store.dash!['made_at'], server.rev);
    expect(server.asked.first, startsWith('/api/sync'));
    // Nothing new: one small question instead of the data.
    server.asked.clear();
    await store.pollNow();
    expect(server.asked.length, 1);
    await _until(() => api.isLive);
  });

  test('what waited goes out the moment the connection is back', () async {
    final (api, store) = await open();
    server.reachable = false;
    await server.sockets.single.close();
    await _until(() => !api.isLive);
    final r = await store.sync.submit(
        id: 'f1', type: 'fuel', path: '/api/fuel', body: {'bike_id': 'b1'});
    expect(r.kept, true);
    await store.refresh();
    expect(store.online, false);
    server.reachable = true;
    await _until(() => store.sync.pendingCount == 0);
    await _until(() => store.online);
    expect(store.dash!['made_at'], server.rev);
  });

  test('an answer that was overtaken by a change is asked again', () async {
    final (api, _) = await open();
    const path = '/api/transactions?bike_id=b1&month=2024-05';
    final slow = server.hold[path] = Completer<void>();
    final first = api.get(path, cacheKey: 'm');
    await _settle();
    server.change(['b1|fuel|2024-05']);
    await _settle();
    slow.complete();
    expect((await first).data['made_at'], server.rev);
    // Three at once are one question.
    server.change(['b1|fuel|2024-05']);
    await _settle();
    server.asked.clear();
    await Future.wait(
        [for (var i = 0; i < 3; i++) api.get(path, cacheKey: 'm')]);
    expect(server.asked.length, 1);
  });

  test('nothing of one account reaches the next', () async {
    final (api, store) = await open();
    expect(store.dash!['who'], 'a');
    const path = '/api/documents?bike_id=b1';
    final slow = server.hold[path] = Completer<void>();
    final late = api.get(path, cacheKey: 'docs_b1');
    await _settle();
    store.stopLive();
    await api.send('POST', '/api/auth/login', body: {});
    slow.complete();
    expect((await late).ok, false);
    await _settle();
    expect((await _copies()).where((k) => k.contains('docs')), isEmpty);
    expect(api.cache.length, 0);
    server.whole = 0;
    // The copies on the phone are wiped by Account.set.
    await LocalDb.forget(LocalDb.owner);
    final r = await api.get('/api/dashboard?bike_id=b1', cacheKey: 'x');
    expect([r.data['who'], server.whole], ['b', 1]);
    await api.clearSession();
    expect(api.cache.length, 0);
  });

  test('opened again it shows its own copy only after the server agrees',
      () async {
    final (_, store) = await open();
    final made = store.dash!['made_at'];
    await _settle();
    store.stopLive();
    server.whole = server.same = server.parts = 0;
    final (_, again) = await open(live: false);
    expect(again.dash!['made_at'], made);
    expect([server.whole, server.parts], [0, 0]);
    expect(server.same, greaterThan(0));
    expect(again.statusOf(DataSection.home).state, Freshness.live);

    // Out of reach: the copy, and not called live.
    server.reachable = false;
    final (_, away) = await open(live: false);
    expect(away.dash!['made_at'], made);
    expect(away.statusOf(DataSection.home).state, Freshness.offline);
  });

  test('a server error is never called live, and each page has its own time',
      () async {
    final (api, store) = await open();
    store.open(DataSection.money);
    await _settle();
    Freshness of(DataSection s) => store.statusOf(s).state;
    expect([of(DataSection.home), of(DataSection.money)],
        [Freshness.live, Freshness.live]);
    final at = store.statusOf(DataSection.money).at;
    expect(at, isNotNull);
    expect(store.statusOf(DataSection.reports).at, isNull);
    server.broken = 500;
    server.change(['b1|fuel|$month']);
    await _until(() => of(DataSection.money) == Freshness.failed);
    expect(of(DataSection.home), Freshness.failed);
    expect(store.statusOf(DataSection.money).at, at);
    expect(store.isLoaded(DataSection.money), true,
        reason: 'the figures stay on the page');
    expect(store.online, true);
    server.broken = 0;
    await store.pollNow();
    expect(of(DataSection.money), Freshness.live);
    // Out of reach: the copy is shown and called what it is.
    server.reachable = false;
    api.disconnect();
    await store.refresh();
    expect(of(DataSection.money), Freshness.offline);
    expect(store.online, false);
  });

  test('an older answer that arrives late never replaces a newer one',
      () async {
    final (api, _) = await open();
    final path = '/api/transactions?bike_id=b1&month=$month';
    final slow = server.hold[path] = Completer<void>();
    final first = api.get(path, cacheKey: 'm');
    await _settle();
    server.change(['b1|fuel|$month']);
    await _settle();
    slow.complete();
    final r = await first;
    expect(r.data['made_at'], server.rev);
    expect(api.cache[path]!.rev, server.rev);
  });

  test('200 quick tab changes and many months stay small and ask nothing twice',
      () async {
    final (api, store) = await open();
    for (final s in DataSection.values) {
      store.open(s);
      await _settle();
    }
    server.asked.clear();
    for (var i = 0; i < 200; i++) {
      store.open(DataSection.values[i % DataSection.values.length]);
    }
    await _settle();
    expect(server.asked, isEmpty);
    for (var i = 0; i < 80; i++) {
      store.setMoneyMonth(Fmt.shiftMonth(month, -i));
      await api.get(
          '/api/transactions?bike_id=b1&month=${Fmt.shiftMonth(month, -i)}',
          cacheKey: 'money_$i');
    }
    await _settle();
    expect(api.cache.length, lessThanOrEqualTo(api.cache.maxEntries));
    expect((await _copies()).length, lessThanOrEqualTo(LocalDb.maxCopies + 20));
  });

  test('the other bike never gets a late answer of the first', () async {
    final (_, store) = await open();
    const path = '/api/dashboard?bike_id=b1';
    server.change(['b1|fuel|$month'], tell: false);
    store.api.cache.clear();
    final slow = server.hold[path] = Completer<void>();
    final late = store.load(DataSection.home);
    await _settle();
    expect(await store.selectBike('b2'), true);
    slow.complete();
    await late;
    expect(store.bike!['id'], 'b2');
    // And back again without a question.
    server.asked.clear();
    await _settle();
    await store.selectBike('b2');
    expect(server.asked, isEmpty);
  });

  test('a new month moves the lists on, unless another one was chosen',
      () async {
    final (_, store) = await open();
    store.setMoneyMonth('2024-05');
    store.tripsMonth = '2020-01';
    store.day = '2020-01-31';
    store.startLive();
    await _settle();
    expect([store.tripsMonth, store.moneyMonth], [month, '2024-05']);
  });

  test('yesterday\'s answer is not right today, and memory stays small', () {
    final c = AnswerCache(maxEntries: 3, maxChars: 100);
    c.hear(const News(5, null, 'v1', null));
    Answer a(int rev, List<String> deps,
            {String day = '2020-01-01', int size = 30}) =>
        Answer('$rev.$day.v1', rev, deps, {}, size);
    expect(c.isCurrent(a(5, ['b|fuel|*', '@day'])), false);
    expect(c.isCurrent(a(5, ['b|fuel|*', '@day'], day: indiaToday())), true);
    expect(c.isCurrent(a(5, ['b|fuel|*'], day: '-')), true);
    // From before what is known, or from another version of the server.
    expect(c.isCurrent(a(4, ['b|fuel|*'])), false);
    expect(c.isCurrent(Answer('5.-.v2', 5, ['b|fuel|*'], {}, 1)), false);
    // An older one never replaces a newer one.
    final newer = c.put('/x', a(7, ['b|fuel|*']));
    expect(identical(c.put('/x', a(6, ['b|fuel|*'])), newer), true);
    // Message 7 came before message 6: nobody may think 6 was heard.
    expect(c.hear(const News(7, 6, 'v1', ['b|fuel|2024-01'])).gap, true);
    expect(c.rev, 5);
    c.hear(const News(6, 5, 'v1', ['b|rides|2024-01']));
    expect(c.isCurrent(a(5, ['b|rides|*'])), false);
    for (var i = 0; i < 9; i++) {
      c.put('/$i', a(5, const []));
    }
    expect([c.length, c.chars], [3, 90]);
  });

  test('a list is rebuilt from what differs', () {
    final old = {
      'n': 1,
      'gone': true,
      'groups': [
        {
          'date': '2',
          'items': [1]
        },
        {'date': '1', 'items': []},
      ],
    };
    final now = applyChange(old, {
      'd': ['gone'],
      'o': {
        'n': {'v': 2},
        'groups': {
          'l': [
            {
              'v': {'date': '3'}
            },
            {
              'p': [
                0,
                {
                  'o': {
                    'items': {
                      'v': [1, 2]
                    }
                  }
                }
              ]
            },
            [1, 1],
          ],
        },
      },
    }) as Map;
    expect(now, {
      'n': 2,
      'groups': [
        {'date': '3'},
        {
          'date': '2',
          'items': [1, 2]
        },
        {'date': '1', 'items': []},
      ],
    });
    expect(
        identical((now['groups'] as List).last, (old['groups'] as List).last),
        true);
  });
}
