import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import '../../l10n/app_localizations.dart';
import '../../state/bike_store.dart';
import '../../theme.dart';
import '../../utils.dart';
import '../../widgets/cockpit.dart';
import '../../widgets/ios_ui.dart';
import '../modals.dart' show showBikeSheet;
import '../trip_detail_screen.dart';
import '../../widgets/words.dart';
import '../../l10n/tongue.dart';
import '../../widgets/freshness.dart';
import '../../layout.dart';
import '../journeys.dart';
import '../../guide/guide.dart';

/// A row for one trip, the same on Home and in Trips.
Widget tripTile(BuildContext context, BikeStore store, Map<String, dynamic> r) {
  final open = r['status'] == 'open';
  final cost = r['est_fuel_cost_paise'] as num?;
  return RowTile(
    title: Fmt.trip(r),
    subtitle: [
      if ('${r['rider_name'] ?? ''}'.isNotEmpty) Fmt.rider(r['rider_name']),
      if (Fmt.route(r) != null) Fmt.route(r)!,
      if (r['close_method'] == 'added_later' && '${r['note'] ?? ''}'.isNotEmpty)
        own('${r['note']}'),
      [
        r['close_method'] == 'added_later'
            ? tr('Entered by hand')
            : Fmt.timeSpan(r['start_at'], r['end_at']),
        if ((r['ride_purpose'] ?? 'personal') != 'personal')
          Fmt.purpose(r['ride_purpose']),
      ].join(' · '),
    ].join('\n'),
    trailing: Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
            open
                ? 'Now'
                : r['distance_m'] == null
                    ? '—'
                    : '${Fmt.km(r['distance_m'] as num)} km',
            style: TextStyle(
                fontSize: Type.heading,
                letterSpacing: -0.4,
                fontWeight: FontWeight.w700,
                color: open ? context.palette.accent : context.palette.text,
                fontFeatures: const [FontFeature.tabularFigures()])),
        if (cost != null && !open)
          Text('${Fmt.rsWhole(cost)} petrol',
              style: TextStyle(
                  fontSize: Type.caption, color: context.palette.muted)),
      ],
    ),
    chevron: !open,
    onTap: open
        ? null
        : () => pushPage(
            context, Fmt.trip(r), TripDetailScreen(store: store, ride: r)),
  );
}

class TripsTab extends StatelessWidget {
  final BikeStore store;
  final ScrollController scroll;
  const TripsTab({super.key, required this.store, required this.scroll});

  Future<void> _pickMonth(BuildContext context) async {
    final m =
        await showBikeSheet<String>(context, 'Months', _Months(store: store));
    if (m != null) store.setTripsMonth(m);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final month = store.tripsMonth;
        final days = _days();
        return AppPage(
          title: l.tabTrips,
          controller: scroll,
          onRefresh: store.refresh,
          trailing: IconButton(
              tooltip: tr('Choose a month'),
              onPressed: () => _pickMonth(context),
              icon: Icon(CupertinoIcons.calendar,
                  size: 24, color: context.palette.accent)),
          lead: 6,
          children: [
            FreshnessMark(store: store, section: DataSection.trips),
            PeriodStepper(
              label: Fmt.monthTitle(month),
              onPrevious: () => store.setTripsMonth(Fmt.shiftMonth(month, -1)),
              onNext: month.compareTo(Fmt.thisMonth()) >= 0
                  ? null
                  : () => store.setTripsMonth(Fmt.shiftMonth(month, 1)),
            ),
            const SizedBox(height: 8),
            GuideTarget(
                id: 'trips_history',
                child: Section(children: [
                  RowTile(
                      icon: Icons.commute_rounded,
                      title: 'Travel history',
                      subtitle: 'Bike, auto, bus: your whole day',
                      chevron: true,
                      onTap: () => pushPage(
                          context,
                          'Travel history',
                          JourneysScreen(
                              store: store, journeys: store.journeys))),
                ])),
            if (store.hasFailed(DataSection.trips))
              const LoadFailed()
            else if (!store.isLoaded(DataSection.trips))
              const LoadingBlock()
            else if (days.isEmpty)
              const EmptyState(
                icon: CupertinoIcons.map,
                title: 'No trips this month',
                message:
                    'Slide to start on Home. The route is recorded until you end the trip.',
              )
            else ...[
              ..._month(month),
              for (final d in days) _day(context, d),
              if (store.hasMoreTrips) _More(store: store),
            ],
          ],
        );
      },
    );
  }

  List<({String date, List<Map<String, dynamic>> trips, num m, int n})>
      _days() => [
            for (final g in store.history.cast<Map>())
              if (((g['items'] as List?) ?? const [])
                  .any((i) => (i as Map)['kind'] == 'ride'))
                (
                  date: '${g['date']}',
                  trips: [
                    for (final i in g['items'] as List)
                      if ((i as Map)['kind'] == 'ride')
                        Map<String, dynamic>.from(i)
                  ],
                  m: (g['total_distance_m'] as num?) ?? 0,
                  n: (g['trips'] as num?)?.toInt() ?? 0,
                )
          ];

  /// All days of the month, also those whose trips are not loaded yet.
  List<Widget> _month(String month) {
    final first = DateTime.parse('$month-01');
    final km =
        List<double>.filled(DateTime(first.year, first.month + 1, 0).day, 0);
    for (final d in store.tripDays.cast<Map>()) {
      final date = DateTime.tryParse('${d['date']}');
      if (date != null && date.month == first.month) {
        km[date.day - 1] += ((d['distance_m'] as num?) ?? 0) / 1000;
      }
    }
    num n(String k) => (store.tripTotals[k] as num?) ?? 0;
    return [
      Panel(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        HeroFigure(
            label: 'Distance this month',
            value: Fmt.km(n('distance_m')),
            unit: 'km'),
        const SizedBox(height: 14),
        DayStrip(
            values: km,
            semanticLabel: 'Distance for each day of ${Fmt.monthTitle(month)}'),
        const SizedBox(height: 16),
        FigureRow([
          (value: '${n('trips')}', label: 'Trips', color: null),
          (value: '${n('days')}', label: 'Days ridden', color: null),
          (
            value: Fmt.rsWhole(n('fuel_cost_paise')),
            label: 'Petrol cost',
            color: null
          ),
        ]),
      ])),
      const SizedBox(height: 4),
    ];
  }

  Widget _day(BuildContext context,
      ({String date, List<Map<String, dynamic>> trips, num m, int n}) d) {
    final n = d.n;
    return Section(
      header: Fmt.dayTitle(d.date),
      headerAction: Text('$n ${n == 1 ? 'trip' : 'trips'} · ${Fmt.km(d.m)} km',
          style: TextStyle(
              fontSize: Type.label,
              fontWeight: FontWeight.w600,
              color: context.palette.muted)),
      children: [for (final t in d.trips) tripTile(context, store, t)],
    );
  }
}

/// Every month that has trips, with its totals.
class _Months extends StatelessWidget {
  final BikeStore store;
  const _Months({required this.store});

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: store.api.get(
            '/api/trips/months?bike_id=${Uri.encodeComponent(store.bikeId ?? '')}',
            cacheKey: 'months_${store.bikeId}'),
        builder: (context, snap) {
          final r = snap.data;
          if (r == null) return const LoadingBlock();
          if (!r.ok) return LoadFailed(status: r.status, error: r.error);
          final months = (r.data['months'] as List?) ?? const [];
          if (months.isEmpty) {
            return const EmptyState(
                icon: CupertinoIcons.calendar, title: 'No trips yet');
          }
          return Section(children: [
            for (final m in months.cast<Map>())
              RowTile(
                  title: Fmt.monthTitle('${m['month']}'),
                  subtitle:
                      '${m['trips']} trips on ${m['days']} days · ${Fmt.rsWhole(m['fuel_cost_paise'] as num?)} petrol',
                  value: '${Fmt.km(m['distance_m'] as num?)} km',
                  trailing: m['month'] == store.tripsMonth
                      ? Icon(CupertinoIcons.checkmark_alt,
                          size: 20, color: context.palette.accent)
                      : null,
                  onTap: () => Navigator.pop(context, '${m['month']}')),
          ]);
        },
      );
}

/// Asks for the next trips as soon as it comes into view.
class _More extends StatefulWidget {
  final BikeStore store;
  const _More({required this.store});
  @override
  State<_More> createState() => _MoreState();
}

class _MoreState extends State<_More> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _ask());
  }

  void _ask() {
    if (mounted) widget.store.loadMoreTrips();
  }

  @override
  Widget build(BuildContext context) => widget.store.loadingTrips
      ? const LoadingBlock()
      : Center(
          child: TextButton(
              onPressed: _ask, child: const Text('Show more trips')));
}
