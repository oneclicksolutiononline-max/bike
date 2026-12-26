import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_bike/api_client.dart';

void main() {
  test('an upload with a name of its own ends, and is sent once', () async {
    HttpOverrides.global = null;
    var asked = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) async {
      asked++;
      await r.drain<void>();
      r.response
        ..statusCode = 201
        ..headers.contentType = ContentType.json
        ..write('{"ok":true,"key":"doc/a.jpg"}');
      await r.response.close();
    });
    addTearDown(() => server.close(force: true));
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final f = await File('${dir.path}/a.jpg').writeAsBytes([1, 2, 3]);
    final api = BikeApi(server: 'http://127.0.0.1:${server.port}');
    final two = await Future.wait(
            [for (var i = 0; i < 2; i++) api.upload(f, 'doc', uploadId: 'one')])
        .timeout(const Duration(seconds: 5));
    expect([for (final r in two) r.data['key']], ['doc/a.jpg', 'doc/a.jpg']);
    expect(asked, 1);
    await api
        .upload(f, 'doc', uploadId: 'one')
        .timeout(const Duration(seconds: 5));
    expect(asked, 2);
  });
}
