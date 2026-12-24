import 'dart:async';
import 'dart:ui' show ImageFilter;
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import '../../guide/guide.dart';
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
import '../../widgets/shell_actions.dart';
import '../garage_screens.dart';
import '../garage_sheets.dart';
import '../journeys.dart';
import '../lend.dart';
import '../modals.dart';
import '../parked.dart';
import '../ride_actions.dart';
import '../riding_view.dart';
import '../route_screen.dart';
import '../search_screen.dart';
import '../../services/consents.dart';
import '../signs.dart';
import '../where_to_screen.dart';
import '../../widgets/words.dart';
import '../../l10n/tongue.dart';
import '../../widgets/freshness.dart';
import '../../layout.dart';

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
  List<Place> _saved = const [];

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

  void _loadRoute() {
    final id = store.lastTrip?['id']?.toString();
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
      final got = await Future.wait([
        MapsService.usual(store.api, _at),
        MapsService.saved(store.api),
      ]);
      if (mounted) {
        setState(() {
          _usual = got[0];
          _saved = got[1];
        });
      }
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
                child: riding && store.lent && !widget.actions.recordingHere
                    ? LentView(
                        key: ValueKey('lent ${store.openRide!['id']}'),
                        store: store,
                        actions: widget.actions)
                    : riding
                        ? RidingView(
                            key: const ValueKey('riding'),
                            store: store,
                            gps: widget.gps,
                            actions: widget.actions,
                            account: widget.account)
                        : _page(context),
              ),
            ),
          );
        },
      );

  Widget _page(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return Stack(key: const ValueKey('parked'), children: [
      CustomScrollView(
        controller: widget.scroll,
        physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics()),
        slivers: [
          CupertinoSliverRefreshControl(
              onRefresh: store.refresh,
              // Under the heading, which does not move.
              builder: (c, mode, pulled, trigger, extent) =>
                  Transform.translate(
                      offset: Offset(0, pad.top + BikeHero.heading),
                      child:
                          CupertinoSliverRefreshControl.buildRefreshIndicator(
                              c, mode, pulled, trigger, extent))),
          SliverPadding(
            padding: EdgeInsets.only(bottom: pad.bottom + 8),
            sliver: SliverList.list(children: _body(context)),
          ),
        ],
      ),
      Positioned(
        left: 0,
        right: 0,
        top: 0,
        child: _Heading(
            scroll: widget.scroll,
            // The person's own picture goes up to the top of the screen.
            onPhoto: store.dash != null &&
                store.bike?['photo_key'] != null &&
                !Room.of(context).two,
            child: _header(context)),
      ),
    ]);
  }

  Widget _header(BuildContext context) => Builder(builder: (context) {
        final p = context.palette;
        final name = store.bike?['name']?.toString() ?? 'My Bike';
        return SizedBox(
          height: 52,
          child: Row(children: [
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Semantics(
                  button: store.bike != null,
                  label: tr('$name. Switch bike'),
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
                          child: MediaQuery.withClampedTextScaling(
                              maxScaleFactor: 1.2,
                              child: Text(name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: Type.large,
                                      letterSpacing: -0.7,
                                      fontWeight: FontWeight.w700,
                                      color: p.text))),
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
            FreshnessMark(store: store, section: DataSection.home),
            const SizedBox(width: 4),
            const SufiButton(),
            const SizedBox(width: 8),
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
            GuideTarget(
                id: 'home_alerts',
                child: Badge(
                  // Only what was not read yet.
                  isLabelVisible: store.unreadAlerts.isNotEmpty,
                  backgroundColor: BikeColors.danger,
                  textColor: Colors.white,
                  offset: const Offset(-1, 0),
                  label: Text('${store.unreadAlerts.length}'),
                  child: _round(
                      context,
                      CupertinoIcons.bell,
                      'Alerts',
                      () => pushPage(
                          context, 'Alerts', AlertsScreen(store: store))),
                )),
            if (ShellActions.maybeOf(context) case final shell?) ...[
              const SizedBox(width: 8),
              shell.person,
            ],
          ]),
        );
      });

  Widget _round(
          BuildContext context, IconData icon, String label, VoidCallback go) =>
      Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: HeadCircle(
          child: IconButton(
              tooltip: tr(label),
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              onPressed: go,
              icon: Icon(icon, size: 21, color: context.palette.text)),
        ),
      );

  List<Widget> _body(BuildContext context) {
    final l = AppLocalizations.of(context);
    Widget inset(List<Widget> children) => Padding(
          padding: EdgeInsets.fromLTRB(
              12, MediaQuery.paddingOf(context).top + BikeHero.heading, 12, 0),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children),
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
                      fontSize: Type.body,
                      height: 1.4,
                      color: context.palette.muted))),
        ),
      ];
    }
    final fa = store.fuelAnalytics;
    final pct = (fa['estimated_fuel_percent'] as num?)?.toDouble();
    final cards = [
      AskCard(store: store, journeys: store.journeys),
      _whereTo(context),
      ParkedCard(store: store, at: _at),
      _map(context),
      _next(context, l),
      _money(context),
    ];
    final hero = BikeHero(
      api: store.api,
      photoKey: bike['photo_key']?.toString(),
      rangeKm: store.rangeKm,
      fuelMl: fa['estimated_fuel_ml'] as num?,
      fuelFraction: pct == null ? null : pct / 100,
      odoM: store.currentOdoM,
      todayM: dash['today_completed_m'] as num?,
      note: _lastUse(),
      beside: GuideTarget(
          id: 'home_forgot',
          child: TextButton(
            style: TextButton.styleFrom(
                minimumSize: const Size(0, 40),
                padding: EdgeInsets.zero,
                textStyle: const TextStyle(
                    fontFamily: BikeTheme.fontFamily,
                    fontFamilyFallback: BikeTheme.fontFamilyFallback,
                    fontSize: Type.small,
                    fontWeight: FontWeight.w600)),
            onPressed: () => widget.actions.forgotTrip(context),
            child: const Text('Forgot to start?'),
          )),
      action: Column(children: [
        Row(children: [
          Expanded(
            child: SlideAction(
                label: 'Slide to start',
                onDone: () => widget.actions.startTrip(context)),
          ),
          if (store.share == null) ...[
            const SizedBox(width: 9),
            GuideTarget(
                id: 'home_lend',
                child: ShareVehicleButton(
                    onTap: () => widget.actions.lend(context))),
          ],
        ]),
        const _LocationOff(),
        LendRow(store: store),
      ]),
    );
    final room = Room.of(context);
    final rest = [
      for (final (i, c) in cards.indexed) Reveal(index: i + 3, child: c)
    ];
    // Next to the bike where there is room for it, also on a phone held
    // sideways.
    if (room.two) {
      return [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: hero),
          Expanded(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                  4,
                  MediaQuery.paddingOf(context).top + BikeHero.heading + 8,
                  12,
                  0),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: rest),
            ),
          ),
        ]),
      ];
    }
    return [
      hero,
      const SizedBox(height: 10),
      for (final c in rest)
        Padding(
            padding: EdgeInsets.symmetric(
                horizontal: room.wide ? room.side(Room.page) : 12),
            child: c),
    ];
  }

  /// What the newest trip of today took out of the tank. A short one takes so
  /// little that the figure above hardly moves.
  String? _lastUse() {
    final t = store.todaysTrips.firstOrNull;
    final ml = t?['est_fuel_ml'] as num?;
    return ml == null || store.rangeKm == null
        ? null
        : 'The last trip took ${Fmt.litres(ml)} L for ${Fmt.km(t!['distance_m'] as num?)} km';
  }

  // ---------- Where to? ----------
  Widget _whereTo(BuildContext context) {
    final p = context.palette;
    final best = _usual.where((x) => x.usualNow).firstOrNull;
    final line = BorderSide(color: p.separator);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(children: [
        GuideTarget(
          id: 'home_where',
          child: Panel(
            margin: EdgeInsets.zero,
            padding: EdgeInsets.zero,
            child: Column(children: [
              Row(children: [
                Expanded(
                  child: Pressable(
                    onTap: () => widget.actions.whereTo(context, typing: true),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 21, 8, 21),
                      child: Row(children: [
                        Icon(CupertinoIcons.search, size: 23, color: p.text),
                        const SizedBox(width: 13),
                        const Expanded(
                          child: Text('Where to?',
                              style: TextStyle(
                                  fontSize: Type.section,
                                  letterSpacing: -.5,
                                  fontWeight: FontWeight.w700)),
                        ),
                      ]),
                    ),
                  ),
                ),
                IconButton(
                    tooltip: tr('Say the place'),
                    constraints:
                        const BoxConstraints.tightFor(width: 48, height: 48),
                    onPressed: () =>
                        widget.actions.whereTo(context, listening: true),
                    icon: Icon(CupertinoIcons.mic, size: 22, color: p.muted)),
                const SizedBox(width: 9),
              ]),
              DecoratedBox(
                decoration: BoxDecoration(border: Border(top: line)),
                child: IntrinsicHeight(
                  child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: _shortcut('home')),
                        VerticalDivider(
                            width: 1,
                            thickness: 1,
                            indent: 15,
                            endIndent: 15,
                            color: p.separator),
                        Expanded(child: _shortcut('work')),
                        VerticalDivider(
                            width: 1,
                            thickness: 1,
                            indent: 15,
                            endIndent: 15,
                            color: p.separator),
                        Expanded(
                            child: _short(
                                Icons.local_gas_station_outlined,
                                'Petrol',
                                'Near me',
                                () => widget.actions
                                    .whereTo(context, near: 'gas_station'))),
                      ]),
                ),
              ),
            ]),
          ),
        ),
        if (best != null) ...[
          const SizedBox(height: 10),
          UsualCard(place: best, onTap: () => _goTo(best)),
        ],
      ]),
    );
  }

  void _goTo(Place to) => pushPage(context, 'Where to?',
      RouteScreen(actions: widget.actions, to: to, from: _at));

  Future<void> _set(String kind) async {
    final saved = await pushPage<bool>(context, 'Where to?',
        WhereToScreen(actions: widget.actions, saveAs: kind));
    if (saved == true) await _findPhone();
  }

  /// Home or Work: how long it usually takes, or how far it is.
  Widget _shortcut(String kind) {
    final x = _saved.where((s) => s.kind == kind).firstOrNull;
    final sec = _usual.where((s) => s.kind == kind).firstOrNull?.usualSec;
    final far = x == null || _at == null
        ? null
        : Geolocator.distanceBetween(
            _at!.latitude, _at!.longitude, x.lat, x.lng);
    final note = x == null
        ? 'Set'
        : far != null && far < 250
            ? 'You are here'
            : sec != null
                ? minutesText(sec)
                : far == null
                    ? 'Open the way'
                    : '${Fmt.km(far)} km away';
    return _short(
        kind == 'home' ? CupertinoIcons.house : CupertinoIcons.briefcase,
        kind == 'home' ? 'Home' : 'Work',
        note,
        () => x == null ? _set(kind) : _goTo(x),
        onHold: () => _set(kind));
  }

  Widget _short(IconData icon, String name, String note, VoidCallback onTap,
      {VoidCallback? onHold}) {
    final p = context.palette;
    return GestureDetector(
      onLongPress: onHold,
      child: Pressable(
        label: '$name, $note',
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 16),
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.3,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, size: 20, color: p.muted),
              const SizedBox(width: 8),
              Flexible(
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(name,
                              style: const TextStyle(
                                  fontSize: Type.label,
                                  letterSpacing: -.3,
                                  fontWeight: FontWeight.w600))),
                      FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(note,
                              style: TextStyle(
                                  fontSize: Type.caption, color: p.muted))),
                    ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  // ---------- Map ----------
  Widget _map(BuildContext context) {
    final p = context.palette;
    final today = store.todaysTrips;
    final last = store.lastTrip;
    final m = store.dash!['today_completed_m'] as num?;
    final n = today.length;
    final to = last == null ? null : '${last['end_place'] ?? ''}'.trim();
    final info = Row(children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CountText('${Fmt.km(m ?? 0)} km today',
              style: const TextStyle(
                  fontSize: Type.heading,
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
                  'last one ${switch (Fmt.dayTitle(last['business_date']?.toString())) {
                    'Today' => 'today',
                    'Yesterday' => 'yesterday',
                    final day => day
                  }}',
              ].join(', ').replaceFirstMapped(
                  RegExp('^[a-z]'), (x) => x[0]!.toUpperCase()),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: Type.small, color: p.muted)),
        ]),
      ),
      const SizedBox(width: 10),
      Pressable(
        label: 'All trips',
        onTap: () => widget.goTo(1),
        child: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
              color: p.tint(BikeColors.primary), shape: BoxShape.circle),
          child: Icon(context.onward, size: 18, color: p.accent),
        ),
      ),
    ]);
    final shown = _route.any((s) => s.length > 1);
    if (!shown && _here == null) return Panel(child: info);
    return Panel(
      padding: EdgeInsets.zero,
      child: Column(children: [
        SizedBox(
          // Never so high that a small or split screen shows only map.
          height: (Room.of(context).height * .3).clamp(180, 320).toDouble(),
          child: Stack(fit: StackFit.expand, children: [
            RideMap(
                segments: shown ? _route : const [],
                here: shown ? null : _here,
                still: true,
                silver: true,
                // The way stays clear of the button.
                padding: const EdgeInsets.only(top: 48)),
            const PositionedDirectional(
                end: 10, top: 10, child: MapLookPicker()),
          ]),
        ),
        // Under the map, so that nothing of it is covered.
        Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 13, 12, 13),
            child: info),
      ]),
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
                fontSize: Type.section,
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
                            fontSize: Type.body, fontWeight: FontWeight.w600)),
                    Text('No service or document is due',
                        style: TextStyle(fontSize: Type.small, color: p.muted)),
                  ]),
            ),
          ]),
        ),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      title,
      // All of them in sight, side by side where they fit. What is left over
      // in the last line has it to itself.
      LayoutBuilder(builder: (context, box) {
        final least = 150 * MediaQuery.textScalerOf(context).scale(1);
        final beside =
            ((box.maxWidth + 10) / (least + 10)).floor().clamp(1, 4).toInt();
        return Column(children: [
          for (var from = 0; from < due.length; from += beside)
            _dueLine(context, due.skip(from).take(beside).toList()),
        ]);
      }),
    ]);
  }

  Widget _tile(IconData icon, Color color) => Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
            color: context.palette.tint(color),
            borderRadius: BorderRadius.circular(14)),
        child: Icon(icon, size: 22, color: color),
      );

  Widget _dueLine(BuildContext context, List<Map> line) => IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (i, a) in line.indexed) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(child: _dueCard(context, a, narrow: line.length > 1)),
          ],
        ]),
      );

  /// [narrow]: next to another one, so its words stand under the picture.
  Widget _dueCard(BuildContext context, Map a, {required bool narrow}) {
    final p = context.palette;
    final doc = a['kind'] == 'document';
    final sign = a['kind'] == 'budget' || a['kind'] == 'mileage';
    final late = a['severity'] == 'error';
    final color = late ? const Color(0xFFE5452F) : BikeColors.primary;
    final budget = (a['budget_paise'] as num?) ?? 0;
    final life = budget > 0
        ? 1 - ((a['used_paise'] as num?) ?? 0) / budget
        : (a['life'] as num?)?.toDouble();
    final icon = _tile(
        sign
            ? signIcon(a['kind'])
            : doc
                ? CupertinoIcons.doc_text
                : CupertinoIcons.wrench,
        color);
    final words =
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${a['title']}'.replaceFirst(RegExp(r' \([A-Z_]+\)$'), ''),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
              fontSize: Type.body,
              height: 1.2,
              letterSpacing: -.3,
              fontWeight: FontWeight.w700)),
      const SizedBox(height: 3),
      Text('${a['subtitle']}'.split(' · ').first,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
              fontSize: Type.small,
              height: 1.25,
              fontWeight: late ? FontWeight.w600 : null,
              color: late ? p.danger : p.muted)),
    ]);
    return Panel(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (narrow) ...[
          Align(alignment: AlignmentDirectional.centerStart, child: icon),
          const SizedBox(height: 11),
          words,
        ] else
          Row(children: [
            icon,
            const SizedBox(width: 12),
            Expanded(child: words),
          ]),
        // Bars and buttons of cards side by side are on one line.
        const Spacer(),
        const SizedBox(height: 14),
        if (life != null) ...[
          GrowBar(
              fraction: (1 - life).clamp(0.04, 1.0),
              height: 5,
              color: color,
              track: p.track),
          const SizedBox(height: 12),
        ],
        OutlinedButton(
          // Slim to look at, and as large as before to touch.
          style: OutlinedButton.styleFrom(
              minimumSize: const Size(64, 36),
              tapTargetSize: MaterialTapTargetSize.padded,
              backgroundColor: Colors.transparent,
              side: BorderSide(
                  color: p.isDark
                      ? const Color(0xFF3A3E45)
                      : const Color(0xFFD3D7DC)),
              padding: const EdgeInsets.symmetric(horizontal: 8)),
          onPressed: () => sign
              ? openSign(context, store, a)
              : doc
                  ? openDocumentSheet(context, store)
                  : completeService(
                      context, store, '${a['ref_id']}', '${a['title']}'),
          child: Text(sign
              ? (budget > 0 ? 'Change the budget' : 'What to look at')
              : doc
                  ? 'Add new one'
                  : 'Mark as done'),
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
      (
        'Service',
        n('maint_paise'),
        p.isDark ? const Color(0xFFC9CCD2) : const Color(0xFF3A3D43)
      ),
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
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text('Spent',
                  style: TextStyle(fontSize: Type.small, color: p.muted)),
            ),
            const SizedBox(height: 1),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: CountText(Fmt.rsWhole(spent),
                    key: ValueKey(_soFar),
                    style: const TextStyle(
                        fontSize: Type.display,
                        height: 1.15,
                        letterSpacing: -1.1,
                        fontWeight: FontWeight.w700)),
              ),
            ),
            const SizedBox(height: 6),
            for (final (name, paise, color) in rows)
              Padding(
                padding: const EdgeInsets.only(top: 11),
                child: Row(children: [
                  SizedBox(
                      width: 66,
                      child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(name,
                              style: TextStyle(
                                  fontSize: Type.label, color: p.muted)))),
                  Expanded(
                    child: GrowBar(
                        fraction: paise / most,
                        height: 6,
                        color: color,
                        track: p.isDark ? p.track : const Color(0xFFECEEF0)),
                  ),
                  SizedBox(
                    width: 92,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerEnd,
                      child: Text(Fmt.rsWhole(paise),
                          style: const TextStyle(
                              fontSize: Type.body,
                              fontWeight: FontWeight.w600,
                              fontFeatures: [FontFeature.tabularFigures()])),
                    ),
                  ),
                ]),
              ),
          ]),
        ),
        if (!_soFar)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: GuideTarget(
                id: 'home_budget',
                child: TextButton(
                    style: TextButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        padding: EdgeInsets.zero,
                        textStyle: const TextStyle(
                            fontFamily: BikeTheme.fontFamily,
                            fontFamilyFallback: BikeTheme.fontFamilyFallback,
                            fontSize: Type.small,
                            fontWeight: FontWeight.w600)),
                    onPressed: () => openBudget(context, store),
                    child: Text(store.fuelBudgetPaise == null
                        ? 'Set a petrol budget'
                        : 'Petrol: ${Fmt.rsWhole(store.monthFuelPaise)} of ${Fmt.rsWhole(store.fuelBudgetPaise)} used'))),
          ),
        if (_soFar && all['since'] != null) ...[
          const SizedBox(height: 12),
          Text(
              'Since ${Fmt.date('${all['since']}')}, over ${Fmt.km(all['distance_m'] as num?)} km',
              style: TextStyle(fontSize: Type.small, color: p.muted)),
        ],
      ]),
    );
  }
}

/// Only when location is off or not allowed: a tap turns it on.
class _LocationOff extends StatelessWidget {
  const _LocationOff();

  static Future<void> _allow() async {
    await GpsWarmup.start(ask: true);
    if (GpsWarmup.state.value == GpsReady.notAllowed &&
        Consents.has('location')) {
      await Geolocator.openAppSettings();
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: GpsWarmup.state,
        builder: (context, state, _) {
          final p = context.palette;
          final off = state == GpsReady.switchedOff;
          if (!off && state != GpsReady.notAllowed) {
            return const SizedBox.shrink();
          }
          return Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Pressable(
              onTap: off ? Geolocator.openLocationSettings : _allow,
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                decoration: BoxDecoration(
                    color: p.surface, borderRadius: BorderRadius.circular(18)),
                child: Row(children: [
                  Icon(CupertinoIcons.location_slash_fill,
                      size: 21, color: p.danger),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Text(
                        off
                            ? 'Location is off'
                            : 'Location is not allowed for My Bike',
                        style: TextStyle(
                            fontSize: Type.label,
                            fontWeight: FontWeight.w600,
                            color: p.text)),
                  ),
                  const SizedBox(width: 8),
                  Text(off ? 'Turn on' : 'Allow',
                      style: TextStyle(
                          fontSize: Type.label,
                          fontWeight: FontWeight.w700,
                          color: p.accent)),
                ]),
              ),
            ),
          );
        },
      );
}

/// The name and the buttons on top of Home. They stay while the page moves,
/// and get a ground of their own once something passes under them.
class _Heading extends StatelessWidget {
  final ScrollController scroll;
  final bool onPhoto;
  final Widget child;
  const _Heading(
      {required this.scroll, required this.onPhoto, required this.child});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: scroll,
        builder: (context, child) {
          final at = scroll.positions.lastOrNull;
          final over = at != null && at.hasPixels && at.pixels > 4;
          final p = context.palette;
          final light = onPhoto && !over;
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: p.isDark || light
                ? SystemUiOverlayStyle.light
                : SystemUiOverlayStyle.dark,
            // Frosted glass: what passes under it is felt, not read.
            child: ClipRect(
              child: BackdropFilter(
                enabled: over,
                filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: EdgeInsets.fromLTRB(
                      12, MediaQuery.paddingOf(context).top, 12, 0),
                  decoration: BoxDecoration(
                      color: (p.isDark ? p.bg : Colors.white)
                          .withValues(alpha: over ? .78 : 0),
                      border: Border(
                          bottom: BorderSide(
                              color: p.separator
                                  .withValues(alpha: over ? .8 : 0)))),
                  child: light
                      ? Theme(data: BikeTheme.dark(), child: child!)
                      : child,
                ),
              ),
            ),
          );
        },
        child: child,
      );
}
