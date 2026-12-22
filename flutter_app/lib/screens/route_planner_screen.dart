import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../api_client.dart';
import '../core/calc.dart';
import '../l10n/strings.dart';
import '../services/maps_service.dart';
import '../theme.dart';
import '../utils.dart';
import 'modals.dart';

class RoutePlannerResult {
  final String? destinationLabel;
  final double destLat;
  final double destLng;
  final int plannedDistanceM;
  final int plannedDurationSec;
  final String plannedPolyline;
  RoutePlannerResult({
    this.destinationLabel,
    required this.destLat,
    required this.destLng,
    required this.plannedDistanceM,
    required this.plannedDurationSec,
    required this.plannedPolyline,
  });
}

/// Two-wheeler route planner & comparison screen (Google Routes API TWO_WHEELER via Worker).
/// Planning alone never starts the GPS recorder.
class RoutePlannerScreen extends StatefulWidget {
  final BikeApi api;
  final AppStrings s;
  final double? mileageKmpl;
  final int? fuelPricePaise;
  final ValueChanged<RoutePlannerResult>? onStartWithRoute;

  const RoutePlannerScreen({
    super.key,
    required this.api,
    required this.s,
    this.mileageKmpl,
    this.fuelPricePaise,
    this.onStartWithRoute,
  });

  @override
  State<RoutePlannerScreen> createState() => _RoutePlannerScreenState();
}

class _RoutePlannerScreenState extends State<RoutePlannerScreen> {
  final _origLatCtrl = TextEditingController();
  final _origLngCtrl = TextEditingController();
  final _destLatCtrl = TextEditingController();
  final _destLngCtrl = TextEditingController();
  final _viaLatCtrl = TextEditingController();
  final _viaLngCtrl = TextEditingController();
  final _destLabelCtrl = TextEditingController();

  List<Map<String, dynamic>> _places = [];
  RoutePlanResult? _plan;
  Map<String, dynamic>? _history;
  int _selectedIdx = 0;
  bool _busy = false;
  bool _showVia = false;

  @override
  void initState() {
    super.initState();
    _loadPlaces();
  }

  Future<void> _loadPlaces() async {
    final list = await MapsService.loadSavedPlaces(widget.api);
    if (mounted) setState(() => _places = list);
  }

  Future<void> _useCurrentLocation() async {
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) {
        if (mounted)
          showSnack(context, 'Turn on location services first.', error: true);
        return;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied)
        perm = await Geolocator.requestPermission();
      if (perm != LocationPermission.whileInUse &&
          perm != LocationPermission.always) {
        if (mounted)
          showSnack(context,
              'Location permission denied — enter coordinates or saved place.',
              error: true);
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
          locationSettings:
              const LocationSettings(accuracy: LocationAccuracy.high));
      _origLatCtrl.text = pos.latitude.toStringAsFixed(6);
      _origLngCtrl.text = pos.longitude.toStringAsFixed(6);
      setState(() {});
    } catch (e) {
      if (mounted)
        showSnack(context, 'Could not read current position: $e', error: true);
    }
  }

  void _swapPoints() {
    final oLat = _origLatCtrl.text;
    final oLng = _origLngCtrl.text;
    _origLatCtrl.text = _destLatCtrl.text;
    _origLngCtrl.text = _destLngCtrl.text;
    _destLatCtrl.text = oLat;
    _destLngCtrl.text = oLng;
    setState(() {});
  }

  Future<void> _compareRoutes() async {
    final oLat = AppStrings.parseNum(_origLatCtrl.text);
    final oLng = AppStrings.parseNum(_origLngCtrl.text);
    final dLat = AppStrings.parseNum(_destLatCtrl.text);
    final dLng = AppStrings.parseNum(_destLngCtrl.text);
    if ([oLat, oLng, dLat, dLng].any((v) => v == null)) {
      showSnack(context, 'Enter valid origin and destination coordinates.',
          error: true);
      return;
    }
    final via = <({double lat, double lng})>[];
    if (_showVia) {
      final vLat = AppStrings.parseNum(_viaLatCtrl.text);
      final vLng = AppStrings.parseNum(_viaLngCtrl.text);
      if (vLat != null && vLng != null) via.add((lat: vLat, lng: vLng));
    }

    setState(() {
      _busy = true;
      _plan = null;
      _selectedIdx = 0;
    });
    final res = await MapsService.computeTwoWheelerRoutes(
      widget.api,
      originLat: oLat!,
      originLng: oLng!,
      destLat: dLat!,
      destLng: dLng!,
      intermediates: via,
      lang: widget.s.lang,
    );
    final hist = await MapsService.fetchRiderHistory(
      widget.api,
      originLat: oLat,
      originLng: oLng,
      destLat: dLat,
      destLng: dLng,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _plan = res;
      _history = hist;
    });
  }

  Future<void> _saveDestinationPlace() async {
    final label = _destLabelCtrl.text.trim();
    final lat = AppStrings.parseNum(_destLatCtrl.text);
    final lng = AppStrings.parseNum(_destLngCtrl.text);
    if (label.isEmpty || lat == null || lng == null) {
      showSnack(
          context, 'Enter a place name and valid destination coordinates.',
          error: true);
      return;
    }
    final res = await widget.api.send('POST', '/api/places',
        body: {'label': label, 'lat': lat, 'lng': lng});
    if (!mounted) return;
    if (res.ok) {
      showSnack(context, 'Place saved!');
      _loadPlaces();
    } else {
      showSnack(context, res.error, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final routes = _plan?.routes ?? [];
    final selected = routes.isNotEmpty && _selectedIdx < routes.length
        ? routes[_selectedIdx]
        : null;
    final oLat = AppStrings.parseNum(_origLatCtrl.text);
    final oLng = AppStrings.parseNum(_origLngCtrl.text);
    final dLat = AppStrings.parseNum(_destLatCtrl.text);
    final dLng = AppStrings.parseNum(_destLngCtrl.text);

    return Scaffold(
      appBar: AppBar(
          title: Text(widget.s.planRoute,
              style: const TextStyle(fontWeight: FontWeight.w800))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Origin',
                          style: TextStyle(fontWeight: FontWeight.w700)),
                      TextButton.icon(
                        onPressed: _useCurrentLocation,
                        icon: const Icon(Icons.my_location_rounded, size: 17),
                        label: const Text('Use current GPS'),
                      ),
                    ],
                  ),
                  Row(children: [
                    Expanded(
                        child: TextField(
                            controller: _origLatCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true, signed: true),
                            decoration:
                                const InputDecoration(labelText: 'Lat'))),
                    const SizedBox(width: 8),
                    Expanded(
                        child: TextField(
                            controller: _origLngCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true, signed: true),
                            decoration:
                                const InputDecoration(labelText: 'Lng'))),
                  ]),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Destination',
                          style: TextStyle(fontWeight: FontWeight.w700)),
                      Row(children: [
                        IconButton(
                            tooltip: 'Swap origin & destination',
                            onPressed: _swapPoints,
                            icon: const Icon(Icons.swap_vert_rounded)),
                        TextButton(
                            onPressed: () =>
                                setState(() => _showVia = !_showVia),
                            child: Text(_showVia ? 'Hide via' : '+ Via point')),
                      ]),
                    ],
                  ),
                  TextField(
                      controller: _destLabelCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Destination name (optional)')),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(
                        child: TextField(
                            controller: _destLatCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true, signed: true),
                            decoration:
                                const InputDecoration(labelText: 'Lat'))),
                    const SizedBox(width: 8),
                    Expanded(
                        child: TextField(
                            controller: _destLngCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true, signed: true),
                            decoration:
                                const InputDecoration(labelText: 'Lng'))),
                  ]),
                  if (_showVia) ...[
                    const SizedBox(height: 10),
                    const Text('Via / bypass point (compared separately)',
                        style: TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 12.5)),
                    const SizedBox(height: 6),
                    Row(children: [
                      Expanded(
                          child: TextField(
                              controller: _viaLatCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true, signed: true),
                              decoration:
                                  const InputDecoration(labelText: 'Via Lat'))),
                      const SizedBox(width: 8),
                      Expanded(
                          child: TextField(
                              controller: _viaLngCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true, signed: true),
                              decoration:
                                  const InputDecoration(labelText: 'Via Lng'))),
                    ]),
                  ],
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _busy ? null : _compareRoutes,
                        icon: _busy
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white))
                            : const Icon(Icons.alt_route_rounded),
                        label: Text(_busy
                            ? 'Comparing...'
                            : 'Compare two-wheeler routes'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.outlined(
                        tooltip: 'Save destination',
                        onPressed: _saveDestinationPlace,
                        icon: const Icon(Icons.bookmark_add_outlined)),
                  ]),
                ],
              ),
            ),
          ),
          if (_places.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text('Saved places',
                style: TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: _places.map((p) {
                return ActionChip(
                  avatar: const Icon(Icons.place_outlined, size: 16),
                  label: Text('${p['label']}'),
                  onPressed: () {
                    _destLabelCtrl.text = '${p['label']}';
                    _destLatCtrl.text = '${p['lat']}';
                    _destLngCtrl.text = '${p['lng']}';
                    setState(() {});
                  },
                );
              }).toList(),
            ),
          ],
          const SizedBox(height: 14),
          if (_plan != null && !_plan!.ok)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(_plan!.error ?? 'Routing unavailable.',
                        style: const TextStyle(
                            color: BikeColors.warning,
                            fontWeight: FontWeight.w600)),
                    if (dLat != null && dLng != null) ...[
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: () => MapsService.openGoogleMapsTwoWheeler(
                            originLat: oLat,
                            originLng: oLng,
                            destLat: dLat,
                            destLng: dLng),
                        icon: const Icon(Icons.open_in_new_rounded),
                        label: Text(widget.s.navigateInMaps),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          if (routes.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                  color: BikeColors.warningSoft,
                  borderRadius: BorderRadius.circular(12)),
              child: Text('${_plan!.betaWarning} (${_plan!.attribution})',
                  style: const TextStyle(
                      fontSize: 12,
                      color: BikeColors.warning,
                      fontWeight: FontWeight.w600)),
            ),
            const SizedBox(height: 10),
            ...routes.asMap().entries.map((entry) {
              final i = entry.key;
              final rt = entry.value;
              final isSel = i == _selectedIdx;
              final fuel = BikeCalc.estimateFuelForDistance(
                distanceM: rt.distanceM,
                mileageKmpl: widget.mileageKmpl,
                fuelPricePaisePerL: widget.fuelPricePaise,
              );
              final deltaM = selected != null && !isSel
                  ? (rt.distanceM - selected.distanceM)
                  : 0;
              final deltaMin = selected != null && !isSel
                  ? ((rt.durationSec - selected.durationSec) / 60).round()
                  : 0;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Card(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                        color: isSel ? BikeColors.primary : Colors.transparent,
                        width: 2),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => setState(() => _selectedIdx = i),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            children: [
                              if (rt.badges.contains('shortest'))
                                Chip(
                                    label: Text(widget.s.shortest),
                                    visualDensity: VisualDensity.compact),
                              if (rt.badges.contains('fastest'))
                                Chip(
                                    label: Text(widget.s.fastest),
                                    visualDensity: VisualDensity.compact),
                              if (rt.kind == 'via')
                                const Chip(
                                    label: Text('Via'),
                                    visualDensity: VisualDensity.compact),
                            ],
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('${Fmt.km2(rt.distanceM)} km',
                                  style: const TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w800,
                                      fontFeatures: [
                                        FontFeature.tabularFigures()
                                      ])),
                              Text('${(rt.durationSec / 60).round()} min',
                                  style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w700)),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Est. petrol: ${fuel.fuelMl != null ? '${Fmt.litres(fuel.fuelMl)} L' : widget.s.setMileage} · '
                            'Est. cost: ${fuel.fuelCostPaise != null ? Fmt.rs(fuel.fuelCostPaise) : widget.s.setFuelPrice}',
                            style: const TextStyle(fontSize: 12.5),
                          ),
                          if (!isSel)
                            Text(
                              '${deltaM >= 0 ? '+' : ''}${Fmt.km2(deltaM)} km · ${deltaMin >= 0 ? '+' : ''}$deltaMin min vs selected',
                              style: const TextStyle(
                                  fontSize: 12,
                                  color: BikeColors.primary,
                                  fontWeight: FontWeight.w600),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }),
            if (selected != null && dLat != null && dLng != null) ...[
              FilledButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  widget.onStartWithRoute?.call(RoutePlannerResult(
                    destinationLabel: _destLabelCtrl.text.trim().isEmpty
                        ? null
                        : _destLabelCtrl.text.trim(),
                    destLat: dLat,
                    destLng: dLng,
                    plannedDistanceM: selected.distanceM,
                    plannedDurationSec: selected.durationSec,
                    plannedPolyline: selected.encodedPolyline,
                  ));
                },
                icon: const Icon(Icons.play_arrow_rounded),
                label: Text(
                    '${widget.s.startRide} (${Fmt.km(selected.distanceM)} km)'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => MapsService.openGoogleMapsTwoWheeler(
                    originLat: oLat,
                    originLng: oLng,
                    destLat: dLat,
                    destLng: dLng),
                icon: const Icon(Icons.navigation_outlined),
                label: Text(widget.s.navigateInMaps),
              ),
            ],
          ],
          if (_history != null) ...[
            const SizedBox(height: 14),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: _history!['enough_history'] == true
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              'Your history (${_history!['sample_count']} trips)',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w800)),
                          const SizedBox(height: 4),
                          Text(
                              'Typical: ${Fmt.km(_history!['typical_distance_m'])} km · Median: ${Fmt.duration((_history!['median_duration_sec'] as num?)?.toInt())} · Est. fuel: ${Fmt.rs(_history!['median_fuel_cost_paise'])}'),
                        ],
                      )
                    : Text(
                        'Your history: ${_history!['message'] ?? 'More comparable trips needed (min 3).'}',
                        style: const TextStyle(fontSize: 12.5)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
