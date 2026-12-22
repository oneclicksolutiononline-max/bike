import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_bike/services/updater_service.dart';
import 'support/app.dart';

String _manifest(int code) => jsonEncode({
      'schemaVersion': 1,
      'channel': 'stable',
      'applicationId': 'com.mybike.my_bike',
      'versionName': '9.0.0',
      'versionCode': code,
      'minSdk': 24,
      'supportedAbis': ['arm64-v8a'],
      'tag': 'v9.0.0',
      'publishedAt': '2026-12-01T00:00:00Z',
      'apkFileName': 'MyBike.apk',
      'apkUrl':
          'https://github.com/oneclicksolutiononline-max/bike/releases/download/v9.0.0/MyBike.apk',
      'sizeBytes': 1000,
      'sha256': 'a' * 64,
      'signingCertificateSha256': 'b' * 64,
      'notes': {'en': 'New'},
    });

UpdaterService _service() => UpdaterService()..deviceAbis = const ['arm64-v8a'];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(mockPlugins);

  test('a pending update survives a restart answered with 304', () async {
    final first = _service();
    await first.checkForUpdate(
        client: MockClient((_) async =>
            http.Response(_manifest(90000), 200, headers: {'etag': '"x"'})));
    expect(first.state, UpdaterState.available);

    String? sent;
    final second = _service();
    await second.checkForUpdate(client: MockClient((r) async {
      sent = r.headers['If-None-Match'];
      return http.Response('', 304);
    }));
    expect(sent, '"x"');
    expect(second.availableUpdate?.versionCode, 90000);
    expect(second.showBanner, isTrue);
  });

  test('"Later" hides that version until a manual check', () async {
    MockClient client() =>
        MockClient((_) async => http.Response(_manifest(90000), 200));
    final u = _service();
    await u.checkForUpdate(client: client());
    await u.dismissUpdate();
    expect(u.showBanner, isFalse);

    final restarted = _service();
    await restarted.checkForUpdate(client: client());
    expect(restarted.showBanner, isFalse);
    await restarted.checkForUpdate(manual: true, client: client());
    expect(restarted.showBanner, isTrue);
  });

  test('a failed background check stays silent', () async {
    final u = _service();
    await u.checkForUpdate(
        client: MockClient((_) async => http.Response('', 500)));
    expect(u.state, UpdaterState.idle);
    expect(u.statusMessage, isNull);
    await u.checkForUpdate(
        manual: true, client: MockClient((_) async => http.Response('', 500)));
    expect(u.state, UpdaterState.error);
  });
}
