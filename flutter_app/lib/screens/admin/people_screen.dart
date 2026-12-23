import 'dart:async';
import 'package:uuid/uuid.dart';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import '../../api_client.dart';
import '../../l10n/tongue.dart';
import '../../layout.dart';
import '../../theme.dart';
import '../../utils.dart';
import '../../widgets/cockpit.dart';
import '../../widgets/ios_ui.dart';
import '../../widgets/words.dart';
import '../plan_screens.dart' show autopayText, exactRs;
import 'admin_screen.dart';
import 'sheet_form.dart';

String statusText(Object? s) => switch ('$s') {
      'trial' => 'Trial',
      'active' => 'Active',
      'past_due' => 'Payment failed',
      'cancelled' => 'Stopped, runs out',
      'scheduled' => 'Starts later',
      'pending' => 'Waiting for the bank',
      'failed' => 'Not set up',
      _ => 'Ended',
    };

/// Everyone who uses My Bike: their account, plan and costs. Never their
/// trips, papers or money.
class PeopleScreen extends StatefulWidget {
  final BikeApi api;
  const PeopleScreen({super.key, required this.api});

  @override
  State<PeopleScreen> createState() => _PeopleScreenState();
}

class _PeopleScreenState extends State<PeopleScreen> {
  String _q = '';
  int _page = 0;
  Timer? _typing;

  @override
  void dispose() {
    _typing?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AdminLoader(
        api: widget.api,
        title: 'People',
        path: '/api/admin/users?page=$_page&q=${Uri.encodeQueryComponent(_q)}',
        builder: (context, d, page) {
          final list = (d['users'] as List).cast<Map>();
          return [
            CupertinoSearchTextField(
                placeholder: tr('Name or email'),
                style: TextStyle(color: context.palette.text),
                onChanged: (v) {
                  _typing?.cancel();
                  _typing = Timer(const Duration(milliseconds: 400), () {
                    if (mounted) {
                      setState(() {
                        _q = v.trim();
                        _page = 0;
                      });
                    }
                  });
                }),
            const SizedBox(height: 12),
            if (list.isEmpty)
              const EmptyState(
                  icon: CupertinoIcons.person_2, title: 'Nobody found')
            else
              Section(children: [
                for (final u in list)
                  RowTile(
                    title: own('${u['name'] ?? u['email']}'),
                    subtitle: [
                      own('${u['email']}'),
                      if (u['admin'] == true) tr('Admin'),
                      if (u['suspended_at'] != null) tr('Paused'),
                      if ((u['plan'] as Map?)?['on'] == true)
                        '${tr(planText((u['plan'] as Map)['plan_id']))}, ${tr(statusText((u['plan'] as Map)['status']))}',
                    ].join(', '),
                    value: Fmt.rs((u['month'] as Map)['cost_paise'] as num),
                    chevron: true,
                    onTap: () => pushPage(context, '${u['name'] ?? 'Person'}',
                        PersonScreen(api: widget.api, id: '${u['id']}')),
                  ),
              ]),
            if (_page > 0 || d['more'] == true)
              PeriodStepper(
                  label: 'Page ${_page + 1}',
                  onPrevious: _page == 0 ? null : () => setState(() => _page--),
                  onNext:
                      d['more'] == true ? () => setState(() => _page++) : null),
          ];
        },
      );
}

class PersonScreen extends StatelessWidget {
  final BikeApi api;
  final String id;
  const PersonScreen({super.key, required this.api, required this.id});

  Future<String?> _why(BuildContext context, String title, {String? help}) =>
      askFor(context, title, 'Why', help: help, action: 'Continue');

  @override
  Widget build(BuildContext context) => AdminLoader(
        api: api,
        title: 'Person',
        path: '/api/admin/users/$id',
        lead: 3,
        builder: (context, d, page) {
          final u = d['user'] as Map, m = u['month'] as Map;
          final plan = u['plan'] as Map?;
          final p = context.palette;
          final paused = u['suspended_at'] != null;
          Future<void> act(String what, String title,
              {String? help, Map<String, dynamic> more = const {}}) async {
            final why = await _why(context, title, help: help);
            if (why != null) {
              await page
                  .change('POST', 'users/$id/$what', {...more, 'reason': why});
            }
          }

          return [
            Panel(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(own('${u['name'] ?? u['email']}'),
                        style: const TextStyle(
                            fontSize: Type.large, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 3),
                    Text(own('${u['email']}'),
                        style: TextStyle(fontSize: Type.label, color: p.muted)),
                    if (paused) ...[
                      const SizedBox(height: 6),
                      Text(
                          'Paused since ${Fmt.date('${u['suspended_at']}'.substring(0, 10))}',
                          style:
                              TextStyle(fontSize: Type.label, color: p.danger)),
                    ],
                    const SizedBox(height: 16),
                    FigureRow([
                      (
                        value: Fmt.rs(m['cost_paise'] as num),
                        label: 'Costs this month',
                        color: null
                      ),
                      (
                        value: Fmt.rs(m['profit_paise'] as num),
                        label: 'Left over, about',
                        color: p.money(m['profit_paise'] as num)
                      ),
                    ]),
                  ]),
            ),
            Section(header: 'Account', children: [
              RowTile(
                  title: 'Email',
                  value: u['verified'] == true ? 'Confirmed' : 'Not confirmed'),
              RowTile(
                  title: 'Joined',
                  value: Fmt.date('${u['joined_at']}'.split('T').first)),
              RowTile(
                  title: 'Last here',
                  value: u['last_seen_day'] == null
                      ? 'Not known'
                      : Fmt.date('${u['last_seen_day']}')),
            ]),
            Section(header: 'Used this month', children: [
              RowTile(title: 'AI', value: '${m['ai']}'),
              RowTile(
                  title: 'Claude tokens', value: Fmt.count(m['tokens'] as num)),
              RowTile(title: 'Google Maps', value: '${m['maps']}'),
              RowTile(
                  title: 'Storage',
                  value: Fmt.bytesHuman(
                      ((u['db_bytes'] as num) + (u['media_bytes'] as num))
                          .round())),
            ]),
            Section(header: 'Plan', children: [
              if (plan == null)
                const RowTile(title: 'No plan')
              else ...[
                RowTile(
                    title: planText(plan['plan_id']),
                    subtitle: [
                      tr(statusText(plan['status'])),
                      if (plan['gift'] == true) tr('Given by you'),
                      if (plan['test'] == true) tr('Test'),
                    ].join(', '),
                    value: plan['amount_paise'] == null
                        ? null
                        : exactRs(plan['amount_paise'] as num)),
                if (plan['trial_ends_at'] != null && plan['status'] == 'trial')
                  RowTile(
                      title: 'Trial ends',
                      value: Fmt.date(
                          '${plan['trial_ends_at']}'.split('T').first)),
                if (plan['period_end'] != null)
                  RowTile(
                      title: 'Runs until',
                      value:
                          Fmt.date('${plan['period_end']}'.split('T').first)),
                RowTile(title: 'AutoPay', value: autopayText(plan['autopay'])),
              ],
              RowTile(title: 'Paid', value: exactRs(u['paid_paise'] as num)),
              if ((u['refunded_paise'] as num) > 0)
                RowTile(
                    title: 'Given back',
                    value: exactRs(u['refunded_paise'] as num)),
              RowTile(
                  title: 'Free trial',
                  value: u['trial_used_at'] == null
                      ? 'Not used'
                      : u['trial_allowed_again'] == true
                          ? 'Allowed again'
                          : 'Used'),
            ]),
            Section(
                header: 'What you can do',
                footer: 'Everything is written down with your reason.',
                children: [
                  RowTile(
                      title: 'Give a plan for free',
                      chevron: true,
                      onTap: () => _gift(context, page)),
                  if (plan?['period_end'] != null)
                    RowTile(
                        title: 'Add days',
                        chevron: true,
                        onTap: () async {
                          final n = await askFor(context, 'Add days', 'Days',
                              number: true,
                              check: (t) =>
                                  (int.tryParse(t) ?? 0) < 1 ? 'number' : null);
                          if (n == null || !context.mounted) return;
                          await act('extend', 'Add days', more: {
                            'days': int.parse(n),
                            'subscription_id': plan!['id']
                          });
                        }),
                  if (u['trial_used_at'] != null &&
                      u['trial_allowed_again'] != true)
                    RowTile(
                        title: 'Allow another free trial',
                        onTap: () => act('trial', 'Allow another free trial')),
                  if (plan != null &&
                      (plan['on'] == true || plan['status'] == 'pending'))
                    RowTile(
                        title: 'Stop the plan',
                        destructive: true,
                        onTap: () => act('stop-plan', 'Stop the plan',
                            help:
                                'AutoPay ends, so nothing more is charged. What is paid for can still be used.',
                            more: {'subscription_id': plan['id']})),
                  if (u['admin'] != true)
                    RowTile(
                        title:
                            paused ? 'Open the account' : 'Pause the account',
                        destructive: !paused,
                        onTap: () => act(paused ? 'restore' : 'suspend',
                            paused ? 'Open the account' : 'Pause the account',
                            help: paused
                                ? null
                                : 'They cannot use My Bike until you open it again. Nothing is deleted. Payments go on until you stop the plan.')),
                ]),
            if ((d['payments'] as List).isNotEmpty)
              Section(header: 'Payments', children: [
                for (final x in (d['payments'] as List).cast<Map>())
                  PaymentRow(x: x, page: page, name: null),
              ]),
            if ((d['actions'] as List).isNotEmpty)
              Section(header: 'What was done', children: [
                for (final a in (d['actions'] as List).cast<Map>())
                  RowTile(
                      title: auditText('${a['action']}'),
                      subtitle: own('${a['reason'] ?? ''}'),
                      value: Fmt.date('${a['at']}'.split('T').first)),
              ]),
          ];
        },
      );

  Future<void> _gift(BuildContext context, AdminPage page) async {
    final days = TextEditingController(text: '30');
    final why = TextEditingController();
    var plan = 'premium';
    final ok =
        await showSheetForm<bool>(context, 'Give a plan for free', (ctx, setS) {
      final n = int.tryParse(days.text.trim());
      return [
        SheetChoice<String>(
            label: 'Plan',
            options: const {
              'basic': 'Basic',
              'plus': 'Plus',
              'premium': 'Premium'
            },
            value: plan,
            onChanged: (v) => setS(() => plan = v)),
        SheetField(days, 'Days', number: true, onChanged: () => setS(() {})),
        SheetField(why, 'Why', onChanged: () => setS(() {})),
        const SizedBox(height: 8),
        FilledButton(
            onPressed: n == null || n < 1 || why.text.trim().isEmpty
                ? null
                : () => Navigator.pop(ctx, true),
            child: const Text('Give')),
      ];
    });
    if (ok == true) {
      await page.change('POST', 'users/$id/gift', {
        'plan_id': plan,
        'days': int.parse(days.text.trim()),
        'reason': why.text.trim()
      });
    }
  }
}

/// A payment, which can be given back.
class PaymentRow extends StatelessWidget {
  final Map x;
  final AdminPage page;
  final String? name;
  const PaymentRow(
      {super.key, required this.x, required this.page, required this.name});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final paid = x['status'] == 'paid';
    final back = x['refunded_paise'] as num? ?? 0;
    // The rupee that only checks the account goes back by itself.
    final check = x['kind'] == 'auth' && (x['amount_paise'] as num) <= 100;
    final left = check ? 0 : (x['amount_paise'] as num) - back;
    return RowTile(
      title: name == null
          ? Fmt.date('${x['paid_at'] ?? x['due_at'] ?? x['created_at']}'
              .split('T')
              .first)
          : own(name!),
      subtitle: [
        if (name != null)
          Fmt.date('${x['paid_at'] ?? x['due_at'] ?? x['created_at']}'
              .split('T')
              .first),
        tr(paid
            ? 'Paid'
            : x['status'] == 'failed'
                ? 'Did not go through'
                : 'Waiting'),
        if (check) tr('Check of the UPI account, given back'),
        if (back > 0) tr('${exactRs(back)} given back'),
        if (x['mode'] == 'sandbox') tr('Test'),
        if (x['failure'] != null) own('${x['failure']}'),
      ].join(', '),
      subtitleColor: x['status'] == 'failed' ? p.danger : null,
      value: exactRs(x['amount_paise'] as num),
      chevron: paid && left > 0,
      onTap: !paid || left <= 0
          ? null
          : () async {
              final once = const Uuid().v4();
              final v = await askFor(context, 'Give money back', 'Rupees',
                  number: true,
                  start: (left / 100).toStringAsFixed(2),
                  help:
                      'It goes back to the account it came from. At most ${exactRs(left)}.',
                  action: 'Continue', check: (t) {
                final n = toMinor(t);
                return n == null || n <= 0 || n > left ? 'number' : null;
              });
              if (v == null || !context.mounted) return;
              final why = await askFor(context, 'Give money back', 'Why',
                  action: 'Give back');
              if (why != null) {
                await page.change(
                    'POST',
                    'payments/${x['id']}/refund',
                    // Sent twice under the same id it is still one refund.
                    {'amount_paise': toMinor(v), 'reason': why, 'once': once},
                    'On its way.');
              }
            },
    );
  }
}

String planText(Object? id) =>
    const {'basic': 'Basic', 'plus': 'Plus', 'premium': 'Premium'}[id] ?? '$id';

String auditText(String a) =>
    const {
      'suspend': 'Account paused',
      'restore': 'Account opened',
      'gift': 'Plan given for free',
      'extend': 'Days added',
      'trial_again': 'Another trial allowed',
      'plan_stopped': 'Plan stopped',
      'plan_stop_asked': 'Asked to stop the plan',
      'refund': 'Money given back',
      'refund_refused': 'Giving money back was refused',
      'plan_changed': 'Plan changed',
      'price_added': 'Price entered',
      'price_withdrawn': 'Price withdrawn',
      'service_price_added': 'Provider price entered',
      'rate_added': 'Dollar rate entered',
      'fixed_cost_added': 'Regular cost added',
      'fixed_cost_ended': 'Regular cost ended',
      'bill_added': 'Bill added',
      'bill_removed': 'Bill removed',
      'files_removed': 'Unused files removed',
      'settings_features': 'What plans open was changed',
      'settings_plans': 'Sale of plans changed',
      'settings_trial': 'Free trial changed',
      'settings_limits': 'Limits for each person changed',
      'settings_budgets': 'Spending limits changed',
      'settings_billing': 'Billing settings changed',
    }[a] ??
    a;
