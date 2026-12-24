import 'dart:async';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:shared_preferences/shared_preferences.dart';
import '../l10n/tongue.dart';
import '../layout.dart';
import '../services/share_picture.dart';
import '../state/bike_store.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/cockpit.dart';
import '../widgets/ios_ui.dart';
import '../widgets/motion.dart';
import '../widgets/words.dart';
import 'trip_picture.dart';

/// What a month came to, out of its report and the one before it.
class MonthStory {
  final String month;
  final num km, petrol, trips, days;

  /// The day with the most kilometres.
  final ({DateTime day, num m})? best;

  /// Less petrol than the month before, in paise; negative is more. Null when
  /// that month had no trips to compare with.
  final num? saved;

  /// What paid work left; null without any.
  final num? left;
  final List<double> daily;
  const MonthStory(
      {required this.month,
      required this.km,
      required this.petrol,
      required this.trips,
      required this.days,
      required this.best,
      required this.saved,
      required this.left,
      required this.daily});

  /// Null when nothing was ridden.
  static MonthStory? of(String month, Map report, Map before) {
    num n(Map r, String k) => ((r['summary'] as Map?)?[k] as num?) ?? 0;
    final m = n(report, 'total_distance_m');
    if (m <= 0) return null;
    final first = DateTime.parse('$month-01');
    final daily =
        List<double>.filled(DateTime(first.year, first.month + 1, 0).day, 0);
    for (final d in ((report['daily'] as List?) ?? const []).cast<Map>()) {
      final day = DateTime.tryParse('${d['date']}');
      if (day != null && day.month == first.month) {
        daily[day.day - 1] += ((d['distance_m'] as num?) ?? 0) / 1000;
      }
    }
    var top = 0;
    for (var i = 1; i < daily.length; i++) {
      if (daily[i] > daily[top]) top = i;
    }
    final petrol = n(report, 'est_fuel_used_paise');
    final work = report['work'] as Map?;
    return MonthStory(
        month: month,
        km: m,
        petrol: petrol,
        trips: n(report, 'total_rides'),
        days: daily.where((x) => x > 0).length,
        best: daily[top] > 0
            ? (
                day: DateTime(first.year, first.month, top + 1),
                m: daily[top] * 1000
              )
            : null,
        saved: n(before, 'total_distance_m') > 0
            ? n(before, 'est_fuel_used_paise') - petrol
            : null,
        left: (work?['received_paise'] as num? ?? 0) > 0
            ? work!['real_paise'] as num?
            : null,
        daily: daily);
  }

  String get name => Fmt.monthTitle(month).split(' ').first;
  String get nameBefore =>
      Fmt.monthTitle(Fmt.shiftMonth(month, -1)).split(' ').first;

  /// About how far that is by road, in something everyone knows.
  String? get like => switch (km / 1000) {
        >= 1400 => 'About as far as from Mumbai to Delhi',
        >= 580 => 'About as far as from Mumbai to Goa',
        >= 150 => 'About as far as from Mumbai to Pune',
        _ => null,
      };

  static Future<MonthStory?> load(BikeStore store, String month) async {
    final id = store.bikeId;
    if (id == null) return null;
    Future<Map?> report(String m) async {
      final q = 'bike_id=${Uri.encodeComponent(id)}&period=monthly&month=$m';
      final r =
          await store.api.get('/api/reports?$q', cacheKey: 'story_${id}_$m');
      return r.ok || r.fromCache ? r.data : null;
    }

    final both =
        await Future.wait([report(month), report(Fmt.shiftMonth(month, -1))]);
    return both[0] == null ? null : of(month, both[0]!, both[1] ?? const {});
  }
}

/// On Home in the first days of a month, until it was looked at.
class StoryCard extends StatefulWidget {
  final BikeStore store;

  /// Another day than today, in tests.
  final DateTime? now;
  const StoryCard({super.key, required this.store, this.now});

  static const seenKey = 'mb_story_seen';

  @override
  State<StoryCard> createState() => _StoryCardState();
}

class _StoryCardState extends State<StoryCard> {
  MonthStory? _story;

  @override
  void initState() {
    super.initState();
    unawaited(_look());
  }

  Future<void> _look() async {
    final now = widget.now ?? DateTime.now();
    if (now.day > 7) return;
    final month = Fmt.shiftMonth(Fmt.ymd(now).substring(0, 7), -1);
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(StoryCard.seenKey) == month) return;
    final s = await MonthStory.load(widget.store, month);
    if (mounted && s != null) setState(() => _story = s);
  }

  Future<void> _seen() async {
    final month = _story!.month;
    setState(() => _story = null);
    (await SharedPreferences.getInstance()).setString(StoryCard.seenKey, month);
  }

  @override
  Widget build(BuildContext context) {
    final s = _story, p = context.palette;
    if (s == null) return const SizedBox.shrink();
    return Panel(
      padding: EdgeInsets.zero,
      child: Row(children: [
        Expanded(
          child: Pressable(
            label: 'Your ${s.name}',
            onTap: () {
              unawaited(openStory(context, s));
              unawaited(_seen());
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 0, 14),
              child: Row(children: [
                Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                        color: p.tint(BikeColors.primary),
                        shape: BoxShape.circle),
                    child: const Icon(CupertinoIcons.play_fill,
                        size: 19, color: BikeColors.primary)),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Your ${s.name}',
                            style: const TextStyle(
                                fontSize: Type.heading,
                                letterSpacing: -.4,
                                fontWeight: FontWeight.w700)),
                        const SizedBox(height: 2),
                        Text('${Fmt.km(s.km)} km. See how the month was.',
                            style: TextStyle(
                                fontSize: Type.small, color: p.muted)),
                      ]),
                ),
              ]),
            ),
          ),
        ),
        IconButton(
            tooltip: tr('Close'),
            constraints: const BoxConstraints.tightFor(width: 48, height: 48),
            onPressed: _seen,
            icon: Icon(CupertinoIcons.xmark, size: 17, color: p.muted)),
      ]),
    );
  }
}

Future<void> openStory(BuildContext context, MonthStory s) =>
    Navigator.of(context, rootNavigator: true).push<void>(CupertinoPageRoute(
        fullscreenDialog: true, builder: (_) => StoryScreen(story: s)));

/// The month page by page. A tap on the right goes on, on the left back.
class StoryScreen extends StatefulWidget {
  final MonthStory story;
  const StoryScreen({super.key, required this.story});

  @override
  State<StoryScreen> createState() => _StoryScreenState();
}

class _StoryScreenState extends State<StoryScreen> {
  final _picture = GlobalKey();
  int _at = 0;
  bool _busy = false;

  MonthStory get s => widget.story;

  late final List<Widget Function(BuildContext)> _pages = [
    (c) => _page(c,
        above: 'In ${s.name} you rode',
        figure: Fmt.km(s.km),
        unit: 'km',
        below: '${s.trips} trips on ${s.days} days',
        more: s.like),
    if (s.best case final b?)
      (c) => _page(c,
          above: 'Your biggest day',
          figure: Fmt.km(b.m),
          unit: 'km',
          below: Fmt.date(Fmt.ymd(b.day)),
          child: DayStrip(
              values: s.daily,
              semanticLabel:
                  'Distance for each day of ${Fmt.monthTitle(s.month)}')),
    if (s.petrol > 0)
      (c) => _page(c,
          above: 'Petrol for your trips',
          figure: Fmt.rsWhole(s.petrol),
          below: '${Fmt.rsWhole(s.petrol * 1000 / s.km)} for each km',
          more: s.saved == null || s.saved!.abs() < 1000
              ? null
              : s.saved! > 0
                  ? '${Fmt.rsWhole(s.saved)} less than in ${s.nameBefore}'
                  : '${Fmt.rsWhole(-s.saved!)} more than in ${s.nameBefore}'),
    if (s.left != null)
      (c) => _page(c,
          above: 'Your work left you',
          figure: Fmt.rsWhole(s.left),
          below: 'After petrol and wear of the bike'),
    _end,
  ];

  void _go(int by) {
    final to = _at + by;
    if (to < 0) return;
    if (to >= _pages.length) {
      Navigator.pop(context);
      return;
    }
    setState(() => _at = to);
  }

  Future<void> _share() async {
    setState(() => _busy = true);
    try {
      await sharePicture(_picture, 'my-bike-${s.month}');
    } catch (_) {
      if (mounted) {
        showSnack(context, 'The picture could not be made.', error: true);
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  Widget _page(BuildContext context,
      {required String above,
      required String figure,
      String unit = '',
      required String below,
      String? more,
      Widget? child}) {
    final p = context.palette;
    return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(above,
              style: const TextStyle(
                  fontSize: Type.title,
                  height: 1.2,
                  letterSpacing: -.8,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: MediaQuery.withNoTextScaling(
              child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    ShaderMask(
                      blendMode: BlendMode.srcIn,
                      shaderCallback: barGlow.createShader,
                      child: CountText(figure,
                          style: const TextStyle(
                              fontSize: 104,
                              height: 1.05,
                              letterSpacing: -5,
                              fontWeight: FontWeight.w800,
                              color: Colors.white)),
                    ),
                    if (unit.isNotEmpty)
                      Text(' $unit',
                          style: TextStyle(
                              fontSize: 30,
                              fontWeight: FontWeight.w600,
                              color: p.muted)),
                  ]),
            ),
          ),
          const SizedBox(height: 8),
          Text(below,
              style: TextStyle(
                  fontSize: Type.section, height: 1.35, color: p.muted)),
          if (more != null) ...[
            const SizedBox(height: 18),
            Pill(more, large: true),
          ],
          if (child != null) ...[const SizedBox(height: 26), child],
        ]);
  }

  Widget _end(BuildContext context) => Center(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child:
                  RepaintBoundary(key: _picture, child: StoryPicture(story: s)),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                  onPressed: _busy ? null : _share,
                  icon: const Icon(CupertinoIcons.share, size: 20),
                  label: const Text('Share the picture')),
            ),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final last = _at == _pages.length - 1;
    return Scaffold(
      backgroundColor: p.isDark ? null : Colors.white,
      body: SafeArea(
        child: Centred(
          most: 520,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
            child: Column(children: [
              Row(children: [
                for (var i = 0; i < _pages.length; i++) ...[
                  if (i > 0) const SizedBox(width: 5),
                  Expanded(
                    child: AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        height: 4,
                        decoration: BoxDecoration(
                            color: i <= _at ? BikeColors.primary : p.track,
                            borderRadius: BorderRadius.circular(2))),
                  ),
                ],
                const SizedBox(width: 10),
                IconButton(
                    tooltip: tr('Close'),
                    constraints:
                        const BoxConstraints.tightFor(width: 44, height: 44),
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(CupertinoIcons.xmark, size: 20, color: p.text)),
              ]),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) => GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: last
                        ? null
                        : (d) {
                            final left = d.localPosition.dx < box.maxWidth * .3;
                            final rtl =
                                Directionality.of(context) == TextDirection.rtl;
                            _go(left == rtl ? 1 : -1);
                          },
                    child: AnimatedSwitcher(
                      duration: stillness(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 320),
                      child: SizedBox.expand(
                          key: ValueKey(_at), child: _pages[_at](context)),
                    ),
                  ),
                ),
              ),
              Row(children: [
                Expanded(
                  child: OutlinedButton(
                      onPressed: _at == 0 ? null : () => _go(-1),
                      child: const Text('Back')),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                      onPressed: () => _go(1),
                      child: Text(last ? 'Done' : 'Next')),
                ),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

/// The month as a picture to send. No money on it.
class StoryPicture extends StatelessWidget {
  final MonthStory story;
  const StoryPicture({super.key, required this.story});

  @override
  Widget build(BuildContext context) {
    const p = BikePalette(false);
    final s = story;
    return Theme(
      data: BikeTheme.light(),
      child:
          PictureFrame(dark: false, note: Fmt.monthTitle(s.month), children: [
        SizedBox(
          height: 218,
          child: Stack(children: [
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: 118,
              child: FittedBox(
                child: ShaderMask(
                  blendMode: BlendMode.srcIn,
                  shaderCallback: barGlow.createShader,
                  child: Text(Fmt.km(s.km),
                      style: const TextStyle(
                          fontSize: 120,
                          height: 1,
                          letterSpacing: -6,
                          fontWeight: FontWeight.w800,
                          color: Colors.white)),
                ),
              ),
            ),
            Positioned(
                left: 28,
                right: 28,
                bottom: 0,
                child: Image.asset('assets/bike/bike.webp')),
          ]),
        ),
        const SizedBox(height: 14),
        Center(
          child: Text('km in ${s.name}',
              style: const TextStyle(
                  fontSize: 19,
                  letterSpacing: -.5,
                  fontWeight: FontWeight.w700)),
        ),
        const Spacer(),
        FigureStrip([
          (value: '${s.trips}', label: 'Trips', color: p.text, icon: null),
          (value: '${s.days}', label: 'Days ridden', color: p.text, icon: null),
          if (s.best case final b?)
            (
              value: '${Fmt.km(b.m)} km',
              label: 'Biggest day',
              color: p.text,
              icon: null
            ),
        ]),
        const SizedBox(height: 6),
      ]),
    );
  }
}
