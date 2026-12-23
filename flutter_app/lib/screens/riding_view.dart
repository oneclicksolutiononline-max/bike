import 'dart:async';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import '../core/calc.dart';
import '../l10n/app_localizations.dart';
import '../services/gps_tracker.dart';
import '../services/maps_service.dart';
import '../state/bike_store.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/guided_map.dart';
import '../widgets/ios_ui.dart';
import '../widgets/motion.dart';
import '../widgets/ride_map.dart';
import 'ride_actions.dart';
import 'where_to_screen.dart' show minutesText;
import '../widgets/words.dart';
import '../l10n/tongue.dart';
import '../layout.dart';

/// A trip in progress: the map fills the screen, the figures lie on it.
class RidingView extends StatefulWidget {
  final BikeStore store;
  final GpsTracker gps;
  final RideActions actions;
  const RidingView(
      {super.key,
      required this.store,
      required this.gps,
      required this.actions});

  @override
  State<RidingView> createState() => _RidingViewState();
}

class _RidingViewState extends State<RidingView> {
  BikeStore get store => widget.store;
  GpsTracker get gps => widget.gps;
  RideActions get actions => widget.actions;
  bool _voice = true;
  Ahead? _ahead;

  void _endGuidance(String text, {bool error = false}) {
    setState(() => _ahead = null);
    unawaited(gps.headFor(null));
    showSnack(context, text, error: error);
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    // Held sideways the figures go to the side of the map, not over all of it.
    final beside = Room.of(context).low && Room.of(context).wide;
    final here = actions.recordingHere;
    final plan = gps.plannedLine;
    final at = gps.lastLat != null && gps.lastLng != null
        ? (lat: gps.lastLat!, lng: gps.lastLng!)
        : null;
    final goal = gps.destination;
    final guided =
        hasGoogleMap && goal != null && store.plans.may('navigation');
    return Stack(fit: StackFit.expand, children: [
      if (here && guided)
        GuidedMap(
          to: Place(label: goal.label, lat: goal.lat, lng: goal.lng),
          token: goal.token,
          voice: _voice,
          padding: beside
              ? const EdgeInsets.only(right: 370)
              : EdgeInsets.only(top: pad.top, bottom: pad.bottom + 216),
          onAhead: (a) => setState(() => _ahead = a),
          onArrived: () => _endGuidance('You have arrived at ${goal.label}.'),
          onFailed: (why) => _endGuidance(why, error: true),
        )
      else if (here)
        RideMap(
          segments: gps.segments,
          planned: plan.isEmpty ? const [] : BikeCalc.decodePolyline(plan),
          here: at,
          bearing: gps.lastBearing,
          padding: beside
              ? const EdgeInsets.only(right: 370)
              : EdgeInsets.only(top: pad.top + 60, bottom: pad.bottom + 196),
        )
      else
        ColoredBox(color: context.palette.bg),
      // Google's own banner with the next turn is on top while guided.
      if (!guided)
        Positioned(
          left: 12,
          right: 12,
          top: pad.top + 8,
          child: Row(children: [
            Expanded(
                child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: _status(context, here))),
            const SizedBox(width: 8),
            if (here) ...[
              const MapLookPicker(),
              const SizedBox(width: 8),
              Material(
                color: context.palette.glass,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: IconButton(
                    tooltip: tr('Petrol pumps near me'),
                    constraints:
                        const BoxConstraints.tightFor(width: 44, height: 44),
                    onPressed: () =>
                        actions.whereTo(context, near: 'gas_station'),
                    icon: Icon(Icons.local_gas_station_rounded,
                        size: 21, color: context.palette.text)),
              ),
            ],
          ]),
        ),
      Positioned(
        left: beside ? null : 10,
        width: beside ? 350 : null,
        right: 10,
        bottom: pad.bottom + 2,
        child: Reveal(child: Centred(most: 480, child: _panel(context, here))),
      ),
    ]);
  }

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

  /// Time left, arrival and the switches for guidance.
  Widget _way(BuildContext context) {
    final p = context.palette;
    final a = _ahead;
    final arrive =
        a == null ? null : DateTime.now().add(Duration(seconds: a.sec));
    Widget button(IconData icon, String label, VoidCallback go) => IconButton(
        tooltip: tr(label),
        visualDensity: VisualDensity.compact,
        onPressed: go,
        icon: Icon(icon, size: 22, color: p.text));
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(children: [
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
                a == null
                    ? 'Finding the best way'
                    : '${minutesText(a.sec)}, ${Fmt.km(a.metres)} km left',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: Type.heading,
                    letterSpacing: -.4,
                    fontWeight: FontWeight.w700,
                    color: p.success)),
            Text(
                arrive == null
                    ? gps.destination!.label
                    : '${gps.destination!.label} at ${Fmt.clock(arrive)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: Type.small, color: p.muted)),
          ]),
        ),
        button(
            _voice
                ? CupertinoIcons.speaker_2_fill
                : CupertinoIcons.speaker_slash_fill,
            _voice ? 'Turn the voice off' : 'Turn the voice on',
            () => setState(() => _voice = !_voice)),
        button(Icons.local_gas_station_rounded, 'Petrol pumps near me',
            () => actions.whereTo(context, near: 'gas_station')),
        button(CupertinoIcons.xmark, 'Stop the directions',
            () => _endGuidance('Directions stopped. The trip goes on.')),
      ]),
    );
  }

  Widget _panel(BuildContext context, bool here) {
    final p = context.palette;
    final l = AppLocalizations.of(context);
    final stopped = gps.state == RideTrackState.paused ||
        gps.state == RideTrackState.interrupted;
    final speed = stopped ? 0 : ((gps.lastSpeedMps ?? 0) * 3.6).round();
    final kmpl = store.mileageKmpl;
    final rate = store.fuelPricePaise;
    final cost = kmpl == null || kmpl <= 0 || rate == null
        ? null
        : gps.distanceM / 1000 / kmpl * rate;
    Widget pair(String value, String label) => Text.rich(
        TextSpan(children: [
          TextSpan(
              text: value,
              style: TextStyle(
                  fontSize: Type.heading,
                  fontWeight: FontWeight.w700,
                  color: p.text)),
          TextSpan(text: ' $label'),
        ]),
        style: TextStyle(
            fontSize: Type.label,
            color: p.muted,
            fontFeatures: const [FontFeature.tabularFigures()]));

    return Material(
      color: p.surface.withValues(alpha: .97),
      elevation: p.isDark ? 0 : 6,
      shadowColor: Colors.black26,
      borderRadius: BorderRadius.circular(28),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (here) ...[
            if (hasGoogleMap && gps.destination != null) _way(context),
            MediaQuery.withNoTextScaling(
              child: Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Semantics(
                      label: tr('$speed kilometres per hour'),
                      excludeSemantics: true,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(end: speed.toDouble()),
                        duration: const Duration(milliseconds: 600),
                        curve: Curves.easeOut,
                        builder: (_, v, __) => Text('${v.round()}',
                            style: const TextStyle(
                                fontSize: Type.ride,
                                height: 1,
                                letterSpacing: -3.4,
                                fontWeight: FontWeight.w800,
                                fontFeatures: [FontFeature.tabularFigures()])),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text('km/h',
                        style: TextStyle(
                            fontSize: Type.body,
                            fontWeight: FontWeight.w600,
                            color: p.muted)),
                    const Spacer(),
                    Text(Fmt.km2(gps.distanceM),
                        style: const TextStyle(
                            fontSize: Type.display,
                            letterSpacing: -1,
                            fontWeight: FontWeight.w700,
                            fontFeatures: [FontFeature.tabularFigures()])),
                    const SizedBox(width: 5),
                    Text('km',
                        style: TextStyle(
                            fontSize: Type.body,
                            fontWeight: FontWeight.w600,
                            color: p.muted)),
                  ]),
            ),
            const SizedBox(height: 6),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              for (final x in [
                pair(Fmt.duration(gps.elapsedSec), 'total'),
                if (gps.movingSec > 30)
                  pair('${(gps.distanceM / gps.movingSec * 3.6).round()}',
                      'average'),
                if (cost != null) pair(Fmt.rsWhole(cost), 'petrol'),
              ])
                Flexible(
                    child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: FittedBox(fit: BoxFit.scaleDown, child: x))),
            ]),
            const SizedBox(height: 14),
          ] else
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Callout(
                color: p.warning,
                icon: CupertinoIcons.exclamationmark_triangle_fill,
                child: const Text(
                    'A trip is open, but this phone is not recording it. End it to start a new one.',
                    style: TextStyle(fontSize: Type.label, height: 1.4)),
              ),
            ),
          Row(children: [
            if (here) ...[
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                      minimumSize: const Size(64, Touch.button)),
                  onPressed: stopped ? gps.resume : gps.pause,
                  icon: Icon(
                      stopped
                          ? CupertinoIcons.play_fill
                          : CupertinoIcons.pause_fill,
                      size: 19),
                  label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(stopped ? l.resume : l.pauseRide)),
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                    backgroundColor: BikeColors.danger,
                    minimumSize: const Size(64, Touch.button)),
                onPressed: () => actions.endTrip(context),
                icon: const Icon(CupertinoIcons.stop_fill, size: 19),
                label: const FittedBox(
                    fit: BoxFit.scaleDown, child: Text('End trip')),
              ),
            ),
          ]),
        ]),
      ),
    );
  }
}
