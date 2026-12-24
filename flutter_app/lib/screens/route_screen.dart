import 'dart:async';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:geolocator/geolocator.dart';
import '../core/calc.dart';
import '../services/maps_service.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/ios_ui.dart';
import '../widgets/motion.dart';
import '../widgets/ride_map.dart';
import 'ride_actions.dart';
import 'where_to_screen.dart' show minutesText;
import '../widgets/words.dart';
import '../layout.dart';

/// Ways to one place, with their time, distance and petrol.
class RouteScreen extends StatefulWidget {
  final RideActions actions;
  final Place to;
  final Position? from;
  const RouteScreen(
      {super.key, required this.actions, required this.to, this.from});

  @override
  State<RouteScreen> createState() => _RouteScreenState();
}

class _RouteScreenState extends State<RouteScreen> {
  List<RouteOption>? _ways;
  String? _error;
  int _pick = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() => _error = _ways = null);
    final at = widget.from ?? await MapsService.whereAmI(ask: true);
    if (!mounted) return;
    if (at == null) {
      setState(() => _error = 'Turn on location to see the way from here.');
      return;
    }
    final r = await MapsService.routes(widget.actions.store.api, at, widget.to);
    if (!mounted) return;
    setState(() {
      _ways = r.routes;
      _pick = 0;
      _error = r.error ??
          (r.routes.isEmpty ? 'No way for a two-wheeler was found.' : null);
    });
  }

  void _go() {
    final to = widget.to;
    final ways = _ways ?? const [];
    final way = _pick < ways.length ? ways[_pick] : null;
    final riding = widget.actions.recordingHere;
    if (riding) {
      unawaited(widget.actions.gps.headFor((
        label: to.label,
        lat: to.lat,
        lng: to.lng,
        token: way?.token ?? '',
      )));
    }
    Navigator.of(context).popUntil((r) => r.isFirst);
    riding ? widget.actions.showTrip?.call() : widget.actions.beginTo(to, way);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final ways = _ways ?? const <RouteOption>[];
    final way = _pick < ways.length ? ways[_pick] : null;
    final to = widget.to;
    final riding = widget.actions.recordingHere;
    return AppPage(
      title: to.label,
      children: [
        if (to.address.isNotEmpty) ...[
          Text(to.address,
              style: TextStyle(
                  fontSize: Type.label, height: 1.35, color: p.muted)),
          const SizedBox(height: 12),
        ],
        if (hasGoogleMap && way != null) ...[
          RouteCard(planned: BikeCalc.decodePolyline(way.line)),
          const SizedBox(height: 10),
        ],
        if (_error != null) ...[
          Panel(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_error!,
                  style: const TextStyle(fontSize: Type.body, height: 1.4)),
              TextButton(onPressed: _load, child: const Text('Try again')),
            ]),
          ),
        ] else if (_ways == null)
          const LoadingBlock()
        else
          for (final (i, w) in ways.indexed) _way(context, i, w),
        if (to.usualSec != null) _usual(context, to, way),
        const SizedBox(height: 4),
        if (!riding || hasGoogleMap)
          FilledButton.icon(
              onPressed: _ways == null && _error == null ? null : _go,
              icon: const Icon(CupertinoIcons.play_fill, size: 19),
              label: Text(riding ? 'Go here now' : 'Start trip')),
        const SizedBox(height: 10),
        OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
                minimumSize: const Size(64, Touch.button),
                backgroundColor: p.surface),
            onPressed: () => MapsService.openGoogleMaps(to),
            icon: const Icon(CupertinoIcons.arrow_turn_up_right, size: 19),
            label: const Text('Directions in Google Maps')),
      ],
    );
  }

  Widget _way(BuildContext context, int i, RouteOption w) {
    final p = context.palette;
    final on = i == _pick;
    final store = widget.actions.store;
    final fuel = BikeCalc.estimateFuelForDistance(
        distanceM: w.distanceM,
        mileageKmpl: store.mileageKmpl,
        fuelPricePaisePerL: store.fuelPricePaise);
    final slow = w.freeSec == null ? 0 : w.durationSec - w.freeSec!;
    final tag = w.fastest
        ? 'Fastest'
        : w.shortest
            ? 'Shortest'
            : null;
    return Semantics(
      selected: on,
      child: Pressable(
        onTap: () => setState(() => _pick = i),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                    width: 2.5, color: on ? BikeColors.primary : p.surface)),
            child: Row(children: [
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(minutesText(w.durationSec),
                          style: const TextStyle(
                              fontSize: Type.title,
                              letterSpacing: -1.1,
                              fontWeight: FontWeight.w700)),
                      if (w.description.isNotEmpty)
                        Text('By ${w.description}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: Type.label, color: p.muted)),
                      if (slow >= 120)
                        Text('${minutesText(slow)} more because of traffic',
                            style: TextStyle(
                                fontSize: Type.label, color: p.warning)),
                    ]),
              ),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text('${Fmt.km(w.distanceM)} km',
                    style: const TextStyle(
                        fontSize: Type.heading, fontWeight: FontWeight.w600)),
                if (fuel.fuelCostPaise != null)
                  Text('${Fmt.rsWhole(fuel.fuelCostPaise)} petrol',
                      style: TextStyle(fontSize: Type.label, color: p.muted)),
                if (tag != null)
                  Text(tag,
                      style: TextStyle(
                          fontSize: Type.label,
                          fontWeight: FontWeight.w600,
                          color: p.success)),
              ]),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _usual(BuildContext context, Place to, RouteOption? way) {
    final usual = to.usualSec!;
    final range = to.quickestSec != null &&
            to.slowestSec != null &&
            to.slowestSec! - to.quickestSec! > 180
        ? ', between ${minutesText(to.quickestSec!)} and ${minutesText(to.slowestSec!)}'
        : '';
    final gap = way == null ? 0 : way.durationSec - usual;
    return Panel(
      child: Row(children: [
        Icon(CupertinoIcons.clock_fill, size: 22, color: context.palette.muted),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
              'You usually need ${minutesText(usual)}$range.${gap > 240 ? ' Today looks slower.' : gap < -240 ? ' Today looks quicker.' : ''}',
              style: const TextStyle(fontSize: Type.label, height: 1.4)),
        ),
      ]),
    );
  }
}
