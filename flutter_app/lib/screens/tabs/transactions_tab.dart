import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import '../../state/bike_store.dart';
import '../../theme.dart';
import '../../utils.dart';
import '../../widgets/cockpit.dart';
import '../../widgets/ios_ui.dart';
import '../../widgets/shell_actions.dart';
import '../ride_actions.dart';
import '../transaction_screen.dart';
import '../../widgets/words.dart';
import '../../widgets/freshness.dart';

enum _Filter { all, fuel, maintenance, other, income }

/// All money in and out, by month and day.
class TransactionsTab extends StatefulWidget {
  final BikeStore store;
  final RideActions actions;
  final ScrollController scroll;
  const TransactionsTab(
      {super.key,
      required this.store,
      required this.actions,
      required this.scroll});

  @override
  State<TransactionsTab> createState() => _TransactionsTabState();
}

class _TransactionsTabState extends State<TransactionsTab> {
  _Filter _show = _Filter.all;

  bool _matches(Map t) => switch (_show) {
        _Filter.all => true,
        _Filter.fuel => t['kind'] == 'fuel',
        _Filter.maintenance => t['kind'] == 'maintenance',
        _Filter.income => t['direction'] == 'in',
        _Filter.other => t['kind'] == 'expense' || t['kind'] == 'document',
      };

  void _add(BuildContext context) => switch (_show) {
        _Filter.fuel => widget.actions.addFuel(context),
        _Filter.maintenance => widget.actions.addMaintenance(context),
        _Filter.income => widget.actions.addIncome(context),
        _Filter.other => widget.actions.addExpense(context),
        _Filter.all => widget.actions.quickAdd(context),
      };

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final p = context.palette;
        final month = store.moneyMonth;
        num n(String k) => (store.totals[k] as num?) ?? 0;
        final byDay = <String, List<Map>>{};
        for (final t in store.transactions.cast<Map>().where(_matches)) {
          (byDay['${t['date']}'] ??= []).add(t);
        }
        return AppPage(
          title: 'Transactions',
          controller: widget.scroll,
          onRefresh: store.refresh,
          trailing: HeadButton(
              icon: CupertinoIcons.doc_text_viewfinder,
              label: 'Scan any bill',
              onTap: store.bike == null
                  ? null
                  : () => widget.actions.scanBill(context)),
          lead: 5,
          children: [
            FreshnessMark(store: store, section: DataSection.money),
            PeriodStepper(
              label: Fmt.monthTitle(month),
              onPrevious: () => store.setMoneyMonth(Fmt.shiftMonth(month, -1)),
              onNext: month.compareTo(Fmt.thisMonth()) >= 0
                  ? null
                  : () => store.setMoneyMonth(Fmt.shiftMonth(month, 1)),
            ),
            const SizedBox(height: 8),
            if (store.hasFailed(DataSection.money))
              const LoadFailed()
            else if (!store.isLoaded(DataSection.money))
              const LoadingBlock()
            else ...[
              Panel(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                    HeroFigure(
                        label: 'Spent this month',
                        value: Fmt.rsWhole(n('spent_paise'))),
                    const SizedBox(height: 14),
                    if (n('spent_paise') > 0) ...[
                      SplitBar([
                        (n('fuel_paise'), p.text),
                        (n('maint_paise'), BikeColors.primary),
                        (n('other_paise'), p.muted),
                      ]),
                      const SizedBox(height: 16),
                    ],
                    FigureStrip([
                      (
                        value: Fmt.rsWhole(n('fuel_paise')),
                        label: 'Petrol',
                        color: null,
                        icon: null
                      ),
                      (
                        value: Fmt.rsWhole(n('maint_paise')),
                        label: 'Maintenance',
                        color: n('maint_paise') > 0 ? p.accent : null,
                        icon: null
                      ),
                      (
                        value: Fmt.rsWhole(n('income_paise')),
                        label: 'Income',
                        color: p.money(n('income_paise')),
                        icon: null
                      ),
                    ]),
                  ])),
              const SizedBox(height: 4),
              AppSegmented<_Filter>(
                options: const {
                  _Filter.all: 'All',
                  _Filter.fuel: 'Petrol',
                  _Filter.maintenance: 'Service',
                  _Filter.other: 'Other',
                  _Filter.income: 'Income',
                },
                value: _show,
                onChanged: (v) => setState(() => _show = v),
              ),
              const SizedBox(height: 12),
              if (byDay.isEmpty) ...[
                const EmptyState(
                  icon: CupertinoIcons.arrow_right_arrow_left,
                  title: 'Nothing here this month',
                  message:
                      'Scan a bill or add petrol, maintenance and income yourself.',
                ),
                FilledButton(
                    onPressed: store.bike == null ? null : () => _add(context),
                    child: const Text('Add')),
              ],
              for (final d in byDay.entries)
                Section(quiet: true, header: Fmt.dayTitle(d.key), children: [
                  for (final t in d.value) transactionTile(context, store, t),
                ]),
            ],
          ],
        );
      },
    );
  }
}
