import 'dart:async';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import '../theme.dart';
import 'motion.dart';
import 'shell_actions.dart';
import 'words.dart';
import '../l10n/tongue.dart';
import '../layout.dart';

/// Arrows that follow the way the language is read.
extension Reading on BuildContext {
  bool get _rtl => Directionality.of(this) == TextDirection.rtl;
  IconData get onward =>
      _rtl ? CupertinoIcons.chevron_back : CupertinoIcons.chevron_forward;
  IconData get backward =>
      _rtl ? CupertinoIcons.chevron_forward : CupertinoIcons.chevron_back;
}

/// Pushes [page] on the current tab's own stack with the iOS slide and
/// edge-swipe-back transition. [title] labels the back button of whatever is
/// pushed on top of it.
Future<T?> pushPage<T>(BuildContext context, String title, Widget page) =>
    Navigator.of(context)
        .push<T>(CupertinoPageRoute(title: title, builder: (_) => page));

/// Standard page: collapsing large title, pull to refresh, grouped background.
class AppPage extends StatelessWidget {
  final String title;
  final Widget? largeTitle;
  final Widget? trailing;
  final Future<void> Function()? onRefresh;
  final ScrollController? controller;
  final List<Widget> children;

  /// How many of the first [children] stand next to the others where there is
  /// room for two columns. Without it a page is one column in the middle.
  final int? lead;

  /// Parts whose heading stays under that of the page until the next one
  /// comes, and what stands below them all.
  final List<({Widget header, Widget body})> parts;
  final Widget? end;

  const AppPage({
    super.key,
    required this.title,
    this.largeTitle,
    this.trailing,
    this.onRefresh,
    this.controller,
    this.lead,
    this.parts = const [],
    this.end,
    required this.children,
  });

  /// The name of the page before this one, where it fits.
  String? _back(BuildContext context) {
    final route = ModalRoute.of(context);
    if (route is! CupertinoRouteTransitionMixin) return null;
    final name = route.previousTitle.value;
    if (name == null) return null;
    final said = tr(name);
    return said.length > 12 ? tr('Back') : said;
  }

  Widget? _actions(BuildContext context) {
    final shell = ShellActions.maybeOf(context);
    if (shell == null) return trailing;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (trailing != null) trailing!,
      const SizedBox(width: 2),
      const SufiButton(size: 34),
    ]);
  }

  /// The heading of a tab: it stays where it is while the page moves.
  Widget? _tabHeading(BuildContext context) {
    final shell = ShellActions.maybeOf(context);
    if (shell == null || !(ModalRoute.of(context)?.isFirst ?? false)) {
      return null;
    }
    return SliverPersistentHeader(
      pinned: true,
      delegate: _Heading(
        top: MediaQuery.paddingOf(context).top,
        child: Row(children: [
          Expanded(
            child: Semantics(
              header: true,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(title,
                    textScaler: MediaQuery.textScalerOf(context)
                        .clamp(maxScaleFactor: 1.2),
                    style: const TextStyle(
                        fontSize: Type.title,
                        letterSpacing: -1,
                        fontWeight: FontWeight.w700)),
              ),
            ),
          ),
          const SizedBox(width: 6),
          if (trailing != null) trailing!,
          const SizedBox(width: 7),
          HeadButton(
              icon: CupertinoIcons.search,
              label: 'Search',
              onTap: () => shell.search(context)),
          const SizedBox(width: 7),
          const SufiButton(),
          const SizedBox(width: 7),
          shell.person,
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final room = Room.of(context);
    final all = [
      ...children,
      if (room.two)
        for (final x in parts) ...[x.header, x.body],
      if (room.two && end != null) end!,
    ];
    final two = room.two && lead != null && all.length > lead!;
    final side = room.side(two ? Room.pages : Room.page);
    final shown = all.indexed;
    final apart = parts.isNotEmpty && !room.two;
    Widget reveal(int i, Widget c) => Reveal(index: i, child: c);
    return Scaffold(
      body: CustomScrollView(
        controller: controller,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics()),
        slivers: [
          _tabHeading(context) ??
              CupertinoSliverNavigationBar(
                previousPageTitle: _back(context),
                largeTitle: largeTitle ?? Text(title),
                middle: largeTitle != null ? Text(title) : null,
                alwaysShowMiddle: false,
                trailing: _actions(context),
                border: null,
                backgroundColor: context.palette.bg.withValues(alpha: 0.85),
              ),
          if (onRefresh != null)
            CupertinoSliverRefreshControl(onRefresh: onRefresh),
          SliverPadding(
            padding:
                EdgeInsets.fromLTRB(side, 6, side, apart ? 0 : bottom + 20),
            sliver: SliverList.list(children: [
              if (two)
                TwoColumns(first: [
                  for (final (i, c) in shown.take(lead!)) reveal(i, c)
                ], second: [
                  for (final (i, c) in shown.skip(lead!)) reveal(i, c)
                ])
              else
                for (final (i, c) in shown) reveal(i, c)
            ]),
          ),
          if (apart) ...[
            for (final x in parts)
              SliverMainAxisGroup(slivers: [
                PinnedHeaderSliver(
                    child: ColoredBox(
                        color: context.palette.bg,
                        child: Padding(
                            padding: EdgeInsets.symmetric(horizontal: side),
                            child: x.header))),
                SliverPadding(
                    padding: EdgeInsets.symmetric(horizontal: side),
                    sliver: SliverToBoxAdapter(child: x.body)),
              ]),
            SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 0, side, bottom + 20),
                sliver: SliverToBoxAdapter(child: end)),
          ],
        ],
      ),
    );
  }
}

class _Heading extends SliverPersistentHeaderDelegate {
  final double top;
  final Widget child;
  const _Heading({required this.top, required this.child});

  @override
  double get minExtent => top + 56;
  @override
  double get maxExtent => top + 56;

  @override
  Widget build(BuildContext context, double shrink, bool over) => SizedBox(
      height: maxExtent,
      child: Frosted(
          over: shrink > 4,
          padding: EdgeInsets.fromLTRB(16, top, 16, 0),
          child: child));

  @override
  bool shouldRebuild(_Heading old) => true;
}

/// A summary and its list side by side.
class TwoColumns extends StatelessWidget {
  final List<Widget> first, second;
  const TwoColumns({super.key, required this.first, required this.second});

  @override
  Widget build(BuildContext context) =>
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final (i, list) in [first, second].indexed) ...[
          if (i > 0) const SizedBox(width: 20),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: list)),
        ],
      ]);
}

/// A raised card.
class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final EdgeInsets margin;
  final Color? color;
  const Panel(
      {super.key,
      required this.child,
      this.padding = const EdgeInsets.all(14),
      this.margin = const EdgeInsets.only(bottom: 10),
      this.color});

  @override
  Widget build(BuildContext context) => Padding(
        padding: margin,
        child: Material(
          color: color ?? context.palette.surface,
          borderRadius: BorderRadius.circular(20),
          clipBehavior: Clip.antiAlias,
          child: Padding(padding: padding, child: child),
        ),
      );
}

/// The heading above a card.
class PartHeading extends StatelessWidget {
  final String title;
  final Widget? action;
  final bool quiet;
  const PartHeading(this.title, {super.key, this.action, this.quiet = false});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: quiet
          ? const EdgeInsets.fromLTRB(6, 8, 6, 8)
          : const EdgeInsets.fromLTRB(4, 4, 4, 8),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title,
                  style: TextStyle(
                      fontSize: quiet ? Type.small : Type.section,
                      fontWeight: quiet ? FontWeight.w600 : FontWeight.w700,
                      letterSpacing: quiet ? .1 : -0.5,
                      color: quiet ? p.muted : p.text)),
            ),
          ),
          if (action != null)
            Flexible(
                child: Align(
                    alignment: AlignmentDirectional.centerEnd, child: action!)),
        ],
      ),
    );
  }
}

/// A few words on a small grey pill.
class Pill extends StatelessWidget {
  final String text;
  final bool large;
  const Pill(this.text, {super.key, this.large = false});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: EdgeInsets.symmetric(
          horizontal: large ? 11 : 7, vertical: large ? 5 : 2),
      decoration: BoxDecoration(
          color: p.isDark ? p.fill : const Color(0xFFEDEFF1),
          border: large && !p.isDark
              ? Border.all(color: const Color(0xFFDDE0E4))
              : null,
          borderRadius: BorderRadius.circular(99)),
      child: Text(text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
              fontSize: large ? Type.small : Type.caption,
              letterSpacing: -.1,
              fontWeight: large ? FontWeight.w600 : FontWeight.w500,
              color: large ? p.text : p.muted,
              fontFeatures: const [FontFeature.tabularFigures()])),
    );
  }
}

/// A note that belongs to the rows above it, at the end of their card.
class InfoStrip extends StatelessWidget {
  final String text;
  const InfoStrip(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      margin: const EdgeInsets.all(12),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
          color: Color.alphaBlend(
              BikeColors.primary.withValues(alpha: p.isDark ? .14 : .07),
              p.surface),
          borderRadius: BorderRadius.circular(12)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(CupertinoIcons.info_circle, size: 17, color: p.accent),
        const SizedBox(width: 9),
        Expanded(
            child: Text(text,
                style: TextStyle(
                    fontSize: Type.small, height: 1.35, color: p.muted))),
      ]),
    );
  }
}

/// A titled list of rows on a card.
class Section extends StatelessWidget {
  final String? header;
  final String? footer;
  final Widget? headerAction;
  final List<Widget> children;

  /// A small grey heading, so that the card itself is what is seen.
  final bool quiet;

  const Section({
    super.key,
    this.header,
    this.footer,
    this.headerAction,
    this.quiet = false,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (header != null || headerAction != null)
            PartHeading(header ?? '', action: headerAction, quiet: quiet),
          _GroupedRows(
            child: Panel(
              padding: EdgeInsets.zero,
              margin: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (int i = 0; i < children.length; i++) ...[
                    if (i > 0) const Divider(indent: 16),
                    children[i],
                  ],
                ],
              ),
            ),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 9, 16, 0),
              child: Text(footer!,
                  style: TextStyle(
                      fontSize: Type.caption, height: 1.4, color: p.muted)),
            ),
        ],
      ),
    );
  }
}

class _GroupedRows extends InheritedWidget {
  const _GroupedRows({required super.child});
  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_GroupedRows>() != null;
  @override
  bool updateShouldNotify(_GroupedRows old) => false;
}

/// One row in a [Section].
class RowTile extends StatelessWidget {
  final IconData? icon;
  final Color? color;

  /// Settings style: white glyph on a coloured square.
  final Color? tile;

  /// The icon in this colour, on a round ground of the same in pale.
  final Color? tint;
  final double tintSize;
  final String title;
  final String? subtitle;
  final Color? subtitleColor;
  final String? value;
  final Widget? trailing;

  /// Shown under the text, across the row.
  final Widget? below;
  final VoidCallback? onTap;
  final bool chevron;
  final bool destructive;
  final bool badge;

  const RowTile({
    super.key,
    this.icon,
    this.color,
    this.tile,
    this.tint,
    this.tintSize = 40,
    required this.title,
    this.subtitle,
    this.subtitleColor,
    this.value,
    this.trailing,
    this.below,
    this.onTap,
    this.chevron = false,
    this.destructive = false,
    this.badge = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final grouped = _GroupedRows.of(context);
    final room = Room.of(context);
    // The most that stands at the end of the row, so the title keeps its room.
    final half = (room.two ? room.width / 2 : room.width) * .46;
    final row = ConstrainedBox(
      constraints: BoxConstraints(minHeight: Touch.row),
      child: Padding(
        padding: EdgeInsets.symmetric(
            vertical: grouped ? 8 : 10, horizontal: grouped ? 16 : 0),
        child: Row(
          children: [
            if (icon != null) ...[
              if (tint != null)
                Container(
                  width: tintSize,
                  height: tintSize,
                  decoration: BoxDecoration(
                      color: p.tint(tint!), shape: BoxShape.circle),
                  child: Icon(icon, size: tintSize * .5, color: tint),
                )
              else if (tile != null)
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                      color: tile, borderRadius: BorderRadius.circular(7.5)),
                  child: Icon(icon, size: 18, color: Colors.white),
                )
              else
                // Every sign on the same quiet round ground.
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                      color: color != null
                          ? p.tint(color!)
                          : p.isDark
                              ? p.fill
                              : const Color(0xFFF0F1F3),
                      shape: BoxShape.circle),
                  child: Icon(icon,
                      size: 19,
                      color: color ??
                          (p.isDark
                              ? const Color(0xFFD5D8DD)
                              : const Color(0xFF3A3D43))),
                ),
              const SizedBox(width: 13),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: TextStyle(
                          fontSize: Type.body,
                          letterSpacing: -0.3,
                          fontWeight: FontWeight.w500,
                          color: destructive ? p.danger : p.text)),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(subtitle!,
                        style: TextStyle(
                            fontSize: Type.small,
                            height: 1.35,
                            letterSpacing: -0.1,
                            color: subtitleColor ?? p.muted)),
                  ],
                  if (below != null) ...[const SizedBox(height: 9), below!],
                ],
              ),
            ),
            if (value != null) ...[
              const SizedBox(width: 12),
              Flexible(
                flex: 0,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: half),
                  child: Text(value!,
                      textAlign: TextAlign.end,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: Type.body,
                          letterSpacing: -0.3,
                          color: chevron ? p.muted : p.text,
                          fontWeight:
                              chevron ? FontWeight.w500 : FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()])),
                ),
              ),
            ],
            if (trailing != null) ...[
              const SizedBox(width: 8),
              ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: half),
                  child: FittedBox(fit: BoxFit.scaleDown, child: trailing!)),
            ],
            if (badge) ...[
              const SizedBox(width: 8),
              Container(
                  width: 9,
                  height: 9,
                  decoration: const BoxDecoration(
                      color: BikeColors.primary, shape: BoxShape.circle)),
            ],
            if (chevron) ...[
              const SizedBox(width: 6),
              Icon(context.onward,
                  size: 15, color: p.muted.withValues(alpha: 0.6)),
            ],
          ],
        ),
      ),
    );
    if (onTap == null) return row;
    return Semantics(
      button: true,
      child: InkWell(onTap: onTap, highlightColor: p.fill, child: row),
    );
  }
}

/// A few choices beside each other; the chosen one lies on a white pill. A
/// finger can also slide along them.
class AppSegmented<T extends Object> extends StatelessWidget {
  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onChanged;
  const AppSegmented({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final all = options.entries.toList();
    final at = all.indexWhere((e) => e.key == value);
    void to(double x, double width) {
      var i = (x / width * all.length).floor().clamp(0, all.length - 1);
      if (Directionality.of(context) == TextDirection.rtl) {
        i = all.length - 1 - i;
      }
      if (all[i].key != value) onChanged(all[i].key);
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration:
          BoxDecoration(color: p.fill, borderRadius: BorderRadius.circular(24)),
      child: LayoutBuilder(
        builder: (context, box) => GestureDetector(
          onHorizontalDragEnd: (d) => to(d.localPosition.dx, box.maxWidth),
          child: Stack(children: [
            if (at >= 0)
              AnimatedPositionedDirectional(
                duration: stillness(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                start: box.maxWidth / all.length * at,
                width: box.maxWidth / all.length,
                top: 0,
                bottom: 0,
                child: DecoratedBox(
                    decoration: BoxDecoration(
                        color:
                            p.isDark ? const Color(0xFF3A3D43) : Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: const [
                      BoxShadow(
                          color: Color(0x1F14161A),
                          blurRadius: 8,
                          offset: Offset(0, 2))
                    ])),
              ),
            Row(children: [
              for (final e in all)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: e.key == value,
                    inMutuallyExclusiveGroup: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: e.key == value ? null : () => onChanged(e.key),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 40),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 9),
                          child: Center(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(e.value,
                                  maxLines: 1,
                                  style: TextStyle(
                                      fontSize: Type.small,
                                      letterSpacing: -0.2,
                                      fontWeight: e.key == value
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color:
                                          e.key == value ? p.text : p.muted)),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// `‹ December 2026 ›` stepper.
class PeriodStepper extends StatelessWidget {
  final String label;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  const PeriodStepper(
      {super.key, required this.label, this.onPrevious, this.onNext});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    Widget arrow(IconData icon, String name, VoidCallback? go) => IconButton(
        tooltip: tr(name),
        constraints: const BoxConstraints.tightFor(width: 44, height: 44),
        padding: EdgeInsets.zero,
        onPressed: go,
        icon: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
                color: go == null
                    ? Colors.transparent
                    : p.isDark
                        ? p.fill
                        : const Color(0xFFF1F2F4),
                shape: BoxShape.circle),
            child: Icon(icon,
                size: 17,
                color: go == null ? p.muted.withValues(alpha: .4) : p.accent)));
    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 330),
        decoration: BoxDecoration(
            color: p.surface,
            border: Border.all(color: p.separator),
            borderRadius: BorderRadius.circular(24)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            arrow(context.backward, 'Previous', onPrevious),
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 150),
                child: Text(label,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontSize: Type.body,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.3)),
              ),
            ),
            arrow(context.onward, 'Next', onNext),
          ],
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  const EmptyState(
      {super.key, required this.icon, required this.title, this.message});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
      child: Column(
        children: [
          Icon(icon, size: 44, color: p.muted.withValues(alpha: 0.6)),
          const SizedBox(height: 14),
          Text(title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: Type.heading,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.4)),
          if (message != null) ...[
            const SizedBox(height: 6),
            Text(message!,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: Type.label, height: 1.4, color: p.muted)),
          ],
        ],
      ),
    );
  }
}

OverlayEntry? _toast;
Timer? _toastTimer;

/// Banner at the top of the screen. It lives in the root overlay so that it is
/// visible above open sheets, where a SnackBar would be hidden.
void showSnack(BuildContext context, String msg, {bool error = false}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  _toastTimer?.cancel();
  _toast?.remove();
  final entry = OverlayEntry(builder: (_) => _Toast(msg: msg, error: error));
  _toast = entry;
  overlay.insert(entry);
  _toastTimer = Timer(Duration(milliseconds: error ? 4000 : 2400), () {
    if (_toast == entry) {
      entry.remove();
      _toast = null;
    }
  });
}

class _Toast extends StatelessWidget {
  final String msg;
  final bool error;
  const _Toast({required this.msg, required this.error});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Positioned(
      top: MediaQuery.paddingOf(context).top + 8,
      left: 16,
      right: 16,
      child: IgnorePointer(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          builder: (_, v, child) => Opacity(
              opacity: v,
              child: Transform.translate(
                  offset: Offset(0, -20 * (1 - v)), child: child)),
          child: Center(
            child: Material(
              color: p.isDark ? const Color(0xFF2C2C2E) : Colors.white,
              elevation: 10,
              shadowColor: Colors.black38,
              borderRadius: BorderRadius.circular(22),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                        error
                            ? CupertinoIcons.exclamationmark_circle_fill
                            : CupertinoIcons.checkmark_circle_fill,
                        size: 20,
                        color: error ? p.danger : p.success),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Semantics(
                        liveRegion: true,
                        child: Text(msg,
                            style: TextStyle(
                                fontSize: Type.label,
                                fontWeight: FontWeight.w500,
                                color: p.text)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Tinted note, e.g. a warning or a result summary.
class Callout extends StatelessWidget {
  final Color color;
  final IconData? icon;
  final Widget child;
  const Callout(
      {super.key, required this.color, this.icon, required this.child});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: Color.alphaBlend(
                context.palette.tint(color), context.palette.surface),
            borderRadius: BorderRadius.circular(16)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 20, color: color),
              const SizedBox(width: 10),
            ],
            Expanded(child: child),
          ],
        ),
      );
}

/// iOS confirmation dialog. Returns true only when confirmed.
Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  String? message,
  required String action,
  bool destructive = false,
}) async =>
    await showCupertinoDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(title),
        content: message == null
            ? null
            : Padding(
                padding: const EdgeInsets.only(top: 4), child: Text(message)),
        actions: [
          CupertinoDialogAction(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          CupertinoDialogAction(
              isDefaultAction: !destructive,
              isDestructiveAction: destructive,
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(action)),
        ],
      ),
    ) ??
    false;

/// While a page is on its way: the cards it will have, with light passing over
/// them, so that nothing jumps when they come.
class LoadingBlock extends StatefulWidget {
  const LoadingBlock({super.key});

  @override
  State<LoadingBlock> createState() => _LoadingBlockState();
}

class _LoadingBlockState extends State<LoadingBlock>
    with SingleTickerProviderStateMixin {
  late final _light = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1400));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (stillness(context)) {
      _light.stop();
    } else if (!_light.isAnimating) {
      _light.repeat();
    }
  }

  @override
  void dispose() {
    _light.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final word = p.isDark ? const Color(0xFF26292E) : const Color(0xFFE9EBEE);
    Widget bar(double part, double height) => Align(
          alignment: AlignmentDirectional.centerStart,
          child: FractionallySizedBox(
            widthFactor: part,
            child: Container(
                height: height,
                decoration: BoxDecoration(
                    color: word, borderRadius: BorderRadius.circular(99))),
          ),
        );
    Widget row() => Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(children: [
            Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: word, shape: BoxShape.circle)),
            const SizedBox(width: 13),
            Expanded(
              child: Column(children: [
                bar(.62, 11),
                const SizedBox(height: 8),
                bar(.38, 9),
              ]),
            ),
          ]),
        );
    return Semantics(
      label: tr('Loading'),
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: _light,
          builder: (_, child) => ShaderMask(
            blendMode: BlendMode.srcATop,
            shaderCallback: (r) => LinearGradient(
                begin: Alignment(-3 + 4 * _light.value, -.3),
                end: Alignment(-1 + 4 * _light.value, .3),
                colors: [
                  Colors.white.withValues(alpha: 0),
                  Colors.white.withValues(alpha: p.isDark ? .07 : .6),
                  Colors.white.withValues(alpha: 0),
                ]).createShader(r),
            child: child,
          ),
          child: Column(children: [
            Panel(
              padding: const EdgeInsets.all(18),
              child: Column(children: [
                bar(.3, 10),
                const SizedBox(height: 12),
                bar(.52, 28),
                const SizedBox(height: 22),
                bar(1, 8),
              ]),
            ),
            Panel(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
                child: Column(children: [row(), row(), row()])),
          ]),
        ),
      ),
    );
  }
}

/// Large figure with a small unit.
class BigNumber extends StatelessWidget {
  final String value;
  final String unit;
  final double size;
  const BigNumber(this.value, this.unit, {super.key, required this.size});

  @override
  Widget build(BuildContext context) => Text.rich(
        TextSpan(children: [
          TextSpan(
              text: value,
              style: TextStyle(
                  fontSize: size,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -size * 0.035)),
          if (unit.isNotEmpty)
            TextSpan(
                text: ' $unit',
                style: TextStyle(
                    fontSize: size * 0.45,
                    fontWeight: FontWeight.w500,
                    color: context.palette.muted)),
        ]),
        maxLines: 1,
        style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
      );
}

/// Says why a page could not load. [status] is the HTTP status, or 0/null when
/// the server was not reached.
class LoadFailed extends StatelessWidget {
  final int? status;
  final String? error;
  const LoadFailed({super.key, this.status, this.error});

  @override
  Widget build(BuildContext context) {
    final code = status ?? 0;
    if (code == 0) {
      return const EmptyState(
        icon: CupertinoIcons.wifi_slash,
        title: 'Could not load this page',
        message: 'My Bike keeps trying. Pull down to try again now.',
      );
    }
    return EmptyState(
      icon: CupertinoIcons.exclamationmark_triangle,
      title: code == 404 ? 'Server update needed' : 'Could not load this page',
      message: code == 404
          ? 'Your internet is fine. This page needs a newer My Bike server.'
          : error,
    );
  }
}

/// A page with one choice to make, marked with a tick, as in phone settings.
class ChoicePage<T> extends StatefulWidget {
  final String title;
  final Map<T, String> options;
  final T? value;
  final String? footer;
  final ValueChanged<T> onChanged;
  const ChoicePage(
      {super.key,
      required this.title,
      required this.options,
      required this.value,
      this.footer,
      required this.onChanged});

  @override
  State<ChoicePage<T>> createState() => _ChoicePageState<T>();
}

class _ChoicePageState<T> extends State<ChoicePage<T>> {
  late T? _value = widget.value;

  @override
  Widget build(BuildContext context) => AppPage(
        title: widget.title,
        children: [
          Section(
            footer: widget.footer,
            children: [
              for (final o in widget.options.entries)
                Semantics(
                  selected: o.key == _value,
                  child: RowTile(
                    title: o.value,
                    trailing: o.key == _value
                        ? Icon(CupertinoIcons.checkmark_alt,
                            size: 21, color: context.palette.accent)
                        : null,
                    onTap: () {
                      setState(() => _value = o.key);
                      widget.onChanged(o.key);
                    },
                  ),
                ),
            ],
          ),
        ],
      );
}
