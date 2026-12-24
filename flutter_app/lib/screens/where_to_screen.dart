import 'dart:async';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:geolocator/geolocator.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:uuid/uuid.dart';
import '../l10n/app_localizations.dart';
import '../services/consents.dart';
import '../services/maps_service.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/ios_ui.dart';
import '../widgets/motion.dart';
import 'ride_actions.dart';
import 'route_screen.dart';
import '../widgets/words.dart';
import '../l10n/tongue.dart';
import '../layout.dart';

/// "8:40 AM" from minutes after midnight.
String clockText(int minute) =>
    Fmt.clock(DateTime(2000, 1, 1, minute ~/ 60, minute % 60));

String minutesText(int sec) {
  final m = (sec / 60).round().clamp(1, 1 << 30);
  return m < 60 ? '$m min' : '${m ~/ 60} h ${m % 60} min';
}

IconData placeIcon(String kind) => switch (kind) {
      'home' => CupertinoIcons.house_fill,
      'work' => CupertinoIcons.briefcase_fill,
      'saved' => CupertinoIcons.bookmark_fill,
      'learned' => CupertinoIcons.clock_fill,
      _ => CupertinoIcons.location_solid,
    };

IconData sortIcon(String sort) => switch (sort) {
      'station' => CupertinoIcons.train_style_one,
      'fuel' => Icons.local_gas_station_rounded,
      'garage' => CupertinoIcons.wrench_fill,
      'health' => CupertinoIcons.plus_square_fill,
      'food' => Icons.restaurant_rounded,
      'shop' => CupertinoIcons.cart_fill,
      'school' => CupertinoIcons.book_fill,
      'money' => Icons.currency_rupee_rounded,
      'area' => CupertinoIcons.map_fill,
      'road' => CupertinoIcons.arrow_branch,
      _ => CupertinoIcons.location_solid,
    };

/// Picks a destination: usual ones first, then anything on the map.
class WhereToScreen extends StatefulWidget {
  final RideActions actions;

  /// Opened to look for something: the keyboard comes at once, or it listens.
  final bool typing, listening;

  /// Shows the closest places of this kind at once, such as `gas_station`.
  final String? near;

  /// `home` or `work`: the pick is saved as that instead of opening a route.
  final String? saveAs;
  const WhereToScreen(
      {super.key,
      required this.actions,
      this.near,
      this.saveAs,
      this.typing = false,
      this.listening = false});

  @override
  State<WhereToScreen> createState() => _WhereToScreenState();
}

class _WhereToScreenState extends State<WhereToScreen> {
  final _q = TextEditingController();
  Timer? _debounce;
  Position? _at;
  bool _busy = false;
  String? _error;
  List<Place>? _found;
  List<Suggestion>? _suggested;
  String _session = const Uuid().v4();
  final _speech = SpeechToText();
  bool _hears = false;
  List<Place> _usual = const [];
  List<Place> _saved = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_start());
    if (widget.listening) unawaited(_listen());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    if (_hears) unawaited(_speech.stop());
    _q.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    if (widget.near != null) setState(() => _busy = true);
    final api = widget.actions.store.api;
    _at = await MapsService.whereAmI(ask: true);
    if (!mounted) return;
    if (widget.near != null) return _nearby(widget.near!);
    final got = await Future.wait(
        [MapsService.usual(api, _at), MapsService.saved(api)]);
    if (!mounted) return;
    setState(() {
      _usual = got[0];
      _saved = got[1];
    });
  }

  Future<void> _nearby(String type) async {
    final at = _at;
    if (at == null) {
      setState(() {
        _busy = false;
        _error = 'Turn on location to find places near you.';
      });
      return;
    }
    setState(() => _busy = true);
    _show(await MapsService.nearby(widget.actions.store.api, type, at));
  }

  void _show(PlaceResult r) {
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = r.error ?? (r.places.isEmpty ? 'Nothing found.' : null);
      _found = r.places;
      _suggested = null;
    });
  }

  /// Says the place instead of typing it.
  Future<void> _listen() async {
    if (_hears) {
      await _speech.stop();
      if (mounted) setState(() => _hears = false);
      return;
    }
    if (!await Consents.need('voice')) return;
    if (!await _speech.initialize(onStatus: (s) {
      if (mounted && s != 'listening') setState(() => _hears = false);
    })) {
      if (mounted) {
        showSnack(context, AppLocalizations.of(context).micDenied, error: true);
      }
      return;
    }
    if (!mounted) return;
    setState(() => _hears = true);
    await _speech.listen(
        listenOptions: SpeechListenOptions(localeId: Tongue.speech),
        onResult: (r) {
          if (!mounted) return;
          _q.text = r.recognizedWords;
          _typed(r.recognizedWords);
        });
  }

  void _typed(String text) {
    _debounce?.cancel();
    final q = text.trim();
    setState(() {
      _error = null;
      _found = null;
      if (q.length < 3) _suggested = null;
      _busy = q.length > 2;
    });
    // Google counts each question, so it waits for a short pause in typing.
    if (q.length < 3) return;
    _debounce = Timer(const Duration(milliseconds: 400), () => _suggest(q));
  }

  Future<void> _suggest(String q) async {
    final api = widget.actions.store.api;
    final r = await MapsService.suggest(api, q, _at, _session);
    if (!mounted || _q.text.trim() != q) return;
    if (r.error == null && r.found.isEmpty) return _whole(q);
    setState(() {
      _busy = false;
      _error = r.error;
      _suggested = r.found;
    });
  }

  /// The whole of what was typed, such as "petrol pump near Baner".
  Future<void> _whole(String text) async {
    _debounce?.cancel();
    final q = text.trim();
    if (q.length < 2) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final r = await MapsService.search(widget.actions.store.api, q, _at);
    if (_q.text.trim() == q) _show(r);
  }

  Future<void> _choose(Suggestion s) async {
    if (_picking) return;
    setState(() => _picking = true);
    final r = await MapsService.pick(widget.actions.store.api, s, _session);
    // The next typing is a new session.
    _session = const Uuid().v4();
    if (!mounted) return;
    setState(() => _picking = false);
    final place = r.place;
    place == null
        ? showSnack(context, r.error ?? 'Nothing found.', error: true)
        : await _pick(place);
  }

  bool _picking = false;

  Future<void> _pick(Place p) async {
    final kind = widget.saveAs;
    if (kind == null) {
      unawaited(pushPage(context, 'Where to?',
          RouteScreen(actions: widget.actions, to: p, from: _at)));
      return;
    }
    final r = await widget.actions.store.api.send('POST', '/api/places', body: {
      'label': kind == 'home' ? 'Home' : 'Work',
      'kind': kind,
      'lat': p.lat,
      'lng': p.lng,
    });
    if (!mounted) return;
    r.ok
        ? Navigator.pop(context, true)
        : showSnack(context, r.error, error: true);
  }

  Future<void> _set(String kind) async {
    final saved = await pushPage<bool>(context, 'Where to?',
        WhereToScreen(actions: widget.actions, saveAs: kind));
    if (saved == true) await _start();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final kind = widget.saveAs;
    final near = widget.near != null;
    final typed = _q.text.trim().toLowerCase();
    final own = [
      for (final x in [..._saved, ..._usual])
        if (typed.isNotEmpty && x.label.toLowerCase().contains(typed)) x
    ];
    return AppPage(
      title: near
          ? 'Petrol pumps'
          : switch (kind) {
              'home' => 'Where is home?',
              'work' => 'Where do you work?',
              _ => 'Where to?',
            },
      children: [
        if (!near) ...[
          Row(children: [
            Expanded(
              child: CupertinoSearchTextField(
                controller: _q,
                autofocus: kind != null || widget.typing,
                onChanged: _typed,
                onSubmitted: _whole,
                placeholder: tr('Search a place or address'),
                backgroundColor: p.surface,
                padding:
                    const EdgeInsets.symmetric(vertical: 15, horizontal: 8),
                prefixInsets: const EdgeInsetsDirectional.only(start: 14),
                borderRadius: BorderRadius.circular(18),
                style: TextStyle(
                    fontFamily: BikeTheme.fontFamily,
                    fontFamilyFallback: BikeTheme.fontFamilyFallback,
                    fontSize: Type.heading,
                    color: p.text),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
                tooltip: tr(_hears ? 'Stop listening' : 'Say the place'),
                style: IconButton.styleFrom(
                    fixedSize: const Size(52, 52),
                    backgroundColor: _hears ? BikeColors.danger : p.surface),
                onPressed: _listen,
                icon: Icon(
                    _hears ? CupertinoIcons.stop_fill : CupertinoIcons.mic_fill,
                    size: 22,
                    color: _hears ? Colors.white : p.text)),
          ]),
          const SizedBox(height: 12),
        ],
        if (typed.isEmpty && !near) ..._quick(context, kind),
        if (own.isNotEmpty)
          Section(children: [for (final x in own.take(3)) _row(x)]),
        if (_busy && (_found?.isEmpty ?? true) && (_suggested?.isEmpty ?? true))
          const LoadingBlock()
        else if (_error != null)
          Column(children: [
            EmptyState(icon: CupertinoIcons.search, title: _error!),
            if (!near && _q.text.trim().length > 1)
              TextButton(
                  onPressed: () => MapsService.searchInGoogleMaps(
                      _q.text.trim(), _at?.latitude, _at?.longitude),
                  child: const Text('Look in Google Maps')),
          ])
        else if (_suggested?.isNotEmpty ?? false)
          Section(
              footer: 'Results from Google Maps',
              children: [for (final x in _suggested!) _suggestion(x)])
        else if (_found != null)
          Section(
              footer: 'Results from Google Maps',
              children: [for (final x in _found!) _row(x)]),
      ],
    );
  }

  List<Widget> _quick(BuildContext context, String? kind) {
    if (kind != null) {
      return [
        Section(children: [
          RowTile(
              icon: CupertinoIcons.location_fill,
              title: 'Use where I am now',
              chevron: true,
              onTap: () => _at == null
                  ? showSnack(context, 'Your location is not known yet.',
                      error: true)
                  : _pick(Place(
                      label: kind, lat: _at!.latitude, lng: _at!.longitude))),
        ]),
      ];
    }
    final best = _usual.where((x) => x.usualNow).firstOrNull;
    final rest = _usual.where((x) => x != best).toList();
    return [
      if (best != null) ...[
        UsualCard(place: best, onTap: () => _pick(best)),
        const SizedBox(height: 10),
      ],
      Row(children: [
        for (final k in ['home', 'work']) ...[
          Expanded(child: _shortcut(k)),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: _button(Icons.local_gas_station_rounded, 'Petrol', null,
              () => widget.actions.whereTo(context, near: 'gas_station')),
        ),
      ]),
      const SizedBox(height: 14),
      if (rest.isNotEmpty)
        Section(
            header: 'Places you go',
            footer: 'Learned from your own trips. Only you can see this.',
            children: [for (final x in rest.take(8)) _row(x)]),
      if (_usual.isEmpty)
        Panel(
          child: Text(
              'After a few trips, the places you usually go at this time appear here by themselves.',
              style: TextStyle(
                  fontSize: Type.label,
                  height: 1.4,
                  color: context.palette.muted)),
        ),
    ];
  }

  Widget _shortcut(String kind) {
    final x = _saved.where((s) => s.kind == kind).firstOrNull;
    return _button(placeIcon(kind), kind == 'home' ? 'Home' : 'Work',
        x == null ? 'Set' : null, () => x == null ? _set(kind) : _pick(x),
        onHold: () => _set(kind));
  }

  Widget _button(IconData icon, String label, String? note, VoidCallback onTap,
      {VoidCallback? onHold}) {
    final p = context.palette;
    return GestureDetector(
      onLongPress: onHold,
      child: Pressable(
        onTap: onTap,
        child: Panel(
          margin: EdgeInsets.zero,
          padding: const EdgeInsets.symmetric(vertical: 13),
          child: Column(children: [
            Icon(icon, size: 24, color: note == null ? p.text : p.muted),
            const SizedBox(height: 6),
            Text(note == null ? label : '$note ${label.toLowerCase()}',
                style: TextStyle(
                    fontSize: Type.small,
                    fontWeight: FontWeight.w600,
                    color: note == null ? p.text : p.muted)),
          ]),
        ),
      ),
    );
  }

  Widget _suggestion(Suggestion x) => RowTile(
        icon: sortIcon(x.sort),
        title: x.label,
        subtitle: x.address.isEmpty ? null : x.address,
        value: x.distanceM == null ? null : '${Fmt.km(x.distanceM)} km',
        chevron: true,
        onTap: () => _choose(x),
      );

  Widget _row(Place x) => RowTile(
        icon: widget.near == 'gas_station'
            ? Icons.local_gas_station_rounded
            : placeIcon(x.kind),
        title: x.label,
        subtitle: x.kind == 'learned' || x.trips > 0
            ? [
                '${x.trips} ${x.trips == 1 ? 'trip' : 'trips'}',
                if (x.usualSec != null) 'usually ${minutesText(x.usualSec!)}',
              ].join(', ')
            : x.address,
        value: x.distanceM == null ? null : '${Fmt.km(x.distanceM)} km',
        chevron: true,
        onTap: () => _pick(x),
      );
}

/// The best guess for this weekday and hour.
class UsualCard extends StatelessWidget {
  final Place place;
  final VoidCallback onTap;
  const UsualCard({super.key, required this.place, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final x = place;
    return Pressable(
      onTap: onTap,
      child: Panel(
        margin: EdgeInsets.zero,
        color: p.isDark ? const Color(0xFF1C2530) : const Color(0xFF14202B),
        child: Row(children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
                color: BikeColors.primary,
                borderRadius: BorderRadius.circular(15)),
            child: Icon(placeIcon(x.kind), size: 22, color: Colors.white),
          ),
          const SizedBox(width: 13),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${x.label}?',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: Type.section,
                      letterSpacing: -.4,
                      fontWeight: FontWeight.w700,
                      color: Colors.white)),
              const SizedBox(height: 2),
              Text(
                  [
                    if (x.usualMinute != null)
                      'You usually leave at ${clockText(x.usualMinute!)}'
                  ].join(),
                  style: const TextStyle(
                      fontSize: Type.small, color: Color(0xFFC3CCD6))),
            ]),
          ),
          if (x.usualSec != null) ...[
            const SizedBox(width: 8),
            Text(minutesText(x.usualSec!),
                style: const TextStyle(
                    fontSize: Type.heading,
                    fontWeight: FontWeight.w700,
                    color: Colors.white)),
          ],
        ]),
      ),
    );
  }
}
