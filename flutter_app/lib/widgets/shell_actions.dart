import 'dart:ui' show ImageFilter;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../theme.dart';
import '../l10n/tongue.dart';
import 'motion.dart';

/// What every page of the tabs can reach: Sufi, search and the person.
class ShellActions extends InheritedWidget {
  final VoidCallback askSufi;
  final void Function(BuildContext) search;

  /// The person's photo, which opens their page.
  final Widget person;
  const ShellActions(
      {super.key,
      required this.askSufi,
      required this.search,
      required this.person,
      required super.child});

  static ShellActions? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShellActions>();

  @override
  bool updateShouldNotify(ShellActions old) => false;
}

/// Sufi's glowing ball.
class SufiOrb extends StatelessWidget {
  final double size;
  const SufiOrb({super.key, this.size = 44});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const RadialGradient(
              center: Alignment(-.4, -.5),
              radius: 1.05,
              colors: [Color(0xFFFFC08A), Color(0xFFFF5A1F), Color(0xFFC02C04)],
              stops: [0, .55, 1]),
          boxShadow: [
            BoxShadow(
                color: const Color(0x73FF5A1F),
                blurRadius: size * .32,
                offset: Offset(0, size * .1))
          ],
        ),
        child: Icon(CupertinoIcons.sparkles,
            size: size * .52, color: Colors.white),
      );
}

/// The round ground under every button at the top of a page.
class HeadCircle extends StatelessWidget {
  final double size;
  final Widget child;
  const HeadCircle({super.key, this.size = 44, required this.child});

  static BoxBorder edge(BikePalette p) => Border.all(
      color: p.isDark ? const Color(0x24FFFFFF) : const Color(0xFFDCDFE3));

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: p.glass, shape: BoxShape.circle),
        foregroundDecoration:
            BoxDecoration(shape: BoxShape.circle, border: edge(p)),
        child: child);
  }
}

/// One button at the top of a page.
class HeadButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  /// Of the circle; a finger always has 44.
  final double size;
  const HeadButton(
      {super.key,
      required this.icon,
      required this.label,
      this.size = 44,
      this.onTap});

  @override
  Widget build(BuildContext context) => IconButton(
      tooltip: tr(label),
      constraints: const BoxConstraints.tightFor(width: 44, height: 44),
      padding: EdgeInsets.zero,
      style:
          IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
      onPressed: onTap,
      icon: HeadCircle(
          size: size,
          child: Icon(icon,
              size: size < 40 ? 18 : 21,
              color: onTap == null
                  ? context.palette.muted
                  : context.palette.text)));
}

/// The ground of a heading that stays: nothing while the page is at its top,
/// frosted glass once something passes under it.
class Frosted extends StatelessWidget {
  final bool over;
  final EdgeInsets padding;
  final Widget child;
  const Frosted(
      {super.key,
      required this.over,
      required this.padding,
      required this.child});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ClipRect(
      child: BackdropFilter(
        enabled: over,
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: padding,
          decoration: BoxDecoration(
              color: (p.isDark ? p.bg : Colors.white)
                  .withValues(alpha: over ? .78 : 0),
              border: Border(
                  bottom: BorderSide(
                      color: p.separator.withValues(alpha: over ? .8 : 0)))),
          child: child,
        ),
      ),
    );
  }
}

/// Opens Sufi. Shown at the top of every page.
class SufiButton extends StatelessWidget {
  final double size;
  const SufiButton({super.key, this.size = 44});

  @override
  Widget build(BuildContext context) {
    final shell = ShellActions.maybeOf(context);
    if (shell == null) return const SizedBox();
    return Pressable(
        label: 'Ask Sufi',
        onTap: shell.askSufi,
        child: HeadCircle(
            size: size,
            child: Icon(CupertinoIcons.sparkles,
                size: size * .5, color: BikeColors.primary)));
  }
}
