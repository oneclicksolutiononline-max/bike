// Run on an emulator with the release build: R8 must not have removed anything
// that a plugin finds by its name.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:integration_test/integration_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:my_bike/data/local_db.dart';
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
}
