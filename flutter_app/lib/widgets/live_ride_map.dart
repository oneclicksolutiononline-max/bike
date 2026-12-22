import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../theme.dart';

/// Street map with the recorded route. Uses OpenStreetMap, so it needs no key.
/// The line is only what was really recorded; pauses and lost signal stay open.
class LiveRideMapCard extends StatefulWidget {
  final List<List<({double lat, double lng})>> recordedSegments;
  final List<({double lat, double lng})> plannedPath;
  final double? currentLat;
  final double? currentLng;
  final double height;

  const LiveRideMapCard({
    super.key,
    required this.recordedSegments,
    this.plannedPath = const [],
    this.currentLat,
    this.currentLng,
    this.height = 240,
  });

  @override
  State<LiveRideMapCard> createState() => _LiveRideMapCardState();
}

class _LiveRideMapCardState extends State<LiveRideMapCard> {
  final _map = MapController();
  bool _ready = false;
  bool _follow = true;

  static LatLng _ll(({double lat, double lng}) p) => LatLng(p.lat, p.lng);

  bool get _live => widget.currentLat != null && widget.currentLng != null;
  LatLng get _here => LatLng(widget.currentLat!, widget.currentLng!);

  List<LatLng> get _all => [
        for (final s in widget.recordedSegments) ...s.map(_ll),
        ...widget.plannedPath.map(_ll),
        if (_live) _here,
      ];

  @override
  void didUpdateWidget(LiveRideMapCard old) {
    super.didUpdateWidget(old);
    if (_ready &&
        _follow &&
        _live &&
        (old.currentLat != widget.currentLat ||
            old.currentLng != widget.currentLng)) {
      _map.move(_here, _map.camera.zoom);
    }
  }

  void _recenter() {
    setState(() => _follow = true);
    if (_live) {
      _map.move(_here, 16);
    } else {
      _map.fitCamera(_fit());
    }
  }

  CameraFit _fit() => CameraFit.coordinates(
      coordinates: _all, padding: const EdgeInsets.all(34), maxZoom: 16.5);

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

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final all = _all;
    final route = [
      for (final s in widget.recordedSegments)
        if (s.isNotEmpty) s
    ];
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: SizedBox(
        height: widget.height,
        child: all.isEmpty
            ? ColoredBox(
                color: p.fill,
                child: Center(
                  child: Text('Waiting for GPS',
                      style: TextStyle(fontSize: 15, color: p.muted)),
                ),
              )
            : Stack(children: [
                FlutterMap(
                  mapController: _map,
                  options: MapOptions(
                    initialCenter: _live ? _here : all.first,
                    initialZoom: 16,
                    initialCameraFit: _live || all.length < 2 ? null : _fit(),
                    backgroundColor: p.fill,
                    onMapReady: () => _ready = true,
                    onPositionChanged: (_, byHand) {
                      if (byHand && _follow) setState(() => _follow = false);
                    },
                    interactionOptions: const InteractionOptions(
                        flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
                  ),
                  children: [
                    TileLayer(
                      urlTemplate:
                          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'com.mybike.my_bike',
                      maxNativeZoom: 19,
                      tileBuilder: p.isDark ? darkModeTileBuilder : null,
                    ),
                    PolylineLayer(polylines: [
                      if (widget.plannedPath.length > 1)
                        Polyline(
                          points: widget.plannedPath.map(_ll).toList(),
                          color: p.muted,
                          strokeWidth: 4,
                          pattern:
                              StrokePattern.dashed(segments: const [10, 8]),
                        ),
                      for (final s in route)
                        if (s.length > 1)
                          Polyline(
                            points: s.map(_ll).toList(),
                            color: BikeColors.primary,
                            strokeWidth: 5,
                          ),
                    ]),
                    MarkerLayer(markers: [
                      if (route.isNotEmpty)
                        Marker(
                            point: _ll(route.first.first),
                            width: 18,
                            height: 18,
                            child: _dot(BikeColors.activeGreen)),
                      if (_live)
                        Marker(
                            point: _here,
                            width: 24,
                            height: 24,
                            child: _dot(BikeColors.primary))
                      else if (route.isNotEmpty)
                        Marker(
                            point: _ll(route.last.last),
                            width: 18,
                            height: 18,
                            child: _dot(BikeColors.reserve)),
                    ]),
                  ],
                ),
                // Credit required by the map's licence.
                const Positioned(
                  right: 0,
                  bottom: 0,
                  child: IgnorePointer(
                    child: ColoredBox(
                      color: Color(0xB3FFFFFF),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(6, 2, 10, 3),
                        child: Text('© OpenStreetMap contributors',
                            textScaler: TextScaler.noScaling,
                            style:
                                TextStyle(fontSize: 10, color: Colors.black)),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 12,
                  top: 12,
                  child: Material(
                    color: p.surface,
                    elevation: 2,
                    shape: const CircleBorder(),
                    child: IconButton(
                      tooltip: 'Centre the map',
                      onPressed: _recenter,
                      icon: Icon(CupertinoIcons.location_fill,
                          size: 19,
                          color: _follow ? BikeColors.primary : p.text),
                    ),
                  ),
                ),
              ]),
      ),
    );
  }
}
