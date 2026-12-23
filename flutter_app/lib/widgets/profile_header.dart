import 'dart:math';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../state/account.dart';
import '../state/bike_store.dart';
import '../theme.dart';
import '../utils.dart';
import 'motion.dart';

/// Runs once from 0 to 1; stands at 1 when the phone removes animations.
Widget _arriving(BuildContext context, int ms, Curve curve,
        Widget Function(double t) build) =>
    TweenAnimationBuilder<double>(
        tween: Tween(begin: stillness(context) ? 1 : 0, end: 1),
        duration: Duration(milliseconds: ms),
        curve: curve,
        builder: (_, t, __) => build(t));

/// The person: their photo on orange waves, name, and how far they have come.
class ProfileHeader extends StatelessWidget {
  final Account account;
  final BikeStore store;

  /// The person's picture at a given size.
  final Widget Function(double size) photo;
  final bool busy;
  final VoidCallback onPhoto;
  final VoidCallback onDetails;
  final VoidCallback onSearch;

  const ProfileHeader({
    super.key,
    required this.account,
    required this.store,
    required this.photo,
    required this.busy,
    required this.onPhoto,
    required this.onDetails,
    required this.onSearch,
  });

  static const _photo = 148.0;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final top = MediaQuery.paddingOf(context).top;
    final done = account.completion;
    final life = store.lifetime;
    final since = DateTime.tryParse('${life['since']}');
    return Column(children: [
      SizedBox(
        height: top + 262,
        child: Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(
            child: _arriving(
                context,
                1100,
                Curves.easeOutCubic,
                (t) => CustomPaint(
                    painter: _Waves(top: top, t: t, dark: p.isDark))),
          ),
          Positioned(
              top: top + 8,
              left: 16,
              child: _button(CupertinoIcons.pencil, 'My details', onDetails)),
          Positioned(
              top: top + 8,
              right: 16,
              child: _button(CupertinoIcons.search, 'Search', onSearch)),
          Positioned(
              top: top + 74,
              left: 0,
              right: 0,
              child: Center(child: _portrait(context, done / 100))),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(children: [
          Text(account.name,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 32,
                  height: 1.1,
                  letterSpacing: -1.3,
                  fontWeight: FontWeight.w800)),
          const SizedBox(height: 5),
          Text(account.email,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 15, color: p.muted)),
          const SizedBox(height: 14),
          Pressable(
            label: done < 100 ? 'Finish your profile' : 'My details',
            onTap: onDetails,
            child: Container(
              padding: const EdgeInsets.fromLTRB(18, 11, 14, 11),
              decoration: BoxDecoration(
                  color: p.text, borderRadius: BorderRadius.circular(24)),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(
                      done < 100
                          ? 'Finish your profile, $done% done'
                          : 'My details',
                      style: TextStyle(
                          fontSize: 14.5,
                          letterSpacing: -.2,
                          fontWeight: FontWeight.w600,
                          color: p.bg)),
                  const SizedBox(width: 6),
                  Icon(CupertinoIcons.chevron_forward, size: 14, color: p.bg),
                ]),
              ),
            ),
          ),
        ]),
      ),
      if (life.isNotEmpty) ...[
        const SizedBox(height: 20),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 17),
            decoration: BoxDecoration(
                color: p.surface, borderRadius: BorderRadius.circular(28)),
            child: IntrinsicHeight(
              child: Row(children: [
                _total(context, '${life['trips'] ?? 0}', 'trips'),
                VerticalDivider(width: 1, color: p.separator),
                _total(context, _km(life['distance_m'] as num?), 'km ridden'),
                VerticalDivider(width: 1, color: p.separator),
                _total(
                    context,
                    since == null
                        ? '0'
                        : '${max(1, DateTime.now().difference(since).inDays)}',
                    'days riding'),
              ]),
            ),
          ),
        ),
      ],
    ]);
  }

  static String _km(num? m) => Fmt.rsWhole((m ?? 0) / 10).replaceFirst('₹', '');

  Widget _total(BuildContext context, String figure, String label) => Expanded(
        child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Column(children: [
              CountText(figure,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 23,
                      letterSpacing: -.9,
                      fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              _fit(
                  Text(label,
                      style: TextStyle(
                          fontSize: 13.5, color: context.palette.muted)),
                  Alignment.center),
            ])),
      );

  Widget _button(IconData icon, String label, VoidCallback go) => Material(
        color: Colors.white.withValues(alpha: .15),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: IconButton(
            tooltip: label,
            constraints: const BoxConstraints.tightFor(width: 44, height: 44),
            onPressed: go,
            icon: Icon(icon, size: 21, color: Colors.white)),
      );

  /// The ring around the photo fills up with the profile.
  Widget _portrait(BuildContext context, double done) {
    final p = context.palette;
    return Semantics(
      button: true,
      label: account['photo_key'] == null ? 'Add photo' : 'Change photo',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: busy ? null : onPhoto,
        child: _arriving(
          context,
          900,
          Curves.easeOutCubic,
          (t) => Transform.scale(
            scale: .82 + .18 * t,
            child: SizedBox(
              width: _photo + 28,
              height: _photo + 28,
              child: Stack(alignment: Alignment.center, children: [
                Container(
                  decoration: BoxDecoration(
                      color: p.bg,
                      shape: BoxShape.circle,
                      boxShadow: const [
                        BoxShadow(
                            color: Color(0x59000000),
                            blurRadius: 30,
                            offset: Offset(0, 14))
                      ]),
                ),
                Positioned.fill(
                    child: CustomPaint(
                        painter: _Ring(done: done * t, track: p.track))),
                photo(_photo),
                if (busy)
                  const CupertinoActivityIndicator(
                      color: Colors.white, radius: 16),
                Positioned(
                  right: 6,
                  bottom: 6,
                  child: Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                        color: BikeColors.primary,
                        shape: BoxShape.circle,
                        border: Border.all(color: p.bg, width: 4)),
                    child: const Icon(CupertinoIcons.camera_fill,
                        size: 17, color: Colors.white),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _Ring extends CustomPainter {
  final double done;
  final Color track;
  const _Ring({required this.done, required this.track});

  @override
  void paint(Canvas canvas, Size size) {
    final r = (Offset.zero & size).deflate(6);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(r, 0, 2 * pi, false, pen..color = track);
    if (done <= 0) return;
    canvas.drawArc(
        r,
        -pi / 2,
        2 * pi * done,
        false,
        pen
          ..shader = const LinearGradient(
              colors: [Color(0xFFFF9D3F), BikeColors.primary]).createShader(r));
  }

  @override
  bool shouldRepaint(_Ring old) => old.done != done || old.track != track;
}

/// Night-blue sky with two orange waves under it.
class _Waves extends CustomPainter {
  final double top, t;
  final bool dark;
  const _Waves({required this.top, required this.t, required this.dark});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    // Drawn for a 393 point wide phone, below the status bar.
    Path wave(double y, double late) {
      final k = w / 393, slide = (1 - t) * late;
      double h(double v) => top - 44 + v + y - slide;
      return Path()
        ..moveTo(0, -900)
        ..lineTo(w, -900)
        ..lineTo(w, h(150))
        ..cubicTo(346 * k, h(206), 288 * k, h(236), 208 * k, h(218))
        ..cubicTo(132 * k, h(201), 72 * k, h(160), 0, h(192))
        ..close();
    }

    final all = Offset.zero & size;
    canvas.drawPath(
        wave(74, 130),
        Paint()
          ..color = dark ? const Color(0xFF5A2310) : const Color(0xFFFFC6AB));
    canvas.drawPath(
        wave(40, 80),
        Paint()
          ..shader = const LinearGradient(
                  colors: [Color(0xFFFF8A3D), Color(0xFFEE4410)])
              .createShader(all));
    canvas.drawPath(
        wave(0, 30),
        Paint()
          ..shader = const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF0C141B), Color(0xFF22394B)])
              .createShader(all));
  }

  @override
  bool shouldRepaint(_Waves old) =>
      old.t != t || old.top != top || old.dark != dark;
}

/// Long words and large text shrink rather than being cut.
Widget _fit(Widget text, [Alignment at = Alignment.centerLeft]) =>
    FittedBox(fit: BoxFit.scaleDown, alignment: at, child: text);

/// The bike, standing a little out of its own card.
class VehicleCard extends StatelessWidget {
  final BikeStore store;
  final VoidCallback onTap;
  const VehicleCard({super.key, required this.store, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final bike = store.bike;
    final key = bike?['photo_key']?.toString();
    final plate = '${bike?['reg_number'] ?? ''}'.trim();
    final more = store.bikes.length - 1;
    final odo = store.currentOdoM;
    const card = 148.0, rise = 26.0;
    return Pressable(
      label: 'Vehicles',
      onTap: onTap,
      child: LayoutBuilder(builder: (context, box) {
        final w = box.maxWidth;
        return SizedBox(
          height: card + rise,
          child: Stack(clipBehavior: Clip.none, children: [
            Positioned.fill(
              top: rise,
              child: Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(32),
                  gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFF1E3040), Color(0xFF0B1116)]),
                  border: context.palette.isDark
                      ? Border.all(color: Colors.white12)
                      : null,
                ),
                child: Stack(children: [
                  const Positioned(
                    right: -50,
                    top: -40,
                    child: SizedBox(
                      width: 330,
                      height: 240,
                      child: DecoratedBox(
                          decoration: BoxDecoration(
                              gradient: RadialGradient(colors: [
                        Color(0xB3FF6A2B),
                        Color(0x00FF6A2B)
                      ]))),
                    ),
                  ),
                  if (key != null)
                    Positioned.fill(
                      left: 150,
                      child: ShaderMask(
                        blendMode: BlendMode.dstIn,
                        shaderCallback: (r) => const LinearGradient(
                            colors: [Colors.transparent, Colors.black],
                            stops: [0, .45]).createShader(r),
                        child: Image.network(store.api.mediaUrl(key),
                            headers: store.api.mediaHeaders(),
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => const SizedBox()),
                      ),
                    ),
                ]),
              ),
            ),
            if (key == null)
              Positioned(
                  right: -4,
                  bottom: 20,
                  width: w * .61,
                  child: _arriving(
                      context,
                      900,
                      Curves.easeOutCubic,
                      (t) => Transform.translate(
                          offset: Offset(70 * (1 - t), 0),
                          child: Opacity(
                              opacity: t,
                              child: Image.asset('assets/bike/bike.webp'))))),
            Positioned(
              left: 20,
              top: rise + 20,
              bottom: 18,
              width: w * .4,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _fit(Text('${bike?['name'] ?? 'Add your bike'}',
                        maxLines: 1,
                        style: const TextStyle(
                            fontSize: 23,
                            letterSpacing: -.9,
                            fontWeight: FontWeight.w700,
                            color: Colors.white))),
                    const SizedBox(height: 3),
                    _fit(Text(
                        more > 0
                            ? 'and $more more ${more == 1 ? 'bike' : 'bikes'}'
                            : odo != null
                                ? '${ProfileHeader._km(odo)} km run'
                                : 'Tap to see everything',
                        maxLines: 1,
                        style: const TextStyle(
                            fontSize: 14, color: Color(0xFFB9C6D0)))),
                    const Spacer(),
                    if (plate.isNotEmpty)
                      Container(
                        constraints: const BoxConstraints(maxWidth: 132),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 11, vertical: 6),
                        decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(8)),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(plate,
                              maxLines: 1,
                              style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: BikeColors.lightText)),
                        ),
                      ),
                  ]),
            ),
          ]),
        );
      }),
    );
  }
}

/// A large square button with what matters most about it.
class GarageTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;
  final VoidCallback onTap;
  const GarageTile(
      {super.key,
      required this.icon,
      required this.title,
      required this.value,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Pressable(
      label: '$title, $value',
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(15, 16, 8, 15),
        decoration: BoxDecoration(
            color: p.surface, borderRadius: BorderRadius.circular(28)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 29, color: p.accent),
          const SizedBox(height: 17),
          _fit(Text(title,
              style: const TextStyle(
                  fontSize: 15.5,
                  letterSpacing: -.4,
                  fontWeight: FontWeight.w700))),
          const SizedBox(height: 2),
          _fit(Text(value,
              maxLines: 1, style: TextStyle(fontSize: 13.5, color: p.muted))),
        ]),
      ),
    );
  }
}
