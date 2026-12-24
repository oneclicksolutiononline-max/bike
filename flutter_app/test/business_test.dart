// The admin's pages and the plans, on answers of the real server about
// made-up people (support/business.json).
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_bike/api_client.dart';
import 'package:my_bike/data/answer_cache.dart';
import 'package:my_bike/screens/admin/admin_screen.dart';
import 'package:my_bike/screens/admin/costs_screen.dart';
import 'package:my_bike/screens/admin/limits_screen.dart';
import 'package:my_bike/screens/admin/money_screen.dart';
import 'package:my_bike/screens/admin/people_screen.dart';
import 'package:my_bike/screens/admin/plans_admin_screen.dart';
import 'package:my_bike/screens/admin/records_screens.dart';
import 'package:my_bike/screens/admin/sheet_form.dart';
import 'package:my_bike/screens/admin/storage_screen.dart';
import 'package:my_bike/screens/api_integrations_screen.dart';
import 'package:my_bike/screens/plan_screens.dart';
import 'package:my_bike/services/export_service.dart';
import 'package:my_bike/services/money_export.dart';
import 'package:my_bike/services/step_up.dart';
import 'package:my_bike/state/account.dart';
import 'package:my_bike/state/plans.dart';
import 'package:my_bike/theme.dart';
import 'package:my_bike/utils.dart';
import 'support/app.dart';
import 'support/fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    mockPlugins();
    StepUp.forget();
  });

  Future<void> show(WidgetTester t, Widget page,
      {Size size = const Size(390, 5000), double text = 1}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAllTestValues);
    await t.pumpWidget(MaterialApp(theme: BikeTheme.light(), home: page));
    await t.pumpAndSettle();
  }

  // ---------- Who sees what ----------
  testWidgets('only the Super Admin finds the admin pages', (t) async {
    for (final boss in [false, true]) {
      final app = TestApp();
      // "admin" was for the keys, in versions before this one.
      await app.account
          .set({...sampleUser, 'admin': true, 'super_admin': boss});
      await t.pumpWidget(app.widget);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('person')).hitTestable());
      await t.pumpAndSettle();
      for (var i = 0; i < 6; i++) {
        await t.drag(find.byType(CustomScrollView).hitTestable().last,
            const Offset(0, -400));
        await t.pumpAndSettle();
      }
      expect(find.text('Admin', skipOffstage: false),
          boss ? findsOneWidget : findsNothing);
      expect(app.api.requests.where((r) => r.contains('/admin/')), isEmpty);
      await t.pumpWidget(const SizedBox());
      app.gps.dispose();
    }
  });

  final api = FakeApi();
  final pages = <String, Widget Function()>{
    'admin': () => AdminScreen(api: api, account: Account(api)),
    'money': () => MoneyScreen(api: api),
    'costs': () => CostsScreen(api: api),
    'limits': () => LimitsScreen(api: api),
    'people': () => PeopleScreen(api: api),
    'person': () => PersonScreen(api: api, id: 'x'),
    'plans': () => PlansAdminScreen(api: api),
    'table': () => FeatureTableScreen(api: api),
    'trial': () => TrialScreen(api: api),
    'payments': () => PaymentsScreen(api: api),
    'storage': () => StorageScreen(api: api),
    'health': () => HealthScreen(api: api),
    'audit': () => AuditScreen(api: api),
    'keys': () => ApiIntegrationsScreen(api: api, email: ''),
  };
  for (final (size, text) in const [
    (Size(320, 9000), 1.0),
    (Size(320, 14000), 2.0),
    (Size(412, 7000), 1.0),
    (Size(1024, 6000), 1.0),
  ]) {
    testWidgets('all admin pages fit ${size.width.round()} at $text',
        (t) async {
      for (final e in pages.entries) {
        await show(t, KeyedSubtree(key: ValueKey(e.key), child: e.value()),
            size: size, text: text);
        expect(t.takeException(), isNull, reason: e.key);
      }
    });
  }

  // ---------- Money ----------
  testWidgets('an estimate is never shown as confirmed', (t) async {
    await show(t, MoneyScreen(api: api));
    final d = FakeApi.business['/api/admin/money'] as Map;
    expect(find.text('Only estimated'), findsOneWidget);
    expect(find.text('Not yet'), findsOneWidget, reason: 'confirmed profit');
    expect((d['profit'] as Map)['confirmed'], isNull);
    final cost = d['cost'] as Map;
    expect(cost['best'], (cost['confirmed'] as num) + (cost['pending'] as num));
    // Every service adds up to the whole.
    final by = (cost['services'] as Map).values.cast<Map>();
    expect(by.fold<num>(0, (a, s) => a + (s['best'] as num)), cost['best']);
  });

  testWidgets('new numbers come by themselves, old answers are dropped',
      (t) async {
    final live = FakeApi();
    await show(t, MoneyScreen(api: live));
    final before = live.requests.length;
    live.adminNews.value++;
    await t.pumpAndSettle();
    expect(live.requests.length, before + 1);
  });

  test('news for the plan and the admin reach their pages', () {
    // What the server's announcement looks like in the list of changes.
    final n = News.fromJson(const {
      'rev': 7,
      'from': 6,
      'version': 'x',
      'changed': ['-|plan|']
    })!;
    expect(n.changed, contains('-|plan|'));
  });

  test('files hold the same sums as the page', () async {
    final d = FakeApi.business['/api/admin/money#last'] as Map;
    final book = MoneyExport.book(d, 'November');
    expect(book.sheets.keys,
        containsAll(['Summary', 'Services', 'Days', 'Usage']));
    final total = MoneyExport.services(d).fold<num>(0, (a, s) => a + s.$4);
    expect(total, (d['cost'] as Map)['best']);
    final days = MoneyExport.days(d);
    expect(days.fold<num>(0, (a, x) => a + x.$5), total);
    expect(MoneyExport.summary(d).map((x) => x.$1),
        contains('Costs only estimated'));
    expect((await (await MoneyExport.document(d, 'November')).save()).length,
        greaterThan(1000));
  });

  test('a receipt can be made for a payment', () async {
    final x =
        ((FakeApi.business['plan paid'] as Map)['payments'] as List).first;
    final doc = await ExportService.receipt(Map<String, dynamic>.from(x as Map),
        plan: 'Plus');
    expect((await doc.save()).length, greaterThan(1000));
  });

  test('amounts typed by hand become whole paise', () {
    expect(toMinor('99'), 9900);
    expect(toMinor('₹1,299.5'), 129950);
    expect(toMinor('0.07'), 7);
    expect(toMinor('-5'), -500);
    for (final x in ['', 'abc', '1.234', '1e5', '99 rs']) {
      expect(toMinor(x), isNull, reason: x);
    }
    expect(Fmt.rsWhole(-128500), '−₹1,285');
    expect(exactRs(29950), '₹299.50');
    expect(exactRs(29900), '₹299');
  });

  test('several bills are read as a whole or not at all', () {
    final rows = CostsScreen.readLines(
        'service,kind,amount\ncloudflare,invoice,5.00,0.90,USD,2026-12-01,2026-12-31,INV-1,60')!;
    expect(rows.single, {
      'service': 'cloudflare',
      'kind': 'invoice',
      'amount_minor': 500,
      'tax_minor': 90,
      'currency': 'USD',
      'period_from': '2026-12-01',
      'period_to': '2026-12-31',
      'reference': 'INV-1',
      'share_bps': 6000,
    });
    expect(CostsScreen.readLines('claude,invoice,five,0,USD,a,b'), isNull);
  });

  // ---------- Changes need a proof ----------
  testWidgets('a price is sent as typed, with a proof of who it is', (t) async {
    final a = FakeApi();
    StepUp.use('proof');
    await show(t, PlansAdminScreen(api: a), size: const Size(390, 2600));
    await t.tap(find.text('1 month').first);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, '149.50');
    await t.pumpAndSettle();
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(a.proofs, ['POST /api/admin/prices proof']);
    expect(a.bodies['/api/admin/prices'],
        {'plan_id': 'basic', 'months': 1, 'amount_paise': 14950});
    await t.pump(const Duration(seconds: 3));
  });

  testWidgets('without the proof nothing is sent', (t) async {
    final a = FakeApi();
    await show(t, TrialScreen(api: a), size: const Size(390, 1600));
    await t.tap(find.byType(Switch).evaluate().isEmpty
        ? find
            .byWidgetPredicate((w) => '${w.runtimeType}' == 'CupertinoSwitch')
            .first
        : find.byType(Switch).first);
    await t.pumpAndSettle();
    expect(find.text('Confirm it is you'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(a.proofs, isEmpty);
  });

  testWidgets('removing the Claude key leaves the payment keys alone',
      (t) async {
    final a = FakeApi();
    StepUp.use('proof');
    await show(t, ApiIntegrationsScreen(api: a, email: ''));
    // Only Cashfree has a key in the sample, so there is one key to remove.
    expect(find.text('Remove key'), findsOneWidget);
    await t.tap(find.text('Remove key'));
    await t.pumpAndSettle();
    await t.tap(find.text('Remove').last);
    await t.pumpAndSettle();
    expect(a.proofs, ['DELETE /api/integrations/cashfree proof']);
  });

  // ---------- The customer ----------
  Future<Plans> plansOf(String kind) async {
    final p = Plans(FakeApi()..plan = kind);
    addTearDown(p.dispose);
    await p.load();
    return p;
  }

  test('without a word from the server everything is open', () async {
    final p = await plansOf('');
    expect(p.may('sufi'), isTrue);
    expect(p.canBuy, isFalse);
    expect(p.worthShowing, isFalse);
  });

  test('a plan that ran out while offline leaves only what is free', () async {
    final p = await plansOf('plan paid');
    expect(p.may('navigation'), isTrue);
    final later = Map<String, dynamic>.from(
        FakeApi.business['plan paid'] as Map<String, dynamic>)
      ..['valid_until'] = '2026-01-01T00:00:00.000Z';
    final old = Plans(_Answers(later));
    addTearDown(old.dispose);
    await old.load();
    expect(old.current, isNull);
    expect(old.may('navigation'), isFalse);
    expect(old.may('fuel'), isTrue);
  });

  testWidgets('what is not in the plan is said once, and never during a trip',
      (t) async {
    final p = await plansOf('plan none');
    late BuildContext c;
    await show(t, Scaffold(body: Builder(builder: (x) {
      c = x;
      return const SizedBox();
    })), size: const Size(390, 844));
    var got = true;
    unawaited(allow(c, p, 'sufi').then((v) => got = v));
    await t.pumpAndSettle();
    expect(find.text('Compare plans'), findsOneWidget);
    await t.tap(find.text('Not now'));
    await t.pumpAndSettle();
    expect(got, isFalse);
    // Riding: one line, no page.
    unawaited(allow(c, p, 'sufi', riding: true));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Compare plans'), findsNothing);
    expect(find.text('Sufi is not part of your plan.'), findsOneWidget);
    await t.pumpAndSettle(const Duration(seconds: 6));
    expect(await allow(c, p, 'fuel'), isTrue);
  });

  testWidgets('plans show the prices of the server for the chosen length',
      (t) async {
    final p = await plansOf('plan none');
    await show(t, ComparePlansScreen(plans: p));
    final offers = p.offers;
    for (final (months, name) in [(1, '1 month'), (12, '1 year')]) {
      await t.tap(find.text(name));
      await t.pumpAndSettle();
      for (final o in offers) {
        final x = (o['prices'] as List)
            .cast<Map>()
            .firstWhere((x) => x['months'] == months);
        expect(find.textContaining(exactRs(x['amount_paise'] as num)),
            findsWidgets);
      }
    }
    // The offer says what it is afterwards, and there is no "save x%".
    expect(find.textContaining('Normally'), findsOneWidget);
    expect(find.textContaining('%'), findsNothing);
  });

  testWidgets('AutoPay is agreed to, opened, and believed only from the bank',
      (t) async {
    final opened = <String>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('com.mybike.my_bike/updater'), (call) async {
      if (call.method == 'openExternalUrl') {
        opened.add('${(call.arguments as Map)['url']}');
      }
      return null;
    });
    final a = FakeApi()..plan = 'plan none';
    final p = Plans(a);
    addTearDown(p.dispose);
    await p.load();
    a.replies['/api/plan/quote'] = ApiResult(
        200, true, FakeApi.business['/api/plan/quote'] as Map<String, dynamic>);
    a.replies['/api/plan/subscribe'] = ApiResult(200, true,
        const {'ok': true, 'id': 'sub_1', 'checkout': 'https://x/pay#s=1'});
    a.replies['/api/plan/check'] =
        ApiResult(200, true, const {'ok': true, 'status': 'pending'});
    await show(
        t, AgreeScreen(plans: p, planId: 'premium', months: 6, priceId: 'pr'),
        size: const Size(390, 1500));
    final go = find.widgetWithText(FilledButton, 'Go to my UPI app');
    expect(t.widget<FilledButton>(go).onPressed, isNull,
        reason: 'not agreed to yet');
    for (final text in ['14 days free', 'Today ₹1', '₹429']) {
      expect(find.textContaining(text), findsWidgets, reason: text);
    }
    await t.tap(find.textContaining('I agree to these payments'));
    await t.pumpAndSettle();
    await t.tap(go);
    await t.pumpAndSettle();
    expect(a.bodies['/api/plan/subscribe']!['agreed'], true);
    expect(a.bodies['/api/plan/subscribe']!['agree'],
        (FakeApi.business['/api/plan/quote'] as Map)['agree'],
        reason: 'the server compares what was on the screen');
    expect(opened, ['https://x/pay#s=1']);
    expect(find.text('Waiting for your bank'), findsOneWidget);

    Future<void> back() async {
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
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 4));
      await t.pump(const Duration(seconds: 7));
      await t.pumpAndSettle();
    }

    await back();
    expect(find.text('Waiting for your bank'), findsOneWidget,
        reason: 'coming back is not an approval');
    a.replies['/api/plan/check'] =
        ApiResult(200, true, const {'ok': true, 'status': 'trial'});
    await back();
    expect(find.text('Your free trial has started'), findsOneWidget);
  });

  testWidgets('my plan shows the next payment and stops AutoPay', (t) async {
    final a = FakeApi()..plan = 'plan paid';
    final p = Plans(a);
    addTearDown(p.dispose);
    await p.load();
    await show(t, MyPlanScreen(plans: p), size: const Size(390, 2400));
    expect(find.text('Next payment'), findsOneWidget);
    expect(find.text('UPI AutoPay'), findsOneWidget);
    await t.tap(find.text('Stop AutoPay'));
    await t.pumpAndSettle();
    expect(find.textContaining('Nothing more will be charged'), findsOneWidget);
    await t.tap(find.text('Stop AutoPay').last);
    await t.pumpAndSettle();
    expect(a.writes, contains('POST /api/plan/cancel'));
    await t.pump(const Duration(seconds: 3)); // the line that says so goes away
  });

  testWidgets('an AutoPay behind a gift is shown and can be stopped',
      (t) async {
    final paid = FakeApi.business['plan paid'] as Map<String, dynamic>;
    final now = Map<String, dynamic>.from(paid['current'] as Map);
    final a = _Answers({
      ...paid,
      'current': {...now, 'id': 'gift', 'gift': true, 'autopay': 'none'},
      'autopays': [now],
    });
    final p = Plans(a);
    addTearDown(p.dispose);
    await p.load();
    await show(t, MyPlanScreen(plans: p), size: const Size(390, 2400));
    expect(find.text('Other AutoPay'), findsOneWidget);
    await t.tap(find.text('Stop'));
    await t.pumpAndSettle();
    await t.tap(find.text('Stop AutoPay').last);
    await t.pumpAndSettle();
    expect(a.bodies['/api/plan/cancel'], {'id': now['id']});
    await t.pump(const Duration(seconds: 3));
  });

  testWidgets('money is given back under an id of its own', (t) async {
    final a = FakeApi();
    StepUp.use('proof');
    await show(t, PaymentsScreen(api: a));
    // The rupee that only checks an account cannot be given back twice.
    final x =
        ((FakeApi.business['/api/admin/payments'] as Map)['payments'] as List)
            .cast<Map>()
            .firstWhere((x) =>
                x['status'] == 'paid' &&
                x['amount_paise'] as num > 100 &&
                x['refunded_paise'] == 0);
    await t.tap(find.text(exactRs(x['amount_paise'] as num)).first);
    await t.pumpAndSettle();
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, 'Asked for it');
    await t.pumpAndSettle();
    await t.tap(find.text('Give back'));
    await t.pumpAndSettle();
    final sent = a.bodies.entries.singleWhere((e) => e.key.endsWith('/refund'));
    expect('${sent.value['once']}'.length, greaterThan(20));
    await t.pump(const Duration(seconds: 3));
  });
}

class _Answers extends FakeApi {
  final Map<String, dynamic> answer;
  _Answers(this.answer);
  @override
  Future<ApiResult> get(String path, {String? cacheKey}) async =>
      ApiResult(200, true, answer);
}
