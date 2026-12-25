import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_bike/api_client.dart';
import 'package:my_bike/data/local_db.dart';
import 'package:my_bike/l10n/tongue.dart';
import 'package:my_bike/screens/approvals_screen.dart';
import 'package:my_bike/services/consents.dart';
import 'package:my_bike/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'support/app.dart';
import 'support/fakes.dart';

final _pages = GlobalKey<NavigatorState>();
List<Map> _said(TestApp app) => [
      for (final b in [app.api.bodies['/api/consents']])
        if (b != null) (b['answers'] as List).single as Map
    ];

Future<TestApp> _open(WidgetTester t, Widget Function(TestApp app) page) async {
  t.view.physicalSize = const Size(1179, 2556);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  final app = TestApp();
  await app.signIn();
  Consents.pages = _pages;
  addTearDown(() => Consents.pages = null);
  app.api.replies['/api/consents'] = ApiResult(200, true, {'ok': true});
  await t.runAsync(() => Consents.load(app.api, app.sync));
  Consents.pretend(const []);
  // As in main.dart: the whole app changes its language.
  final home = page(app);
  await t.pumpWidget(ValueListenableBuilder(
      valueListenable: Tongue.code,
      builder: (_, language, __) => MaterialApp(
          navigatorKey: _pages,
          locale: Locale(language),
          supportedLocales: Tongue.locales,
          localizationsDelegates: Tongue.delegates,
          theme: BikeTheme.light(),
          home: home)));
  await _read(t);
  return app;
}

/// The words come out of files, outside of the test's own time.
Future<void> _read(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 120));
    await t
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
  }
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, String text) async {
  for (var i = 0; i < 20 && find.text(text).evaluate().isEmpty; i++) {
    await t.drag(
        find.byType(Scrollable).hitTestable().first, const Offset(0, -160));
    await t.pump();
  }
  await t.ensureVisible(find.text(text).last);
  await t.pumpAndSettle();
  await t.tap(find.text(text).last);
  await _read(t);
}

void main() {
  setUp(mockPlugins);

  testWidgets('asks in whole words, keeps the answer and does not ask again',
      (t) async {
    final app = await _open(t, (_) => const Scaffold());
    bool? yes;
    Consents.need('location').then((v) => yes = v);
    await _read(t);
    expect(find.text('My location'), findsOneWidget);
    for (final part in ['What is kept', 'What for', 'Who else gets it']) {
      expect(find.text(part), findsOneWidget);
    }
    expect(find.textContaining('take this back at any time'), findsOneWidget);
    expect(find.textContaining('within 90 days'), findsOneWidget);
    await _tap(t, 'I agree');
    expect(yes, isTrue);
    final said = _said(app).single;
    expect([said['purpose'], said['choice'], said['version'], said['lang']],
        ['location', 'given', Consents.version, 'en']);
    expect(await Consents.need('location'), isTrue, reason: 'no second time');
  });

  testWidgets('no is no, and closing the page is no answer', (t) async {
    final app = await _open(t, (_) => const Scaffold());
    bool? yes;
    Consents.need('voice').then((v) => yes = v);
    await _read(t);
    await t.binding.handlePopRoute();
    await _read(t);
    expect([yes, _said(app).length], [false, 0]);
    Consents.need('voice').then((v) => yes = v);
    await _read(t);
    await _tap(t, 'I do not agree');
    expect([yes, _said(app).single['choice']], [false, 'refused']);
    expect(Consents.has('voice'), isFalse);
  });

  testWidgets('it is taken back where it stands', (t) async {
    final app =
        await _open(t, (app) => ApprovalsScreen(api: app.api, onDelete: () {}));
    Consents.pretend(['account', 'ai']);
    Consents.changed.value++;
    await _read(t);
    expect(find.text('Agreed on 24 Dec 2026'), findsNWidgets(2));
    expect(find.text('Not asked yet'), findsNWidgets(5));
    await _tap(t, 'Claude AI');
    await _tap(t, 'Take back');
    await _tap(t, 'Take back');
    expect([_said(app).single['purpose'], _said(app).single['choice']],
        ['ai', 'taken_back']);
    expect(Consents.has('ai'), isFalse);
    await _tap(t, 'I agree');
    expect(Consents.has('ai'), isTrue, reason: 'one tap as well');
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('taking back the first one leads to deleting the account',
      (t) async {
    var delete = 0;
    await _open(
        t, (app) => ApprovalsScreen(api: app.api, onDelete: () => delete++));
    Consents.pretend(['account']);
    Consents.changed.value++;
    await _read(t);
    await _tap(t, 'My records in My Bike');
    await _tap(t, 'Take back and delete my account');
    expect(delete, 1);
  });

  testWidgets('it opens only with the two it needs, the others are free',
      (t) async {
    addTearDown(() => Tongue.code.value = 'en');
    var opened = 0;
    var phone = 0; // 0 is denied, 2 is while in use
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('flutter.baseflow.com/geolocator'), (c) async {
      if (c.method == 'requestPermission') phone = 2;
      return phone;
    });
    final app = await _open(
        t,
        (_) => PermissionScreen(
            onDone: () => opened++, onSignOut: () {}, onDelete: () {}));
    bool ready() =>
        t
            .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Open My Bike'))
            .onPressed !=
        null;
    Future<void> allow(String p, String answer) async {
      await t.ensureVisible(find.byKey(ValueKey('allow_$p')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(ValueKey('allow_$p')));
      await _read(t);
      await _tap(t, answer);
    }

    expect(find.text('Allow'), findsNWidgets(5));
    expect(ready(), isFalse);
    await allow('account', 'I agree');
    expect(ready(), isFalse);
    await allow('location', 'I do not agree');
    expect([ready(), phone, Consents.closed], [false, 0, true],
        reason: 'Android is not even asked');
    await allow('location', 'I agree');
    expect([ready(), phone, Consents.closed], [true, 2, false]);
    // The others do not keep it closed.
    await allow('ai', 'I do not agree');
    expect([ready(), Consents.closed], [true, false]);
    expect(_said(app).single['choice'], 'refused');
    await t.tap(find.text('Open My Bike'));
    expect(opened, 1);
    expect(await Consents.mayOpen(), isTrue);
    phone = 0;
    expect(await Consents.mayOpen(), isFalse,
        reason: 'taken away in the settings of Android');
  });

  testWidgets('the first page fits small phones in all four languages',
      (t) async {
    addTearDown(() => Tongue.code.value = 'en');
    await _open(
        t,
        (_) =>
            PermissionScreen(onDone: () {}, onSignOut: () {}, onDelete: () {}));
    t.view.physicalSize = const Size(320, 568);
    t.view.devicePixelRatio = 1;
    for (final (l, word) in [
      ('mr', 'परवानग्या'),
      ('hi', 'इजाज़तें'),
      ('ur', 'اجازتیں'),
    ]) {
      await t.runAsync(() => Tongue.choose(l));
      await _read(t);
      expect(find.text(word), findsOneWidget, reason: l);
      expect(t.takeException(), isNull, reason: l);
    }
    await t.runAsync(() => Tongue.choose('en'));
  });

  testWidgets('only the permission whose words changed is asked again',
      (t) async {
    SharedPreferences.setMockInitialValues({
      'mb_consents_${LocalDb.owner}': jsonEncode({
        for (final p in Consents.all)
          p: {
            'choice': p == 'voice' ? 'refused' : 'given',
            'version': '1',
            'at': '2026-12-24T09:00:00Z'
          }
      })
    });
    final api = FakeApi()..offline = true;
    await t.runAsync(() => Consents.load(api, FakeSync(api)));
    expect([
      for (final p in Consents.all)
        if (Consents.open(p)) p
    ], [
      'account'
    ]);
    expect(Consents.refused('voice'), isTrue, reason: 'a no stays a no');
    expect(Consents.closed, isFalse);
    expect(approvalText(Consents.of('account'), 'account'),
        startsWith('The words have changed'));
    expect(approvalText(Consents.of('location'), 'location'),
        'Agreed on 24 Dec 2026');
    expect(approvalText(Consents.of('account')), 'Agreed on 24 Dec 2026',
        reason: 'what was answered then stays so in the list');
  });

  test('the receipt has the words, the day and the seal', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final html = await receiptHtml({
      'whole': true,
      'rows': [
        {
          'purpose': 'location',
          'version': Consents.version,
          'lang': 'mr',
          'choice': 'given',
          'at': '2026-12-24T09:00:00.000Z',
          'device': '<Pixel>',
          'app_version': '3.18.0',
          'seal': 'abc123'
        },
        {
          'purpose': 'account',
          'version': '1',
          'lang': 'en',
          'choice': 'given',
          'at': '2026-12-23T09:00:00.000Z',
          'seal': 'def456',
          'words': {
            'title': 'The old title',
            'parts': [
              {'head': 'Who else gets it', 'text': 'The old words'}
            ]
          }
        }
      ]
    });
    for (final x in [
      'माझे लोकेशन',
      'काय ठेवले जाते',
      '24 Dec 2026',
      'abc123',
      '&lt;Pixel&gt;',
      'One Click Solution',
      'The old title',
      'The old words',
      '23 Dec 2026'
    ]) {
      expect(html, contains(x));
    }
  });
}
