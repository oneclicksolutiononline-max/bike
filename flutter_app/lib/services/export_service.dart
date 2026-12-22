import 'dart:io';
import 'package:excel/excel.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import '../utils.dart';

/// Privacy-safe A4 PDF & numeric Excel (.xlsx) ledger exporters.
/// Reconciles directly to the same Summary, Daily, Fuel, Paid Jobs, and Parts data.
/// Omits exact GPS coordinates, private document numbers, and photos by default.
class ExportService {
  static Future<void> shareExcel(Map<String, dynamic> report, String bikeName,
      {String lang = 'mr'}) async {
    final isMr = lang == 'mr';
    final wb = Excel.createExcel();
    wb.delete('Sheet1');

    final s = (report['summary'] as Map?) ?? {};
    final sumSheet = wb[isMr ? 'सारांश' : 'Summary'];
    sumSheet.appendRow([
      TextCellValue(isMr ? 'तपशील' : 'Field'),
      TextCellValue(isMr ? 'मूल्य' : 'Value')
    ]);
    sumSheet.appendRow(
        [TextCellValue(isMr ? 'बाईक' : 'Bike'), TextCellValue(bikeName)]);
    sumSheet.appendRow([
      TextCellValue(isMr ? 'कालावधी' : 'Period'),
      TextCellValue('${report['from']} - ${report['to']}')
    ]);
    sumSheet.appendRow([
      TextCellValue(isMr ? 'एकूण फेऱ्या' : 'Total Rides'),
      IntCellValue((s['total_rides'] as num? ?? 0).toInt())
    ]);
    sumSheet.appendRow([
      TextCellValue(isMr ? 'एकूण अंतर (km)' : 'Total Distance (km)'),
      DoubleCellValue((s['total_distance_m'] as num? ?? 0) / 1000.0)
    ]);
    sumSheet.appendRow([
      TextCellValue(isMr ? 'वैयक्तिक अंतर (km)' : 'Personal Distance (km)'),
      DoubleCellValue((s['personal_distance_m'] as num? ?? 0) / 1000.0)
    ]);
    sumSheet.appendRow([
      TextCellValue(isMr ? 'कामाचे अंतर (km)' : 'Work Distance (km)'),
      DoubleCellValue((s['work_distance_m'] as num? ?? 0) / 1000.0)
    ]);
    sumSheet.appendRow([
      TextCellValue(isMr ? 'नोंद नसलेला फरक (km)' : 'Unrecorded Gap (km)'),
      DoubleCellValue((s['unrecorded_gap_m'] as num? ?? 0) / 1000.0)
    ]);
    sumSheet.appendRow([
      TextCellValue(isMr ? 'अंदाजे इंधन वापर (L)' : 'Est. Fuel Used (L)'),
      DoubleCellValue((s['est_fuel_used_ml'] as num? ?? 0) / 1000.0)
    ]);
    sumSheet.appendRow([
      TextCellValue(isMr ? 'अंदाजे इंधन खर्च (₹)' : 'Est. Fuel Used (INR)'),
      DoubleCellValue((s['est_fuel_used_paise'] as num? ?? 0) / 100.0)
    ]);
    sumSheet.appendRow([
      TextCellValue(
          isMr ? 'प्रत्यक्ष भरलेले इंधन (L)' : 'Actual Fuel Purchased (L)'),
      DoubleCellValue((s['total_fuel_ml'] as num? ?? 0) / 1000.0)
    ]);
    sumSheet.appendRow([
      TextCellValue(
          isMr ? 'प्रत्यक्ष इंधन खर्च (₹)' : 'Actual Fuel Spend (INR)'),
      DoubleCellValue((s['total_fuel_paise'] as num? ?? 0) / 100.0)
    ]);
    sumSheet.appendRow([
      TextCellValue(isMr ? 'मेंटेनन्स खर्च (₹)' : 'Maintenance Spend (INR)'),
      DoubleCellValue((s['total_maint_paise'] as num? ?? 0) / 100.0)
    ]);
    sumSheet.appendRow([
      TextCellValue(isMr ? 'फेरी खर्च (₹)' : 'Ride Expenses (INR)'),
      DoubleCellValue((s['total_ride_exp_paise'] as num? ?? 0) / 100.0)
    ]);
    sumSheet.appendRow([
      TextCellValue(isMr ? 'एकूण खर्च (₹)' : 'Total Spend (INR)'),
      DoubleCellValue((s['total_spend_paise'] as num? ?? 0) / 100.0)
    ]);
    sumSheet.appendRow([
      TextCellValue(
          isMr ? 'एकूण काम उत्पन्न (₹)' : 'Gross Work Receipts (INR)'),
      DoubleCellValue((s['gross_receipts_paise'] as num? ?? 0) / 100.0)
    ]);
    sumSheet.appendRow([
      TextCellValue(isMr ? 'प्लॅटफॉर्म कपात (₹)' : 'Platform Deductions (INR)'),
      DoubleCellValue((s['deductions_paise'] as num? ?? 0) / 100.0)
    ]);
    sumSheet.appendRow([
      TextCellValue(isMr ? 'निव्वळ काम कमाई (₹)' : 'Net Work Earnings (INR)'),
      DoubleCellValue((s['net_earnings_paise'] as num? ?? 0) / 100.0)
    ]);

    final dSheet = wb[isMr ? 'दैनिक' : 'Daily'];
    dSheet.appendRow(isMr
        ? [
            TextCellValue('तारीख'),
            TextCellValue('फेऱ्या'),
            TextCellValue('अंतर km'),
            TextCellValue('वैयक्तिक km'),
            TextCellValue('काम km'),
            TextCellValue('इंधन L'),
            TextCellValue('इंधन ₹'),
            TextCellValue('मेंटेनन्स ₹'),
            TextCellValue('निव्वळ कमाई ₹'),
          ]
        : [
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

    final jSheet = wb[isMr ? 'भाड्याची कामे' : 'PaidJobs'];
    jSheet.appendRow(isMr
        ? [
            TextCellValue('तारीख'),
            TextCellValue('प्लॅटफॉर्म'),
            TextCellValue('काम km'),
            TextCellValue('भाड्याचे km'),
            TextCellValue('एकूण ₹'),
            TextCellValue('कपात ₹'),
            TextCellValue('अंदाजे इंधन ₹'),
            TextCellValue('थेट खर्च ₹'),
            TextCellValue('निव्वळ कमाई ₹'),
          ]
        : [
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

    final fSheet = wb[isMr ? 'इंधन' : 'Fuel'];
    fSheet.appendRow(isMr
        ? [
            TextCellValue('तारीख'),
            TextCellValue('ओडोमीटर km'),
            TextCellValue('लिटर'),
            TextCellValue('दर ₹'),
            TextCellValue('रक्कम ₹'),
            TextCellValue('फुल टँक'),
            TextCellValue('पंप'),
          ]
        : [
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
            : TextCellValue(isMr ? 'उपलब्ध नाही' : 'N/A'),
        DoubleCellValue((f['qty_ml'] as num? ?? 0) / 1000.0),
        DoubleCellValue((f['rate_paise'] as num? ?? 0) / 100.0),
        DoubleCellValue((f['amount_paise'] as num? ?? 0) / 100.0),
        TextCellValue(f['is_full_tank'] == 1
            ? (isMr ? 'होय' : 'Yes')
            : (isMr ? 'नाही' : 'No')),
        TextCellValue('${f['pump_name'] ?? ''}'),
      ]);
    }

    final pSheet = wb[isMr ? 'पार्ट्स' : 'Parts'];
    pSheet.appendRow(isMr
        ? [
            TextCellValue('तारीख'),
            TextCellValue('पार्ट / काम'),
            TextCellValue('संख्या'),
            TextCellValue('दर ₹'),
            TextCellValue('एकूण ₹'),
            TextCellValue('वॉरंटी शेवट'),
          ]
        : [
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
    await Share.shareXFiles([XFile(path)],
        text: isMr
            ? 'माझी बाईक अहवाल — $bikeName'
            : 'My Bike Report — $bikeName');
  }

  static Future<void> printPdf(Map<String, dynamic> report, String bikeName,
      {String lang = 'mr'}) async {
    var useMr = lang == 'mr';
    pw.Font? devFont;
    if (useMr) {
      try {
        devFont = await PdfGoogleFonts.notoSansDevanagariRegular();
      } catch (_) {
        // Offline fallback: built-in Helvetica lacks Devanagari glyphs, so avoid garbled boxes.
        useMr = false;
      }
    }
    final doc = pw.Document(
      theme: devFont != null
          ? pw.ThemeData.withFont(base: devFont, bold: devFont)
          : null,
    );
    final s = (report['summary'] as Map?) ?? {};
    final daily = (report['daily'] as List?) ?? [];

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        build: (_) => [
          pw.Header(
            level: 0,
            child: pw.Text(
                useMr
                    ? 'माझी बाईक अहवाल — $bikeName'
                    : 'My Bike Report — $bikeName',
                style:
                    pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold)),
          ),
          pw.Text(
              '${useMr ? 'कालावधी' : 'Period'}: ${Fmt.date(report['from']?.toString())} - ${Fmt.date(report['to']?.toString())}'),
          pw.Text(
              useMr
                  ? 'टीप: गोपनीयतेसाठी अचूक GPS निर्देशांक, कागदपत्र क्रमांक आणि फोटो यात जोडलेले नाहीत.'
                  : 'Note: Exact GPS coordinates, document numbers, and photos are omitted for privacy.',
              style: const pw.TextStyle(fontSize: 9)),
          pw.SizedBox(height: 12),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                  '${useMr ? 'अंतर' : 'Distance'}: ${Fmt.km(s['total_distance_m'])} km'),
              pw.Text(
                  '${useMr ? 'फेऱ्या' : 'Rides'}: ${s['total_rides'] ?? 0}'),
              pw.Text(
                  '${useMr ? 'इंधन' : 'Fuel'}: ${Fmt.litres(s['total_fuel_ml'])} L'),
              pw.Text(
                  '${useMr ? 'खर्च' : 'Spent'}: ${Fmt.rsShort(s['total_spend_paise'])}'),
            ],
          ),
          pw.SizedBox(height: 6),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                  '${useMr ? 'वैयक्तिक' : 'Personal'}: ${Fmt.km(s['personal_distance_m'])} km'),
              pw.Text(
                  '${useMr ? 'काम' : 'Work'}: ${Fmt.km(s['work_distance_m'])} km'),
              pw.Text(
                  '${useMr ? 'उत्पन्न' : 'Gross'}: ${Fmt.rsShort(s['gross_receipts_paise'])}'),
              pw.Text(
                  '${useMr ? 'निव्वळ कमाई' : 'Net Earn'}: ${Fmt.rsShort(s['net_earnings_paise'])}'),
            ],
          ),
          pw.SizedBox(height: 14),
          pw.TableHelper.fromTextArray(
            headers: useMr
                ? [
                    'तारीख',
                    'अंतर (km)',
                    'वैयक्तिक',
                    'काम',
                    'खर्च (INR)',
                    'निव्वळ कमाई'
                  ]
                : [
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
    await Printing.layoutPdf(onLayout: (_) async => doc.save());
  }
}
