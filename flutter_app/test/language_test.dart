import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_bike/l10n/tongue.dart';
import 'package:my_bike/utils.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'support/app.dart';

List<String> lines(String code) =>
    File('assets/lang/$code.txt').readAsStringSync().trimRight().split('\n');

void main() {
  setUp(mockPlugins);
  tearDown(() => Tongue.choose('en'));

  final english = lines('en');
  final hole = RegExp(r'\{[^}]*\}');

  for (final l in Tongue.languages.skip(1)) {
    test('${l.english} has every text, with the same places to fill', () {
      final own = lines(l.code);
      expect(own.length, english.length);
      for (final (i, e) in english.indexed) {
        final want = hole.allMatches(e).map((m) => m[0]!).toList();
        final got = hole.allMatches(own[i]).map((m) => m[0]!).toList();
        final numbered = [for (var n = 1; n <= want.length; n++) '{$n}'];
        expect(own[i].trim(), isNotEmpty, reason: e);
        expect(got, anyOf(equals(want), unorderedEquals(numbered)), reason: e);
      }
    });
  }

  testWidgets('texts with names, numbers and several parts', (t) async {
    await t.runAsync(() => Tongue.choose('mr'));
    expect(Tongue.say('Trips'), 'ट्रिप');
    expect(Tongue.say('12.5 km left'), '12.5 किमी बाकी');
    expect(Tongue.say(' left'), ' बाकी');
    expect(Tongue.say('2 trips · Personal 3 · Work 4 km'),
        '2 ट्रिप · वैयक्तिक 3 · काम 4 किमी');
    expect(Tongue.say('Photo, City'), 'फोटो, शहर');
    expect(Tongue.say('Distance: 3 km'), 'अंतर: 3 किमी');
    // The other language wants the two the other way round.
    expect(Tongue.say('3 trips on 2 days'), '2 दिवसांत 3 ट्रिप');
    expect(Tongue.say('Sample Auto Garage'), 'Sample Auto Garage');
    expect(Tongue.say(own('Trips')), 'Trips');
    expect(Fmt.monthTitle('2026-12'), 'डिसेंबर 2026');
    // What the server reads never changes.
    expect(Fmt.ymd(DateTime(2026, 12, 3)), '2026-12-03');
    expect(Fmt.shiftMonth('2026-01', -1), '2025-12');
    await t.runAsync(() => Tongue.choose('en'));
    expect(Tongue.say(own('Trips')), 'Trips');
    expect(Fmt.monthTitle('2026-12'), 'December 2026');
  });

  testWidgets('the language is chosen in Profile and kept', (t) async {
    final app = TestApp();
    await app.signIn();
    await t.pumpWidget(app.widget);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('person')).hitTestable());
    await t.pumpAndSettle();
    await t.drag(
        find.byType(Scrollable).hitTestable().first, const Offset(0, -300));
    await t.pumpAndSettle();
    await t.tap(find.text('Language').hitTestable());
    await t.pumpAndSettle();
    await t.runAsync(() async {
      await t.tap(find.text('मराठी').hitTestable().last);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await t.pumpAndSettle();
    expect(Tongue.code.value, 'mr');
    // The page and the tabs behind it changed at once.
    expect(find.text('भाषा'), findsWidgets);
    expect(find.text('होम'), findsOneWidget);
    expect(find.text('Home'), findsNothing);
    expect(
        (await SharedPreferences.getInstance()).getString('mb_language'), 'mr');
    await t.pumpWidget(const SizedBox());
    app.gps.dispose();
  });

  for (final l in Tongue.languages.skip(1)) {
    testWidgets('${l.english} fits on a small phone with large text',
        (t) async {
      t.view.physicalSize = const Size(1080, 2100);
      t.view.devicePixelRatio = 3;
      t.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearAllTestValues);
      await t.runAsync(() => Tongue.choose(l.code));
      final app = TestApp();
      await app.signIn();
      await t.pumpWidget(app.widget);
      await t.pumpAndSettle();
      for (final tab in ['Trips', 'Transactions', 'Reports', 'Profile']) {
        await t.tap(tab == 'Profile'
            ? find.byKey(const ValueKey('person')).hitTestable()
            : find.text(tr(tab)).hitTestable().last);
        await t.pumpAndSettle();
        await t.drag(
            find.byType(Scrollable).hitTestable().first, const Offset(0, -500));
        await t.pumpAndSettle();
      }
      await t.tap(find.bySemanticsLabel(tr('Add')));
      await t.pumpAndSettle();
      expect(find.text(tr('Voice entry')), findsWidgets);
      await t.pumpWidget(const SizedBox());
      app.gps.dispose();
    });
  }
}
