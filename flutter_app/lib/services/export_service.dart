import 'dart:io';
import 'package:excel/excel.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import '../utils.dart';

class ExportService {
  static Future<void> shareExcel(Map<String, dynamic> report, String bikeName) async {
    final wb = Excel.createExcel();
    wb.delete('Sheet1');

    final s = (report['summary'] as Map?) ?? {};
    final sumSheet = wb['Summary'];
    sumSheet.appendRow([TextCellValue('Field'), TextCellValue('Value')]);
    sumSheet.appendRow([TextCellValue('Bike'), TextCellValue(bikeName)]);
    sumSheet.appendRow([TextCellValue('Period'), TextCellValue('${report['from']} to ${report['to']}')]);
    sumSheet.appendRow([TextCellValue('Total Rides'), IntCellValue((s['total_rides'] as num? ?? 0).toInt())]);
    sumSheet.appendRow([TextCellValue('Total Distance (km)'), DoubleCellValue(((s['total_distance_m'] as num? ?? 0) / 1000.0))]);
    sumSheet.appendRow([TextCellValue('Unrecorded Gap (km)'), DoubleCellValue(((s['unrecorded_gap_m'] as num? ?? 0) / 1000.0))]);
    sumSheet.appendRow([TextCellValue('Total Fuel (L)'), DoubleCellValue(((s['total_fuel_ml'] as num? ?? 0) / 1000.0))]);
    sumSheet.appendRow([TextCellValue('Fuel Spend (INR)'), DoubleCellValue(((s['total_fuel_paise'] as num? ?? 0) / 100.0))]);
    sumSheet.appendRow([TextCellValue('Maintenance Spend (INR)'), DoubleCellValue(((s['total_maint_paise'] as num? ?? 0) / 100.0))]);
    sumSheet.appendRow([TextCellValue('Total Spend (INR)'), DoubleCellValue(((s['total_spend_paise'] as num? ?? 0) / 100.0))]);

    final dSheet = wb['Daily'];
    dSheet.appendRow([
      TextCellValue('Date'),
      TextCellValue('Rides'),
      TextCellValue('Distance km'),
      TextCellValue('Places'),
      TextCellValue('Fuel L'),
      TextCellValue('Fuel INR'),
      TextCellValue('Maint INR'),
    ]);
    for (final raw in (report['daily'] as List? ?? [])) {
      final d = raw as Map;
      dSheet.appendRow([
        TextCellValue('${d['date']}'),
        IntCellValue((d['rides'] as num? ?? 0).toInt()),
        DoubleCellValue((d['distance_m'] as num? ?? 0) / 1000.0),
        TextCellValue(((d['places'] as List?) ?? []).join(' -> ')),
        DoubleCellValue((d['fuel_ml'] as num? ?? 0) / 1000.0),
        DoubleCellValue((d['fuel_paise'] as num? ?? 0) / 100.0),
        DoubleCellValue((d['maint_paise'] as num? ?? 0) / 100.0),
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
        DoubleCellValue((f['odo_m'] as num? ?? 0) / 1000.0),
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
    final path = '${dir.path}/my-bike-${report['from']}-to-${report['to']}.xlsx';
    final file = File(path);
    await file.writeAsBytes(bytes, flush: true);
    await Share.shareXFiles([XFile(path)], text: 'My Bike Report — $bikeName');
  }

  static Future<void> printPdf(Map<String, dynamic> report, String bikeName) async {
    final doc = pw.Document();
    final s = (report['summary'] as Map?) ?? {};
    final daily = (report['daily'] as List?) ?? [];

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        build: (_) => [
          pw.Header(
            level: 0,
            child: pw.Text('My Bike Report — $bikeName', style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold)),
          ),
          pw.Text('Period: ${Fmt.date(report['from'])} to ${Fmt.date(report['to'])}'),
          pw.SizedBox(height: 12),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text('Distance: ${Fmt.km(s['total_distance_m'])} km'),
              pw.Text('Rides: ${s['total_rides']}'),
              pw.Text('Fuel: ${Fmt.litres(s['total_fuel_ml'])} L'),
              pw.Text('Total: ${Fmt.rsShort(s['total_spend_paise'])}'),
            ],
          ),
          pw.SizedBox(height: 14),
          pw.TableHelper.fromTextArray(
            headers: ['Date', 'Places', 'Distance (km)', 'Spend (INR)'],
            data: daily.map((raw) {
              final d = raw as Map;
              return [
                Fmt.date(d['date']?.toString()),
                ((d['places'] as List?) ?? []).join(' -> '),
                Fmt.km(d['distance_m']),
                (((d['fuel_paise'] as num? ?? 0) + (d['maint_paise'] as num? ?? 0)) / 100.0).toStringAsFixed(2),
              ];
            }).toList(),
          ),
        ],
      ),
    );
    await Printing.layoutPdf(onLayout: (_) async => doc.save());
  }
}
