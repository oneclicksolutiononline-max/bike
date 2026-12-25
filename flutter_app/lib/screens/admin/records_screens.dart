import 'dart:convert';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import '../../api_client.dart';
import '../../l10n/tongue.dart';
import '../../layout.dart';
import '../../theme.dart';
import '../../utils.dart';
import '../../widgets/ios_ui.dart';
import '../../widgets/words.dart';
import '../plan_screens.dart' show exactRs;
import 'admin_screen.dart';
import 'people_screen.dart' show PaymentRow, auditText;

/// Every payment, refund and message of the payment company.
class PaymentsScreen extends StatefulWidget {
  final BikeApi api;
  const PaymentsScreen({super.key, required this.api});

  @override
  State<PaymentsScreen> createState() => _PaymentsScreenState();
}

class _PaymentsScreenState extends State<PaymentsScreen> {
  String _status = '';
  int _page = 0;

  @override
  Widget build(BuildContext context) => AdminLoader(
        api: widget.api,
        title: 'Payments',
        path: '/api/admin/payments?page=$_page&status=$_status',
        builder: (context, d, page) {
          final list = (d['payments'] as List).cast<Map>();
          final refunds = (d['refunds'] as List).cast<Map>();
          final events = (d['events'] as List).cast<Map>();
          return [
            AppSegmented<String>(
                options: const {
                  '': 'All',
                  'paid': 'Paid',
                  'failed': 'Failed',
                  'waiting': 'Waiting'
                },
                value: _status,
                onChanged: (v) => setState(() {
                      _status = v;
                      _page = 0;
                    })),
            const SizedBox(height: 12),
            if (list.isEmpty)
              const EmptyState(
                  icon: CupertinoIcons.creditcard,
                  title: 'No payments yet',
                  message: 'They appear here as soon as someone pays.')
            else
              Section(children: [
                for (final x in list)
                  PaymentRow(
                      x: x,
                      page: page,
                      name: [x['first_name'], x['surname']]
                              .whereType<String>()
                              .join(' ')
                              .trim()
                              .isEmpty
                          ? '${x['email'] ?? ''}'
                          : [x['first_name'], x['surname']]
                              .whereType<String>()
                              .join(' ')),
              ]),
            if (_page > 0 || d['more'] == true)
              PeriodStepper(
                  label: 'Page ${_page + 1}',
                  onPrevious: _page == 0 ? null : () => setState(() => _page--),
                  onNext:
                      d['more'] == true ? () => setState(() => _page++) : null),
            if (refunds.isNotEmpty)
              Section(header: 'Given back', children: [
                for (final r in refunds)
                  RowTile(
                      title: Fmt.date('${r['created_at']}'.split('T').first),
                      subtitle: [
                        tr(switch ('${r['status']}') {
                          'done' => 'Done',
                          'failed' => 'Refused',
                          _ => 'Waiting'
                        }),
                        if (r['note'] != null) own('${r['note']}'),
                      ].join(', '),
                      value: exactRs(r['amount_paise'] as num)),
              ]),
            if (events.isNotEmpty)
              Section(
                  header: 'Messages from Cashfree',
                  footer:
                      'Each one only says that it is time to look; what counts is what Cashfree answers when asked.',
                  children: [
                    for (final e in events)
                      RowTile(
                          title: own('${e['type']}'
                              .replaceFirst('SUBSCRIPTION_', '')
                              .replaceAll('_', ' ')
                              .toLowerCase()),
                          value: Fmt.todayRelativeTime('${e['received_at']}')),
                  ]),
          ];
        },
      );
}

/// Whether everything that My Bike stands on works.
class HealthScreen extends StatelessWidget {
  final BikeApi api;
  const HealthScreen({super.key, required this.api});

  static const _names = {
    'anthropic': 'Claude',
    'google_routes': 'Routes',
    'google_places': 'Places',
    'google_geocoding': 'Geocoding',
    'cashfree': 'Cashfree',
    'cloudflare_analytics': 'Cloudflare usage',
    'anthropic_admin': 'Claude costs',
    'resend': 'Resend',
  };

  @override
  Widget build(BuildContext context) => AdminLoader(
        api: api,
        title: 'Health',
        path: '/api/admin/health',
        builder: (context, d, page) {
          final p = context.palette;
          final hub = d['hub'] as Map? ?? const {};
          final night = hub['daily_result'] as Map?;
          Widget mark(bool ok) => Icon(
              ok
                  ? CupertinoIcons.checkmark_circle_fill
                  : CupertinoIcons.exclamationmark_circle_fill,
              size: 21,
              color: ok ? p.success : p.danger);
          return [
            Section(header: 'Server', children: [
              RowTile(
                  title: 'Accounts database',
                  subtitle: 'Answers in ${d['d1_ms']} ms',
                  trailing: mark(true)),
              RowTile(
                  title: 'Photo storage',
                  subtitle: d['r2_ms'] == null
                      ? 'Not reachable'
                      : 'Answers in ${d['r2_ms']} ms',
                  trailing: mark(d['r2_ms'] != null)),
              RowTile(title: 'Email', trailing: mark(d['email'] == true)),
              RowTile(
                  title: 'Budgets last looked at',
                  value: hub['last_review'] == null
                      ? 'Not yet'
                      : Fmt.todayRelativeTime('${hub['last_review']}')),
              RowTile(
                  title: 'Nightly check',
                  subtitle: night == null
                      ? null
                      : '${night['checked']} plans checked, ${night['reminded']} reminders sent',
                  value: hub['last_daily'] == null
                      ? 'Not yet'
                      : Fmt.date('${hub['last_daily']}')),
              RowTile(title: 'Version', value: own('${d['version']}')),
              RowTile(title: 'Database version', value: '${d['schema']}'),
            ]),
            Section(header: 'Keys', children: [
              for (final k in (d['keys'] as List).cast<Map>())
                RowTile(
                  title: _names[k['id']] ?? '${k['id']}',
                  subtitle: k['set'] != true
                      ? k['enabled'] == true
                          ? 'Not added'
                          : 'Switched off'
                      : k['error'] != null
                          ? own('${k['error']}')
                          : null,
                  subtitleColor:
                      k['set'] == true && k['error'] != null ? p.danger : null,
                  trailing: k['set'] == true
                      ? mark(k['status'] == 'connected')
                      : null,
                ),
            ]),
            Section(header: 'Waiting', children: [
              RowTile(
                  title: 'AutoPay not confirmed by the bank yet',
                  value: '${(d['waiting'] as Map)['payments']}'),
              RowTile(
                  title: 'Money on its way back',
                  value: '${(d['waiting'] as Map)['refunds']}'),
            ]),
            Section(
                footer:
                    'Tied to your Google account for good. Nobody else can become it.',
                children: [
                  RowTile(
                      title: 'You are the Super Admin since',
                      value: Fmt.date(
                          '${d['admin_since'] ?? ''}'.split('T').first)),
                ]),
          ];
        },
      );
}

/// Everything the admin did, for good.
class AuditScreen extends StatelessWidget {
  final BikeApi api;
  const AuditScreen({super.key, required this.api});

  static String _what(Object? json) {
    if (json == null) return '';
    try {
      final v = jsonDecode('$json');
      if (v is! Map) return '$v';
      return [
        for (final e in v.entries)
          if (e.value != null && e.value is! Map && e.value is! List)
            _pair('${e.key}', e.value as Object)
      ].take(6).join(', ');
    } catch (_) {
      return '';
    }
  }

  /// "amount_paise: 9900" as "amount: 99.00".
  static String _pair(String key, Object v) {
    final money = RegExp(r'_(paise|minor)$');
    final name = key.replaceFirst(money, '').replaceAll('_', ' ');
    return v is num && money.hasMatch(key)
        ? '$name: ${(v / 100).toStringAsFixed(2)}'
        : '$name: $v';
  }

  @override
  Widget build(BuildContext context) => AdminLoader(
        api: api,
        title: 'What was done here',
        path: '/api/admin/audit',
        builder: (context, d, page) {
          final list = (d['entries'] as List).cast<Map>();
          return [
            if (list.isEmpty)
              const EmptyState(
                  icon: CupertinoIcons.list_bullet,
                  title: 'Nothing yet',
                  message:
                      'Every change to plans, prices, people and bills is written down here and cannot be removed.')
            else
              Section(children: [
                for (final a in list)
                  RowTile(
                    title: auditText('${a['action']}'),
                    subtitle: own([
                      if (a['reason'] != null) '${a['reason']}',
                      _what(a['after_json']),
                    ].where((x) => x.isNotEmpty).join('\n')),
                    value: Fmt.date('${a['at']}'.split('T').first),
                    onTap: () => showCupertinoDialog<void>(
                      context: context,
                      barrierDismissible: true,
                      builder: (c) => CupertinoAlertDialog(
                        title: Text(auditText('${a['action']}')),
                        content: Text(
                            own([
                              '${a['at']}'
                                  .replaceFirst('T', ' ')
                                  .split('.')
                                  .first,
                              if (a['before_json'] != null)
                                '− ${_what(a['before_json'])}',
                              if (a['after_json'] != null)
                                '+ ${_what(a['after_json'])}',
                            ].join('\n')),
                            style: const TextStyle(fontSize: Type.small)),
                        actions: [
                          CupertinoDialogAction(
                              onPressed: () => Navigator.pop(c),
                              child: const Text('Close')),
                        ],
                      ),
                    ),
                  ),
              ]),
          ];
        },
      );
}
