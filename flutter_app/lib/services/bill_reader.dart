import 'dart:io';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import '../api_client.dart';
import 'ai_consent.dart';

typedef BillItem = ({String name, double qty, double rate});

/// What was read from a photo. Anything not clearly readable is null.
class BillRead {
  final String kind; // fuel | maintenance | expense
  final String? vendor;
  final DateTime? date;
  final double? litres;
  final double? rate;
  final double? amount;
  final double? labour;
  final double? discount;
  final List<BillItem> items;
  final String message;

  const BillRead({
    required this.kind,
    this.vendor,
    this.date,
    this.litres,
    this.rate,
    this.amount,
    this.labour,
    this.discount,
    this.items = const [],
    required this.message,
  });

  bool get foundSomething =>
      litres != null || rate != null || amount != null || items.isNotEmpty;
}

class BillReader {
  /// Reads a bill with Claude when the person allows it, otherwise on the
  /// phone.
  static Future<BillRead> read(File file, BikeApi api) async {
    final r = await AiConsent.get() == true
        ? await api.runCloudOcr(file, 'any_bill')
        : null;
    if (r != null && r.ok && r.data['data'] is Map) {
      return fromCloud(r.data['data'] as Map);
    }
    final onPhone = parseFuelText(await _textOf(file));
    if (onPhone != null) return onPhone;
    return BillRead(
      kind: 'fuel',
      message: r == null
          ? 'Photo attached, but it could not be read clearly.'
          : r.data['needs_claude_key'] == true
              ? 'Photo attached. Add a Claude key in Profile, API keys, to fill in any bill automatically.'
              : r.isOffline
                  ? 'Photo kept. You are offline, so fill in the values yourself.'
                  : 'Photo attached. ${r.error}',
    );
  }

  static BillRead fromCloud(Map d) {
    double? n(Object? v) => (v as num?)?.toDouble();
    final items = <BillItem>[
      for (final i in (d['items'] as List?) ?? const [])
        if ('${(i as Map)['item_name'] ?? ''}'.trim().isNotEmpty)
          (
            name: '${i['item_name']}'.trim(),
            qty: n(i['qty']) ?? 1,
            rate: n(i['unit_rate']) ?? 0
          )
    ];
    final date = DateTime.tryParse('${d['date'] ?? ''}');
    final read = BillRead(
      kind: '${d['kind'] ?? 'expense'}',
      vendor: d['vendor_name']?.toString(),
      // A misread year would hide the entry in another month.
      date: date != null &&
              date.isBefore(DateTime.now().add(const Duration(days: 1))) &&
              date.isAfter(DateTime.now().subtract(const Duration(days: 800)))
          ? date
          : null,
      litres: n(d['qty_l']),
      rate: n(d['rate']),
      amount: n(d['amount']),
      labour: n(d['labour']),
      discount: n(d['discount']),
      items: items,
      message: '',
    );
    return BillRead(
      kind: read.kind,
      vendor: read.vendor,
      date: read.date,
      litres: read.litres,
      rate: read.rate,
      amount: read.amount,
      labour: read.labour,
      discount: read.discount,
      items: read.items,
      message: read.foundSomething
          ? 'Filled in from the photo. Check it before saving.'
          : 'Photo attached, but it could not be read clearly.',
    );
  }

  static Future<String> _textOf(File file) async {
    try {
      final reader = TextRecognizer(script: TextRecognitionScript.latin);
      final text = await reader.processImage(InputImage.fromFile(file));
      await reader.close();
      return text.text;
    } catch (_) {
      return '';
    }
  }

  /// Finds litres, rate and amount in printed text. The three always multiply
  /// up, which tells them apart from every other number on a slip.
  static BillRead? parseFuelText(String text) {
    final numbers = RegExp(r'\d{1,6}(?:[.,]\d{1,3})?')
        .allMatches(text.replaceAll(RegExp(r'(?<=\d),(?=\d{3}\b)'), ''))
        .map((m) => double.parse(m[0]!.replaceAll(',', '.')))
        .where((n) => n > 0)
        .toSet()
        .toList();
    ({double l, double r, double a, double off})? best;
    for (final r in numbers.where((n) => n >= 70 && n <= 150)) {
      for (final l in numbers.where((n) => n >= 0.2 && n <= 40 && n != r)) {
        for (final a in numbers.where((n) => n >= 20)) {
          final off = (l * r - a).abs();
          // Displays round the amount to a rupee or the litres to 0.01.
          if (off <= 1.1 &&
              off / a < 0.012 &&
              (best == null || off < best.off)) {
            best = (l: l, r: r, a: a, off: off);
          }
        }
      }
    }
    if (best == null) return null;
    return BillRead(
        kind: 'fuel',
        litres: best.l,
        rate: best.r,
        amount: best.a,
        message: 'Filled in from the photo. Check it before saving.');
  }
}
