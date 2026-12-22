import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../api_client.dart';
import '../core/calc.dart';
import '../l10n/app_localizations.dart';
import '../l10n/strings.dart';
import '../services/maps_service.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/ios_ui.dart';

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
  final double? mileageKmpl;
  final int? fuelPricePaise;
  final ValueChanged<RoutePlannerResult>? onStartWithRoute;

  const RoutePlannerScreen({
    super.key,
    required this.api,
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
    for (final c in [
      _origSearchCtrl,
      _origLatCtrl,
      _origLngCtrl,
      _destLatCtrl,
      _destLngCtrl,
      _viaSearchCtrl,
      _viaLatCtrl,
      _viaLngCtrl,
      _destLabelCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _onSearchChanged(String field, String value) {
    _debounce?.cancel();
    // Edited text no longer belongs to the place picked before.
    final (lat, lng) = switch (field) {
      'origin' => (_origLatCtrl, _origLngCtrl),
      'via' => (_viaLatCtrl, _viaLngCtrl),
      _ => (_destLatCtrl, _destLngCtrl),
    };
    lat.clear();
    lng.clear();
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
      if (!mounted) return;
      _origSearchCtrl.text = 'Current GPS location';
      _origLatCtrl.text = pos.latitude.toStringAsFixed(6);
      _origLngCtrl.text = pos.longitude.toStringAsFixed(6);
      setState(() {});
    } catch (e) {
      if (mounted)
        showSnack(context, 'Could not get your location.', error: true);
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
    final oLat = AppStrings.parseNum(_origLatCtrl.text);
    final oLng = AppStrings.parseNum(_origLngCtrl.text);
    final dLat = AppStrings.parseNum(_destLatCtrl.text);
    final dLng = AppStrings.parseNum(_destLngCtrl.text);
    if ([oLat, oLng, dLat, dLng].any((v) => v == null)) {
      showSnack(context, 'Pick a start and a destination from the list.',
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
      lang: 'en',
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
    final p = context.palette;
    final routes = _plan?.routes ?? [];
    final selected = routes.isNotEmpty && _selectedIdx < routes.length
        ? routes[_selectedIdx]
        : null;
    final oLat = AppStrings.parseNum(_origLatCtrl.text);
    final oLng = AppStrings.parseNum(_origLngCtrl.text);
    final dLat = AppStrings.parseNum(_destLatCtrl.text);
    final dLng = AppStrings.parseNum(_destLngCtrl.text);

    return AppPage(
      title: l.planRoute,
      children: [
        Section(
          separatorIndent: 48,
          children: [
            _placeField('origin', _origSearchCtrl, 'From',
                CupertinoIcons.smallcircle_fill_circle, BikeColors.activeGreen,
                action: IconButton(
                    tooltip: l.useCurrentGps,
                    onPressed: _useCurrentLocation,
                    icon: Icon(CupertinoIcons.location_fill,
                        size: 19, color: p.accent))),
            if (_showVia)
              _placeField('via', _viaSearchCtrl, 'Via',
                  CupertinoIcons.circle_fill, BikeColors.orange),
            _placeField('dest', _destLabelCtrl, 'To',
                CupertinoIcons.location_solid, BikeColors.red,
                action: IconButton(
                    tooltip: l.swapPoints,
                    onPressed: _swapPoints,
                    icon: Icon(CupertinoIcons.arrow_up_arrow_down,
                        size: 19, color: p.accent))),
            for (final s in _suggestions.take(5))
              RowTile(
                icon: CupertinoIcons.location_solid,
                color: BikeColors.gray,
                title: '${s['name'] ?? s['address'] ?? ''}',
                subtitle:
                    s['address'] != s['name'] ? s['address']?.toString() : null,
                onTap: () => _pickSuggestion(s),
              ),
          ],
        ),
        Transform.translate(
          offset: const Offset(0, -14),
          child: Wrap(
            children: [
              TextButton(
                  onPressed: () => setState(() => _showVia = !_showVia),
                  child: Text(_showVia ? 'Remove via stop' : 'Add via stop')),
              TextButton(
                  onPressed: () => setState(() => _showCoords = !_showCoords),
                  child: Text(
                      _showCoords ? 'Hide coordinates' : 'Enter coordinates')),
              if (dLat != null && dLng != null)
                TextButton(
                    onPressed: _saveDestinationPlace,
                    child: Text(l.saveDestination)),
            ],
          ),
        ),
        if (_showCoords) ...[
          _coordRow('From', _origLatCtrl, _origLngCtrl),
          if (_showVia) _coordRow('Via', _viaLatCtrl, _viaLngCtrl),
          _coordRow('To', _destLatCtrl, _destLngCtrl),
          const SizedBox(height: 6),
        ],
        FilledButton(
          onPressed: _busy ? null : _compareRoutes,
          child: Text(_busy ? l.comparingDots : l.compareRoutes),
        ),
        const SizedBox(height: 24),
        if (_places.isNotEmpty && routes.isEmpty)
          Section(header: l.savedPlaces, children: [
            for (final pl in _places)
              RowTile(
                icon: CupertinoIcons.bookmark_fill,
                color: BikeColors.orange,
                title: '${pl['label']}',
                onTap: () => setState(() {
                  _destLabelCtrl.text = '${pl['label']}';
                  _destLatCtrl.text = '${pl['lat']}';
                  _destLngCtrl.text = '${pl['lng']}';
                }),
              ),
          ]),
        if (_plan != null && !_plan!.ok) ...[
          Callout(
            color: p.warning,
            icon: CupertinoIcons.exclamationmark_triangle_fill,
            child: Text(_plan!.error ?? l.routingUnavailable,
                style: const TextStyle(fontSize: 14.5, height: 1.35)),
          ),
          const SizedBox(height: 12),
          if (dLat != null && dLng != null)
            OutlinedButton(
              onPressed: () => MapsService.openGoogleMapsTwoWheeler(
                  originLat: oLat,
                  originLng: oLng,
                  destLat: dLat,
                  destLng: dLng),
              child: Text(l.navigateInMaps),
            ),
          const SizedBox(height: 16),
        ],
        if (routes.isNotEmpty)
          Section(
            header: 'Routes',
            footer: '${_plan!.betaWarning} (${_plan!.attribution})',
            separatorIndent: 16,
            children: [
              for (int i = 0; i < routes.length; i++)
                _routeRow(l, i, routes[i], selected),
            ],
          ),
        if (selected != null && dLat != null && dLng != null) ...[
          if (widget.onStartWithRoute != null) ...[
            FilledButton.icon(
              onPressed: () {
                Navigator.pop(context);
                widget.onStartWithRoute!(RoutePlannerResult(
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
              icon: const Icon(CupertinoIcons.play_fill, size: 19),
              label: Text(l.startRide),
            ),
            const SizedBox(height: 10),
          ],
          OutlinedButton(
            onPressed: () => MapsService.openGoogleMapsTwoWheeler(
                originLat: oLat, originLng: oLng, destLat: dLat, destLng: dLng),
            child: Text(l.navigateInMaps),
          ),
          const SizedBox(height: 24),
        ],
        if (_history != null)
          Section(
            header: l.yourHistory,
            separatorIndent: 16,
            children: _history!['enough_history'] == true
                ? [
                    RowTile(
                        title: 'Trips on this route',
                        value: '${_history!['sample_count']}'),
                    RowTile(
                        title: 'Usual distance',
                        value:
                            '${Fmt.km(_history!['typical_distance_m'] as num?)} km'),
                    RowTile(
                        title: 'Usual time',
                        value: Fmt.duration(
                            (_history!['median_duration_sec'] as num?)
                                ?.toInt())),
                    RowTile(
                        title: 'Usual petrol cost',
                        value: Fmt.rs(
                            _history!['median_fuel_cost_paise'] as num?)),
                  ]
                : [
                    RowTile(
                        title: 'Not enough trips yet',
                        subtitle: l.moreHistoryNeeded)
                  ],
          ),
      ],
    );
  }

  Widget _placeField(String field, TextEditingController ctrl, String hint,
      IconData icon, Color color,
      {Widget? action}) {
    final searching = _searching && _activeSearchField == field;
    return Padding(
      padding: const EdgeInsets.only(left: 16, right: 4),
      child: Row(
        children: [
          Icon(icon, size: 19, color: color),
          const SizedBox(width: 13),
          Expanded(
            child: TextField(
              controller: ctrl,
              onChanged: (v) => _onSearchChanged(field, v),
              style: const TextStyle(fontSize: 16, letterSpacing: -0.3),
              decoration: InputDecoration(
                hintText: hint,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 15),
              ),
            ),
          ),
          if (searching)
            const Padding(
                padding: EdgeInsets.all(14),
                child: CupertinoActivityIndicator())
          else if (action != null)
            action,
        ],
      ),
    );
  }

  Widget _coordRow(
      String label, TextEditingController lat, TextEditingController lng) {
    Widget field(TextEditingController c, String name) => Expanded(
        child: TextField(
            controller: c,
            keyboardType: const TextInputType.numberWithOptions(
                decimal: true, signed: true),
            decoration: InputDecoration(labelText: '$label $name')));
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(children: [
        field(lat, 'latitude'),
        const SizedBox(width: 10),
        field(lng, 'longitude'),
      ]),
    );
  }

  Widget _routeRow(
      AppLocalizations l, int i, RouteOption rt, RouteOption? selected) {
    final p = context.palette;
    final on = i == _selectedIdx;
    final fuel = BikeCalc.estimateFuelForDistance(
      distanceM: rt.distanceM,
      mileageKmpl: widget.mileageKmpl,
      fuelPricePaisePerL: widget.fuelPricePaise,
    );
    final dM = selected == null ? 0 : rt.distanceM - selected.distanceM;
    final dMin = selected == null
        ? 0
        : ((rt.durationSec - selected.durationSec) / 60).round();
    final tags = [
      if (rt.badges.contains('fastest')) l.fastest,
      if (rt.badges.contains('shortest')) l.shortest,
      if (rt.kind == 'via') 'Via',
    ];
    return RowTile(
      title:
          '${(rt.durationSec / 60).round()} min · ${Fmt.km2(rt.distanceM)} km',
      subtitle: [
        if (tags.isNotEmpty) tags.join(' · '),
        fuel.fuelMl == null
            ? l.setMileage
            : 'About ${Fmt.litres(fuel.fuelMl)} L petrol${fuel.fuelCostPaise == null ? '' : ', ${Fmt.rs(fuel.fuelCostPaise)}'}',
        if (!on && selected != null)
          '${dMin >= 0 ? '+' : ''}$dMin min, ${dM >= 0 ? '+' : ''}${Fmt.km2(dM)} km',
      ].join('\n'),
      trailing: Icon(
          on ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle,
          semanticLabel: on ? 'Selected' : null,
          color: on ? p.accent : p.muted.withValues(alpha: 0.5)),
      onTap: () => setState(() => _selectedIdx = i),
    );
  }
}
