import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_bike/api_client.dart';
import 'package:my_bike/core/calc.dart';
import 'package:my_bike/screens/login_screen.dart';
import 'package:my_bike/screens/setup_guide.dart';
import 'package:my_bike/services/bill_reader.dart';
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

  testWidgets('a new person signs up with a code and their details', (t) async {
    final api = FakeApi();
    Map<String, dynamic>? user;
    await show(
        t,
        LoginScreen(
            api: api, googleClientId: 'x', onSignedIn: (u) => user = u));
    expect(find.text('Continue with Google'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'new@example.com');
    await t.ensureVisible(find.text('Continue with email'));
    await t.tap(find.text('Continue with email'));
    await t.pumpAndSettle();
    expect(api.bodies['/api/auth/code']!['email'], 'new@example.com');

    api.replies['/api/auth/code/verify'] =
        ApiResult(401, false, {'error': 'That code is wrong or has expired.'});
    await t.enterText(find.byType(TextField), '111111');
    await t.pumpAndSettle();
    expect(find.text('That code is wrong or has expired.'), findsOneWidget);

    api.replies['/api/auth/code/verify'] = ApiResult(200, true,
        {'new_user': true, 'signup_token': 'tok', 'email': 'new@example.com'});
    await t.enterText(find.byType(TextField), '222222');
    await t.pumpAndSettle();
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
    await t.pumpAndSettle();
    final sent = api.bodies['/api/auth/signup']!;
    expect(sent['country'], 'India');
    expect(sent['phone'], '+91 9000000000');
    expect(sent['birth_date'], endsWith('-15'));
    expect(user!['id'], 'usr_1');
  });

  testWidgets('the email button and a copied code sign in without typing',
      (t) async {
    final api = FakeApi();
    var signedIn = 0;
    String? copied;
    t.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (c) async {
      return c.method == 'Clipboard.getData' && copied != null
          ? {'text': copied}
          : null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    Future<void> comeBack() async {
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
      await t.pump(const Duration(milliseconds: 500));
      await t.pumpAndSettle();
    }

    api.replies['/api/auth/code/verify'] =
        ApiResult(200, true, {'user': sampleUser});
    await show(
        t,
        LoginScreen(
            api: api, googleClientId: null, onSignedIn: (_) => signedIn++));
    copied = '654321';
    await comeBack();
    expect(signedIn, 0, reason: 'nothing was asked for yet');

    codeLink = 'code=123456&for=login&email=o%2B1%40example.com';
    await comeBack();
    expect(signedIn, 1);
    expect(api.bodies['/api/auth/code/verify'],
        {'email': 'o+1@example.com', 'code': '123456'});

    await t.pumpWidget(const SizedBox());
    await show(
        t,
        LoginScreen(
            api: api, googleClientId: null, onSignedIn: (_) => signedIn++));
    await t.enterText(find.byType(TextField), 'a@example.com');
    await t.ensureVisible(find.text('Continue with email'));
    await t.tap(find.text('Continue with email'));
    await t.pumpAndSettle();
    codeLink = 'code=999999&for=step_up&email=a%40example.com';
    copied = 'hello';
    await comeBack();
    expect(signedIn, 1);
    copied = '654321';
    await comeBack();
    expect(signedIn, 2);
    expect(api.bodies['/api/auth/code/verify']!['code'], '654321');
  });

  testWidgets('every setup step can be skipped', (t) async {
    var done = false;
    await show(t, SetupGuide(api: FakeApi(), onDone: () => done = true));
    for (var i = 1; i <= 6; i++) {
      expect(find.text('Step $i of 6'), findsOneWidget);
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
}
