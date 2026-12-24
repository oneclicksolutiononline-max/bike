import 'dart:async';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:uuid/uuid.dart';
import '../l10n/tongue.dart';
import '../layout.dart';
import '../services/gps_tracker.dart';
import '../services/gps_warmup.dart';
import '../services/maps_service.dart';
import '../state/bike_store.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/ios_ui.dart';
import '../widgets/motion.dart';
import '../widgets/ride_map.dart';
import '../widgets/words.dart';
import 'modals.dart';

// Where the bike was left, and the way back to it.

/// Closer than this one sees the bike.
const _besideM = 60.0;

double? _farFrom(Parked spot, Position? at) => at == null
    ? null
    : Geolocator.distanceBetween(at.latitude, at.longitude, spot.lat, spot.lng);

String _far(double m) =>
    m < 1000 ? '${(m / 10).round() * 10} m' : '${Fmt.km(m)} km';

/// On Home once the phone has gone away from the bike.
class ParkedCard extends StatelessWidget {
  final BikeStore store;
  final Position? at;
  const ParkedCard({super.key, required this.store, required this.at});

  @override
  Widget build(BuildContext context) {
    final p = context.palette, spot = store.parked;
    final far = spot == null ? null : _farFrom(spot, at);
    if (spot == null || (far != null && far < _besideM)) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Pressable(
        onTap: () => pushPage(
            context, 'Your bike', ParkedScreen(store: store, from: at)),
        child: Panel(
          margin: EdgeInsets.zero,
          child: Row(children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                  color: p.fill, borderRadius: BorderRadius.circular(15)),
              child: Icon(Icons.local_parking_rounded, size: 24, color: p.text),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        far == null
                            ? 'Take me to my bike'
                            : 'Your bike is ${_far(far)} away',
                        style: const TextStyle(
                            fontSize: Type.heading,
                            letterSpacing: -.4,
                            fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    _Where(spot: spot, lines: 1),
                  ]),
            ),
            const SizedBox(width: 8),
            Icon(context.onward, size: 17, color: p.muted),
          ]),
        ),
      ),
    );
  }
}

/// The remark, the place and since when.
class _Where extends StatelessWidget {
  final Parked spot;
  final int lines;
  const _Where({required this.spot, this.lines = 3});

  @override
  Widget build(BuildContext context) => Text(
      [
        if (spot.note != null) own(spot.note!),
        if (spot.place != null) own(spot.place!),
        Fmt.moment(spot.at),
      ].join(', '),
      maxLines: lines,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
          fontSize: Type.small, height: 1.35, color: context.palette.muted));
}

/// The bike on the map, how far it is, and the way on foot.
class ParkedScreen extends StatefulWidget {
  final BikeStore store;

  /// Where the phone was last, until there is something newer.
  final Position? from;
  const ParkedScreen({super.key, required this.store, this.from});

  @override
  State<ParkedScreen> createState() => _ParkedScreenState();
}

class _ParkedScreenState extends State<ParkedScreen> {
  bool _busy = false;

  /// The map is drawn for the first position; the distance follows every one.
  Position? _first;
  BikeStore get store => widget.store;

  @override
  void initState() {
    super.initState();
    unawaited(GpsWarmup.start(ask: true));
  }

  Future<void> _save(
      double lat, double lng, String? place, String? note, String done) async {
    if (_busy) return;
    setState(() => _busy = true);
    final now = DateTime.now().toUtc().toIso8601String();
    final spot = Parked(lat: lat, lng: lng, at: now, place: place, note: note);
    final r = await store.sync.submit(
        id: const Uuid().v4(),
        type: 'parked',
        method: 'PUT',
        path: '/api/bikes/${store.bikeId}/parked',
        body: {
          'lat': lat,
          'lng': lng,
          'at': now,
          'place': place ?? '',
          'note': note ?? '',
        });
    if (r.ok) await store.keepParked(spot);
    if (!mounted) return;
    setState(() => _busy = false);
    showSnack(context, r.ok ? done : r.error, error: !r.ok);
    if (r.ok) unawaited(HapticFeedback.mediumImpact());
  }

  /// The bike was moved without the app.
  Future<void> _here() async {
    final at = GpsWarmup.fresh;
    if (at == null) {
      return showSnack(context, 'Finding GPS. Try again in a moment.',
          error: true);
    }
    final place = await GpsTracker.placeName(at.latitude, at.longitude);
    if (mounted) {
      await _save(at.latitude, at.longitude, place, null, 'Saved: it is here');
    }
  }

  Future<void> _remark(Parked spot) async {
    final text = TextEditingController(text: spot.note ?? '');
    final said = await showBikeSheet<String>(
        context,
        'Remark',
        StatefulBuilder(
            builder: (c, _) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                          controller: text,
                          autofocus: true,
                          maxLength: 120,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: InputDecoration(
                              labelText: tr('Floor, pillar or gate'),
                              counterText: '')),
                      const SizedBox(height: 14),
                      FilledButton(
                          onPressed: () => Navigator.pop(c, text.text.trim()),
                          child: const Text('Save')),
                    ])));
    if (said != null && mounted) {
      await _save(spot.lat, spot.lng, spot.place, said.isEmpty ? null : said,
          'Remark saved');
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([store, GpsWarmup.position]),
        builder: (context, _) {
          final p = context.palette, spot = store.parked;
          final now = GpsWarmup.position.value ?? widget.from;
          _first ??= now;
          final far = spot == null ? null : _farFrom(spot, now);
          final hereButton = OutlinedButton(
              onPressed: _busy ? null : _here,
              child: const Text('The bike stands here now'));
          return AppPage(title: 'Your bike', children: [
            if (spot == null) ...[
              const EmptyState(
                  icon: Icons.local_parking_rounded,
                  title: 'Not known where your bike is',
                  message:
                      'After a trip its place is kept here by itself. You can also say it now.'),
              hereButton,
            ] else ...[
              SizedBox(
                height: 300,
                child: RouteCard(
                    // Drawn again when the bike has another place.
                    key: ValueKey('${spot.lat} ${spot.lng} ${_first != null}'),
                    segments: [
                      [
                        if (_first case final f?)
                          (lat: f.latitude, lng: f.longitude),
                        (lat: spot.lat, lng: spot.lng),
                      ]
                    ]),
              ),
              const SizedBox(height: 10),
              Panel(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        liveRegion: true,
                        child: Text(
                            far == null
                                ? 'Finding GPS'
                                : far < _besideM
                                    ? 'You are beside it'
                                    : _far(far),
                            style: const TextStyle(
                                fontSize: Type.speed,
                                letterSpacing: -1.4,
                                fontWeight: FontWeight.w700)),
                      ),
                      if (far != null && far >= _besideM)
                        Text('in a straight line',
                            style: TextStyle(
                                fontSize: Type.small, color: p.muted)),
                      const SizedBox(height: 8),
                      _Where(spot: spot),
                    ]),
              ),
              FilledButton.icon(
                  onPressed: () => MapsService.walkTo(spot.lat, spot.lng),
                  icon: const Icon(Icons.directions_walk_rounded, size: 21),
                  label: const Text('Walk there with Google Maps')),
              const SizedBox(height: 10),
              Section(children: [
                RowTile(
                    icon: CupertinoIcons.pencil,
                    title: 'Remark',
                    subtitle: spot.note == null
                        ? 'Floor, pillar or gate'
                        : own(spot.note!),
                    chevron: true,
                    onTap: _busy ? null : () => _remark(spot)),
              ]),
              hereButton,
            ],
          ]);
        },
      );
}
