import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:intl/intl.dart' show DateFormat;
import '../../guide/guide.dart';
import '../../l10n/app_localizations.dart';
import '../../services/export_service.dart';
import '../../state/bike_store.dart';
import '../meter.dart';
import '../../utils.dart';
import '../../widgets/bike_visuals.dart';
import '../../widgets/cockpit.dart';
import '../../widgets/ios_ui.dart';
import '../../widgets/shell_actions.dart';
import '../../theme.dart';
import '../modals.dart';
import '../month_story.dart';
import '../../widgets/words.dart';
import '../../widgets/freshness.dart';
import '../../layout.dart';
import '../plan_screens.dart' show allow;

/// Distance per bar for the chart, chosen to suit the period.
({List<double> values, List<String> labels}) reportBuckets(
    String period, DateTime from, DateTime to, List daily) {
  final days = to.difference(from).inDays + 1;
  final int count;
  final int Function(DateTime) indexOf;
  final String Function(int) label;
  if (period == 'yearly') {
    count = 12;
    indexOf = (d) => d.month - 1;
    label = (i) => DateFormat('LLLLL').format(DateTime(2026, i + 1));
  } else if (days <= 7) {
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    count = days < 1 ? 1 : days;
    indexOf = (d) => d.difference(from).inDays;
    label =
        (i) => names[DateTime(from.year, from.month, from.day + i).weekday - 1];
  } else {
    // Weeks for a month, five equal parts for a longer custom range.
    final size = days <= 35 ? 7 : (days / 5).ceil();
    count = (days / size).ceil();
    indexOf = (d) => d.difference(from).inDays ~/ size;
    label = (i) {
      final start = DateTime(from.year, from.month, from.day + i * size);
      if (days > 35) return Fmt.dayMonth(start);
      final end = (i + 1) * size > days ? days : (i + 1) * size;
      final last = DateTime(from.year, from.month, from.day + end - 1);
      return start.day == last.day
          ? '${start.day}'
          : '${start.day}–${last.day}';
    };
  }
  final values = List<double>.filled(count, 0);
  for (final raw in daily) {
    final d = DateTime.tryParse('${(raw as Map)['date']}');
    if (d == null) continue;
    final i = indexOf(d);
    if (i >= 0 && i < count) {
      values[i] += ((raw['distance_m'] as num?) ?? 0) / 1000;
    }
  }
  return (values: values, labels: List.generate(count, label));
}

/// One line of a report, with a small sign for what it is.
Widget _line(BuildContext context, IconData icon, String title, String value,
    {String? subtitle, Color? tint}) {
  final p = context.palette;
  return RowTile(
      icon: icon,
      tint: tint ??
          (p.isDark ? const Color(0xFFC9CCD2) : const Color(0xFF3A3D43)),
      tintSize: 30,
      title: title,
      subtitle: subtitle,
      value: value);
}

class ReportsTab extends StatelessWidget {
  final BikeStore store;
  final ScrollController scroll;
  const ReportsTab({super.key, required this.store, required this.scroll});

  String get _title {
    final a = store.reportAnchor;
    final r = store.reportRange;
    return switch (store.reportPeriod) {
      'daily' => Fmt.dayTitle(Fmt.ymd(a)),
      'weekly' =>
        '${Fmt.dayMonth(DateTime(a.year, a.month, a.day - 6))} – ${Fmt.dayMonth(a)}',
      'yearly' => '${a.year}',
      'range' when r != null =>
        '${Fmt.dayMonth(r.start)} – ${Fmt.date(Fmt.ymd(r.end))}',
      _ => Fmt.monthTitle(Fmt.ymd(a).substring(0, 7)),
    };
  }

  bool get _isLatest {
    final now = Fmt.todayYmd();
    final a = Fmt.ymd(store.reportAnchor);
    return switch (store.reportPeriod) {
      'yearly' => a.substring(0, 4).compareTo(now.substring(0, 4)) >= 0,
      'monthly' => a.substring(0, 7).compareTo(now.substring(0, 7)) >= 0,
      _ => a.compareTo(now) >= 0,
    };
  }

  Future<void> _pick(BuildContext context, String period) async {
    if (period != 'range') {
      store.setReport(period: period, anchor: DateTime.now());
      return;
    }
    final now = DateTime.now();
    final picked = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2020),
        lastDate: now,
        initialDateRange: store.reportRange);
    if (picked != null) store.setReport(period: 'range', range: picked);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => AppPage(
        title: l.tabReports,
        controller: scroll,
        onRefresh: store.refresh,
        trailing: HeadButton(
            icon: CupertinoIcons.share,
            label: l.exportReport,
            onTap: store.report == null ? null : () => _export(context, l)),
        lead: 7,
        children: [
          FreshnessMark(store: store, section: DataSection.reports),
          AppSegmented<String>(
            options: const {
              'daily': 'Day',
              'weekly': 'Week',
              'monthly': 'Month',
              'yearly': 'Year',
              'range': 'Custom',
            },
            value: store.reportPeriod,
            onChanged: (v) => _pick(context, v),
          ),
          const SizedBox(height: 6),
          if (store.reportPeriod == 'range')
            TextButton(
                onPressed: () => _pick(context, 'range'),
                child: Text('$_title  ·  Change'))
          else
            PeriodStepper(
              label: _title,
              onPrevious: () => store.shiftReport(-1),
              onNext: _isLatest ? null : () => store.shiftReport(1),
            ),
          const SizedBox(height: 8),
          if (store.hasFailed(DataSection.reports))
            const LoadFailed()
          else if (store.report == null)
            store.isLoaded(DataSection.reports)
                ? const EmptyState(
                    icon: CupertinoIcons.chart_bar, title: 'Nothing to report')
                : const LoadingBlock()
          else
            ..._summary(context, store.report!),
          if (store.meter?['used'] == true)
            Section(children: [
              RowTile(
                  icon: CupertinoIcons.gauge,
                  tint: BikeColors.primary,
                  title: 'Meter book',
                  subtitle: 'Start and close of every day',
                  chevron: true,
                  onTap: () => pushPage(
                      context, 'Meter book', MeterScreen(store: store))),
            ]),
        ],
      ),
    );
  }

  List<Widget> _summary(BuildContext context, Map<String, dynamic> report) {
    final p = context.palette;
    final s = (report['summary'] as Map?) ?? {};
    num? n(String k) => s[k] as num?;
    String perUnit(String k) => n(k) == null ? '—' : Fmt.rs(n(k));
    final income = n('total_income_paise') ?? 0;
    final spent = n('total_spend_paise') ?? 0;
    final jobs = (n('gross_receipts_paise') ?? 0) > 0;
    final work = report['work'] as Map?;
    final from = DateTime.tryParse('${report['from']}');
    final to = DateTime.tryParse('${report['to']}');
    final buckets = from == null || to == null || store.reportPeriod == 'daily'
        ? null
        : reportBuckets(store.reportPeriod, from, to,
            (report['daily'] as List?) ?? const []);

    return [
      Panel(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        HeroFigure(
            label: 'Distance',
            value: Fmt.km(n('total_distance_m')),
            unit: 'km',
            tags: [
              '${n('total_rides') ?? 0} ${n('total_rides') == 1 ? 'trip' : 'trips'}',
              'Personal ${Fmt.km(n('personal_distance_m'))} km',
              'Work ${Fmt.km(n('work_distance_m'))} km',
            ]),
        if (buckets != null) ...[
          const SizedBox(height: 16),
          DistanceChart(values: buckets.values, labels: buckets.labels),
        ],
      ])),
      Panel(
          child: FigureStrip([
        (
          value: Fmt.rsWhole(income),
          label: 'Income',
          color: p.money(income),
          icon: null
        ),
        (value: Fmt.rsWhole(spent), label: 'Spent', color: null, icon: null),
        (
          value: Fmt.rsWhole(income - spent),
          label: 'Balance',
          color: p.money(income - spent),
          icon: null
        ),
      ])),
      if (store.reportPeriod == 'monthly' && (n('total_distance_m') ?? 0) > 0)
        GuideTarget(
          id: 'reports_story',
          child: Section(children: [
            RowTile(
                icon: CupertinoIcons.play_fill,
                tint: BikeColors.primary,
                title: 'Story of the month',
                subtitle: 'Page by page, and as a picture to share',
                chevron: true,
                onTap: () => _story(context)),
          ]),
        ),
      const SizedBox(height: 4),
      Section(header: 'Income', children: [
        if (jobs) ...[
          _line(context, CupertinoIcons.briefcase, 'Paid jobs, before fees',
              Fmt.rs(n('gross_receipts_paise')),
              tint: p.success),
          _line(context, CupertinoIcons.percent, 'Platform fees',
              Fmt.rs(n('deductions_paise'))),
        ],
        _line(context, CupertinoIcons.arrow_down_left,
            jobs ? 'Other income' : 'Received', Fmt.rs(n('other_income_paise')),
            tint: p.success),
        _line(context, CupertinoIcons.equal, 'Total income', Fmt.rs(income)),
        // An older answer kept on this phone has no profit of its own.
        if (jobs && work == null) ...[
          RowTile(
              title: 'Kept after petrol and costs',
              value: Fmt.rs(n('net_earnings_paise'))),
          RowTile(
              title: 'Per km worked', value: perUnit('earn_per_work_km_paise')),
          RowTile(
              title: 'Per hour worked',
              value: perUnit('earn_per_work_hour_paise')),
        ],
      ]),
      if (work != null) _profit(context, work),
      Section(header: 'Spending', children: [
        _line(context, Icons.local_gas_station_outlined, 'Petrol bought',
            Fmt.rs(n('total_fuel_paise')),
            subtitle: '${Fmt.litres(n('total_fuel_ml'))} L'),
        _line(context, CupertinoIcons.drop, 'Petrol used on trips',
            Fmt.rs(n('est_fuel_used_paise')),
            subtitle: 'Estimate, not added to the total'),
        _line(context, CupertinoIcons.wrench, 'Maintenance',
            Fmt.rs(n('total_maint_paise')),
            tint: BikeColors.primary),
        _line(context, CupertinoIcons.tag, 'Other expenses',
            Fmt.rs(n('total_ride_exp_paise'))),
        if ((n('total_doc_paise') ?? 0) > 0)
          _line(context, CupertinoIcons.doc_text, 'Documents',
              Fmt.rs(n('total_doc_paise'))),
        _line(context, CupertinoIcons.equal, 'Total spent',
            Fmt.rs(n('total_spend_paise'))),
      ]),
    ];
  }

  Future<void> _story(BuildContext context) async {
    final s = await MonthStory.load(
        store, Fmt.ymd(store.reportAnchor).substring(0, 7));
    if (!context.mounted) return;
    s == null
        ? showSnack(
            context, 'That did not work. Check the internet and try again.',
            error: true)
        : await openStory(context, s);
  }

  /// What paid work left, and when it pays best.
  Widget _profit(BuildContext context, Map w) {
    num? n(String k) => w[k] as num?;
    String rate(String k) => n(k) == null ? '—' : Fmt.rsWhole(n(k));
    final real = n('real_paise') ?? 0, wear = n('wear_paise') ?? 0;
    final missing = (n('days_without_trip') ?? 0).toInt();
    final slots = ((w['slots'] as List?) ?? const []).cast<Map>();
    String name(Object? slot) => switch (slot) {
          'morning' => 'Morning, 5 to 11',
          'afternoon' => 'Afternoon, 11 to 4',
          'evening' => 'Evening, 4 to 9',
          _ => 'Night, 9 to 5',
        };
    return Section(
      header: 'What your work really left',
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
          child: FigureStrip([
            (
              value: Fmt.rsWhole(real),
              label: 'Real profit',
              color: context.palette.money(real),
              icon: null
            ),
            (
              value: rate('per_hour_paise'),
              label: 'an hour',
              color: null,
              icon: null
            ),
            (
              value: rate('per_km_paise'),
              label: 'a km',
              color: null,
              icon: null
            ),
          ]),
        ),
        _line(context, CupertinoIcons.arrow_down_left, 'Received',
            Fmt.rs(n('received_paise')),
            tint: context.palette.success),
        _line(context, Icons.local_gas_station_outlined, 'Petrol on work trips',
            '− ${Fmt.rs(n('petrol_paise'))}'),
        if (wear > 0)
          _line(context, CupertinoIcons.wrench, 'Wear of the bike',
              '− ${Fmt.rs(wear)}',
              subtitle: 'From what service has cost so far',
              tint: BikeColors.primary),
        if ((n('costs_paise') ?? 0) > 0)
          _line(context, CupertinoIcons.tag, 'Toll, parking and other',
              '− ${Fmt.rs(n('costs_paise'))}'),
        for (final s in slots)
          if (s['per_hour_paise'] != null)
            _line(
                context,
                s['slot'] == w['best_slot']
                    ? CupertinoIcons.star_fill
                    : CupertinoIcons.clock,
                name(s['slot']),
                '${Fmt.rsWhole(s['per_hour_paise'] as num)} an hour',
                subtitle:
                    s['slot'] == w['best_slot'] ? 'Pays best for you' : null,
                tint: s['slot'] == w['best_slot'] ? BikeColors.primary : null),
        if (missing > 0)
          InfoStrip(missing == 1
              ? 'On 1 day no work trip was recorded. Its petrol is not taken off.'
              : 'On $missing days no work trip was recorded. Their petrol is not taken off.'),
      ],
    );
  }

  void _export(BuildContext context, AppLocalizations l) {
    final report = store.report!;
    final name = store.bike?['name']?.toString() ?? 'Bike';
    Future<void> run(BuildContext ctx, String feature,
        Future<void> Function(Map<String, dynamic>, String) export) async {
      Navigator.pop(ctx);
      if (!await allow(context, store.plans, feature)) return;
      try {
        await export(report, name);
      } catch (e) {
        if (context.mounted) {
          showSnack(context, 'Could not create the file.', error: true);
        }
      }
    }

    showBikeSheet(
      context,
      l.exportReport,
      Builder(
        builder: (ctx) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FilledButton(
                onPressed: () => run(ctx, 'excel', ExportService.shareExcel),
                child: Text(l.exportExcel)),
            const SizedBox(height: 10),
            OutlinedButton(
                onPressed: () => run(ctx, 'pdf', ExportService.printPdf),
                child: Text(l.exportPdf)),
            const SizedBox(height: 12),
            Text(l.privacyOmitNote,
                style: TextStyle(
                    fontSize: Type.caption, color: ctx.palette.muted)),
          ],
        ),
      ),
    );
  }
}
