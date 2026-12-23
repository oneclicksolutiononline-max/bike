import 'dart:math';
import 'package:flutter/widgets.dart';

/// Every letter size in the app. They are set for a normal phone; a person who
/// chose larger or smaller letters in Android gets them larger or smaller.
abstract final class Type {
  /// The one figure a page is about.
  static const figure = 42.0;

  /// The figure while riding, read from the handlebar.
  static const ride = 64.0;
  static const display = 28.0;
  static const title = 26.0;
  static const large = 21.0;
  static const section = 18.0;
  static const heading = 16.0;
  static const body = 15.0;
  static const label = 14.0;
  static const small = 13.0;
  static const caption = 12.0;
  static const tiny = 10.5;
}

/// Smallest heights that are still easy to hit.
abstract final class Touch {
  static const button = 50.0;
  static const second = 46.0;
  static const row = 50.0;
  static const bar = 58.0;
}

/// What there is room for right now. It follows the window, not the device: a
/// split screen or a folded phone counts as what it leaves for the app.
class Room {
  final double width, height;
  const Room(this.width, this.height);
  factory Room.of(BuildContext context) {
    final s = MediaQuery.sizeOf(context);
    return Room(s.width, s.height);
  }

  /// Small tablets, unfolded phones and phones on their side.
  bool get wide => width >= 600;

  /// Enough for a page's summary next to its list, or a phone on its side.
  bool get two => width >= 840 || (wide && low);

  /// A phone on its side.
  bool get low => height < 480;

  /// Space at the edges.
  double get gutter => width < 350 ? 12 : 16;

  /// Space at both sides that keeps lines from getting longer than [most].
  double side(double most) => max(gutter, (width - most) / 2);

  static const form = 520.0, page = 680.0, pages = 1120.0;
}

/// Keeps [child] in the middle and no wider than [most].
class Centred extends StatelessWidget {
  final double most;
  final Widget child;
  const Centred({super.key, this.most = Room.page, required this.child});

  @override
  Widget build(BuildContext context) => Align(
      alignment: Alignment.bottomCenter,
      heightFactor: 1,
      child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: most), child: child));
}
