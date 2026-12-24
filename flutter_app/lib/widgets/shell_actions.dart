import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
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

/// Opens Sufi. Shown at the top of every page.
class SufiButton extends StatelessWidget {
  final double size;
  const SufiButton({super.key, this.size = 44});

  @override
  Widget build(BuildContext context) {
    final shell = ShellActions.maybeOf(context);
    if (shell == null) return const SizedBox();
    return Pressable(
        label: 'Ask Sufi', onTap: shell.askSufi, child: SufiOrb(size: size));
  }
}
