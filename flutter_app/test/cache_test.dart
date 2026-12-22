import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_bike/api_client.dart';
import 'support/app.dart';

/// A small server that numbers its changes the way the real one does.
class _Server {
  late final HttpServer http;
  final sockets = <WebSocket>[];
  int rev = 1;
  int full = 0;
  int unchanged = 0;
  String get day => DateTime.now()
      .toUtc()
      .add(const Duration(hours: 5, minutes: 30))
      .toIso8601String()
      .substring(0, 10);
  String get tag => '$rev.$day.v1';

  Future<void> start() async {
    http = await HttpServer.bind('127.0.0.1', 0);
    http.listen((r) async {
      if (r.uri.path == '/api/live') {
        final ws = await WebSocketTransformer.upgrade(r);
        sockets.add(ws);
        ws.add(tag);
        return;
      }
      if (r.method != 'GET') {
        rev++;
        r.response.headers.set('X-Data-Tag', tag);
        r.response.write('{"ok":true}');
        await r.response.close();
        for (final s in sockets) {
          s.add(tag);
        }
        return;
      }
      r.response.headers.set('ETag', tag);
      if (r.headers.value('if-none-match') == tag) {
        unchanged++;
        r.response.statusCode = 304;
      } else {
        full++;
        r.response.write(jsonEncode({'rev': rev}));
      }
      await r.response.close();
    });
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('nothing is asked twice while it has not changed', () async {
    mockPlugins();
    HttpOverrides.global = null;
    final server = _Server();
    await server.start();
    final api = BikeApi(server: 'http://127.0.0.1:${server.http.port}')
      ..useSession('mb_session=x');
    Future<int> read() async =>
        (await api.get('/api/dashboard', cacheKey: 'd')).data['rev'] as int;

    // Not connected: each read is checked, but not sent again.
    expect([await read(), await read()], [1, 1]);
    expect([server.full, server.unchanged], [1, 1]);

    var changes = 0;
    final changed = StreamController<void>.broadcast();
    api.connect(() {
      changes++;
      changed.add(null);
    });
    while (!api.isLive) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    // Connected: known to be right, so the server is left alone.
    expect([await read(), await read(), await read()], [1, 1, 1]);
    expect([server.full, server.unchanged], [1, 1]);

    // Another phone changes something.
    final told = changed.stream.first;
    server.rev++;
    server.sockets.single.add(server.tag);
    await told;
    expect(await read(), 2);
    expect(server.full, 2);

    // An own change is known from its answer; it is not announced again.
    final before = changes;
    await api.send('POST', '/api/income', body: {});
    expect(await read(), 3);
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(changes, before);
    // Two at the same time become one.
    server.rev++;
    server.sockets.single.add(server.tag);
    await Future<void>.delayed(const Duration(milliseconds: 40));
    final sent = server.full;
    await Future.wait([read(), read(), read()]);
    expect(server.full, sent + 1);

    api.disconnect();
    await server.http.close(force: true);
  });
}
