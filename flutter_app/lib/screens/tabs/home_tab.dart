import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/calc.dart';
import '../../l10n/app_localizations.dart';
import '../../services/gps_tracker.dart';
import '../../state/account.dart';
import '../../state/bike_store.dart';
import '../../theme.dart';
import '../../utils.dart';
import '../../widgets/cockpit.dart';
import '../../widgets/ios_ui.dart';
import '../../widgets/live_ride_map.dart';
import '../garage_screens.dart';
import '../modals.dart';
import '../ride_actions.dart';
import '../search_screen.dart';
import 'trips_tab.dart' show tripTile;

/// The bike's instrument cluster: range while parked, speed while riding.
class HomeTab extends StatelessWidget {
  final BikeStore store;
  final GpsTracker gps;
  final RideActions actions;
  final Account account;
  final ValueChanged<int> goTo;
  final ScrollController scroll;
  const HomeTab({
    super.key,
    required this.store,
    required this.gps,
    required this.actions,
    required this.account,
    required this.goTo,
    required this.scroll,
  });

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: context.palette.isDark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: Scaffold(
        body: ListenableBuilder(
          listenable: Listenable.merge([store, gps]),
          builder: (context, _) => CustomScrollView(
            controller: scroll,
            physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics()),
            slivers: [
              SliverToBoxAdapter(
                  child: SizedBox(height: MediaQuery.paddingOf(context).top)),
              CupertinoSliverRefreshControl(onRefresh: store.refresh),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                    16, 6, 16, MediaQuery.paddingOf(context).bottom + 16),
                sliver: SliverList.list(
                    children: [_header(context), ..._body(context)]),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    final p = context.palette;
    final name = store.bike?['name']?.toString() ?? 'My Bike';
    return Row(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: Semantics(
              button: store.bike != null,
              label: '$name. Switch bike',
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: store.bike == null
                    ? null
                    : () => pushPage(
                        context, 'Vehicles', VehiclesScreen(store: store)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 21,
                                letterSpacing: -0.6,
                                fontWeight: FontWeight.w700)),
                      ),
                      const SizedBox(width: 6),
                      Icon(CupertinoIcons.chevron_down,
                          size: 15, color: p.muted),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        _LiveStatus(store: store),
        IconButton(
          tooltip: 'Search',
          onPressed: () => openSearch(context,
              store: store, actions: actions, account: account, goTo: goTo),
          icon: Icon(CupertinoIcons.search, color: p.text, size: 23),
        ),
        IconButton(
          tooltip: 'Alerts',
          onPressed: () =>
              pushPage(context, 'Alerts', AlertsScreen(store: store)),
          icon: Badge(
            isLabelVisible: store.alerts.isNotEmpty,
            backgroundColor: BikeColors.reserve,
            textColor: Colors.white,
            label: Text('${store.alerts.length}'),
            child: Icon(CupertinoIcons.bell, color: p.text, size: 24),
          ),
        ),
      ],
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
        const SizedBox(height: 16),
        CockpitGauge(
          value: null,
          labels: const ['E', '¼', '½', '¾', 'F'],
          semanticLabel: 'No bike yet',
          child: Icon(Icons.two_wheeler_rounded,
              size: 120, color: context.palette.muted),
        ),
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
    return actions.rideInProgress ? _riding(context, l) : _parked(context, l);
  }

  Widget _dial(BuildContext context, String value, String unit, String note) {
    final p = context.palette;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(value,
            textScaler: TextScaler.noScaling,
            style: TextStyle(
                fontSize: 80,
                height: 1.05,
                letterSpacing: -4,
                fontWeight: FontWeight.w700,
                color: p.text,
                fontFeatures: const [FontFeature.tabularFigures()])),
        Text(unit,
            textScaler: TextScaler.noScaling,
            style: TextStyle(fontSize: 16, color: p.muted)),
        const SizedBox(height: 6),
        Text(note,
            textScaler: TextScaler.noScaling,
            style:
                TextStyle(fontSize: 14, color: p.text.withValues(alpha: .75))),
      ],
    );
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
    final odo = store.currentOdoM;
    final range = store.rangeKm;
    final pct = (fa['estimated_fuel_percent'] as num?)?.toDouble();
    final due = store.bikeAlerts.firstOrNull as Map?;

    return [
      const SizedBox(height: 10),
      CockpitGauge(
        value: pct == null ? null : pct / 100,
        labels: const ['E', '¼', '½', '¾', 'F'],
        reserve: 0.12,
        semanticLabel: range == null
            ? 'Fuel range not known yet'
            : 'About ${range.round()} kilometres of petrol left',
        child: range != null
            ? _dial(context, '${range.round()}', 'km left in the tank',
                '${Fmt.litresShort(fa['estimated_fuel_ml'] as num?)} L at ${store.mileageKmpl!.toStringAsFixed(1)} km/L')
            : _dial(context, Fmt.km(dash['today_completed_m'] as num?),
                'km today', ''),
      ),
      if (odo != null) ...[
        const SizedBox(height: 4),
        Center(child: OdometerDrums(meters: odo)),
        if (meterOff)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('GPS odometer',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: p.muted)),
          ),
      ],
      const SizedBox(height: 28),
      SlideAction(
          label: 'Slide to start trip',
          onDone: () => actions.startTrip(context)),
      const SizedBox(height: 28),
      FigureRow([
        (
          value: '${Fmt.km(dash['today_completed_m'] as num?)} km',
          label: 'Today',
          color: null
        ),
        (
          value: Fmt.rsWhole(dash['today_income_paise'] as num?),
          label: 'Income today',
          color: p.money(dash['today_income_paise'] as num?)
        ),
        (
          value: Fmt.rsWhole(dash['today_est_fuel_paise'] as num?),
          label: 'Petrol used',
          color: null
        ),
      ]),
      const SizedBox(height: 32),
      _today(context),
      Section(
        header: l.comingUp,
        children: [
          if (due == null)
            RowTile(
              icon: CupertinoIcons.checkmark_alt,
              title: l.allCaughtUp,
              subtitle: 'No service or document is due',
            )
          else
            for (final a in store.bikeAlerts.take(3))
              alertTile(context, store, a as Map),
        ],
      ),
      _soFar(context),
    ];
  }

  Widget _today(BuildContext context) {
    final trips = store.todaysTrips;
    return Section(
      header: 'Today\'s trips',
      headerAction: TextButton(
          style: TextButton.styleFrom(
              minimumSize: const Size(44, 32), padding: EdgeInsets.zero),
          onPressed: () => goTo(1),
          child: const Text('All trips')),
      children: trips.isEmpty
          ? const [
              RowTile(
                  title: 'No trips yet today',
                  subtitle: 'Each trip appears here when you end it.')
            ]
          : [for (final r in trips) tripTile(context, store, r)],
    );
  }

  /// Everything the bike has cost and earned since it was added.
  Widget _soFar(BuildContext context) {
    final p = context.palette;
    final t = store.lifetime;
    if (t.isEmpty) return const SizedBox.shrink();
    num n(String k) => (t[k] as num?) ?? 0;
    final balance = n('balance_paise');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      HeroFigure(
          label: 'Spent on this bike so far',
          value: Fmt.rsWhole(n('spent_paise')),
          note: t['since'] == null
              ? 'Nothing recorded yet'
              : 'Since ${Fmt.date('${t['since']}')}, over ${Fmt.km(n('distance_m'))} km'),
      const SizedBox(height: 14),
      if (n('spent_paise') > 0) ...[
        SplitBar([
          (n('fuel_paise'), p.text),
          (n('maint_paise'), BikeColors.primary),
          (n('other_paise'), p.muted),
        ]),
        const SizedBox(height: 14),
      ],
      Section(children: [
        RowTile(
            title: 'Petrol',
            subtitle: '${Fmt.litres(n('fuel_ml'))} L',
            value: Fmt.rs(n('fuel_paise')),
            onTap: () => goTo(2)),
        RowTile(
            title: 'Maintenance',
            value: Fmt.rs(n('maint_paise')),
            onTap: () => goTo(2)),
        if (n('other_paise') > 0)
          RowTile(
              title: 'Other',
              subtitle: 'Parking, toll, documents and more',
              value: Fmt.rs(n('other_paise')),
              onTap: () => goTo(2)),
        RowTile(
            title: 'Income',
            value: Fmt.rs(n('income_paise')),
            onTap: () => goTo(2)),
        RowTile(
            title: balance >= 0
                ? 'Earned more than spent'
                : 'Spent more than earned',
            trailing: Text(Fmt.rs(balance.abs()),
                style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: p.money(balance)))),
      ]),
    ]);
  }

  // ---------- Riding ----------
  List<Widget> _riding(BuildContext context, AppLocalizations l) {
    final p = context.palette;
    final paused = gps.state == RideTrackState.paused;
    final interrupted = gps.state == RideTrackState.interrupted;
    final here = actions.recordingHere;
    final stopped = paused || interrupted;
    final poly = store.openRide?['planned_polyline']?.toString() ?? '';
    final speed = stopped ? 0 : ((gps.lastSpeedMps ?? 0) * 3.6).round();
    final (gpsLabel, gpsColor) = switch (gps.gpsQuality) {
      'good' => (l.gpsGood, p.success),
      'denied' => (l.gpsDenied, p.danger),
      'acquiring' => (l.gpsAcquiring, p.muted),
      'approximate' => ('Not precise', p.warning),
      _ => (l.gpsWeak, p.warning),
    };

    return [
      const SizedBox(height: 10),
      if (here) ...[
        CockpitGauge(
          value: (speed / 120).clamp(0, 1).toDouble(),
          labels: const ['0', '30', '60', '90', '120'],
          semanticLabel: stopped ? 'Trip paused' : '$speed kilometres per hour',
          child: _dial(
              context,
              '$speed',
              'km/h',
              interrupted
                  ? 'Interrupted'
                  : paused
                      ? 'Paused'
                      : 'Tracking'),
        ),
        const SizedBox(height: 4),
        Center(child: OdometerDrums(meters: gps.distanceM, minDigits: 3)),
        const SizedBox(height: 28),
      ],
      if (interrupted || !here) ...[
        Callout(
          color: p.warning,
          icon: CupertinoIcons.exclamationmark_triangle_fill,
          child: Text(
            interrupted
                ? '${l.rideInterrupted}. ${Fmt.km2(gps.distanceM)} km is saved on this phone.'
                : 'A trip is open, but this phone is not recording it. End it to start a new one.',
            style: const TextStyle(fontSize: 14.5, height: 1.4),
          ),
        ),
        const SizedBox(height: 18),
      ],
      Row(children: [
        if (here) ...[
          Expanded(
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size(64, 64)),
              onPressed: stopped ? gps.resume : gps.pause,
              icon: Icon(
                  stopped
                      ? CupertinoIcons.play_fill
                      : CupertinoIcons.pause_fill,
                  size: 19),
              label: Text(stopped ? l.resume : l.pauseRide),
            ),
          ),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
                backgroundColor: BikeColors.danger,
                minimumSize: const Size(64, 64)),
            onPressed: () => actions.endTrip(context),
            icon: const Icon(CupertinoIcons.stop_fill, size: 19),
            label: const Text('End trip'),
          ),
        ),
      ]),
      const SizedBox(height: 28),
      if (here) ...[
        FigureRow([
          (
            value: Fmt.duration(gps.elapsedSec),
            label: l.elapsedTime,
            color: null
          ),
          (
            value: Fmt.duration(gps.movingSec),
            label: l.movingTime,
            color: null
          ),
          (
            value: gpsLabel,
            label:
                gps.gapCount > 0 ? '${l.gpsGaps}: ${gps.gapCount}' : 'Signal',
            color: gpsColor
          ),
        ]),
        const SizedBox(height: 24),
        LiveRideMapCard(
          recordedSegments: gps.segments,
          plannedPath: poly.isEmpty ? const [] : BikeCalc.decodePolyline(poly),
          currentLat: gps.lastLat,
          currentLng: gps.lastLng,
          height: 320,
        ),
        const SizedBox(height: 32),
      ],
      Section(
        header: 'Add to this trip',
        children: [
          RowTile(
              icon: CupertinoIcons.location_solid,
              title: l.addStop,
              chevron: true,
              onTap: () => actions.addStop(context)),
          RowTile(
              icon: CupertinoIcons.briefcase_fill,
              title: l.addJob,
              chevron: true,
              onTap: () => actions.addJob(context)),
          RowTile(
              icon: Icons.local_gas_station_rounded,
              title: l.addFuel,
              chevron: true,
              onTap: () => actions.addFuel(context)),
          RowTile(
              icon: CupertinoIcons.doc_text_fill,
              title: 'Add expense',
              chevron: true,
              onTap: () => actions.addExpense(context)),
        ],
      ),
    ];
  }
}

/// Dot and word: live, offline, syncing or needing attention. Tapping it says
/// when the data was last read.
class _LiveStatus extends StatelessWidget {
  final BikeStore store;
  const _LiveStatus({required this.store});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([store.status, store.sync]),
        builder: (context, _) {
          final p = context.palette;
          final st = store.status.value;
          final sync = store.sync;
          final at = st.at == null
              ? 'Not updated yet'
              : 'Updated ${Fmt.clock(st.at!)}';
          final (color, text, detail) = sync.attentionCount > 0
              ? (
                  p.danger,
                  'Check',
                  '${sync.attentionCount} saved on this phone could not sync'
                )
              : !st.online
                  ? (p.warning, 'Offline', at)
                  : sync.pendingCount > 0
                      ? (
                          p.warning,
                          'Syncing',
                          '${sync.pendingCount} waiting to sync'
                        )
                      : (p.success, 'Live', at);
          return Semantics(
            button: true,
            label: '$text. $detail',
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => showSnack(context, detail),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Row(children: [
                  Container(
                      width: 8,
                      height: 8,
                      decoration:
                          BoxDecoration(color: color, shape: BoxShape.circle)),
                  const SizedBox(width: 6),
                  Text(text, style: TextStyle(fontSize: 14, color: p.muted)),
                ]),
              ),
            ),
          );
        },
      );
}
