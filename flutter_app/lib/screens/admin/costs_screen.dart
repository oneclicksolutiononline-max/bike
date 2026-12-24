import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import '../../api_client.dart';
import '../../l10n/tongue.dart';
import '../../layout.dart';
import '../../theme.dart';
import '../../utils.dart';
import '../../widgets/ios_ui.dart';
import '../../widgets/words.dart';
import 'admin_screen.dart';
import 'sheet_form.dart';

const _currencies = {'INR': '₹ Rupees', 'USD': r'$ Dollars'};
String _money(num minor, Object? currency) =>
    currency == 'INR' ? Fmt.rs(minor) : '\$${(minor / 100).toStringAsFixed(2)}';

/// One price for reading: "$4.50 for 1,000".
String priceText(List tiers, String unit) {
  final each = (tiers.first as List)[1] as num; // millionths for a million
  final million = each / 1e6;
  String usd(num v) => v >= 100
      ? v.toStringAsFixed(0)
      : v >= 1
          ? v.toStringAsFixed(2)
          : v.toStringAsFixed(4).replaceFirst(RegExp(r'0+$'), '');
  return million >= 1000
      ? '\$${usd(million / 1000)} for 1,000 $unit'
      : '\$${usd(million)} for 10,00,000 $unit';
}

/// What the providers ask, what they billed, and what comes back every month.
class CostsScreen extends StatelessWidget {
  final BikeApi api;
  const CostsScreen({super.key, required this.api});

  @override
  Widget build(BuildContext context) => AdminLoader(
        api: api,
        title: 'Costs and bills',
        path: '/api/admin/costs',
        lead: 3,
        builder: (context, d, page) {
          final p = context.palette;
          final names = (d['services'] as Map).cast<String, dynamic>();
          final rates = (d['rates'] as List).cast<Map>();
          final bills = (d['bills'] as List).cast<Map>();
          final fixed = (d['fixed'] as List).cast<Map>();
          final metrics = (d['metrics'] as Map).cast<String, dynamic>();
          final region = ((d['settings'] as Map)['billing'] as Map)['region'];
          final today = Fmt.todayYmd();
          final prices = <String, Map>{};
          for (final x in (d['prices'] as List).cast<Map>().toList().reversed) {
            final r = '${x['region'] ?? ''}';
            if (r.isNotEmpty && r != region) continue;
            if ('${x['effective_from']}'.compareTo(today) <= 0) {
              prices['${x['metric']}'] = x;
            }
          }
          return [
            Section(
              header: 'Dollar rate',
              footer:
                  'Most providers bill in dollars. Without a rate their costs cannot be added up in rupees.',
              children: [
                RowTile(
                    title: rates.isEmpty
                        ? 'Not entered yet'
                        : '1 dollar = ₹${((rates.first['inr_e4'] as num) / 10000).toStringAsFixed(2)}',
                    subtitle: rates.isEmpty
                        ? null
                        : 'Since ${Fmt.date('${rates.first['effective_from']}')}',
                    chevron: true,
                    onTap: () => _rate(context, page)),
              ],
            ),
            Section(
              header: 'Bills',
              footer:
                  'A bill takes the place of the estimate for its days. Enter the invoice, or paste several lines.',
              children: [
                for (final b in bills.take(12))
                  RowTile(
                    title:
                        '${names[b['service']]}: ${tr(_kinds['${b['kind']}'] ?? '')}',
                    subtitle: [
                      '${Fmt.date('${b['period_from']}')} – ${Fmt.date('${b['period_to']}')}',
                      if (b['source'] == 'report')
                        tr('From the provider itself'),
                      if (b['status'] == 'pending') tr('Not final'),
                      if ((b['share_bps'] as num) < 10000)
                        tr('My Bike: ${((b['share_bps'] as num) / 100).round()}%'),
                    ].join(', '),
                    value: _money(
                        (b['amount_minor'] as num) + (b['tax_minor'] as num),
                        b['currency']),
                    onTap: () => _billMenu(context, page, b),
                  ),
                RowTile(
                    title: 'Add a bill',
                    chevron: true,
                    onTap: () => _bill(context, page, names)),
                RowTile(
                    title: 'Paste several bills',
                    chevron: true,
                    onTap: () => _paste(context, page)),
              ],
            ),
            Section(
              header: 'Every month or year',
              footer: 'For example the Workers plan or the domain.',
              children: [
                for (final f in fixed)
                  RowTile(
                    title: own('${f['name']}'),
                    subtitle: [
                      tr(f['every'] == 'year' ? 'Every year' : 'Every month'),
                      f['ends_on'] == null
                          ? tr('Since ${Fmt.date('${f['starts_on']}')}')
                          : tr('Until ${Fmt.date('${f['ends_on']}')}'),
                    ].join(', '),
                    value: _money(f['amount_minor'] as num, f['currency']),
                    onTap: f['ends_on'] != null
                        ? null
                        : () async {
                            if (await confirmDialog(context,
                                title: 'End this cost?',
                                message:
                                    'It stays in the months it was paid for.',
                                action: 'End today')) {
                              await page.change('DELETE', 'fixed/${f['id']}');
                            }
                          },
                  ),
                RowTile(
                    title: 'Add a regular cost',
                    chevron: true,
                    onTap: () => _fixed(context, page, names)),
              ],
            ),
            Section(
              header: 'Numbers from the providers',
              footer:
                  'Asked once every night. It needs a key for each, in API keys.',
              children: [
                for (final (id, name) in const [
                  ('cloudflare', 'Cloudflare usage'),
                  ('claude', 'Claude costs')
                ])
                  () {
                    final s = (d['sync'] as List)
                        .cast<Map>()
                        .where((x) => x['provider'] == id)
                        .firstOrNull;
                    return RowTile(
                      title: name,
                      subtitle: s == null
                          ? 'Not asked yet'
                          : s['error'] != null
                              ? own('${s['error']}')
                              : 'Complete until ${Fmt.date('${s['complete_until'] ?? ''}')}',
                      subtitleColor: s?['error'] != null ? p.danger : null,
                      value: 'Ask now',
                      onTap: () async {
                        final r = await api.send('POST', '/api/admin/sync/$id',
                            body: const {});
                        await page.reload();
                        if (context.mounted) {
                          showSnack(context, r.ok ? 'Up to date.' : r.error,
                              error: !r.ok);
                        }
                      },
                    );
                  }(),
              ],
            ),
            Section(
              header: 'List prices',
              footer:
                  'Read from the providers\' own pages. A new price counts from its day on; the days before keep the old one.',
              children: [
                RowTile(
                    title: 'Google price list',
                    value: region == 'IN' ? 'India' : 'Everywhere else',
                    chevron: true,
                    onTap: () => page.change('PUT', 'settings/billing',
                        {'region': region == 'IN' ? 'GLOBAL' : 'IN'})),
                for (final e in prices.entries)
                  () {
                    final m = metrics[e.key.split(':').first] as Map;
                    final model =
                        e.key.contains(':') ? ', ${e.key.split(':')[1]}' : '';
                    final free = e.value['free_units'] as num;
                    return RowTile(
                      title: own('${m['name']}$model'),
                      subtitle: [
                        own(priceText(
                            _tiers(e.value['tiers_json']), '${m['unit']}')),
                        if (free > 0) tr('Free: ${Fmt.count(free)}'),
                        tr('Since ${Fmt.date('${e.value['effective_from']}')}'),
                      ].join(', '),
                      chevron: true,
                      onTap: () =>
                          _price(context, page, e.key, e.value, '${m['unit']}'),
                    );
                  }(),
              ],
            ),
          ];
        },
      );

  static const _kinds = {
    'invoice': 'Invoice',
    'credit': 'Credit',
    'refund': 'Refund',
    'correction': 'Correction'
  };

  static List _tiers(Object? json) => [
        for (final m
            in RegExp(r'\[\s*(null|\d+)\s*,\s*(\d+)\s*\]').allMatches('$json'))
          [m[1] == 'null' ? null : int.parse(m[1]!), int.parse(m[2]!)]
      ];

  Future<void> _rate(BuildContext context, AdminPage page) async {
    final c = TextEditingController();
    var day = '${Fmt.thisMonth()}-01';
    final ok = await showSheetForm<bool>(context, 'Dollar rate', (ctx, setS) {
      final v = double.tryParse(c.text.trim());
      return [
        SheetField(c, 'Rupees for 1 dollar',
            number: true, onChanged: () => setS(() {})),
        SheetDay(
            label: 'Counts from',
            value: day,
            onChanged: (d) => setS(() => day = d)),
        const SizedBox(height: 8),
        FilledButton(
            onPressed: v == null || v < 1 || v > 1000
                ? null
                : () => Navigator.pop(ctx, true),
            child: const Text('Save')),
      ];
    });
    if (ok == true) {
      await page.change('POST', 'rates', {
        'currency': 'USD',
        'effective_from': day,
        'inr_e4': (double.parse(c.text.trim()) * 10000).round()
      });
    }
  }

  Future<void> _bill(
      BuildContext context, AdminPage page, Map<String, dynamic> names) async {
    final amount = TextEditingController(), tax = TextEditingController();
    final share = TextEditingController(text: '100');
    final ref = TextEditingController();
    var service = 'cloudflare', kind = 'invoice', currency = 'USD';
    final last = Fmt.shiftMonth(Fmt.thisMonth(), -1);
    var from = '$last-01';
    var to = Fmt.ymd(DateTime(
        int.parse(last.substring(0, 4)), int.parse(last.substring(5)) + 1, 0));
    final ok = await showSheetForm<bool>(context, 'Add a bill', (ctx, setS) {
      void again() => setS(() {});
      final a = toMinor(amount.text);
      final t = tax.text.trim().isEmpty ? 0 : toMinor(tax.text);
      final s = int.tryParse(share.text.trim());
      final fine = a != null &&
          t != null &&
          s != null &&
          s >= 0 &&
          s <= 100 &&
          from.compareTo(to) <= 0;
      return [
        SheetChoice<String>(
            label: 'From',
            options: {for (final e in names.entries) e.key: '${e.value}'},
            value: service,
            onChanged: (v) => setS(() => service = v)),
        SheetChoice<String>(
            label: 'What it is',
            options: _kinds,
            value: kind,
            onChanged: (v) => setS(() => kind = v)),
        SheetChoice<String>(
            label: 'Currency',
            options: _currencies,
            value: currency,
            onChanged: (v) => setS(() => currency = v)),
        SheetField(amount, 'Amount without tax',
            number: true, onChanged: again),
        SheetField(tax, 'Tax', number: true, onChanged: again),
        SheetDay(
            label: 'First day',
            value: from,
            onChanged: (d) => setS(() => from = d)),
        SheetDay(
            label: 'Last day', value: to, onChanged: (d) => setS(() => to = d)),
        SheetField(share, 'My Bike\'s part of it, in %',
            number: true, onChanged: again),
        SheetField(ref, 'Bill number'),
        const SizedBox(height: 8),
        FilledButton(
            onPressed: fine ? () => Navigator.pop(ctx, true) : null,
            child: const Text('Save')),
      ];
    });
    if (ok != true) return;
    await page.change('POST', 'bills', {
      'service': service,
      'kind': kind,
      'currency': currency,
      'amount_minor': toMinor(amount.text),
      'tax_minor': tax.text.trim().isEmpty ? 0 : toMinor(tax.text),
      'period_from': from,
      'period_to': to,
      'share_bps': int.parse(share.text.trim()) * 100,
      'reference': ref.text.trim(),
    });
  }

  /// Lines like "cloudflare,invoice,5.00,0.90,USD,2026-12-01,2026-12-31,INV-1,100".
  static List<Map<String, dynamic>>? readLines(String text) {
    final out = <Map<String, dynamic>>[];
    for (final line in text.split('\n')) {
      if (line.trim().isEmpty || line.startsWith('service')) continue;
      final f = line.split(RegExp('[,;\t]')).map((x) => x.trim()).toList();
      final amount = f.length < 7 ? null : toMinor(f[2]);
      final tax = f.length < 7 ? null : toMinor(f[3].isEmpty ? '0' : f[3]);
      if (amount == null || tax == null) return null;
      out.add({
        'service': f[0].toLowerCase(),
        'kind': f[1].toLowerCase(),
        'amount_minor': amount,
        'tax_minor': tax,
        'currency': f[4].toUpperCase(),
        'period_from': f[5],
        'period_to': f[6],
        if (f.length > 7) 'reference': f[7],
        if (f.length > 8) 'share_bps': (int.tryParse(f[8]) ?? 100) * 100,
      });
    }
    return out;
  }

  Future<void> _paste(BuildContext context, AdminPage page) async {
    final c = TextEditingController();
    final rows = await showSheetForm<List<Map<String, dynamic>>>(
        context, 'Paste several bills', (ctx, setS) {
      final read = c.text.trim().isEmpty ? null : readLines(c.text);
      return [
        Text('One bill on each line, in this order:',
            style: TextStyle(fontSize: Type.label, color: ctx.palette.muted)),
        const SizedBox(height: 6),
        Text(
            own('service, kind, amount, tax, currency, first day, last day, number, %\ncloudflare,invoice,5.00,0.90,USD,2026-12-01,2026-12-31,INV-1,100'),
            style: const TextStyle(fontSize: Type.small, height: 1.5)),
        const SizedBox(height: 14),
        SheetField(c, 'Lines', lines: 8, onChanged: () => setS(() {})),
        if (c.text.trim().isNotEmpty)
          Text(read == null ? 'A line cannot be read.' : '${read.length} bills',
              style: TextStyle(
                  fontSize: Type.small,
                  color:
                      read == null ? ctx.palette.danger : ctx.palette.muted)),
        const SizedBox(height: 12),
        FilledButton(
            onPressed: read == null || read.isEmpty
                ? null
                : () => Navigator.pop(ctx, read),
            child: const Text('Save')),
      ];
    });
    if (rows != null) await page.change('POST', 'bills', {'rows': rows});
  }

  Future<void> _billMenu(BuildContext context, AdminPage page, Map b) async {
    if (b['source'] == 'report') return;
    if (await confirmDialog(context,
        title: 'Remove this bill?',
        message:
            'Its days are estimated again. The removal is written down under What was done here.',
        action: 'Remove',
        destructive: true)) {
      await page.change('DELETE', 'bills/${b['id']}');
    }
  }

  Future<void> _fixed(
      BuildContext context, AdminPage page, Map<String, dynamic> names) async {
    final name = TextEditingController(), amount = TextEditingController();
    final share = TextEditingController(text: '100');
    var service = 'cloudflare', every = 'month', currency = 'USD';
    var from = '${Fmt.thisMonth()}-01';
    final ok =
        await showSheetForm<bool>(context, 'Add a regular cost', (ctx, setS) {
      void again() => setS(() {});
      final s = int.tryParse(share.text.trim());
      final fine = name.text.trim().isNotEmpty &&
          (toMinor(amount.text) ?? 0) > 0 &&
          s != null &&
          s >= 0 &&
          s <= 100;
      return [
        SheetField(name, 'Name', onChanged: again),
        SheetChoice<String>(
            label: 'From',
            options: {for (final e in names.entries) e.key: '${e.value}'},
            value: service,
            onChanged: (v) => setS(() => service = v)),
        SheetChoice<String>(
            label: 'How often',
            options: const {'month': 'Every month', 'year': 'Every year'},
            value: every,
            onChanged: (v) => setS(() => every = v)),
        SheetChoice<String>(
            label: 'Currency',
            options: _currencies,
            value: currency,
            onChanged: (v) => setS(() => currency = v)),
        SheetField(amount, 'Amount', number: true, onChanged: again),
        SheetField(share, 'My Bike\'s part of it, in %',
            number: true, onChanged: again),
        SheetDay(
            label: 'First day',
            value: from,
            onChanged: (d) => setS(() => from = d)),
        const SizedBox(height: 8),
        FilledButton(
            onPressed: fine ? () => Navigator.pop(ctx, true) : null,
            child: const Text('Save')),
      ];
    });
    if (ok != true) return;
    await page.change('POST', 'fixed', {
      'name': name.text.trim(),
      'service': service,
      'every': every,
      'currency': currency,
      'amount_minor': toMinor(amount.text),
      'share_bps': int.parse(share.text.trim()) * 100,
      'starts_on': from,
    });
  }

  Future<void> _price(BuildContext context, AdminPage page, String metric,
      Map now, String unit) async {
    final tiers = _tiers(now['tiers_json']);
    final price = TextEditingController();
    final free = TextEditingController(text: '${now['free_units']}');
    final source = TextEditingController();
    var from = Fmt.todayYmd();
    final ok = await showSheetForm<bool>(context, 'New price', (ctx, setS) {
      void again() => setS(() {});
      final v = double.tryParse(price.text.trim());
      final f = int.tryParse(free.text.trim());
      return [
        Text(own(priceText(tiers, unit)),
            style: const TextStyle(fontSize: Type.body)),
        if (tiers.length > 1)
          Text('Cheaper in ${tiers.length - 1} steps for more',
              style: TextStyle(fontSize: Type.small, color: ctx.palette.muted)),
        const SizedBox(height: 4),
        Text(own('${now['source'] ?? ''}'),
            style: TextStyle(fontSize: Type.caption, color: ctx.palette.muted)),
        const SizedBox(height: 16),
        SheetField(price, 'New price in dollars for 1,000',
            number: true, onChanged: again),
        SheetField(free, 'Free units each month',
            number: true, onChanged: again),
        SheetField(source, 'Where it is written'),
        SheetDay(
            label: 'Counts from',
            value: from,
            onChanged: (d) => setS(() => from = d)),
        const SizedBox(height: 8),
        FilledButton(
            onPressed: v == null || v < 0 || f == null || f < 0
                ? null
                : () => Navigator.pop(ctx, true),
            child: const Text('Save')),
      ];
    });
    if (ok != true) return;
    await page.change('POST', 'service-prices', {
      'metric': metric,
      'region': '${now['region'] ?? ''}',
      'free_units': int.parse(free.text.trim()),
      'tiers': [
        [null, (double.parse(price.text.trim()) * 1e9).round()]
      ],
      'effective_from': from,
      'source': source.text.trim(),
    });
  }
}
