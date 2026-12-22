import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../l10n/app_localizations.dart';
import '../../state/bike_store.dart';
import '../../theme.dart';
import '../../utils.dart';
import '../../widgets/ios_ui.dart';
import '../trip_detail_screen.dart';

class TripsTab extends StatelessWidget {
  final BikeStore store;
  final ScrollController scroll;
  const TripsTab({super.key, required this.store, required this.scroll});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final month = store.tripsMonth;
        return AppPage(
          title: l.tabTrips,
          controller: scroll,
          onRefresh: store.refresh,
          children: [
            PeriodStepper(
              label: Fmt.monthTitle(month),
              onPrevious: () => store.setTripsMonth(Fmt.shiftMonth(month, -1)),
              onNext: month.compareTo(Fmt.thisMonth()) >= 0
                  ? null
                  : () => store.setTripsMonth(Fmt.shiftMonth(month, 1)),
            ),
            const SizedBox(height: 8),
            if (store.hasFailed(DataSection.trips))
              const LoadFailed()
            else if (!store.isLoaded(DataSection.trips))
              const LoadingBlock()
            else if (store.history.isEmpty)
              const EmptyState(
                icon: CupertinoIcons.map,
                title: 'No trips this month',
                message: 'Start a ride from Home and it will show up here.',
              )
            else
              for (final g in store.history) _day(context, l, g as Map),
          ],
        );
      },
    );
  }

  Widget _day(BuildContext context, AppLocalizations l, Map group) {
    final items = (group['items'] as List?) ?? [];
    return Section(
      header: Fmt.dayTitle(group['date']?.toString()),
      headerAction: Text('${Fmt.km(group['total_distance_m'] as num?)} km',
          style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: context.palette.muted)),
      children: [
        for (final it in items) _entry(context, l, it as Map<String, dynamic>)
      ],
    );
  }

  Widget _entry(
      BuildContext context, AppLocalizations l, Map<String, dynamic> it) {
    switch (it['kind']) {
      case 'ride':
        final from = it['start_place']?.toString() ?? '';
        final to = it['end_place']?.toString() ?? '';
        final work = (it['ride_purpose'] ?? 'personal') != 'personal';
        return RowTile(
          icon:
              work ? CupertinoIcons.briefcase_fill : Icons.two_wheeler_rounded,
          color: work ? BikeColors.indigo : BikeColors.primary,
          title: from.isEmpty && to.isEmpty
              ? 'Ride'
              : [from, to].where((x) => x.isNotEmpty).join(' → '),
          subtitle:
              '${Fmt.purpose(it['ride_purpose'])} · ${Fmt.time(it['start_at']?.toString())} · ${Fmt.distanceSource(it['distance_source'])}',
          value: it['distance_m'] == null
              ? 'Active'
              : '${Fmt.km(it['distance_m'] as num?)} km',
          chevron: true,
          onTap: () => pushPage(
            context,
            'Trip',
            TripDetailScreen(
                api: store.api,
                rideId: '${it['id']}',
                initialRide: it,
                onChanged: store.refresh),
          ),
        );
      case 'fuel':
        return RowTile(
          icon: Icons.local_gas_station_rounded,
          color: BikeColors.orange,
          title: '${Fmt.litres(it['qty_ml'] as num?)} L petrol',
          subtitle: it['pump_name']?.toString() ?? 'Petrol pump',
          value: Fmt.rsShort(it['amount_paise'] as num?),
        );
      case 'bill':
        return RowTile(
          icon: CupertinoIcons.wrench_fill,
          color: BikeColors.gray,
          title: it['vendor_name']?.toString() ?? l.maintenanceLabel,
          subtitle: l.maintenanceLabel,
          value: Fmt.rsShort(it['total_paise'] as num?),
        );
      default:
        return RowTile(
          icon: CupertinoIcons.doc_text_fill,
          color: BikeColors.gray,
          title: Fmt.capitalize(it['category'] ?? 'expense'),
          subtitle: it['note']?.toString().isNotEmpty == true
              ? it['note'].toString()
              : 'Ride expense',
          value: Fmt.rsShort(it['amount_paise'] as num?),
        );
    }
  }
}
