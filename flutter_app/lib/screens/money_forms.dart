import 'dart:async';
import 'dart:io';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';
import '../l10n/strings.dart';
import '../services/bill_reader.dart';
import '../state/bike_store.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/ios_ui.dart';
import 'camera_screen.dart';
import 'signs.dart' show openTank;
import 'modals.dart' show showBikeSheet;
import 'profile_fields.dart' show PickField;
import '../widgets/words.dart';
import '../l10n/tongue.dart';
import '../services/sync_engine.dart';
import '../services/ai_consent.dart';
import '../layout.dart';

Future<void> openFuelForm(BuildContext context, BikeStore store,
        {BillRead? read, File? photo, Map<String, dynamic>? voice}) =>
    showBikeSheet(context, 'Add petrol',
        _FuelForm(store: store, read: read, photo: photo, voice: voice));

Future<void> openMaintenanceForm(BuildContext context, BikeStore store,
        {BillRead? read, File? photo, Map<String, dynamic>? voice}) =>
    showBikeSheet(context, 'Add maintenance',
        _MaintenanceForm(store: store, read: read, photo: photo, voice: voice));

Future<void> openExpenseForm(BuildContext context, BikeStore store,
        {BillRead? read,
        File? photo,
        Map<String, dynamic>? voice,
        String? rideId}) =>
    showBikeSheet(
        context,
        'Add expense',
        _ExpenseForm(
            store: store,
            read: read,
            photo: photo,
            voice: voice,
            rideId: rideId));

Future<void> openIncomeForm(BuildContext context, BikeStore store,
        {Map<String, dynamic>? voice, String? rideId}) =>
    showBikeSheet(context, 'Add income',
        _IncomeForm(store: store, voice: voice, rideId: rideId));

/// Photo first: reads it, decides what kind of bill it is and opens that form.
Future<void> scanAnyBill(BuildContext context, BikeStore store) async {
  await AiConsent.ask(context);
  if (!context.mounted) return;
  final photo = await takePhoto(context,
      hint: 'Petrol slip, pump display or garage bill');
  if (photo == null || !context.mounted) return;
  final read = await _withProgress(
      context, 'Reading the bill', BillReader.read(photo, store.api));
  if (!context.mounted) return;
  await switch (read.kind) {
    'maintenance' =>
      openMaintenanceForm(context, store, read: read, photo: photo),
    'expense' => openExpenseForm(context, store, read: read, photo: photo),
    _ => openFuelForm(context, store, read: read, photo: photo),
  };
}

Future<T> _withProgress<T>(
    BuildContext context, String label, Future<T> work) async {
  final nav = Navigator.of(context, rootNavigator: true);
  unawaited(showCupertinoDialog<void>(
    context: context,
    builder: (_) => PopScope(
      canPop: false,
      child: CupertinoAlertDialog(
        content: Column(children: [
          const CupertinoActivityIndicator(radius: 14),
          const SizedBox(height: 14),
          Text(label),
        ]),
      ),
    ),
  ));
  try {
    return await work;
  } finally {
    nav.pop();
  }
}

const _uuid = Uuid();
const _decimal = TextInputType.numberWithOptions(decimal: true);

double? _num(TextEditingController c) => AppStrings.parseNum(c.text);
String _plain(double? v) => v == null
    ? ''
    : v == v.roundToDouble()
        ? v.toStringAsFixed(0)
        : v.toStringAsFixed(2);

/// Date, photos, scanning and saving, the same for every form.
abstract class _MoneyForm extends StatefulWidget {
  final BikeStore store;
  final BillRead? read;
  final File? photo;
  final Map<String, dynamic>? voice;
  const _MoneyForm({required this.store, this.read, this.photo, this.voice});
}

abstract class _MoneyFormState<T extends _MoneyForm> extends State<T> {
  BikeStore get store => widget.store;
  final _clientId = _uuid.v4();
  DateTime when = DateTime.now();
  final List<({String id, File file, Future<String?> key})> photos = [];
  final note = TextEditingController();
  String? message;
  bool reading = false;
  bool busy = false;

  /// What it is called while it waits to be sent.
  String get kind;

  /// Endpoint, and the photo category on the server.
  String get path;
  String get photoCategory;
  void fill(BillRead r);

  /// The request, or an error text.
  Object body(List<String> photoKeys);
  Widget fields();

  @override
  void initState() {
    super.initState();
    if (widget.photo != null) _attach(widget.photo!);
    if (widget.read != null) _use(widget.read!);
  }

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  void _attach(File f) {
    final id = _uuid.v4();
    final key = store.api
        .uploadFile(f, photoCategory, bikeId: store.bikeId, uploadId: id)
        .then<String?>((k) => k)
        .catchError((_) => null);
    photos.add((id: id, file: f, key: key));
  }

  void _use(BillRead r) {
    if (r.date != null) {
      when = DateTime(r.date!.year, r.date!.month, r.date!.day, 12);
    }
    fill(r);
    message = r.message;
  }

  Future<void> _photo({required bool read}) async {
    if (read) await AiConsent.ask(context);
    if (!mounted) return;
    final f = await takePhoto(context,
        hint: read ? 'Keep the whole bill in the picture' : '');
    if (f == null || !mounted) return;
    setState(() {
      _attach(f);
      reading = read;
      if (read) message = null;
    });
    if (!read) return;
    final r = await BillReader.read(f, store.api);
    if (!mounted) return;
    setState(() {
      reading = false;
      _use(r);
    });
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
        context: context,
        initialDate: when,
        firstDate: DateTime(now.year - 15),
        lastDate: now);
    if (d == null) return;
    final today = Fmt.ymd(d) == Fmt.ymd(now);
    setState(() => when = today ? now : DateTime(d.year, d.month, d.day, 12));
  }

  Future<void> _save() async {
    if (busy) return;
    final problem = body(const []);
    if (problem is String) {
      showSnack(context, problem, error: true);
      return;
    }
    setState(() => busy = true);
    // A photo that is not up by now goes along with the entry.
    final keys = await Future.wait(photos.map((p) => Future.any([
          p.key,
          Future<String?>.delayed(const Duration(seconds: 2)),
        ])));
    final files = [
      for (final (i, p) in photos.indexed)
        if (keys[i] == null)
          PendingFile(p.id, p.file.path, photoCategory, store.bikeId)
    ];
    final data =
        body([for (final (i, p) in photos.indexed) keys[i] ?? 'file:${p.id}'])
            as Map<String, dynamic>;
    data.addAll({
      'bike_id': store.bikeId,
      'client_id': _clientId,
      'note': note.text.trim(),
    });
    final r = await store.sync.submit(
        id: _clientId, type: kind, path: path, body: data, files: files);
    if (!mounted) return;
    if (!r.ok) {
      setState(() => busy = false);
      showSnack(context, r.error, error: true);
      return;
    }
    unawaited(HapticFeedback.mediumImpact());
    showSnack(
        context,
        r.kept
            ? 'Saved on this phone. It will sync when you are online.'
            : r.lostPhotos > 0
                ? 'Saved, but the photo could not be uploaded'
                : 'Saved');
    Navigator.pop(context);
    unawaited(store.refresh());
  }

  Widget gap([double h = 10]) => SizedBox(height: h);

  Widget dateField() => PickField(
      label: 'Date',
      value: Fmt.dayTitle(Fmt.ymd(when)),
      icon: CupertinoIcons.calendar,
      onTap: _pickDate);

  Widget text(TextEditingController c, String label,
          {bool number = false,
          ValueChanged<String>? onChanged,
          bool words = false}) =>
      TextField(
          controller: c,
          keyboardType: number ? _decimal : TextInputType.text,
          textCapitalization: number
              ? TextCapitalization.none
              : words
                  ? TextCapitalization.words
                  : TextCapitalization.sentences,
          onChanged: onChanged,
          decoration: InputDecoration(labelText: tr(label)));

  Widget chips(List<String> options, TextEditingController into) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Wrap(spacing: 8, runSpacing: 8, children: [
          for (final o in options)
            ActionChip(
                label: Text(o), onPressed: () => setState(() => into.text = o)),
        ]),
      );

  Widget _photoStrip() => SizedBox(
        height: 84,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            for (final ph in photos)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 10),
                child: Stack(children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Image.file(ph.file,
                        width: 84, height: 84, fit: BoxFit.cover),
                  ),
                  Positioned(
                    right: 0,
                    top: 0,
                    child: IconButton(
                      tooltip: tr('Remove photo'),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => setState(() => photos.remove(ph)),
                      icon: const Icon(CupertinoIcons.xmark_circle_fill,
                          color: Colors.white,
                          shadows: [Shadow(blurRadius: 6)]),
                    ),
                  ),
                ]),
              ),
            Semantics(
              button: true,
              label: tr('Attach a photo'),
              excludeSemantics: true,
              child: GestureDetector(
                onTap: () => _photo(read: false),
                child: Container(
                  width: 84,
                  decoration: BoxDecoration(
                      color: context.palette.fill,
                      borderRadius: BorderRadius.circular(14)),
                  child: Icon(CupertinoIcons.camera,
                      color: context.palette.muted, size: 25),
                ),
              ),
            ),
          ],
        ),
      );

  bool get canScan => true;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (canScan) ...[
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
                minimumSize: const Size(64, Touch.button)),
            onPressed: reading ? null : () => _photo(read: true),
            icon: reading
                ? const CupertinoActivityIndicator()
                : const Icon(CupertinoIcons.doc_text_viewfinder, size: 22),
            label: Text(reading ? 'Reading the bill' : 'Scan bill to fill in'),
          ),
          if (message != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Semantics(
                liveRegion: true,
                child: Text(message!,
                    style: TextStyle(
                        fontSize: Type.small, height: 1.4, color: p.muted)),
              ),
            ),
          gap(18),
        ],
        fields(),
        gap(),
        text(note, 'Note (optional)'),
        gap(18),
        Text('Photos', style: TextStyle(fontSize: Type.small, color: p.muted)),
        gap(8),
        _photoStrip(),
        gap(22),
        FilledButton(
            onPressed: busy || reading ? null : _save,
            child: Text(busy ? 'Saving' : 'Save')),
      ],
    );
  }
}

// ---------- Petrol ----------
class _FuelForm extends _MoneyForm {
  const _FuelForm({required super.store, super.read, super.photo, super.voice});
  @override
  State<_FuelForm> createState() => _FuelFormState();
}

class _FuelFormState extends _MoneyFormState<_FuelForm> {
  final litres = TextEditingController();
  final rate = TextEditingController();
  final amount = TextEditingController();
  final pump = TextEditingController();
  final meter = TextEditingController();
  bool full = false;
  List<String> pumps = const [];

  /// The two values typed last decide the third.
  final List<String> _typed = ['rate'];

  @override
  String get path => '/api/fuel';
  @override
  String get kind => 'fuel';
  @override
  String get photoCategory => 'receipt';

  @override
  void initState() {
    final last = widget.store.fuelPricePaise;
    if (last != null) rate.text = _plain(last / 100);
    final v = widget.voice;
    if (v != null) {
      litres.text = _plain((v['qty_l'] as num?)?.toDouble());
      if (v['rate'] != null) rate.text = _plain((v['rate'] as num).toDouble());
      amount.text = _plain((v['amount'] as num?)?.toDouble());
      pump.text = '${v['vendor_name'] ?? v['place'] ?? ''}';
      full = v['is_full_tank'] == true;
    }
    super.initState();
    store.api.get('/api/vendors?type=pump', cacheKey: 'pumps').then((r) {
      if (!mounted) return;
      setState(() => pumps = [
            for (final x in ((r.data['vendors'] as List?) ?? []).take(5))
              '${(x as Map)['name']}'
          ]);
    });
  }

  @override
  void dispose() {
    for (final c in [litres, rate, amount, pump, meter]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  void fill(BillRead r) {
    if (r.litres != null) litres.text = _plain(r.litres);
    if (r.rate != null) rate.text = _plain(r.rate);
    if (r.amount != null) amount.text = _plain(r.amount);
    if (r.vendor != null) pump.text = r.vendor!;
    if (r.litres == null) _solve('litres');
    if (r.amount == null) _solve('amount');
  }

  void _edited(String field) {
    _typed
      ..remove(field)
      ..add(field);
    if (_typed.length > 2) _typed.removeAt(0);
    if (_typed.length < 2) return;
    _solve(['litres', 'rate', 'amount'].firstWhere((f) => !_typed.contains(f)));
  }

  void _solve(String field) {
    final l = _num(litres), r = _num(rate), a = _num(amount);
    switch (field) {
      case 'amount' when l != null && r != null:
        amount.text = _plain(l * r);
      case 'litres' when a != null && r != null && r > 0:
        litres.text = _plain(a / r);
      case 'rate' when a != null && l != null && l > 0:
        rate.text = _plain(a / l);
    }
  }

  @override
  Object body(List<String> photoKeys) {
    final l = _num(litres), r = _num(rate), a = _num(amount);
    if ([l, r, a].where((x) => x != null && x > 0).length < 2) {
      return 'Enter any two of amount, litres and rate.';
    }
    return <String, dynamic>{
      if (l != null) 'qty_l': l,
      if (r != null) 'rate': r,
      if (a != null) 'amount': a,
      if (_num(meter) != null) 'odo_km': _num(meter),
      'is_full_tank': full,
      'pump_name': pump.text.trim(),
      'filled_at': when.toUtc().toIso8601String(),
      if (photoKeys.isNotEmpty) 'receipt_photo_key': photoKeys[0],
      if (photoKeys.length > 1) 'pump_photo_key': photoKeys[1],
      if (photoKeys.length > 2) 'meter_photo_key': photoKeys[2],
    };
  }

  @override
  Widget fields() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          text(amount, 'Amount ₹',
              number: true, onChanged: (_) => _edited('amount')),
          gap(),
          Row(children: [
            Expanded(
                child: text(rate, 'Rate ₹/L',
                    number: true, onChanged: (_) => _edited('rate'))),
            const SizedBox(width: 10),
            Expanded(
                child: text(litres, 'Litres',
                    number: true, onChanged: (_) => _edited('litres'))),
          ]),
          gap(4),
          Row(children: [
            const Expanded(
                child: Text('Full tank',
                    style: TextStyle(
                        fontSize: Type.body, fontWeight: FontWeight.w500))),
            CupertinoSwitch(
                value: full,
                activeTrackColor: BikeColors.activeGreen,
                onChanged: (v) => setState(() => full = v)),
          ]),
          // A part fill comes on top of what the app thinks is there.
          if (!full && widget.store.fuelAnalytics['estimated_fuel_ml'] != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  onPressed: () async {
                    await openTank(context, widget.store);
                    if (mounted) setState(() {});
                  },
                  child: Text(
                      'Before this fill: ${Fmt.litres(widget.store.fuelAnalytics['estimated_fuel_ml'] as num?)} L. Not right?')),
            ),
          gap(4),
          dateField(),
          gap(),
          text(pump, 'Petrol pump (optional)', words: true),
          if (pumps.isNotEmpty) chips(pumps, pump),
          gap(),
          text(meter, 'Meter reading in km (optional)', number: true),
        ],
      );
}

// ---------- Maintenance ----------
class _ItemRow {
  final name = TextEditingController();
  final qty = TextEditingController(text: '1');
  final rate = TextEditingController();
  final focus = FocusNode();
  double get total => (_num(qty) ?? 1) * (_num(rate) ?? 0);
  bool get blank => name.text.trim().isEmpty && _num(rate) == null;
  void dispose() {
    name.dispose();
    qty.dispose();
    rate.dispose();
    focus.dispose();
  }
}

class _MaintenanceForm extends _MoneyForm {
  const _MaintenanceForm(
      {required super.store, super.read, super.photo, super.voice});
  @override
  State<_MaintenanceForm> createState() => _MaintenanceFormState();
}

class _MaintenanceFormState extends _MoneyFormState<_MaintenanceForm> {
  final garage = TextEditingController();
  final labour = TextEditingController();
  final discount = TextEditingController();
  final meter = TextEditingController();
  List<_ItemRow> rows = [_ItemRow()];
  List<Map> known = const [];
  List<String> garages = const [];

  @override
  String get path => '/api/maintenance';
  @override
  String get kind => 'maintenance';
  @override
  String get photoCategory => 'bill';

  @override
  void initState() {
    final v = widget.voice;
    if (v != null) {
      garage.text = '${v['vendor_name'] ?? ''}';
      rows.first.name.text = '${v['item_name'] ?? ''}';
      rows.first.rate.text = _plain((v['amount'] as num?)?.toDouble());
    }
    super.initState();
    store.api.get('/api/items', cacheKey: 'items').then((r) {
      if (mounted) {
        setState(() => known = ((r.data['items'] as List?) ?? []).cast<Map>());
      }
    });
    store.api.get('/api/vendors?type=garage', cacheKey: 'garages').then((r) {
      if (!mounted) return;
      setState(() => garages = [
            for (final x in ((r.data['vendors'] as List?) ?? []).take(5))
              '${(x as Map)['name']}'
          ]);
    });
  }

  @override
  void dispose() {
    for (final r in rows) {
      r.dispose();
    }
    for (final c in [garage, labour, discount, meter]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  void fill(BillRead r) {
    if (r.vendor != null) garage.text = r.vendor!;
    if (r.labour != null) labour.text = _plain(r.labour);
    if (r.discount != null) discount.text = _plain(r.discount);
    final kept = rows.where((x) => !x.blank).toList();
    final read = [
      for (final i in r.items)
        _ItemRow()
          ..name.text = i.name
          ..qty.text = _plain(i.qty)
          ..rate.text = _plain(i.rate)
    ];
    if (read.isEmpty && kept.isEmpty && r.amount != null) {
      read.add(_ItemRow()..rate.text = _plain(r.amount));
    }
    rows = [...kept, ...read];
    if (rows.isEmpty) rows = [_ItemRow()];
  }

  double get total =>
      rows.fold<double>(0, (t, r) => t + r.total) +
      (_num(labour) ?? 0) -
      (_num(discount) ?? 0);

  @override
  Object body(List<String> photoKeys) {
    final used = rows.where((r) => !r.blank).toList();
    if (used.any((r) => r.name.text.trim().isEmpty)) {
      return 'Enter a name for each item.';
    }
    if (used.isEmpty && (_num(labour) ?? 0) <= 0) {
      return 'Add at least one item or the labour charge.';
    }
    return <String, dynamic>{
      'vendor_name': garage.text.trim(),
      'business_date': Fmt.ymd(when),
      'labour': _num(labour) ?? 0,
      'discount': _num(discount) ?? 0,
      if (_num(meter) != null) 'odo_km': _num(meter),
      if (photoKeys.isNotEmpty) 'bill_photo_key': photoKeys.first,
      'items': [
        for (final r in used)
          {
            'item_name': r.name.text.trim(),
            'qty': _num(r.qty) ?? 1,
            'unit_rate': _num(r.rate) ?? 0,
          }
      ],
    };
  }

  Widget _row(int i) {
    final r = rows[i];
    final p = context.palette;
    return Padding(
      key: ObjectKey(r),
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(
                child: Text('Item ${i + 1}',
                    style: TextStyle(fontSize: Type.small, color: p.muted))),
            Text(r.total > 0 ? Fmt.rs((r.total * 100).round()) : '',
                style: const TextStyle(
                    fontSize: Type.label, fontWeight: FontWeight.w600)),
            if (rows.length > 1)
              IconButton(
                  tooltip: tr('Remove item ${i + 1}'),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() => rows.removeAt(i).dispose()),
                  icon: Icon(CupertinoIcons.minus_circle_fill,
                      size: 21, color: p.danger)),
          ]),
          gap(6),
          RawAutocomplete<Map>(
            textEditingController: r.name,
            focusNode: r.focus,
            displayStringForOption: (m) => '${m['name']}',
            optionsBuilder: (v) {
              final q = v.text.trim().toLowerCase();
              return known
                  .where((m) =>
                      '${m['name']}'.toLowerCase().contains(q) &&
                      '${m['name']}'.toLowerCase() != q)
                  .take(6);
            },
            onSelected: (m) => setState(() {
              final last = m['last_rate_paise'] as num?;
              if (last != null && _num(r.rate) == null) {
                r.rate.text = _plain(last / 100);
              }
            }),
            fieldViewBuilder: (_, c, focus, __) => TextField(
                controller: c,
                focusNode: focus,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                    labelText: tr('Part or work'),
                    suffixIcon: known.isEmpty
                        ? null
                        : Icon(CupertinoIcons.chevron_down,
                            size: 17, color: p.muted))),
            optionsViewBuilder: (_, onSelected, options) => Align(
              alignment: Alignment.topLeft,
              child: Material(
                color: p.isDark ? const Color(0xFF2B2E33) : Colors.white,
                elevation: 8,
                borderRadius: BorderRadius.circular(14),
                clipBehavior: Clip.antiAlias,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(context).width - 40),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final m in options)
                        ListTile(
                          title: Text('${m['name']}'),
                          trailing: m['last_rate_paise'] == null
                              ? null
                              : Text(Fmt.rsShort(m['last_rate_paise'] as num),
                                  style: TextStyle(
                                      fontSize: Type.small, color: p.muted)),
                          onTap: () => onSelected(m),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          gap(8),
          Row(children: [
            Expanded(
                child: text(r.qty, 'Quantity',
                    number: true, onChanged: (_) => setState(() {}))),
            const SizedBox(width: 10),
            Expanded(
                flex: 2,
                child: text(r.rate, 'Price each ₹',
                    number: true, onChanged: (_) => setState(() {}))),
          ]),
        ],
      ),
    );
  }

  @override
  Widget fields() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (int i = 0; i < rows.length; i++) _row(i),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
                onPressed: () => setState(() {
                      rows.add(_ItemRow());
                      rows.last.focus.requestFocus();
                    }),
                icon: const Icon(CupertinoIcons.add_circled_solid, size: 20),
                label: const Text('Add another item')),
          ),
          gap(8),
          Row(children: [
            Expanded(
                child: text(labour, 'Labour ₹',
                    number: true, onChanged: (_) => setState(() {}))),
            const SizedBox(width: 10),
            Expanded(
                child: text(discount, 'Discount ₹',
                    number: true, onChanged: (_) => setState(() {}))),
          ]),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Row(children: [
              const Expanded(
                  child: Text('Total',
                      style: TextStyle(
                          fontSize: Type.section,
                          fontWeight: FontWeight.w700))),
              Text(Fmt.rs((total * 100).round()),
                  style: const TextStyle(
                      fontSize: Type.large,
                      letterSpacing: -0.8,
                      fontWeight: FontWeight.w700,
                      fontFeatures: [FontFeature.tabularFigures()])),
            ]),
          ),
          dateField(),
          gap(),
          text(garage, 'Garage or shop (optional)', words: true),
          if (garages.isNotEmpty) chips(garages, garage),
          gap(),
          text(meter, 'Meter reading in km (optional)', number: true),
        ],
      );
}

// ---------- Other expense ----------
class _ExpenseForm extends _MoneyForm {
  final String? rideId;
  const _ExpenseForm(
      {required super.store,
      super.read,
      super.photo,
      super.voice,
      this.rideId});
  @override
  State<_ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends _MoneyFormState<_ExpenseForm> {
  final what = TextEditingController();
  final amount = TextEditingController();

  @override
  String get path => '/api/expenses';
  @override
  String get kind => 'expense';
  @override
  String get photoCategory => 'receipt';

  @override
  void initState() {
    amount.text = _plain((widget.voice?['amount'] as num?)?.toDouble());
    what.text = '${widget.voice?['item_name'] ?? ''}';
    super.initState();
  }

  @override
  void dispose() {
    what.dispose();
    amount.dispose();
    super.dispose();
  }

  @override
  void fill(BillRead r) {
    if (r.amount != null) amount.text = _plain(r.amount);
    if (what.text.isEmpty) {
      what.text = r.items.isEmpty ? (r.vendor ?? '') : r.items.first.name;
    }
  }

  @override
  Object body(List<String> photoKeys) {
    if ((_num(amount) ?? 0) <= 0) return 'Enter the amount.';
    if (what.text.trim().isEmpty) return 'Enter what it was for.';
    return <String, dynamic>{
      'category': what.text.trim(),
      'amount': _num(amount),
      'business_date': Fmt.ymd(when),
      if (widget.rideId?.isNotEmpty == true) 'ride_id': widget.rideId,
      if (photoKeys.isNotEmpty) 'receipt_photo_key': photoKeys.first,
    };
  }

  @override
  Widget fields() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          text(amount, 'Amount ₹', number: true),
          gap(),
          text(what, 'What was it for?'),
          chips(const [
            'Parking',
            'Toll',
            'Washing',
            'Puncture',
            'Accessories',
            'Fine'
          ], what),
          gap(),
          dateField(),
        ],
      );
}

// ---------- Income ----------
class _IncomeForm extends _MoneyForm {
  final String? rideId;
  const _IncomeForm({required super.store, super.voice, this.rideId});
  @override
  State<_IncomeForm> createState() => _IncomeFormState();
}

class _IncomeFormState extends _MoneyFormState<_IncomeForm> {
  static const _usual = ['Rapido', 'Uber', 'Ola', 'Delivery', 'Rent'];
  final source = TextEditingController();
  final amount = TextEditingController();
  List<String> sources = _usual;

  @override
  String get path => '/api/income';
  @override
  String get kind => 'income';
  @override
  String get photoCategory => 'income';
  @override
  bool get canScan => false;

  @override
  void initState() {
    amount.text = _plain((widget.voice?['amount'] as num?)?.toDouble());
    source.text = '${widget.voice?['vendor_name'] ?? ''}';
    super.initState();
    store.api.get('/api/income/sources', cacheKey: 'income_sources').then((r) {
      if (!mounted) return;
      final own = ((r.data['sources'] as List?) ?? []).map((x) => '$x');
      setState(() => sources = {...own, ..._usual}.take(8).toList());
    });
  }

  @override
  void dispose() {
    source.dispose();
    amount.dispose();
    super.dispose();
  }

  @override
  void fill(BillRead r) {}

  @override
  Object body(List<String> photoKeys) {
    if ((_num(amount) ?? 0) <= 0) return 'Enter the amount.';
    if (source.text.trim().isEmpty) return 'Enter where the money came from.';
    return <String, dynamic>{
      'source': source.text.trim(),
      'amount': _num(amount),
      'business_date': Fmt.ymd(when),
      'received_at': when.toUtc().toIso8601String(),
      if (widget.rideId?.isNotEmpty == true) 'ride_id': widget.rideId,
      if (photoKeys.isNotEmpty) 'photo_key': photoKeys.first,
    };
  }

  @override
  Widget fields() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          text(amount, 'Amount ₹', number: true),
          gap(),
          text(source, 'Where from?', words: true),
          chips(sources, source),
          gap(),
          dateField(),
        ],
      );
}
