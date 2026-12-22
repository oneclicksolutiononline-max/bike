import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/calc.dart';
import '../../l10n/app_localizations.dart';
import '../../services/gps_tracker.dart';
import '../../state/bike_store.dart';
import '../../theme.dart';
import '../../utils.dart';
import '../../widgets/bike_visuals.dart';
import '../../widgets/ios_ui.dart';
import '../../widgets/live_ride_map.dart';
import '../garage_screens.dart';
import '../modals.dart';
import '../ride_actions.dart';

class HomeTab extends StatelessWidget {
  final BikeStore store;
  final GpsTracker gps;
  final RideActions actions;
  final ScrollController scroll;
  const HomeTab({
    super.key,
    required this.store,
    required this.gps,
    required this.actions,
    required this.scroll,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([store, gps]),
      builder: (context, _) {
        final p = context.palette;
        final bike = store.bike;
        final name = bike?['name']?.toString() ?? 'My Bike';
        return AppPage(
          title: name,
          controller: scroll,
          onRefresh: store.refresh,
          largeTitle: bike == null
              ? null
              : Semantics(
                  button: true,
                  label: '$name. Switch bike',
                  excludeSemantics: true,
                  child: GestureDetector(
                    onTap: () => pushPage(
                        context, 'Vehicles', VehiclesScreen(store: store)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                            child: Text(name,
                                maxLines: 1, overflow: TextOverflow.ellipsis)),
                        const SizedBox(width: 6),
                        Icon(CupertinoIcons.chevron_down,
                            size: 17, color: p.muted),
                      ],
                    ),
                  ),
                ),
          trailing: IconButton(
            tooltip: 'Alerts',
            onPressed: () =>
                pushPage(context, 'Alerts', AlertsScreen(store: store)),
            icon: Badge(
              isLabelVisible: store.alerts.isNotEmpty,
              backgroundColor: BikeColors.red,
              label: Text('${store.alerts.length}'),
              child: Icon(CupertinoIcons.bell, color: p.accent, size: 24),
            ),
          ),
          children: _body(context),
        );
      },
    );
  }

  List<Widget> _body(BuildContext context) {
    final l = AppLocalizations.of(context);
    if (store.dash == null) {
      return store.hasFailed(DataSection.home)
          ? [
              const EmptyState(
                icon: CupertinoIcons.wifi_slash,
                title: 'Cannot load your bike',
                message: 'Check the internet connection and try again.',
              ),
              FilledButton(onPressed: store.refresh, child: Text(l.retry)),
            ]
          : const [LoadingBlock()];
    }
    if (store.bike == null) {
      return [
        const SizedBox(height: 32),
        const Center(child: BikeHeroArtwork(width: 190, height: 132)),
        EmptyState(
            icon: CupertinoIcons.add_circled,
            title: l.addBikeTitle,
            message: l.addBikeSub),
        FilledButton(
          onPressed: () =>
              openBikeSheet(context, store.api, onSaved: store.refresh),
          child: Text(l.addBikeBtn),
        ),
      ];
    }
    return [
      _LiveStatusRow(store: store),
      const SizedBox(height: 10),
      ...actions.rideInProgress ? _riding(context, l) : _parked(context, l),
    ];
  }

  // ---------- Parked ----------
  List<Widget> _parked(BuildContext context, AppLocalizations l) {
    final p = context.palette;
    final bike = store.bike!;
    final dash = store.dash!;
    final fa = store.fuelAnalytics;
    final meterOff = bike['distance_mode'] == 'gps_only' ||
        bike['meter_working'] == 0 ||
        store.latestOdoM == null;
    final odo = meterOff ? dash['virtual_odo_m'] as num? : store.latestOdoM;
    final reading = dash['latest_reading'] as Map?;
    final pct = (fa['estimated_fuel_percent'] as num?)?.toDouble();
    final leftMl = fa['estimated_fuel_ml'] as num?;
    final tankMl = bike['tank_capacity_ml'] as num?;

    return [
      Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(meterOff ? 'GPS odometer' : 'Odometer',
                            style: TextStyle(fontSize: 14, color: p.muted)),
                        const SizedBox(height: 2),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: BigNumber(Fmt.km(odo), 'km', size: 36),
                        ),
                        const SizedBox(height: 2),
                        Text(
                            meterOff
                                ? l.meterUnavailable
                                : Fmt.todayRelativeTime(
                                    reading?['reading_at']?.toString()),
                            style: TextStyle(fontSize: 13, color: p.muted)),
                      ],
                    ),
                  ),
                  const BikeHeroArtwork(width: 124, height: 87),
                ],
              ),
              const SizedBox(height: 16),
              SegmentedFuelBar(percent: pct),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                      child: Text(
                          leftMl == null
                              ? 'Fuel level not known yet'
                              : 'About ${Fmt.litresShort(leftMl)}${tankMl == null ? '' : ' of ${Fmt.litresShort(tankMl)}'} L left',
                          style: TextStyle(fontSize: 13, color: p.muted))),
                  const SizedBox(width: 10),
                  Text(
                      store.mileageKmpl == null
                          ? l.setMileage
                          : '${store.mileageKmpl!.toStringAsFixed(1)} km/L',
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w600)),
                ],
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 14),
      FilledButton.icon(
        onPressed: () => actions.startRide(context),
        icon: const Icon(CupertinoIcons.play_fill, size: 20),
        label: Text(l.startRide),
      ),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => actions.planRoute(context),
            icon: const Icon(CupertinoIcons.arrow_branch, size: 19),
            label: Text(l.planRoute),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => actions.addFuel(context),
            icon: const Icon(Icons.local_gas_station_rounded, size: 19),
            label: Text(l.addFuel),
          ),
        ),
      ]),
      const SizedBox(height: 24),
      Section(
        header: 'Today',
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Row(children: [
              _stat(p, 'Distance', '${Fmt.km(dash['today_completed_m'])} km'),
              _stat(p, 'Fuel used',
                  Fmt.rsShort(dash['today_est_fuel_paise'] as num?)),
              _stat(p, 'Earned',
                  Fmt.rsShort(dash['today_net_earnings_paise'] as num?),
                  color: p.success),
            ]),
          ),
        ],
      ),
      Section(
        header: l.comingUp,
        children: [
          if (store.bikeAlerts.isEmpty)
            RowTile(
              icon: CupertinoIcons.checkmark_alt,
              color: BikeColors.activeGreen,
              title: l.allCaughtUp,
              subtitle: 'No service or document is due',
            )
          else
            for (final a in store.bikeAlerts.take(3))
              alertTile(context, store, a as Map),
        ],
      ),
      Section(
        header: 'Tools',
        children: [
          RowTile(
              icon: Icons.currency_rupee_rounded,
              color: BikeColors.teal,
              title: l.offerCalc,
              subtitle: 'Check if a paid trip is worth taking',
              chevron: true,
              onTap: () => actions.offerCalculator(context)),
          RowTile(
              icon: CupertinoIcons.mic_fill,
              color: BikeColors.red,
              title: l.voiceEntryTitle,
              subtitle: 'Say it and the form fills itself',
              chevron: true,
              onTap: () => actions.voiceEntry(context)),
        ],
      ),
    ];
  }

  Widget _stat(BikePalette p, String label, String value, {Color? color}) =>
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 13, color: p.muted)),
            const SizedBox(height: 3),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(value,
                  style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.5,
                      color: color ?? p.text,
                      fontFeatures: const [FontFeature.tabularFigures()])),
            ),
          ],
        ),
      );

  // ---------- Riding ----------
  List<Widget> _riding(BuildContext context, AppLocalizations l) {
    final p = context.palette;
    final open = store.openRide;
    final rideId =
        open?['id']?.toString() ?? gps.serverRideId ?? gps.localRideId ?? '';
    final paused = gps.state == RideTrackState.paused;
    final interrupted = gps.state == RideTrackState.interrupted;
    final here = actions.recordingHere;
    final poly = open?['planned_polyline']?.toString() ?? '';
    final speed = ((gps.lastSpeedMps ?? 0) * 3.6).round();
    final (gpsLabel, gpsColor) = switch (gps.gpsQuality) {
      'good' => (l.gpsGood, p.success),
      'denied' => (l.gpsDenied, p.danger),
      'acquiring' => (l.gpsAcquiring, p.warning),
      _ => (l.gpsWeak, p.warning),
    };

    return [
      if (interrupted || !here) ...[
        Callout(
          color: p.warning,
          icon: CupertinoIcons.exclamationmark_triangle_fill,
          child: Text(
            interrupted
                ? '${l.rideInterrupted}. ${Fmt.km2(gps.distanceM)} km is saved on this phone.'
                : 'This ride is open but this phone is not recording it. End it when you are done.',
            style: const TextStyle(fontSize: 14, height: 1.35),
          ),
        ),
        const SizedBox(height: 12),
      ],
      if (here) ...[
        LiveRideMapCard(
          recordedSegments: gps.segments,
          plannedPath: poly.isEmpty ? const [] : BikeCalc.decodePolyline(poly),
          currentLat: gps.lastLat,
          currentLng: gps.lastLng,
          badgeLabel: paused ? l.ridePaused : l.rideActive,
          isPaused: paused || interrupted,
          height: 250,
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: FittedBox(
                          child: BigNumber(Fmt.km2(gps.distanceM), 'km',
                              size: 46)),
                    ),
                    StatusBadge(label: gpsLabel, color: gpsColor),
                  ],
                ),
                const SizedBox(height: 14),
                Row(children: [
                  _stat(p, l.elapsedTime, Fmt.duration(gps.elapsedSec)),
                  _stat(p, l.movingTime, Fmt.duration(gps.movingSec)),
                  _stat(p, l.speed, '$speed km/h'),
                ]),
                if (gps.gapCount > 0) ...[
                  const SizedBox(height: 10),
                  Text('${l.gpsGaps}: ${gps.gapCount}',
                      style: TextStyle(fontSize: 13, color: p.muted)),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
      ],
      Row(children: [
        if (here) ...[
          Expanded(
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(56)),
              onPressed: paused || interrupted ? gps.resume : gps.pause,
              icon: Icon(
                  paused || interrupted
                      ? CupertinoIcons.play_fill
                      : CupertinoIcons.pause_fill,
                  size: 19),
              label: Text(paused || interrupted ? l.resume : l.pauseRide),
            ),
          ),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
                backgroundColor: BikeColors.danger,
                minimumSize: const Size.fromHeight(56)),
            onPressed: () => actions.endRide(context),
            icon: const Icon(CupertinoIcons.stop_fill, size: 19),
            label: Text(l.endRide),
          ),
        ),
      ]),
      const SizedBox(height: 24),
      Section(
        header: 'Add to this ride',
        children: [
          RowTile(
              icon: CupertinoIcons.location_solid,
              color: BikeColors.indigo,
              title: l.addStop,
              chevron: true,
              onTap: () => openAddStopSheet(context, store.api,
                  rideId: rideId,
                  lat: gps.lastLat,
                  lng: gps.lastLng,
                  onSaved: store.refresh)),
          RowTile(
              icon: Icons.currency_rupee_rounded,
              color: BikeColors.activeGreen,
              title: l.addJob,
              chevron: true,
              onTap: () => openJobSheet(context, store.api,
                  rideId: rideId,
                  mileageKmpl: store.mileageKmpl,
                  fuelPricePaise: store.fuelPricePaise,
                  onSaved: store.refresh)),
          RowTile(
              icon: Icons.local_gas_station_rounded,
              color: BikeColors.orange,
              title: l.addFuel,
              chevron: true,
              onTap: () => actions.addFuel(context)),
          RowTile(
              icon: CupertinoIcons.doc_text_fill,
              color: BikeColors.gray,
              title: 'Add expense',
              chevron: true,
              onTap: () => openExpenseSheet(context, store.api,
                  rideId: rideId, onSaved: store.refresh)),
        ],
      ),
    ];
  }
}

/// Green dot while data is fresh, amber when offline or waiting to sync.
class _LiveStatusRow extends StatelessWidget {
  final BikeStore store;
  const _LiveStatusRow({required this.store});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([store.status, store.sync]),
        builder: (context, _) {
          final p = context.palette;
          final st = store.status.value;
          final sync = store.sync;
          final at = st.at == null ? '' : ' · Updated ${Fmt.clock(st.at!)}';
          final (color, text) = sync.attentionCount > 0
              ? (
                  p.danger,
                  '${sync.attentionCount} saved ${sync.attentionCount == 1 ? 'entry needs' : 'entries need'} attention'
                )
              : !st.online
                  ? (p.warning, 'Offline$at')
                  : sync.pendingCount > 0
                      ? (
                          p.warning,
                          'Syncing ${sync.pendingCount} saved on phone'
                        )
                      : (BikeColors.activeGreen, 'Live$at');
          return Row(
            children: [
              Container(
                  width: 8,
                  height: 8,
                  decoration:
                      BoxDecoration(color: color, shape: BoxShape.circle)),
              const SizedBox(width: 7),
              Expanded(
                child: Text(text,
                    style: TextStyle(fontSize: 13.5, color: p.muted)),
              ),
            ],
          );
        },
      );
}
