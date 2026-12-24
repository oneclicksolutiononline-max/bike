import 'dart:math' as math;
import 'package:flutter/material.dart' hide Text;
import '../api_client.dart';
import '../guide/guide.dart';
import '../theme.dart';
import '../utils.dart';
import 'motion.dart';
import 'media_image.dart';
import 'words.dart';
import '../l10n/tongue.dart';
import '../layout.dart';

/// The bike and how far its petrol lasts: a bright showroom in light mode, a
/// dark studio with the headlight on in dark mode, or the owner's own photo.
class BikeHero extends StatelessWidget {
  final BikeApi api;
  final String? photoKey;

  /// Kilometres left, or null when the petrol is not known.
  final double? rangeKm;
  final num? fuelMl;
  final double? fuelFraction;
  final num? odoM;
  final num? todayM;

  /// One line under the petrol.
  final String? note;

  /// Stands at the end of that line.
  final Widget? beside;
  final Widget action;
  final VoidCallback? onTapBike;

  const BikeHero({
    super.key,
    required this.api,
    this.photoKey,
    this.rangeKm,
    this.fuelMl,
    this.fuelFraction,
    this.odoM,
    this.todayM,
    this.note,
    this.beside,
    required this.action,
    this.onTapBike,
  });

  /// Room for the heading, which stands above the page and does not move.
  static const heading = 52.0;

  String get _figure =>
      rangeKm != null ? '${rangeKm!.round()}' : Fmt.km(todayM ?? 0);
  String get _caption => rangeKm != null ? 'km left in the tank' : 'km today';

  @override
  Widget build(BuildContext context) {
    final dark = context.palette.isDark;
    return LayoutBuilder(builder: (context, box) {
      // Drawn for a 390 point wide phone. The picture takes about a third of
      // the screen, so what comes under it can be seen too.
      final k = math
          .min(box.maxWidth / 390, (Room.of(context).height * .31 / 300))
          .clamp(0.55, 1.25);
      return AnimatedSwitcher(
        duration: const Duration(milliseconds: 450),
        child: KeyedSubtree(
          key: ValueKey('$photoKey $dark'),
          child: photoKey != null
              ? _own(context, k)
              : dark
                  ? _night(context, k)
                  : _showroom(context, k),
        ),
      );
    });
  }

  Widget _tap(Widget child) => Semantics(
      button: onTapBike != null,
      label: tr('Your bike'),
      excludeSemantics: true,
      child: GestureDetector(
          behavior: HitTestBehavior.opaque, onTap: onTapBike, child: child));

  Widget _number(double size, Color color) => CountText(_figure,
      style: TextStyle(
          fontSize: size,
          height: 0.95,
          letterSpacing: size * -0.055,
          fontWeight: FontWeight.w800,
          color: color,
          fontFeatures: const [FontFeature.tabularFigures()]));

  /// Petrol as the road under the bike.
  Widget _road(BuildContext context, {bool withRange = false}) {
    final p = context.palette;
    final bold = TextStyle(
        color: p.text, fontWeight: FontWeight.w700, letterSpacing: -.2);
    final litres = fuelMl == null ? null : '${Fmt.litres(fuelMl)} L';
    return GuideTarget(
        id: 'home_range',
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (fuelFraction != null)
            _FuelLine(fraction: fuelFraction!, track: p.track)
          else
            Container(
                height: 3,
                decoration: BoxDecoration(
                    color: p.track, borderRadius: BorderRadius.circular(2))),
          const SizedBox(height: 6),
          DefaultTextStyle.merge(
            style: TextStyle(fontSize: Type.label, color: p.muted),
            child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // Its edges are those of the line above.
                  Flexible(
                    child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Text.rich(TextSpan(children: [
                          if (withRange && rangeKm != null) ...[
                            TextSpan(
                                text: '${rangeKm!.round()} km', style: bold),
                            TextSpan(
                                text: litres == null
                                    ? ' left'
                                    : ' left, $litres'),
                          ] else if (withRange)
                            TextSpan(text: _caption)
                          else if (litres != null) ...[
                            TextSpan(text: litres, style: bold),
                            const TextSpan(text: ' in the tank'),
                          ],
                        ]))),
                  ),
                  if (odoM != null) ...[
                    const SizedBox(width: 10),
                    Flexible(
                        child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: AlignmentDirectional.centerEnd,
                            child: Text.rich(TextSpan(children: [
                              TextSpan(
                                  text: Fmt.rsWhole(odoM! / 10)
                                      .replaceFirst('₹', ''),
                                  style: bold),
                              const TextSpan(text: ' km run'),
                            ])))),
                  ],
                ]),
          ),
          if (note != null || beside != null)
            // Beside each other, or below each other with large letters.
            SizedBox(
              width: double.infinity,
              child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(note ?? '',
                        style: TextStyle(fontSize: Type.small, color: p.muted)),
                    if (beside != null) beside!,
                  ]),
            ),
        ]));
  }

  // ---------- Light ----------
  Widget _showroom(BuildContext context, double k) {
    final top = MediaQuery.paddingOf(context).top;
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.white, Color(0xFFF1F2F4)]),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(30)),
      ),
      padding: EdgeInsets.fromLTRB(12, top, 12, 12),
      child: Column(children: [
        const SizedBox(height: heading),
        SizedBox(
          width: 372 * k,
          height: 300 * k,
          child: Stack(clipBehavior: Clip.none, children: [
            Positioned(
              top: 0,
              left: 4 * k,
              right: 4 * k,
              height: 178 * k,
              child: MediaQuery.withNoTextScaling(
                  child: FittedBox(
                      child: ShaderMask(
                          blendMode: BlendMode.srcIn,
                          shaderCallback: (r) => const LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Color(0xFFF23C00),
                                    BikeColors.primary,
                                    Color(0xFFFFC7AB)
                                  ],
                                  stops: [
                                    .08,
                                    .42,
                                    .95
                                  ]).createShader(r),
                          child: _number(200, Colors.white)))),
            ),
            Positioned(
              left: 2 * k,
              right: 2 * k,
              bottom: 9 * k,
              child: RollIn(
                child: _tap(Stack(clipBehavior: Clip.none, children: [
                  Positioned(
                      left: 0,
                      right: 0,
                      bottom: -13 * k,
                      height: 34 * k,
                      child: const CustomPaint(painter: _GroundShadow())),
                  Image.asset('assets/bike/bike.webp',
                      width: double.infinity,
                      fit: BoxFit.fitWidth,
                      filterQuality: FilterQuality.medium),
                ])),
              ),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: _road(context, withRange: true),
        ),
        const SizedBox(height: 14),
        action,
      ]),
    );
  }

  // ---------- Dark ----------
  Widget _night(BuildContext context, double k) {
    final top = MediaQuery.paddingOf(context).top;
    return Padding(
      padding: EdgeInsets.fromLTRB(12, top, 12, 6),
      child: Column(children: [
        const SizedBox(height: heading),
        SizedBox(
          width: 372 * k,
          height: 318 * k,
          child: Stack(clipBehavior: Clip.none, children: [
            Positioned(
              left: -16 * k,
              width: 398 * k,
              bottom: -8 * k,
              child: _tap(ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (r) => const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0x00000000),
                      Colors.black,
                      Colors.black,
                      Color(0x00000000)
                    ],
                    stops: [
                      0,
                      .16,
                      .82,
                      1
                    ]).createShader(r),
                child: Image.asset('assets/bike/night.webp',
                    fit: BoxFit.fitWidth, filterQuality: FilterQuality.medium),
              )),
            ),
            Positioned(
                left: 240 * k,
                width: 230 * k,
                height: 130 * k,
                bottom: 108 * k,
                child: const IgnorePointer(child: _Headlight())),
            Positioned(
              left: 4,
              top: 6,
              child: MediaQuery.withNoTextScaling(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _number(84 * k, Colors.white),
                      Text(_caption,
                          style: const TextStyle(
                              fontSize: Type.label, color: Color(0xFFD4D7DC))),
                    ]),
              ),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: _road(context),
        ),
        const SizedBox(height: 14),
        action,
      ]),
    );
  }

  // ---------- Own photo ----------
  Widget _own(BuildContext context, double k) {
    final top = MediaQuery.paddingOf(context).top;
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(30)),
      child: SizedBox(
        height: 460 * k + top,
        child: Stack(fit: StackFit.expand, children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: stillness(context) ? null : 1.1, end: 1),
            duration: const Duration(milliseconds: 2600),
            curve: Curves.easeOutCubic,
            builder: (_, v, child) => Transform.scale(scale: v, child: child),
            child: _tap(Image(
                image: MediaImage(api, photoKey!),
                gaplessPlayback: true,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Container(
                    color: BikeColors.darkSurface,
                    padding: EdgeInsets.fromLTRB(20, top + 40, 20, 150),
                    child: Image.asset('assets/bike/bike.webp')))),
          ),
          const IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0x8C0A0E14),
                      Color(0x000A0E14),
                      Color(0x000A0E14),
                      Color(0xE6080B0E)
                    ],
                    stops: [
                      0,
                      .24,
                      .5,
                      .9
                    ]),
              ),
            ),
          ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
                child: MediaQuery.withNoTextScaling(
                  child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _number(80 * k, Colors.white),
                                Text(_caption,
                                    style: const TextStyle(
                                        fontSize: Type.label,
                                        color: Colors.white)),
                              ]),
                        ),
                        if (odoM != null)
                          Text(
                              '${Fmt.rsWhole(odoM! / 10).replaceFirst('₹', '')} km run',
                              style: const TextStyle(
                                  fontSize: Type.label,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white)),
                      ]),
                ),
              ),
              action,
            ]),
          ),
        ]),
      ),
    );
  }
}

/// What the bike throws on the studio's floor: one wide soft ellipse, and a
/// darker one right under each tyre.
class _GroundShadow extends CustomPainter {
  const _GroundShadow();

  @override
  void paint(Canvas canvas, Size size) {
    void ellipse(double x, double y, double rx, double ry, double dark) {
      final r = Rect.fromCircle(center: Offset.zero, radius: 1);
      canvas
        ..save()
        ..translate(size.width * x, size.height * y)
        ..scale(size.width * rx, size.height * ry)
        ..drawOval(
            r,
            Paint()
              ..shader = RadialGradient(colors: [
                Color.fromRGBO(20, 22, 26, dark),
                Color.fromRGBO(20, 22, 26, dark * .55),
                const Color.fromRGBO(20, 22, 26, 0)
              ], stops: const [
                0,
                .45,
                1
              ]).createShader(r))
        ..restore();
    }

    ellipse(.515, .62, .5, .4, .34);
    // Where the wheels of the picture stand.
    for (final x in const [.186, .842]) {
      ellipse(x, .58, .13, .2, .75);
    }
  }

  @override
  bool shouldRepaint(_GroundShadow old) => false;
}

/// The petrol as a thin line with a light at its end.
class _FuelLine extends StatelessWidget {
  final double fraction;
  final Color track;
  const _FuelLine({required this.fraction, required this.track});

  static const _tip = 11.0;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 14,
        child: LayoutBuilder(
          builder: (context, box) => TweenAnimationBuilder<double>(
            tween: Tween(
                begin: stillness(context) ? null : 0,
                end: fraction.clamp(0.0, 1.0)),
            duration: const Duration(milliseconds: 1000),
            curve: Curves.easeOutCubic,
            builder: (_, v, __) {
              final end = _tip + (box.maxWidth - _tip) * v;
              return Stack(alignment: Alignment.center, children: [
                Container(
                    height: 4,
                    decoration: BoxDecoration(
                        color: track, borderRadius: BorderRadius.circular(2))),
                PositionedDirectional(
                  start: 0,
                  width: end - _tip / 2,
                  height: 4,
                  child: DecoratedBox(
                      decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(2),
                          gradient: const LinearGradient(colors: [
                            Color(0xFFFFB37F),
                            BikeColors.primary
                          ]))),
                ),
                PositionedDirectional(
                  start: end - _tip,
                  width: _tip,
                  height: _tip,
                  child: Container(
                    decoration: BoxDecoration(
                        color: BikeColors.primary,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2.5),
                        boxShadow: const [
                          BoxShadow(
                              color: Color(0x8CFF5A1F),
                              blurRadius: 9,
                              spreadRadius: 1.5)
                        ]),
                  ),
                ),
              ]);
            },
          ),
        ),
      );
}

/// Rides in from the left and stops.
class RollIn extends StatelessWidget {
  final Widget child;
  const RollIn({required this.child});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: stillness(context) ? null : -1.15, end: 0),
        duration: const Duration(milliseconds: 1150),
        curve: Curves.easeOutQuart,
        builder: (_, v, child) =>
            FractionalTranslation(translation: Offset(v, 0), child: child),
        child: child,
      );
}

/// Flickers once and stays on.
class _Headlight extends StatelessWidget {
  const _Headlight();

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: stillness(context) ? null : 0, end: 1),
        duration: const Duration(milliseconds: 1500),
        builder: (_, v, __) => CustomPaint(
            painter: _BeamPainter(switch (v) {
          < .45 => 0,
          < .52 => .7,
          < .6 => .1,
          _ => ((v - .6) / .25).clamp(0.0, 1.0),
        })),
      );
}

class _BeamPainter extends CustomPainter {
  final double on;
  _BeamPainter(this.on);

  @override
  void paint(Canvas canvas, Size size) {
    if (on <= 0) return;
    final lamp = Offset(size.width * .28, size.height * .5);
    void glow(Offset at, double rx, double ry, List<Color> colors) {
      final r = Rect.fromCircle(center: Offset.zero, radius: rx);
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..scale(1, ry / rx)
        ..drawOval(
            r,
            Paint()
              ..blendMode = BlendMode.screen
              ..shader = RadialGradient(colors: colors).createShader(r))
        ..restore();
    }

    final w = size.width, h = size.height;
    glow(lamp + Offset(w * .3, h * .03), w * .42, h * .36, [
      const Color(0xFFFFF1D0).withValues(alpha: .34 * on),
      const Color(0xFFFFF1D0).withValues(alpha: .16 * on),
      const Color(0x00FFF1D0)
    ]);
    glow(lamp, h * .34, h * .34, [
      const Color(0xFFFFFBEF).withValues(alpha: .95 * on),
      const Color(0xFFFFEFC9).withValues(alpha: .28 * on),
      const Color(0x00FFEFC9)
    ]);
  }

  @override
  bool shouldRepaint(_BeamPainter old) => old.on != on;
}
