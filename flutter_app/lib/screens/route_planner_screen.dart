import 'dart:async';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../api_client.dart';
import '../core/calc.dart';
import '../l10n/app_localizations.dart';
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
/// Supports Google Places search/autocomplete & address geocoding so manual lat/lng is optional.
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
  final _origSearchCtrl = TextEditingController();
  final _origLatCtrl = TextEditingController();
  final _origLngCtrl = TextEditingController();
  final _destLatCtrl = TextEditingController();
  final _destLngCtrl = TextEditingController();
  final _viaSearchCtrl = TextEditingController();
  final _viaLatCtrl = TextEditingController();
  final _viaLngCtrl = TextEditingController();
  final _destLabelCtrl = TextEditingController();

  Timer? _debounce;
  String? _activeSearchField; // origin | dest | via
  List<Map<String, dynamic>> _suggestions = [];
  bool _searching = false;
  bool _showCoords = false;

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

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _onSearchChanged(String field, String value) {
    _debounce?.cancel();
    setState(() => _activeSearchField = field);
    if (value.trim().length < 2) {
      setState(() {
        _suggestions = [];
        _searching = false;
      });
      return;
    }
    setState(() => _searching = true);
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      var list = await MapsService.searchPlaces(widget.api, query: value);
      if (list.isEmpty && value.trim().length >= 3) {
        final geo =
            await MapsService.geocodeAddress(widget.api, address: value);
        if (geo != null) {
          list = [
            {
              'name': geo['formatted_address'] ?? value.trim(),
              'address': geo['formatted_address'] ?? '',
              'lat': geo['lat'],
              'lng': geo['lng'],
            }
          ];
        }
      }
      if (!mounted) return;
      setState(() {
        _searching = false;
        _suggestions = list;
      });
    });
  }

  void _pickSuggestion(Map<String, dynamic> p) {
    final name = (p['name'] ?? p['address'] ?? '').toString();
    final lat = (p['lat'] as num?)?.toDouble();
    final lng = (p['lng'] as num?)?.toDouble();
    if (lat == null || lng == null) return;
    if (_activeSearchField == 'origin') {
      _origSearchCtrl.text = name;
      _origLatCtrl.text = lat.toStringAsFixed(6);
      _origLngCtrl.text = lng.toStringAsFixed(6);
    } else if (_activeSearchField == 'via') {
      _viaSearchCtrl.text = name;
      _viaLatCtrl.text = lat.toStringAsFixed(6);
      _viaLngCtrl.text = lng.toStringAsFixed(6);
    } else {
      _destLabelCtrl.text = name;
      _destLatCtrl.text = lat.toStringAsFixed(6);
      _destLngCtrl.text = lng.toStringAsFixed(6);
    }
    setState(() {
      _suggestions = [];
      _activeSearchField = null;
    });
  }

  Future<void> _loadPlaces() async {
    final list = await MapsService.loadSavedPlaces(widget.api);
    if (mounted) setState(() => _places = list);
  }

  Future<void> _useCurrentLocation() async {
    final l = AppLocalizations.of(context);
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) {
        if (mounted) showSnack(context, l.turnOnLocation, error: true);
        return;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm != LocationPermission.whileInUse &&
          perm != LocationPermission.always) {
        if (mounted) showSnack(context, l.locPermDeniedEnter, error: true);
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
          locationSettings:
              const LocationSettings(accuracy: LocationAccuracy.high));
      _origSearchCtrl.text =
          l.localeName == 'mr' ? 'सध्याचे ठिकाण (GPS)' : 'Current GPS location';
      _origLatCtrl.text = pos.latitude.toStringAsFixed(6);
      _origLngCtrl.text = pos.longitude.toStringAsFixed(6);
      setState(() {});
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    }
  }

  void _swapPoints() {
    final oLbl = _origSearchCtrl.text;
    final oLat = _origLatCtrl.text;
    final oLng = _origLngCtrl.text;
    _origSearchCtrl.text = _destLabelCtrl.text;
    _origLatCtrl.text = _destLatCtrl.text;
    _origLngCtrl.text = _destLngCtrl.text;
    _destLabelCtrl.text = oLbl;
    _destLatCtrl.text = oLat;
    _destLngCtrl.text = oLng;
    setState(() {});
  }

  Future<void> _compareRoutes() async {
    final l = AppLocalizations.of(context);
    final oLat = AppStrings.parseNum(_origLatCtrl.text);
    final oLng = AppStrings.parseNum(_origLngCtrl.text);
    final dLat = AppStrings.parseNum(_destLatCtrl.text);
    final dLng = AppStrings.parseNum(_destLngCtrl.text);
    if ([oLat, oLng, dLat, dLng].any((v) => v == null)) {
      showSnack(context, l.invalidCoords, error: true);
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
    final l = AppLocalizations.of(context);
    final label = _destLabelCtrl.text.trim();
    final lat = AppStrings.parseNum(_destLatCtrl.text);
    final lng = AppStrings.parseNum(_destLngCtrl.text);
    if (label.isEmpty || lat == null || lng == null) {
      showSnack(context, l.enterPlaceCoords, error: true);
      return;
    }
    final res = await widget.api.send('POST', '/api/places',
        body: {'label': label, 'lat': lat, 'lng': lng});
    if (!mounted) return;
    if (res.ok) {
      showSnack(context, l.placeSaved);
      _loadPlaces();
    } else {
      showSnack(context, res.error, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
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
                      Text(l.originLabel,
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      TextButton.icon(
                        onPressed: _useCurrentLocation,
                        icon: const Icon(Icons.my_location_rounded, size: 17),
                        label: Text(l.useCurrentGps),
                      ),
                    ],
                  ),
                  TextField(
                    controller: _origSearchCtrl,
                    onChanged: (v) => _onSearchChanged('origin', v),
                    decoration: InputDecoration(
                      labelText: l.localeName == 'mr'
                          ? 'सुरुवातीचे ठिकाण शोधा'
                          : 'Search origin address / place',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _searching && _activeSearchField == 'origin'
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2)))
                          : null,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(l.destinationLabel,
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      Row(children: [
                        IconButton(
                            tooltip: l.swapPoints,
                            onPressed: _swapPoints,
                            icon: const Icon(Icons.swap_vert_rounded)),
                        TextButton(
                            onPressed: () =>
                                setState(() => _showVia = !_showVia),
                            child: Text(
                                _showVia ? l.hideViaPoint : l.addViaPoint)),
                      ]),
                    ],
                  ),
                  TextField(
                    controller: _destLabelCtrl,
                    onChanged: (v) => _onSearchChanged('dest', v),
                    decoration: InputDecoration(
                      labelText: l.localeName == 'mr'
                          ? 'पत्ता किंवा ठिकाण शोधा'
                          : 'Search destination address / place',
                      prefixIcon: const Icon(Icons.place_outlined),
                      suffixIcon: _searching && _activeSearchField == 'dest'
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2)))
                          : null,
                    ),
                  ),
                  if (_showVia) ...[
                    const SizedBox(height: 10),
                    Text(l.viaPointNote,
                        style: const TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 12.5)),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _viaSearchCtrl,
                      onChanged: (v) => _onSearchChanged('via', v),
                      decoration: InputDecoration(
                        labelText: l.localeName == 'mr'
                            ? 'Via ठिकाण शोधा'
                            : 'Search via / bypass place',
                        prefixIcon: const Icon(Icons.add_location_alt_outlined),
                      ),
                    ),
                  ],
                  if (_suggestions.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      decoration: BoxDecoration(
                        border: Border.all(
                            color: BikeColors.primary.withValues(alpha: 0.25)),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        children: _suggestions.take(5).map((p) {
                          return ListTile(
                            dense: true,
                            leading: const Icon(Icons.location_on_outlined,
                                color: BikeColors.primary, size: 20),
                            title: Text('${p['name'] ?? p['address'] ?? ''}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13.5)),
                            subtitle: p['address'] != null &&
                                    p['address'] != p['name']
                                ? Text('${p['address']}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12))
                                : null,
                            onTap: () => _pickSuggestion(p),
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () =>
                          setState(() => _showCoords = !_showCoords),
                      icon: Icon(
                          _showCoords
                              ? Icons.expand_less_rounded
                              : Icons.tune_rounded,
                          size: 16),
                      label: Text(
                        l.localeName == 'mr'
                            ? 'निर्देशांक (Lat/Lng — ऐच्छिक)'
                            : 'Advanced coordinates (optional)',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                  if (_showCoords) ...[
                    Row(children: [
                      Expanded(
                          child: TextField(
                              controller: _origLatCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true, signed: true),
                              decoration: const InputDecoration(
                                  labelText: 'Orig Lat'))),
                      const SizedBox(width: 8),
                      Expanded(
                          child: TextField(
                              controller: _origLngCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true, signed: true),
                              decoration: const InputDecoration(
                                  labelText: 'Orig Lng'))),
                    ]),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(
                          child: TextField(
                              controller: _destLatCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true, signed: true),
                              decoration: const InputDecoration(
                                  labelText: 'Dest Lat'))),
                      const SizedBox(width: 8),
                      Expanded(
                          child: TextField(
                              controller: _destLngCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true, signed: true),
                              decoration: const InputDecoration(
                                  labelText: 'Dest Lng'))),
                    ]),
                    if (_showVia) ...[
                      const SizedBox(height: 8),
                      Row(children: [
                        Expanded(
                            child: TextField(
                                controller: _viaLatCtrl,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                        decimal: true, signed: true),
                                decoration: const InputDecoration(
                                    labelText: 'Via Lat'))),
                        const SizedBox(width: 8),
                        Expanded(
                            child: TextField(
                                controller: _viaLngCtrl,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                        decimal: true, signed: true),
                                decoration: const InputDecoration(
                                    labelText: 'Via Lng'))),
                      ]),
                    ],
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
                        label: Text(_busy ? l.comparingDots : l.compareRoutes),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.outlined(
                        tooltip: l.saveDestination,
                        onPressed: _saveDestinationPlace,
                        icon: const Icon(Icons.bookmark_add_outlined)),
                  ]),
                ],
              ),
            ),
          ),
          if (_places.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(l.savedPlaces,
                style: const TextStyle(fontWeight: FontWeight.w800)),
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
                    Text(_plan!.error ?? l.routingUnavailable,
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
                            '${l.estPetrol}: ${fuel.fuelMl != null ? '${Fmt.litres(fuel.fuelMl)} L' : widget.s.setMileage} · '
                            '${l.estCost}: ${fuel.fuelCostPaise != null ? Fmt.rs(fuel.fuelCostPaise) : widget.s.setFuelPrice}',
                            style: const TextStyle(fontSize: 12.5),
                          ),
                          if (!isSel)
                            Text(
                              '${deltaM >= 0 ? '+' : ''}${Fmt.km2(deltaM)} km · ${deltaMin >= 0 ? '+' : ''}$deltaMin min',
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
                              '${l.yourHistory} (${_history!['sample_count']} ${l.tripsLabel})',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w800)),
                          const SizedBox(height: 4),
                          Text(
                              '${l.typicalLabel}: ${Fmt.km(_history!['typical_distance_m'])} km · ${l.medianLabel}: ${Fmt.duration((_history!['median_duration_sec'] as num?)?.toInt())} · ${l.estPetrol}: ${Fmt.rs(_history!['median_fuel_cost_paise'])}'),
                        ],
                      )
                    : Text(
                        '${l.yourHistory}: ${_history!['message'] ?? l.moreHistoryNeeded}',
                        style: const TextStyle(fontSize: 12.5)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
