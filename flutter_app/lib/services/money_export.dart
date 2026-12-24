import 'dart:io';
import 'package:excel/excel.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import '../utils.dart';
import 'app_lock.dart';

/// The admin's month as a file. Estimates are always named as such.
abstract final class MoneyExport {
  static num _best(Map c) =>
      (c['confirmed'] as num) +
      (c['billed'] == true ? 0 : c['estimate'] as num);

  /// (what, estimated, confirmed, counted) for each service.
  static List<(String, num, num, num)> services(Map d) {
    final names = d['services'] as Map,
        by = (d['cost'] as Map)['services'] as Map;
    return [
      for (final e in by.entries)
        (
          '${names[e.key] ?? e.key}',
          (e.value as Map)['estimate'] as num,
          (e.value as Map)['confirmed'] as num,
          (e.value as Map)['best'] as num
        )
    ];
  }

  /// (day, income, given back, fees, costs, of that estimated) for each day.
  static List<(String, num, num, num, num, num)> days(Map d) => [
        for (final e in (d['days'] as Map).entries)
          if ('${e.key}'.compareTo('${d['today']}') <= 0)
            () {
              final v = e.value as Map;
              final s = (v['services'] as Map).values.cast<Map>();
              return (
                '${e.key}',
                v['revenue'] as num,
                v['refunds'] as num,
                v['fees'] as num,
                s.fold<num>(0, (a, c) => a + _best(c)),
                s.fold<num>(
                    0,
                    (a, c) =>
                        a + (c['billed'] == true ? 0 : c['estimate'] as num)),
              );
            }()
      ];

  static List<(String, String)> summary(Map d) {
    final c = d['cost'] as Map, i = d['income'] as Map, p = d['profit'] as Map;
    String rs(Object? v) => Fmt.rs(v as num?);
    return [
      ('Income', rs(i['revenue'])),
      ('Given back', rs(i['refunds'])),
      (
        (i['fees_estimate'] as num) > 0
            ? 'Payment fees (estimated)'
            : 'Payment fees',
        rs(i['fees'])
      ),
      ('Net income', rs(i['net'])),
      ('Costs confirmed by bills', rs(c['confirmed'])),
      ('Costs only estimated', rs(c['pending'])),
      ('Costs', rs(c['best'])),
      ('Profit (estimated)', rs(p['estimated'])),
      (
        'Profit (confirmed)',
        p['confirmed'] == null ? 'Not yet' : rs(p['confirmed'])
      ),
    ];
  }

  static Excel book(Map d, String title) {
    final x = Excel.createExcel();
    final first = x.getDefaultSheet()!;
    x.rename(first, 'Summary');
    TextCellValue t(String s) => TextCellValue(s);
    DoubleCellValue n(num paise) => DoubleCellValue(paise / 100);
    final s = x['Summary']
      ..appendRow([t('My Bike: income and costs')])
      ..appendRow([t('Days'), t('${d['from']}'), t('${d['to']}')])
      ..appendRow([]);
    for (final (a, b) in summary(d)) {
      s.appendRow([t(a), t(b)]);
    }
    final by = x['Services']
      ..appendRow([
        t('Service'),
        t('Estimated (INR)'),
        t('Confirmed (INR)'),
        t('Counted (INR)')
      ]);
    for (final (a, e, c, b) in services(d)) {
      by.appendRow([t(a), n(e), n(c), n(b)]);
    }
    final day = x['Days']
      ..appendRow([
        for (final h in [
          'Day',
          'Income (INR)',
          'Given back (INR)',
          'Payment fees (INR)',
          'Costs (INR)',
          'Of that estimated (INR)'
        ])
          t(h)
      ]);
    for (final (k, r, g, f, c, e) in days(d)) {
      day.appendRow([t(k), n(r), n(g), n(f), n(c), n(e)]);
    }
    final used = x['Usage']
      ..appendRow([
        for (final h in [
          'Service',
          'What',
          'Units',
          'Unit',
          'Estimated (INR)',
          'Price from',
          'Source'
        ])
          t(h)
      ]);
    for (final m in (d['metrics'] as List).cast<Map>()) {
      used.appendRow([
        t('${m['service']}'),
        t('${m['name']}'),
        DoubleCellValue((m['units'] as num).toDouble()),
        t('${m['unit']}'),
        n(m['paise'] as num),
        t('${(m['price'] as Map?)?['since'] ?? ''}'),
        t('${(m['price'] as Map?)?['source'] ?? ''}'),
      ]);
    }
    return x;
  }

  static Future<void> excel(Map d, String title) async {
    final bytes = book(d, title).encode();
    if (bytes == null) return;
    final f = File(
        '${(await getTemporaryDirectory()).path}/my-bike-money-${d['from']}-to-${d['to']}.xlsx');
    await f.writeAsBytes(bytes, flush: true);
    AppLock.excuseOnce();
    try {
      await Share.shareXFiles([XFile(f.path)]);
    } finally {
      await f.delete().catchError((_) => f);
    }
  }

  static Future<pw.Document> document(Map d, String title) async {
    // The PDF default font has no rupee sign.
    final font = pw.Font.ttf(await rootBundle.load('assets/fonts/Inter.ttf'));
    final doc =
        pw.Document(theme: pw.ThemeData.withFont(base: font, bold: font));
    final needs = ((d['cost'] as Map)['needs_rate'] as List).isNotEmpty;
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      build: (_) => [
        pw.Header(
            level: 0,
            child: pw.Text('My Bike: income and costs',
                style: const pw.TextStyle(fontSize: 20))),
        pw.Text('${Fmt.date('${d['from']}')} - ${Fmt.date('${d['to']}')}'),
        pw.Text(
            'Estimated amounts are counted by My Bike and are not a bill.${needs ? ' The dollar rate is missing, so costs in dollars are left out.' : ''}',
            style: const pw.TextStyle(fontSize: 9)),
        pw.SizedBox(height: 12),
        for (final (a, b) in summary(d))
          pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 2),
              child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [pw.Text(a), pw.Text(b)])),
        pw.SizedBox(height: 14),
        pw.TableHelper.fromTextArray(headers: [
          'Service',
          'Estimated',
          'Confirmed',
          'Counted'
        ], data: [
          for (final (a, e, c, b) in services(d))
            [a, Fmt.rs(e), Fmt.rs(c), Fmt.rs(b)]
        ]),
        pw.SizedBox(height: 14),
        pw.TableHelper.fromTextArray(
            headers: [
              'Day',
              'Income',
              'Given back',
              'Fees',
              'Costs',
              'Of that estimated'
            ],
            cellStyle: const pw.TextStyle(fontSize: 9),
            data: [
              for (final (k, r, g, f, c, e) in days(d))
                [
                  Fmt.date(k),
                  Fmt.rs(r),
                  Fmt.rs(g),
                  Fmt.rs(f),
                  Fmt.rs(c),
                  Fmt.rs(e)
                ]
            ]),
      ],
    ));
    return doc;
  }

  static Future<void> pdf(Map d, String title) async {
    final doc = await document(d, title);
    AppLock.excuseOnce();
    await Printing.layoutPdf(onLayout: (_) async => doc.save());
  }
}
