// A backup can be brought back completely, and only by who knows its password.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_bike/services/backup_service.dart';
import 'package:my_bike/services/secure_session.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'support/app.dart';

String token(Map<String, Object> claims) =>
    'mb_session=${Uri.encodeComponent('${base64Url.encode(utf8.encode(jsonEncode(claims)))}.sig')}';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(mockPlugins);
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('backup'));
  tearDown(() => dir.delete(recursive: true));

  final records = {
    'version': 2,
    'data': {
      'rides': [
        {'id': 'r1', 'start_place': 'Baner'}
      ]
    }
  };
  final photos = {
    'doc/a.jpg': Uint8List.fromList(List.generate(300000, (i) => i % 251)),
    'bill/b.pdf': Uint8List.fromList([1, 2, 3]),
  };
  Future<File> make([String name = 'a.mybike']) =>
      BackupService.write(File('${dir.path}/$name'), records,
          password: 'gupt पासवर्ड',
          photos: photos.keys.toList(),
          photo: (k) async => photos[k]!,
          rounds: 10);
  Matcher problem(String text) => throwsA(
      isA<BackupProblem>().having((e) => e.message, 'message', contains(text)));

  test('comes back whole, with every photo', () async {
    final f = await make();
    final info = await BackupService.look(f);
    expect((info.version, info.photos, info.locked), (3, 2, true));
    final back = <String, Uint8List>{};
    final r = await BackupService.read(f, 'gupt पासवर्ड',
        onPhoto: (k, b) async => back[k] = Uint8List.fromList(b));
    expect(r, records);
    expect(back, photos);
    final raw = latin1.decode(f.readAsBytesSync());
    expect(raw.contains('Baner') || raw.contains('doc/a.jpg'), false);
  });

  test('a wrong password, a cut or a changed file is noticed', () async {
    final f = await make();
    await expectLater(BackupService.read(f, 'other'), problem('password'));
    final bytes = f.readAsBytesSync();
    final cut = File('${dir.path}/cut')
      ..writeAsBytesSync(bytes.sublist(0, bytes.length - 40));
    await expectLater(
        BackupService.read(cut, 'gupt पासवर्ड'), problem('damaged'));
    final changed = File('${dir.path}/changed')
      ..writeAsBytesSync(Uint8List.fromList(bytes)..[bytes.length ~/ 2] ^= 1);
    await expectLater(
        BackupService.read(changed, 'gupt पासवर्ड'), problem('damaged'));
    final other = File('${dir.path}/x.jpg')..writeAsBytesSync([0xFF, 0xD8]);
    await expectLater(BackupService.look(other), problem('not a My Bike'));
  });

  test('files that earlier versions exported can still be read', () async {
    final f = File('${dir.path}/old.json')
      ..writeAsStringSync(jsonEncode(records));
    expect((await BackupService.look(f)).locked, false);
    expect(await BackupService.read(f, ''), records);
    f.writeAsStringSync('{"x":1}');
    await expectLater(BackupService.read(f, ''), problem('not a My Bike'));
  });

  group('the session', () {
    final soon = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    test('moves out of the plain settings', () async {
      final good = token({'exp': soon + 1000, 'iat': soon});
      SharedPreferences.setMockInitialValues({'mb_session_cookie': good});
      expect(await SecureSession.loadCookie(), good);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('mb_session_cookie'), isNull);
      expect(await SecureSession.loadCookie(), good);
      expect(await const FlutterSecureStorage().readAll(), containsValue(good));
    });
    test('that has ended shows nothing, even offline', () async {
      await SecureSession.saveCookie(token({'exp': soon - 5}));
      expect(await SecureSession.loadCookie(), isNull);
      expect(await const FlutterSecureStorage().readAll(), isEmpty);
    });
    test('is renewed when it is old or not made for this phone', () {
      expect(SecureSession.isFresh(token({'iat': soon, 'sid': 'a'})), true);
      expect(SecureSession.isFresh(token({'iat': soon})), false);
      expect(
          SecureSession.isFresh(token({'iat': soon - 4 * 86400, 'sid': 'a'})),
          false);
    });
  });
}
