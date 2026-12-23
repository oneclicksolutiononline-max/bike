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

/// Privacy-safe A4 PDF & numeric Excel (.xlsx) ledger exporters.
/// Reconciles directly to the same Summary, Daily, Fuel, Paid Jobs, and Parts data.
/// Omits exact GPS coordinates, private document numbers, and photos by default.
class ExportService {
  static Future<void> shareExcel(
      Map<String, dynamic> report, String bikeName) async {
    final wb = Excel.createExcel();
    wb.delete('Sheet1');

    final s = (report['summary'] as Map?) ?? {};
    final sumSheet = wb['Summary'];
    sumSheet.appendRow([TextCellValue('Field'), TextCellValue('Value')]);
    sumSheet.appendRow([TextCellValue('Bike'), TextCellValue(bikeName)]);
    sumSheet.appendRow([
      TextCellValue('Period'),
      TextCellValue('${report['from']} - ${report['to']}')
    ]);
    sumSheet.appendRow([
      TextCellValue('Total Rides'),
      IntCellValue((s['total_rides'] as num? ?? 0).toInt())
    ]);
    sumSheet.appendRow([
      TextCellValue('Total Distance (km)'),
      DoubleCellValue((s['total_distance_m'] as num? ?? 0) / 1000.0)
    ]);
    sumSheet.appendRow([
      TextCellValue('Personal Distance (km)'),
      DoubleCellValue((s['personal_distance_m'] as num? ?? 0) / 1000.0)
    ]);
    sumSheet.appendRow([
      TextCellValue('Work Distance (km)'),
      DoubleCellValue((s['work_distance_m'] as num? ?? 0) / 1000.0)
    ]);
    sumSheet.appendRow([
      TextCellValue('Unrecorded Gap (km)'),
      DoubleCellValue((s['unrecorded_gap_m'] as num? ?? 0) / 1000.0)
    ]);
    sumSheet.appendRow([
      TextCellValue('Est. Fuel Used (L)'),
      DoubleCellValue((s['est_fuel_used_ml'] as num? ?? 0) / 1000.0)
    ]);
    sumSheet.appendRow([
      TextCellValue('Est. Fuel Used (INR)'),
      DoubleCellValue((s['est_fuel_used_paise'] as num? ?? 0) / 100.0)
    ]);
    sumSheet.appendRow([
      TextCellValue('Actual Fuel Purchased (L)'),
      DoubleCellValue((s['total_fuel_ml'] as num? ?? 0) / 1000.0)
    ]);
    sumSheet.appendRow([
      TextCellValue('Actual Fuel Spend (INR)'),
      DoubleCellValue((s['total_fuel_paise'] as num? ?? 0) / 100.0)
    ]);
    sumSheet.appendRow([
      TextCellValue('Maintenance Spend (INR)'),
      DoubleCellValue((s['total_maint_paise'] as num? ?? 0) / 100.0)
    ]);
    sumSheet.appendRow([
      TextCellValue('Ride Expenses (INR)'),
      DoubleCellValue((s['total_ride_exp_paise'] as num? ?? 0) / 100.0)
    ]);
    sumSheet.appendRow([
      TextCellValue('Total Spend (INR)'),
      DoubleCellValue((s['total_spend_paise'] as num? ?? 0) / 100.0)
    ]);
    sumSheet.appendRow([
      TextCellValue('Gross Work Receipts (INR)'),
      DoubleCellValue((s['gross_receipts_paise'] as num? ?? 0) / 100.0)
    ]);
    sumSheet.appendRow([
      TextCellValue('Platform Deductions (INR)'),
      DoubleCellValue((s['deductions_paise'] as num? ?? 0) / 100.0)
    ]);
    sumSheet.appendRow([
      TextCellValue('Net Work Earnings (INR)'),
      DoubleCellValue((s['net_earnings_paise'] as num? ?? 0) / 100.0)
    ]);

    final dSheet = wb['Daily'];
    dSheet.appendRow([
      TextCellValue('Date'),
      TextCellValue('Rides'),
      TextCellValue('Distance km'),
      TextCellValue('Personal km'),
      TextCellValue('Work km'),
      TextCellValue('Fuel L'),
      TextCellValue('Fuel INR'),
      TextCellValue('Maint INR'),
      TextCellValue('Net Earnings INR'),
    ]);
    for (final raw in (report['daily'] as List? ?? [])) {
      final d = raw as Map;
      dSheet.appendRow([
        TextCellValue('${d['date']}'),
        IntCellValue((d['rides'] as num? ?? 0).toInt()),
        DoubleCellValue((d['distance_m'] as num? ?? 0) / 1000.0),
        DoubleCellValue((d['personal_m'] as num? ?? 0) / 1000.0),
        DoubleCellValue((d['work_m'] as num? ?? 0) / 1000.0),
        DoubleCellValue((d['fuel_ml'] as num? ?? 0) / 1000.0),
        DoubleCellValue((d['fuel_paise'] as num? ?? 0) / 100.0),
        DoubleCellValue((d['maint_paise'] as num? ?? 0) / 100.0),
        DoubleCellValue((d['net_earnings_paise'] as num? ?? 0) / 100.0),
      ]);
    }

    final jSheet = wb['PaidJobs'];
    jSheet.appendRow([
      TextCellValue('Date'),
      TextCellValue('Platform'),
      TextCellValue('Work km'),
      TextCellValue('Paid km'),
      TextCellValue('Gross INR'),
      TextCellValue('Deductions INR'),
      TextCellValue('Est Fuel INR'),
      TextCellValue('Direct Costs INR'),
      TextCellValue('Net Earnings INR'),
    ]);
    for (final raw in (report['jobs'] as List? ?? [])) {
      final j = raw as Map;
      final workM = (j['pickup_m'] as num? ?? 0) +
          (j['paid_m'] as num? ?? 0) +
          (j['empty_return_m'] as num? ?? 0);
      final directP = (j['tolls_paise'] as num? ?? 0) +
          (j['parking_paise'] as num? ?? 0) +
          (j['other_cost_paise'] as num? ?? 0);
      jSheet.appendRow([
        TextCellValue('${j['business_date']}'),
        TextCellValue('${j['platform'] ?? 'rapido'}'),
        DoubleCellValue(workM / 1000.0),
        DoubleCellValue((j['paid_m'] as num? ?? 0) / 1000.0),
        DoubleCellValue((j['gross_fare_paise'] as num? ?? 0) / 100.0),
        DoubleCellValue((j['deductions_paise'] as num? ?? 0) / 100.0),
        DoubleCellValue((j['est_fuel_cost_paise'] as num? ?? 0) / 100.0),
        DoubleCellValue(directP / 100.0),
        DoubleCellValue((j['net_earnings_paise'] as num? ?? 0) / 100.0),
      ]);
    }

    final fSheet = wb['Fuel'];
    fSheet.appendRow([
      TextCellValue('Date'),
      TextCellValue('Odo km'),
      TextCellValue('Qty L'),
      TextCellValue('Rate INR'),
      TextCellValue('Amount INR'),
      TextCellValue('Full Tank'),
      TextCellValue('Pump'),
    ]);
    for (final raw in (report['fuel_logs'] as List? ?? [])) {
      final f = raw as Map;
      fSheet.appendRow([
        TextCellValue('${f['business_date']}'),
        f['odo_m'] != null
            ? DoubleCellValue((f['odo_m'] as num) / 1000.0)
            : TextCellValue('N/A'),
        DoubleCellValue((f['qty_ml'] as num? ?? 0) / 1000.0),
        DoubleCellValue((f['rate_paise'] as num? ?? 0) / 100.0),
        DoubleCellValue((f['amount_paise'] as num? ?? 0) / 100.0),
        TextCellValue(f['is_full_tank'] == 1 ? 'Yes' : 'No'),
        TextCellValue('${f['pump_name'] ?? ''}'),
      ]);
    }

    final pSheet = wb['Parts'];
    pSheet.appendRow([
      TextCellValue('Date'),
      TextCellValue('Item'),
      TextCellValue('Qty'),
      TextCellValue('Rate INR'),
      TextCellValue('Total INR'),
      TextCellValue('Warranty End'),
    ]);
    for (final raw in (report['maintenance_items'] as List? ?? [])) {
      final m = raw as Map;
      pSheet.appendRow([
        TextCellValue('${m['business_date']}'),
        TextCellValue('${m['item_name']}'),
        DoubleCellValue((m['qty'] as num? ?? 1).toDouble()),
        DoubleCellValue((m['unit_rate_paise'] as num? ?? 0) / 100.0),
        DoubleCellValue((m['line_total_paise'] as num? ?? 0) / 100.0),
        TextCellValue('${m['warranty_end_date'] ?? ''}'),
      ]);
    }

    final bytes = wb.encode();
    if (bytes == null) return;
    final dir = await getTemporaryDirectory();
    final path =
        '${dir.path}/my-bike-${report['from']}-to-${report['to']}.xlsx';
    final file = File(path);
    await file.writeAsBytes(bytes, flush: true);
    AppLock.excuseOnce();
    await Share.shareXFiles([XFile(path)], text: 'My Bike Report — $bikeName');
  }

  /// A receipt for one payment, with what was really paid.
  static Future<pw.Document> receipt(Map<String, dynamic> x,
      {required String plan}) async {
    final font = pw.Font.ttf(await rootBundle.load('assets/fonts/Inter.ttf'));
    final doc =
        pw.Document(theme: pw.ThemeData.withFont(base: font, bold: font));
    final back = (x['refunded_paise'] as num?) ?? 0;
    final at = DateTime.tryParse('${x['paid_at']}')?.toLocal();
    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat.a5,
      build: (_) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text('My Bike', style: const pw.TextStyle(fontSize: 22)),
          pw.Text('Receipt ${x['receipt_no']}'),
          if (x['mode'] == 'sandbox')
            pw.Text('TEST. No money was taken.',
                style: const pw.TextStyle(color: PdfColors.red)),
          pw.SizedBox(height: 20),
          for (final (a, b) in [
            ('Plan', plan),
            ('Paid on', at == null ? '' : Fmt.date(Fmt.ymd(at))),
            ('Paid by', 'UPI AutoPay'),
            ('Payment number', '${x['id']}'),
            ('Amount', Fmt.rs(x['amount_paise'] as num)),
            if (back > 0) ('Given back', Fmt.rs(back)),
          ])
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 4),
              child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [pw.Text(a), pw.Text(b)]),
            ),
        ],
      ),
    ));
    return doc;
  }

  static Future<void> shareReceipt(Map<String, dynamic> x,
      {required String plan}) async {
    final doc = await receipt(x, plan: plan);
    AppLock.excuseOnce();
    await Printing.sharePdf(
        bytes: await doc.save(),
        filename: 'my-bike-receipt-${x['receipt_no']}.pdf');
  }

  static Future<void> printPdf(
      Map<String, dynamic> report, String bikeName) async {
    final doc = await buildPdf(report, bikeName);
    AppLock.excuseOnce();
    await Printing.layoutPdf(onLayout: (_) async => doc.save());
  }

  static Future<pw.Document> buildPdf(
      Map<String, dynamic> report, String bikeName) async {
    // The PDF default font has no rupee sign.
    final font = pw.Font.ttf(await rootBundle.load('assets/fonts/Inter.ttf'));
    final doc =
        pw.Document(theme: pw.ThemeData.withFont(base: font, bold: font));
    final s = (report['summary'] as Map?) ?? {};
    final daily = (report['daily'] as List?) ?? [];

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        build: (_) => [
          pw.Header(
            level: 0,
            child: pw.Text('My Bike Report — $bikeName',
                style:
                    pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold)),
          ),
          pw.Text(
              'Period: ${Fmt.date(report['from']?.toString())} - ${Fmt.date(report['to']?.toString())}'),
          pw.Text(
              'Note: Exact GPS coordinates, document numbers, and photos are omitted for privacy.',
              style: const pw.TextStyle(fontSize: 9)),
          pw.SizedBox(height: 12),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text('Distance: ${Fmt.km(s['total_distance_m'])} km'),
              pw.Text('Rides: ${s['total_rides'] ?? 0}'),
              pw.Text('Fuel: ${Fmt.litres(s['total_fuel_ml'])} L'),
              pw.Text('Spent: ${Fmt.rsShort(s['total_spend_paise'])}'),
            ],
          ),
          pw.SizedBox(height: 6),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text('Personal: ${Fmt.km(s['personal_distance_m'])} km'),
              pw.Text('Work: ${Fmt.km(s['work_distance_m'])} km'),
              pw.Text('Gross: ${Fmt.rsShort(s['gross_receipts_paise'])}'),
              pw.Text('Net Earn: ${Fmt.rsShort(s['net_earnings_paise'])}'),
            ],
          ),
          pw.SizedBox(height: 14),
          pw.TableHelper.fromTextArray(
            headers: [
              'Date',
              'Distance (km)',
              'Personal',
              'Work',
              'Spend (INR)',
              'Net Earn (INR)'
            ],
            data: daily.map((raw) {
              final d = raw as Map;
              final spend = ((d['fuel_paise'] as num? ?? 0) +
                      (d['maint_paise'] as num? ?? 0) +
                      (d['ride_exp_paise'] as num? ?? 0)) /
                  100.0;
              return [
                Fmt.date(d['date']?.toString()),
                Fmt.km(d['distance_m']),
                Fmt.km(d['personal_m']),
                Fmt.km(d['work_m']),
                spend.toStringAsFixed(2),
                ((d['net_earnings_paise'] as num? ?? 0) / 100.0)
                    .toStringAsFixed(2),
              ];
            }).toList(),
          ),
        ],
      ),
    );
    return doc;
  }
}
