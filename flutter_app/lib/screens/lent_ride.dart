import 'dart:async';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:uuid/uuid.dart';
import '../l10n/tongue.dart';
import '../layout.dart';
import '../services/gps_tracker.dart';
import '../services/lent_link.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/words.dart';
import '../widgets/ios_ui.dart' show Section, confirmDialog, showSnack;
import 'modals.dart';
import 'people.dart';
import 'ride_actions.dart' show locationReady, offerBackground;

enum _At { looking, ready, riding, over }

/// For whoever has been lent a vehicle: start the one trip, then put the
/// phone away. The same as the page in the browser, but it goes on with the
/// phone locked.
class LentRide extends StatefulWidget {
  final LentTrip trip;

  /// The link that was opened, or null to go on with the trip on this phone.
  final LentLink? link;
  const LentRide({super.key, required this.trip, this.link});

  @override
  State<LentRide> createState() => _LentRideState();
}

class _LentRideState extends State<LentRide> with WidgetsBindingObserver {
  final _gps = GpsTracker();
  final _name = TextEditingController();
  Timer? _clock;
  _At _at = _At.looking;
  Map<String, dynamic> _said = const {};
  Map<String, dynamic>? _phone;
  late String _token = widget.link?.token ?? '';
  late String _key = widget.link?.key ?? LentTrip.newKey();
  String? _why;
  bool _busy = false, _ended = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_begin());
    _clock = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clock?.cancel();
    _name.dispose();
    _gps.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _at == _At.riding) {
      unawaited(_tick());
    }
  }

  String get _owner =>
      '${_said['owner'] ?? _phone?['owner'] ?? tr('The owner')}';

  /// Someone who uses the vehicle again and again: the link stays theirs, and
  /// they end their trips themselves.
  Map? get _person => _said['person'] as Map?;

  Future<void> _begin() async {
    final phone = await LentTrip.state();
    if (!mounted) return;
    // The trip that this phone is on already.
    if (phone != null &&
        (_token.isEmpty || phone['token'] == _token) &&
        phone['over'] == null) {
      _token = '${phone['token']}';
      _key = '${phone['key']}';
      if (phone['running'] == true) {
        setState(() {
          _phone = phone;
          _at = _At.riding;
        });
        if (phone['person'] != null) {
          final (status, d) = await widget.trip.look(_token, _key);
          if (mounted && status == 200) setState(() => _said = d);
        }
        return;
      }
    } else if (phone?['over'] != null &&
        (_token.isEmpty || phone!['token'] == _token)) {
      return _finish(phone!['over'] == 'ended');
    }
    await _look();
  }

  Future<void> _look() async {
    setState(() {
      _busy = true;
      _why = null;
    });
    final (status, d) = await widget.trip.look(_token, _key);
    if (!mounted) return;
    setState(() => _busy = false);
    if (status == 410) return _finish(false);
    if (status != 200) {
      return setState(() {
        _at = _At.ready;
        _why = 'No internet connection. Try again.';
      });
    }
    _said = d;
    // Begun in the browser, or Android had to stop it: it goes on by itself.
    if (d['status'] == 'riding' && d['mine'] == true) return _go(d);
    setState(() {
      _at = _At.ready;
      if (d['status'] == 'riding' && d['quiet'] != true) {
        _why = 'This trip is already running on another phone.';
      } else if (d['busy'] == true) {
        _why = '$_owner has to end another trip on this vehicle first.';
      }
    });
  }

  Future<void> _start() async {
    if (_busy) return;
    if (_said.isEmpty) return _look();
    if (!await locationReady(context, _gps)) return;
    if (!mounted) return;
    setState(() {
      _busy = true;
      _why = null;
    });
    Position? p;
    try {
      p = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.high,
          timeLimit: const Duration(seconds: 25));
    } catch (_) {}
    if (!mounted) return;
    if (p == null) {
      return setState(() {
        _busy = false;
        _why = 'Your location was not found. Go into the open and try again.';
      });
    }
    final (status, d) =
        await widget.trip.begin(_token, _key, _name.text.trim(), [
      DateTime.now().millisecondsSinceEpoch,
      p.latitude,
      p.longitude,
      p.speed,
      p.accuracy,
    ]);
    if (!mounted) return;
    if (status == 410) return _finish(false);
    if (status != 200) {
      return setState(() {
        _busy = false;
        _why = status == 0
            ? 'No internet connection. Try again.'
            : d['busy'] == true
                ? '$_owner has to end another trip on this vehicle first.'
                : d['other'] == true
                    ? 'This trip is already running on another phone.'
                    : 'That did not work. Try again.';
      });
    }
    // Going on with a trip of another phone answers without its beginning.
    final whole =
        d['started_at'] == null ? (await widget.trip.look(_token, _key)).$2 : d;
    if (!mounted) return;
    await _go(whole);
  }

  /// From here Android keeps it going.
  Future<void> _go(Map<String, dynamic> d) async {
    _said = d.isEmpty ? _said : d;
    if (!await locationReady(context, _gps) || !mounted) {
      if (mounted) {
        setState(() {
          _busy = false;
          _at = _At.ready;
        });
      }
      return;
    }
    final ok = await widget.trip.keepGoing(_token, _key, _said);
    if (!mounted) return;
    final phone = await LentTrip.state();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _at = ok ? _At.riding : _At.ready;
      _why = ok ? null : 'That did not work. Try again.';
      _phone = phone;
    });
    if (ok) {
      unawaited(HapticFeedback.mediumImpact());
      await offerBackground(context);
    }
  }

  Future<void> _tick() async {
    if (_at != _At.riding) return;
    final s = await LentTrip.state();
    if (!mounted || _at != _At.riding) return;
    if (s == null) return;
    if (s['over'] != null) return _finish(s['over'] == 'ended');
    // Android stopped it and could not bring it back.
    if (s['running'] != true && !_busy) {
      _busy = true;
      unawaited(widget.trip.keepGoing(_token, _key, {
        ..._said,
        'owner': s['owner'],
        'vehicle': s['vehicle'],
        if (s['person'] != null) 'person': {'name': s['person']},
      }).whenComplete(() => _busy = false));
    }
    setState(() => _phone = s);
  }

  /// Ends the own trip, with what has not been sent yet.
  Future<void> _end() async {
    if (_busy ||
        !await confirmDialog(context,
            title: 'End this trip?',
            message: '${Fmt.km2((_phone?['distance_m'] as num?) ?? 0)} km',
            action: 'End trip')) {
      return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    for (var i = 0; i < 12; i++) {
      final s = await LentTrip.state();
      if (((s?['waiting'] as num?) ?? 0) < 1 || s?['online'] == false) break;
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    String? to;
    try {
      final p = await Geolocator.getLastKnownPosition();
      if (p != null) to = await GpsTracker.placeName(p.latitude, p.longitude);
    } catch (_) {}
    final (status, d) = await widget.trip.end(_token, _key, null, to);
    if (!mounted) return;
    if (status == 410) return _finish(true);
    if (status != 200) {
      setState(() => _busy = false);
      return showSnack(
          context,
          status == 0
              ? 'No internet connection. Try again.'
              : d['other'] == true
                  ? 'This trip is already running on another phone.'
                  : 'That did not work. Try again.',
          error: true);
    }
    unawaited(HapticFeedback.heavyImpact());
    await LentTrip.ended();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _said = d;
      _phone = null;
      _why = null;
      _at = _At.ready;
    });
  }

  Future<void> _petrol() async {
    final d = await showBikeSheet<Map<String, dynamic>>(
        context,
        'I paid for petrol',
        _Petrol(trip: widget.trip, token: _token, phoneKey: _key));
    if (d == null || !mounted) return;
    setState(() => _said = d);
    showSnack(context, 'Saved.');
  }

  Future<void> _finish(bool ended) async {
    unawaited(LentTrip.forget());
    if (ended) {
      // A link of one's own is good for the next trip too.
      final (status, d) = await widget.trip.look(_token, _key);
      if (!mounted) return;
      if (status == 200 && d['person'] != null) {
        return setState(() {
          _busy = false;
          _said = d;
          _phone = null;
          _at = _At.ready;
        });
      }
    }
    setState(() {
      _busy = false;
      _ended = ended;
      _at = _At.over;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Centred(
            most: 520,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: switch (_at) {
                _At.looking =>
                  const Center(child: CupertinoActivityIndicator(radius: 14)),
                _At.ready => _ready(context),
                _At.riding => _whole(_riding(context)),
                _At.over => _whole(_over(context)),
              },
            ),
          ),
        ),
      );

  /// As high as the screen, and scrolling when that is not enough.
  Widget _whole(Widget child) => LayoutBuilder(
      builder: (_, box) => SingleChildScrollView(
          child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: IntrinsicHeight(child: child))));

  Widget _top(BuildContext context) => Row(children: [
        const Expanded(
          child: Text('My Bike',
              style:
                  TextStyle(fontSize: Type.body, fontWeight: FontWeight.w700)),
        ),
        IconButton(
            tooltip: tr('Close'),
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(CupertinoIcons.xmark, size: 21)),
      ]);

  Widget _ready(BuildContext context) {
    final p = context.palette;
    final known = _said.isNotEmpty;
    Widget line(IconData icon, String text) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 22, color: p.accent),
            const SizedBox(width: 12),
            Expanded(
                child: Text(text,
                    style: const TextStyle(fontSize: Type.body, height: 1.4))),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _top(context),
      Expanded(
        child: SingleChildScrollView(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Image.asset('assets/bike/${p.isDark ? 'night' : 'bike'}.webp',
                height: Room.of(context).height * .26),
            const SizedBox(height: 12),
            if (known && _person != null)
              ..._mine(context)
            else if (known) ...[
              Text('$_owner lends you ${_said['vehicle'] ?? 'My Bike'}',
                  style: const TextStyle(
                      fontSize: Type.title,
                      height: 1.2,
                      letterSpacing: -.7,
                      fontWeight: FontWeight.w800)),
              if (_said['number'] != null)
                Text(own('${_said['number']}'),
                    style: TextStyle(fontSize: Type.body, color: p.muted)),
              const SizedBox(height: 18),
              line(CupertinoIcons.play_fill,
                  'The trip starts when you tap Start. Ride wherever you need to go.'),
              line(CupertinoIcons.location_fill,
                  'Until $_owner ends the trip, $_owner sees where the vehicle is, its route, distance and speed.'),
              line(CupertinoIcons.lock_fill,
                  'You can lock the phone and use other apps. The trip goes on.'),
              if (_said['rider_name'] == null && _said['status'] != 'riding')
                TextField(
                    controller: _name,
                    maxLength: 40,
                    textCapitalization: TextCapitalization.words,
                    decoration: InputDecoration(
                        labelText: tr('Your name'), counterText: '')),
            ],
          ]),
        ),
      ),
      if (_why != null)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Semantics(
            liveRegion: true,
            child: Text(_why!,
                style: TextStyle(
                    fontSize: Type.body,
                    fontWeight: FontWeight.w600,
                    color: p.danger)),
          ),
        ),
      const SizedBox(height: 12),
      FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size(64, Touch.bar)),
        onPressed: _busy ? null : _start,
        child: _busy
            ? const CupertinoActivityIndicator()
            : Text(!known
                ? 'Try again'
                : _said['status'] == 'riding'
                    ? 'Go on with the trip here'
                    : 'Start the trip'),
      ),
    ]);
  }

  /// The own link: what this person has used, paid and what is open.
  List<Widget> _mine(BuildContext context) {
    final p = context.palette, a = _person!;
    final open = (a['balance_paise'] as num?) ?? 0;
    final entries = ((a['entries'] as List?) ?? const []).cast<Map>();
    return [
      Text(own('${_said['vehicle'] ?? 'My Bike'}'),
          style: const TextStyle(
              fontSize: Type.title,
              height: 1.2,
              letterSpacing: -.7,
              fontWeight: FontWeight.w800)),
      Text('$_owner lets you use it, ${a['name']}. This link stays yours.',
          style: TextStyle(fontSize: Type.body, height: 1.4, color: p.muted)),
      const SizedBox(height: 16),
      PersonFigures(a),
      const SizedBox(height: 14),
      Text(
          open.abs() < 100
              ? 'Nothing is open'
              : open > 0
                  ? '$_owner owes you ${Fmt.rsWhole(open)}'
                  : 'You owe $_owner ${Fmt.rsWhole(-open)}',
          style: const TextStyle(
              fontSize: Type.heading, fontWeight: FontWeight.w700)),
      const SizedBox(height: 12),
      OutlinedButton.icon(
          onPressed: _petrol,
          icon: const Icon(Icons.local_gas_station_rounded, size: 20),
          label: const Text('I paid for petrol')),
      const SizedBox(height: 18),
      if (entries.isNotEmpty)
        Section(header: 'Everything so far', children: [
          for (final e in entries) PersonEntry(e, mine: true),
        ]),
      Text(
          'While you ride, $_owner sees where the vehicle is, its route, distance and speed.',
          style: TextStyle(fontSize: Type.small, height: 1.45, color: p.muted)),
    ];
  }

  Widget _riding(BuildContext context) {
    final p = context.palette;
    final s = _phone ?? const <String, dynamic>{};
    if (s['off'] == true) return _noLocation(context);
    final since = (s['started_at'] as num?)?.toInt() ?? 0;
    final sec = since == 0
        ? 0
        : (DateTime.now().millisecondsSinceEpoch - since) ~/ 1000;
    final quiet = ((s['last_fix_ms'] as num?) ?? 99999) > 20000;
    final online = s['online'] != false;
    Widget small(String value, String label) => Padding(
          padding: const EdgeInsetsDirectional.only(end: 34),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(value,
                style: const TextStyle(
                    fontSize: Type.title,
                    letterSpacing: -.6,
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()])),
            Text(label, style: TextStyle(fontSize: Type.label, color: p.muted)),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _top(context),
      const SizedBox(height: 6),
      Row(children: [
        Container(
            width: 11,
            height: 11,
            decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: online && !quiet ? p.success : p.warning)),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
              !online
                  ? 'No internet. It is sent when it is back.'
                  : quiet
                      ? 'Looking for GPS'
                      : '$_owner can see this trip',
              style: const TextStyle(
                  fontSize: Type.body, fontWeight: FontWeight.w600)),
        ),
      ]),
      Expanded(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(height: Room.of(context).height * .07),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(Fmt.km((s['distance_m'] as num?) ?? 0),
                  textScaler: TextScaler.noScaling,
                  style: const TextStyle(
                      fontSize: 120,
                      height: 1,
                      letterSpacing: -6,
                      fontWeight: FontWeight.w800,
                      fontFeatures: [FontFeature.tabularFigures()])),
            ),
            Text('km', style: TextStyle(fontSize: Type.large, color: p.muted)),
            const SizedBox(height: 18),
            Row(children: [
              Flexible(child: small(Fmt.duration(sec), 'since the start')),
              small(
                  quiet
                      ? '0'
                      : '${(((s['speed'] as num?) ?? 0) * 3.6).round()}',
                  'km/h'),
            ]),
          ]),
        ),
      ),
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
            color: p.surface, borderRadius: BorderRadius.circular(24)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('You can lock the phone',
              style: TextStyle(
                  fontSize: Type.heading, fontWeight: FontWeight.w700)),
          const SizedBox(height: 3),
          Text(
              _person == null
                  ? 'The trip goes on in the background. $_owner ends it when you bring the vehicle back.'
                  : 'The trip goes on in the background. End it here when you are back.',
              style:
                  TextStyle(fontSize: Type.body, height: 1.4, color: p.muted)),
        ]),
      ),
      if (_person != null) ...[
        const SizedBox(height: 14),
        FilledButton(
            style:
                FilledButton.styleFrom(minimumSize: const Size(64, Touch.bar)),
            onPressed: _busy ? null : _end,
            child: _busy
                ? const CupertinoActivityIndicator()
                : const Text('End trip')),
      ],
    ]);
  }

  Widget _noLocation(BuildContext context) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(CupertinoIcons.location_slash_fill,
                size: 62, color: BikeColors.danger),
            const SizedBox(height: 20),
            const Text('Turn on location',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: Type.title, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Text(
                'This trip needs the location of your phone all the time. $_owner sees that it is off.',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: Type.body, height: 1.4)),
            const SizedBox(height: 24),
            FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: BikeColors.danger,
                    minimumSize: const Size(64, Touch.bar)),
                onPressed: () async {
                  await Geolocator.isLocationServiceEnabled()
                      ? await Geolocator.openAppSettings()
                      : await Geolocator.openLocationSettings();
                },
                child: const Text('Open settings')),
          ]);

  Widget _over(BuildContext context) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(_ended ? 'The trip has ended' : 'This link no longer works',
                style: const TextStyle(
                    fontSize: Type.title, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Text(
                _ended
                    ? 'Thank you. Your location is no longer sent.'
                    : 'It was used already, taken back or too old. Ask the owner for a new one.',
                style: TextStyle(
                    fontSize: Type.body,
                    height: 1.4,
                    color: context.palette.muted)),
            const SizedBox(height: 24),
            FilledButton(
                style: FilledButton.styleFrom(
                    minimumSize: const Size(64, Touch.bar)),
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text('Done')),
          ]);
}

class _Petrol extends StatefulWidget {
  final LentTrip trip;
  final String token, phoneKey;
  const _Petrol(
      {required this.trip, required this.token, required this.phoneKey});

  @override
  State<_Petrol> createState() => _PetrolState();
}

class _PetrolState extends State<_Petrol> {
  final _amount = TextEditingController(), _litres = TextEditingController();
  final _id = const Uuid().v4();
  bool _busy = false;
  String? _why;

  @override
  void dispose() {
    _amount.dispose();
    _litres.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    if ((double.tryParse(_amount.text.trim()) ?? 0) <= 0) {
      return setState(() => _why = 'Enter an amount.');
    }
    setState(() {
      _busy = true;
      _why = null;
    });
    final (status, d) = await widget.trip.fuel(widget.token, widget.phoneKey,
        id: _id, amount: _amount.text.trim(), litres: _litres.text.trim());
    if (!mounted) return;
    if (status == 200) return Navigator.pop(context, d);
    setState(() {
      _busy = false;
      _why = status == 0
          ? 'No internet connection. Try again.'
          : '${d['error'] ?? 'That did not work. Try again.'}';
    });
  }

  @override
  Widget build(BuildContext context) {
    const number = TextInputType.numberWithOptions(decimal: true);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
          controller: _amount,
          autofocus: true,
          keyboardType: number,
          decoration: InputDecoration(labelText: tr('Amount (₹)'))),
      const SizedBox(height: 12),
      TextField(
          controller: _litres,
          keyboardType: number,
          decoration:
              InputDecoration(labelText: tr('Litres, if you know them'))),
      if (_why != null)
        Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(_why!,
                style: TextStyle(
                    fontSize: Type.body, color: context.palette.danger))),
      const SizedBox(height: 16),
      FilledButton(
          onPressed: _busy ? null : _save,
          child:
              _busy ? const CupertinoActivityIndicator() : const Text('Save')),
    ]);
  }
}
