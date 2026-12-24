import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_bike/api_client.dart';
import 'package:my_bike/core/calc.dart';
import 'package:my_bike/screens/crop_screen.dart';
import 'package:my_bike/screens/login_screen.dart';
import 'package:my_bike/screens/setup_guide.dart';
import 'package:my_bike/services/app_lock.dart';
import 'package:my_bike/services/bill_reader.dart';
import 'package:my_bike/services/google_auth.dart';
import 'package:my_bike/state/account.dart';
import 'package:my_bike/theme.dart';
import 'support/app.dart';
import 'support/fakes.dart';

void main() {
  setUp(mockPlugins);

  Future<void> show(WidgetTester t, Widget w) async {
    t.view.physicalSize = const Size(1080, 2100);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
        theme: BikeTheme.dark(),
        builder: (c, child) => MediaQuery.withClampedTextScaling(
            minScaleFactor: 1.15, child: child!),
        home: w));
    await t.pumpAndSettle();
  }

  testWidgets('a new person signs up with Google and their details', (t) async {
    final api = FakeApi();
    Map<String, dynamic>? user;
    String? answer;
    final real = googleIdToken;
    googleIdToken = () async => answer;
    addTearDown(() => googleIdToken = real);
    await show(t, LoginScreen(api: api, onSignedIn: (u) => user = u));
    expect(find.byType(TextField), findsNothing);

    // Closing Google's chooser changes nothing.
    await t.ensureVisible(find.text('Continue with Google'));
    await t.tap(find.text('Continue with Google'));
    await t.pumpAndSettle();
    expect(api.writes, isEmpty);

    answer = 'google-proof';
    api.replies['/api/auth/google'] = ApiResult(
        401, false, {'error': 'Google sign-in could not be confirmed.'});
    await t.tap(find.text('Continue with Google'));
    await t.pumpAndSettle();
    expect(find.text('Google sign-in could not be confirmed.'), findsOneWidget);

    api.replies['/api/auth/google'] = ApiResult(200, true,
        {'new_user': true, 'signup_token': 'tok', 'email': 'new@example.com'});
    await t.ensureVisible(find.text('Continue with Google'));
    await t.tap(find.text('Continue with Google'));
    await t.pumpAndSettle();
    expect(api.bodies['/api/auth/google'], {'id_token': 'google-proof'});
    expect(find.text('About you'), findsOneWidget);
    await t.ensureVisible(find.text('Create account'));
    await t.tap(find.text('Create account'));
    await t.pumpAndSettle();
    expect(find.text('Enter your name.'), findsOneWidget);
    expect(api.writes, isNot(contains('POST /api/auth/signup')));

    await t.enterText(find.widgetWithText(TextField, 'Name'), 'Asha');
    await t.enterText(find.widgetWithText(TextField, 'Surname'), 'Patil');
    await t.enterText(
        find.widgetWithText(TextField, 'Mobile number'), '9000000000');
    await t.ensureVisible(find.text('Date of birth'));
    await t.tap(find.text('Date of birth'));
    await t.pumpAndSettle();
    await t.tap(find.text('${DateTime.now().year - 25}'));
    await t.pumpAndSettle();
    await t.tap(find.text('15'));
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    api.replies['/api/auth/signup'] =
        ApiResult(200, true, {'user': sampleUser});
    await t.ensureVisible(find.text('Create account'));
    await t.tap(find.text('Create account'));
    // The notice comes first; without agreeing nothing is sent.
    Future<void> notice() async {
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 100));
        await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
      }
      await t.pumpAndSettle();
    }

    await notice();
    await t.ensureVisible(find.text('I do not agree'));
    await t.pumpAndSettle();
    await t.tap(find.text('I do not agree'));
    await t.pumpAndSettle();
    expect(api.writes, isNot(contains('POST /api/auth/signup')));
    await t.ensureVisible(find.text('Create account'));
    await t.tap(find.text('Create account'));
    await notice();
    expect(find.text('My records in My Bike'), findsOneWidget);
    await t.ensureVisible(find.text('I agree'));
    await t.pumpAndSettle();
    await t.tap(find.text('I agree'));
    await t.pumpAndSettle();
    final sent = api.bodies['/api/auth/signup']!;
    expect(sent['country'], 'India');
    expect(sent['phone'], '+91 9000000000');
    expect(sent['birth_date'], endsWith('-15'));
    expect(user!['id'], 'usr_1');
  });

  testWidgets('a photo can be moved, zoomed and turned but never leaves a gap',
      (t) async {
    final v = CropView(const Size(1600, 900), const Size(300, 300));
    expect(v.scale, closeTo(300 / 900, 1e-9));
    v
      ..shift = const Offset(900, 50)
      ..settle();
    expect(v.shift.dx, closeTo((1600 / 3 - 300) / 2, 1e-6));
    expect(v.shift.dy, 0);
    v.turn();
    expect(v.shift.dx, 0, reason: 'the long side now runs up and down');
    expect(v.shift.dy, closeTo((1600 / 3 - 300) / 2, 1e-6));
    v
      ..zoom = 99
      ..settle();
    expect(v.zoom, 6);
  });

  testWidgets('every setup step can be skipped', (t) async {
    var done = false;
    await show(t, SetupGuide(api: FakeApi(), onDone: () => done = true));
    for (var i = 1; i <= 4; i++) {
      expect(find.text('Step $i of 4'), findsOneWidget);
      expect(t.takeException(), isNull);
      final next = find.text('Not now').hitTestable();
      await t.tap(next.evaluate().isNotEmpty
          ? next
          : find.byType(FilledButton).hitTestable());
      await t.pump(const Duration(milliseconds: 600));
      await t.pumpAndSettle();
    }
    expect(done, isTrue);
  });

  test('another person on the same phone starts clean', () async {
    final a = Account(FakeApi());
    await a.set(sampleUser);
    expect(a.initials, 'AP');
    expect(await Account(FakeApi()).restore(), isTrue);
    await a.clear();
    expect(a.signedIn, isFalse);
    expect(await Account(FakeApi()).restore(), isFalse);
  });

  test('petrol slips are read by their arithmetic', () {
    final r = BillReader.parseFuelText(
        'CITY FUELS\nTxn 004512  22/12/2026 18:40\nRATE 105.41\nVOLUME(L) 4.74\nAMOUNT Rs. 499.64\nPh 9000000000');
    expect([r!.rate, r.litres, r.amount], [105.41, 4.74, 499.64]);
    expect(BillReader.parseFuelText('Bill 1204 Total 350.00'), isNull);
    expect(BillReader.parseFuelText('1,054.10  105.41  10.00')!.amount, 1054.1);
  });

  test('a route survives simplifying and encoding', () {
    final line = [
      for (var i = 0; i < 500; i++) (lat: 18.5 + i * 0.0001, lng: 73.8),
      for (var i = 0; i < 500; i++) (lat: 18.55, lng: 73.8 + i * 0.0001),
    ];
    final short = BikeCalc.simplifyPath(line);
    expect(short.length, lessThan(6));
    final back = BikeCalc.decodePolyline(BikeCalc.encodePolyline(short));
    expect(back.first.lat, closeTo(18.5, 1e-5));
    expect(back.last.lng, closeTo(73.8499, 1e-5));
    expect(back.length, short.length);
  });

  testWidgets('the lock closes at once, or after the chosen minutes',
      (t) async {
    mockPlugins();
    await AppLock.init();
    expect(AppLock.after.value, 1);
    AppLock.enabled.value = true;
    addTearDown(AppLock.reset);
    // Signed in a moment ago: open.
    Widget app(bool active) => MaterialApp(
        home: AppLockGate(active: active, child: const Text('inside')));
    await t.pumpWidget(app(false));
    await t.pumpWidget(app(true));
    Future<void> leaveAndReturn() async {
      for (final s in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed
      ]) {
        t.binding.handleAppLifecycleStateChanged(s);
      }
      await t.pumpAndSettle();
    }

    await leaveAndReturn();
    expect(find.text('My Bike is locked'), findsNothing);
    await AppLock.setAfter(0);
    // The photo gallery the app opened itself is not leaving it.
    AppLock.excuseOnce();
    await leaveAndReturn();
    expect(find.text('My Bike is locked'), findsNothing);
    await leaveAndReturn();
    expect(find.text('My Bike is locked'), findsOneWidget);
    await AppLock.init();
    expect(AppLock.after.value, 0);
  });
}
