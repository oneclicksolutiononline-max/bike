import 'dart:async';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import '../api_client.dart';
import '../l10n/tongue.dart';
import '../layout.dart';
import '../services/export_service.dart';
import '../services/updater_service.dart';
import '../state/plans.dart';
import '../theme.dart';
import '../utils.dart';
import 'number_check.dart';
import '../widgets/cockpit.dart';
import '../widgets/ios_ui.dart';
import '../widgets/words.dart';
import 'modals.dart' show showBikeSheet;

String termName(int months) => switch (months) {
      1 => '1 month',
      12 => '1 year',
      _ => '$months months',
    };
String everyTerm(int months) => switch (months) {
      1 => 'every month',
      12 => 'every year',
      _ => 'every $months months',
    };
String _day(Object? iso) {
  final d = DateTime.tryParse('$iso')?.toLocal();
  return d == null ? '' : Fmt.date(Fmt.ymd(d));
}

/// Whole rupees without paise, others with them: the exact amount, always.
String exactRs(num? paise) =>
    (paise ?? 0) % 100 == 0 ? Fmt.rsWhole(paise) : Fmt.rs(paise);

/// Whether [feature] can be used. If not, says so once, where the person asked
/// for it. During a trip it is one line at the bottom and never a page.
Future<bool> allow(BuildContext context, Plans plans, String feature,
    {bool riding = false}) async {
  final f = plans[feature];
  final gone = plans.left(feature) == 0;
  if (plans.may(feature) && !gone) return true;
  final name = '${f?['name'] ?? 'This'}';
  final text = gone
      ? 'Your plan has ${f!['limit']} ${f['unit']}.'
      : '$name is not part of your plan.';
  if (riding || !plans.canBuy) {
    showSnack(context, text);
    return false;
  }
  await showBikeSheet(
    context,
    name,
    Builder(
      builder: (ctx) =>
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(text,
            style: TextStyle(
                fontSize: Type.body, height: 1.4, color: ctx.palette.muted)),
        const SizedBox(height: 16),
        Text(
            'Everything you have recorded stays yours, with or without a plan.',
            style: TextStyle(
                fontSize: Type.body, height: 1.4, color: ctx.palette.muted)),
        const SizedBox(height: 20),
        FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              pushPage(
                  context, 'Compare plans', ComparePlansScreen(plans: plans));
            },
            child: const Text('Compare plans')),
        const SizedBox(height: 8),
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: const Text('Not now')),
      ]),
    ),
  );
  return false;
}

/// How AutoPay stands, in words.
String autopayText(Object? v) => switch ('$v') {
      'active' => 'On',
      'waiting' => 'Waiting for your bank',
      'paused' => 'Paused in your UPI app',
      'on_hold' => 'On hold',
      'cancelled' => 'Stopped',
      _ => 'Off',
    };

/// The plan, its next payment, what is left this month, and every payment.
class MyPlanScreen extends StatefulWidget {
  final Plans plans;
  const MyPlanScreen({super.key, required this.plans});

  @override
  State<MyPlanScreen> createState() => _MyPlanScreenState();
}

class _MyPlanScreenState extends State<MyPlanScreen> {
  Plans get plans => widget.plans;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(plans.load());
  }

  Future<void> _stop(Map sub) async {
    final trial = sub['status'] == 'trial';
    final ends = trial ? sub['trial_ends_at'] : sub['period_end'];
    final until = _day(ends);
    if (!await confirmDialog(context,
        title: 'Stop AutoPay?',
        message: ends == null
            ? 'Nothing more will be charged.'
            : trial
                ? 'Nothing will be charged. Your trial goes on until $until.'
                : 'Nothing more will be charged. Your plan goes on until $until.',
        action: 'Stop AutoPay',
        destructive: true)) {
      return;
    }
    setState(() => _busy = true);
    final r = await plans.api
        .send('POST', '/api/plan/cancel', body: {'id': sub['id']});
    await plans.load();
    if (!mounted) return;
    setState(() => _busy = false);
    // The bank can take a moment; it is called stopped when it is.
    final done = !['active', 'paused', 'on_hold'].contains(r.data['autopay']);
    showSnack(
        context,
        !r.ok
            ? r.error
            : done
                ? 'AutoPay is stopped.'
                : 'Asked to stop. Look again in a few minutes.',
        error: !r.ok);
  }

  Widget _currentCard(BuildContext context, Map sub) {
    final p = context.palette;
    final trial = sub['status'] == 'trial';
    final ends = DateTime.tryParse(
        '${trial ? sub['trial_ends_at'] : sub['period_end']}');
    final days = ends == null
        ? 0
        : (ends.difference(DateTime.now()).inHours / 24).ceil().clamp(0, 9999);
    final state = switch ('${sub['status']}') {
      'trial' => 'Free trial, $days days left',
      'past_due' => 'The last payment did not go through',
      'cancelled' => 'Ends on ${_day(sub['period_end'])}',
      _ => 'Until ${_day(sub['period_end'])}',
    };
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(own('${sub['name']}'),
            style: const TextStyle(
                fontSize: Type.display,
                letterSpacing: -.8,
                fontWeight: FontWeight.w700)),
        const SizedBox(height: 2),
        Text(state,
            style: TextStyle(
                fontSize: Type.label,
                color: sub['status'] == 'past_due' ? p.danger : p.muted)),
        if (sub['test'] == true) ...[
          const SizedBox(height: 6),
          Text('Test payment, no money is taken',
              style: TextStyle(fontSize: Type.small, color: p.warning)),
        ],
        if (sub['next_charge_at'] != null) ...[
          const SizedBox(height: 16),
          FigureRow([
            (
              value: exactRs(sub['amount_paise'] as num?),
              label: 'Next payment',
              color: null
            ),
            (
              value: Fmt.dayMonth(
                  DateTime.parse('${sub['next_charge_at']}').toLocal()),
              label: everyTerm((sub['months'] as num?)?.toInt() ?? 1),
              color: null
            ),
          ]),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: plans,
        builder: (context, _) {
          final now = plans.current, next = plans.next;
          final others = [
            for (final x in plans.autopays)
              if (now == null || now['gift'] == true || x['id'] != now['id']) x
          ];
          final limits = [
            for (final f in plans.features)
              if (plans.enforced && f['limit'] != null && f['on'] == true) f
          ];
          return AppPage(
            title: 'My plan',
            onRefresh: plans.load,
            lead: now == null ? null : 1,
            children: !plans.loaded
                ? [
                    plans.failed == null
                        ? const LoadingBlock()
                        : LoadFailed(
                            status: plans.failed!.status,
                            error: plans.failed!.error)
                  ]
                : [
                    if (now != null)
                      _currentCard(context, now)
                    else
                      EmptyState(
                        icon: CupertinoIcons.star,
                        title: 'No plan yet',
                        message: plans.enforced
                            ? 'What you have recorded stays yours. A plan opens the rest.'
                            : 'Everything in My Bike is open for you right now.',
                      ),
                    if (next != null)
                      Section(
                        header: 'On its way',
                        footer: next['status'] == 'pending'
                            ? 'Approve it in your UPI app. Nothing is active until your bank confirms it.'
                            : null,
                        children: [
                          RowTile(
                              title: own('${next['name']}'),
                              subtitle: next['status'] == 'pending'
                                  ? 'Waiting for your bank'
                                  : 'Starts on ${_day(next['starts_after'] ?? next['next_charge_at'])}',
                              value: exactRs(next['amount_paise'] as num?)),
                          RowTile(
                              title: 'Check now',
                              onTap: () => _check('${next['id']}')),
                        ],
                      ),
                    if (now != null && now['gift'] != true)
                      Section(
                          header: 'AutoPay',
                          footer:
                              'You can also pause or stop it in your UPI app. My Bike never asks for your UPI PIN.',
                          children: [
                            RowTile(
                                title: 'UPI AutoPay',
                                value: autopayText(now['autopay'])),
                            if (['active', 'paused', 'on_hold']
                                .contains(now['autopay']))
                              RowTile(
                                  title: 'Stop AutoPay',
                                  destructive: true,
                                  trailing: _busy
                                      ? const CupertinoActivityIndicator()
                                      : null,
                                  onTap: _busy ? null : () => _stop(now)),
                          ]),
                    // Whatever can still take money can be stopped here.
                    if (others.isNotEmpty)
                      Section(header: 'Other AutoPay', children: [
                        for (final x in others)
                          RowTile(
                              title: own('${x['name']}'),
                              subtitle:
                                  '${tr(autopayText(x['autopay']))}, ${exactRs(x['amount_paise'] as num?)}',
                              value: 'Stop',
                              chevron: true,
                              onTap: _busy ? null : () => _stop(x)),
                      ]),
                    if (limits.isNotEmpty)
                      Section(header: 'Left for you', children: [
                        for (final f in limits)
                          RowTile(
                              title: '${f['name']}',
                              subtitle:
                                  '${f['used'] ?? 0} of ${f['limit']} ${f['unit']}',
                              below: LifeBar(
                                  fraction: (f['limit'] as num) == 0
                                      ? 1
                                      : (((f['used'] as num?) ?? 0) /
                                              (f['limit'] as num))
                                          .toDouble(),
                                  color: plans.left('${f['id']}') == 0
                                      ? context.palette.danger
                                      : BikeColors.primary)),
                      ]),
                    if (plans.canBuy) ...[
                      FilledButton(
                          onPressed: () => pushPage(context, 'Compare plans',
                              ComparePlansScreen(plans: plans)),
                          child: Text(now == null
                              ? plans.trial != null
                                  ? 'Start a free trial'
                                  : 'Compare plans'
                              : now['autopay'] == 'cancelled'
                                  ? 'Renew or change plan'
                                  : 'Change plan')),
                      const SizedBox(height: 14),
                    ],
                    if (plans.payments.isNotEmpty)
                      Section(header: 'Payments', children: [
                        for (final x in plans.payments)
                          _payment(context, x, now ?? next),
                      ]),
                  ],
          );
        },
      );

  Widget _payment(BuildContext context, Map x, Map? sub) {
    final p = context.palette;
    final paid = x['status'] == 'paid', small = x['receipt_no'] == null;
    final back = (x['refunded_paise'] as num?) ?? 0;
    return RowTile(
      title: _day(x['paid_at'] ?? x['due_at'] ?? x['created_at']),
      subtitle: [
        if (!paid) x['status'] == 'failed' ? 'Did not go through' : 'Waiting',
        if (paid && small) 'Check of the UPI account, given back',
        if (back > 0) '${exactRs(back)} given back',
        if (x['mode'] == 'sandbox') 'Test',
      ].map(tr).join(', '),
      subtitleColor: x['status'] == 'failed' ? p.danger : null,
      value: exactRs(x['amount_paise'] as num?),
      chevron: paid && !small,
      onTap: paid && !small
          ? () => ExportService.shareReceipt(Map<String, dynamic>.from(x),
              plan: '${sub?['name'] ?? 'My Bike'}')
          : null,
    );
  }

  Future<void> _check(String id) async {
    final r = await plans.api.send('POST', '/api/plan/check', body: {'id': id});
    await plans.load();
    if (!mounted) return;
    showSnack(
        context,
        !r.ok
            ? r.error
            : r.data['status'] == 'pending'
                ? 'Your bank has not confirmed it yet.'
                : r.data['status'] == 'failed'
                    ? 'AutoPay was not set up.'
                    : 'Your plan is ready.',
        error: !r.ok || r.data['status'] == 'failed');
  }
}

/// The plans side by side, for one length at a time.
class ComparePlansScreen extends StatefulWidget {
  final Plans plans;
  const ComparePlansScreen({super.key, required this.plans});

  @override
  State<ComparePlansScreen> createState() => _ComparePlansScreenState();
}

class _ComparePlansScreenState extends State<ComparePlansScreen> {
  Plans get plans => widget.plans;
  late int _months = _terms.contains(1) ? 1 : _terms.firstOrNull ?? 1;

  List<int> get _terms => {
        for (final o in plans.offers)
          for (final x in (o['prices'] as List).cast<Map>())
            (x['months'] as num).toInt()
      }.toList()
        ..sort();

  Map? _price(Map plan) => (plan['prices'] as List)
      .cast<Map>()
      .where((x) => x['months'] == _months)
      .firstOrNull;

  Widget _card(BuildContext context, Map plan) {
    final p = context.palette;
    final price = _price(plan);
    final mine = plans.current?['plan_id'] == plan['id'];
    final trial = plans.trial != null &&
        (plans.trial!['plans'] as List).contains(plan['id']);
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Text(own('${plan['name']}'),
                style: const TextStyle(
                    fontSize: Type.large, fontWeight: FontWeight.w700)),
          ),
          if (mine)
            Text('Your plan',
                style: TextStyle(
                    fontSize: Type.small,
                    fontWeight: FontWeight.w600,
                    color: p.success)),
        ]),
        if ('${plan['description']}'.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(own('${plan['description']}'),
              style: TextStyle(
                  fontSize: Type.label, height: 1.35, color: p.muted)),
        ],
        const SizedBox(height: 12),
        if (price == null)
          Text('Not offered for this length.',
              style: TextStyle(fontSize: Type.label, color: p.muted))
        else ...[
          Text.rich(TextSpan(children: [
            TextSpan(
                text: exactRs(price['amount_paise'] as num),
                style: TextStyle(
                    fontSize: Type.display,
                    letterSpacing: -.8,
                    fontWeight: FontWeight.w700,
                    color: p.text)),
            TextSpan(
                text: ' ${everyTerm(_months)}',
                style: TextStyle(fontSize: Type.label, color: p.muted)),
          ])),
          if (price['normal_paise'] != null)
            Text(
                'Offer until ${Fmt.date('${price['offer_until']}')}. Normally ${exactRs(price['normal_paise'] as num)}. You keep the price you start with.',
                style: TextStyle(
                    fontSize: Type.small, height: 1.35, color: p.muted)),
        ],
        const SizedBox(height: 12),
        for (final b in (plan['benefits'] as List))
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(CupertinoIcons.checkmark_alt, size: 17, color: p.success),
              const SizedBox(width: 8),
              Expanded(
                  child: Text(own('$b'),
                      style: const TextStyle(fontSize: Type.label))),
            ]),
          ),
        if (price != null) ...[
          const SizedBox(height: 8),
          FilledButton(
              onPressed: () => pushPage(
                  context,
                  'AutoPay',
                  AgreeScreen(
                      plans: plans,
                      planId: '${plan['id']}',
                      months: _months,
                      priceId: '${price['id']}')),
              child: Text(trial
                  ? 'Try ${plans.trial!['days']} days free'
                  : mine
                      ? 'Renew'
                      : 'Choose')),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: plans,
      builder: (context, _) {
        final p = context.palette;
        final offers = plans.offers;
        final room = Room.of(context);
        // Only rows that tell the plans apart.
        final rows = [
          for (final f in plans.features)
            if ({for (final o in offers) '${(o['features'] as Map?)?[f['id']]}'}
                    .length >
                1)
              f
        ];
        return AppPage(title: 'Compare plans', children: [
          if (plans.testing) ...[
            Callout(
                color: p.warning,
                icon: CupertinoIcons.info,
                child: const Text(
                    'Test mode: only you see this page, and no money is taken.')),
            const SizedBox(height: 12),
          ],
          if (_terms.length > 1) ...[
            AppSegmented<int>(
                options: {for (final t in _terms) t: termName(t)},
                value: _months,
                onChanged: (v) => setState(() => _months = v)),
            const SizedBox(height: 12),
          ],
          if (room.two)
            IntrinsicHeight(
              child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, o) in offers.indexed) ...[
                      if (i > 0) const SizedBox(width: 12),
                      Expanded(child: _card(context, o)),
                    ],
                  ]),
            )
          else
            for (final o in offers) _card(context, o),
          if (rows.isNotEmpty && offers.length > 1)
            Section(header: 'What is different', children: [
              for (final f in rows)
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('${f['name']}',
                            style: const TextStyle(
                                fontSize: Type.label,
                                fontWeight: FontWeight.w600)),
                        const SizedBox(height: 4),
                        Row(children: [
                          for (final o in offers)
                            Expanded(
                                child: Text(
                                    '${own('${o['name']}')}: ${_cell((o['features'] as Map?)?[f['id']] as Map?, f)}',
                                    style: TextStyle(
                                        fontSize: Type.small, color: p.muted))),
                        ]),
                      ]),
                ),
            ]),
          Text(
              'Payments are made by UPI AutoPay through Cashfree. You are told before each one and can stop at any time.',
              textAlign: TextAlign.center,
              style:
                  TextStyle(fontSize: Type.small, height: 1.4, color: p.muted)),
        ]);
      });

  static String _cell(Map? v, Map f) => tr(v == null || v['on'] != true
      ? 'No'
      : v['limit'] == null
          ? 'Yes'
          : v['limit'] == 1 && f['unit'] == 'bikes'
              ? '1 bike'
              : '${v['limit']} ${f['unit']}');
}

/// Everything that is agreed to, in full, before the UPI app opens.
class AgreeScreen extends StatefulWidget {
  final Plans plans;
  final String planId, priceId;
  final int months;
  const AgreeScreen(
      {super.key,
      required this.plans,
      required this.planId,
      required this.months,
      required this.priceId});

  @override
  State<AgreeScreen> createState() => _AgreeScreenState();
}

class _AgreeScreenState extends State<AgreeScreen> with WidgetsBindingObserver {
  BikeApi get api => widget.plans.api;
  Map<String, dynamic>? _q;
  ApiResult? _failed;
  bool _agreed = false, _busy = false;

  /// The subscription that the UPI app was opened for.
  String? _open;
  String _state = 'pending';
  bool _noTrial = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_ask());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back from the UPI app: the bank is asked, not the phone.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _open != null) unawaited(_look());
  }

  Future<void> _ask() async {
    final r = await api.send('POST', '/api/plan/quote', body: {
      'plan_id': widget.planId,
      'months': widget.months,
      'price_id': widget.priceId,
      if (_noTrial) 'no_trial': true
    });
    if (!mounted) return;
    setState(() {
      _failed = r.ok ? null : r;
      _q = r.ok ? r.data : null;
    });
  }

  Future<void> _start() async {
    setState(() => _busy = true);
    final r = await api.send('POST', '/api/plan/subscribe', body: {
      'plan_id': widget.planId,
      'months': widget.months,
      'price_id': _q!['price_id'],
      if (_noTrial) 'no_trial': true,
      // The server compares it with what it would take now.
      'agree': _q!['agree'],
      'agreed': true
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (!r.ok) {
      showSnack(context, r.error, error: true);
      if (r.data['price_changed'] == true) {
        setState(() => _agreed = false);
        await widget.plans.load();
        if (mounted) Navigator.pop(context);
      }
      return;
    }
    setState(() {
      _open = '${r.data['id']}';
      _state = 'pending';
    });
    await UpdaterService.openExternalUrl('${r.data['checkout']}');
  }

  Future<void> _look() async {
    if (_busy) return;
    setState(() => _busy = true);
    // A bank needs a moment; asked a few times and then on request only.
    for (final wait in [0, 3, 6]) {
      await Future<void>.delayed(Duration(seconds: wait));
      if (!mounted) return;
      final r = await api.send('POST', '/api/plan/check', body: {'id': _open});
      if (!mounted) return;
      if (r.ok) setState(() => _state = '${r.data['status']}');
      if (_state != 'pending') break;
    }
    setState(() => _busy = false);
    await widget.plans.load();
  }

  Widget _step(BuildContext context, IconData icon, String title, String text) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 21, color: p.accent),
        const SizedBox(width: 12),
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title,
                style: const TextStyle(
                    fontSize: Type.body, fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(text,
                style: TextStyle(
                    fontSize: Type.label, height: 1.35, color: p.muted)),
          ]),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final q = _q;
    if (_open != null) {
      final done = ['trial', 'active', 'scheduled'].contains(_state);
      final failed = _state == 'failed';
      return AppPage(title: 'AutoPay', children: [
        EmptyState(
          icon: done
              ? CupertinoIcons.checkmark_seal
              : failed
                  ? CupertinoIcons.xmark_circle
                  : CupertinoIcons.clock,
          title: switch (_state) {
            'trial' => 'Your free trial has started',
            'active' => 'Your plan is ready',
            'scheduled' => 'AutoPay is set up',
            'failed' => 'AutoPay was not set up',
            _ => 'Waiting for your bank',
          },
          message: done
              ? 'You can see and stop it in Profile, My plan.'
              : failed
                  ? 'Nothing was charged. You can try again.'
                  : 'Approve it in your UPI app and come back. Nothing is active until your bank confirms it.',
        ),
        if (_busy)
          const Center(child: CupertinoActivityIndicator())
        else
          FilledButton(
              onPressed: done
                  ? () => Navigator.of(context)
                    ..pop()
                    ..maybePop()
                  : failed
                      ? () => setState(() => _open = null)
                      : _look,
              child: Text(done
                  ? 'Done'
                  : failed
                      ? 'Try again'
                      : 'Check now')),
      ]);
    }
    return AppPage(
      title: 'AutoPay',
      children: q == null
          ? [
              _failed == null
                  ? const LoadingBlock()
                  : LoadFailed(status: _failed!.status, error: _failed!.error)
            ]
          : [
              HeroFigure(
                  label:
                      '${own('${q['plan_name']}')}, ${tr(termName(widget.months))}',
                  value: exactRs(q['amount_paise'] as num),
                  note: everyTerm(widget.months)),
              const SizedBox(height: 14),
              Panel(
                child: Column(children: [
                  if ((q['trial_days'] as num) > 0)
                    _step(
                        context,
                        CupertinoIcons.gift,
                        '${q['trial_days']} days free',
                        'From the moment your bank confirms AutoPay.'),
                  _step(
                      context,
                      CupertinoIcons.creditcard,
                      'Today ${exactRs(q['today_paise'] as num)}',
                      q['today_back'] == true
                          ? 'Your bank checks the account with it. It is given back.'
                          : 'Your first payment.'),
                  _step(
                      context,
                      CupertinoIcons.calendar,
                      '${_day(q['first_charge_at'])}: ${exactRs(q['amount_paise'] as num)}',
                      '${tr(q['today_back'] == true ? 'Your first payment, then' : 'The next payment, then')} ${tr(everyTerm(widget.months))}.'),
                  if ((q['credit_days'] as num) > 0)
                    _step(
                        context,
                        CupertinoIcons.arrow_up_circle,
                        '${q['credit_days']} days on top',
                        'For what is left of your present plan.'),
                  if (q['starts_after'] != null)
                    _step(
                        context,
                        CupertinoIcons.arrow_right_circle,
                        'Starts on ${_day(q['starts_after'])}',
                        'Your present plan stays until then.'),
                  _step(context, CupertinoIcons.bell, 'Before every payment',
                      'You are told at least a day before. Stop it any time in My plan or in your UPI app.'),
                ]),
              ),
              Panel(
                child: AgreeLine(
                  onTap: () => setState(() => _agreed = !_agreed),
                  checked: _agreed,
                  text:
                      'I agree to these payments by UPI AutoPay until I stop them.',
                ),
              ),
              if (q['needs_number'] == true) ...[
                FilledButton(
                    onPressed: () async {
                      if (await NumberCheckScreen.open(context, api)) {
                        await _ask();
                      }
                    },
                    child: const Text('Check my number first')),
                // For a phone that cannot show its number.
                TextButton(
                    onPressed: () {
                      _noTrial = true;
                      unawaited(_ask());
                    },
                    child: const Text('Go on without the free days')),
              ] else
                FilledButton(
                    onPressed: _agreed && !_busy ? _start : null,
                    child: Text(_busy ? 'One moment' : 'Go to my UPI app')),
              const SizedBox(height: 10),
              Text(
                  'You approve it with your UPI PIN in your own UPI app. My Bike never sees or asks for it.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: Type.small, height: 1.4, color: p.muted)),
            ],
    );
  }
}

/// A line to agree to.
class AgreeLine extends StatelessWidget {
  final VoidCallback onTap;
  final bool checked;
  final String text;
  const AgreeLine(
      {super.key,
      required this.onTap,
      required this.checked,
      required this.text});

  @override
  Widget build(BuildContext context) => Semantics(
        checked: checked,
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Row(children: [
            Icon(
                checked
                    ? CupertinoIcons.checkmark_square_fill
                    : CupertinoIcons.square,
                size: 26,
                color: checked ? BikeColors.primary : context.palette.muted),
            const SizedBox(width: 12),
            Expanded(
                child: Text(text,
                    style:
                        const TextStyle(fontSize: Type.label, height: 1.35))),
          ]),
        ),
      );
}
