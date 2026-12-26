import 'dart:async';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../l10n/strings.dart';
import '../services/gps_tracker.dart';
import '../services/sync_engine.dart';
import '../services/maps_service.dart';
import '../state/bike_store.dart';
import '../theme.dart';
import '../utils.dart';
import '../services/consents.dart';
import '../widgets/ios_ui.dart';
import 'forgot_trip.dart';
import 'document_form.dart';
import 'garage_sheets.dart';
import 'lend.dart';
import 'modals.dart';
import 'money_forms.dart';
import 'trip_detail_screen.dart';
import 'meter.dart' show openMeter;
import 'signs.dart' show openTank;
import 'where_to_screen.dart';
import '../widgets/motion.dart';
import '../widgets/words.dart';
import '../l10n/tongue.dart';
import '../layout.dart';
import 'plan_screens.dart' show allow;

/// Whether trips can be measured here. Asks for what is missing.
Future<bool> locationReady(BuildContext context, GpsTracker gps) async {
  if (!await Consents.need('location') || !context.mounted) return false;
  final p = await gps.requestForegroundLocation();
  if (p.granted) return true;
  if (!context.mounted) return false;
  final open = await confirmDialog(context,
      title:
          p.serviceEnabled ? 'Location is off for My Bike' : 'Turn on location',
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
Future<void> offerBackground(BuildContext context) async {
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
    if (store.lent) {
      return showSnack(context,
          '${store.openRide!['rider_name']} has the vehicle now. End that trip first.',
          error: true);
    }
    if (!await allow(context, store.plans, 'gps')) return;
    if (!context.mounted || !await locationReady(context, gps)) return;
    final id = 'lride_${const Uuid().v4()}';
    final at = DateTime.now().toUtc().toIso8601String();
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
    await gps.startRide(
      announcement: await SyncEngine.row(
          id: id,
          type: 'ride_start',
          entityId: id,
          path: '/api/rides/start',
          body: body),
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
    // Tracking goes on whether or not the server hears of it now.
    final out = await store.sync.sendNow(id);
    final serverId = (out.data['ride'] as Map?)?['id']?.toString();
    if (serverId != null) await gps.setServerId(serverId);
    await store.refresh();
    if (context.mounted) await offerBackground(context);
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
    final entry = GpsTracker.closeId(localId);
    // Its place names are still looked up; a crash meanwhile only loses them.
    store.sync.hold(entry);
    final body = await gps.stopAndFinalize();
    if (body == null) return store.sync.release(entry);
    unawaited(HapticFeedback.heavyImpact());
    final from = gps.firstPoint, to = gps.lastPoint;
    final places = await Future.wait([
      from == null
          ? Future.value(null)
          : GpsTracker.placeName(from.lat, from.lng),
      to == null ? Future.value(null) : GpsTracker.placeName(to.lat, to.lng),
    ]);
    if (to != null) {
      // Known here at once, also without internet.
      await store.keepParked(Parked(
          lat: to.lat, lng: to.lng, at: '${body['at']}', place: places[1]));
    }
    await store.sync
        .amend(entry, {'start_place': places[0], 'place': places[1]});
    // The start goes first, when it is still waiting.
    if (await gps.resolveServerId() == null) {
      await store.sync.flush(force: true);
    }
    final out = await store.sync.sendNow(entry);
    final ride = <String, dynamic>{
      ...body,
      'id': await gps.resolveServerId() ?? localId,
      'distance_m': body['gps_distance_m'],
      'start_place': places[0],
      'end_place': places[1],
      'business_date': Fmt.ymd(startedAt ?? DateTime.now()),
      'start_at': startedAt?.toUtc().toIso8601String(),
      'end_at': body['at'],
      ...?(out.data['ride'] as Map?)?.cast<String, dynamic>(),
    };
    gps.clearClosed();
    unawaited(store.refresh());
    if (!context.mounted) return;
    if (!out.sent) {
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
    final entry = 'close_${open['id']}';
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
                    fontSize: Type.body,
                    height: 1.4,
                    color: ctx.palette.muted)),
            const SizedBox(height: 14),
            TextField(
                controller: km,
                autofocus: true,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: tr('Distance in km'))),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () async {
                final v = AppStrings.parseNum(km.text);
                final r = await store.sync.submit(
                    id: entry,
                    type: 'trip_end',
                    path: '/api/rides/${open['id']}/close',
                    body: {
                      'at': DateTime.now().toUtc().toIso8601String(),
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
    final local = recordingHere ? gps.localRideId : null;
    final id = await gps.resolveServerId() ??
        store.openRide?['id']?.toString() ??
        // Not known to the server yet; filled in when it is.
        (local == null ? null : '{{RIDE_ID:$local}}');
    if (!context.mounted) return;
    id == null
        ? showSnack(context, 'You can add this when you are online.',
            error: true)
        : then(id);
  }

  void addStop(BuildContext context) => _withTrip(
      context,
      (id) => openAddStopSheet(context, store.sync,
          rideId: id,
          lat: gps.lastLat,
          lng: gps.lastLng,
          onSaved: store.refresh));

  void addJob(BuildContext context) => _withTrip(
      context,
      (id) => openJobSheet(context, store.sync,
          rideId: id,
          mileageKmpl: store.mileageKmpl,
          fuelPricePaise: store.fuelPricePaise,
          onSaved: store.refresh));

  /// Goes on when the plan has [feature]; otherwise says so.
  Future<void> _if(
      BuildContext context, String feature, VoidCallback go) async {
    if (await allow(context, store.plans, feature, riding: recordingHere) &&
        context.mounted) {
      go();
    }
  }

  void whereTo(BuildContext context,
          {String? near, bool typing = false, bool listening = false}) =>
      _if(
          context,
          'routes',
          () => pushPage(
              context,
              'Where to?',
              WhereToScreen(
                  actions: this,
                  near: near,
                  typing: typing,
                  listening: listening)));

  // ---------- Money ----------
  void addFuel(BuildContext context, {Map<String, dynamic>? voice}) =>
      _if(context, 'fuel', () => openFuelForm(context, store, voice: voice));
  void addMaintenance(BuildContext context, {Map<String, dynamic>? voice}) =>
      _if(context, 'maintenance',
          () => openMaintenanceForm(context, store, voice: voice));
  void addExpense(BuildContext context, {Map<String, dynamic>? voice}) => _if(
      context,
      'expenses',
      () => openExpenseForm(context, store,
          voice: voice, rideId: store.openRide?['id']?.toString()));
  void addIncome(BuildContext context, {Map<String, dynamic>? voice}) => _if(
      context,
      'income',
      () => openIncomeForm(context, store,
          voice: voice, rideId: store.openRide?['id']?.toString()));
  void scanBill(BuildContext context) =>
      _if(context, 'ocr', () => scanAnyBill(context, store));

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
            const SizedBox(height: 18),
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
            Section(header: 'Trip', children: [
              row(CupertinoIcons.clock_fill, 'Forgot to start the trip?',
                  'Enter the km, petrol is worked out', forgotTrip),
            ]),
            if (rideInProgress)
              Section(header: 'This trip', children: [
                row(CupertinoIcons.location_solid, 'Stop', 'Mark where you are',
                    addStop),
                row(CupertinoIcons.briefcase_fill, 'Paid job',
                    'Fare, fees and distance', addJob),
              ]),
            Section(header: 'Bike', children: [
              if (store.fuelAnalytics['estimated_fuel_ml'] != null)
                row(
                    CupertinoIcons.drop_fill,
                    'Petrol in the tank',
                    'It went to reserve, or the litres are wrong',
                    (c) => openTank(c, store)),
              if (!rideInProgress)
                row(CupertinoIcons.person_badge_plus, 'Share vehicle',
                    'Give it to someone and see where it is', lend),
              if (!rideInProgress)
                row(CupertinoIcons.gauge, 'Meter reading',
                    'Start and close of the day', (c) => openMeter(c, store)),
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

  /// A trip that was ridden without the app.
  void forgotTrip(BuildContext context) =>
      _if(context, 'gps', () => openForgotTrip(context, store));

  void lend(BuildContext context) =>
      _if(context, 'gps', () => lendVehicle(context, store));

  void offerCalculator(BuildContext context) =>
      openOfferCalculatorSheet(context,
          mileageKmpl: store.mileageKmpl, fuelPricePaise: store.fuelPricePaise);

  void voiceEntry(BuildContext context) =>
      _if(context, 'voice', () => _voiceEntry(context));

  void _voiceEntry(BuildContext context) =>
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
                    colors: [Color(0xFF34373D), Color(0xFF17191C)]),
          ),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon,
                size: 32,
                color: bright ? Colors.white : const Color(0xFFFF8A45)),
            const SizedBox(height: 16),
            Text(title,
                style: const TextStyle(
                    fontSize: Type.heading,
                    letterSpacing: -.4,
                    fontWeight: FontWeight.w700,
                    color: Colors.white)),
            const SizedBox(height: 2),
            Text(subtitle,
                style: TextStyle(
                    fontSize: Type.small,
                    fontWeight: FontWeight.w500,
                    color: bright
                        ? const Color(0xFF3A1002)
                        : const Color(0xFFC2C5CA))),
          ]),
        ),
      );
}
