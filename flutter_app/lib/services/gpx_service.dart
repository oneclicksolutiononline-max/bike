import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'app_lock.dart';

/// User-initiated GPX export for a rider's own recorded GPS segments.
class GpxService {
  static String buildGpx({
    required String rideName,
    required List<Map<String, dynamic>> points,
  }) {
    final buf = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln(
          '<gpx version="1.1" creator="My Bike" xmlns="http://www.topografix.com/GPX/1/1">')
      ..writeln('  <trk>')
      ..writeln('    <name>${_esc(rideName)}</name>');

    int? curSeg;
    for (final p in points) {
      final seg = (p['segment_index'] as int?) ?? 0;
      if (curSeg == null || seg != curSeg) {
        if (curSeg != null) buf.writeln('    </trkseg>');
        buf.writeln('    <trkseg>');
        curSeg = seg;
      }
      final lat = p['lat'];
      final lng = p['lng'];
      final timeMs = (p['time_ms'] as num?)?.toInt();
      final iso = timeMs != null
          ? DateTime.fromMillisecondsSinceEpoch(timeMs, isUtc: true)
              .toIso8601String()
          : null;
      buf.write('      <trkpt lat="$lat" lon="$lng">');
      if (iso != null) buf.write('<time>$iso</time>');
      buf.writeln('</trkpt>');
    }
    if (curSeg != null) buf.writeln('    </trkseg>');
    buf
      ..writeln('  </trk>')
      ..writeln('</gpx>');
    return buf.toString();
  }

  static Future<void> shareRideGpx(
      String rideId, String title, List<Map<String, dynamic>> points) async {
    final gpx = buildGpx(rideName: title, points: points);
    final dir = await getTemporaryDirectory();
    final safeId = rideId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final file = File('${dir.path}/my-bike-$safeId.gpx');
    await file.writeAsString(gpx, flush: true);
    AppLock.excuseOnce();
    await Share.shareXFiles([XFile(file.path)], text: 'My Bike GPX — $title');
  }

  static String _esc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');
}
