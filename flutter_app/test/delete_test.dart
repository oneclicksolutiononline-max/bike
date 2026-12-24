import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_bike/api_client.dart';
import 'package:my_bike/data/local_db.dart';
import 'package:my_bike/screens/delete_screen.dart';
import 'package:my_bike/screens/login_screen.dart';
import 'package:my_bike/state/bike_store.dart';
import 'package:my_bike/services/google_auth.dart';
import 'package:my_bike/theme.dart';
import 'support/app.dart';
import 'support/fakes.dart';

/// The page by itself, on a phone with or without a lock of its own.
Future<({TestApp app, List<String> done})> _open(WidgetTester t,
    {Map<String, dynamic>? waiting, bool? unlock}) async {
  t.view.physicalSize = const Size(1179, 2556);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/local_auth'),
      (c) async => switch (c.method) {
            'isDeviceSupported' => unlock != null,
            'authenticate' => unlock ?? false,
            _ => null
          });
  final app = TestApp();
  app.api.eraseWaiting = waiting;
  await app.signIn();
  final done = <String>[];
  final store = BikeStore(api: app.api, sync: app.sync);
  await t.pumpWidget(MaterialApp(
      theme: BikeTheme.light(),
      home: DeleteScreen(
          store: store,
          account: app.account,
          onFresh: () => done.add('fresh'),
          onGone: () => done.add('gone'))));
  await t.pumpAndSettle();
  return (app: app, done: done);
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  // What is on the phone is deleted for real, outside of the test's own time.
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 100));
    await t
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
  }
  await t.pumpAndSettle();
}

final _button = find.byType(FilledButton);
bool _on(WidgetTester t) =>
    t.widget<FilledButton>(_button.last).onPressed != null;

void main() {
  setUp(mockPlugins);

  testWidgets('starting afresh takes the word, and leaves nothing on the phone',
      (t) async {
    final x = await _open(t);
    expect(find.text('212'), findsOneWidget, reason: 'what is there is said');
    await LocalDb.writeCache('old', {'a': 1});
    await _tap(t, find.text('Start afresh'));
    expect(_on(t), isFalse);
    await t.enterText(find.byKey(const ValueKey('delete_word')), 'delet');
    await t.pump();
    expect(_on(t), isFalse);
    await t.enterText(find.byKey(const ValueKey('delete_word')), 'delete');
    await t.pump();
    expect(_on(t), isTrue);
    x.app.api.replies['/api/erase'] = ApiResult(200, true, {'ok': true});
    await _tap(t, _button.last);
    expect(x.app.api.bodies['/api/erase'],
        {'confirm': 'DELETE', 'now': false, 'keep_vehicles': true});
    expect(x.done, ['fresh']);
    expect(await LocalDb.readCache('old'), isNull);
    await t.pump(const Duration(seconds: 4));
  });

  testWidgets('the account, at once: only after the lock of the phone',
      (t) async {
    final x = await _open(t, unlock: false);
    Future<void> ask() async {
      await _tap(t, find.text('Delete my account'));
      await _tap(t, find.byType(CupertinoSwitch).last);
      await t.enterText(find.byKey(const ValueKey('delete_word')), 'DELETE');
      await t.pump();
      await _tap(t, _button.last);
    }

    await ask();
    expect(x.app.api.bodies['/api/account/close'], isNull);
    expect(x.done, isEmpty);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/local_auth'),
        (c) async => true);
    x.app.api.replies['/api/account/close'] =
        ApiResult(200, true, {'ok': true});
    await ask();
    expect(x.app.api.bodies['/api/account/close']!['now'], true);
    expect(x.done, ['gone']);
    await t.pump(const Duration(seconds: 4));
  });

  testWidgets('what waits can be brought back', (t) async {
    final x = await _open(t, waiting: {
      'erase_at': '2030-01-08T06:00:00.000Z',
      'by': 'person',
      'trips': 212
    });
    expect(find.textContaining('Your old records wait until'), findsOneWidget);
    x.app.api.replies['/api/erase/undo'] = ApiResult(200, true, {'ok': true});
    await _tap(t, find.text('Bring them back'));
    expect(x.app.api.bodies.containsKey('/api/erase/undo'), isTrue);
    expect(x.done, ['fresh']);
    await t.pump(const Duration(seconds: 4));
  });

  testWidgets('signing in to a deleted account offers to have it back',
      (t) async {
    final api = FakeApi();
    api.replies['/api/auth/google'] = ApiResult(403, false, {
      'error': 'This account is deleted on 2030-01-08.',
      'closed': {
        'erase_at': '2030-01-08T06:00:00.000Z',
        'by': 'person',
        'token': 'tok'
      }
    });
    api.replies['/api/auth/reopen'] = ApiResult(200, true, {
      'ok': true,
      'user': {'id': 'usr_1'}
    });
    Map<String, dynamic>? user;
    final real = googleIdToken;
    googleIdToken = () async => 'google';
    addTearDown(() => googleIdToken = real);
    await t.pumpWidget(
        MaterialApp(home: LoginScreen(api: api, onSignedIn: (u) => user = u)));
    await t.pumpAndSettle();
    await _tap(t, find.text('Continue with Google'));
    expect(find.text('Have your account back?'), findsOneWidget);
    await _tap(t, find.text('Bring everything back'));
    expect(api.bodies['/api/auth/reopen'], {'token': 'tok', 'what': 'back'});
    expect(user!['id'], 'usr_1');
  });
}
