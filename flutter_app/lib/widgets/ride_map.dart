import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart' as fm;
import 'package:google_maps_flutter/google_maps_flutter.dart' as g;
import 'package:latlong2/latlong.dart' as ll;
import 'package:shared_preferences/shared_preferences.dart';
import '../theme.dart';
import 'motion.dart';

typedef GeoPoint = ({double lat, double lng});

/// True when this build carries a Google Maps key. Without one the map is
/// OpenStreetMap, which has a single look.
const hasGoogleMap = bool.fromEnvironment('GOOGLE_MAPS');

enum MapLook {
  map('Map'),
  satellite('Satellite'),
  tilted('3D');

  final String label;
  const MapLook(this.label);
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

  static MapLook of(BuildContext context) =>
      chosen.value ??
      (context.palette.isDark ? MapLook.satellite : MapLook.map);

  static Future<void> choose(MapLook v) async {
    chosen.value = v;
    await (await SharedPreferences.getInstance()).setInt(_key, v.index);
  }
}

/// Map, Satellite or 3D.
class MapLookPicker extends StatelessWidget {
  const MapLookPicker({super.key});

  @override
  Widget build(BuildContext context) {
    if (!hasGoogleMap) return const SizedBox.shrink();
    final p = context.palette;
    return ValueListenableBuilder(
      valueListenable: MapLooks.chosen,
      builder: (context, _, __) {
        final now = MapLooks.of(context);
        return Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
              color: p.glass, borderRadius: BorderRadius.circular(22)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (final v in MapLook.values)
              Semantics(
                button: true,
                selected: v == now,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => MapLooks.choose(v),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    height: 38,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                        color: v == now ? p.text : p.text.withValues(alpha: 0),
                        borderRadius: BorderRadius.circular(19)),
                    child: Text(v.label,
                        textScaler: TextScaler.noScaling,
                        style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: v == now ? p.bg : p.text)),
                  ),
                ),
              ),
          ]),
        );
      },
    );
  }
}

/// The recorded route on a map. The line is only what was really recorded;
/// pauses and lost signal stay open.
class RideMap extends StatefulWidget {
  final List<List<GeoPoint>> segments;
  final List<GeoPoint> planned;

  /// Where the bike is now. The map follows it until moved by hand.
  final GeoPoint? here;
  final double bearing;

  /// A still picture inside a scrolling page.
  final bool still;

  /// Space covered by things lying on the map.
  final EdgeInsets padding;

  const RideMap({
    super.key,
    this.segments = const [],
    this.planned = const [],
    this.here,
    this.bearing = 0,
    this.still = false,
    this.padding = EdgeInsets.zero,
  });

  @override
  State<RideMap> createState() => _RideMapState();
}

/// A route on a page. The page scrolls over it; a tap opens it full size.
class RouteCard extends StatelessWidget {
  final List<List<GeoPoint>> segments;
  final List<GeoPoint> planned;
  const RouteCard(
      {super.key, this.segments = const [], this.planned = const []});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    RideMap map({required bool still}) =>
        RideMap(segments: segments, planned: planned, still: still);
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
                                tooltip: 'Close',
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
        if (hasGoogleMap) ...widget.planned,
        if (widget.here != null) widget.here!,
      ];

  void _moved() {
    if (_follow && !widget.still) setState(() => _follow = false);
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
            Text('Finding GPS', style: TextStyle(fontSize: 15, color: p.muted)),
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
          right: 12,
          bottom: widget.padding.bottom + 26,
          child: AnimatedScale(
            scale: _follow ? 0 : 1,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutBack,
            child: Material(
              color: p.surface,
              elevation: 3,
              shape: const CircleBorder(),
              child: IconButton(
                tooltip: 'Centre the map',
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
  static const _night =
      '[{"elementType":"geometry","stylers":[{"color":"#1b2128"}]},'
      '{"elementType":"labels.text.fill","stylers":[{"color":"#9aa3ae"}]},'
      '{"elementType":"labels.text.stroke","stylers":[{"color":"#12161b"}]},'
      '{"featureType":"road","elementType":"geometry","stylers":[{"color":"#313a44"}]},'
      '{"featureType":"road.highway","elementType":"geometry","stylers":[{"color":"#4d5a68"}]},'
      '{"featureType":"poi.park","elementType":"geometry","stylers":[{"color":"#1f3429"}]},'
      '{"featureType":"water","elementType":"geometry","stylers":[{"color":"#14324a"}]}]';

  static g.BitmapDescriptor? _arrow, _from, _to;
  g.GoogleMapController? _c;
  bool _moving = false;

  static g.LatLng _ll(GeoPoint p) => g.LatLng(p.lat, p.lng);

  @override
  void initState() {
    super.initState();
    if (_arrow == null) unawaited(_drawPins());
  }

  Future<void> _drawPins() async {
    final d = ui.PlatformDispatcher.instance.views.first.devicePixelRatio;
    Future<g.BitmapDescriptor> pin(
        double size, void Function(Canvas, Offset, double) draw) async {
      final rec = ui.PictureRecorder();
      final px = size * d;
      draw(Canvas(rec)..scale(d), Offset(size / 2, size / 2), size / 2);
      final img = await rec.endRecording().toImage(px.round(), px.round());
      final b = await img.toByteData(format: ui.ImageByteFormat.png);
      return g.BitmapDescriptor.bytes(b!.buffer.asUint8List(),
          imagePixelRatio: d);
    }

    void dot(Canvas c, Offset o, double r, Color color) {
      c.drawCircle(o, r - 1, Paint()..color = Colors.white);
      c.drawCircle(o, r - 4, Paint()..color = color);
    }

    _from = await pin(20, (c, o, r) => dot(c, o, r, BikeColors.activeGreen));
    _to = await pin(20, (c, o, r) => dot(c, o, r, BikeColors.reserve));
    _arrow = await pin(44, (c, o, r) {
      c.drawCircle(
          o, r - 1, Paint()..color = BikeColors.primary.withValues(alpha: .28));
      c.drawCircle(o, r - 5, Paint()..color = Colors.white);
      c.drawPath(
          Path()
            ..moveTo(o.dx, o.dy - 10)
            ..lineTo(o.dx + 8, o.dy + 8)
            ..lineTo(o.dx, o.dy + 4)
            ..lineTo(o.dx - 8, o.dy + 8)
            ..close(),
          Paint()..color = BikeColors.primary);
    });
    if (mounted) setState(() {});
  }

  double get _tilt => widget.look == MapLook.tilted ? 60 : 0;
  double get _zoom => widget.look == MapLook.tilted ? 17.5 : 16.5;

  Future<void> _aim() async {
    final c = _c;
    if (c == null || !mounted) return;
    final here = widget.view.here;
    _moving = true;
    try {
      if (here != null) {
        await c.animateCamera(g.CameraUpdate.newCameraPosition(g.CameraPosition(
            target: _ll(here),
            zoom: _zoom,
            tilt: _tilt,
            bearing: widget.look == MapLook.tilted ? widget.view.bearing : 0)));
      } else {
        final lat = widget.all.map((p) => p.lat),
            lng = widget.all.map((p) => p.lng);
        final south = lat.reduce(math.min), north = lat.reduce(math.max);
        final west = lng.reduce(math.min), east = lng.reduce(math.max);
        await c.animateCamera(g.CameraUpdate.newLatLngBounds(
            g.LatLngBounds(
                southwest: g.LatLng(south, west),
                northeast: g.LatLng(math.max(north, south + 0.0008),
                    math.max(east, west + 0.0008))),
            36));
      }
    } catch (_) {
      // The map was closed meanwhile.
    }
  }

  @override
  void didUpdateWidget(_GoogleRide old) {
    super.didUpdateWidget(old);
    if (old.look != widget.look ||
        (widget.follow && old.view.here != widget.view.here) ||
        (widget.view.here == null && old.all.length != widget.all.length)) {
      unawaited(_aim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.view;
    final lines = v.segments.where((s) => s.length > 1).toList();
    final first = v.segments.where((s) => s.isNotEmpty).firstOrNull?.first;
    final last = v.segments.where((s) => s.isNotEmpty).lastOrNull?.last;
    return g.GoogleMap(
      initialCameraPosition: g.CameraPosition(
          target: _ll(v.here ?? widget.all[widget.all.length ~/ 2]),
          zoom: v.here == null ? 13 : _zoom,
          tilt: _tilt),
      onMapCreated: (c) {
        _c = c;
        widget.onReady(_aim);
        unawaited(_aim());
      },
      mapType: widget.look == MapLook.map ? g.MapType.normal : g.MapType.hybrid,
      style: widget.dark && widget.look == MapLook.map ? _night : null,
      padding: v.padding,
      compassEnabled: false,
      mapToolbarEnabled: false,
      zoomControlsEnabled: false,
      myLocationButtonEnabled: false,
      scrollGesturesEnabled: !v.still,
      zoomGesturesEnabled: !v.still,
      rotateGesturesEnabled: !v.still,
      tiltGesturesEnabled: !v.still,
      gestureRecognizers: v.still
          ? const {}
          : {
              Factory<OneSequenceGestureRecognizer>(
                  () => EagerGestureRecognizer())
            },
      onCameraMoveStarted: () {
        if (!_moving) widget.onMoved();
      },
      onCameraIdle: () => _moving = false,
      polylines: {
        if (v.planned.length > 1)
          g.Polyline(
              polylineId: const g.PolylineId('plan'),
              points: v.planned.map(_ll).toList(),
              color: BikeColors.blue,
              width: 7),
        for (final (i, s) in lines.indexed) ...[
          g.Polyline(
              polylineId: g.PolylineId('edge$i'),
              points: s.map(_ll).toList(),
              color: Colors.white,
              width: 9,
              zIndex: 1),
          g.Polyline(
              polylineId: g.PolylineId('line$i'),
              points: s.map(_ll).toList(),
              color: BikeColors.primary,
              width: 6,
              zIndex: 2),
        ],
      },
      markers: {
        if (first != null && _from != null)
          g.Marker(
              markerId: const g.MarkerId('from'),
              position: _ll(first),
              icon: _from!,
              anchor: const Offset(.5, .5)),
        if (v.here != null && _arrow != null)
          g.Marker(
              markerId: const g.MarkerId('here'),
              position: _ll(v.here!),
              icon: _arrow!,
              rotation: v.bearing,
              flat: true,
              zIndexInt: 3,
              anchor: const Offset(.5, .5))
        else if (last != null && _to != null)
          g.Marker(
              markerId: const g.MarkerId('to'),
              position: _ll(last),
              icon: _to!,
              anchor: const Offset(.5, .5)),
      },
    );
  }
}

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
    if (here == null) {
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
    if ((widget.follow && old.view.here != widget.view.here) ||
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
          fm.TileLayer(
            urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
            userAgentPackageName: 'com.mybike.my_bike',
            maxNativeZoom: 19,
            tileBuilder: p.isDark ? fm.darkModeTileBuilder : null,
          ),
          fm.PolylineLayer(polylines: [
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
          fm.MarkerLayer(markers: [
            if (route.isNotEmpty)
              fm.Marker(
                  point: _ll(route.first.first),
                  width: 18,
                  height: 18,
                  child: _dot(BikeColors.activeGreen)),
            if (v.here != null)
              fm.Marker(
                  point: _ll(v.here!), width: 80, height: 80, child: _arrow())
            else if (route.isNotEmpty)
              fm.Marker(
                  point: _ll(route.last.last),
                  width: 18,
                  height: 18,
                  child: _dot(BikeColors.reserve)),
          ]),
        ],
      ),
      // Credit required by the map's licence.
      Positioned(
        right: 0,
        bottom: v.padding.bottom,
        child: const IgnorePointer(
          child: ColoredBox(
            color: Color(0xB3FFFFFF),
            child: Padding(
              padding: EdgeInsets.fromLTRB(6, 2, 10, 3),
              child: Text('© OpenStreetMap contributors',
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(fontSize: 10, color: Colors.black)),
            ),
          ),
        ),
      ),
    ]);
  }
}
