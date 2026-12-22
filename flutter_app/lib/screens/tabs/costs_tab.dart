import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../l10n/app_localizations.dart';
import '../../state/bike_store.dart';
import '../../theme.dart';
import '../../utils.dart';
import '../../widgets/ios_ui.dart';
import '../ride_actions.dart';

class CostsTab extends StatefulWidget {
  final BikeStore store;
  final RideActions actions;
  final ScrollController scroll;
  const CostsTab(
      {super.key,
      required this.store,
      required this.actions,
      required this.scroll});

  @override
  State<CostsTab> createState() => _CostsTabState();
}

class _CostsTabState extends State<CostsTab> {
  bool _fuel = true;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final store = widget.store;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final month = store.dash?['month_summary'] as Map?;
        final spent = month?[_fuel ? 'fuel_paise' : 'maint_paise'] as num?;
        final rows = _fuel ? store.fuelLogs : store.bills;
        void add() => _fuel
            ? widget.actions.addFuel(context)
            : widget.actions.addMaintenance(context);
        return AppPage(
          title: l.tabCosts,
          controller: widget.scroll,
          onRefresh: store.refresh,
          trailing: IconButton(
            tooltip: _fuel ? l.addFuel : l.addPartMaint,
            onPressed: store.bike == null ? null : add,
            icon: Icon(CupertinoIcons.add,
                color: context.palette.accent, size: 25),
          ),
          children: [
            AppSegmented<bool>(
              options: {true: 'Petrol', false: l.maintenanceLabel},
              value: _fuel,
              onChanged: (v) => setState(() => _fuel = v),
            ),
            const SizedBox(height: 18),
            if (store.hasFailed(DataSection.costs))
              const LoadFailed()
            else if (!store.isLoaded(DataSection.costs))
              const LoadingBlock()
            else ...[
              if (spent != null) ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Spent this month',
                            style: TextStyle(
                                fontSize: 14, color: context.palette.muted)),
                        const SizedBox(height: 2),
                        BigNumber(Fmt.rsShort(spent), '', size: 34),
                        if (_fuel)
                          Text(
                              '${Fmt.litres(month?['fuel_ml'] as num?)} L filled',
                              style: TextStyle(
                                  fontSize: 13.5,
                                  color: context.palette.muted)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24),
              ],
              if (rows.isEmpty) ...[
                EmptyState(
                  icon: _fuel
                      ? Icons.local_gas_station_outlined
                      : CupertinoIcons.wrench,
                  title: _fuel ? 'No petrol entries yet' : 'No maintenance yet',
                  message: _fuel
                      ? 'Add each fill to see your real mileage and spend.'
                      : 'Add parts and garage bills to track their cost.',
                ),
                FilledButton(
                    onPressed: store.bike == null ? null : add,
                    child: Text(_fuel ? l.addFuel : l.addPartMaint)),
              ] else
                Section(
                  header: _fuel ? 'Fills' : 'Bills',
                  children: [
                    for (final r in rows)
                      _fuel ? _fill(r as Map) : _bill(l, r as Map),
                  ],
                ),
            ],
          ],
        );
      },
    );
  }

  Widget _fill(Map f) => RowTile(
        icon: Icons.local_gas_station_rounded,
        color: BikeColors.orange,
        title: Fmt.dayTitle(f['business_date']?.toString()),
        subtitle: [
          '${Fmt.litres(f['qty_ml'] as num?)} L at ${Fmt.rs(f['rate_paise'] as num?)}',
          if (f['odo_m'] != null) '${Fmt.km(f['odo_m'] as num?)} km',
          if (f['is_full_tank'] == 1) 'Full tank',
        ].join(' · '),
        value: Fmt.rsShort(f['amount_paise'] as num?),
      );

  Widget _bill(AppLocalizations l, Map b) => RowTile(
        icon: CupertinoIcons.wrench_fill,
        color: BikeColors.gray,
        title: b['vendor_name']?.toString() ?? l.maintenanceLabel,
        subtitle: [
          Fmt.dayTitle(b['business_date']?.toString()),
          ...((b['items'] as List?) ?? []).map((x) => '${x['item_name']}'),
        ].join(' · '),
        value: Fmt.rsShort(b['total_paise'] as num?),
      );
}
