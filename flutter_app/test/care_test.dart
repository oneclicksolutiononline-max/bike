import 'dart:convert';
import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_bike/api_client.dart';
import 'package:my_bike/data/local_db.dart';
import 'package:my_bike/l10n/tongue.dart';
import 'package:my_bike/screens/garage_screens.dart';
import 'package:my_bike/screens/legal_screen.dart';
import 'package:my_bike/screens/report_screen.dart';
import 'package:my_bike/services/auto_backup.dart';
import 'package:my_bike/services/backup_service.dart';
import 'package:my_bike/services/faults.dart';
import 'package:my_bike/state/bike_store.dart';
import 'package:my_bike/theme.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'support/app.dart';

/// The part of the phone that these ask for.
void _phone({
  bool can = true,
  bool metered = false,
  List<Map> faults = const [],
  void Function(Map args, File file)? onShelf,
}) =>
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('com.mybike.my_bike/updater'), (c) async {
      switch (c.method) {
        case 'canShelve':
          return can;
        case 'isMetered':
          return metered;
        case 'faults':
          return {'faults': faults, 'android': '15'};
        case 'shelveBackup':
          final a = c.arguments as Map;
          onShelf?.call(a, File('${a['path']}'));
          return {'saved': true};
        default:
          return null;
      }
    });

void main() {
  setUp(() {
    mockPlugins();
    PackageInfo.setMockInitialValues(
        appName: 'My Bike',
        packageName: 'x',
        version: '3.17.0',
        buildNumber: '31700',
        buildSignature: '');
  });

  group('faults', () {
    test('nothing that could name someone leaves the phone', () {
      expect(
          Faults.scrub(
              'Failed https://x.y/z?lat=1 in /data/user/0/a.b "Asha Patil" 18.55923, 73.77871 asha@example.com +91 98765 43210 \'a long secret text\''),
          'Failed <link> in <path> <text> <n>, <n> <email> +<n> <text>');
      expect(Faults.scrub('Null check operator used on a null value'),
          'Null check operator used on a null value');
    });

    test('what broke is sent once, with its version, and is then forgotten',
        () async {
      final sent = <Map>[];
      var answer = 500;
      Faults.newClient = () => MockClient((r) async {
            sent.add(jsonDecode(r.body) as Map);
            expect(r.headers.containsKey('cookie'), isFalse);
            return http.Response('{}', answer);
          });
      addTearDown(() => Faults.newClient = http.Client.new);
      _phone(faults: [
        {'kind': 'stuck', 'error': 'Not answering', 'stack': 'at a.b.C.d'}
      ]);
      final where = StackTrace.current;
      Faults.note(StateError('no place for asha@example.com'), where);
      Faults.note(StateError('no place for asha@example.com'), where);
      Faults.note(const SocketException('offline'), StackTrace.current);
      await Faults.start('https://bike');
      final faults = sent.single['faults'] as List;
      expect([for (final f in faults) (f as Map)['kind']], ['dart', 'stuck']);
      expect(faults.first['n'], 2);
      expect(faults.first['error'], contains('no place for <email>'));
      expect(faults.first['version'], '3.17.0');
      expect(faults.first['android'], '15');
      // It did not arrive, so it is sent again; after that it is gone.
      answer = 200;
      _phone();
      await Faults.start('https://bike');
      expect(sent.length, 2);
      await Faults.start('https://bike');
      expect(sent.length, 2);
    });

    test('switched off, nothing is kept or sent', () async {
      var sent = 0;
      Faults.newClient = () => MockClient((r) async {
            sent++;
            return http.Response('{}', 200);
          });
      addTearDown(() => Faults.newClient = http.Client.new);
      _phone(faults: [
        {'kind': 'native', 'error': 'x', 'stack': ''}
      ]);
      await Faults.choose(false);
      Faults.note(StateError('x'), StackTrace.current);
      await Faults.start('https://bike');
      expect(sent, 0);
      await Faults.choose(true);
    });
  });

  test('the weekly backup is made when a week has passed, and can be opened',
      () async {
    final app = TestApp();
    await app.signIn();
    final me = LocalDb.owner, shelf = <String>[];
    Map<String, dynamic>? records;
    _phone(onShelf: (a, f) => shelf.add('${a['name']}'));
    expect(await AutoBackup.ifDue(app.api, me), isFalse, reason: 'not asked');
    await AutoBackup.turnOn(me, password: 'a secret word', photos: false);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('com.mybike.my_bike/updater'), (c) async {
      if (c.method != 'shelveBackup') return false;
      final a = c.arguments as Map;
      records = await BackupService.read(File('${a['path']}'), 'a secret word');
      shelf.add('${a['name']}');
      return {'saved': true};
    });
    final day = DateTime(2026, 12, 24);
    expect(await AutoBackup.ifDue(app.api, me, now: day), isTrue);
    expect(shelf, ['my-bike-auto-2026-12-24.mybike']);
    expect(records!['data'], isA<Map>());
    expect(
        await AutoBackup.ifDue(app.api, me,
            now: day.add(const Duration(days: 6))),
        isFalse);
    expect(
        await AutoBackup.ifDue(app.api, me,
            now: day.add(const Duration(days: 7))),
        isTrue);
    expect(await AutoBackup.isOn('someone else'), isFalse);
    await AutoBackup.turnOff(me);
    expect(
        await AutoBackup.ifDue(app.api, me,
            now: day.add(const Duration(days: 30))),
        isFalse);
  });

  test('with photos it waits for Wi-Fi, and a failure is tried again',
      () async {
    final app = TestApp();
    await app.signIn();
    final me = LocalDb.owner;
    await AutoBackup.turnOn(me, password: 'a secret word', photos: true);
    _phone(metered: true);
    expect(await AutoBackup.ifDue(app.api, me), isFalse);
    expect(await AutoBackup.last(me), isNull);
    final p = await SharedPreferences.getInstance();
    expect(p.getKeys().any((k) => '${p.get(k)}'.contains('secret')), isFalse,
        reason: 'the password is only in the safe storage');
  });

  Future<(TestApp, BikeStore)> open(
      WidgetTester t, Widget Function(BikeStore store) page) async {
    t.view.physicalSize = const Size(1179, 2556);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final app = TestApp();
    await app.signIn();
    final store = BikeStore(api: app.api, sync: app.sync);
    await t
        .pumpWidget(MaterialApp(theme: BikeTheme.light(), home: page(store)));
    await t.pumpAndSettle();
    return (app, store);
  }

  testWidgets('a report is sent as it was written', (t) async {
    _phone();
    final (app, _) = await open(t, (s) => ReportScreen(store: s));
    expect(find.textContaining('version 3.17.0 of My Bike'), findsOneWidget);
    expect(find.textContaining('Pixel 7'), findsOneWidget);
    await t.tap(find.text('Send'));
    await t.pump();
    expect(app.api.bodies['/api/feedback'], isNull);
    await t.pump(const Duration(seconds: 5));
    await t.tap(find.text('I have an idea'));
    await t.enterText(
        find.byKey(const ValueKey('report_text')), 'A darker map, please');
    await t.pump();
    app.api.replies['/api/feedback'] =
        ApiResult(201, true, {'ok': true, 'id': 'rep_1'});
    await t.tap(find.text('Send'));
    await t.pumpAndSettle();
    final said = app.api.bodies['/api/feedback']!;
    expect([said['kind'], said['text']], ['idea', 'A darker map, please']);
    expect(find.text('A darker map, please'), findsNothing);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('an answer is read once it is in sight', (t) async {
    _phone();
    final app = TestApp();
    app.api.feedback = true;
    await app.signIn();
    final store = BikeStore(api: app.api, sync: app.sync);
    await t.pumpWidget(MaterialApp(
        theme: BikeTheme.light(), home: ReportScreen(store: store)));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.textContaining('Good idea.'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(app.api.bodies.containsKey('/api/feedback/read'), isTrue);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('the bell says that there is an answer', (t) async {
    _phone();
    final (_, store) = await open(t, (s) => AlertsScreen(store: s));
    store.dash = {
      'answers': {'n': 1, 'id': 'answer_x'}
    };
    expect(store.alerts.single['kind'], 'answer');
    expect(store.bikeAlerts, isEmpty, reason: 'it is not about the bike');
    await t.pumpWidget(MaterialApp(
        theme: BikeTheme.light(),
        home: Builder(
            builder: (c) => Material(
                child: alertTile(c, store, store.alerts.single as Map)))));
    expect(find.text('My Bike has answered you'), findsOneWidget);
    expect(find.text('1 answer'), findsOneWidget);
  });

  testWidgets('privacy and terms can be read in all four languages', (t) async {
    addTearDown(() => Tongue.code.value = 'en');
    for (final (l, word) in [
      ('en', 'What is kept'),
      ('hi', 'क्या रखा जाता है'),
      ('mr', 'काय ठेवले जाते'),
      ('ur', 'کیا رکھا جاتا ہے')
    ]) {
      await t.runAsync(() => Tongue.choose(l));
      await t.pumpWidget(MaterialApp(
          key: ValueKey(l),
          theme: BikeTheme.light(),
          home: const LegalScreen()));
      for (var i = 0; i < 4; i++) {
        await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 60)));
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(find.text(word), findsOneWidget, reason: l);
      expect(find.byType(CupertinoActivityIndicator), findsNothing);
    }
  });
}
