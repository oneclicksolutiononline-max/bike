import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../api_client.dart';
import '../core/calc.dart';
import '../data/local_db.dart';
import '../l10n/app_localizations.dart';
import '../services/gpx_service.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/ios_ui.dart';
import '../widgets/live_ride_map.dart';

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
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final res = await widget.api.get('/api/rides/${widget.rideId}');
    if (res.ok) _detail = res.data;
    _error = res.ok ? null : res.error;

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
    final l = AppLocalizations.of(context);
    final ok = await confirmDialog(context,
        title: l.deleteTraceTitle,
        message: l.deleteTraceBody,
        action: l.deleteTraceBtn,
        destructive: true);
    if (!ok) return;
    final res =
        await widget.api.send('DELETE', '/api/rides/${widget.rideId}/trace');
    // Keep the phone copy unless the server copy is gone too.
    if (!res.ok && res.status != 404) {
      if (mounted) showSnack(context, res.error, error: true);
      return;
    }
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
    showSnack(context, l.traceRemovedMsg);
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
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

    final purpose = Fmt.purpose(ride['ride_purpose']);
    String? kmOrNull(String k) =>
        ride[k] == null ? null : '${Fmt.km2(ride[k] as num?)} km';

    return AppPage(
      title: Fmt.dayTitle(ride['business_date']?.toString()),
      onRefresh: _load,
      trailing: _localPoints.isEmpty
          ? null
          : IconButton(
              tooltip: l.exportGpx,
              icon: Icon(CupertinoIcons.share,
                  size: 23, color: context.palette.accent),
              onPressed: () => GpxService.shareRideGpx(widget.rideId,
                  Fmt.date(ride['business_date']?.toString()), _localPoints),
            ),
      children: _loading && _detail == null
          ? const [LoadingBlock()]
          : [
              if (_error != null) ...[
                Callout(
                    color: context.palette.warning,
                    icon: CupertinoIcons.exclamationmark_triangle_fill,
                    child: Text('Some details could not be loaded. $_error')),
                const SizedBox(height: 14),
              ],
              if (_segments.isNotEmpty || plannedPts.isNotEmpty) ...[
                LiveRideMapCard(
                  recordedSegments: _segments,
                  plannedPath: plannedPts,
                  badgeLabel: _segments.isEmpty ? 'Planned route' : 'Recorded',
                  height: 240,
                ),
                const SizedBox(height: 14),
              ],
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(purpose,
                          style: TextStyle(
                              fontSize: 14, color: context.palette.muted)),
                      const SizedBox(height: 2),
                      BigNumber(Fmt.km2(ride['distance_m'] as num?), 'km',
                          size: 38),
                      const SizedBox(height: 2),
                      Text(
                          'Measured by ${Fmt.distanceSource(ride['distance_source'])}',
                          style: TextStyle(
                              fontSize: 13.5, color: context.palette.muted)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Section(
                header: 'Details',
                separatorIndent: 16,
                footer: _segments.isEmpty ? l.noGpsTrace : null,
                children: [
                  if (ride['start_place']?.toString().isNotEmpty == true)
                    RowTile(title: 'From', value: '${ride['start_place']}'),
                  if (ride['end_place']?.toString().isNotEmpty == true)
                    RowTile(title: 'To', value: '${ride['end_place']}'),
                  if (ride['elapsed_sec'] != null)
                    RowTile(
                        title: l.elapsedTime,
                        value:
                            Fmt.duration((ride['elapsed_sec'] as num).toInt())),
                  if (ride['moving_sec'] != null)
                    RowTile(
                        title: l.movingTime,
                        value:
                            Fmt.duration((ride['moving_sec'] as num).toInt())),
                  if (kmOrNull('odo_distance_m') != null)
                    RowTile(
                        title: l.odoDistance,
                        value: kmOrNull('odo_distance_m')),
                  if (kmOrNull('gps_distance_m') != null)
                    RowTile(
                        title: l.gpsDistance,
                        value: kmOrNull('gps_distance_m')),
                  if (kmOrNull('planned_distance_m') != null)
                    RowTile(
                        title: l.plannedDistance,
                        value: kmOrNull('planned_distance_m')),
                  if (((ride['gap_count'] as num?) ?? 0) > 0)
                    RowTile(title: l.gpsGaps, value: '${ride['gap_count']}'),
                  RowTile(
                      title: l.estFuelUsed,
                      value: ride['est_fuel_ml'] == null
                          ? '—'
                          : '${Fmt.litres(ride['est_fuel_ml'] as num?)} L · ${Fmt.rs(ride['est_fuel_cost_paise'] as num?)}'),
                  if (ride['net_earnings_paise'] != null)
                    RowTile(
                        title: l.netEarnings,
                        value: Fmt.rs(ride['net_earnings_paise'] as num?)),
                ],
              ),
              if (stops.isNotEmpty)
                Section(header: l.stopsTimeline, children: [
                  for (final st in stops)
                    RowTile(
                        icon: CupertinoIcons.location_solid,
                        color: BikeColors.indigo,
                        title: '${(st as Map)['name'] ?? 'Stop'}',
                        subtitle: st['note']?.toString(),
                        value: Fmt.time(st['time']?.toString())),
                ]),
              if (jobs.isNotEmpty)
                Section(header: l.paidWorkJobs, children: [
                  for (final j in jobs) _job(j as Map),
                ]),
              if (expenses.isNotEmpty)
                Section(header: l.directExpenses, children: [
                  for (final e in expenses)
                    RowTile(
                        icon: CupertinoIcons.doc_text_fill,
                        color: BikeColors.gray,
                        title: Fmt.capitalize((e as Map)['category']),
                        subtitle: e['note']?.toString(),
                        value: Fmt.rs(e['amount_paise'] as num?)),
                ]),
              if (auditLogs.isNotEmpty)
                Section(
                    header: l.correctionHistory,
                    separatorIndent: 16,
                    children: [
                      for (final a in auditLogs)
                        RowTile(
                            title:
                                '${(a as Map)['reason'] ?? Fmt.capitalize(a['action'])}',
                            subtitle: Fmt.time(a['created_at']?.toString())),
                    ]),
              if (_localPoints.isNotEmpty ||
                  ((_detail?['trace_backup']?['chunks'] as num?) ?? 0) > 0)
                Section(children: [
                  RowTile(
                      title: l.deleteTraceOnlyBtn,
                      destructive: true,
                      onTap: _deleteTrace),
                ]),
            ],
    );
  }

  Widget _job(Map j) {
    final workM = (j['pickup_m'] as num? ?? 0) +
        (j['paid_m'] as num? ?? 0) +
        (j['empty_return_m'] as num? ?? 0);
    return RowTile(
        icon: CupertinoIcons.briefcase_fill,
        color: BikeColors.activeGreen,
        title: Fmt.capitalize(j['platform'] ?? 'Rapido'),
        subtitle:
            '${Fmt.km(workM)} km · Received ${Fmt.rs(j['net_receipts_paise'] as num?)}',
        value: Fmt.rs(j['net_earnings_paise'] as num?));
  }
}
