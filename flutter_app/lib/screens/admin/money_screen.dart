import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import '../../api_client.dart';
import '../../layout.dart';
import '../../l10n/tongue.dart';
import '../../services/money_export.dart';
import '../../theme.dart';
import '../../utils.dart';
import '../../widgets/charts.dart';
import '../../widgets/cockpit.dart';
import '../../widgets/ios_ui.dart';
import '../../widgets/words.dart';
import 'admin_screen.dart';

/// The services always in this order, so that each keeps its colour.
const serviceOrder = [
  'cloudflare',
  'google',
  'claude',
  'email',
  'payments',
  'domain',
  'other'
];

enum _Span { day, week, month, year, custom }

/// Days added up to weeks or months, so that a year is still readable.
class MoneyDays {
  final List<String> keys;
  final List<String> labels;
  final List<List<String>> days;
  const MoneyDays._(this.keys, this.labels, this.days);

  factory MoneyDays.of(Iterable<String> all) {
    final list = all.toList()..sort();
    if (list.length <= 45) {
      return MoneyDays._(list, [
        for (final d in list) Fmt.dayMonth(DateTime.parse(d))
      ], [
        for (final d in list) [d]
      ]);
    }
    final months = <String, List<String>>{};
    for (final d in list) {
      (months[d.substring(0, 7)] ??= []).add(d);
    }
    return MoneyDays._(
        months.keys.toList(),
        [for (final m in months.keys) Fmt.monthTitle(m)],
        months.values.toList());
  }

  List<double> sum(num Function(String day) of) =>
      [for (final g in days) g.fold<double>(0, (a, d) => a + of(d).toDouble())];
}

/// Income, costs and what is left, for any days.
class MoneyScreen extends StatefulWidget {
  final BikeApi api;
  const MoneyScreen({super.key, required this.api});

  @override
  State<MoneyScreen> createState() => _MoneyScreenState();
}

class _MoneyScreenState extends State<MoneyScreen> {
  _Span _span = _Span.month;
  DateTime _at = DateTime.now();
  DateTimeRange? _range;
  Map<String, dynamic>? _last;

  (DateTime, DateTime) get _days {
    final t = DateTime(_at.year, _at.month, _at.day);
    return switch (_span) {
      _Span.day => (t, t),
      _Span.week => (DateTime(t.year, t.month, t.day - 6), t),
      _Span.month => (
          DateTime(t.year, t.month),
          DateTime(t.year, t.month + 1, 0)
        ),
      _Span.year => (DateTime(t.year), DateTime(t.year, 12, 31)),
      _Span.custom => (_range!.start, _range!.end),
    };
  }

  void _move(int by) => setState(() => _at = switch (_span) {
        _Span.day => DateTime(_at.year, _at.month, _at.day + by),
        _Span.week => DateTime(_at.year, _at.month, _at.day + 7 * by),
        _Span.month => DateTime(_at.year, _at.month + by),
        _ => DateTime(_at.year + by),
      });

  Future<void> _pick(_Span s) async {
    if (s == _Span.custom) {
      final now = DateTime.now();
      final r = await showDateRangePicker(
          context: context,
          firstDate: DateTime(2026),
          lastDate: now,
          initialDateRange: _range);
      if (r == null || r.duration.inDays > 700) return;
      _range = r;
    }
    setState(() {
      _span = s;
      _at = DateTime.now();
    });
  }

  String get _title {
    final (a, b) = _days;
    return switch (_span) {
      _Span.day => Fmt.dayTitle(Fmt.ymd(a)),
      _Span.month => Fmt.monthTitle(Fmt.ymd(a).substring(0, 7)),
      _Span.year => '${a.year}',
      _ => '${Fmt.dayMonth(a)} – ${Fmt.date(Fmt.ymd(b))}',
    };
  }

  @override
  Widget build(BuildContext context) {
    final (a, b) = _days;
    final latest = !b.isBefore(DateTime(
        DateTime.now().year, DateTime.now().month, DateTime.now().day));
    return AdminLoader(
      api: widget.api,
      title: 'Income and costs',
      path: '/api/admin/money?from=${Fmt.ymd(a)}&to=${Fmt.ymd(b)}',
      live: true,
      lead: 7,
      trailing: PopupMenuButton<bool>(
        tooltip: tr('Export'),
        icon:
            Icon(CupertinoIcons.share, size: 22, color: context.palette.accent),
        onSelected: (excel) {
          final d = _last;
          if (d == null) return;
          excel ? MoneyExport.excel(d, _title) : MoneyExport.pdf(d, _title);
        },
        itemBuilder: (_) => const [
          PopupMenuItem(value: false, child: Text('PDF')),
          PopupMenuItem(value: true, child: Text('Excel')),
        ],
      ),
      builder: (context, d, page) {
        _last = d;
        final p = context.palette;
        final cost = d['cost'] as Map, income = d['income'] as Map;
        final profit = d['profit'] as Map, people = d['people'] as Map;
        final needs = (cost['needs_rate'] as List).isNotEmpty;
        final net = income['net'] as num;
        return [
          AppSegmented<_Span>(options: const {
            _Span.day: 'Day',
            _Span.week: 'Week',
            _Span.month: 'Month',
            _Span.year: 'Year',
            _Span.custom: 'Custom',
          }, value: _span, onChanged: _pick),
          const SizedBox(height: 6),
          _span == _Span.custom
              ? TextButton(
                  onPressed: () => _pick(_Span.custom),
                  child: Text('$_title  ·  Change'))
              : PeriodStepper(
                  label: _title,
                  onPrevious: () => _move(-1),
                  onNext: latest ? null : () => _move(1)),
          const SizedBox(height: 6),
          Panel(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  HeroFigure(
                      label: 'Costs',
                      value: Fmt.rsWhole(cost['best'] as num),
                      note: needs
                          ? 'Enter the dollar rate in Costs and bills'
                          : null),
                  const SizedBox(height: 12),
                  FigureRow([
                    (
                      value: Fmt.rsWhole(cost['confirmed'] as num),
                      label: 'Confirmed by bills',
                      color: null
                    ),
                    (
                      value: Fmt.rsWhole(cost['pending'] as num),
                      label: 'Only estimated',
                      color: null
                    ),
                  ]),
                ]),
          ),
          Panel(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FigureRow([
                    (
                      value: Fmt.rsWhole(income['revenue'] as num),
                      label: 'Income',
                      color: null
                    ),
                    (
                      value: Fmt.rsWhole(income['refunds'] as num),
                      label: 'Given back',
                      color: null
                    ),
                    (
                      value: Fmt.rsWhole(income['fees'] as num),
                      label: 'Payment fees',
                      color: null
                    ),
                  ]),
                  const SizedBox(height: 14),
                  FigureRow([
                    (
                      value: Fmt.rsWhole(profit['estimated'] as num),
                      label: 'Profit, estimated',
                      color: p.money(profit['estimated'] as num)
                    ),
                    (
                      value: profit['confirmed'] == null
                          ? 'Not yet'
                          : Fmt.rsWhole(profit['confirmed'] as num),
                      label: 'Profit, confirmed',
                      color: p.money(profit['confirmed'] as num?)
                    ),
                    (
                      value: net <= 0
                          ? '—'
                          : '${((profit['margin'] as num) * 100).round()}%',
                      label: 'Margin',
                      color: null
                    ),
                  ]),
                  if ((income['fees_unknown_on'] as num) > 0) ...[
                    const SizedBox(height: 12),
                    Text(
                        'The payment fee is not known yet. Enter it in Limits and warnings.',
                        style: TextStyle(
                            fontSize: Type.small,
                            height: 1.35,
                            color: p.warning)),
                  ],
                ]),
          ),
          Panel(
            child: FigureRow([
              (
                value: people['cost_per_active'] == null
                    ? '—'
                    : Fmt.rs(people['cost_per_active'] as num),
                label: 'Cost per active person',
                color: null
              ),
              (
                value: people['cost_per_paid'] == null
                    ? '—'
                    : Fmt.rs(people['cost_per_paid'] as num),
                label: 'Cost per paying person',
                color: null
              ),
            ]),
          ),
          ..._charts(context, d),
          _services(context, d),
          if ((cost['unpriced'] as List).isNotEmpty)
            Section(
                header: 'Used, but without a price',
                footer: 'These are not in the sums. Add a price for them.',
                children: [
                  for (final m in cost['unpriced'] as List)
                    RowTile(title: own('$m')),
                ]),
        ];
      },
    );
  }

  List<Widget> _charts(BuildContext context, Map d) {
    final dark = context.palette.isDark;
    final days = (d['days'] as Map).cast<String, dynamic>();
    final today = '${d['today']}';
    // Days to come say nothing.
    final x = MoneyDays.of(days.keys.where((k) => k.compareTo(today) <= 0));
    if (x.keys.isEmpty) return const [];
    final names = d['services'] as Map;
    num best(String day, String s) {
      final c = ((days[day] as Map)['services'] as Map)[s] as Map?;
      return c == null
          ? 0
          : (c['confirmed'] as num) +
              (c['billed'] == true ? 0 : c['estimate'] as num);
    }

    num all(String day) =>
        serviceOrder.fold<num>(0, (a, s) => a + best(day, s));
    num of(String day, String k) => ((days[day] as Map)[k] as num?) ?? 0;
    String rs(double v) => Fmt.rsWhole(v);
    String count(double v) => Fmt.count(v);
    final metrics = (d['metrics'] as List).cast<Map>();
    num units(String day, bool Function(String) which) => metrics
        .where((m) => which('${m['metric']}'))
        .fold<num>(0, (a, m) => a + (((m['days'] as Map)[day] as num?) ?? 0));
    final storage = {
      for (final s in (d['storage'] as List).cast<Map>()) '${s['day']}': s
    };
    final total = (d['people'] as Map)['total'] as num;
    // How many there were on each day, counted back from now.
    final joined = x.sum((k) => of(k, 'joined'));
    final people = List<double>.filled(joined.length, 1);
    var then = total.toDouble();
    for (var i = joined.length - 1; i >= 0; i--) {
      people[i] = then < 1 ? 1 : then;
      then -= joined[i];
    }
    Widget panel(Widget c) => Panel(child: c);
    return [
      panel(TimeChart(
          title: 'Costs by service',
          labels: x.labels,
          format: rs,
          series: [
            for (final (i, s) in serviceOrder.indexed)
              ChartSeries('${names[s]}', seriesColor(i, dark),
                  x.sum((k) => best(k, s))),
          ])),
      panel(TimeChart(
          title: 'Income and costs',
          kind: ChartKind.lines,
          labels: x.labels,
          format: rs,
          series: [
            ChartSeries(
                'Income',
                seriesColor(5, dark),
                x.sum((k) =>
                    of(k, 'revenue') - of(k, 'refunds') - of(k, 'fees'))),
            ChartSeries('Costs', seriesColor(1, dark), x.sum(all)),
          ])),
      panel(TimeChart(
          title: 'Profit, estimated',
          kind: ChartKind.lines,
          labels: x.labels,
          format: rs,
          series: [
            ChartSeries(
                'Profit',
                seriesColor(0, dark),
                x.sum((k) =>
                    of(k, 'revenue') -
                    of(k, 'refunds') -
                    of(k, 'fees') -
                    all(k))),
          ])),
      panel(TimeChart(
          title: 'New people',
          labels: x.labels,
          format: count,
          series: [
            ChartSeries(
                'Joined', seriesColor(0, dark), x.sum((k) => of(k, 'joined'))),
            ChartSeries('First payment', seriesColor(1, dark),
                x.sum((k) => of(k, 'first_paid'))),
          ])),
      panel(TimeChart(
          title: 'Claude tokens',
          labels: x.labels,
          format: count,
          series: [
            for (final (i, (n, start)) in const [
              ('Read', 'claude.in'),
              ('Written', 'claude.out'),
              ('From the cache', 'claude.cache')
            ].indexed)
              ChartSeries(n, seriesColor(i, dark),
                  x.sum((k) => units(k, (m) => m.startsWith(start)))),
          ])),
      panel(TimeChart(
          title: 'Google Maps requests',
          labels: x.labels,
          format: count,
          series: [
            for (final (i, (n, start)) in const [
              ('Routes', 'google.routes'),
              ('Places', 'google.places'),
              ('Addresses', 'google.geocode'),
              ('Directions', 'google.navigation')
            ].indexed)
              ChartSeries(n, seriesColor(i, dark),
                  x.sum((k) => units(k, (m) => m.startsWith(start)))),
          ])),
      panel(TimeChart(
          title: 'Storage',
          kind: ChartKind.lines,
          labels: x.labels,
          format: (v) => Fmt.bytesHuman(v.round()),
          series: [
            for (final (i, (n, key)) in const [
              ('Records', 'db_bytes'),
              ('Photos and routes', 'media_bytes')
            ].indexed)
              ChartSeries(n, seriesColor(i, dark), _carried(x, storage, key)),
          ])),
      if (total > 0)
        panel(TimeChart(
            title: 'Cost per person',
            kind: ChartKind.lines,
            labels: x.labels,
            format: (v) => Fmt.rs(v),
            series: [
              ChartSeries('Cost per person', seriesColor(0, dark),
                  [for (final (i, c) in x.sum(all).indexed) c / people[i]]),
            ])),
    ];
  }

  /// A day nobody looked at is like the one before.
  static List<double> _carried(
      MoneyDays x, Map<String, Map> storage, String key) {
    var last = 0.0;
    return [
      for (final g in x.days)
        () {
          for (final d in g) {
            final s = storage[d];
            if (s != null) last = (s[key] as num).toDouble();
          }
          return last;
        }()
    ];
  }

  Widget _services(BuildContext context, Map d) {
    final p = context.palette;
    final by = (d['cost'] as Map)['services'] as Map;
    final names = d['services'] as Map;
    return Section(header: 'By service', children: [
      for (final (i, s) in serviceOrder.indexed)
        if (by[s] != null)
          RowTile(
            title: '${names[s]}',
            subtitle: (by[s] as Map)['pending'] == 0
                ? 'Confirmed by bills'
                : 'Estimated: ${Fmt.rs((by[s] as Map)['pending'] as num)}',
            value: Fmt.rs((by[s] as Map)['best'] as num),
            chevron: true,
            trailing: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                    color: seriesColor(i, p.isDark),
                    borderRadius: BorderRadius.circular(3))),
            onTap: () => pushPage(
                context,
                '${names[s]}',
                ServiceScreen(
                    service: s, name: '${names[s]}', data: d, title: _title)),
          ),
    ]);
  }
}

/// What a service's costs are made of.
class ServiceScreen extends StatelessWidget {
  final String service, name, title;
  final Map data;
  const ServiceScreen(
      {super.key,
      required this.service,
      required this.name,
      required this.data,
      required this.title});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final cost = data['cost'] as Map;
    final sum = (cost['services'] as Map)[service] as Map? ?? const {};
    final diff = (cost['difference'] as Map)[service] as Map?;
    final others = (cost['unallocated'] as Map)[service] as num?;
    final sync = (data['sync'] as List)
        .cast<Map>()
        .where((s) => s['provider'] == service)
        .firstOrNull;
    final metrics = [
      for (final m in (data['metrics'] as List).cast<Map>())
        if (m['service'] == service) m
    ];
    final activity = service == 'claude' || service == 'google'
        ? (data['activity'] as Map).entries.where((e) =>
            '${e.key}'.startsWith(service == 'claude' ? 'ai.' : 'google.'))
        : const <MapEntry>[];
    return AppPage(title: name, children: [
      Panel(
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          HeroFigure(label: title, value: Fmt.rs((sum['best'] as num?) ?? 0)),
          const SizedBox(height: 12),
          FigureRow([
            (
              value: Fmt.rs((sum['confirmed'] as num?) ?? 0),
              label: 'Confirmed by bills',
              color: null
            ),
            (
              value: Fmt.rs((sum['pending'] as num?) ?? 0),
              label: 'Only estimated',
              color: null
            ),
          ]),
        ]),
      ),
      if (diff != null || others != null || sync != null)
        Section(header: 'Bills', children: [
          if (diff != null) ...[
            RowTile(title: 'Billed', value: Fmt.rs(diff['billed'] as num)),
            RowTile(
                title: 'We had estimated',
                value: Fmt.rs(diff['estimate'] as num)),
            RowTile(
                title: 'Difference',
                value: Fmt.rs(
                    (diff['billed'] as num) - (diff['estimate'] as num))),
          ],
          if (others != null)
            RowTile(
                title: 'For other projects',
                subtitle: 'On the same bill, not counted here',
                value: Fmt.rs(others)),
          if (sync != null)
            RowTile(
                title: 'Asked the provider',
                subtitle: sync['error'] == null
                    ? 'Complete until ${Fmt.date('${sync['complete_until'] ?? ''}')}'
                    : own('${sync['error']}'),
                subtitleColor: sync['error'] == null ? null : p.danger,
                value: Fmt.todayRelativeTime('${sync['last_ok_at'] ?? ''}')),
        ]),
      if (metrics.isNotEmpty)
        Section(
            header: 'What was used',
            footer:
                'Free units are for the whole month and for everything on the same account.',
            children: [
              for (final m in metrics)
                RowTile(
                  title: '${m['name']}',
                  subtitle: [
                    '${Fmt.count(m['units'] as num)} ${m['unit']}',
                    if ((m['free'] as num? ?? 0) > 0)
                      'Free left: ${Fmt.count(m['free_left'] as num)}',
                    if (m['measured_by'] == 'provider')
                      'Measured by the provider',
                  ].map(tr).join(', '),
                  value: m['price'] == null
                      ? 'No price'
                      : Fmt.rs(m['paise'] as num),
                ),
            ]),
      if (activity.isNotEmpty)
        Section(header: 'How often', children: [
          for (final e in activity)
            RowTile(
                title: '${(e.value as Map)['name']}',
                value: Fmt.count((e.value as Map)['units'] as num)),
        ]),
    ]);
  }
}
