import 'dart:math';
import 'package:flutter/material.dart' hide Text;
import '../layout.dart';
import '../l10n/tongue.dart';
import '../theme.dart';
import 'words.dart';

/// Colours that stay apart from each other for every kind of eyesight, in this
/// order; checked on both surfaces of the app. A thing keeps its colour, also
/// when others are left out.
Color seriesColor(int slot, bool dark) => (dark
    ? const [
        Color(0xFF338CED),
        Color(0xFFE76624),
        Color(0xFF00A888),
        Color(0xFFD28E05),
        Color(0xFFE24D8B),
        Color(0xFF0AAC23),
        Color(0xFF9887EF),
      ]
    : const [
        Color(0xFF257DE0),
        Color(0xFFF47230),
        Color(0xFF00B894),
        Color(0xFFF2A600),
        Color(0xFFEE7FAC),
        Color(0xFF008A17),
        Color(0xFF6A4CE2),
      ])[slot % 7];

class ChartSeries {
  final String name;
  final Color color;
  final List<double> values;

  /// Drawn paler: an estimate that no bill has confirmed yet.
  const ChartSeries(this.name, this.color, this.values);
}

enum ChartKind { bars, lines }

/// Values over time, as stacked bars or as lines, on one scale. A finger on it
/// shows the numbers of that day; the button turns it into a table.
class TimeChart extends StatefulWidget {
  final String title;
  final List<String> labels;
  final List<ChartSeries> series;
  final ChartKind kind;
  final String Function(double) format;

  /// Said instead of an empty frame.
  final String empty;
  const TimeChart(
      {super.key,
      required this.title,
      required this.labels,
      required this.series,
      required this.format,
      this.kind = ChartKind.bars,
      this.empty = 'Nothing to show for these days yet'});

  @override
  State<TimeChart> createState() => _TimeChartState();
}

class _TimeChartState extends State<TimeChart> {
  int? _at;
  bool _table = false;

  void _point(Offset o, double width) {
    final n = widget.labels.length;
    setState(() => _at = (o.dx / width * n).floor().clamp(0, n - 1));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final n = widget.labels.length;
    final all = widget.series.expand((s) => s.values);
    final nothing = n == 0 || all.every((v) => v == 0);
    final shown =
        widget.series.where((s) => s.values.any((v) => v != 0)).toList();
    final at = _at != null && _at! < n ? _at : null;
    final stacked = widget.kind == ChartKind.bars;
    double sum(ChartSeries s) => s.values.fold(0, (a, b) => a + b);

    Widget key(ChartSeries s) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                  color: s.color, borderRadius: BorderRadius.circular(3))),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
                at != null
                    ? '${tr(s.name)}: ${widget.format(s.values[at])}'
                    : stacked
                        ? '${tr(s.name)}: ${widget.format(sum(s))}'
                        : s.name,
                style: TextStyle(fontSize: Type.caption, color: p.muted)),
          ),
        ]);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: Text(widget.title,
              style: const TextStyle(
                  fontSize: Type.body, fontWeight: FontWeight.w600)),
        ),
        if (!nothing)
          IconButton(
            tooltip: tr(_table ? 'Show the chart' : 'Show as a table'),
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(() => _table = !_table),
            icon: Icon(
                _table ? Icons.bar_chart_rounded : Icons.table_rows_outlined,
                size: 19,
                color: p.muted),
          ),
      ]),
      if (nothing)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: Text(widget.empty,
              style: TextStyle(fontSize: Type.small, color: p.muted)),
        )
      else ...[
        SizedBox(
          height: 18,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
                at == null
                    ? ''
                    : stacked && shown.length > 1
                        ? '${widget.labels[at]}, ${widget.format(widget.series.fold(0.0, (a, s) => a + s.values[at]))}'
                        : widget.labels[at],
                style: const TextStyle(
                    fontSize: Type.small, fontWeight: FontWeight.w600)),
          ),
        ),
        const SizedBox(height: 4),
        if (_table)
          _rows(p, shown)
        else
          Semantics(
            label: '${tr(widget.title)}. ${[
              for (final s in shown) '${tr(s.name)} ${widget.format(sum(s))}'
            ].join(', ')}',
            excludeSemantics: true,
            child: LayoutBuilder(
              builder: (context, box) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => _point(d.localPosition, box.maxWidth),
                onHorizontalDragUpdate: (d) =>
                    _point(d.localPosition, box.maxWidth),
                child: CustomPaint(
                  size: Size(box.maxWidth, 150),
                  painter: _Painter(shown, n, widget.kind, at, p,
                      Directionality.of(context), widget.format),
                ),
              ),
            ),
          ),
        if (!_table) ...[
          const SizedBox(height: 5),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            for (final i in {0, if (n > 2) n ~/ 2, n - 1})
              // Three dates share one line, however large the letters are.
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(widget.labels[i],
                      style: TextStyle(fontSize: Type.caption, color: p.muted)),
                ),
              ),
          ]),
          // One series is named by the title.
          if (shown.length > 1 || at != null) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 14, runSpacing: 6, children: [
              for (final s in shown) key(s),
            ]),
          ],
        ],
      ],
    ]);
  }

  Widget _rows(BikePalette p, List<ChartSeries> shown) {
    final days = [
      for (var i = widget.labels.length - 1; i >= 0; i--)
        if (shown.any((s) => s.values[i] != 0)) i
    ];
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 260),
      child: ListView.separated(
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        itemCount: days.length,
        separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (_, k) {
          final i = days[k];
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                  child: Text(widget.labels[i],
                      style: TextStyle(fontSize: Type.small, color: p.muted))),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                for (final s in shown)
                  if (s.values[i] != 0)
                    Text(
                        shown.length > 1
                            ? '${tr(s.name)} ${widget.format(s.values[i])}'
                            : widget.format(s.values[i]),
                        style: const TextStyle(fontSize: Type.small)),
              ]),
            ]),
          );
        },
      ),
    );
  }
}

class _Painter extends CustomPainter {
  final List<ChartSeries> series;
  final int n;
  final ChartKind kind;
  final int? at;
  final BikePalette p;
  final TextDirection way;
  final String Function(double) format;
  _Painter(
      this.series, this.n, this.kind, this.at, this.p, this.way, this.format);

  /// A round number at or above [v].
  static double _round(double v) {
    if (v <= 0) return 1;
    final step = pow(10, (log(v) / ln10).floor()).toDouble();
    for (final m in [1, 2, 2.5, 5, 10]) {
      if (m * step >= v) return m * step;
    }
    return v;
  }

  @override
  void paint(Canvas canvas, Size size) {
    var top = 0.0, low = 0.0;
    for (var i = 0; i < n; i++) {
      if (kind == ChartKind.bars) {
        top = max(top, series.fold(0.0, (a, s) => a + max(0, s.values[i])));
      } else {
        for (final s in series) {
          top = max(top, s.values[i]);
          low = min(low, s.values[i]);
        }
      }
    }
    top = top > 0 ? _round(top) : 0;
    low = low < 0 ? -_round(-low) : 0;
    if (top == low) top = 1;
    double y(double v) => size.height * (top - v) / (top - low);

    final grid = Paint()
      ..color = p.separator
      ..strokeWidth = 1;
    for (final v in {top, (top + low) / 2, low, 0.0}) {
      canvas.drawLine(Offset(0, y(v)), Offset(size.width, y(v)), grid);
      final t = TextPainter(
          text: TextSpan(
              text: format(v),
              style: TextStyle(
                  fontFamily: BikeTheme.fontFamily,
                  fontFamilyFallback: BikeTheme.fontFamilyFallback,
                  fontSize: Type.tiny,
                  color: p.muted)),
          textDirection: way)
        ..layout();
      if (v == 0 && low == 0) continue;
      t.paint(canvas, Offset(2, min(y(v) + 2, size.height - t.height)));
    }

    final slot = size.width / n;
    if (at != null) {
      canvas.drawRect(Rect.fromLTWH(at! * slot, 0, max(slot, 2), size.height),
          Paint()..color = p.text.withValues(alpha: .07));
    }
    if (kind == ChartKind.bars) {
      final wide = min(26.0, max(1.5, slot * .72));
      for (var i = 0; i < n; i++) {
        var from = 0.0;
        final parts = [
          for (final s in series)
            if (s.values[i] > 0) s
        ];
        for (final (k, s) in parts.indexed) {
          final a = y(from), b = y(from += s.values[i]);
          final last = k == parts.length - 1;
          // A hair of the surface keeps the parts apart.
          final gap = last || a - b < 3 ? 0.0 : 1.5;
          canvas.drawRRect(
              RRect.fromRectAndCorners(
                  Rect.fromLTRB(slot * i + (slot - wide) / 2, b + gap,
                      slot * i + (slot + wide) / 2, max(a, b + gap + 1)),
                  topLeft: Radius.circular(last ? min(4, wide / 3) : 0),
                  topRight: Radius.circular(last ? min(4, wide / 3) : 0)),
              Paint()..color = s.color);
        }
      }
      return;
    }
    for (final s in series) {
      final line = Path();
      for (var i = 0; i < n; i++) {
        final o = Offset(slot * (i + .5), y(s.values[i]));
        i == 0 ? line.moveTo(o.dx, o.dy) : line.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(
          line,
          Paint()
            ..color = s.color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..strokeJoin = StrokeJoin.round);
      final dot = at ?? (n == 1 ? 0 : null);
      if (dot != null) {
        final o = Offset(slot * (dot + .5), y(s.values[dot]));
        canvas.drawCircle(o, 6, Paint()..color = p.surface);
        canvas.drawCircle(o, 4, Paint()..color = s.color);
      }
    }
  }

  @override
  bool shouldRepaint(_Painter old) =>
      old.series != series || old.at != at || old.p.isDark != p.isDark;
}
