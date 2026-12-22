import 'package:flutter/material.dart';
import '../api_client.dart';
import '../core/calc.dart';
import '../data/local_db.dart';
import '../services/gpx_service.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/live_ride_map.dart';
import 'modals.dart';

/// Trip Detail screen showing replay (real trace or coordinate grid), stops,
/// paid jobs, fuel/expenses, correction history, GPX export, and independent trace delete.
class TripDetailScreen extends StatefulWidget {
  final BikeApi api;
  final String rideId;
  final Map<String, dynamic>? initialRide;
  final VoidCallback onChanged;

  const TripDetailScreen({
    super.key,
    required this.api,
    required this.rideId,
    this.initialRide,
    required this.onChanged,
  });

  @override
  State<TripDetailScreen> createState() => _TripDetailScreenState();
}

class _TripDetailScreenState extends State<TripDetailScreen> {
  Map<String, dynamic>? _detail;
  List<List<({double lat, double lng})>> _segments = [];
  List<Map<String, dynamic>> _localPoints = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final res = await widget.api.get('/api/rides/${widget.rideId}');
    if (res.ok) _detail = res.data;

    // Load local GPS points if this ride was recorded on this phone
    final locals = await LocalDb.listLocalRides(limit: 100);
    final match = locals
        .where((r) =>
            r['server_id'] == widget.rideId || r['local_id'] == widget.rideId)
        .firstOrNull;
    if (match != null) {
      final pts = await LocalDb.getGpsPoints(match['local_id'].toString());
      _localPoints = pts;
      final segs = <List<({double lat, double lng})>>[];
      int? curSeg;
      for (final p in pts) {
        final s = (p['segment_index'] as int?) ?? 0;
        if (curSeg == null || s != curSeg) {
          segs.add([]);
          curSeg = s;
        }
        segs.last.add((
          lat: (p['lat'] as num).toDouble(),
          lng: (p['lng'] as num).toDouble()
        ));
      }
      _segments = segs;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _deleteTrace() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete GPS trace?'),
        content: const Text(
            'This removes the recorded route coordinates only. Distance totals, earnings, fuel, and expenses stay intact.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete trace')),
        ],
      ),
    );
    if (confirm != true) return;
    await widget.api.send('DELETE', '/api/rides/${widget.rideId}/trace');
    final locals = await LocalDb.listLocalRides(limit: 100);
    final match = locals
        .where((r) =>
            r['server_id'] == widget.rideId || r['local_id'] == widget.rideId)
        .firstOrNull;
    if (match != null) {
      await LocalDb.deleteGpsPoints(match['local_id'].toString());
    }
    if (!mounted) return;
    setState(() {
      _segments = [];
      _localPoints = [];
    });
    showSnack(context, 'GPS trace removed; financial history preserved.');
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final ride =
        (_detail?['ride'] as Map<String, dynamic>?) ?? widget.initialRide ?? {};
    final stops = (ride['stops'] as List?) ?? [];
    final jobs = (_detail?['jobs'] as List?) ?? [];
    final expenses = (_detail?['expenses'] as List?) ?? [];
    final auditLogs = (_detail?['audit_logs'] as List?) ?? [];
    final plannedPoly = ride['planned_polyline']?.toString() ?? '';
    final plannedPts = plannedPoly.isNotEmpty
        ? BikeCalc.decodePolyline(plannedPoly)
        : const <({double lat, double lng})>[];

    return Scaffold(
      appBar: AppBar(
        title: Text(Fmt.date(ride['business_date']?.toString()),
            style: const TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          if (_localPoints.isNotEmpty)
            IconButton(
              tooltip: 'Export GPX',
              icon: const Icon(Icons.share_location_rounded),
              onPressed: () => GpxService.shareRideGpx(widget.rideId,
                  Fmt.date(ride['business_date']?.toString()), _localPoints),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: [
                if (_segments.isNotEmpty || plannedPts.isNotEmpty)
                  LiveRideMapCard(
                    recordedSegments: _segments,
                    plannedPath: plannedPts,
                    badgeLabel: '${ride['distance_source'] ?? 'recorded'}',
                    height: 220,
                  )
                else
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(18),
                      child: Row(
                        children: [
                          Icon(Icons.route_outlined,
                              color: BikeColors.lightMuted),
                          SizedBox(width: 10),
                          Expanded(
                              child:
                                  Text('No GPS trace stored for this ride.')),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('${Fmt.km2(ride['distance_m'])} km',
                                style: const TextStyle(
                                    fontSize: 28,
                                    fontWeight: FontWeight.w800,
                                    fontFeatures: [
                                      FontFeature.tabularFigures()
                                    ])),
                            Chip(
                                label: Text(
                                    '${ride['ride_purpose'] ?? 'personal'} · ${ride['distance_source'] ?? 'odo'}')),
                          ],
                        ),
                        const Divider(height: 18),
                        _kv(
                            'Odometer distance',
                            ride['odo_distance_m'] != null
                                ? '${Fmt.km2(ride['odo_distance_m'])} km'
                                : 'Unavailable'),
                        _kv(
                            'GPS distance',
                            ride['gps_distance_m'] != null
                                ? '${Fmt.km2(ride['gps_distance_m'])} km'
                                : '—'),
                        _kv(
                            'Planned distance',
                            ride['planned_distance_m'] != null
                                ? '${Fmt.km2(ride['planned_distance_m'])} km'
                                : '—'),
                        _kv('Elapsed / Moving',
                            '${Fmt.duration((ride['elapsed_sec'] as num?)?.toInt())} / ${Fmt.duration((ride['moving_sec'] as num?)?.toInt())}'),
                        _kv('GPS gaps', '${ride['gap_count'] ?? 0}'),
                        _kv(
                            'Est. fuel used',
                            ride['est_fuel_ml'] != null
                                ? '${Fmt.litres(ride['est_fuel_ml'])} L (${Fmt.rs(ride['est_fuel_cost_paise'])})'
                                : 'Set mileage / price'),
                        if (ride['net_earnings_paise'] != null)
                          _kv('Net earnings',
                              Fmt.rs(ride['net_earnings_paise'])),
                      ],
                    ),
                  ),
                ),
                if (stops.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  const Text('Stops timeline',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  ...stops.map((raw) {
                    final st = raw as Map;
                    return Card(
                      margin: const EdgeInsets.only(bottom: 6),
                      child: ListTile(
                        leading: const Icon(Icons.place_outlined,
                            color: BikeColors.primary),
                        title: Text('${st['name'] ?? 'Stop'}',
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: st['note']?.toString().isNotEmpty == true
                            ? Text('${st['note']}')
                            : null,
                        trailing: Text(Fmt.time(st['time']?.toString())),
                      ),
                    );
                  }),
                ],
                if (jobs.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  const Text('Paid work jobs',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  ...jobs.map((raw) {
                    final j = raw as Map;
                    final workM = (j['pickup_m'] as num? ?? 0) +
                        (j['paid_m'] as num? ?? 0) +
                        (j['empty_return_m'] as num? ?? 0);
                    return Card(
                      margin: const EdgeInsets.only(bottom: 6),
                      child: ListTile(
                        leading: const Icon(Icons.payments_outlined,
                            color: BikeColors.success),
                        title: Text(
                            '${j['platform'] ?? 'rapido'} · ${Fmt.km(workM)} work km',
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(
                            'Net rcpt ${Fmt.rs(j['net_receipts_paise'])} · Fuel ${Fmt.rs(j['est_fuel_cost_paise'])}'),
                        trailing: Text(Fmt.rs(j['net_earnings_paise']),
                            style:
                                const TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    );
                  }),
                ],
                if (expenses.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  const Text('Direct expenses',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  ...expenses.map((raw) {
                    final e = raw as Map;
                    return Card(
                      margin: const EdgeInsets.only(bottom: 6),
                      child: ListTile(
                        title: Text('${e['category']}'),
                        subtitle:
                            e['note'] != null ? Text('${e['note']}') : null,
                        trailing: Text(Fmt.rs(e['amount_paise']),
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                      ),
                    );
                  }),
                ],
                if (auditLogs.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  const Text('Correction history',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  ...auditLogs.map((raw) {
                    final a = raw as Map;
                    return Card(
                      margin: const EdgeInsets.only(bottom: 6),
                      child: ListTile(
                        dense: true,
                        leading: const Icon(Icons.history_rounded, size: 18),
                        title: Text('${a['reason'] ?? a['action']}'),
                        subtitle: Text(Fmt.time(a['created_at']?.toString())),
                      ),
                    );
                  }),
                ],
                if (_localPoints.isNotEmpty ||
                    ((_detail?['trace_backup']?['chunks'] as num?) ?? 0) >
                        0) ...[
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: _deleteTrace,
                    icon: const Icon(Icons.delete_outline_rounded,
                        color: BikeColors.danger),
                    label: const Text('Delete GPS trace only',
                        style: TextStyle(color: BikeColors.danger)),
                  ),
                ],
              ],
            ),
    );
  }

  Widget _kv(String label, String val) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: const TextStyle(fontSize: 13.5)),
            Text(val,
                style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()])),
          ],
        ),
      );
}
