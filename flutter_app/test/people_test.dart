import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_bike/screens/crash_help.dart';
import 'package:my_bike/services/crash_help.dart';
import 'support/app.dart';

Future<TestApp> _profile(WidgetTester t) async {
  t.view.physicalSize = const Size(1179, 2556);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  final app = TestApp();
  await app.signIn();
  await t.pumpWidget(app.widget);
  await t.pumpAndSettle();
  await t.tap(find.bySemanticsLabel('Profile'));
  await t.pumpAndSettle();
  return app;
}

Future<void> _open(WidgetTester t, String row, {Type? page}) async {
  await t.scrollUntilVisible(find.text(row), 200,
      scrollable: page == null
          ? find.byType(Scrollable).hitTestable().first
          : find
              .descendant(
                  of: find.byType(page), matching: find.byType(Scrollable))
              .first);
  await t.pumpAndSettle();
  await t.tap(find.text(row));
  await t.pumpAndSettle();
}

Future<void> _press(WidgetTester t, String text) async {
  await t.ensureVisible(find.text(text).last);
  await t.pumpAndSettle();
  await t.tap(find.text(text).last);
  await t.pumpAndSettle();
}

void main() {
  setUp(mockPlugins);

  testWidgets('everyone with their own account; money between the two',
      (t) async {
    final app = await _profile(t);
    app.api.withPeople();
    await _open(t, 'People');
    expect(find.text('You owe Ravi ₹66'), findsOneWidget);
    expect(find.text('Asha owes you ₹65'), findsOneWidget);
    expect(find.text('86.2 km'), findsOneWidget);
    await _press(t, 'Ravi');
    expect(find.text('You owe Ravi ₹66'), findsOneWidget);
    expect(find.text('Paid for petrol'), findsOneWidget);
    await _press(t, 'I gave Ravi money');
    await t.enterText(find.byType(TextField).first, '66');
    await _press(t, 'Save');
    expect(app.api.bodies['/api/people/p1/money'], containsPair('kind', 'got'));
    expect(find.text('Nothing is open'), findsOneWidget);
    await _press(t, 'Remove Ravi');
    await _press(t, 'Remove');
    expect(app.api.writes.last, 'DELETE /api/people/p1');
    expect(find.text('Ravi'), findsNothing);
    expect(find.text('Asha'), findsOneWidget);

    await _press(t, 'Add a person');
    await t.enterText(find.byType(TextField), 'Baba');
    await t.pumpAndSettle();
    await _press(t, 'Add and send the link');
    expect(app.api.bodies['/api/people']!['name'], 'Baba');
    expect(find.text('Baba'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    app.gps.dispose();
  });

  testWidgets('help after a crash: who is told, the phone knows it, a test',
      (t) async {
    Map? given;
    var tried = 0, texted = 0, maySms = false;
    // Notifications yes, calling no.
    const permissions =
        MethodChannel('flutter.baseflow.com/permissions/methods');
    final asked = <int>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(permissions,
        (c) async {
      final which = (c.arguments as List).cast<int>();
      asked.addAll(which);
      return {for (final x in which) x: x == 17 ? 1 : 0};
    });
    addTearDown(() => t.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(permissions, null));
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(CrashHelp.phone,
        (c) async {
      if (c.method == 'set') given = c.arguments as Map?;
      if (c.method == 'try') tried++;
      if (c.method == 'trySms') texted++;
      return c.method == 'state'
          ? {
              'on': given?['on'] == true,
              'sensor': true,
              'may_call': false,
              'can_sms': true,
              'may_sms': maySms,
              'sms_busy': false,
              'sms_ok': texted,
              'sms_failed': 0,
              'may_show': true
            }
          : true;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(CrashHelp.phone, null));
    http.Request? mailed;
    CrashHelpScreen.newClient = () => MockClient((r) async {
          mailed = r;
          return http.Response('{"ok":true,"sent":1,"failed":0}', 200);
        });
    addTearDown(() => CrashHelpScreen.newClient = http.Client.new);
    final app = await _profile(t);
    await _open(t, 'Help after a crash');
    expect(find.text('Try it'), findsNothing, reason: 'nobody is there yet');
    final fields = find.byType(TextField);
    await t.enterText(fields.at(0), 'Aai');
    await t.enterText(fields.at(1), '9876543210');
    await t.enterText(fields.at(2), 'aai@example.com');
    await _press(t, 'Save');
    expect((app.api.bodies['/api/help']!['people'] as List).single,
        {'name': 'Aai', 'phone': '9876543210', 'email': 'aai@example.com'});
    expect([given!['on'], given!['key'], given!['phone']],
        [true, 'K' * 22, '9876543210']);
    expect(asked, [17, 8, 13], reason: 'notifications, calls and SMS');
    expect(given!['phones'], ['9876543210']);
    expect((given!['words'] as Map)['smsCrash'],
        startsWith('Asha may have had an accident'));
    expect((given!['words'] as Map)['in'], 'Help is called in {} seconds');
    expect(find.text('My Bike may not call yet'), findsOneWidget);
    // Not allowed: the way through the settings of Android is said.
    expect(find.text('Send a test SMS'), findsNothing);
    await _open(t, 'My Bike may not send SMS yet', page: CrashHelpScreen);
    expect(find.textContaining('Allow restricted settings'), findsOneWidget);
    maySms = true;
    await _press(t, 'Cancel');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.text('My Bike may not send SMS yet'), findsNothing);
    await _open(t, 'Send a test SMS', page: CrashHelpScreen);
    expect(texted, 0, reason: 'it is asked first, it can cost money');
    await _press(t, 'Send');
    expect(texted, 1);
    await t.pump(const Duration(seconds: 10));
    await t.pumpAndSettle();
    await _open(t, 'Try it', page: CrashHelpScreen);
    expect(tried, 1);
    await _open(t, 'Send a test e-mail', page: CrashHelpScreen);
    expect([mailed!.url.path, mailed!.headers['X-Help']],
        ['/api/help/now', 'K' * 22]);
    expect(mailed!.body, contains('"kind":"test"'));
    await t.scrollUntilVisible(find.byType(CupertinoSwitch), -200,
        scrollable: find
            .descendant(
                of: find.byType(CrashHelpScreen),
                matching: find.byType(Scrollable))
            .first);
    await t.pumpAndSettle();
    await t.tap(find.byType(CupertinoSwitch));
    await t.pumpAndSettle();
    expect(given!['on'], isFalse);
    // The message at the bottom goes away by itself.
    await t.pump(const Duration(seconds: 10));
    await t.pumpAndSettle();
    await t.pumpWidget(const SizedBox());
    app.gps.dispose();
  });
}
