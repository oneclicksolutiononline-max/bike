import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter_map/flutter_map.dart' as fm;
import 'package:google_navigation_flutter/google_navigation_flutter.dart' as g;
import 'package:latlong2/latlong.dart' as ll;
import 'package:shared_preferences/shared_preferences.dart';
import '../theme.dart';
import 'motion.dart';
import 'near_by.dart';
import 'words.dart';
import '../l10n/tongue.dart';
import '../layout.dart';
import '../state/plans.dart';

typedef GeoPoint = ({double lat, double lng});

/// True when this build carries a Google Maps key. Without one the map is
/// OpenStreetMap, which has a single look.
const hasGoogleMap = bool.fromEnvironment('GOOGLE_MAPS');

enum MapLook {
  map('Map', CupertinoIcons.map),
  satellite('Satellite', CupertinoIcons.globe),
  tilted('3D', CupertinoIcons.cube);

  final String label;
  final IconData icon;
  const MapLook(this.label, this.icon);
}

/// How the rider likes the map. Null until they choose.
class MapLooks {
  static const _key = 'mb_map_look';
  static final chosen = ValueNotifier<MapLook?>(null);

  static Future<void> load() async {
    final i = (await SharedPreferences.getInstance()).getInt(_key);
    if (i != null && i < MapLook.values.length)
      chosen.value = MapLook.values[i];
  }

  static MapLook of(BuildContext context) {
    final want = chosen.value ??
        (context.palette.isDark ? MapLook.satellite : MapLook.map);
    return may(want) ? want : MapLook.map;
  }

  /// Whether the plan has this look of the map.
  static bool may(MapLook v) =>
      v == MapLook.map ||
      (Plans.now?.may(v == MapLook.satellite ? 'satellite' : 'maps3d') ?? true);

  static Future<void> choose(MapLook v) async {
    chosen.value = v;
    await (await SharedPreferences.getInstance()).setInt(_key, v.index);
  }
}

/// One small button with the look of the map; its list has the others.
class MapLookPicker extends StatelessWidget {
  /// Changed in tests, which have no key for Google's map.
  @visibleForTesting
  static bool available = hasGoogleMap;
  const MapLookPicker({super.key});

  @override
  Widget build(BuildContext context) {
    if (!available) return const SizedBox.shrink();
    final p = context.palette;
    return ValueListenableBuilder(
      valueListenable: MapLooks.chosen,
      builder: (context, _, __) {
        final now = MapLooks.of(context);
        final looks = MapLook.values.where(MapLooks.may).toList();
        if (looks.length < 2) return const SizedBox.shrink();
        return PopupMenuButton<MapLook>(
          tooltip: tr('Look of the map'),
          onSelected: MapLooks.choose,
          position: PopupMenuPosition.under,
          offset: const Offset(0, 6),
          color: p.surface,
          surfaceTintColor: Colors.transparent,
          elevation: 8,
          constraints: const BoxConstraints(minWidth: 180),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          itemBuilder: (_) => [
            for (final v in looks)
              PopupMenuItem(
                value: v,
                height: 50,
                child: Row(children: [
                  Icon(v.icon, size: 20, color: p.text),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(v.label,
                        style: TextStyle(
                            fontSize: Type.body,
                            fontWeight:
                                v == now ? FontWeight.w700 : FontWeight.w500,
                            color: p.text)),
                  ),
                  if (v == now)
                    Icon(CupertinoIcons.checkmark_alt,
                        size: 20, color: p.accent),
                ]),
              ),
          ],
          child: Container(
            height: 44,
            padding: const EdgeInsetsDirectional.only(start: 13, end: 11),
            // Not see-through: a satellite picture behind it is busy.
            decoration: BoxDecoration(
                color: p.surface, borderRadius: BorderRadius.circular(22)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(now.icon, size: 18, color: p.text),
              const SizedBox(width: 7),
              Text(now.label,
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                      fontSize: Type.small,
                      fontWeight: FontWeight.w600,
                      color: p.text)),
              const SizedBox(width: 5),
              Icon(CupertinoIcons.chevron_down, size: 13, color: p.muted),
            ]),
          ),
        );
      },
    );
  }
}

/// The recorded route on a map. The line is only what was really recorded;
/// pauses and lost signal stay open.
class RideMap extends StatefulWidget {
  final List<List<GeoPoint>> segments;

  /// Straight lines across parts without a position; drawn as dashes.
  final List<List<GeoPoint>> guesses;
  final List<GeoPoint> planned;

  /// Where the bike is now. The map follows it until moved by hand.
  final GeoPoint? here;
  final double bearing;

  /// A still picture inside a scrolling page.
  final bool still;

  /// Space covered by things lying on the map.
  final EdgeInsets padding;

  /// Places near the rider. While they are shown the map does not follow.
  final Pins? pins;

  /// In greys, so that only the way and the rider have a colour.
  final bool silver;

  const RideMap({
    super.key,
    this.segments = const [],
    this.guesses = const [],
    this.planned = const [],
    this.here,
    this.bearing = 0,
    this.still = false,
    this.padding = EdgeInsets.zero,
    this.pins,
    this.silver = false,
  });

  /// Draws the map in the pictures of the booklet, which have no internet.
  static fm.TileBuilder? drawn;

  @override
  State<RideMap> createState() => _RideMapState();
}

/// A route on a page. The page scrolls over it; a tap opens it full size.
class RouteCard extends StatelessWidget {
  final List<List<GeoPoint>> segments, guesses;
  final List<GeoPoint> planned;
  const RouteCard(
      {super.key,
      this.segments = const [],
      this.guesses = const [],
      this.planned = const []});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    RideMap map({required bool still}) => RideMap(
        segments: segments,
        guesses: guesses,
        planned: planned,
        still: still,
        silver: still);
    return Pressable(
      label: 'Open the map',
      onTap: () => Navigator.of(context, rootNavigator: true)
          .push(CupertinoPageRoute<void>(
              fullscreenDialog: true,
              builder: (context) => Scaffold(
                    body: Stack(fit: StackFit.expand, children: [
                      map(still: false),
                      Positioned(
                        left: 12,
                        right: 12,
                        top: MediaQuery.paddingOf(context).top + 8,
                        child: Row(children: [
                          Material(
                            color: p.glass,
                            shape: const CircleBorder(),
                            child: IconButton(
                                tooltip: tr('Close'),
                                onPressed: () => Navigator.pop(context),
                                icon: Icon(CupertinoIcons.xmark,
                                    size: 20, color: p.text)),
                          ),
                          const Spacer(),
                          const MapLookPicker(),
                        ]),
                      ),
                    ]),
                  ))),
      child: SizedBox(
        height: 330,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: Stack(fit: StackFit.expand, children: [
            map(still: true),
            Positioned(
              right: 12,
              top: 12,
              child: Container(
                width: 42,
                height: 42,
                decoration:
                    BoxDecoration(color: p.glass, shape: BoxShape.circle),
                child: Icon(CupertinoIcons.arrow_up_left_arrow_down_right,
                    size: 18, color: p.text),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _RideMapState extends State<RideMap> {
  bool _follow = true;
  void Function()? _recenter;

  List<GeoPoint> get _all => [
        for (final s in widget.segments) ...s,
        for (final s in widget.guesses) ...s,
        if (hasGoogleMap) ...widget.planned,
        if (widget.here != null) widget.here!,
      ];

  void _moved() {
    if (_follow && !widget.still && widget.pins == null) {
      setState(() => _follow = false);
    }
  }

  @override
  void didUpdateWidget(RideMap old) {
    super.didUpdateWidget(old);
    // Back to the rider once the places are closed.
    if (old.pins != null && widget.pins == null) _follow = true;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (_all.isEmpty) {
      return ColoredBox(
        color: p.fill,
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const _Searching(),
            const SizedBox(height: 12),
            Text('Finding GPS',
                style: TextStyle(fontSize: Type.label, color: p.muted)),
          ]),
        ),
      );
    }
    final map = hasGoogleMap
        ? ValueListenableBuilder(
            valueListenable: MapLooks.chosen,
            builder: (context, _, __) => _GoogleRide(
                view: widget,
                all: _all,
                follow: _follow,
                look: MapLooks.of(context),
                dark: p.isDark,
                onMoved: _moved,
                onReady: (f) => _recenter = f))
        : _StreetRide(
            view: widget,
            all: _all,
            follow: _follow,
            onMoved: _moved,
            onReady: (f) => _recenter = f);
    return Stack(fit: StackFit.expand, children: [
      IgnorePointer(ignoring: widget.still, child: map),
      if (!widget.still)
        Positioned(
          left: 12,
          bottom: widget.padding.bottom + 26,
          child: AnimatedScale(
            scale: _follow || widget.pins != null ? 0 : 1,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutBack,
            child: Material(
              color: p.surface,
              elevation: 3,
              shape: const CircleBorder(),
              child: IconButton(
                tooltip: tr('Centre the map'),
                onPressed: () {
                  setState(() => _follow = true);
                  _recenter?.call();
                },
                icon: const Icon(CupertinoIcons.location_fill,
                    size: 20, color: BikeColors.primary),
              ),
            ),
          ),
        ),
    ]);
  }
}

/// A ring that spreads once a second, with every tick of the trip's clock.
class _Searching extends StatelessWidget {
  const _Searching();

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 84,
        height: 84,
        child: Stack(alignment: Alignment.center, children: [
          TweenAnimationBuilder<double>(
            key: ValueKey(DateTime.now().second),
            tween: Tween(begin: stillness(context) ? null : 0, end: 1),
            duration: const Duration(milliseconds: 850),
            curve: Curves.easeOut,
            builder: (_, v, __) => Container(
                width: 30 + 54 * v,
                height: 30 + 54 * v,
                decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                        width: 2.5,
                        color: BikeColors.primary.withValues(alpha: 1 - v)))),
          ),
          const Icon(CupertinoIcons.location_fill,
              size: 26, color: BikeColors.primary),
        ]),
      );
}

// ---------- Google ----------
class _GoogleRide extends StatefulWidget {
  final RideMap view;
  final List<GeoPoint> all;
  final bool follow;
  final MapLook look;
  final bool dark;
  final VoidCallback onMoved;
  final ValueChanged<void Function()> onReady;
  const _GoogleRide(
      {required this.view,
      required this.all,
      required this.follow,
      required this.look,
      required this.dark,
      required this.onMoved,
      required this.onReady});

  @override
  State<_GoogleRide> createState() => _GoogleRideState();
}

class _GoogleRideState extends State<_GoogleRide> {
  static g.ImageDescriptor? _from, _to, _start, _end;
  g.GoogleMapViewController? _c;
  GooglePins? _pins;
  List<g.Polyline> _lines = const [];
  int _drawn = -1;

  static g.LatLng _ll(GeoPoint p) =>
      g.LatLng(latitude: p.lat, longitude: p.lng);
  g.CameraPerspective get _view => widget.look == MapLook.tilted
      ? g.CameraPerspective.tilted
      : g.CameraPerspective.topDownNorthUp;

  Future<void> _created(g.GoogleMapViewController c) async {
    _c = c;
    _pins = GooglePins(c);
    widget.onReady(_aim);
    try {
      if (widget.view.silver && !widget.dark) await c.setMapStyle(_silver);
      if (widget.view.here != null) await c.setMyLocationEnabled(true);
      await c.setPadding(widget.view.padding);
      await _draw();
      await _pins!.show(widget.view.pins);
      await _aim();
    } catch (_) {
      // The page was left while the map was being made.
    }
  }

  static Future<g.ImageDescriptor> _dot(Color color) async {
    final d = ui.PlatformDispatcher.instance.views.first.devicePixelRatio;
    const size = 20.0;
    final rec = ui.PictureRecorder();
    Canvas(rec)
      ..scale(d)
      ..drawCircle(const Offset(size / 2, size / 2), size / 2 - 1,
          Paint()..color = Colors.white)
      ..drawCircle(const Offset(size / 2, size / 2), size / 2 - 4,
          Paint()..color = color);
    final img = await rec
        .endRecording()
        .toImage((size * d).round(), (size * d).round());
    return g.registerBitmapImage(
        bitmap: (await img.toByteData(format: ui.ImageByteFormat.png))!,
        imagePixelRatio: d);
  }

  /// Draws what is new since the last time.
  Future<void> _draw() async {
    final c = _c;
    if (c == null || _drawn == widget.all.length) return;
    final fresh = _drawn < 0;
    _drawn = widget.all.length;
    final v = widget.view;
    final options = [
      if (v.planned.length > 1)
        g.PolylineOptions(
            points: v.planned.map(_ll).toList(),
            strokeColor: BikeColors.blue,
            strokeWidth: 8),
      for (final s in v.segments)
        if (s.length > 1) ...[
          g.PolylineOptions(
              points: s.map(_ll).toList(),
              strokeColor: Colors.white,
              strokeWidth: 10,
              zIndex: 1),
          g.PolylineOptions(
              points: s.map(_ll).toList(),
              strokeColor: BikeColors.primary,
              strokeWidth: 6,
              zIndex: 2),
        ],
      for (final s in v.guesses)
        g.PolylineOptions(
            points: s.map(_ll).toList(),
            strokeColor: BikeColors.primary,
            strokeWidth: 5,
            strokePattern: const [
              g.DashPattern(length: 18),
              g.GapPattern(length: 12)
            ],
            zIndex: 1),
    ];
    final kept = _lines.length.clamp(0, options.length);
    final updated = kept == 0
        ? const <g.Polyline?>[]
        : await c.updatePolylines([
            for (var i = 0; i < kept; i++)
              _lines[i].copyWith(options: options[i])
          ]);
    final added = kept == options.length
        ? const <g.Polyline?>[]
        : await c.addPolylines(options.sublist(kept));
    _lines = [...updated.nonNulls, ...added.nonNulls];

    final first = v.segments.where((s) => s.isNotEmpty).firstOrNull?.first;
    final last = v.segments.where((s) => s.isNotEmpty).lastOrNull?.last ??
        v.planned.lastOrNull;
    if (!fresh || (first == null && last == null)) return;
    _from ??= await _dot(BikeColors.activeGreen);
    _to ??= await _dot(BikeColors.reserve);
    if (v.silver) {
      _start ??= await _dot(BikeColors.lightText);
      _end ??= await _dot(BikeColors.primary);
    }
    g.MarkerOptions pin(GeoPoint at, g.ImageDescriptor icon) => g.MarkerOptions(
        position: _ll(at),
        icon: icon,
        anchor: const g.MarkerAnchor(u: .5, v: .5));
    await c.addMarkers([
      if (first != null) pin(first, v.silver ? _start! : _from!),
      if (v.here == null && last != null) pin(last, v.silver ? _end! : _to!),
    ]);
  }

  Future<void> _aim() async {
    final c = _c;
    if (c == null || !mounted) return;
    final v = widget.view;
    try {
      if (v.pins case final pins?) {
        await c.animateCamera(GooglePins.view(pins, v.here?.lat, v.here?.lng));
      } else if (v.here != null && !v.still) {
        // Google keeps the camera on the bike from here on.
        await c.followMyLocation(_view,
            zoomLevel: widget.look == MapLook.tilted ? 18 : 16.5);
      } else if (v.here != null) {
        await c.moveCamera(g.CameraUpdate.newLatLngZoom(_ll(v.here!), 15.5));
      } else {
        final lat = widget.all.map((p) => p.lat),
            lng = widget.all.map((p) => p.lng);
        final south = lat.reduce(math.min), west = lng.reduce(math.min);
        await c.animateCamera(g.CameraUpdate.newLatLngBounds(
            g.LatLngBounds(
                southwest: g.LatLng(latitude: south, longitude: west),
                northeast: g.LatLng(
                    latitude: math.max(lat.reduce(math.max), south + 0.0008),
                    longitude: math.max(lng.reduce(math.max), west + 0.0008))),
            padding: 36));
      }
    } catch (_) {
      // The map was closed meanwhile.
    }
  }

  @override
  void didUpdateWidget(_GoogleRide old) {
    super.didUpdateWidget(old);
    unawaited(() async {
      try {
        if (old.look != widget.look) {
          await _c?.setMapType(mapType: mapTypeOf(widget.look));
          await _aim();
        }
        final n = widget.all.length;
        final v = widget.view, was = old.view;
        if (v.padding != was.padding) await _c?.setPadding(v.padding);
        if (v.pins == null ? was.pins != null : !v.pins!.sameAs(was.pins)) {
          unawaited(_pins?.show(v.pins));
          await _aim();
        } else if (v.pins != null && v.padding != was.padding) {
          await _aim();
        }
        await _draw();
        if (widget.view.here == null && old.all.length != n) await _aim();
      } catch (_) {
        // The map was closed meanwhile.
      }
    }());
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.view;
    return g.GoogleMapsMapView(
      onViewCreated: _created,
      initialCameraPosition: g.CameraPosition(
          target: _ll(v.here ?? widget.all[widget.all.length ~/ 2]),
          zoom: v.here == null ? 13 : 16),
      initialMapType: mapTypeOf(widget.look),
      initialMapColorScheme:
          widget.dark ? g.MapColorScheme.dark : g.MapColorScheme.light,
      initialCompassEnabled: false,
      initialMapToolbarEnabled: false,
      initialZoomControlsEnabled: false,
      initialScrollGesturesEnabled: !v.still,
      initialZoomGesturesEnabled: !v.still,
      initialRotateGesturesEnabled: !v.still,
      initialTiltGesturesEnabled: !v.still,
      gestureRecognizers: v.still ? const {} : mapGestures,
      onCameraStoppedFollowingLocation: (_) => widget.onMoved(),
      onMarkerClicked: (id) => _pins?.tapped(id),
    );
  }
}

/// Google's map in light greys, without shops and stations. It is part of the
/// app, so it costs nothing.
const _silver = '['
    '{"elementType":"geometry","stylers":[{"color":"#f3f4f5"}]},'
    '{"elementType":"labels.icon","stylers":[{"visibility":"off"}]},'
    '{"elementType":"labels.text.fill","stylers":[{"color":"#6b7078"}]},'
    '{"elementType":"labels.text.stroke","stylers":[{"color":"#ffffff"}]},'
    '{"featureType":"administrative.land_parcel","stylers":[{"visibility":"off"}]},'
    '{"featureType":"poi","stylers":[{"visibility":"off"}]},'
    '{"featureType":"poi.park","elementType":"geometry","stylers":[{"visibility":"on"},{"color":"#e9ebec"}]},'
    '{"featureType":"road","elementType":"geometry","stylers":[{"color":"#ffffff"}]},'
    '{"featureType":"road.arterial","elementType":"geometry.stroke","stylers":[{"color":"#e3e5e8"}]},'
    '{"featureType":"road.highway","elementType":"geometry","stylers":[{"color":"#dcdfe3"}]},'
    '{"featureType":"transit","stylers":[{"visibility":"off"}]},'
    '{"featureType":"water","elementType":"geometry","stylers":[{"color":"#d5d9de"}]}'
    ']';

/// The same for the street map: greys, and a little lighter.
const _grey = ColorFilter.matrix([
  .16, .55, .06, 0, 58, //
  .16, .55, .06, 0, 59, //
  .16, .55, .06, 0, 61, //
  0, 0, 0, 1, 0,
]);

/// The map takes every touch that starts on it.
final mapGestures = {
  Factory<OneSequenceGestureRecognizer>(() => EagerGestureRecognizer())
};

g.MapType mapTypeOf(MapLook v) =>
    v == MapLook.map ? g.MapType.normal : g.MapType.hybrid;

// ---------- OpenStreetMap ----------
class _StreetRide extends StatefulWidget {
  final RideMap view;
  final List<GeoPoint> all;
  final bool follow;
  final VoidCallback onMoved;
  final ValueChanged<void Function()> onReady;
  const _StreetRide(
      {required this.view,
      required this.all,
      required this.follow,
      required this.onMoved,
      required this.onReady});

  @override
  State<_StreetRide> createState() => _StreetRideState();
}

class _StreetRideState extends State<_StreetRide> {
  final _map = fm.MapController();
  bool _ready = false;

  static ll.LatLng _ll(GeoPoint p) => ll.LatLng(p.lat, p.lng);

  fm.CameraFit get _fit => fm.CameraFit.coordinates(
      coordinates: widget.all.map(_ll).toList(),
      padding: widget.view.padding + const EdgeInsets.all(34),
      maxZoom: 16.5);

  void _aim() {
    if (!_ready) return;
    final here = widget.view.here;
    if (widget.view.pins case final pins?) {
      _map.fitCamera(fm.CameraFit.coordinates(coordinates: [
        if (here != null) _ll(here),
        if (pins.picked == 0)
          for (final p in pins.places.take(3)) ll.LatLng(p.lat, p.lng)
        else
          ll.LatLng(pins.places[pins.picked].lat, pins.places[pins.picked].lng),
      ], padding: widget.view.padding + const EdgeInsets.all(60), maxZoom: 16));
    } else if (here == null) {
      _map.fitCamera(_fit);
    } else {
      final pad = widget.view.padding;
      // Keeps the bike in the middle of the part that is not covered.
      _map.move(_ll(here), _map.camera.zoom < 14 ? 16 : _map.camera.zoom,
          offset: Offset(0, (pad.top - pad.bottom) / 2));
    }
  }

  @override
  void didUpdateWidget(_StreetRide old) {
    super.didUpdateWidget(old);
    final pins = widget.view.pins, was = old.view.pins;
    if (pins == null
        ? was != null
        : !pins.sameAs(was) || old.view.padding != widget.view.padding) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _aim();
      });
    } else if ((widget.follow &&
            pins == null &&
            old.view.here != widget.view.here) ||
        (widget.view.here == null && old.all.length != widget.all.length)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _aim();
      });
    }
  }

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  Widget _dot(Color color) => DecoratedBox(
      decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 3),
          boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 4)]));

  Widget _arrow() => Stack(alignment: Alignment.center, children: [
        // One pulse for each new position.
        TweenAnimationBuilder<double>(
          key: ValueKey(widget.view.here),
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 900),
          builder: (_, v, __) => Container(
              width: 34 + 46 * v,
              height: 34 + 46 * v,
              decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: BikeColors.primary.withValues(alpha: .4 * (1 - v)))),
        ),
        Container(
          width: 36,
          height: 36,
          decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              boxShadow: [BoxShadow(color: Colors.black38, blurRadius: 6)]),
          child: Transform.rotate(
              angle: widget.view.bearing * math.pi / 180,
              child: const Icon(Icons.navigation_rounded,
                  size: 22, color: BikeColors.primary)),
        ),
      ]);

  Widget _tiles(BikePalette p) => fm.TileLayer(
        urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
        userAgentPackageName: 'com.mybike.my_bike',
        maxNativeZoom: 19,
        tileBuilder:
            RideMap.drawn ?? (p.isDark ? fm.darkModeTileBuilder : null),
      );

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final v = widget.view;
    final route = v.segments.where((s) => s.isNotEmpty).toList();
    return Stack(fit: StackFit.expand, children: [
      fm.FlutterMap(
        mapController: _map,
        options: fm.MapOptions(
          initialCenter: _ll(v.here ?? widget.all.first),
          initialZoom: 16,
          initialCameraFit:
              v.here != null || widget.all.length < 2 ? null : _fit,
          backgroundColor: p.fill,
          onMapReady: () {
            _ready = true;
            widget.onReady(_aim);
            if (v.here != null) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _aim();
              });
            }
          },
          onPositionChanged: (_, byHand) {
            if (byHand) widget.onMoved();
          },
          interactionOptions: const fm.InteractionOptions(
              flags: fm.InteractiveFlag.all & ~fm.InteractiveFlag.rotate),
        ),
        children: [
          if (v.silver && !p.isDark)
            ColorFiltered(colorFilter: _grey, child: _tiles(p))
          else
            _tiles(p),
          fm.PolylineLayer(polylines: [
            for (final s in v.guesses)
              fm.Polyline(
                  points: s.map(_ll).toList(),
                  color: BikeColors.primary,
                  strokeWidth: 4,
                  pattern: fm.StrokePattern.dashed(segments: const [10, 8])),
            // A way planned by Google may only be drawn on Google's map.
            for (final s in route)
              if (s.length > 1)
                fm.Polyline(
                  points: s.map(_ll).toList(),
                  color: BikeColors.primary,
                  strokeWidth: 6,
                  borderColor: Colors.white,
                  borderStrokeWidth: 2,
                ),
          ]),
          if (v.pins case final pins?)
            fm.MarkerLayer(alignment: Alignment.topCenter, markers: [
              for (final (i, at) in pins.places.indexed)
                fm.Marker(
                    point: ll.LatLng(at.lat, at.lng),
                    width: PinPainter.size(i == pins.picked).width,
                    height: PinPainter.size(i == pins.picked).height,
                    child: GestureDetector(
                        onTap: () => pins.onPick(i),
                        child: CustomPaint(painter: PinPainter(pins.kind)))),
            ]),
          fm.MarkerLayer(markers: [
            if (route.isNotEmpty)
              fm.Marker(
                  point: _ll(route.first.first),
                  width: 18,
                  height: 18,
                  child: _dot(v.silver
                      ? BikeColors.lightText
                      : BikeColors.activeGreen)),
            if (v.here != null)
              fm.Marker(
                  point: _ll(v.here!),
                  width: v.silver ? 20 : 80,
                  height: v.silver ? 20 : 80,
                  child: v.silver ? _dot(BikeColors.blue) : _arrow())
            else if (route.isNotEmpty)
              fm.Marker(
                  point: _ll(route.last.last),
                  width: 18,
                  height: 18,
                  child:
                      _dot(v.silver ? BikeColors.primary : BikeColors.reserve)),
          ]),
        ],
      ),
      // Credit required by the map's licence.
      if (RideMap.drawn == null)
        Positioned(
          left: 0,
          bottom: v.padding.bottom,
          child: const IgnorePointer(
            child: ColoredBox(
              color: Color(0xB3FFFFFF),
              child: Padding(
                padding: EdgeInsets.fromLTRB(6, 2, 10, 3),
                child: Text('© OpenStreetMap contributors',
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(fontSize: Type.tiny, color: Colors.black)),
              ),
            ),
          ),
        ),
    ]);
  }
}
