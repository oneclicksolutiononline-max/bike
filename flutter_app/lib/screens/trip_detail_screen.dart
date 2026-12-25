import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import '../core/calc.dart';
import '../data/local_db.dart';
import '../services/gps_tracker.dart';
import '../services/gpx_service.dart';
import '../state/bike_store.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/cockpit.dart';
import '../widgets/ios_ui.dart';
import '../widgets/ride_map.dart';
import '../widgets/shell_actions.dart';
import '../widgets/trip_speed.dart';
import 'where_to_screen.dart' show minutesText;
import 'modals.dart' show showBikeSheet;
import 'money_forms.dart';
import 'trip_picture.dart';
import '../widgets/words.dart';
import '../l10n/tongue.dart';
import 'package:uuid/uuid.dart';
import '../layout.dart';

/// One finished trip: the route on a map, distance, time and what it cost.
class TripDetailScreen extends StatefulWidget {
  final BikeStore store;
  final Map<String, dynamic> ride;
  const TripDetailScreen({super.key, required this.store, required this.ride});

  @override
  State<TripDetailScreen> createState() => _TripDetailScreenState();
}

class _TripDetailScreenState extends State<TripDetailScreen> {
  late Map<String, dynamic> _ride = widget.ride;
  Map<String, dynamic> _detail = const {};
  List<Map<String, dynamic>> _points = const [];
  String? _error;

  String get _id => '${widget.ride['id']}';

  /// Ended offline and not yet on the server.
  bool get _waiting => _id.startsWith('lride_');

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final local = await LocalDb.ride(_id);
    final points = local == null
        ? const <Map<String, dynamic>>[]
        : await LocalDb.getGpsPoints('${local['local_id']}');
    if (mounted) setState(() => _points = points);
    if (_waiting) return;
    final r =
        await widget.store.api.get('/api/rides/$_id', cacheKey: 'ride_$_id');
    if (!mounted) return;
    setState(() {
      _error = r.ok ? null : r.error;
      if (r.ok) {
        _detail = r.data;
        _ride = Map<String, dynamic>.from(r.data['ride'] as Map);
      }
    });
  }

  List<List<({double lat, double lng})>> get _route {
    final saved = BikeCalc.wayOf(_ride).lines;
    if (saved.isNotEmpty) return saved;
    final bySegment = <int, List<({double lat, double lng})>>{};
    for (final p in _points) {
      (bySegment[(p['segment_index'] as int?) ?? 0] ??= []).add((
        lat: (p['lat'] as num).toDouble(),
        lng: (p['lng'] as num).toDouble()
      ));
    }
    return bySegment.values.toList();
  }

  Future<void> _edit() async {
    final from = TextEditingController(text: '${_ride['start_place'] ?? ''}');
    final to = TextEditingController(text: '${_ride['end_place'] ?? ''}');
    final entry = const Uuid().v4();
    final note = TextEditingController(text: '${_ride['note'] ?? ''}');
    var purpose = '${_ride['ride_purpose'] ?? 'personal'}';
    var busy = false;
    final saved = await showBikeSheet<bool>(
      context,
      'Edit trip',
      StatefulBuilder(
        builder: (ctx, setS) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppSegmented<String>(
              options: const {
                'personal': 'Personal',
                'rapido': 'Rapido',
                'other_work': 'Work',
              },
              value: purpose,
              onChanged: (v) => setS(() => purpose = v),
            ),
            const SizedBox(height: 16),
            TextField(
                controller: from,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(labelText: tr('From'))),
            const SizedBox(height: 10),
            TextField(
                controller: to,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(labelText: tr('To'))),
            const SizedBox(height: 10),
            TextField(
                controller: note,
                decoration: InputDecoration(labelText: tr('Note (optional)'))),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      setS(() => busy = true);
                      final r = await widget.store.api.send(
                          'PUT', '/api/rides/$_id/correct',
                          idemKey: entry,
                          body: {
                            'ride_purpose': purpose,
                            'start_place': from.text.trim(),
                            'end_place': to.text.trim(),
                            'note': note.text.trim(),
                            'distance_source': _ride['distance_source'],
                            'distance_m': _ride['distance_m'],
                          });
                      if (!ctx.mounted) return;
                      if (r.ok) {
                        Navigator.pop(ctx, true);
                      } else {
                        setS(() => busy = false);
                        showSnack(ctx, r.error, error: true);
                      }
                    },
              child: Text(busy ? 'Saving' : 'Save'),
            ),
          ],
        ),
      ),
    );
    if (saved != true) return;
    await widget.store.rememberPurpose(purpose);
    await _load();
    await widget.store.refresh();
  }

  Future<void> _delete() async {
    if (!await confirmDialog(context,
        title: 'Delete this trip?',
        message:
            'Its route and distance will be removed. Petrol, expenses and income stay in Transactions.',
        action: 'Delete',
        destructive: true)) {
      return;
    }
    final local = await LocalDb.ride(_id);
    final serverId = local?['server_id']?.toString() ?? (_waiting ? null : _id);
    if (serverId != null) {
      final r = await widget.store.api.send('DELETE', '/api/rides/$serverId');
      if (!mounted) return;
      if (!r.ok) {
        showSnack(context, r.error, error: true);
        return;
      }
    }
    if (local != null) await LocalDb.deleteRide('${local['local_id']}');
    if (!mounted) return;
    Navigator.pop(context);
    await widget.store.refresh();
  }

  /// Why this trip took longer or shorter than the same trip usually does.
  static String? _lesson(Map ride) {
    final u = ride['usual'];
    final sec = (ride['elapsed_sec'] as num?)?.toInt();
    if (u is! Map || u['elapsed_sec'] is! num || sec == null) return null;
    int d(String k) => ride[k] is num && u[k] is num
        ? ((ride[k] as num) - (u[k] as num)).round()
        : 0;
    final usual = (u['elapsed_sec'] as num).toInt();
    final gap = sec - usual;
    String min(int s) => minutesText(s.abs());
    final head = 'This way usually takes ${min(usual)}.';
    if (gap.abs() < 120) return '$head You were on time.';
    final stood = d('idle_sec'), far = d('distance_m');
    final longer = gap > 0;
    final why = longer
        ? stood > gap * .5
            ? 'mostly from standing still ${min(stood)} more'
            : far > 1500
                ? 'the way was ${Fmt.km(far)} km longer'
                : 'you were moving slower on the way'
        : stood < gap * .5
            ? 'you stood still ${min(stood)} less'
            : far < -1500
                ? 'the way was ${Fmt.km(-far)} km shorter'
                : 'you were moving faster on the way';
    return '$head Today it was ${min(gap)} ${longer ? 'longer' : 'quicker'}: $why.';
  }

  /// What is in the tank after the newest trip, once Home has counted it.
  (double, num)? _left(Map ride) {
    final store = widget.store;
    final km = store.rangeKm;
    final ml = store.fuelAnalytics['estimated_fuel_ml'] as num?;
    return km == null ||
            ml == null ||
            ride['id'] == null ||
            ride['bike_id'] != null && ride['bike_id'] != store.bike?['id'] ||
            store.todaysTrips.firstOrNull?['id'] != ride['id']
        ? null
        : (km, ml);
  }

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: widget.store, builder: _page);

  Widget _page(BuildContext context, Widget? _) {
    final p = context.palette;
    final ride = _ride;
    final route = _route, guesses = BikeCalc.wayOf(ride).guesses;
    final stops = (ride['stops'] as List?) ?? const [];
    final jobs = (_detail['jobs'] as List?) ?? const [];
    final expenses = (_detail['expenses'] as List?) ?? const [];
    final sec = (ride['elapsed_sec'] as num?)?.toInt();
    final moving = (ride['moving_sec'] as num?)?.toInt() ?? 0;
    final m = (ride['distance_m'] as num?) ?? 0;
    final speed = moving > 60 ? m / moving * 3.6 : null;
    final rate = ride['fuel_price_used_paise'] as num?;
    final stats = TripStats.fromJson(ride['stats']);
    final stood = sec == null ? 0 : sec - moving;

    return AppPage(
      title: Fmt.trip(ride),
      onRefresh: _load,
      trailing: _waiting
          ? null
          : Row(mainAxisSize: MainAxisSize.min, children: [
              TextButton(onPressed: _edit, child: const Text('Edit')),
              HeadButton(
                  size: 34,
                  icon: CupertinoIcons.share,
                  label: 'Share this trip',
                  onTap: () => pushPage(
                      context,
                      'Share this trip',
                      TripPictureScreen(
                          ride: ride,
                          route: [...route, ...guesses],
                          bike: widget.store.bike?['name']?.toString(),
                          onGpx: _points.isEmpty
                              ? null
                              : () => GpxService.shareRideGpx(
                                  _id,
                                  Fmt.date(ride['business_date']?.toString()),
                                  _points)))),
            ]),
      lead: (_error != null || _waiting ? 2 : 0) + (route.isEmpty ? 3 : 4),
      children: [
        if (_error != null || _waiting) ...[
          Callout(
              color: p.warning,
              icon: CupertinoIcons.arrow_2_circlepath,
              child: Text(_waiting
                  ? 'Saved on this phone. It will sync when you are online.'
                  : 'Some details could not be loaded. $_error')),
          const SizedBox(height: 16),
        ],
        HeroFigure(
            label: [
              Fmt.dayTitle(ride['business_date']?.toString()),
              if (ride['close_method'] != 'added_later')
                Fmt.timeSpan(ride['start_at'], ride['end_at']),
            ].where((x) => x.isNotEmpty).join(', '),
            value: Fmt.km2(m),
            unit: 'km',
            note: Fmt.route(ride) ?? Fmt.purpose(ride['ride_purpose'])),
        const SizedBox(height: 14),
        if (route.isNotEmpty) ...[
          RouteCard(segments: route, guesses: guesses),
          const SizedBox(height: 10),
        ],
        Panel(
          child: FigureRow([
            // Entered by hand: there is no time, only what it took.
            if (ride['close_method'] == 'added_later')
              (
                value: ride['est_fuel_ml'] == null
                    ? '—'
                    : '${Fmt.litres(ride['est_fuel_ml'] as num?)} L',
                label: 'Petrol used',
                color: null
              )
            else ...[
              (value: Fmt.duration(sec), label: 'Total time', color: null),
              (
                value: moving > 0 ? Fmt.duration(moving) : '—',
                label: 'Moving',
                color: null
              ),
            ],
            (
              value: Fmt.rsWhole(ride['est_fuel_cost_paise'] as num?),
              label: 'Petrol cost',
              color: null
            ),
          ]),
        ),
        if (((ride['gap_count'] as num?) ?? 0) > 0) const HeldBackCard(),
        TripSpeed(average: speed, stats: stats),
        if (_lesson(ride) case final text?)
          Panel(
            child: Row(children: [
              Icon(CupertinoIcons.lightbulb_fill, size: 22, color: p.warning),
              const SizedBox(width: 12),
              Expanded(
                  child: Text(text,
                      style:
                          const TextStyle(fontSize: Type.label, height: 1.4))),
            ]),
          ),
        Section(
          header: 'Details',
          footer: ride['close_method'] == 'added_later'
              ? 'Entered by hand, because the trip was not started in the app.'
              : route.isEmpty
                  ? 'No route was recorded for this trip.'
                  : null,
          children: [
            RowTile(title: 'Purpose', value: Fmt.purpose(ride['ride_purpose'])),
            if ('${ride['start_place'] ?? ''}'.isNotEmpty)
              RowTile(title: 'From', value: '${ride['start_place']}'),
            if ('${ride['end_place'] ?? ''}'.isNotEmpty)
              RowTile(title: 'To', value: '${ride['end_place']}'),
            if (ride['start_at'] != null && ride['end_at'] != null)
              RowTile(
                  title: 'Started and ended',
                  value: Fmt.timeSpan(ride['start_at'], ride['end_at'])),
            if (moving > 0 && stood > 30)
              RowTile(
                  title: 'Standing still',
                  subtitle: stats == null || stats.stops == 0
                      ? null
                      : '${stats.stops} ${stats.stops == 1 ? 'stop' : 'stops'}',
                  value: Fmt.duration(stood)),
            if (ride['est_fuel_ml'] != null)
              RowTile(
                  title: 'Petrol used',
                  subtitle: rate == null
                      ? 'Estimate'
                      : 'Estimate, at the ${Fmt.rs(rate)} per litre of that day',
                  value: '${Fmt.litres(ride['est_fuel_ml'] as num?)} L'),
            if (_left(ride) case (final double after, final num ml)?)
              RowTile(
                  title: 'Petrol left now',
                  subtitle:
                      'Before this trip it was enough for ${(after + m / 1000).round()} km',
                  value: '${Fmt.litres(ml)} L, ${after.round()} km'),
            if ('${ride['rider_name'] ?? ''}'.isNotEmpty)
              RowTile(title: 'Ridden by', value: Fmt.rider(ride['rider_name'])),
            if (((ride['gap_m'] as num?) ?? 0) > 0)
              RowTile(
                  title: 'Without location',
                  subtitle: 'Counted in a straight line; it can be more',
                  value: '${Fmt.km(ride['gap_m'] as num?)} km'),
            if (((ride['gap_count'] as num?) ?? 0) > 0)
              RowTile(title: 'GPS signal lost', value: '${ride['gap_count']}×'),
            if ('${ride['note'] ?? ''}'.isNotEmpty)
              RowTile(
                  title:
                      ride['close_method'] == 'added_later' ? 'Remark' : 'Note',
                  subtitle: own('${ride['note']}')),
          ],
        ),
        if (stops.isNotEmpty)
          Section(header: 'Stops', children: [
            for (final st in stops)
              RowTile(
                  icon: CupertinoIcons.location_solid,
                  title: '${(st as Map)['name'] ?? 'Stop'}',
                  subtitle: st['note']?.toString(),
                  value: Fmt.time(st['time']?.toString())),
          ]),
        if (jobs.isNotEmpty || expenses.isNotEmpty)
          Section(header: 'Money on this trip', children: [
            for (final j in jobs)
              RowTile(
                  icon: CupertinoIcons.briefcase_fill,
                  title: Fmt.capitalize((j as Map)['platform'] ?? 'Work'),
                  subtitle: 'Received',
                  value: Fmt.rs(j['net_receipts_paise'] as num?)),
            for (final e in expenses)
              RowTile(
                  icon: CupertinoIcons.doc_text_fill,
                  title: Fmt.capitalize((e as Map)['category']),
                  subtitle: 'Expense',
                  value: Fmt.rs(e['amount_paise'] as num?)),
          ]),
        if (!_waiting)
          Section(children: [
            RowTile(
                icon: CupertinoIcons.arrow_down_left,
                title: 'Add income from this trip',
                chevron: true,
                onTap: () =>
                    openIncomeForm(context, widget.store, rideId: _id)),
            RowTile(title: 'Delete trip', destructive: true, onTap: _delete),
          ]),
      ],
    );
  }
}

/// After a trip with holes: what on this phone holds the satellites back, and
/// where to change it. Nothing when it is not the phone.
class HeldBackCard extends StatefulWidget {
  const HeldBackCard({super.key});

  @override
  State<HeldBackCard> createState() => _HeldBackCardState();
}

class _HeldBackCardState extends State<HeldBackCard>
    with WidgetsBindingObserver {
  bool _saver = false, _limited = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _look();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _look();
  }

  Future<void> _look() async {
    final saver = await GpsTracker.saverHoldsBack();
    final limited = !await GpsTracker.batteryUnrestricted();
    if (mounted) {
      setState(() {
        _saver = saver;
        _limited = limited;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_saver && !_limited) return const SizedBox();
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('The phone held the GPS back',
              style:
                  TextStyle(fontSize: Type.body, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(
              _saver
                  ? 'Battery Saver switches the location off with the screen. Turn it off while you ride, and no part of a trip is missed.'
                  : 'Let My Bike run in the background, so no part of a trip is missed when the phone is locked.',
              style:
                  TextStyle(fontSize: Type.label, height: 1.4, color: p.muted)),
          TextButton(
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              onPressed: _saver
                  ? GpsTracker.openSaver
                  : GpsTracker.askBatteryUnrestricted,
              child: Text(_saver ? 'Open settings' : 'Allow')),
        ]),
      ),
    );
  }
}
