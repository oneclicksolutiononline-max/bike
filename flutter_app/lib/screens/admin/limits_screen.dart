import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import '../../api_client.dart';
import '../../theme.dart';
import '../../utils.dart';
import '../../widgets/ios_ui.dart';
import 'admin_screen.dart';

/// How much may be spent, when to warn, and what stops when it is too much.
class LimitsScreen extends StatelessWidget {
  final BikeApi api;
  const LimitsScreen({super.key, required this.api});

  @override
  Widget build(BuildContext context) => AdminLoader(
        api: api,
        title: 'Limits and warnings',
        path: '/api/admin/costs',
        builder: (context, d, page) {
          final s = d['settings'] as Map;
          final b = s['budgets'] as Map, l = s['limits'] as Map;
          final bill = s['billing'] as Map, stopped = s['stopped'] as Map;
          final p = context.palette;

          Widget amount(String title, String key, {bool mb = false}) => RowTile(
                title: title,
                value: b[key] == null
                    ? 'Not set'
                    : mb
                        ? '${b[key]} MB'
                        : Fmt.rsWhole(b[key] as num),
                chevron: true,
                onTap: () async {
                  final v = await askFor(
                      context, title, mb ? 'Megabytes' : 'Rupees',
                      number: true,
                      help: 'Enter 0 for no limit.',
                      start: b[key] == null
                          ? ''
                          : mb
                              ? '${b[key]}'
                              : '${(b[key] as num) ~/ 100}',
                      check: (t) => int.tryParse(t) == null ? 'number' : null);
                  if (v == null) return;
                  final n = int.parse(v);
                  await page.change('PUT', 'settings/budgets', {
                    key: n == 0
                        ? null
                        : mb
                            ? n
                            : n * 100
                  });
                },
              );
          Widget number(String title, String setting, String key, Map from,
                  String label,
                  {bool none = false}) =>
              RowTile(
                title: title,
                value: from[key] == null ? 'Not set' : '${from[key]}',
                chevron: true,
                onTap: () async {
                  final v = await askFor(context, title, label,
                      number: true,
                      start: '${from[key] ?? 0}',
                      help: none ? 'Enter 0 for no limit.' : null,
                      check: (t) => int.tryParse(t) == null ? 'number' : null);
                  if (v != null) {
                    await page.change('PUT', 'settings/$setting',
                        {key: none && int.parse(v) == 0 ? null : int.parse(v)});
                  }
                },
              );
          Widget percent(String title, String key) => RowTile(
                title: title,
                value: bill[key] == null
                    ? 'Not known'
                    : '${((bill[key] as num) / 100).toStringAsFixed(2)}%',
                chevron: true,
                onTap: () async {
                  final v = await askFor(context, title, 'Percent',
                      number: true,
                      help: 'It is in your contract with Cashfree.',
                      check: (t) {
                    final x = double.tryParse(t);
                    return x == null || x < 0 || x > 100 ? 'number' : null;
                  });
                  if (v != null) {
                    await page.change('PUT', 'settings/billing',
                        {key: (double.parse(v) * 100).round()});
                  }
                },
              );
          Widget hard(String title, String key, String budget) => RowTile(
                title: title,
                subtitle: stopped[key] != null
                    ? 'Stopped until next month'
                    : b[budget] == null
                        ? 'Set its limit first'
                        : null,
                subtitleColor: stopped[key] != null ? p.danger : null,
                trailing: CupertinoSwitch(
                    value: (b['hard'] as Map)[key] == true,
                    activeTrackColor: BikeColors.activeGreen,
                    onChanged: b[budget] == null
                        ? null
                        : (v) => page.change('PUT', 'settings/budgets', {
                              'hard': {key: v}
                            })),
              );

          return [
            Section(
              header: 'Spending limits',
              footer:
                  'You are warned at ${(b['marks'] as List).join(', ')} percent, here and by email.',
              children: [
                amount('Each month', 'month_paise'),
                amount('Each day', 'day_paise'),
                amount('Claude AI, each month', 'ai_month_paise'),
                amount('Google Maps, each month', 'maps_month_paise'),
                amount('Storage', 'storage_mb', mb: true),
                RowTile(
                  title: 'Warn at',
                  value: '${(b['marks'] as List).join(', ')} %',
                  chevron: true,
                  onTap: () async {
                    final v = await askFor(
                        context, 'Warn at', 'Percent, with commas',
                        start: (b['marks'] as List).join(', '),
                        check: (t) => t
                                .split(',')
                                .every((x) => int.tryParse(x.trim()) != null)
                            ? null
                            : 'number');
                    if (v != null) {
                      await page.change('PUT', 'settings/budgets', {
                        'marks': [
                          for (final x in v.split(',')) int.parse(x.trim())
                        ]
                      });
                    }
                  },
                ),
              ],
            ),
            Section(
              header: 'Stop at 100%',
              footer:
                  'Only what costs money for every use stops, until the month is over. Trips, records and signing in always go on. A provider can still bill a little more, because some of it is counted late.',
              children: [
                hard('Sufi and photo reading', 'claude', 'ai_month_paise'),
                hard('Map search and routes', 'google', 'maps_month_paise'),
              ],
            ),
            Section(
                header: 'Google Maps for free',
                footer:
                    'Google gives a part free every month. With this on nothing beyond it is asked for: My Bike stops a little earlier, and the phone opens Google Maps itself, which costs nothing. Showing the map is always free, satellite and 3D too.',
                children: [
                  RowTile(
                      title: 'Only what is free',
                      trailing: CupertinoSwitch(
                          value: b['free_only'] == true,
                          activeTrackColor: BikeColors.activeGreen,
                          onChanged: (v) => page.change(
                              'PUT', 'settings/budgets', {'free_only': v}))),
                  for (final f
                      in ((d['google_free'] as List?) ?? const []).cast<Map>())
                    RowTile(
                        title: '${f['name']}',
                        subtitle: stopped[f['metric']] != null
                            ? 'Stopped until next month'
                            : null,
                        subtitleColor:
                            stopped[f['metric']] != null ? p.danger : null,
                        value:
                            '${Fmt.count(f['units'] as num)} / ${Fmt.count(f['free'] as num)}'),
                ]),
            Section(
                header: 'For each person',
                footer: 'You yourself are not held back.',
                children: [
                  number('AI questions a day', 'limits', 'ai_per_user_day', l,
                      'How many'),
                  number('Map searches a day', 'limits', 'maps_per_user_day', l,
                      'How many',
                      none: true),
                ]),
            Section(
                header: 'Fees of the payment company',
                footer:
                    'Used to estimate them until each payment\'s own fee is known.',
                children: [
                  percent('Fee', 'gateway_fee_bps'),
                  percent('Tax on the fee', 'gateway_tax_bps'),
                ]),
          ];
        },
      );
}
