import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_navigation_flutter/google_navigation_flutter.dart';
import '../services/maps_service.dart';
import '../theme.dart';
import 'ios_ui.dart';
import 'ride_map.dart';
import '../state/plans.dart';

/// What is still ahead.
typedef Ahead = ({int sec, int metres});

/// Google's own turn-by-turn guidance for two-wheelers: lanes, flyovers and
/// turns on the map and by voice. Only in builds with a Google key.
class GuidedMap extends StatefulWidget {
  final Place to;

  /// Google's token for the way the rider chose, or empty for the best way.
  final String token;
  final EdgeInsets padding;
  final bool voice;
  final ValueChanged<Ahead> onAhead;
  final VoidCallback onArrived;

  /// Guidance could not start; the text says why.
  final ValueChanged<String> onFailed;
  const GuidedMap(
      {super.key,
      required this.to,
      this.token = '',
      required this.padding,
      required this.voice,
      required this.onAhead,
      required this.onArrived,
      required this.onFailed});

  @override
  State<GuidedMap> createState() => _GuidedMapState();
}

class _GuidedMapState extends State<GuidedMap> {
  GoogleNavigationViewController? _c;
  final _subs = <StreamSubscription<Object?>>[];
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
    MapLooks.chosen.addListener(_look);
  }

  @override
  void dispose() {
    MapLooks.chosen.removeListener(_look);
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    unawaited(_close());
    super.dispose();
  }

  static Future<void> _close() async {
    try {
      if (await GoogleMapsNavigator.isInitialized()) {
        await GoogleMapsNavigator.stopGuidance();
        await GoogleMapsNavigator.clearDestinations();
        await GoogleMapsNavigator.cleanup();
      }
    } catch (_) {}
  }

  Future<void> _open() async {
    try {
      if (!await GoogleMapsNavigator.areTermsAccepted() &&
          !await GoogleMapsNavigator.showTermsAndConditionsDialog(
              'Directions', 'My Bike')) {
        return _fail('Directions need Google\'s terms to be accepted.');
      }
      await GoogleMapsNavigator.initializeNavigationSession(
          taskRemovedBehavior: TaskRemovedBehavior.continueService);
      if (!mounted) return await _close();
      setState(() => _ready = true);
      _subs
        ..add(GoogleMapsNavigator.setOnArrivalListener((_) {
          if (mounted) widget.onArrived();
        }))
        ..add(GoogleMapsNavigator.setOnRemainingTimeOrDistanceChangedListener(
            (e) {
          if (mounted) {
            widget.onAhead((
              sec: e.remainingTime.round(),
              metres: e.remainingDistance.round()
            ));
          }
        },
            remainingTimeThresholdSeconds: 15,
            remainingDistanceThresholdMeters: 50));
      await _guide();
    } on SessionInitializationException catch (_) {
      _fail('Directions could not start. Check the Google key and location.');
    } catch (_) {
      _fail('Directions could not start.');
    }
  }

  Future<void> _guide() async {
    final to = widget.to;
    var status = NavigationRouteStatus.unknown;
    if (widget.token.isNotEmpty) {
      try {
        status = await GoogleMapsNavigator.setDestinationsWithToken(
            DestinationsWithToken(
                routeToken: widget.token,
                travelMode: NavigationTravelMode.twoWheeler,
                displayOptions:
                    NavigationDisplayOptions(showDestinationMarkers: true)));
      } catch (_) {
        // The best way is asked for below.
      }
      if (!mounted) return;
    }
    if (status != NavigationRouteStatus.statusOk) {
      status = await GoogleMapsNavigator.setDestinations(Destinations(
        waypoints: [
          NavigationWaypoint.withLatLngTarget(
              title: to.label,
              target: LatLng(latitude: to.lat, longitude: to.lng)),
        ],
        displayOptions: NavigationDisplayOptions(showDestinationMarkers: true),
        routingOptions: RoutingOptions(
            travelMode: NavigationTravelMode.twoWheeler,
            routingStrategy: NavigationRoutingStrategy.defaultBest,
            alternateRoutesStrategy: NavigationAlternateRoutesStrategy.all),
      ));
    }
    if (!mounted) return;
    if (status != NavigationRouteStatus.statusOk) {
      return _fail(switch (status) {
        NavigationRouteStatus.networkError => 'No internet for directions.',
        NavigationRouteStatus.routeNotFound =>
          'No way for a two-wheeler was found.',
        NavigationRouteStatus.quotaExceeded ||
        NavigationRouteStatus.quotaCheckFailed ||
        NavigationRouteStatus.apiKeyNotAuthorized =>
          'The Google key does not allow directions yet.',
        NavigationRouteStatus.locationUnavailable ||
        NavigationRouteStatus.locationUnknown =>
          'Directions are waiting for GPS. Try again outside.',
        _ => 'Directions could not start.',
      });
    }
    Plans.used('navigation');
    await _sound();
    await GoogleMapsNavigator.startGuidance();
    await _follow();
  }

  void _fail(String why) {
    if (mounted) widget.onFailed(why);
  }

  Future<void> _sound() =>
      GoogleMapsNavigator.setAudioGuidance(NavigationAudioGuidanceSettings(
          isBluetoothAudioEnabled: true,
          isVibrationEnabled: true,
          guidanceType: widget.voice
              ? NavigationAudioGuidanceType.alertsAndGuidance
              : NavigationAudioGuidanceType.silent));

  Future<void> _follow() async =>
      _c?.followMyLocation(CameraPerspective.tilted);

  void _look() {
    if (mounted) {
      unawaited(_c?.setMapType(mapType: mapTypeOf(MapLooks.of(context))));
    }
  }

  @override
  void didUpdateWidget(GuidedMap old) {
    super.didUpdateWidget(old);
    if (!_ready) return;
    if (old.voice != widget.voice) unawaited(_sound());
    if (old.to.lat != widget.to.lat ||
        old.to.lng != widget.to.lng ||
        old.token != widget.token) {
      unawaited(_guide());
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) return const Center(child: LoadingBlock());
    return GoogleMapsNavigationView(
      onViewCreated: (c) async {
        _c = c;
        try {
          await c.setMyLocationEnabled(true);
          await c.setNavigationFooterEnabled(false);
          await c.setSpeedometerEnabled(false);
          await c.setSpeedLimitIconEnabled(true);
          await _follow();
        } catch (_) {}
      },
      initialMapType: mapTypeOf(MapLooks.of(context)),
      initialPadding: widget.padding,
      initialNavigationUIEnabledPreference:
          NavigationUIEnabledPreference.automatic,
      initialForceNightMode: context.palette.isDark
          ? NavigationForceNightMode.forceNight
          : NavigationForceNightMode.auto,
      initialZoomControlsEnabled: false,
      initialMapToolbarEnabled: false,
      gestureRecognizers: mapGestures,
    );
  }
}
