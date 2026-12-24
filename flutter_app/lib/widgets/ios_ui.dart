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

  const AppPage({
    super.key,
    required this.title,
    this.largeTitle,
    this.trailing,
    this.onRefresh,
    this.controller,
    this.lead,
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
        color: context.palette.bg,
        line: context.palette.separator,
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
          IconButton(
              tooltip: tr('Search'),
              onPressed: () => shell.search(context),
              icon: Icon(CupertinoIcons.search,
                  size: 23, color: context.palette.text)),
          const SizedBox(width: 2),
          const SufiButton(size: 38),
          const SizedBox(width: 9),
          shell.person,
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final room = Room.of(context);
    final two = room.two && lead != null && children.length > lead!;
    final side = room.side(two ? Room.pages : Room.page);
    final shown = children.indexed;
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
            padding: EdgeInsets.fromLTRB(side, 6, side, bottom + 20),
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
        ],
      ),
    );
  }
}

class _Heading extends SliverPersistentHeaderDelegate {
  final double top;
  final Color color, line;
  final Widget child;
  const _Heading(
      {required this.top,
      required this.color,
      required this.line,
      required this.child});

  @override
  double get minExtent => top + 56;
  @override
  double get maxExtent => top + 56;

  @override
  Widget build(BuildContext context, double shrink, bool over) => Container(
      height: maxExtent,
      decoration: BoxDecoration(
          color: color,
          border:
              Border(bottom: BorderSide(color: over ? line : color, width: 1))),
      padding: EdgeInsets.fromLTRB(16, top, 16, 0),
      child: child);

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

/// A titled list of rows on a card.
class Section extends StatelessWidget {
  final String? header;
  final String? footer;
  final Widget? headerAction;
  final List<Widget> children;

  const Section({
    super.key,
    this.header,
    this.footer,
    this.headerAction,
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
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(header ?? '',
                          style: TextStyle(
                              fontSize: Type.section,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.5,
                              color: p.text)),
                    ),
                  ),
                  if (headerAction != null)
                    Flexible(
                        child: Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: headerAction!)),
                ],
              ),
            ),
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

/// Glyph at the start of a list row. Only a warning gets a colour.
class IconTile extends StatelessWidget {
  final IconData icon;
  final Color? color;
  final double size;
  const IconTile(this.icon, {super.key, this.color, this.size = 26});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: Icon(icon,
            color: color ?? context.palette.text.withValues(alpha: .75),
            size: size * 0.92),
      );
}

/// One row in a [Section].
class RowTile extends StatelessWidget {
  final IconData? icon;
  final Color? color;

  /// Settings style: white glyph on a coloured square.
  final Color? tile;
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
              if (tile != null)
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                      color: tile, borderRadius: BorderRadius.circular(7.5)),
                  child: Icon(icon, size: 18, color: Colors.white),
                )
              else
                IconTile(icon!, color: color),
              const SizedBox(width: 16),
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

/// iOS sliding segmented control.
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
    return SizedBox(
      width: double.infinity,
      child: CupertinoSlidingSegmentedControl<T>(
        groupValue: value,
        backgroundColor: p.fill,
        thumbColor: p.isDark ? const Color(0xFF3A3D43) : Colors.white,
        onValueChanged: (v) {
          if (v != null) onChanged(v);
        },
        children: {
          for (final e in options.entries)
            e.key: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(e.value,
                    maxLines: 1,
                    style: TextStyle(
                        fontFamily: BikeTheme.fontFamily,
                        fontFamilyFallback: BikeTheme.fontFamilyFallback,
                        fontSize: Type.small,
                        letterSpacing: -0.2,
                        fontWeight:
                            e.key == value ? FontWeight.w600 : FontWeight.w500,
                        color: p.text)),
              ),
            ),
        },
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
  Widget build(BuildContext context) => Row(
        children: [
          IconButton(
              tooltip: tr('Previous'),
              color: context.palette.accent,
              icon: Icon(context.backward, size: 21),
              onPressed: onPrevious),
          Expanded(
            child: Text(label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: Type.body,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.3)),
          ),
          IconButton(
              tooltip: tr('Next'),
              color: context.palette.accent,
              icon: Icon(context.onward, size: 21),
              onPressed: onNext),
        ],
      );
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
            color: context.palette.tint(color),
            borderRadius: BorderRadius.circular(14)),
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

class LoadingBlock extends StatelessWidget {
  const LoadingBlock({super.key});
  @override
  Widget build(BuildContext context) => const Padding(
      padding: EdgeInsets.symmetric(vertical: 72),
      child: Center(child: CupertinoActivityIndicator(radius: 13)));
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
