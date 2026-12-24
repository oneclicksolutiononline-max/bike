import 'dart:async';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../l10n/tongue.dart';
import '../layout.dart';
import '../services/gps_tracker.dart';
import '../state/bike_store.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/ios_ui.dart';
import '../widgets/motion.dart';
import '../widgets/ride_map.dart';
import '../widgets/words.dart';
import 'modals.dart';
import 'people.dart';
import 'ride_actions.dart';

// A vehicle lent with a link. Whoever has it starts one trip in their browser;
// it is followed here and can be ended only here.

Future<void> _send(String url, String vehicle) => Share.share(
    '${tr('Open this link, tap Start and ride. $vehicle is followed until you bring it back.').replaceAll('\u2060', '')}\n'
    '${url.replaceFirst('#', '?l=${Tongue.code.value}#')}');

/// Makes the link and hands it on.
Future<void> lendVehicle(BuildContext context, BikeStore store) =>
    showBikeSheet<void>(context, 'Share vehicle', _Lend(store: store));

class _Lend extends StatefulWidget {
  final BikeStore store;
  const _Lend({required this.store});

  @override
  State<_Lend> createState() => _LendState();
}

class _LendState extends State<_Lend> {
  final _name = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    final bike = widget.store.bike;
    if (bike == null || _busy) return;
    setState(() => _busy = true);
    final r = await widget.store.api.send('POST', '/api/shares',
        body: {'bike_id': bike['id'], 'rider_name': _name.text.trim()});
    if (!mounted) return;
    setState(() => _busy = false);
    final url = (r.data['share'] as Map?)?['url']?.toString();
    if (!r.ok || url == null) {
      return showSnack(context, r.error, error: true);
    }
    unawaited(widget.store.refresh());
    Navigator.pop(context);
    await _send(url, own('${bike['name']}'));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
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
      line(CupertinoIcons.link,
          'They open the link and start the trip, in their browser or in My Bike. They do not have to sign in.'),
      line(CupertinoIcons.location_fill,
          'You see on the map where the vehicle is and how far it went. It does not start without location.'),
      line(CupertinoIcons.lock_fill,
          'Only you can end the trip. The link is over then.'),
      TextField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          maxLength: 40,
          onSubmitted: (_) => _go(),
          decoration: InputDecoration(
              labelText: tr('Who takes it (you can leave this empty)'),
              counterText: '')),
      const SizedBox(height: 16),
      FilledButton.icon(
          onPressed: _busy ? null : _go,
          icon: _busy
              ? const CupertinoActivityIndicator()
              : const Icon(CupertinoIcons.share, size: 20),
          label: const Text('Send the link')),
      const SizedBox(height: 10),
      Text(
          'With My Bike on their phone it goes on when the phone is locked. A browser stops then. The link works for one trip and must be started within a day.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: Type.small, height: 1.4, color: p.muted)),
      const SizedBox(height: 14),
      Section(children: [
        RowTile(
            icon: CupertinoIcons.person_2,
            title: 'Someone uses it often?',
            subtitle: 'Give them a link of their own that stays good',
            chevron: true,
            onTap: () =>
                pushPage(context, 'People', PeopleScreen(store: widget.store))),
      ]),
    ]);
  }
}

/// Beside the slider on Home: lends the vehicle.
class ShareVehicleButton extends StatelessWidget {
  final VoidCallback onTap;
  const ShareVehicleButton({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Pressable(
      label: 'Share vehicle',
      onTap: onTap,
      child: Container(
        width: 84,
        height: 58,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
            color: p.surface,
            border: Border.all(color: p.separator),
            borderRadius: BorderRadius.circular(29)),
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.2,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(Icons.key_rounded, size: 21, color: p.text),
            const SizedBox(height: 1),
            FittedBox(
                child: Text('Share',
                    style: TextStyle(
                        fontSize: Type.small,
                        letterSpacing: -.2,
                        fontWeight: FontWeight.w600,
                        color: p.text))),
          ]),
        ),
      ),
    );
  }
}

/// Under the slider on Home while a link to the vehicle is out.
class LendRow extends StatelessWidget {
  final BikeStore store;
  const LendRow({super.key, required this.store});

  Future<void> _takeBack(BuildContext context, Map s) async {
    if (!await confirmDialog(context,
        title: 'Take the link back?',
        message: 'It cannot be used any more.',
        action: 'Take back')) {
      return;
    }
    final r =
        await store.api.send('POST', '/api/shares/${s['id']}/cancel', body: {});
    if (context.mounted && !r.ok) showSnack(context, r.error, error: true);
    await store.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = store.share;
    if (s == null) return const SizedBox.shrink();
    final who = '${s['rider_name'] ?? ''}';
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 6, 6),
        decoration: BoxDecoration(
            color: p.surface, borderRadius: BorderRadius.circular(22)),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
              s['rider_name'] == null
                  ? 'The link has not been used yet'
                  : '$who has not started yet',
              style: const TextStyle(
                  fontSize: Type.body, fontWeight: FontWeight.w600)),
          Text('The link works until ${Fmt.moment('${s['expires_at']}')}',
              style: TextStyle(fontSize: Type.small, color: p.muted)),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            TextButton(
                onPressed: () => _takeBack(context, s),
                child: Text('Take back', style: TextStyle(color: p.muted))),
            TextButton(
                onPressed: () =>
                    _send('${s['url']}', own('${store.bike?['name']}')),
                child: const Text('Send again')),
          ]),
        ]),
      ),
    );
  }
}

/// The vehicle while someone else has it: live on the map, with one button.
class LentView extends StatefulWidget {
  final BikeStore store;
  final RideActions actions;
  const LentView({super.key, required this.store, required this.actions});

  /// How often the position is asked for while this can be seen.
  @visibleForTesting
  static Duration every = const Duration(seconds: 8);

  @override
  State<LentView> createState() => _LentViewState();
}

class _LentViewState extends State<LentView> with WidgetsBindingObserver {
  Timer? _timer;
  Map? _now;
  final List<List<GeoPoint>> _way = [];
  int _after = 0;
  int? _piece;
  bool _asking = false, _online = true, _ending = false;

  /// How far the clock of this phone is from the server's.
  Duration _off = Duration.zero;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_look());
    _timer = Timer.periodic(LentView.every, (_) => _look());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_look());
  }

  Future<void> _look() async {
    final life = WidgetsBinding.instance.lifecycleState;
    if (_asking ||
        // Another tab is open.
        !TickerMode.getValuesNotifier(context).value.enabled ||
        (life != null && life != AppLifecycleState.resumed)) {
      return;
    }
    _asking = true;
    final id = Uri.encodeComponent('${widget.store.bike?['id']}');
    final r = await widget.store.api.get(
        '/api/shares/live?bike_id=$id${_now == null ? '' : '&share=${_now!['id']}&after=$_after'}');
    _asking = false;
    if (!mounted) return;
    final s = r.data['share'] as Map?;
    if (!r.ok || s == null) {
      // Ended on another phone of the owner.
      if (r.ok) unawaited(widget.store.refresh());
      return setState(() => _online = r.ok);
    }
    final now = DateTime.tryParse('${r.data['now']}');
    setState(() {
      _online = true;
      if (now != null) _off = now.difference(DateTime.now());
      if (r.data['whole'] == true) {
        _way.clear();
        _piece = null;
      }
      for (final p in (r.data['points'] as List?) ?? const []) {
        final seg = ((p as List)[2] as num).toInt();
        if (seg != _piece) {
          _way.add([]);
          _piece = seg;
        }
        _way.last.add(
            (lat: (p[0] as num).toDouble(), lng: (p[1] as num).toDouble()));
      }
      _after = (r.data['after'] as num?)?.toInt() ?? 0;
      _now = s;
    });
  }

  Future<void> _end() async {
    if (_ending) return;
    final ride = widget.store.openRide, m = (_now?['distance_m'] as num?) ?? 0;
    if (ride == null) return;
    if (!await confirmDialog(context,
        title: 'End this trip?',
        // Someone with a link of their own can start another one later.
        message: _now?['own'] == true
            ? '${Fmt.km2(m)} km'
            : '${Fmt.km2(m)} km. The link stops working, and the location of the other phone is no longer sent.',
        action: 'End trip')) {
      return;
    }
    if (!mounted) return;
    setState(() => _ending = true);
    final first = _way.firstOrNull?.firstOrNull,
        last = _way.lastOrNull?.lastOrNull;
    final places = await Future.wait([
      for (final x in [first, last])
        x == null ? Future.value(null) : GpsTracker.placeName(x.lat, x.lng)
    ]);
    final r = await widget.store.api
        .send('POST', '/api/rides/${ride['id']}/close', body: {
      if (places[0] != null) 'start_place': places[0],
      if (places[1] != null) 'place': places[1],
    });
    if (!mounted) return;
    if (!r.ok) {
      setState(() => _ending = false);
      return showSnack(context, r.error, error: true);
    }
    unawaited(HapticFeedback.heavyImpact());
    final done = Map<String, dynamic>.from((r.data['ride'] as Map?) ?? ride);
    final to = Navigator.of(context);
    unawaited(widget.store.refresh());
    if (to.mounted) widget.actions.openTrip(context, done);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final pad = MediaQuery.paddingOf(context);
    final s = _now, store = widget.store;
    final here = s?['here'] as List?;
    final started = DateTime.tryParse(
        '${s?['started_at'] ?? store.openRide?['start_at'] ?? ''}');
    final seen = DateTime.tryParse('${s?['seen_at'] ?? ''}');
    final now = DateTime.now().add(_off);
    final m = (s?['distance_m'] as num?) ?? 0;
    final hole = (s?['hole_m'] as num?) ?? 0;
    final who = '${s?['rider_name'] ?? store.openRide?['rider_name'] ?? ''}';
    final silent = seen == null ? 0 : now.difference(seen).inSeconds;
    final signal = '${s?['signal'] ?? store.share?['signal'] ?? 'ok'}';
    final (String text, Color color) = !_online
        ? ('No internet on this phone', p.warning)
        : signal == 'off'
            ? ('$who has switched location off', p.danger)
            : signal == 'closed'
                ? ('$who has closed the page', p.danger)
                : s == null
                    ? ('Looking for the vehicle', p.muted)
                    : silent > 90
                        ? (
                            'No news from $who for ${Fmt.duration(silent)}',
                            p.warning
                          )
                        : ('$who has the vehicle', p.success);
    final speed = silent > 40 || here == null
        ? 0
        : (((here.length > 3 ? here[3] as num? : null) ?? 0) * 3.6).round();
    final left = store.rangeAfter(m);
    return Stack(fit: StackFit.expand, children: [
      if (here != null || _way.isNotEmpty)
        RideMap(
          segments: _way,
          here: here == null
              ? null
              : (
                  lat: (here[1] as num).toDouble(),
                  lng: (here[2] as num).toDouble()
                ),
          padding: EdgeInsets.only(top: pad.top + 60, bottom: pad.bottom + 210),
        )
      else
        ColoredBox(
            color: p.bg,
            child: const Center(child: CupertinoActivityIndicator())),
      Positioned(
        left: 12,
        right: 12,
        top: pad.top + 8,
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Container(
            padding: const EdgeInsets.fromLTRB(13, 10, 15, 10),
            decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(22),
                boxShadow: const [
                  BoxShadow(
                      color: Color(0x2E000000),
                      blurRadius: 9,
                      offset: Offset(0, 2))
                ]),
            child: Semantics(
              liveRegion: true,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Container(
                    width: 10,
                    height: 10,
                    decoration:
                        BoxDecoration(color: color, shape: BoxShape.circle)),
                const SizedBox(width: 9),
                Flexible(
                    child: Text(text,
                        style: const TextStyle(
                            fontSize: Type.label,
                            height: 1.25,
                            fontWeight: FontWeight.w600))),
              ]),
            ),
          ),
        ),
      ),
      Positioned(
        left: 0,
        right: 0,
        bottom: pad.bottom + 8,
        child: Reveal(
          child: Centred(
            most: 500,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Material(
                color: p.surface,
                elevation: p.isDark ? 0 : 6,
                shadowColor: Colors.black26,
                borderRadius: BorderRadius.circular(28),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final (v, l) in [
                                (Fmt.km2(m), 'km so far'),
                                (
                                  started == null
                                      ? '—'
                                      : Fmt.duration(
                                          now.difference(started).inSeconds),
                                  'total'
                                ),
                                ('$speed', 'km/h'),
                                if (left != null)
                                  ('${left.round()}', 'km of petrol left'),
                              ])
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsetsDirectional.only(
                                        end: 6),
                                    child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          FittedBox(
                                            fit: BoxFit.scaleDown,
                                            child: Text(v,
                                                style: const TextStyle(
                                                    fontSize: Type.heading,
                                                    letterSpacing: -.5,
                                                    fontWeight: FontWeight.w800,
                                                    fontFeatures: [
                                                      FontFeature
                                                          .tabularFigures()
                                                    ])),
                                          ),
                                          Text(l,
                                              style: TextStyle(
                                                  fontSize: Type.small,
                                                  height: 1.2,
                                                  color: p.muted)),
                                        ]),
                                  ),
                                ),
                            ]),
                        if (hole > 0) ...[
                          const SizedBox(height: 10),
                          Text(
                              '${Fmt.km(hole)} km of it was ridden without location, counted in a straight line.',
                              style: TextStyle(
                                  fontSize: Type.small,
                                  height: 1.35,
                                  color: p.muted)),
                        ],
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                              backgroundColor: BikeColors.danger,
                              minimumSize: const Size(64, Touch.button)),
                          onPressed: _ending ? null : _end,
                          icon: _ending
                              ? const CupertinoActivityIndicator()
                              : const Icon(CupertinoIcons.stop_fill, size: 19),
                          label: const Text('End trip'),
                        ),
                      ]),
                ),
              ),
            ),
          ),
        ),
      ),
    ]);
  }
}
