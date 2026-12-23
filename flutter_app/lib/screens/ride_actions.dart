import 'dart:async';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../l10n/strings.dart';
import '../services/gps_tracker.dart';
import '../services/maps_service.dart';
import '../state/bike_store.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/ios_ui.dart';
import 'garage_sheets.dart';
import 'modals.dart';
import 'money_forms.dart';
import 'trip_detail_screen.dart';
import 'where_to_screen.dart';
import '../widgets/motion.dart';
import '../widgets/words.dart';
import '../l10n/tongue.dart';

/// Trip, money and planning flows shared by the tabs.
class RideActions {
  final BikeStore store;
  final GpsTracker gps;

  /// Goes to Home and starts a trip to a chosen place.
  final void Function(Place to, RouteOption? way)? begin;

  /// Opens Home, where the trip in progress is.
  final VoidCallback? showTrip;
  const RideActions(this.store, this.gps, {this.begin, this.showTrip});

  void beginTo(Place to, RouteOption? way) => begin?.call(to, way);

  /// True while this phone holds an unfinished trip.
  bool get recordingHere =>
      gps.state == RideTrackState.recording ||
      gps.state == RideTrackState.acquiring ||
      gps.state == RideTrackState.paused ||
      gps.state == RideTrackState.interrupted;

  bool get rideInProgress => store.openRide != null || recordingHere;

  // ---------- Trips ----------
  /// Starts at once: tracking first, then the server is told.
  Future<void> startTrip(BuildContext context,
      {Place? to, RouteOption? way}) async {
    final bike = store.bike;
    if (bike == null || recordingHere) return;
    if (!await _locationReady(context)) return;
    final id = 'lride_${const Uuid().v4()}';
    final at = DateTime.now().toUtc().toIso8601String();
    await gps.startRide(
      targetBikeId: '${bike['id']}',
      purpose: store.lastPurpose,
      mode: 'gps_only',
      localId: id,
      destLat: to?.lat,
      destLng: to?.lng,
      destinationLabel: to?.label,
      wayToken: way?.token ?? '',
      plannedDistanceM: way?.distanceM,
      plannedDurationSec: way?.durationSec,
      plannedPolyline: way?.line,
    );
    unawaited(HapticFeedback.mediumImpact());
    final body = {
      'bike_id': bike['id'],
      'client_ride_id': id,
      'distance_mode': 'gps_only',
      'ride_purpose': store.lastPurpose,
      'at': at,
      // A trip left open somewhere else is closed by this one.
      'mode': 'rollover',
      'planned_distance_m': way?.distanceM,
      'planned_duration_sec': way?.durationSec,
    };
    final r = await store.api
        .send('POST', '/api/rides/start', body: body, idemKey: id);
    final serverId = r.data['ride']?['id']?.toString();
    if (r.ok && serverId != null) {
      await gps.setServerId(serverId);
    } else {
      // The phone keeps tracking; the start is sent when it can be.
      await store.sync.enqueue(
          entityType: 'ride_start',
          entityId: id,
          method: 'POST',
          path: '/api/rides/start',
          body: body);
    }
    await store.refresh();
    if (context.mounted) await _offerBackground(context);
  }

  Future<bool> _locationReady(BuildContext context) async {
    final p = await gps.requestForegroundLocation();
    if (p.granted) return true;
    if (!context.mounted) return false;
    final open = await confirmDialog(context,
        title: p.serviceEnabled
            ? 'Location is off for My Bike'
            : 'Turn on location',
        message: p.serviceEnabled
            ? 'Trips are measured by location. Allow it in Settings to start.'
            : 'Your phone\'s location is switched off. Turn it on to start the trip.',
        action: 'Open settings');
    if (open) {
      p.serviceEnabled
          ? await Geolocator.openAppSettings()
          : await Geolocator.openLocationSettings();
    }
    return false;
  }

  /// Asked once: some phones stop tracking when the screen locks.
  Future<void> _offerBackground(BuildContext context) async {
    const key = 'mb_battery_asked';
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(key) == true ||
        await GpsTracker.batteryUnrestricted() ||
        !context.mounted) {
      return;
    }
    await prefs.setBool(key, true);
    if (!context.mounted) return;
    if (await confirmDialog(context,
        title: 'Keep tracking with the screen off?',
        message:
            'Let My Bike run in the background, so no part of a trip is missed when the phone is locked.',
        action: 'Allow')) {
      await GpsTracker.askBatteryUnrestricted();
    }
  }

  /// Ends the trip and shows it, numbered for the day.
  Future<void> endTrip(BuildContext context) async {
    if (!recordingHere) return _closeElsewhere(context);
    if (!await confirmDialog(context,
        title: 'End this trip?',
        message:
            '${Fmt.km2(gps.distanceM)} km in ${Fmt.duration(gps.elapsedSec)}',
        action: 'End trip')) {
      return;
    }
    if (!recordingHere) return;
    final localId = gps.localRideId!;
    final startedAt = gps.startWallAt;
    final elapsed = gps.elapsedSec;
    final at = DateTime.now().toUtc().toIso8601String();
    await gps.stopAndFinalize();
    final stats = gps.stats;
    unawaited(HapticFeedback.heavyImpact());
    final from = gps.firstPoint, to = gps.lastPoint;
    final places = await Future.wait([
      from == null
          ? Future.value(null)
          : GpsTracker.placeName(from.lat, from.lng),
      to == null ? Future.value(null) : GpsTracker.placeName(to.lat, to.lng),
    ]);
    final body = <String, dynamic>{
      'gps_distance_m': gps.distanceM.round(),
      'distance_source': 'gps',
      'elapsed_sec': elapsed,
      'moving_sec': gps.movingSec,
      'idle_sec': gps.idleSec,
      'paused_sec': gps.pausedSec,
      'gap_count': gps.gapCount,
      'ride_purpose': gps.ridePurpose,
      'start_place': places[0],
      'place': places[1],
      'start_lat': from?.lat,
      'start_lng': from?.lng,
      'end_lat': to?.lat,
      'end_lng': to?.lng,
      'stats': stats.toJson(),
      'track_polyline': gps.encodedTrack,
      'at': at,
    };
    var serverId = await gps.resolveServerId();
    if (serverId == null) {
      await store.sync.flush(force: true);
      serverId = await gps.resolveServerId();
    }
    final r = serverId == null
        ? null
        : await store.api.send('POST', '/api/rides/$serverId/close',
            body: body, idemKey: 'close_$serverId');
    if (r == null || !r.ok) {
      await store.sync.enqueue(
          entityType: 'ride_close',
          entityId: localId,
          method: 'POST',
          path: '/api/rides/${serverId ?? '{{RIDE_ID:$localId}}'}/close',
          body: body);
    }
    final ride = <String, dynamic>{
      ...body,
      'id': serverId ?? localId,
      'distance_m': body['gps_distance_m'],
      'end_place': places[1],
      'business_date': Fmt.ymd(startedAt ?? DateTime.now()),
      'start_at': startedAt?.toUtc().toIso8601String(),
      'end_at': at,
      if (r?.ok == true) ...?(r!.data['ride'] as Map?)?.cast<String, dynamic>(),
    };
    gps.clearClosed();
    unawaited(store.refresh());
    if (!context.mounted) return;
    if (r?.ok != true) {
      showSnack(context, 'Trip saved on this phone. It will sync by itself.');
    }
    openTrip(context, ride);
  }

  void openTrip(BuildContext context, Map<String, dynamic> ride) => pushPage(
      context, Fmt.trip(ride), TripDetailScreen(store: store, ride: ride));

  /// A trip that is open on the server but not being recorded by this phone.
  Future<void> _closeElsewhere(BuildContext context) async {
    final open = store.openRide;
    if (open == null) return;
    final km = TextEditingController();
    await showBikeSheet(
      context,
      'End trip',
      StatefulBuilder(builder: (ctx, setS) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
                'This phone did not record this trip. Enter the distance if you know it.',
                style: TextStyle(
                    fontSize: 16, height: 1.4, color: ctx.palette.muted)),
            const SizedBox(height: 18),
            TextField(
                controller: km,
                autofocus: true,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: tr('Distance in km'))),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () async {
                final v = AppStrings.parseNum(km.text);
                final r = await store.api
                    .send('POST', '/api/rides/${open['id']}/close', body: {
                  if (v != null) ...{
                    'distance_source': 'manual_review',
                    'manual_distance_km': v,
                  },
                });
                if (!ctx.mounted) return;
                if (!r.ok) {
                  showSnack(ctx, r.error, error: true);
                  return;
                }
                Navigator.pop(ctx);
                await store.refresh();
              },
              child: const Text('End trip'),
            ),
          ],
        );
      }),
    );
  }

  /// Runs [then] with the server id of the current trip.
  Future<void> _withTrip(
      BuildContext context, void Function(String id) then) async {
    var id = store.openRide?['id']?.toString() ?? await gps.resolveServerId();
    if (id == null) {
      await store.sync.flush(force: true);
      id = await gps.resolveServerId();
    }
    if (!context.mounted) return;
    id == null
        ? showSnack(context, 'You can add this when you are online.',
            error: true)
        : then(id);
  }

  void addStop(BuildContext context) => _withTrip(
      context,
      (id) => openAddStopSheet(context, store.api,
          rideId: id,
          lat: gps.lastLat,
          lng: gps.lastLng,
          onSaved: store.refresh));

  void addJob(BuildContext context) => _withTrip(
      context,
      (id) => openJobSheet(context, store.api,
          rideId: id,
          mileageKmpl: store.mileageKmpl,
          fuelPricePaise: store.fuelPricePaise,
          onSaved: store.refresh));

  void whereTo(BuildContext context, {String? near}) =>
      pushPage(context, 'Where to?', WhereToScreen(actions: this, near: near));

  // ---------- Money ----------
  void addFuel(BuildContext context, {Map<String, dynamic>? voice}) =>
      openFuelForm(context, store, voice: voice);
  void addMaintenance(BuildContext context, {Map<String, dynamic>? voice}) =>
      openMaintenanceForm(context, store, voice: voice);
  void addExpense(BuildContext context, {Map<String, dynamic>? voice}) =>
      openExpenseForm(context, store,
          voice: voice, rideId: store.openRide?['id']?.toString());
  void addIncome(BuildContext context, {Map<String, dynamic>? voice}) =>
      openIncomeForm(context, store,
          voice: voice, rideId: store.openRide?['id']?.toString());
  void scanBill(BuildContext context) => scanAnyBill(context, store);

  /// Everything that can be added, one tap from any tab.
  Future<void> quickAdd(BuildContext context) async {
    if (store.bike == null) {
      return openBikeSheet(context, store.api, onSaved: store.refresh);
    }
    final pick = await showBikeSheet<void Function(BuildContext)>(
      context,
      'Add',
      Builder(builder: (ctx) {
        Widget row(IconData icon, String title, String subtitle,
                void Function(BuildContext) run) =>
            RowTile(
                icon: icon,
                title: title,
                subtitle: subtitle,
                chevron: true,
                onTap: () => Navigator.pop(ctx, run));
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _BigAdd(
                        icon: CupertinoIcons.doc_text_viewfinder,
                        title: 'Scan any bill',
                        subtitle: 'A photo fills it in',
                        bright: true,
                        onTap: () => Navigator.pop(ctx, scanBill)),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: _BigAdd(
                        icon: CupertinoIcons.mic_fill,
                        title: 'Voice entry',
                        subtitle: 'Say it, that is all',
                        onTap: () => Navigator.pop(ctx, voiceEntry)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 26),
            Section(header: 'Money', children: [
              row(Icons.local_gas_station_rounded, 'Petrol',
                  'Amount, rate and litres', addFuel),
              row(CupertinoIcons.wrench_fill, 'Maintenance',
                  'Several parts, labour and bill photo', addMaintenance),
              row(CupertinoIcons.arrow_down_left, 'Income',
                  'Who paid, when and how much', addIncome),
              row(CupertinoIcons.doc_text_fill, 'Other expense',
                  'Parking, toll, washing', addExpense),
            ]),
            if (rideInProgress)
              Section(header: 'This trip', children: [
                row(CupertinoIcons.location_solid, 'Stop', 'Mark where you are',
                    addStop),
                row(CupertinoIcons.briefcase_fill, 'Paid job',
                    'Fare, fees and distance', addJob),
              ]),
            Section(header: 'Bike', children: [
              row(CupertinoIcons.bell_fill, 'Service reminder',
                  'By date or by distance', (c) => openServiceSheet(c, store)),
              row(CupertinoIcons.doc_fill, 'Document', 'RC, PUC or insurance',
                  (c) => openDocumentSheet(c, store)),
            ]),
            Section(header: 'Tools', children: [
              row(CupertinoIcons.arrow_branch, 'Where to?',
                  'Best way there for a two-wheeler', whereTo),
              row(Icons.local_gas_station_rounded, 'Petrol pumps near me',
                  'Closest first', (c) => whereTo(c, near: 'gas_station')),
              row(Icons.currency_rupee_rounded, 'Offer calculator',
                  'Check if a paid trip is worth taking', offerCalculator),
            ]),
          ],
        );
      }),
    );
    if (pick != null && context.mounted) pick(context);
  }

  void offerCalculator(BuildContext context) =>
      openOfferCalculatorSheet(context,
          mileageKmpl: store.mileageKmpl, fuelPricePaise: store.fuelPricePaise);

  void voiceEntry(BuildContext context) =>
      openVoiceSheet(context, store.api, onParsed: (p) {
        if (!context.mounted) return;
        switch (p['intent']?.toString()) {
          case 'refuel':
            addFuel(context, voice: p);
          case 'maintenance':
            addMaintenance(context, voice: p);
          case 'income':
            addIncome(context, voice: p);
          case 'expense':
            addExpense(context, voice: p);
          case 'ride_close' when rideInProgress:
            endTrip(context);
          case 'ride_start' when !rideInProgress:
            startTrip(context);
          default:
            showSnack(context,
                'Not sure what to add. Say for example "petrol 200 rupees".',
                error: true);
        }
      });
}

/// One of the two quickest ways to add something.
class _BigAdd extends StatelessWidget {
  final IconData icon;
  final String title, subtitle;
  final bool bright;
  final VoidCallback onTap;
  const _BigAdd(
      {required this.icon,
      required this.title,
      required this.subtitle,
      this.bright = false,
      required this.onTap});

  @override
  Widget build(BuildContext context) => Pressable(
        label: title,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 17, 12, 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            color: bright ? BikeColors.primary : null,
            gradient: bright
                ? null
                : const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF22394B), Color(0xFF0C141B)]),
          ),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon,
                size: 32,
                color: bright ? Colors.white : const Color(0xFFFF8A45)),
            const SizedBox(height: 16),
            Text(title,
                style: const TextStyle(
                    fontSize: 17,
                    letterSpacing: -.4,
                    fontWeight: FontWeight.w700,
                    color: Colors.white)),
            const SizedBox(height: 2),
            Text(subtitle,
                style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: bright
                        ? const Color(0xFF3A1002)
                        : const Color(0xFFB9C6D0))),
          ]),
        ),
      );
}
