import 'dart:math';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import '../state/account.dart';
import '../state/bike_store.dart';
import '../theme.dart';
import '../utils.dart';
import 'ios_ui.dart';
import 'motion.dart';
import 'shell_actions.dart';
import 'words.dart';
import '../l10n/tongue.dart';
import '../layout.dart';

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

  static const _photo = 112.0;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final top = MediaQuery.paddingOf(context).top;
    final done = account.completion;
    final life = store.lifetime;
    final since = DateTime.tryParse('${life['since']}');
    return Column(children: [
      SizedBox(
        height: top + 202,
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
              child: Row(children: [
                Theme(data: BikeTheme.dark(), child: const SufiButton()),
                const SizedBox(width: 9),
                _button(CupertinoIcons.search, 'Search', onSearch),
              ])),
          Positioned(
              top: top + 54,
              left: 0,
              right: 0,
              child: Center(child: _portrait(context, done / 100))),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(children: [
          Text(own(account.name),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: Type.title,
                  height: 1.1,
                  letterSpacing: -.9,
                  fontWeight: FontWeight.w800)),
          const SizedBox(height: 5),
          Text(account.email,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: Type.label, color: p.muted)),
          const SizedBox(height: 14),
          Pressable(
            label: done < 100 ? 'Finish your profile' : 'My details',
            onTap: onDetails,
            child: Container(
              padding: const EdgeInsets.fromLTRB(18, 11, 14, 11),
              decoration: BoxDecoration(
                  color: p.tint(BikeColors.primary),
                  borderRadius: BorderRadius.circular(24)),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(
                      done < 100
                          ? 'Finish your profile, $done% done'
                          : 'My details',
                      style: TextStyle(
                          fontSize: Type.label,
                          letterSpacing: -.2,
                          fontWeight: FontWeight.w600,
                          color: p.accent)),
                  const SizedBox(width: 6),
                  Icon(context.onward, size: 14, color: p.accent),
                ]),
              ),
            ),
          ),
        ]),
      ),
      if (life.isNotEmpty) ...[
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 17),
            decoration: BoxDecoration(
                color: p.surface, borderRadius: BorderRadius.circular(28)),
            child: Row(children: [
              _total(context, '${life['trips'] ?? 0}', 'trips'),
              SizedBox(
                  height: 34,
                  child: VerticalDivider(width: 1, color: p.separator)),
              _total(context, _km(life['distance_m'] as num?), 'km ridden'),
              SizedBox(
                  height: 34,
                  child: VerticalDivider(width: 1, color: p.separator)),
              _total(
                  context,
                  since == null
                      ? '0'
                      : '${max(1, DateTime.now().difference(since).inDays)}',
                  'days riding'),
            ]),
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
              _fit(CountText(figure,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: Type.large,
                      letterSpacing: -.9,
                      fontWeight: FontWeight.w700))),
              const SizedBox(height: 2),
              _fit(Text(label,
                  style: TextStyle(
                      fontSize: Type.small, color: context.palette.muted))),
            ])),
      );

  Widget _button(IconData icon, String label, VoidCallback go) => Material(
        color: Colors.white.withValues(alpha: .15),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: IconButton(
            tooltip: tr(label),
            constraints: const BoxConstraints.tightFor(width: 44, height: 44),
            onPressed: go,
            icon: Icon(icon, size: 21, color: Colors.white)),
      );

  /// The ring around the photo fills up with the profile.
  Widget _portrait(BuildContext context, double done) {
    final p = context.palette;
    return Semantics(
      button: true,
      label: tr(account['photo_key'] == null ? 'Add photo' : 'Change photo'),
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
                  right: 2,
                  bottom: 4,
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                        color: BikeColors.primary,
                        shape: BoxShape.circle,
                        border: Border.all(color: p.bg, width: 4)),
                    child: const Icon(CupertinoIcons.camera_fill,
                        size: 15, color: Colors.white),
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
      double h(double v) => top - 44 + v * .8 + y * .8 - slide;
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
                  colors: [Color(0xFF141618), Color(0xFF34373D)])
              .createShader(all));
  }

  @override
  bool shouldRepaint(_Waves old) =>
      old.t != t || old.top != top || old.dark != dark;
}

/// Long words and large text shrink rather than being cut.
Widget _fit(Widget text) => FittedBox(fit: BoxFit.scaleDown, child: text);

/// A button with what matters most about it.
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
    // The same height for all, also when a long word is made smaller.
    Widget line(double size, Widget text) => SizedBox(
        height: MediaQuery.textScalerOf(context).scale(size) * 1.32,
        child: _fit(text));
    return Pressable(
      label: '$title, $value',
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(7, 14, 7, 13),
        decoration: BoxDecoration(
            color: p.surface, borderRadius: BorderRadius.circular(28)),
        child: Column(children: [
          Icon(icon, size: 28, color: p.accent),
          const SizedBox(height: 10),
          line(
              14,
              Text(title,
                  style: const TextStyle(
                      fontSize: Type.small,
                      letterSpacing: -.4,
                      fontWeight: FontWeight.w700))),
          const SizedBox(height: 2),
          line(
              13,
              Text(value,
                  maxLines: 1,
                  style: TextStyle(fontSize: Type.caption, color: p.muted))),
        ]),
      ),
    );
  }
}
