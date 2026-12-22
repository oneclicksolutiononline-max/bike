import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../l10n/app_localizations.dart';
import '../../services/export_service.dart';
import '../../state/bike_store.dart';
import '../../utils.dart';
import '../../widgets/bike_visuals.dart';
import '../../widgets/cockpit.dart';
import '../../widgets/ios_ui.dart';
import '../../theme.dart';
import '../modals.dart';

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
    label = (i) => 'JFMAMJJASOND'[i];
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
        trailing: IconButton(
          tooltip: l.exportReport,
          onPressed: store.report == null ? null : () => _export(context, l),
          icon: Icon(CupertinoIcons.share,
              color: store.report == null
                  ? context.palette.muted
                  : context.palette.accent,
              size: 23),
        ),
        children: [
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
        ],
      ),
    );
  }

  List<Widget> _summary(BuildContext context, Map<String, dynamic> report) {
    final p = context.palette;
    final s = (report['summary'] as Map?) ?? {};
    num? n(String k) => s[k] as num?;
    String perUnit(String k) => n(k) == null ? '—' : Fmt.rs(n(k));
    final from = DateTime.tryParse('${report['from']}');
    final to = DateTime.tryParse('${report['to']}');
    final buckets = from == null || to == null || store.reportPeriod == 'daily'
        ? null
        : reportBuckets(store.reportPeriod, from, to,
            (report['daily'] as List?) ?? const []);

    return [
      HeroFigure(
          label: 'Distance',
          value: Fmt.km(n('total_distance_m')),
          unit: 'km',
          note:
              '${n('total_rides') ?? 0} rides · Personal ${Fmt.km(n('personal_distance_m'))} · Work ${Fmt.km(n('work_distance_m'))} km'),
      if (buckets != null) ...[
        const SizedBox(height: 22),
        DistanceChart(values: buckets.values, labels: buckets.labels),
      ],
      const SizedBox(height: 26),
      FigureRow([
        (
          value: Fmt.rsWhole(n('net_earnings_paise')),
          label: 'Net earned',
          color: p.money(n('net_earnings_paise'))
        ),
        (
          value: Fmt.rsWhole(n('total_spend_paise')),
          label: 'Total spent',
          color: null
        ),
        (
          value: perUnit('earn_per_work_km_paise'),
          label: 'Per work km',
          color: null
        ),
      ]),
      const SizedBox(height: 32),
      Section(header: 'Work earnings', children: [
        RowTile(
            title: 'Gross receipts', value: Fmt.rs(n('gross_receipts_paise'))),
        RowTile(
            title: 'Platform deductions', value: Fmt.rs(n('deductions_paise'))),
        RowTile(
            title: 'Net earnings',
            subtitle: 'After fuel and direct costs',
            value: Fmt.rs(n('net_earnings_paise'))),
        RowTile(title: 'Per work km', value: perUnit('earn_per_work_km_paise')),
        RowTile(title: 'Per paid km', value: perUnit('earn_per_paid_km_paise')),
        RowTile(
            title: 'Per work hour', value: perUnit('earn_per_work_hour_paise')),
      ]),
      Section(header: 'Spending', children: [
        RowTile(
            title: 'Petrol bought',
            subtitle: '${Fmt.litres(n('total_fuel_ml'))} L',
            value: Fmt.rs(n('total_fuel_paise'))),
        RowTile(
            title: 'Petrol used on rides',
            subtitle: 'Estimate, not added to the total',
            value: Fmt.rs(n('est_fuel_used_paise'))),
        RowTile(title: 'Maintenance', value: Fmt.rs(n('total_maint_paise'))),
        RowTile(
            title: 'Ride expenses', value: Fmt.rs(n('total_ride_exp_paise'))),
        if ((n('total_doc_paise') ?? 0) > 0)
          RowTile(title: 'Documents', value: Fmt.rs(n('total_doc_paise'))),
        RowTile(title: 'Total spent', value: Fmt.rs(n('total_spend_paise'))),
      ]),
    ];
  }

  void _export(BuildContext context, AppLocalizations l) {
    final report = store.report!;
    final name = store.bike?['name']?.toString() ?? 'Bike';
    Future<void> run(BuildContext ctx,
        Future<void> Function(Map<String, dynamic>, String) export) async {
      Navigator.pop(ctx);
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
                onPressed: () => run(ctx, ExportService.shareExcel),
                child: Text(l.exportExcel)),
            const SizedBox(height: 10),
            OutlinedButton(
                onPressed: () => run(ctx, ExportService.printPdf),
                child: Text(l.exportPdf)),
            const SizedBox(height: 12),
            Text(l.privacyOmitNote,
                style: TextStyle(fontSize: 13, color: ctx.palette.muted)),
          ],
        ),
      ),
    );
  }
}
