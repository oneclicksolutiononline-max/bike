import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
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
    // Nothing is fetched before the person has said yes.
    expect(u.wanted, isFalse);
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

  group('one press on Update', () {
    final apk = List<int>.generate(300000, (i) => i % 251);
    late List<String> calls;
    late bool allowed, metered, valid;
    late List<int> made;
    var small = false;
    final diff = List<int>.generate(900, (i) => i % 7);
    late UpdaterService u;

    Map<String, dynamic> manifest() => jsonDecode(_manifest(90000))
      ..['sizeBytes'] = apk.length
      ..['sha256'] = sha256.convert(apk).toString()
      ..['patches'] = [
        if (small)
          for (final (base, name) in [('b' * 64, 'other'), ('a' * 64, 'own')])
            {
              'baseSha256': base,
              'url':
                  'https://github.com/oneclicksolutiononline-max/bike/releases/download/v9.0.0/$name.patch',
              'sizeBytes': diff.length,
              'sha256': sha256.convert(diff).toString(),
            }
      ];

    setUp(() async {
      calls = [];
      allowed = valid = true;
      metered = false;
      made = apk;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
              const MethodChannel('com.mybike.my_bike/updater'), (c) async {
        calls.add(c.method);
        return switch (c.method) {
          'canRequestInstalls' => allowed,
          'isMetered' => metered,
          'freeBytes' => 1 << 40,
          'verifyApk' => {'valid': valid},
          'ownSha256' => {'sha256': 'a' * 64},
          'applyPatch' => () {
              File('${(c.arguments as Map)['out']}').writeAsBytesSync(made);
              return {'sha256': sha256.convert(made).toString()};
            }(),
          'installApk' => {'started': true},
          _ => null,
        };
      });
      final old = Directory('${Directory.systemTemp.path}/updates');
      if (old.existsSync()) old.deleteSync(recursive: true);
      u = _service()
        ..deviceSdk = 34
        ..newClient = () => MockClient((r) async {
              final part = r.url.path.endsWith('.patch');
              calls.add(part ? 'small ${r.url.pathSegments.last}' : 'download');
              return http.Response.bytes(part ? diff : apk, 200);
            });
      await u.checkForUpdate(
          client: MockClient(
              (_) async => http.Response(jsonEncode(manifest()), 200)));
    });

    test('fetches, checks and installs without another press', () async {
      final seen = <UpdaterState>[];
      u.addListener(() {
        if (seen.isEmpty || seen.last != u.state) seen.add(u.state);
      });
      u.popupOpen = true;
      await u.start();
      expect(calls.where((c) => c != 'canRequestInstalls'),
          ['isMetered', 'freeBytes', 'download', 'verifyApk', 'installApk']);
      expect(seen.toSet(), {
        UpdaterState.downloading,
        UpdaterState.verifying,
        UpdaterState.readyToInstall,
        UpdaterState.installing
      });
      u.installing(.4);
      u.installing(.2);
      expect(u.installProgress, .4, reason: 'it never runs backwards');
    });

    group('only what changed', () {
      setUpAll(() => small = true);
      tearDownAll(() => small = false);
      List<String> done() => [
            for (final c in calls)
              if (RegExp('small|download|apply|install').hasMatch(c)) c
          ];

      test('the small file for exactly this My Bike makes the new one',
          () async {
        expect(u.fetchBytes, diff.length);
        u.popupOpen = true;
        await u.start();
        expect(done(), ['small own.patch', 'applyPatch', 'installApk']);
        expect(u.verifiedApkPath, endsWith('MyBike.apk'));
        expect(File(u.verifiedApkPath!).readAsBytesSync(), apk);
      });

      test('when it does not give the very same file, the whole one is taken',
          () async {
        made = [...apk]..[5] = 99;
        u.popupOpen = true;
        await u.start();
        expect(done(),
            ['small own.patch', 'applyPatch', 'download', 'installApk']);
        expect(File(u.verifiedApkPath!).readAsBytesSync(), apk);
      });

      test('yes to a small one on mobile data is not yes to the whole one',
          () async {
        metered = true;
        made = const [1, 2, 3];
        u.popupOpen = true;
        await u.start(allowMobileData: true);
        expect(done(), ['small own.patch', 'applyPatch']);
        expect((u.waitingForWifi, u.fetchBytes), (true, apk.length));
        await u.start(allowMobileData: true);
        expect(done().last, 'installApk');
      });
    });

    test('with the popup closed it says so before My Bike closes', () async {
      await u.start();
      expect(calls, isNot(contains('installApk')));
      expect(u.wantsToInstall, isTrue);
      u.isRiding = () => true;
      expect(u.wantsToInstall, isFalse, reason: 'never during a trip');
      u.isRiding = () => false;
      u.notNow();
      expect(u.wantsToInstall, isFalse);
      u.setAway(true);
      await pumpEventQueue();
      expect(calls, isNot(contains('installApk')), reason: '"Later" is no');
    });

    test('the permission is asked first and it then goes on by itself',
        () async {
      allowed = false;
      u.popupOpen = true;
      await u.start();
      expect(u.state, UpdaterState.needsPermission);
      expect(calls, ['canRequestInstalls']);
      u.setAway(true);
      allowed = true;
      u.setAway(false);
      await u.goOn();
      for (var i = 0; i < 100 && u.state != UpdaterState.installing; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(u.state, UpdaterState.installing);
      expect(calls.where((c) => c == 'download').length, 1);
    });

    test('on mobile data it asks once, and starts by itself on Wi-Fi',
        () async {
      metered = true;
      u.popupOpen = true;
      await u.start();
      expect(u.waitingForWifi, isTrue);
      expect(calls, isNot(contains('download')));
      metered = false;
      await u.goOn();
      expect(calls, contains('installApk'));
    });

    test('a no in the question of Android is not asked again', () async {
      u.popupOpen = true;
      await u.start();
      u.heard('pending_user_action');
      // Back from that question while Android is still at work.
      u.setAway(true);
      u.setAway(false);
      expect(u.state, UpdaterState.installing);
      u.heard('cancelled');
      expect((u.state, u.wanted), (UpdaterState.readyToInstall, false));
      u.popupOpen = false;
      expect([u.canOffer, u.wantsToInstall], [false, false]);
      await u.goOn();
      expect(calls.where((c) => c == 'installApk').length, 1);
      // Asked for again it takes the file that is there.
      u.popupOpen = true;
      await u.start();
      expect(calls.where((c) => c == 'installApk').length, 2);
      expect(calls.where((c) => c == 'download').length, 1);
    });

    test('a file that is not right is never installed', () async {
      valid = false;
      u.popupOpen = true;
      await u.start();
      expect(u.state, UpdaterState.error);
      expect(calls, isNot(contains('installApk')));
    });
  });
}
