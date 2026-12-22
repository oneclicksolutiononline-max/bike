import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import '../../core/calc.dart';
import '../../l10n/app_localizations.dart';
import '../../services/gps_tracker.dart';
import '../../services/gps_warmup.dart';
import '../../services/maps_service.dart';
import '../../state/account.dart';
import '../../state/bike_store.dart';
import '../../theme.dart';
import '../../utils.dart';
import '../../widgets/bike_hero.dart';
import '../../widgets/cockpit.dart';
import '../../widgets/ios_ui.dart';
import '../../widgets/motion.dart';
import '../../widgets/ride_map.dart';
import '../garage_screens.dart';
import '../garage_sheets.dart';
import '../modals.dart';
import '../ride_actions.dart';
import '../riding_view.dart';
import '../route_screen.dart';
import '../search_screen.dart';
import '../where_to_screen.dart';

/// The bike while parked; the live map while riding.
class HomeTab extends StatefulWidget {
  final BikeStore store;
  final GpsTracker gps;
  final RideActions actions;
  final Account account;
  final ValueChanged<int> goTo;
  final ScrollController scroll;
  const HomeTab({
    super.key,
    required this.store,
    required this.gps,
    required this.actions,
    required this.account,
    required this.goTo,
    required this.scroll,
  });

  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<HomeTab> {
  BikeStore get store => widget.store;

  /// Route of the newest trip, for the map card.
  String? _routeOf;
  List<List<GeoPoint>> _route = const [];
  GeoPoint? _here;
  bool _soFar = false;
  Position? _at;
  List<Place> _usual = const [];

  @override
  void initState() {
    super.initState();
    store.addListener(_loadRoute);
    GpsWarmup.position.addListener(_placed);
    _loadRoute();
    if (_routeOf == null) unawaited(_findPhone());
  }

  @override
  void dispose() {
    store.removeListener(_loadRoute);
    GpsWarmup.position.removeListener(_placed);
    super.dispose();
  }

  Map<String, dynamic>? get _lastTrip {
    for (final g in store.history) {
      for (final i in ((g as Map)['items'] as List?) ?? const []) {
        if ((i as Map)['kind'] == 'ride' && i['status'] != 'open') {
          return Map<String, dynamic>.from(i);
        }
      }
    }
    return null;
  }

  void _loadRoute() {
    final id = _lastTrip?['id']?.toString();
    if (id == null || id == _routeOf) return;
    _routeOf = id;
    unawaited(_findPhone());
    unawaited(() async {
      final r = await store.api.get('/api/rides/$id', cacheKey: 'ride_$id');
      final line = '${(r.data['ride'] as Map?)?['track_polyline'] ?? ''}';
      if (!mounted || _routeOf != id) return;
      setState(() => _route = [
            for (final s in line.split(' '))
              if (s.isNotEmpty) BikeCalc.decodePolyline(s)
          ]);
    }());
  }

  /// The first good position replaces the phone's last known one.
  void _placed() {
    final p = GpsWarmup.fresh;
    if (p == null) return;
    final moved = _at == null ||
        Geolocator.distanceBetween(
                _at!.latitude, _at!.longitude, p.latitude, p.longitude) >
            150;
    if (!moved) return;
    _at = p;
    unawaited(_findPhone());
  }

  /// Only when location is already allowed; Home itself never asks.
  Future<void> _findPhone() async {
    try {
      final ok = await Geolocator.checkPermission();
      final at =
          ok != LocationPermission.whileInUse && ok != LocationPermission.always
              ? null
              : GpsWarmup.fresh ?? await Geolocator.getLastKnownPosition();
      if (at != null && mounted) {
        setState(() {
          _at = at;
          _here = (lat: at.latitude, lng: at.longitude);
        });
      }
    } catch (_) {
    } finally {
      final usual = await MapsService.usual(store.api, _at);
      if (mounted) setState(() => _usual = usual);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([store, widget.gps]),
        builder: (context, _) {
          final riding = store.dash != null &&
              store.bike != null &&
              widget.actions.rideInProgress;
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: context.palette.isDark || store.bike?['photo_key'] != null
                ? SystemUiOverlayStyle.light
                : SystemUiOverlayStyle.dark,
            child: Scaffold(
              body: AnimatedSwitcher(
                duration: const Duration(milliseconds: 520),
                switchInCurve: Curves.easeOutCubic,
                transitionBuilder: (child, t) => FadeTransition(
                    opacity: t,
                    child: ScaleTransition(
                        scale: Tween(begin: 1.06, end: 1.0).animate(t),
                        child: child)),
                child: riding
                    ? RidingView(
                        key: const ValueKey('riding'),
                        store: store,
                        gps: widget.gps,
                        actions: widget.actions)
                    : _page(context),
              ),
            ),
          );
        },
      );

  Widget _page(BuildContext context) => CustomScrollView(
        key: const ValueKey('parked'),
        controller: widget.scroll,
        physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics()),
        slivers: [
          CupertinoSliverRefreshControl(onRefresh: store.refresh),
          SliverPadding(
            padding: EdgeInsets.only(
                bottom: MediaQuery.paddingOf(context).bottom + 8),
            sliver: SliverList.list(children: _body(context)),
          ),
        ],
      );

  Widget _header(BuildContext context) => Builder(builder: (context) {
        final p = context.palette;
        final name = store.bike?['name']?.toString() ?? 'My Bike';
        return SizedBox(
          height: 56,
          child: Row(children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Semantics(
                  button: store.bike != null,
                  label: '$name. Switch bike',
                  excludeSemantics: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: store.bike == null
                        ? null
                        : () => pushPage(
                            context, 'Vehicles', VehiclesScreen(store: store)),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(4, 10, 0, 10),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Flexible(
                          child: Text(name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 23,
                                  letterSpacing: -0.7,
                                  fontWeight: FontWeight.w700,
                                  color: p.text)),
                        ),
                        const SizedBox(width: 5),
                        Icon(CupertinoIcons.chevron_down,
                            size: 16, color: p.text),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
            _LiveStatus(store: store),
            const SizedBox(width: 4),
            _round(
                context,
                CupertinoIcons.search,
                'Search',
                () => openSearch(context,
                    store: store,
                    actions: widget.actions,
                    account: widget.account,
                    goTo: widget.goTo)),
            const SizedBox(width: 8),
            Badge(
              isLabelVisible: store.alerts.isNotEmpty,
              backgroundColor: BikeColors.danger,
              textColor: Colors.white,
              offset: const Offset(-1, 0),
              label: Text('${store.alerts.length}'),
              child: _round(
                  context,
                  CupertinoIcons.bell,
                  'Alerts',
                  () =>
                      pushPage(context, 'Alerts', AlertsScreen(store: store))),
            ),
          ]),
        );
      });

  Widget _round(
          BuildContext context, IconData icon, String label, VoidCallback go) =>
      Material(
        color: context.palette.glass,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: IconButton(
            tooltip: label,
            constraints: const BoxConstraints.tightFor(width: 44, height: 44),
            onPressed: go,
            icon: Icon(icon, size: 21, color: context.palette.text)),
      );

  List<Widget> _body(BuildContext context) {
    final l = AppLocalizations.of(context);
    Widget inset(List<Widget> children) => Padding(
          padding:
              EdgeInsets.fromLTRB(12, MediaQuery.paddingOf(context).top, 12, 0),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [_header(context), ...children]),
        );
    if (store.dash == null) {
      return [
        inset(store.hasFailed(DataSection.home)
            ? [
                const EmptyState(
                  icon: CupertinoIcons.wifi_slash,
                  title: 'Cannot load your bike',
                  message: 'Check the internet connection and try again.',
                ),
                FilledButton(onPressed: store.refresh, child: Text(l.retry)),
              ]
            : const [LoadingBlock()])
      ];
    }
    final bike = store.bike;
    final dash = store.dash!;
    if (bike == null) {
      return [
        BikeHero(
          api: store.api,
          header: _header(context),
          todayM: 0,
          action: FilledButton(
            onPressed: () =>
                openBikeSheet(context, store.api, onSaved: store.refresh),
            child: Text(l.addBikeBtn),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          child: Panel(
              child: Text(l.addBikeSub,
                  style: TextStyle(
                      fontSize: 16,
                      height: 1.4,
                      color: context.palette.muted))),
        ),
      ];
    }
    final fa = store.fuelAnalytics;
    final pct = (fa['estimated_fuel_percent'] as num?)?.toDouble();
    final cards = [
      _whereTo(context),
      _map(context),
      _next(context, l),
      _money(context),
    ];
    return [
      BikeHero(
        api: store.api,
        photoKey: bike['photo_key']?.toString(),
        rangeKm: store.rangeKm,
        fuelMl: fa['estimated_fuel_ml'] as num?,
        fuelFraction: pct == null ? null : pct / 100,
        odoM: store.currentOdoM,
        todayM: dash['today_completed_m'] as num?,
        header: _header(context),
        onTapBike: () => openBikeSheet(context, store.api,
            existing: bike, onSaved: store.refresh),
        action: Column(children: [
          SlideAction(
              label: 'Slide to start trip',
              onDone: () => widget.actions.startTrip(context)),
          const _GpsLine(),
        ]),
      ),
      const SizedBox(height: 10),
      for (final (i, c) in cards.indexed)
        Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Reveal(index: i + 3, child: c)),
    ];
  }

  // ---------- Where to? ----------
  Widget _whereTo(BuildContext context) {
    final p = context.palette;
    final best = _usual.where((x) => x.usualNow).firstOrNull;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(children: [
        Pressable(
          onTap: () => widget.actions.whereTo(context),
          child: Panel(
            margin: EdgeInsets.zero,
            padding: const EdgeInsets.fromLTRB(16, 15, 14, 15),
            child: Row(children: [
              Icon(CupertinoIcons.search, size: 22, color: p.text),
              const SizedBox(width: 12),
              const Expanded(
                child: Text('Where to?',
                    style: TextStyle(
                        fontSize: 19,
                        letterSpacing: -.4,
                        fontWeight: FontWeight.w600)),
              ),
              Icon(CupertinoIcons.arrow_turn_up_right,
                  size: 20, color: p.accent),
            ]),
          ),
        ),
        if (best != null) ...[
          const SizedBox(height: 10),
          UsualCard(
              place: best,
              onTap: () => pushPage(context, 'Where to?',
                  RouteScreen(actions: widget.actions, to: best, from: _at))),
        ],
      ]),
    );
  }

  // ---------- Map ----------
  Widget _map(BuildContext context) {
    final p = context.palette;
    final today = store.todaysTrips;
    final last = _lastTrip;
    final m = store.dash!['today_completed_m'] as num?;
    final n = today.length;
    final to = last == null ? null : '${last['end_place'] ?? ''}'.trim();
    final info = Row(children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CountText('${Fmt.km(m ?? 0)} km today',
              style: const TextStyle(
                  fontSize: 18,
                  letterSpacing: -.4,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(
              [
                if (n > 0) '$n ${n == 1 ? 'trip' : 'trips'}',
                if (last == null)
                  'Your first trip will show here'
                else if (to!.isNotEmpty)
                  'last one to $to'
                else
                  'last one ${Fmt.dayTitle(last['business_date']?.toString()).toLowerCase()}',
              ].join(', ').replaceFirstMapped(
                  RegExp('^[a-z]'), (x) => x[0]!.toUpperCase()),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13.5, color: p.muted)),
        ]),
      ),
      const SizedBox(width: 10),
      Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(color: p.text, shape: BoxShape.circle),
        child: Icon(CupertinoIcons.chevron_forward, size: 18, color: p.bg),
      ),
    ]);
    final shown = _route.any((s) => s.length > 1);
    void open() => shown && last != null && n > 0
        ? widget.actions.openTrip(context, last)
        : widget.goTo(1);
    if (!shown && _here == null) {
      return Pressable(onTap: open, child: Panel(child: info));
    }
    return Pressable(
      onTap: open,
      child: Panel(
        padding: EdgeInsets.zero,
        child: SizedBox(
          height: 286,
          child: Stack(fit: StackFit.expand, children: [
            RideMap(
                segments: shown ? _route : const [],
                here: shown ? null : _here,
                still: true,
                padding: const EdgeInsets.only(bottom: 80)),
            const Positioned(left: 12, top: 12, child: MapLookPicker()),
            Positioned(
              left: 10,
              right: 10,
              bottom: 10,
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 9, 9, 9),
                decoration: BoxDecoration(
                    color: p.glass, borderRadius: BorderRadius.circular(18)),
                child: info,
              ),
            ),
          ]),
        ),
      ),
    );
  }

  // ---------- Next for the bike ----------
  Widget _next(BuildContext context, AppLocalizations l) {
    final p = context.palette;
    final due = store.bikeAlerts.cast<Map>();
    final title = Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
      child: Semantics(
        header: true,
        child: const Text('Next for your bike',
            style: TextStyle(
                fontSize: 18.5,
                letterSpacing: -.5,
                fontWeight: FontWeight.w700)),
      ),
    );
    if (due.isEmpty) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        title,
        Panel(
          child: Row(children: [
            _tile(CupertinoIcons.checkmark_alt, p.success),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.allCaughtUp,
                        style: const TextStyle(
                            fontSize: 16.5, fontWeight: FontWeight.w600)),
                    Text('No service or document is due',
                        style: TextStyle(fontSize: 14, color: p.muted)),
                  ]),
            ),
          ]),
        ),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      title,
      LayoutBuilder(builder: (context, box) {
        final width = due.length == 1 ? box.maxWidth : 222.0;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: IntrinsicHeight(
            child:
                Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final (i, a) in due.indexed)
                Padding(
                  padding: EdgeInsets.only(left: i == 0 ? 0 : 10),
                  child: SizedBox(width: width, child: _dueCard(context, a)),
                ),
            ]),
          ),
        );
      }),
    ]);
  }

  Widget _tile(IconData icon, Color color) => Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
            color: color, borderRadius: BorderRadius.circular(14)),
        child: Icon(icon, size: 22, color: Colors.white),
      );

  Widget _dueCard(BuildContext context, Map a) {
    final p = context.palette;
    final doc = a['kind'] == 'document';
    final late = a['severity'] == 'error';
    final color = late
        ? BikeColors.danger
        : doc
            ? const Color(0xFF2F6F8F)
            : const Color(0xFFE04710);
    final life = (a['life'] as num?)?.toDouble();
    return Panel(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          _tile(doc ? CupertinoIcons.doc_fill : CupertinoIcons.wrench_fill,
              color),
          const SizedBox(width: 12),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${a['title']}'.replaceFirst(RegExp(r' \([A-Z_]+\)$'), ''),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 16,
                      letterSpacing: -.3,
                      fontWeight: FontWeight.w700)),
              const SizedBox(height: 1),
              Text('${a['subtitle']}'.split(' · ').first,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: late ? FontWeight.w600 : null,
                      color: late ? p.danger : p.muted)),
            ]),
          ),
        ]),
        const SizedBox(height: 14),
        if (life != null) ...[
          GrowBar(
              fraction: (1 - life).clamp(0.04, 1.0),
              height: 7,
              color: color,
              track: p.track),
          const SizedBox(height: 12),
        ],
        const Spacer(),
        OutlinedButton(
          style: OutlinedButton.styleFrom(minimumSize: const Size(64, 44)),
          onPressed: () => doc
              ? openDocumentSheet(context, store)
              : completeService(
                  context, store, '${a['ref_id']}', '${a['title']}'),
          child: Text(doc ? 'Add new one' : 'Mark as done'),
        ),
      ]),
    );
  }

  // ---------- Money ----------
  Widget _money(BuildContext context) {
    final p = context.palette;
    final month = (store.dash!['month_summary'] as Map?) ?? const {};
    final all = store.lifetime;
    final d = _soFar ? all : month;
    num n(String k) => (d[k] as num?) ?? 0;
    final rows = [
      ('Earned', n('income_paise'), p.success),
      ('Petrol', n('fuel_paise'), BikeColors.primary),
      ('Service', n('maint_paise'), const Color(0xFF2F8FB3)),
      if (n('other_paise') > 0) ('Other', n('other_paise'), BikeColors.gray),
    ];
    final most = rows.map((r) => r.$2).fold<num>(1, (a, b) => a > b ? a : b);
    final spent = n('fuel_paise') + n('maint_paise') + n('other_paise');
    final now = Fmt.monthTitle(Fmt.thisMonth()).split(' ').first;
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AppSegmented<bool>(
          options: {false: now, true: 'Since the start'},
          value: _soFar,
          onChanged: (v) => setState(() => _soFar = v),
        ),
        const SizedBox(height: 14),
        Pressable(
          onTap: () => widget.goTo(2),
          child: Column(children: [
            Row(children: [
              Expanded(
                child: Text('Spent',
                    style: TextStyle(fontSize: 16, color: p.muted)),
              ),
              CountText(Fmt.rsWhole(spent),
                  key: ValueKey(_soFar),
                  style: const TextStyle(
                      fontSize: 28,
                      letterSpacing: -1.1,
                      fontWeight: FontWeight.w700)),
            ]),
            const SizedBox(height: 6),
            for (final (name, paise, color) in rows)
              Padding(
                padding: const EdgeInsets.only(top: 9),
                child: Row(children: [
                  SizedBox(
                      width: 66,
                      child: Text(name,
                          style: TextStyle(fontSize: 15, color: p.muted))),
                  Expanded(
                    child: GrowBar(
                        fraction: paise / most,
                        height: 20,
                        radius: 7,
                        color: color),
                  ),
                  SizedBox(
                    width: 92,
                    child: Text(Fmt.rsWhole(paise),
                        textAlign: TextAlign.end,
                        style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            fontFeatures: [FontFeature.tabularFigures()])),
                  ),
                ]),
              ),
          ]),
        ),
        if (_soFar && all['since'] != null) ...[
          const SizedBox(height: 12),
          Text(
              'Since ${Fmt.date('${all['since']}')}, over ${Fmt.km(all['distance_m'] as num?)} km',
              style: TextStyle(fontSize: 13.5, color: p.muted)),
        ],
      ]),
    );
  }
}

/// Says whether a trip can be measured from its first metre.
class _GpsLine extends StatelessWidget {
  const _GpsLine();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([GpsWarmup.state, GpsWarmup.position]),
        builder: (context, _) {
          final p = context.palette;
          final near = GpsWarmup.position.value?.accuracy;
          final (color, text, fix) = switch (GpsWarmup.state.value) {
            GpsReady.ready => (
                p.success,
                'GPS ready${near == null ? '' : ', within ${near.round().clamp(1, 99)} m'}',
                null
              ),
            GpsReady.searching => (
                p.warning,
                'Finding GPS. Outdoors it is quicker.',
                null
              ),
            GpsReady.notAllowed => (
                p.danger,
                'Allow location to measure trips',
                () async {
                  await GpsWarmup.start(ask: true);
                  if (GpsWarmup.state.value == GpsReady.notAllowed) {
                    await Geolocator.openAppSettings();
                  }
                }
              ),
            GpsReady.switchedOff => (
                p.danger,
                'Location is off. Tap to turn it on',
                () async {
                  await Geolocator.openLocationSettings();
                }
              ),
          };
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: fix,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 11, 8, 3),
              child:
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    width: 9,
                    height: 9,
                    decoration:
                        BoxDecoration(color: color, shape: BoxShape.circle)),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: fix == null ? p.muted : p.danger)),
                ),
              ]),
            ),
          );
        },
      );
}

/// Dot and word: live, offline, syncing or needing attention. Tapping it says
/// when the data was last read.
class _LiveStatus extends StatelessWidget {
  final BikeStore store;
  const _LiveStatus({required this.store});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([store.status, store.sync]),
        builder: (context, _) {
          final p = context.palette;
          final st = store.status.value;
          final sync = store.sync;
          final at = st.at == null
              ? 'Not updated yet'
              : 'Updated ${Fmt.clock(st.at!)}';
          final (color, text, detail) = sync.attentionCount > 0
              ? (
                  p.danger,
                  'Check',
                  '${sync.attentionCount} saved on this phone could not sync'
                )
              : !st.online
                  ? (p.warning, 'Offline', at)
                  : sync.pendingCount > 0
                      ? (
                          p.warning,
                          'Syncing',
                          '${sync.pendingCount} waiting to sync'
                        )
                      : (p.success, 'Live', at);
          return Semantics(
            button: true,
            label: '$text. $detail',
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => showSnack(context, detail),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                child: Row(children: [
                  Container(
                      width: 8,
                      height: 8,
                      decoration:
                          BoxDecoration(color: color, shape: BoxShape.circle)),
                  const SizedBox(width: 6),
                  Text(text, style: TextStyle(fontSize: 14, color: p.muted)),
                ]),
              ),
            ),
          );
        },
      );
}
