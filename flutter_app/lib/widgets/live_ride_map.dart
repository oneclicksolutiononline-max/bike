import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../theme.dart';

/// Live Google Map card replacing the old decorative _VectorMapPainter.
/// - Displays real measured GPS track segments (separate polylines across gaps/pauses)
/// - Displays optional planned route in a distinct dashed style
/// - Supports free panning and explicit true-fix Recenter
/// - Falls back to a neutral coordinate grid (NEVER fake streets!) if tiles/key are unavailable
class LiveRideMapCard extends StatefulWidget {
  final List<List<({double lat, double lng})>> recordedSegments;
  final List<({double lat, double lng})> plannedPath;
  final double? currentLat;
  final double? currentLng;
  final String badgeLabel;
  final bool isPaused;
  final bool forceFallbackGrid;
  final double height;
  final VoidCallback? onRecenterPressed;

  const LiveRideMapCard({
    super.key,
    required this.recordedSegments,
    this.plannedPath = const [],
    this.currentLat,
    this.currentLng,
    required this.badgeLabel,
    this.isPaused = false,
    this.forceFallbackGrid = false,
    this.height = 240,
    this.onRecenterPressed,
  });

  @override
  State<LiveRideMapCard> createState() => _LiveRideMapCardState();
}

class _LiveRideMapCardState extends State<LiveRideMapCard> {
  GoogleMapController? _controller;
  bool _follow = true;
  bool _mapFailed = false;

  LatLng? get _focusTarget {
    if (widget.currentLat != null && widget.currentLng != null) {
      return LatLng(widget.currentLat!, widget.currentLng!);
    }
    for (final seg in widget.recordedSegments.reversed) {
      if (seg.isNotEmpty) return LatLng(seg.last.lat, seg.last.lng);
    }
    if (widget.plannedPath.isNotEmpty) {
      return LatLng(widget.plannedPath.first.lat, widget.plannedPath.first.lng);
    }
    return null;
  }

  @override
  void didUpdateWidget(covariant LiveRideMapCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_follow &&
        _controller != null &&
        widget.currentLat != null &&
        widget.currentLng != null) {
      if (oldWidget.currentLat != widget.currentLat ||
          oldWidget.currentLng != widget.currentLng) {
        _controller!.animateCamera(CameraUpdate.newLatLng(
            LatLng(widget.currentLat!, widget.currentLng!)));
      }
    }
  }

  Future<void> _recenter() async {
    setState(() => _follow = true);
    widget.onRecenterPressed?.call();
    final t = _focusTarget;
    if (t != null && _controller != null) {
      await _controller!.animateCamera(CameraUpdate.newLatLngZoom(t, 16));
    }
  }

  @override
  Widget build(BuildContext context) {
    final target = _focusTarget;
    final useFallback =
        widget.forceFallbackGrid || _mapFailed || target == null;

    final polylines = <Polyline>{};
    if (widget.plannedPath.length >= 2) {
      polylines.add(Polyline(
        polylineId: const PolylineId('planned'),
        points: widget.plannedPath.map((p) => LatLng(p.lat, p.lng)).toList(),
        color: BikeColors.primaryLightBar.withValues(alpha: 0.85),
        width: 4,
        patterns: [PatternItem.dash(18), PatternItem.gap(10)],
      ));
    }
    for (int i = 0; i < widget.recordedSegments.length; i++) {
      final seg = widget.recordedSegments[i];
      if (seg.length < 2) continue;
      polylines.add(Polyline(
        polylineId: PolylineId('seg_$i'),
        points: seg.map((p) => LatLng(p.lat, p.lng)).toList(),
        color: BikeColors.activeGreen,
        width: 5,
        jointType: JointType.round,
        startCap: Cap.roundCap,
        endCap: Cap.roundCap,
      ));
    }

    final markers = <Marker>{};
    if (widget.recordedSegments.isNotEmpty &&
        widget.recordedSegments.first.isNotEmpty) {
      final s = widget.recordedSegments.first.first;
      markers.add(Marker(
        markerId: const MarkerId('start'),
        position: LatLng(s.lat, s.lng),
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
      ));
    }
    if (widget.currentLat != null && widget.currentLng != null) {
      markers.add(Marker(
        markerId: const MarkerId('current'),
        position: LatLng(widget.currentLat!, widget.currentLng!),
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
      ));
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: SizedBox(
        height: widget.height,
        child: Stack(
          children: [
            if (!useFallback)
              Listener(
                onPointerMove: (_) {
                  if (_follow) setState(() => _follow = false);
                },
                child: GoogleMap(
                  initialCameraPosition:
                      CameraPosition(target: target, zoom: 15.5),
                  onMapCreated: (c) => _controller = c,
                  polylines: polylines,
                  markers: markers,
                  myLocationButtonEnabled: false,
                  zoomControlsEnabled: false,
                  compassEnabled: true,
                  mapToolbarEnabled: false,
                  onTap: (_) {},
                ),
              )
            else
              Container(
                color: const Color(0xFF10192A),
                child: CustomPaint(
                  size: Size.infinite,
                  painter: _NeutralCoordGridPainter(
                    recordedSegments: widget.recordedSegments,
                    plannedPath: widget.plannedPath,
                  ),
                ),
              ),
            // Live status pill (top-left)
            Positioned(
              left: 12,
              top: 12,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                decoration: BoxDecoration(
                  color: (widget.isPaused
                          ? const Color(0xFF3B2806)
                          : const Color(0xFF0E2921))
                      .withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(
                      color: (widget.isPaused
                              ? Colors.amber
                              : BikeColors.activeGreen)
                          .withValues(alpha: 0.4)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.circle,
                        size: 8,
                        color: widget.isPaused
                            ? Colors.amber
                            : BikeColors.activeGreen),
                    const SizedBox(width: 6),
                    Text(
                      widget.badgeLabel,
                      style: TextStyle(
                        color: widget.isPaused
                            ? const Color(0xFFFFD08C)
                            : const Color(0xFF6EE7B7),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (useFallback)
              Positioned(
                left: 12,
                bottom: 12,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    target == null
                        ? 'Waiting for GPS fix…'
                        : 'Coordinate grid (offline / no map tiles)',
                    style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                        fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            // True-fix Recenter button (bottom-right)
            Positioned(
              right: 12,
              bottom: 12,
              child: Material(
                color: (_follow ? BikeColors.primary : const Color(0xFF121A2A))
                    .withValues(alpha: 0.92),
                shape: CircleBorder(
                    side: BorderSide(
                        color: Colors.white.withValues(alpha: 0.18))),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: _recenter,
                  child: const SizedBox(
                    width: 48,
                    height: 48,
                    child: Icon(Icons.my_location_rounded,
                        size: 21, color: Colors.white),
                  ),
                ),
              ),
            ),
            // Toggle grid view for battery/offline clarity
            if (!widget.forceFallbackGrid && target != null)
              Positioned(
                right: 12,
                top: 12,
                child: Material(
                  color: const Color(0xFF121A2A).withValues(alpha: 0.8),
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => setState(() => _mapFailed = !_mapFailed),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 6),
                      child: Icon(
                        _mapFailed
                            ? Icons.map_outlined
                            : Icons.grid_4x4_rounded,
                        size: 16,
                        color: Colors.white70,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Neutral coordinate grid showing ONLY genuine recorded/planned points.
/// Zero fabricated roads, rivers, or street names.
class _NeutralCoordGridPainter extends CustomPainter {
  final List<List<({double lat, double lng})>> recordedSegments;
  final List<({double lat, double lng})> plannedPath;

  _NeutralCoordGridPainter(
      {required this.recordedSegments, required this.plannedPath});

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.06)
      ..strokeWidth = 1;
    for (double x = 0; x < size.width; x += 32) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = 0; y < size.height; y += 32) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final allPts = <({double lat, double lng})>[
      ...plannedPath,
      for (final seg in recordedSegments) ...seg,
    ];
    if (allPts.isEmpty) return;

    double minLat = allPts.first.lat;
    double maxLat = allPts.first.lat;
    double minLng = allPts.first.lng;
    double maxLng = allPts.first.lng;
    for (final p in allPts) {
      minLat = math.min(minLat, p.lat);
      maxLat = math.max(maxLat, p.lat);
      minLng = math.min(minLng, p.lng);
      maxLng = math.max(maxLng, p.lng);
    }

    final pad = 28.0;
    final latSpan = math.max(0.001, maxLat - minLat);
    final lngSpan = math.max(0.001, maxLng - minLng);

    Offset toCanvas(({double lat, double lng}) p) {
      final nx = (p.lng - minLng) / lngSpan;
      final ny = (p.lat - minLat) / latSpan;
      return Offset(pad + nx * (size.width - pad * 2),
          size.height - pad - ny * (size.height - pad * 2));
    }

    if (plannedPath.length >= 2) {
      final path = Path()
        ..moveTo(
            toCanvas(plannedPath.first).dx, toCanvas(plannedPath.first).dy);
      for (final p in plannedPath.skip(1)) {
        final o = toCanvas(p);
        path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = BikeColors.primaryLightBar.withValues(alpha: 0.65)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
    }

    for (final seg in recordedSegments) {
      if (seg.isEmpty) continue;
      if (seg.length == 1) {
        canvas.drawCircle(
            toCanvas(seg.first), 5, Paint()..color = BikeColors.activeGreen);
        continue;
      }
      final path = Path()
        ..moveTo(toCanvas(seg.first).dx, toCanvas(seg.first).dy);
      for (final p in seg.skip(1)) {
        final o = toCanvas(p);
        path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = BikeColors.activeGreen
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
      canvas.drawCircle(toCanvas(seg.last), 6, Paint()..color = Colors.white);
      canvas.drawCircle(
          toCanvas(seg.last), 4, Paint()..color = BikeColors.activeGreen);
    }
  }

  @override
  bool shouldRepaint(covariant _NeutralCoordGridPainter oldDelegate) => true;
}
