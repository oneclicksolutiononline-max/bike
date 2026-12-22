import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../services/gps_tracker.dart';
import '../state/bike_store.dart';
import '../widgets/ios_ui.dart';
import 'garage_sheets.dart';
import 'modals.dart';
import 'route_planner_screen.dart';

/// Ride, fuel and planning flows shared by the tabs.
class RideActions {
  final BikeStore store;
  final GpsTracker gps;
  const RideActions(this.store, this.gps);

  /// True while this phone holds an unfinished ride.
  bool get recordingHere =>
      gps.state == RideTrackState.recording ||
      gps.state == RideTrackState.acquiring ||
      gps.state == RideTrackState.paused ||
      gps.state == RideTrackState.interrupted;

  bool get rideInProgress => store.openRide != null || recordingHere;

  Future<void> startRide(BuildContext context,
      {RoutePlannerResult? planned}) async {
    final bike = store.bike;
    if (bike == null) return;
    final sel = await openStartRideSheet(
      context,
      store.api,
      sync: store.sync,
      bike: bike,
      latestOdoM: store.latestOdoM,
      defaultMode: bike['distance_mode']?.toString() ?? store.lastMode,
      defaultPurpose: store.lastPurpose,
      prefilledDestination: planned?.destinationLabel,
    );
    if (sel == null) return;
    await store.rememberRideChoice(sel.purpose, sel.distanceMode);
    await gps.startRide(
      targetBikeId: bike['id'].toString(),
      purpose: sel.purpose,
      mode: sel.distanceMode,
      startOdoM: sel.startOdoM,
      startPlace: sel.destination,
      note: sel.note,
      destLat: planned?.destLat,
      destLng: planned?.destLng,
      plannedDistanceM: planned?.plannedDistanceM,
      plannedDurationSec: planned?.plannedDurationSec,
      plannedPolyline: planned?.plannedPolyline,
      existingServerId: sel.serverRideId,
    );
    await store.refresh();
  }

  Future<void> endRide(BuildContext context) async {
    final bike = store.bike;
    final open = store.openRide ??
        (gps.localRideId != null
            ? <String, dynamic>{
                'id': gps.serverRideId ?? gps.localRideId,
                'start_odo_m': null,
                'distance_mode': gps.distanceMode,
              }
            : null);
    if (bike == null || open == null) return;
    final closed = await openEndRideReviewSheet(
      context,
      store.api,
      sync: store.sync,
      bike: bike,
      openRide: open,
      gpsDistanceM: gps.distanceM,
      elapsedSec: gps.elapsedSec,
      movingSec: gps.movingSec,
      pausedSec: gps.pausedSec,
      gapCount: gps.gapCount,
      distanceMode: open['distance_mode']?.toString() ?? gps.distanceMode,
      mileageKmpl: store.mileageKmpl,
      fuelPricePaise: store.fuelPricePaise,
    );
    if (closed) {
      await gps.stopAndFinalize();
      gps.clearClosed();
      await store.refresh();
    }
  }

  void planRoute(BuildContext context) => pushPage(
        context,
        'Plan route',
        RoutePlannerScreen(
          api: store.api,
          mileageKmpl: store.mileageKmpl,
          fuelPricePaise: store.fuelPricePaise,
          onStartWithRoute: (r) {
            if (context.mounted) startRide(context, planned: r);
          },
        ),
      );

  void addFuel(BuildContext context, {Map<String, dynamic>? prefill}) {
    final bike = store.bike;
    if (bike == null) return;
    openFuelSheet(context, store.api,
        bike: bike,
        latestOdoM: store.latestOdoM,
        prefill: prefill,
        onSaved: store.refresh);
  }

  /// The ride that stops, jobs and expenses belong to.
  String get rideId =>
      store.openRide?['id']?.toString() ??
      gps.serverRideId ??
      gps.localRideId ??
      '';

  void addStop(BuildContext context) => openAddStopSheet(context, store.api,
      rideId: rideId,
      lat: gps.lastLat,
      lng: gps.lastLng,
      onSaved: store.refresh);

  void addJob(BuildContext context) => openJobSheet(context, store.api,
      rideId: rideId,
      mileageKmpl: store.mileageKmpl,
      fuelPricePaise: store.fuelPricePaise,
      onSaved: store.refresh);

  void addExpense(BuildContext context) => openExpenseSheet(context, store.api,
      rideId: rideId, onSaved: store.refresh);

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
            if (rideInProgress)
              Section(header: 'This ride', children: [
                row(CupertinoIcons.location_solid, 'Stop', 'Mark where you are',
                    addStop),
                row(CupertinoIcons.briefcase_fill, 'Paid job',
                    'Fare, fees and distance', addJob),
                row(CupertinoIcons.doc_text_fill, 'Ride expense',
                    'Parking, toll or other', addExpense),
              ]),
            Section(header: 'Bike', children: [
              row(Icons.local_gas_station_rounded, 'Petrol',
                  'Litres, price and odometer', addFuel),
              row(CupertinoIcons.wrench_fill, 'Maintenance',
                  'Parts and garage bill', addMaintenance),
              row(CupertinoIcons.bell_fill, 'Service reminder',
                  'By date or by distance', (c) => openServiceSheet(c, store)),
              row(CupertinoIcons.doc_fill, 'Document', 'RC, PUC or insurance',
                  (c) => openDocumentSheet(c, store)),
            ]),
            Section(header: 'Tools', children: [
              row(CupertinoIcons.arrow_branch, 'Plan a route',
                  'Compare two-wheeler routes', planRoute),
              row(Icons.currency_rupee_rounded, 'Offer calculator',
                  'Check if a paid trip is worth taking', offerCalculator),
              row(CupertinoIcons.mic_fill, 'Voice entry',
                  'Say it and the form fills itself', voiceEntry),
            ]),
          ],
        );
      }),
    );
    if (pick != null && context.mounted) pick(context);
  }

  void addMaintenance(BuildContext context) {
    final bike = store.bike;
    if (bike == null) return;
    openMaintSheet(context, store.api,
        bike: bike, latestOdoM: store.latestOdoM, onSaved: store.refresh);
  }

  void offerCalculator(BuildContext context) =>
      openOfferCalculatorSheet(context,
          mileageKmpl: store.mileageKmpl, fuelPricePaise: store.fuelPricePaise);

  void voiceEntry(BuildContext context) =>
      openVoiceSheet(context, store.api, onParsed: (p) {
        if (!context.mounted) return;
        switch (p['intent']?.toString()) {
          case 'refuel':
            addFuel(context, prefill: p);
          case 'maintenance':
            addMaintenance(context);
          case 'ride_close' when rideInProgress:
            endRide(context);
          default:
            startRide(context);
        }
      });
}
