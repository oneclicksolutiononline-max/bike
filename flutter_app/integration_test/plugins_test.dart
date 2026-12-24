// Run on an emulator with the release build: R8 must not have removed anything
// that a plugin finds by its name.
import 'package:my_bike/services/journeys.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:camera/camera.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:integration_test/integration_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:my_bike/data/local_db.dart';
import 'package:my_bike/services/crash_help.dart';
import 'package:my_bike/services/lent_link.dart';
import 'package:my_bike/services/studio.dart';
import 'package:my_bike/services/sync_engine.dart';
import 'package:my_bike/services/vault.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:speech_to_text/speech_to_text.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('reads printed text from a photo', (t) async {
    await t.runAsync(() async {
      final rec = ui.PictureRecorder();
      final c = ui.Canvas(rec)
        ..drawColor(const ui.Color(0xFFFFFFFF), ui.BlendMode.src);
      final p = (ui.ParagraphBuilder(ui.ParagraphStyle(fontSize: 70))
            ..pushStyle(ui.TextStyle(color: const ui.Color(0xFF000000)))
            ..addText('PETROL 105.40'))
          .build()
        ..layout(const ui.ParagraphConstraints(width: 900));
      c.drawParagraph(p, const ui.Offset(40, 60));
      final img = await rec.endRecording().toImage(960, 220);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      final f = File('${(await getTemporaryDirectory()).path}/slip.png');
      await f.writeAsBytes(png!.buffer.asUint8List());
      final reader = TextRecognizer(script: TextRecognitionScript.latin);
      final text = await reader.processImage(InputImage.fromFile(f));
      await reader.close();
      expect(text.text.replaceAll(' ', ''), contains('105.40'));
    });
  });

  testWidgets('locks an entry with a key from the Keystore and keeps it',
      (t) async {
    await t.runAsync(() async {
      LocalDb.owner = 'ci';
      await LocalDb.putMutation(await SyncEngine.row(
          id: 'ci-1', type: 'fuel', path: '/x', body: {'note': 'secret'}));
      final raw = (await LocalDb.mutation('ci-1'))!['body_json'] as String;
      expect(raw.contains('secret'), false);
      Vault.forgetKey();
      expect(await Vault.open(raw), '{"note":"secret"}');
      const store = FlutterSecureStorage(
          aOptions: AndroidOptions(encryptedSharedPreferences: true));
      await store.write(key: 'ci', value: 'yes');
      expect(await store.read(key: 'ci'), 'yes');
      await LocalDb.markMutationDone('ci-1');
    });
  });

  testWidgets('shows, plans and lists notifications', (t) async {
    await t.runAsync(() async {
      final n = FlutterLocalNotificationsPlugin();
      await n.initialize(const InitializationSettings(
          android: AndroidInitializationSettings('@drawable/ic_stat_bike')));
      const how =
          NotificationDetails(android: AndroidNotificationDetails('ci', 'ci'));
      await n.show(1, 'a', 'b', how);
      // Written and read back through Gson.
      await n.periodicallyShow(2, 'c', 'd', RepeatInterval.daily, how,
          androidScheduleMode: AndroidScheduleMode.inexact);
      expect((await n.pendingNotificationRequests()).single.title, 'c');
      await n.cancelAll();
    });
  });

  testWidgets('takes the background off a photo of a bike, or says why not',
      (t) async {
    await t.runAsync(() async {
      // The bike in front of a wall and on a road.
      final bytes = await rootBundle.load('assets/bike/bike.webp');
      final bike =
          (await (await ui.instantiateImageCodec(bytes.buffer.asUint8List()))
                  .getNextFrame())
              .image;
      final rec = ui.PictureRecorder();
      ui.Canvas(rec)
        ..drawColor(const ui.Color(0xFF9DB7C9), ui.BlendMode.src)
        ..drawRect(const ui.Rect.fromLTWH(0, 780, 1200, 420),
            ui.Paint()..color = const ui.Color(0xFF8B8378))
        ..drawImageRect(
            bike,
            ui.Rect.fromLTWH(
                0, 0, bike.width.toDouble(), bike.height.toDouble()),
            const ui.Rect.fromLTWH(150, 380, 900, 552),
            ui.Paint()..filterQuality = ui.FilterQuality.high);
      final photo = await rec.endRecording().toImage(1200, 1200);
      final dir = await getTemporaryDirectory();
      final from = File('${dir.path}/street.png'),
          to = File('${dir.path}/cut.webp');
      await from.writeAsBytes(
          (await photo.toByteData(format: ui.ImageByteFormat.png))!
              .buffer
              .asUint8List());
      final r = (await Studio.phone.invokeMapMethod<String, dynamic>(
          'cut', {'from': from.path, 'to': to.path}))!;
      debugPrint('CUT $r');
      if (r['ok'] == true) {
        final cut =
            (await (await ui.instantiateImageCodec(await to.readAsBytes()))
                    .getNextFrame())
                .image;
        expect([cut.width, cut.height], [r['width'], r['height']]);
        expect(cut.width / cut.height, closeTo(900 / 552, .25));
        final seen = (await cut.toByteData())!;
        expect(seen.getUint8(3), 0, reason: 'nothing is left in the corner');
      } else {
        // An emulator without the internet or without Google Play services.
        expect(r['why'], isIn(['module', 'none', 'error']));
      }
    });
  }, timeout: const Timeout(Duration(minutes: 4)));

  testWidgets('the other plugins answer', (t) async {
    await t.runAsync(() async {
      expect(
          (await PackageInfo.fromPlatform()).packageName, 'com.mybike.my_bike');
      expect(await Geolocator.isLocationServiceEnabled(), isA<bool>());
      expect(await LocalAuthentication().isDeviceSupported(), isA<bool>());
      expect(await availableCameras(), isA<List<CameraDescription>>());
      expect(SpeechToText().isAvailable, isA<bool>());
      final updater = await const MethodChannel('com.mybike.my_bike/updater')
          .invokeMapMethod<String, dynamic>('installedInfo');
      expect(updater!['signerSha256List'], isNotEmpty);
      expect(
          await const MethodChannel('com.mybike.my_bike/updater')
              .invokeMethod<int>('freeBytes'),
          greaterThan(0));
      expect(
          await const MethodChannel('com.mybike.my_bike/gps')
              .invokeMethod<String>('deviceName'),
          isNotEmpty);
    });
  });

  testWidgets('keeps the three newest backups, and hands over what broke',
      (t) async {
    await t.runAsync(() async {
      const phone = MethodChannel('com.mybike.my_bike/updater');
      expect(await phone.invokeMethod<bool>('canShelve'), isTrue);
      final f = File('${(await getTemporaryDirectory()).path}/one.mybike');
      for (var day = 1; day <= 5; day++) {
        await f.writeAsString('backup $day');
        final r = await phone.invokeMapMethod<String, dynamic>('shelveBackup',
            {'path': f.path, 'name': 'my-bike-auto-2026-12-0$day.mybike'});
        expect(r!['saved'], isTrue, reason: '$r');
      }
      final kept = [
        for (final x
            in Directory('/storage/emulated/0/Download/My Bike').listSync())
          if (x is File) x
      ]..sort((a, b) => a.path.compareTo(b.path));
      expect([for (final x in kept) await x.readAsString()],
          ['backup 3', 'backup 4', 'backup 5']);

      final dir = await getApplicationSupportDirectory();
      final line = {'kind': 'android', 'error': 'x', 'stack': 'at a'};
      await File('${dir.path}/faults.txt').writeAsString(jsonEncode(line));
      final said = await phone.invokeMapMethod<String, dynamic>('faults');
      expect((said!['faults'] as List).single, line);
      expect(said['android'], isNotEmpty);
      expect((await phone.invokeMapMethod('faults'))!['faults'], isEmpty);
    });
  });

  // check_on_emulator.sh moves the phone, and turns its screen off and on when
  // this says so.
  testWidgets('the widget can be drawn, and after a crash it asks', (t) async {
    await t.runAsync(() async {
      const widget = MethodChannel('com.mybike.my_bike/widget');
      await widget.invokeMethod('tell', {
        'start': 'Start trip',
        'name': 'Shine 125',
        'range': '311',
        'unit': 'km left',
        'petrol': '6.22 L in the tank',
        'today': '14.4 km today',
        'left': 48,
      });
      expect(await widget.invokeMethod<bool>('draws'), isTrue);
      expect(await widget.invokeMethod<bool>('there'), isFalse);

      await CrashHelp.tryIt();
      await Future<void>.delayed(const Duration(seconds: 4));
      final s = await CrashHelp.state();
      expect([
        s['step'],
        s['seen'],
        (s['left'] as int) < 30
      ], [
        'COUNTING',
        true,
        true
      ], reason: '$s');
      await CrashHelp.phone.invokeMethod('fine');
      await Future<void>.delayed(const Duration(seconds: 3));
      final after = await CrashHelp.state();
      expect([after['step'], after['seen']], ['OVER', false]);
      debugPrint('HELP seen');
    });
  });

  testWidgets('a journey is followed, closed and handed over', (t) async {
    await t.runAsync(() async {
      const phone = MethodChannel('com.mybike.my_bike/journeys');
      final state = await phone.invokeMapMethod<String, dynamic>('state');
      expect([state!['on'], state['may']], [false, true]);
      await phone.invokeMethod('begin');
      await Future<void>.delayed(const Duration(seconds: 75));
      expect((await phone.invokeMapMethod('state'))!['running'], isTrue);
      await phone.invokeMethod('end');
      await Future<void>.delayed(const Duration(seconds: 3));
      final all = await phone.invokeListMethod<String>('finished');
      final raw = jsonDecode(all!.single) as Map, j = journeyFrom(raw)!;
      debugPrint('JOURNEY ${j['distance_km']} km');
      expect(j['distance_km'], inInclusiveRange(.4, 2));
      await phone.invokeMethod('taken', raw['id']);
      expect(await phone.invokeListMethod<String>('finished'), isEmpty);
    });
  });

  testWidgets('a lent vehicle is followed with the screen off', (t) async {
    await t.runAsync(() async {
      final heard = <({DateTime at, Map said})>[];
      var over = false;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((r) async {
        heard.add((
          at: DateTime.now(),
          said: jsonDecode(await utf8.decoder.bind(r).join()) as Map
        ));
        r.response
          ..statusCode = over ? 410 : 200
          ..write(jsonEncode(over
              ? {'ok': false, 'gone': true}
              : {'ok': true, 'distance_m': 7}));
        await r.response.close();
      });
      Future<void> until(String what, bool Function() ok) async {
        for (var i = 0; i < 240 && !ok(); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
        expect(ok(), isTrue, reason: what);
      }

      final trip = LentTrip('http://127.0.0.1:${server.port}');
      final key = LentTrip.newKey();
      expect(
          await trip.keepGoing('Ab3_-Ab3_-Ab3_-Ab3_-Ab', key,
              {'owner': 'Meera', 'vehicle': 'Splendor'}),
          isTrue);
      await until('it says something', () => heard.isNotEmpty);
      expect(heard.first.said['key'], key);
      debugPrint('LENT started');
      final screen = WidgetsBinding.instance;
      await until('the screen is off',
          () => screen.lifecycleState != AppLifecycleState.resumed);
      final off = DateTime.now().add(const Duration(seconds: 5));
      bool dark(({DateTime at, Map said}) h) =>
          h.at.isAfter(off) && (h.said['fixes'] as List).isNotEmpty;
      await until(
          'positions with the screen off', () => heard.where(dark).length >= 3);
      expect(screen.lifecycleState, isNot(AppLifecycleState.resumed));
      expect((await LentTrip.state())!['distance_m'], 7);
      // The owner ends it.
      over = true;
      Map<String, dynamic>? now;
      for (var i = 0; i < 60 && now?['over'] == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        now = await LentTrip.state();
      }
      expect([now!['over'], now['running']], ['ended', false]);
      final n = heard.length;
      await Future<void>.delayed(const Duration(seconds: 12));
      expect(heard.length, n, reason: 'nothing is sent after the end');
      await LentTrip.forget();
      expect(await LentTrip.state(), isNull);
      debugPrint('LENT seen');
      await until('the screen is on',
          () => screen.lifecycleState == AppLifecycleState.resumed);
      await server.close(force: true);
    });
  });
}
