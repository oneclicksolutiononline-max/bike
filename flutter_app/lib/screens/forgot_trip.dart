import 'dart:async';
import 'dart:math';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';
import '../core/calc.dart';
import '../l10n/tongue.dart';
import '../state/bike_store.dart';
import '../theme.dart';
import '../utils.dart';
import '../layout.dart';
import '../l10n/strings.dart';
import '../widgets/ios_ui.dart';
import '../widgets/motion.dart';
import '../widgets/words.dart';
import 'modals.dart' show showBikeSheet;
import 'profile_fields.dart' show PickField;

/// A trip that nobody started in the app. Only its kilometres are asked for;
/// petrol and cost follow from the mileage and the price of that day.
Future<void> openForgotTrip(BuildContext context, BikeStore store) =>
    showBikeSheet<void>(
        context, 'Forgot to start the trip?', _ForgotTrip(store: store));

class _ForgotTrip extends StatefulWidget {
  final BikeStore store;
  const _ForgotTrip({required this.store});

  @override
  State<_ForgotTrip> createState() => _ForgotTripState();
}

class _ForgotTripState extends State<_ForgotTrip> {
  static const _remarks = [
    'Forgot to start',
    'Phone was off',
    'Work',
    'Shopping'
  ];
  final _id = const Uuid().v4();
  final _km = TextEditingController();
  final _note = TextEditingController();

  /// Null for a trip that has just ended.
  DateTime? _day;
  bool _busy = false;

  /// The ways this vehicle goes again and again, and the one that is chosen.
  List<Map<String, dynamic>> _routes = const [];
  Map<String, dynamic>? _route;
  bool _all = false;
  final _kmFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    unawaited(_loadRoutes());
  }

  Future<void> _loadRoutes() async {
    final id = store.bikeId;
    final r = id == null
        ? null
        : await store.api.get(
            '/api/rides/usual?bike_id=${Uri.encodeQueryComponent(id)}',
            cacheKey: 'usual_routes_$id');
    if (!mounted) return;
    setState(() => _routes = [
          for (final x in (r?.data['routes'] as List?) ?? const [])
            if (x is Map) Map<String, dynamic>.from(x)
        ]);
    // Without a route to choose there is only the distance to enter.
    if (_routes.isEmpty) _kmFocus.requestFocus();
  }

  double _kmOf(Map<String, dynamic> r) =>
      double.parse(((r['distance_m'] as num) / 1000).toStringAsFixed(1));

  void _choose(Map<String, dynamic> r) {
    unawaited(HapticFeedback.selectionClick());
    FocusScope.of(context).unfocus();
    setState(() {
      if (_route == r) {
        _route = null;
        _km.clear();
      } else {
        _route = r;
        _km.text =
            _kmOf(r).toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
      }
    });
  }

  /// A little more or less is still the same way; far off it is another one.
  void _typed() => setState(() {
        final r = _route, km = _far;
        if (r != null &&
            (km == null || (km - _kmOf(r)).abs() > _kmOf(r) * .3 + .5)) {
          _route = null;
        }
      });

  BikeStore get store => widget.store;
  double? get _far {
    final v = AppStrings.parseNum(_km.text)?.toDouble();
    return v == null || v < .05 || v > 3000 ? null : v;
  }

  @override
  void dispose() {
    _km.dispose();
    _kmFocus.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickDay() async {
    final now = DateTime.now();
    final d = await showDatePicker(
        context: context,
        initialDate: _day ?? now,
        firstDate: DateTime(now.year - 5),
        lastDate: now);
    if (d == null || !mounted) return;
    setState(() => _day = Fmt.ymd(d) == Fmt.ymd(now)
        ? null
        : DateTime(d.year, d.month, d.day, 12));
  }

  Future<void> _save() async {
    final km = _far;
    if (_busy) return;
    if (km == null) {
      return showSnack(context, 'Enter how many kilometres it was.',
          error: true);
    }
    setState(() => _busy = true);
    final r = await store.sync
        .submit(id: _id, type: 'trip_add', path: '/api/rides/add', body: {
      'bike_id': store.bikeId,
      'client_id': _id,
      'distance_km': km,
      'at': (_day ?? DateTime.now()).toUtc().toIso8601String(),
      'note': _note.text.trim(),
      'ride_purpose': store.lastPurpose,
      if (_route != null) 'same_way_as': _route!['ride_id'],
    });
    if (!mounted) return;
    if (!r.ok) {
      setState(() => _busy = false);
      return showSnack(context, r.error, error: true);
    }
    unawaited(HapticFeedback.mediumImpact());
    final cost = (r.data['ride'] as Map?)?['est_fuel_cost_paise'] as num?;
    showSnack(
        context,
        r.kept
            ? 'Trip saved on this phone. It will sync by itself.'
            : cost == null
                ? 'Trip saved'
                : 'Trip saved: ${Fmt.km(km * 1000)} km, ${Fmt.rsWhole(cost)} petrol');
    Navigator.pop(context);
    unawaited(store.refresh());
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final km = _far, kmpl = store.mileageKmpl, price = store.fuelPricePaise;
    final ml =
        km == null || kmpl == null || kmpl <= 0 ? null : km / kmpl * 1000;
    final pace = kmpl == null
        ? ''
        : kmpl.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
    final left = km == null ? null : store.rangeAfter(km * 1000);
    Widget figure(String value, String label, {bool strong = false}) =>
        Expanded(
          child: Column(children: [
            FittedBox(
              child: Text(value,
                  style: TextStyle(
                      fontSize: Type.large,
                      letterSpacing: -.8,
                      fontWeight: FontWeight.w700,
                      color: strong ? p.accent : p.text,
                      fontFeatures: const [FontFeature.tabularFigures()])),
            ),
            const SizedBox(height: 2),
            Text(label,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: Type.small, color: p.muted)),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_routes.isNotEmpty) ...[
        const Text('Went one of your usual ways? Tap it.',
            style:
                TextStyle(fontSize: Type.section, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        for (final r in _all ? _routes : _routes.take(3))
          Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _RouteRow(
                  route: r, on: r == _route, onTap: () => _choose(r))),
        if (!_all && _routes.length > 3)
          Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                  onPressed: () => setState(() => _all = true),
                  child: const Text('Show more'))),
        const SizedBox(height: 8),
      ],
      Text(
          _routes.isEmpty
              ? 'Enter how far it was. The rest is worked out for you.'
              : 'Or enter how far it was. The rest is worked out for you.',
          style: TextStyle(fontSize: Type.body, height: 1.4, color: p.muted)),
      const SizedBox(height: 14),
      TextField(
          key: const ValueKey('forgot_km'),
          controller: _km,
          focusNode: _kmFocus,
          onChanged: (_) => _typed(),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: const TextStyle(
              fontFamily: BikeTheme.fontFamily,
              fontFamilyFallback: BikeTheme.fontFamilyFallback,
              fontSize: 34,
              letterSpacing: -1.2,
              fontWeight: FontWeight.w700),
          decoration: InputDecoration(
              labelText: tr('Distance in km'),
              suffixText: 'km',
              suffixStyle: TextStyle(fontSize: Type.section, color: p.muted))),
      const SizedBox(height: 10),
      Semantics(
        liveRegion: true,
        child: Panel(
          margin: EdgeInsets.zero,
          padding: const EdgeInsets.fromLTRB(8, 15, 8, 13),
          child: Column(children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              figure(ml == null ? '—' : '${Fmt.litres(ml)} L', 'Petrol used'),
              figure(
                  ml == null || price == null
                      ? '—'
                      : Fmt.rsWhole((ml * price / 1000).round()),
                  'Petrol cost',
                  strong: true),
              if (_day == null)
                figure(left == null ? '—' : '${left.round()} km', 'Left after'),
            ]),
            const SizedBox(height: 11),
            Text(
                kmpl == null
                    ? 'Petrol is worked out once the mileage of your vehicle is known.'
                    : price == null
                        ? 'At $pace km a litre'
                        : 'At $pace km a litre and ${Fmt.rs(price)} per litre',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: Type.small, color: p.muted)),
          ]),
        ),
      ),
      const SizedBox(height: 10),
      TextField(
          key: const ValueKey('forgot_note'),
          controller: _note,
          maxLength: 200,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
              labelText: tr('Remark (optional)'), counterText: '')),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final r in _remarks)
          ActionChip(
              label: Text(r),
              onPressed: () => setState(() => _note.text = tr(r))),
      ]),
      const SizedBox(height: 10),
      PickField(
          label: 'When',
          value: _day == null
              ? tr('Today, just now')
              : Fmt.dayTitle(Fmt.ymd(_day!)),
          icon: CupertinoIcons.calendar,
          onTap: _pickDay),
      const SizedBox(height: 16),
      FilledButton(
          onPressed: _busy ? null : _save,
          child: Text(_busy ? 'Saving' : 'Save trip')),
    ]);
  }
}

/// One way that is often ridden: its line, from where to where, and how far.
class _RouteRow extends StatelessWidget {
  final Map<String, dynamic> route;
  final bool on;
  final VoidCallback onTap;
  const _RouteRow({required this.route, required this.on, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final n = (route['trips'] as num?)?.toInt() ?? 0;
    final line = '${route['track_polyline'] ?? ''}';
    String name(String end) => switch (route['${end}_kind']) {
          'home' => tr('Home'),
          'work' => tr('Work'),
          _ => '${route[end] ?? ''}'
        };
    final km = Fmt.km(route['distance_m'] as num?);
    return Semantics(
      selected: on,
      child: Pressable(
        label: '${name('from')}, ${name('to')}, $km km',
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 10, 14, 10),
          decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                  width: 2, color: on ? p.accent : Colors.transparent)),
          child: Row(children: [
            Container(
                width: 52,
                height: 52,
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                    color: p.fill, borderRadius: BorderRadius.circular(14)),
                child: CustomPaint(
                    painter: _LinePainter(
                        line.isEmpty ? const [] : BikeCalc.decodePolyline(line),
                        p.accent,
                        p.text))),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(own('${name('from')} → ${name('to')}'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: Type.body,
                            height: 1.25,
                            fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(
                        [
                          if (route['last'] == true) tr('Last trip'),
                          if (n > 1) tr('Ridden $n times'),
                        ].join(' · '),
                        style: TextStyle(fontSize: Type.small, color: p.muted)),
                  ]),
            ),
            const SizedBox(width: 10),
            Text(own('$km km'),
                style: TextStyle(
                    fontSize: Type.body,
                    fontWeight: FontWeight.w700,
                    color: on ? p.accent : p.text,
                    fontFeatures: const [FontFeature.tabularFigures()])),
          ]),
        ),
      ),
    );
  }
}

/// The shape of a way, without a map: nothing has to be fetched for it.
class _LinePainter extends CustomPainter {
  final List<({double lat, double lng})> points;
  final Color line, ends;
  const _LinePainter(this.points, this.line, this.ends);

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = line
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    var at = [
      Offset(size.width * .1, size.height * .9),
      Offset(size.width * .9, size.height * .1)
    ];
    if (points.length > 1) {
      final lat = points.map((x) => x.lat), lng = points.map((x) => x.lng);
      final west = lng.reduce(min), east = lng.reduce(max);
      final south = lat.reduce(min), north = lat.reduce(max);
      // A degree of longitude is shorter the further from the equator.
      final wide = (east - west) * cos((north + south) / 2 * pi / 180);
      final scale = size.shortestSide / max(max(wide, north - south), 1e-6);
      final k = wide == 0 ? 0.0 : wide / (east - west) * scale;
      final dx = (size.width - (east - west) * k) / 2;
      final dy = (size.height - (north - south) * scale) / 2;
      at = [
        for (final x in points)
          Offset(dx + (x.lng - west) * k, dy + (north - x.lat) * scale)
      ];
    }
    canvas.drawPath(Path()..addPolygon(at, false), pen);
    canvas.drawCircle(at.first, 3.5, Paint()..color = ends);
    canvas.drawCircle(at.last, 4.5, Paint()..color = line);
    canvas.drawCircle(at.last, 2, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.points.length != points.length ||
      old.line != line ||
      old.ends != ends;
}
