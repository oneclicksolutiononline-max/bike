import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import '../../l10n/app_localizations.dart';
import '../../state/bike_store.dart';
import '../../theme.dart';
import '../../utils.dart';
import '../../widgets/cockpit.dart';
import '../../widgets/ios_ui.dart';
import '../../widgets/shell_actions.dart';
import '../modals.dart' show showBikeSheet;
import '../trip_detail_screen.dart';
import '../../widgets/words.dart';
import '../../l10n/tongue.dart';
import '../../widgets/freshness.dart';
import '../../layout.dart';
import '../journeys.dart';
import '../../guide/guide.dart';

/// How long a trip took, short enough for a pill.
String? _tookOf(Map r) {
  final from = DateTime.tryParse('${r['start_at'] ?? ''}'),
      to = DateTime.tryParse('${r['end_at'] ?? ''}');
  if (from == null || to == null || to.isBefore(from)) return null;
  final m = (to.difference(from).inSeconds / 60).round();
  if (m < 60) return '${m < 1 ? 1 : m} min';
  return Tongue.code.value == 'en'
      ? '${m ~/ 60}h ${m % 60}m'
      : '${m ~/ 60} h ${m % 60} min';
}

/// A row for one trip: from where, to where, and what it came to.
class TripRow extends StatelessWidget {
  final BikeStore store;
  final Map<String, dynamic> ride;
  const TripRow({super.key, required this.store, required this.ride});

  /// Shorter than this is hardly a trip; it steps back behind the others.
  static const small = 500;

  @override
  Widget build(BuildContext context) {
    final p = context.palette, r = ride;
    final open = r['status'] == 'open';
    final cost = r['est_fuel_cost_paise'] as num?;
    final far = r['distance_m'] as num?;
    final slight = !open && far != null && far < small;
    final byHand = r['close_method'] == 'added_later';
    String place(String k) => '${r[k] ?? ''}'.trim();
    final from = place('start_place'), to = place('end_place');
    final both = from.isNotEmpty && to.isNotEmpty;
    final note = '${r['note'] ?? ''}';
    final small_ = TextStyle(
        fontSize: Type.small, height: 1.35, letterSpacing: -.1, color: p.muted);
    TextStyle name(bool strong) => TextStyle(
        fontSize: Type.body,
        height: 1.25,
        letterSpacing: -.3,
        fontWeight: slight
            ? FontWeight.w500
            : strong
                ? FontWeight.w600
                : FontWeight.w500,
        color: slight ? p.muted : p.text);
    final took = byHand ? null : _tookOf(r);
    final when = Wrap(
        spacing: 7,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
              byHand
                  ? 'Entered by hand'
                  : Fmt.timeSpan(r['start_at'], r['end_at']),
              style: small_),
          if (took != null) Pill(took),
        ]);
    final more = [
      // Its number stands here when the places have taken the first line.
      if (both) tr(Fmt.trip(r)),
      if ((r['ride_purpose'] ?? 'personal') != 'personal')
        tr(Fmt.purpose(r['ride_purpose'])),
      if ('${r['rider_name'] ?? ''}'.isNotEmpty) tr(Fmt.rider(r['rider_name'])),
      if (byHand && note.isNotEmpty) note,
    ].join(' · ');
    final row = Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Row(children: [
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            IntrinsicHeight(
              child: Row(children: [
                SizedBox(
                    width: 14,
                    height: double.infinity,
                    child: CustomPaint(
                        painter: _WayPainter(
                            p, slight, Directionality.of(context)))),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: both
                          ? [
                              Text(own(from),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: name(false)),
                              const SizedBox(height: 11),
                              Text(own(to),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: name(true)),
                            ]
                          : [
                              Text(Fmt.trip(r), style: name(true)),
                              if (Fmt.route(r) case final one?)
                                Text(own(one), style: small_),
                              const SizedBox(height: 9),
                              when,
                            ]),
                ),
              ]),
            ),
            if (both)
              Padding(
                  padding: const EdgeInsetsDirectional.only(start: 25, top: 7),
                  child: when),
            if (more.isNotEmpty)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 25, top: 3),
                child: Text(own(more), style: small_),
              ),
          ]),
        ),
        const SizedBox(width: 10),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 104),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                    open
                        ? 'Now'
                        : far == null
                            ? '—'
                            : '${Fmt.km(far)} km',
                    style: TextStyle(
                        fontSize: slight ? Type.body : Type.heading,
                        letterSpacing: -0.4,
                        fontWeight: slight ? FontWeight.w500 : FontWeight.w700,
                        color: open
                            ? p.accent
                            : slight
                                ? p.muted
                                : p.text,
                        fontFeatures: const [FontFeature.tabularFigures()])),
                if (cost != null && !open)
                  Text('${Fmt.rsWhole(cost)} petrol',
                      style: TextStyle(fontSize: Type.caption, color: p.muted)),
              ],
            ),
          ),
        ),
        if (!open) ...[
          const SizedBox(width: 6),
          Icon(context.onward, size: 15, color: p.muted.withValues(alpha: .6)),
        ],
      ]),
    );
    if (open) return row;
    return Semantics(
      button: true,
      child: InkWell(
          onTap: () => pushPage(
              context, Fmt.trip(r), TripDetailScreen(store: store, ride: r)),
          highlightColor: p.fill,
          child: row),
    );
  }
}

/// A dot where it began, dashes, and a pin where it ended.
class _WayPainter extends CustomPainter {
  final BikePalette p;
  final bool slight;
  final TextDirection way;
  _WayPainter(this.p, this.slight, this.way);

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width / 2;
    final grey = p.muted.withValues(alpha: .55);
    final a = Offset(x, 10), b = Offset(x, size.height - 10);
    final dash = Paint()
      ..color = p.isDark ? const Color(0xFF4A4F57) : const Color(0xFFC3C8CE)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    for (var y = a.dy + 8; y < b.dy - 9; y += 5) {
      canvas.drawLine(Offset(x, y), Offset(x, y + 1.8), dash);
    }
    canvas
      ..drawCircle(
          a,
          4,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.2
            ..color = slight ? grey : p.text)
      ..drawPath(
          Path()
            ..addOval(Rect.fromCircle(center: b.translate(0, -2), radius: 5.2))
            ..moveTo(b.dx - 4.4, b.dy + .8)
            ..lineTo(b.dx, b.dy + 7)
            ..lineTo(b.dx + 4.4, b.dy + .8)
            ..close(),
          Paint()..color = slight ? grey : BikeColors.primary)
      ..drawCircle(b.translate(0, -2), 1.9, Paint()..color = p.surface);
  }

  @override
  bool shouldRepaint(_WayPainter old) =>
      old.slight != slight || old.p.isDark != p.isDark;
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
          trailing: HeadButton(
              icon: CupertinoIcons.calendar,
              label: 'Choose a month',
              onTap: () => _pickMonth(context)),
          parts: [
            if (!store.hasFailed(DataSection.trips) &&
                store.isLoaded(DataSection.trips))
              for (final d in days) _day(context, d),
          ],
          end: store.hasMoreTrips ? _More(store: store) : null,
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
                      tint: BikeColors.primary,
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
            else
              ..._month(month),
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
            peakLabel: (i) => own(
                '${tr(Fmt.dayMonth(DateTime(first.year, first.month, i + 1)))} • ${tr('${Fmt.km(km[i] * 1000)} km')}'),
            semanticLabel: 'Distance for each day of ${Fmt.monthTitle(month)}'),
        const SizedBox(height: 16),
        FigureStrip([
          (
            value: '${n('trips')}',
            label: 'Trips',
            color: null,
            icon: Icons.route_outlined
          ),
          (
            value: '${n('days')}',
            label: 'Days ridden',
            color: null,
            icon: CupertinoIcons.calendar
          ),
          (
            value: Fmt.rsWhole(n('fuel_cost_paise')),
            label: 'Petrol cost',
            color: null,
            icon: CupertinoIcons.drop
          ),
        ]),
      ])),
      const SizedBox(height: 4),
    ];
  }

  ({Widget header, Widget body}) _day(BuildContext context,
      ({String date, List<Map<String, dynamic>> trips, num m, int n}) d) {
    final n = d.n;
    return (
      header: PartHeading(Fmt.dayTitle(d.date),
          action: Pill(
              own('${tr('$n ${n == 1 ? 'trip' : 'trips'}')} • ${tr('${Fmt.km(d.m)} km')}'),
              large: true)),
      body: Section(children: [
        for (final t in d.trips) TripRow(store: store, ride: t),
      ]),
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
