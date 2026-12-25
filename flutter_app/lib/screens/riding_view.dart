import 'dart:async';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import '../core/calc.dart';
import '../l10n/app_localizations.dart';
import '../l10n/tongue.dart';
import '../layout.dart';
import '../services/gps_tracker.dart';
import '../services/maps_service.dart';
import '../state/account.dart';
import '../state/bike_store.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/guided_map.dart';
import '../widgets/ios_ui.dart';
import '../widgets/motion.dart';
import '../widgets/near_by.dart';
import '../widgets/ride_map.dart';
import '../widgets/words.dart';
import 'plan_screens.dart' show allow;
import 'ride_actions.dart';
import 'trip_help.dart';
import 'where_to_screen.dart' show minutesText;

/// A trip in progress. The map has the screen; below it lies one line, which
/// opens for the rest, and above that what a rider may need on the way.
class RidingView extends StatefulWidget {
  /// True while the map should have the whole screen, without the tabs.
  static final clear = ValueNotifier(false);

  final BikeStore store;
  final GpsTracker gps;
  final RideActions actions;
  final Account account;
  const RidingView(
      {super.key,
      required this.store,
      required this.gps,
      required this.actions,
      required this.account});

  @override
  State<RidingView> createState() => _RidingViewState();
}

class _RidingViewState extends State<RidingView> {
  BikeStore get store => widget.store;
  GpsTracker get gps => widget.gps;
  RideActions get actions => widget.actions;
  bool _voice = true;
  bool _open = false;
  Ahead? _ahead;

  // What is near: the kind asked for and what came of it.
  NearBy? _near;
  List<Place>? _places;
  String? _why;
  int _picked = 0;
  var _pages = PageController(viewportFraction: .88);
  Timer? _back;

  /// Asking again at the same spot would only cost once more.
  final _known =
      <NearBy, ({DateTime at, double lat, double lng, List<Place> places})>{};

  /// How much of the map is covered from below.
  final _coverKey = GlobalKey();
  double _cover = 140;

  bool get _stopped =>
      gps.state == RideTrackState.paused ||
      gps.state == RideTrackState.interrupted;
  bool get _guided =>
      hasGoogleMap && gps.destination != null && store.plans.may('navigation');

  @override
  void dispose() {
    scheduleMicrotask(() => RidingView.clear.value = false);
    _back?.cancel();
    _pages.dispose();
    super.dispose();
  }

  void _measure() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) RidingView.clear.value = actions.recordingHere && !_open;
        final h = mounted ? _coverKey.currentContext?.size?.height : null;
        if (h != null && (h - _cover).abs() > 1) setState(() => _cover = h);
      });

  void _endGuidance(String text, {bool error = false}) {
    setState(() => _ahead = null);
    unawaited(gps.headFor(null));
    showSnack(context, text, error: error);
  }

  // ---------- Near by ----------
  Future<void> _look(NearBy kind, {bool again = false}) async {
    if (_near == kind && !again) return _closeNear();
    final lat = gps.lastLat, lng = gps.lastLng;
    if (lat == null || lng == null) {
      return showSnack(context, 'Waiting for GPS. Try again in a moment.');
    }
    if (kind.urgent && !store.plans.may('routes')) {
      return unawaited(MapsService.searchInGoogleMaps(kind.words, lat, lng));
    }
    if (!await allow(context, store.plans, 'routes', riding: true) ||
        !mounted) {
      return;
    }
    final old = _pages;
    final known = _known[kind];
    final fresh = known != null &&
        DateTime.now().difference(known.at).inMinutes < 3 &&
        BikeCalc.haversineMeters(known.lat, known.lng, lat, lng) < 400;
    setState(() {
      _open = false;
      _near = kind;
      _picked = 0;
      _why = null;
      _places = fresh ? known.places : null;
      _pages = PageController(viewportFraction: .88);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    _wait();
    if (fresh) return;
    final r = await MapsService.onTheWay(store.api, kind.type, lat, lng);
    if (!mounted || _near != kind) return;
    if (r.error == null) {
      _known[kind] = (at: DateTime.now(), lat: lat, lng: lng, places: r.places);
    }
    setState(() {
      _places = r.places;
      _why = r.error ?? (r.places.isEmpty ? 'Nothing found near you.' : null);
    });
  }

  void _closeNear() {
    _back?.cancel();
    setState(() {
      _near = null;
      _places = null;
      _why = null;
    });
  }

  /// While riding the directions come back by themselves.
  void _wait() {
    _back?.cancel();
    _back = Timer(const Duration(seconds: 45), () {
      if (!mounted || _near == null) return;
      (gps.lastSpeedMps ?? 0) > 2 ? _closeNear() : _wait();
    });
  }

  void _pick(int i) {
    _wait();
    setState(() => _picked = i);
    if (_pages.hasClients && _pages.page?.round() != i) {
      unawaited(_pages.animateToPage(i,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic));
    }
  }

  void _goTo(Place to) {
    final there = (label: to.label, lat: to.lat, lng: to.lng, token: '');
    if (!hasGoogleMap || !store.plans.may('navigation')) {
      unawaited(MapsService.openGoogleMaps(to));
    } else if (gps.destination == null) {
      unawaited(gps.headFor(there));
    } else {
      gps.stopFirst(there);
    }
    _ahead = null;
    _closeNear();
  }

  Future<void> _help() async {
    final kind = await showTripHelp(context, widget.account, gps);
    if (kind != null && mounted) unawaited(_look(kind, again: true));
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final room = Room.of(context);
    // Held sideways the figures go to the side of the map, not over all of it.
    final beside = room.low && room.wide;
    final here = actions.recordingHere;
    final plan = gps.plannedLine;
    final at = gps.lastLat != null && gps.lastLng != null
        ? (lat: gps.lastLat!, lng: gps.lastLng!)
        : null;
    final goal = gps.destination, stop = gps.stop;
    final guided = _guided;
    final found = _places;
    final pins = _near == null || found == null || found.isEmpty
        ? null
        : Pins(_near!, found, _picked, _pick);
    final cover = beside
        ? const EdgeInsets.only(right: 370)
        : EdgeInsets.only(
            top: pad.top + (guided ? 0 : 60), bottom: pad.bottom + _cover + 14);
    _measure();
    return Stack(fit: StackFit.expand, children: [
      if (here && guided)
        GuidedMap(
          to: Place(label: goal!.label, lat: goal.lat, lng: goal.lng),
          token: goal.token,
          via: stop == null
              ? null
              : Place(label: stop.label, lat: stop.lat, lng: stop.lng),
          onStop: () {
            final was = gps.stop;
            setState(() => _ahead = null);
            gps.stopFirst(null);
            if (was != null) {
              showSnack(context, 'You have arrived at ${was.label}.');
            }
          },
          voice: _voice,
          pins: pins,
          here: at,
          padding: cover,
          onAhead: (a) => setState(() => _ahead = a),
          onArrived: () => _endGuidance('You have arrived at ${goal.label}.'),
          onFailed: (why) => _endGuidance(why, error: true),
        )
      else if (here)
        RideMap(
          segments: gps.segments,
          guesses: gps.holes,
          planned: plan.isEmpty ? const [] : BikeCalc.decodePolyline(plan),
          here: at,
          bearing: gps.lastBearing,
          pins: pins,
          padding: cover,
        )
      else
        ColoredBox(color: context.palette.bg),
      // Google's own banner with the next turn is on top while guided.
      if (!guided)
        Positioned(
          left: 12,
          right: beside ? 374 : 12,
          top: pad.top + 8,
          child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: _status(context, here)),
        ),
      Positioned(
        left: beside ? null : 0,
        width: beside ? 370 : null,
        right: 0,
        bottom: pad.bottom + 8,
        child: Reveal(
          child: Centred(
            most: 500,
            child: here ? _below(context, room, pad, guided) : _elsewhere(),
          ),
        ),
      ),
    ]);
  }

  /// From the map down: the speed, what is near, and the line.
  Widget _below(BuildContext context, Room room, EdgeInsets pad, bool guided) {
    // Opened on a low screen the line needs all the height there is.
    final tight = _open && room.low;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      if (!tight)
        Align(
          alignment: Alignment.centerRight,
          child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: _speed(context)),
        ),
      Column(key: _coverKey, mainAxisSize: MainAxisSize.min, children: [
        if (!tight) ...[_chips(context), const SizedBox(height: 8)],
        if (_near != null)
          _nearCards(context, guided)
        else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: ConstrainedBox(
                constraints: BoxConstraints(
                    maxHeight: _open
                        ? room.height - pad.vertical - (tight ? 60 : 210)
                        : double.infinity),
                child: _bar(context, guided)),
          ),
      ]),
    ]);
  }

  Widget _speed(BuildContext context) {
    final p = context.palette;
    final speed = _stopped ? 0 : ((gps.lastSpeedMps ?? 0) * 3.6).round();
    return Semantics(
      label: tr('$speed kilometres per hour'),
      excludeSemantics: true,
      child: MediaQuery.withNoTextScaling(
        child: Container(
          width: 80,
          height: 80,
          alignment: Alignment.center,
          decoration: BoxDecoration(
              color: p.surface, shape: BoxShape.circle, boxShadow: _shadow),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TweenAnimationBuilder<double>(
              tween: Tween(end: speed.toDouble()),
              duration: const Duration(milliseconds: 600),
              curve: Curves.easeOut,
              builder: (_, v, __) => Text('${v.round()}',
                  style: const TextStyle(
                      fontSize: Type.speed,
                      height: 1,
                      letterSpacing: -1.4,
                      fontWeight: FontWeight.w800,
                      fontFeatures: [FontFeature.tabularFigures()])),
            ),
            Text('km/h',
                style: TextStyle(
                    fontSize: Type.caption,
                    height: 1.2,
                    fontWeight: FontWeight.w600,
                    color: p.muted)),
          ]),
        ),
      ),
    );
  }

  static const _shadow = [
    BoxShadow(color: Color(0x2E000000), blurRadius: 9, offset: Offset(0, 2))
  ];

  Widget _chips(BuildContext context) {
    final p = context.palette;
    Widget chip(IconData icon, String label, Color color, VoidCallback go,
        {bool solid = false, bool on = false}) {
      final ink = solid
          ? Colors.white
          : on
              ? p.surface
              : p.text;
      return Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: DecoratedBox(
          decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24), boxShadow: _shadow),
          child: Material(
            color: solid
                ? color
                : on
                    ? p.text
                    : p.surface,
            borderRadius: BorderRadius.circular(24),
            clipBehavior: Clip.antiAlias,
            child: Semantics(
              button: true,
              selected: on,
              child: InkWell(
                onTap: go,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(children: [
                    Icon(icon,
                        size: 22, color: solid || on || p.isDark ? ink : color),
                    const SizedBox(width: 7),
                    Text(label,
                        style: TextStyle(
                            fontSize: Type.body,
                            fontWeight: FontWeight.w600,
                            color: ink)),
                    if (on) ...[
                      const SizedBox(width: 7),
                      Icon(CupertinoIcons.xmark, size: 15, color: ink),
                    ],
                  ]),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      height: 54,
      child: ListView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        padding: const EdgeInsets.fromLTRB(10, 3, 2, 3),
        children: [
          chip(Icons.sos_rounded, 'Help', BikeColors.danger, _help,
              solid: true),
          for (final k in NearBy.values)
            chip(k.icon, k.label, k.color, () => _look(k), on: _near == k),
        ],
      ),
    );
  }

  Widget _card(Widget child,
          {EdgeInsets padding = const EdgeInsets.fromLTRB(18, 12, 12, 12)}) =>
      Material(
        color: context.palette.surface,
        elevation: context.palette.isDark ? 0 : 6,
        shadowColor: Colors.black26,
        borderRadius: BorderRadius.circular(28),
        clipBehavior: Clip.antiAlias,
        child: Padding(padding: padding, child: child),
      );

  // ---------- The line ----------
  Widget _bar(BuildContext context, bool guided) {
    final p = context.palette;
    final l = AppLocalizations.of(context);
    final a = _ahead, stop = gps.stop;
    final range = store.rangeAfter(gps.distanceM);
    final km = Fmt.km2(gps.distanceM), time = minutesText(gps.elapsedSec);
    final (String big, String small, Color ink) = _stopped
        ? (
            gps.state == RideTrackState.paused ? 'Paused' : l.rideInterrupted,
            '$km km in $time',
            p.warning
          )
        : guided && a == null
            ? ('Finding the best way', (stop ?? gps.destination!).label, p.text)
            : guided
                ? (
                    minutesText(a!.sec),
                    stop != null
                        ? '${Fmt.km(a.metres)} km to ${stop.label}'
                        : '${Fmt.km(a.metres)} km left, there at ${Fmt.clock(DateTime.now().add(Duration(seconds: a.sec)))}',
                    p.success
                  )
                : (
                    '$km km',
                    range == null
                        ? '$time on the way'
                        : '$time on the way, petrol for ${range.round()} km',
                    p.text
                  );
    final line = Row(children: [
      Expanded(
        child: Semantics(
          button: true,
          hint: tr(_open ? 'Show less' : 'Show more'),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _open = !_open),
            child: Row(children: [
              Expanded(
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // A figure is never cut; it gets smaller instead.
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(big,
                            style: TextStyle(
                                fontSize: a == null && guided || _stopped
                                    ? Type.section
                                    : Type.title,
                                height: 1.15,
                                letterSpacing: -.7,
                                fontWeight: FontWeight.w800,
                                color: ink,
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ])),
                      ),
                      const SizedBox(height: 2),
                      Text(small,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: Type.label,
                              height: 1.25,
                              color: p.muted)),
                    ]),
              ),
              Padding(
                padding: const EdgeInsets.all(8),
                child: Icon(
                    _open
                        ? CupertinoIcons.chevron_down
                        : CupertinoIcons.chevron_up,
                    size: 21,
                    color: p.muted),
              ),
            ]),
          ),
        ),
      ),
      if (_stopped) ...[
        IconButton.filled(
            tooltip: l.resume,
            style: IconButton.styleFrom(
                backgroundColor: p.text,
                foregroundColor: p.surface,
                fixedSize: const Size.square(52)),
            onPressed: gps.resume,
            icon: const Icon(CupertinoIcons.play_fill, size: 22)),
        const SizedBox(width: 6),
      ],
      FilledButton(
        style: FilledButton.styleFrom(
            backgroundColor: BikeColors.danger,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            minimumSize: const Size(64, 52)),
        onPressed: () => actions.endTrip(context),
        child: const Text('End'),
      ),
    ]);
    return GestureDetector(
      onVerticalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v.abs() > 80) setState(() => _open = v < 0);
      },
      child: _card(AnimatedSize(
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        onEnd: _measure,
        child: !_open
            ? line
            : SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  line,
                  const SizedBox(height: 14),
                  _figures(context),
                  const SizedBox(height: 14),
                  _switches(context, guided),
                ]),
              ),
      )),
    );
  }

  Widget _figures(BuildContext context) {
    final p = context.palette;
    final kmpl = store.mileageKmpl;
    final rate = store.fuelPricePaise;
    final range = store.rangeAfter(gps.distanceM);
    final cost = kmpl == null || kmpl <= 0 || rate == null
        ? null
        : gps.distanceM / 1000 / kmpl * rate;
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final (value, label) in [
        (Fmt.km2(gps.distanceM), 'km so far'),
        (Fmt.duration(gps.elapsedSec), 'total'),
        if (gps.movingSec > 30)
          ('${(gps.distanceM / gps.movingSec * 3.6).round()}', 'average'),
        if (cost != null) (Fmt.rsWhole(cost), 'petrol'),
        if (range != null) ('${range.round()}', 'km of petrol left'),
      ])
        Expanded(
          child: Padding(
            padding: const EdgeInsetsDirectional.only(end: 6),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(value,
                    style: const TextStyle(
                        fontSize: Type.section,
                        letterSpacing: -.4,
                        fontWeight: FontWeight.w700,
                        fontFeatures: [FontFeature.tabularFigures()])),
              ),
              Text(label,
                  style: TextStyle(fontSize: Type.small, color: p.muted)),
            ]),
          ),
        ),
    ]);
  }

  Widget _switches(BuildContext context, bool guided) {
    final p = context.palette;
    final l = AppLocalizations.of(context);
    Widget one(IconData icon, String label, VoidCallback go) => Expanded(
          child: Semantics(
            button: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: go,
              child: Column(children: [
                Container(
                    width: 54,
                    height: 54,
                    decoration:
                        BoxDecoration(color: p.fill, shape: BoxShape.circle),
                    child: Icon(icon, size: 24, color: p.text)),
                const SizedBox(height: 5),
                Text(label,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontSize: Type.small,
                        height: 1.2,
                        fontWeight: FontWeight.w600)),
              ]),
            ),
          ),
        );
    return ValueListenableBuilder(
      valueListenable: MapLooks.chosen,
      builder: (context, _, __) {
        final looks = MapLook.values.where(MapLooks.may).toList();
        final look = MapLooks.of(context);
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _stopped
              ? one(CupertinoIcons.play_fill, l.resume, gps.resume)
              : one(CupertinoIcons.pause_fill, l.pauseRide, gps.pause),
          if (guided)
            one(
                _voice
                    ? CupertinoIcons.speaker_2_fill
                    : CupertinoIcons.speaker_slash_fill,
                _voice ? 'Voice on' : 'Voice off',
                () => setState(() => _voice = !_voice))
          else
            one(CupertinoIcons.arrow_branch, 'Where to?',
                () => actions.whereTo(context)),
          if (hasGoogleMap && looks.length > 1)
            one(
                CupertinoIcons.layers_alt_fill,
                look.label,
                () => MapLooks.choose(
                    looks[(looks.indexOf(look) + 1) % looks.length])),
          if (guided && gps.stop != null)
            one(CupertinoIcons.xmark, 'Skip the stop', () {
              setState(() => _ahead = null);
              gps.stopFirst(null);
            })
          else if (guided)
            one(CupertinoIcons.xmark, 'Stop directions',
                () => _endGuidance('Directions stopped. The trip goes on.')),
        ]);
      },
    );
  }

  // ---------- Near by ----------
  Widget _nearCards(BuildContext context, bool guided) {
    final p = context.palette;
    final kind = _near!, places = _places;
    if (places == null || _why != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: _card(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
          places == null
              ? const SizedBox(
                  height: 60,
                  child: Center(child: CupertinoActivityIndicator()))
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                      Text(_why!,
                          style: const TextStyle(
                              fontSize: Type.body, height: 1.35)),
                      const SizedBox(height: 12),
                      FilledButton(
                          onPressed: () => MapsService.searchInGoogleMaps(
                              kind.words, gps.lastLat, gps.lastLng),
                          child: const Text('Look in Google Maps')),
                      TextButton(
                          onPressed: () => _look(kind, again: true),
                          child: const Text('Try again')),
                    ]),
        ),
      );
    }
    // As high as three lines of the rider's own letters and a button.
    final scale = MediaQuery.textScalerOf(context).scale(100) / 100;
    return SizedBox(
      height: 92 + 74 * scale,
      child: PageView.builder(
        controller: _pages,
        itemCount: places.length,
        onPageChanged: (i) {
          _wait();
          setState(() => _picked = i);
        },
        itemBuilder: (context, i) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          child: _place(context, places[i], guided, p),
        ),
      ),
    );
  }

  Widget _place(BuildContext context, Place at, bool guided, BikePalette p) {
    final lat = gps.lastLat ?? at.lat, lng = gps.lastLng ?? at.lng;
    final far = BikeCalc.haversineMeters(lat, lng, at.lat, at.lng);
    final away =
        far < 950 ? '${(far / 50).ceil() * 50} m' : '${Fmt.km(far)} km';
    final where = whereabouts(lat, lng, gps.lastBearing, at, away);
    return _card(
      padding: const EdgeInsets.fromLTRB(18, 12, 12, 12),
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(own(at.label),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                fontSize: Type.section,
                letterSpacing: -.4,
                fontWeight: FontWeight.w700)),
        // Which side it lies on is known once the bike has moved.
        Text(gps.distanceM < 60 ? away : where,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                fontSize: Type.label, fontWeight: FontWeight.w600)),
        Text.rich(
            TextSpan(children: [
              if (at.openNow case final open?)
                TextSpan(
                    text: open ? 'Open now' : 'Closed now',
                    style: TextStyle(
                        color: open ? p.success : p.danger,
                        fontWeight: FontWeight.w600)),
              if (at.openNow != null && at.rating != null)
                const TextSpan(text: '   '),
              if (at.rating case final r?)
                TextSpan(text: '★ ${r.toStringAsFixed(1)}'),
              if (at.openNow == null && at.rating == null)
                TextSpan(text: own(at.address)),
            ]),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: Type.label, color: p.muted)),
        const Spacer(),
        Row(children: [
          Expanded(
            child: FilledButton(
                style: FilledButton.styleFrom(
                    minimumSize: const Size(64, Touch.second)),
                onPressed: () => _goTo(at),
                child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(!hasGoogleMap || !store.plans.may('navigation')
                        ? 'Directions'
                        : guided
                            ? 'Stop there first'
                            : 'Go there'))),
          ),
          if (at.phone case final phone?) ...[
            const SizedBox(width: 8),
            IconButton(
                tooltip: tr('Call'),
                style: IconButton.styleFrom(
                    backgroundColor: p.fill,
                    fixedSize: const Size.square(Touch.second)),
                onPressed: () => callNumber(context, phone),
                icon: Icon(CupertinoIcons.phone_fill, size: 20, color: p.text)),
          ],
        ]),
      ]),
    );
  }

  /// A trip that another phone, or this one before, has left open.
  Widget _elsewhere() => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: _card(
          padding: const EdgeInsets.all(16),
          Column(mainAxisSize: MainAxisSize.min, children: [
            Callout(
              color: context.palette.warning,
              icon: CupertinoIcons.exclamationmark_triangle_fill,
              child: const Text(
                  'A trip is open, but this phone is not recording it. End it to start a new one.',
                  style: TextStyle(fontSize: Type.label, height: 1.4)),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                    backgroundColor: BikeColors.danger,
                    minimumSize: const Size(64, Touch.button)),
                onPressed: () => actions.endTrip(context),
                icon: const Icon(CupertinoIcons.stop_fill, size: 19),
                label: const Text('End trip'),
              ),
            ),
          ]),
        ),
      );

  Widget _status(BuildContext context, bool here) {
    final p = context.palette;
    final l = AppLocalizations.of(context);
    final paused = gps.state == RideTrackState.paused;
    final (text, color) = !here
        ? ('Not recorded here', p.warning)
        : paused
            ? ('Paused', p.muted)
            : gps.state == RideTrackState.interrupted
                ? (l.rideInterrupted, p.warning)
                : switch (gps.gpsQuality) {
                    'good' => (l.gpsGood, p.success),
                    'denied' => (l.gpsDenied, p.danger),
                    'acquiring' => (l.gpsAcquiring, p.muted),
                    'approximate' => ('Not precise', p.warning),
                    _ => (l.gpsWeak, p.warning),
                  };
    return Semantics(
      liveRegion: true,
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
            color: p.glass, borderRadius: BorderRadius.circular(22)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 8),
          Text('Trip ${store.todaysTrips.length + 1}',
              style: const TextStyle(
                  fontSize: Type.label, fontWeight: FontWeight.w700)),
          const SizedBox(width: 8),
          Flexible(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: Text(text,
                  key: ValueKey(text),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: Type.small,
                      fontWeight: FontWeight.w600,
                      color: color)),
            ),
          ),
        ]),
      ),
    );
  }
}
