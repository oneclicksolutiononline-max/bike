import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import '../../api_client.dart';
import '../../l10n/tongue.dart';
import '../../layout.dart';
import '../../theme.dart';
import '../../utils.dart';
import '../../widgets/ios_ui.dart';
import '../../widgets/words.dart';
import '../plan_screens.dart' show exactRs, termName;
import 'admin_screen.dart';
import 'sheet_form.dart';

const _path = '/api/admin/plans';
const _terms = [1, 3, 6, 12];

/// The three plans with their twelve prices, all entered by hand.
class PlansAdminScreen extends StatelessWidget {
  final BikeApi api;
  const PlansAdminScreen({super.key, required this.api});

  @override
  Widget build(BuildContext context) => AdminLoader(
        api: api,
        title: 'Plans and prices',
        path: _path,
        builder: (context, d, page) {
          final p = context.palette;
          final plans = (d['plans'] as List).cast<Map>();
          final s = (d['settings'] as Map)['plans'] as Map;
          final gateway = d['gateway'];
          final priced =
              plans.fold<int>(0, (a, x) => a + (x['prices'] as List).length);
          return [
            Section(
              header: 'Sale',
              footer: switch (gateway) {
                null => 'First add your Cashfree keys in API keys.',
                'sandbox' =>
                  'Test keys: only you see the plans, and no money is taken.',
                _ => 'Live keys: payments are real.',
              },
              children: [
                RowTile(title: 'Prices entered', value: '$priced / 12'),
                RowTile(
                  title: 'Sell plans to everyone',
                  subtitle: 'Works with live keys only',
                  trailing: CupertinoSwitch(
                      value: s['open'] == true,
                      activeTrackColor: BikeColors.activeGreen,
                      onChanged: (v) =>
                          page.change('PUT', 'settings/plans', {'open': v})),
                ),
                RowTile(
                  title: 'Plans decide what is open',
                  subtitle: 'Off: everyone has everything, as until now',
                  trailing: CupertinoSwitch(
                      value: s['enforced'] == true,
                      activeTrackColor: BikeColors.activeGreen,
                      onChanged: (v) async {
                        if (v &&
                            !await confirmDialog(context,
                                title: 'Let plans decide?',
                                message:
                                    'From now on people without a plan have only what the table gives them. Their records stay readable. You can switch it off again at any time.',
                                action: 'Switch on')) {
                          return;
                        }
                        await page
                            .change('PUT', 'settings/plans', {'enforced': v});
                      }),
                ),
                RowTile(
                    title: 'Days of grace after a failed payment',
                    value: '${s['grace_days']}',
                    chevron: true,
                    onTap: () async {
                      final v = await askFor(context, 'Days of grace', 'Days',
                          number: true,
                          start: '${s['grace_days']}',
                          check: (t) =>
                              int.tryParse(t) == null ? 'number' : null);
                      if (v != null) {
                        await page.change('PUT', 'settings/plans',
                            {'grace_days': int.parse(v)});
                      }
                    }),
              ],
            ),
            for (final x in plans) _plan(context, page, x, d),
            Text(
                'A new price is for new customers. Whoever pays already keeps the price they agreed to.',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: Type.small, height: 1.4, color: p.muted)),
          ];
        },
      );

  Widget _plan(BuildContext context, AdminPage page, Map x, Map d) {
    final p = context.palette;
    final prices = (x['prices'] as List).cast<Map>();
    final people = (d['counts'] as Map)[x['id']] ?? 0;
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(own('${x['name']}'),
                  style: const TextStyle(
                      fontSize: Type.large, fontWeight: FontWeight.w700)),
              Text(
                  x['available'] == true
                      ? people == 1
                          ? 'One person'
                          : '$people people'
                      : 'Not published',
                  style: TextStyle(fontSize: Type.small, color: p.muted)),
            ]),
          ),
          TextButton(
              onPressed: () => _words(context, page, x),
              child: const Text('Edit')),
          CupertinoSwitch(
              value: x['available'] == true,
              activeTrackColor: BikeColors.activeGreen,
              onChanged: (v) =>
                  page.change('PUT', 'plans/${x['id']}', {'available': v})),
        ]),
        const SizedBox(height: 10),
        LayoutBuilder(builder: (context, box) {
          final wide = box.maxWidth >= 460;
          final w = (box.maxWidth - (wide ? 24 : 8)) / (wide ? 4 : 2);
          return Wrap(spacing: 8, runSpacing: 8, children: [
            for (final t in _terms)
              SizedBox(
                width: w,
                child: _PriceBox(
                    term: t,
                    price: prices.where((y) => y['months'] == t).firstOrNull,
                    onTap: () => _price(context, page, x, t, d)),
              ),
          ]);
        }),
      ]),
    );
  }

  Future<void> _words(BuildContext context, AdminPage page, Map x) async {
    final name = TextEditingController(text: '${x['name']}');
    final text = TextEditingController(text: '${x['description']}');
    final good =
        TextEditingController(text: (x['benefits'] as List).join('\n'));
    final ok = await showSheetForm<bool>(
        context,
        'Edit plan',
        (ctx, setS) => [
              SheetField(name, 'Name', onChanged: () => setS(() {})),
              SheetField(text, 'Description', lines: 3),
              SheetField(good, 'What is good about it, one on each line',
                  lines: 8),
              const SizedBox(height: 8),
              FilledButton(
                  onPressed: name.text.trim().isEmpty
                      ? null
                      : () => Navigator.pop(ctx, true),
                  child: const Text('Save')),
            ]);
    if (ok == true) {
      await page.change('PUT', 'plans/${x['id']}', {
        'name': name.text.trim(),
        'description': text.text.trim(),
        'benefits':
            good.text.split('\n').where((l) => l.trim().isNotEmpty).toList(),
      });
    }
  }

  Future<void> _price(
      BuildContext context, AdminPage page, Map plan, int term, Map d) async {
    final c = TextEditingController();
    var offer = false;
    var until = Fmt.ymd(DateTime.now().add(const Duration(days: 30)));
    final history = [
      for (final h in (d['history'] as List).cast<Map>())
        if (h['plan_id'] == plan['id'] && h['months'] == term) h
    ];
    final now = (plan['prices'] as List)
        .cast<Map>()
        .where((y) => y['months'] == term)
        .firstOrNull;
    final done = await showSheetForm<Object>(
        context, '${own('${plan['name']}')}, ${tr(termName(term))}',
        (ctx, setS) {
      final v = toMinor(c.text);
      return [
        SheetField(c, 'Price in rupees',
            number: true, onChanged: () => setS(() {})),
        if (now != null)
          SheetChoice<bool>(
              label: 'What it is',
              options: const {false: 'Normal price', true: 'Offer'},
              value: offer,
              onChanged: (x) => setS(() => offer = x)),
        if (offer)
          SheetDay(
              label: 'Last day of the offer',
              value: until,
              onChanged: (x) => setS(() => until = x)),
        const SizedBox(height: 8),
        FilledButton(
            onPressed:
                v == null || v < 100 ? null : () => Navigator.pop(ctx, v),
            child: const Text('Save')),
        if (history.isNotEmpty) ...[
          const SizedBox(height: 22),
          Section(header: 'Prices until now', children: [
            for (final h in history.take(12))
              RowTile(
                title: exactRs(h['amount_paise'] as num),
                subtitle: [
                  tr(h['kind'] == 'offer' ? 'Offer' : 'Normal price'),
                  tr('Since ${Fmt.date('${h['starts_on']}')}'),
                  if (h['ends_on'] != null)
                    tr('Until ${Fmt.date('${h['ends_on']}')}'),
                  if (h['withdrawn_at'] != null) tr('Withdrawn'),
                ].join(', '),
                value: h['id'] == now?['id'] ? 'Now' : null,
                trailing: h['withdrawn_at'] == null
                    ? TextButton(
                        onPressed: () => Navigator.pop(ctx, '${h['id']}'),
                        child: const Text('Withdraw'))
                    : null,
              ),
          ]),
        ],
      ];
    });
    if (done is int) {
      await page.change('POST', 'prices', {
        'plan_id': plan['id'],
        'months': term,
        'amount_paise': done,
        if (offer) ...{'kind': 'offer', 'ends_on': until},
      });
    } else if (done is String) {
      await page.change('DELETE', 'prices/$done');
    }
  }
}

class _PriceBox extends StatelessWidget {
  final int term;
  final Map? price;
  final VoidCallback onTap;
  const _PriceBox(
      {required this.term, required this.price, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      button: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
              color: p.bg, borderRadius: BorderRadius.circular(14)),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(termName(term),
                style: TextStyle(fontSize: Type.small, color: p.muted)),
            const SizedBox(height: 3),
            FittedBox(
              child: Text(
                  price == null
                      ? 'Enter'
                      : exactRs(price!['amount_paise'] as num),
                  style: TextStyle(
                      fontSize: Type.section,
                      fontWeight: FontWeight.w700,
                      color: price == null ? p.accent : p.text)),
            ),
            if (price?['normal_paise'] != null)
              Text(
                  'Offer until ${Fmt.dayMonth(DateTime.parse('${price!['offer_until']}'))}',
                  style: TextStyle(fontSize: Type.caption, color: p.muted)),
          ]),
        ),
      ),
    );
  }
}

/// Which plan opens what, and how much of it.
class FeatureTableScreen extends StatefulWidget {
  final BikeApi api;
  const FeatureTableScreen({super.key, required this.api});

  @override
  State<FeatureTableScreen> createState() => _FeatureTableScreenState();
}

class _FeatureTableScreenState extends State<FeatureTableScreen> {
  static const _columns = {
    'none': 'Without',
    'basic': 'Basic',
    'plus': 'Plus',
    'premium': 'Premium'
  };

  /// What was changed and not saved yet: column -> feature -> {on, limit}.
  Map<String, Map<String, Map>> _new = {};

  Map _cell(Map d, String column, String feature) =>
      _new[column]?[feature] ??
      ((d['columns'] as Map)[column] as Map)[feature] as Map;

  void _set(Map d, String column, String feature, Map v) => setState(() {
        (_new[column] ??= {})[feature] = v;
      });

  @override
  Widget build(BuildContext context) => AdminLoader(
        api: widget.api,
        title: 'What each plan opens',
        path: _path,
        builder: (context, d, page) {
          final p = context.palette;
          final features = (d['features'] as List).cast<Map>();
          final on =
              ((d['settings'] as Map)['plans'] as Map)['enforced'] == true;
          return [
            Text(
                on
                    ? 'Tap a mark to switch it, and a number to limit how much. The server keeps to this at once.'
                    : 'Plans do not decide yet, so this table has no effect. Tap a mark to switch it, and a number to limit how much.',
                style: TextStyle(
                    fontSize: Type.small, height: 1.4, color: p.muted)),
            const SizedBox(height: 12),
            Panel(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(children: [
                _row(p, 'What', [
                  for (final c in _columns.values)
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(c,
                          style: TextStyle(
                              fontSize: Type.caption,
                              fontWeight: FontWeight.w600,
                              color: p.muted)),
                    ),
                ]),
                for (final f in features) ...[
                  const Divider(height: 1),
                  _row(p, '${f['name']}', [
                    for (final c in _columns.keys) _mark(context, d, c, f),
                  ]),
                ],
              ]),
            ),
            Text(
                'Premium always has everything; only how much can be limited. Reading, correcting and deleting one\'s own records is always possible.',
                style: TextStyle(
                    fontSize: Type.small, height: 1.4, color: p.muted)),
            const SizedBox(height: 14),
            FilledButton(
                onPressed: _new.isEmpty
                    ? null
                    : () async {
                        if (await page.change(
                            'PUT', 'settings/features', _new)) {
                          setState(() => _new = {});
                        }
                      },
                child: const Text('Save')),
          ];
        },
      );

  Widget _row(BikePalette p, String name, List<Widget> cells) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Row(children: [
          Expanded(
              flex: 9,
              // Shrinks rather than breaking inside a word.
              child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(name,
                      style: const TextStyle(fontSize: Type.small)))),
          for (final c in cells) Expanded(flex: 5, child: c),
        ]),
      );

  Widget _mark(BuildContext context, Map d, String column, Map f) {
    final p = context.palette;
    final v = _cell(d, column, '${f['id']}');
    final on = v['on'] == true, limit = v['limit'];
    final changed = _new[column]?[f['id']] != null;
    return Semantics(
      label: tr('${f['name']}, ${_columns[column]}'),
      toggled: on,
      child: Column(children: [
        IconButton(
          visualDensity: VisualDensity.compact,
          onPressed: column == 'premium'
              ? null
              : () => _set(d, column, '${f['id']}', {...v, 'on': !on}),
          icon: Icon(
              on ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle,
              size: 22,
              color: changed
                  ? BikeColors.primary
                  : on
                      ? p.success
                      : p.track),
        ),
        if (on && f['unit'] != null)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () async {
              final t = await askFor(context, '${f['name']}', '${f['unit']}',
                  number: true,
                  start: limit == null ? '' : '$limit',
                  help: 'Enter 0 for as much as they like.',
                  check: (t) => int.tryParse(t) == null ? 'number' : null);
              if (t == null) return;
              final n = int.parse(t);
              _set(d, column, '${f['id']}', {...v, 'limit': n == 0 ? null : n});
            },
            child: Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(limit == null ? 'All' : '$limit',
                  style: TextStyle(
                      fontSize: Type.caption,
                      fontWeight: FontWeight.w600,
                      color: p.accent)),
            ),
          ),
      ]),
    );
  }
}

/// The free trial, which always needs AutoPay first.
class TrialScreen extends StatelessWidget {
  final BikeApi api;
  const TrialScreen({super.key, required this.api});

  @override
  Widget build(BuildContext context) => AdminLoader(
        api: api,
        title: 'Free trial',
        path: _path,
        builder: (context, d, page) {
          final t = (d['settings'] as Map)['trial'] as Map;
          final chosen = (t['plans'] as List).cast<String>();
          final apart = (d['columns'] as Map)['trial'] != null;
          return [
            Section(
              footer:
                  'A trial begins only after the bank confirms UPI AutoPay. Everyone can have one, once. The first payment comes when it ends.',
              children: [
                RowTile(
                  title: 'Offer a free trial',
                  trailing: CupertinoSwitch(
                      value: t['on'] == true,
                      activeTrackColor: BikeColors.activeGreen,
                      onChanged: (v) =>
                          page.change('PUT', 'settings/trial', {'on': v})),
                ),
                RowTile(
                    title: 'How long',
                    value: '${t['days']} days',
                    chevron: true,
                    onTap: () async {
                      final v = await askFor(context, 'How long', 'Days',
                          number: true, start: '${t['days']}', check: (x) {
                        final n = int.tryParse(x);
                        return n == null || n < 1 || n > 90 ? 'number' : null;
                      });
                      if (v != null) {
                        await page.change(
                            'PUT', 'settings/trial', {'days': int.parse(v)});
                      }
                    }),
              ],
            ),
            Section(header: 'With these plans', children: [
              for (final x in (d['plans'] as List).cast<Map>())
                RowTile(
                  title: own('${x['name']}'),
                  trailing: CupertinoSwitch(
                      value: chosen.contains(x['id']),
                      activeTrackColor: BikeColors.activeGreen,
                      onChanged: (v) => page.change('PUT', 'settings/trial', {
                            'plans': v
                                ? [...chosen, '${x['id']}']
                                : [
                                    for (final c in chosen)
                                      if (c != x['id']) c
                                  ]
                          })),
                ),
            ]),
            Section(
              header: 'What is open during a trial',
              footer: apart
                  ? 'Limits for the trial are below.'
                  : 'The same as in the plan that was chosen.',
              children: [
                RowTile(
                  title: 'Smaller limits during the trial',
                  trailing: CupertinoSwitch(
                      value: apart,
                      activeTrackColor: BikeColors.activeGreen,
                      onChanged: (v) => page.change('PUT', 'settings/features',
                          {'trial': v ? <String, dynamic>{} : null})),
                ),
                if (apart)
                  for (final f in (d['features'] as List).cast<Map>())
                    if (f['unit'] != null)
                      () {
                        final v = ((d['columns'] as Map)['trial']
                            as Map)[f['id']] as Map;
                        return RowTile(
                          title: '${f['name']}',
                          subtitle: '${f['unit']}',
                          value: v['limit'] == null ? 'All' : '${v['limit']}',
                          chevron: true,
                          onTap: () async {
                            final x = await askFor(
                                context, '${f['name']}', '${f['unit']}',
                                number: true,
                                start: '${v['limit'] ?? ''}',
                                help: 'Enter 0 for as much as they like.',
                                check: (t) =>
                                    int.tryParse(t) == null ? 'number' : null);
                            if (x == null) return;
                            final n = int.parse(x);
                            await page.change('PUT', 'settings/features', {
                              'trial': {
                                f['id']: {
                                  'on': true,
                                  'limit': n == 0 ? null : n
                                }
                              }
                            });
                          },
                        );
                      }(),
              ],
            ),
          ];
        },
      );
}
