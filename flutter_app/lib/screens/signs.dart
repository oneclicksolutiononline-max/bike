import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:uuid/uuid.dart';
import '../l10n/strings.dart';
import '../l10n/tongue.dart';
import '../layout.dart';
import '../state/bike_store.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/ios_ui.dart';
import '../widgets/words.dart';
import 'modals.dart';

// Signs: what a petrol budget and the mileage have to say. Nobody's
// appointment, so nothing here is "done".

IconData signIcon(Object? kind) =>
    kind == 'budget' ? Icons.currency_rupee_rounded : CupertinoIcons.gauge;

void openSign(BuildContext context, BikeStore store, Map sign) =>
    sign['kind'] == 'budget'
        ? openBudget(context, store)
        : _openMileage(context, sign);

/// What petrol may cost in a month. Nothing is blocked by it; it only says so.
Future<void> openBudget(BuildContext context, BikeStore store) =>
    showBikeSheet<void>(context, 'Petrol budget', _Budget(store: store));

class _Budget extends StatefulWidget {
  final BikeStore store;
  const _Budget({required this.store});

  @override
  State<_Budget> createState() => _BudgetState();
}

class _BudgetState extends State<_Budget> {
  late final int? _was = widget.store.fuelBudgetPaise;
  late final _rs =
      TextEditingController(text: _was == null ? '' : '${_was ~/ 100}');
  bool _busy = false;

  @override
  void dispose() {
    _rs.dispose();
    super.dispose();
  }

  Future<void> _save(num? rs) async {
    if (_busy) return;
    setState(() => _busy = true);
    final store = widget.store, id = store.bikeId;
    final r = await store.sync.submit(
        id: const Uuid().v4(),
        type: 'budget',
        method: 'PUT',
        path: '/api/bikes/$id/budget',
        body: {'rs': rs});
    if (!mounted) return;
    if (!r.ok) {
      setState(() => _busy = false);
      return showSnack(context, r.error, error: true);
    }
    showSnack(context, rs == null ? 'Budget removed' : 'Budget saved');
    Navigator.pop(context);
    await store.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final used = widget.store.monthFuelPaise;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(
          'My Bike tells you when four fifths of it are used, and when it is over.',
          style: TextStyle(fontSize: Type.body, height: 1.4, color: p.muted)),
      const SizedBox(height: 14),
      TextField(
          key: const ValueKey('budget_rs'),
          controller: _rs,
          autofocus: _was == null,
          keyboardType: TextInputType.number,
          style: const TextStyle(
              fontFamily: BikeTheme.fontFamily,
              fontFamilyFallback: BikeTheme.fontFamilyFallback,
              fontSize: 30,
              letterSpacing: -1,
              fontWeight: FontWeight.w700),
          decoration: InputDecoration(
              labelText: tr('Petrol for a month'), prefixText: '₹ ')),
      const SizedBox(height: 10),
      Text('${Fmt.rsWhole(used)} used this month',
          style: TextStyle(fontSize: Type.small, color: p.muted)),
      const SizedBox(height: 16),
      FilledButton(
          onPressed: _busy
              ? null
              : () {
                  final rs = AppStrings.parseNum(_rs.text);
                  rs == null || rs < 1
                      ? showSnack(context, 'Enter an amount for a month.',
                          error: true)
                      : _save(rs);
                },
          child: Text(_busy ? 'Saving' : 'Save')),
      if (_was != null) ...[
        const SizedBox(height: 6),
        TextButton(
            onPressed: _busy ? null : () => _save(null),
            child: const Text('Remove the budget')),
      ],
    ]);
  }
}

void _openMileage(BuildContext context, Map sign) => showBikeSheet<void>(
    context,
    'Mileage is down',
    Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(
          'The last full tank gave ${sign['now_kmpl']} km a litre. Usually it is ${sign['usual_kmpl']}. Look at these, the easiest first:',
          style: TextStyle(
              fontSize: Type.body, height: 1.4, color: context.palette.muted)),
      const SizedBox(height: 12),
      const Section(children: [
        RowTile(
            icon: Icons.tire_repair_rounded,
            title: 'Air in the tyres',
            subtitle: 'Soft tyres take the most petrol'),
        RowTile(
            icon: Icons.air_rounded,
            title: 'Air filter',
            subtitle: 'Clean it, or change it when it is dark'),
        RowTile(
            icon: Icons.link_rounded,
            title: 'Chain',
            subtitle: 'Clean, oiled, neither tight nor loose'),
        RowTile(
            icon: Icons.block_rounded,
            title: 'Brakes',
            subtitle: 'The wheel should turn freely by hand'),
        RowTile(
            icon: Icons.electric_bolt_rounded,
            title: 'Spark plug and engine oil',
            subtitle: 'At the garage, with the next service'),
      ]),
      Text(
          'Much city traffic, a passenger or a different pump can also be the reason. If the next tank is as low, go to the garage.',
          style: TextStyle(
              fontSize: Type.small, height: 1.4, color: context.palette.muted)),
    ]));
