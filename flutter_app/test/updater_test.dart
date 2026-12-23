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
    expect(second.canOffer, isTrue);
  });

  test('"Later" is until the app is opened again', () async {
    var asked = 0;
    MockClient client() => MockClient((_) async {
          asked++;
          return http.Response(_manifest(90000), 200);
        });
    final u = _service();
    await u.checkForUpdate(client: client());
    expect(u.canOffer, isTrue);
    // Nothing covers the pages before the person has said yes.
    expect(u.showBanner, isFalse);
    await u.dismissUpdate();
    expect(u.canOffer, isFalse);

    // Opening the app always looks, however short ago the last time was.
    final restarted = _service();
    await restarted.init();
    await restarted.checkForUpdate(client: client());
    expect([asked, restarted.canOffer], [1, false]);
    await restarted.checkForUpdate(opening: true, client: client());
    expect([asked, restarted.canOffer], [2, true]);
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

  test('a phone gets the smaller file for its processor, others the full one',
      () {
    final all = jsonDecode(_manifest(90000)) as Map<String, dynamic>
      ..['variants'] = [
        {
          'abi': 'arm64-v8a',
          'apkFileName': 'MyBike-arm64.apk',
          'apkUrl':
              'https://github.com/oneclicksolutiononline-max/bike/releases/download/v9.0.0/MyBike-arm64.apk',
          'sizeBytes': 400,
          'sha256': 'c' * 64,
        }
      ];
    final arm =
        UpdateManifest.fromJson(all, abis: ['arm64-v8a', 'armeabi-v7a']);
    expect((arm.apkFileName, arm.sizeBytes, arm.sha256),
        ('MyBike-arm64.apk', 400, 'c' * 64));
    expect(arm.versionCode, 90000);
    for (final abis in [
      ['armeabi-v7a'],
      ['x86_64', 'arm64-v8a'],
      <String>[]
    ]) {
      expect(UpdateManifest.fromJson(all, abis: abis).apkFileName, 'MyBike.apk',
          reason: '$abis');
    }
  });

  test('says what really happened to an installation', () {
    final u = _service();
    String? said(String word, UpdaterState after) {
      u.heard(word);
      expect(u.state, after, reason: word);
      return u.statusMessage;
    }

    const again = UpdaterState.readyToInstall, over = UpdaterState.error;
    final texts = [
      said('cancelled', again),
      said('protect', again),
      said('timeout', again),
      said('blocked', again),
      said('storage', again),
      said('incompatible', over),
      said('conflict', over),
      said('invalid', over),
      said('failed', over),
    ];
    expect(texts.toSet().length, texts.length,
        reason: 'each has its own words');
    expect(texts[0], contains('cancelled'));
    expect(texts.skip(1).where((x) => x!.contains('cancelled')), isEmpty);
    // Asked again later, when the person is back; nothing went wrong.
    expect(said('ask_later', again), isNull);
  });

  test('the Updates page is not doubled by the card', () async {
    final u = _service();
    await u.checkForUpdate(
        client: MockClient((_) async => http.Response(_manifest(90000), 200)));
    u.heard('cancelled');
    expect(u.showBanner, isTrue);
    u.watch(true);
    expect(u.showBanner, isFalse);
    u.watch(false);
    expect(u.showBanner, isTrue);
  });
}
