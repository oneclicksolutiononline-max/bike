import 'package:intl/intl.dart';

class Fmt {
  static final _num1 = NumberFormat('#,##0.0', 'en_IN');
  static final _num2 = NumberFormat('#,##0.00', 'en_IN');
  static final _rs0 = NumberFormat('#,##0', 'en_IN');
  static final _dateFmt = DateFormat('d MMM yyyy');
  static final _timeFmt = DateFormat('h:mm a');

  static String km(num? meters) {
    if (meters == null) return '—';
    return _num1.format(meters / 1000.0);
  }

  static String litres(num? ml) {
    if (ml == null) return '—';
    return _num2.format(ml / 1000.0);
  }

  static String rs(num? paise) {
    if (paise == null) return '—';
    return '₹${_num2.format(paise / 100.0)}';
  }

  static String rsShort(num? paise) {
    if (paise == null) return '—';
    final v = paise / 100.0;
    return v % 1 == 0 ? '₹${_rs0.format(v)}' : '₹${_num2.format(v)}';
  }

  static String date(String? ymd) {
    if (ymd == null || ymd.isEmpty) return '—';
    final d = DateTime.tryParse(ymd);
    return d == null ? ymd : _dateFmt.format(d);
  }

  static String time(String? iso) {
    if (iso == null || iso.isEmpty) return 'No time';
    final d = DateTime.tryParse(iso)?.toLocal();
    return d == null ? 'No time' : _timeFmt.format(d);
  }

  static String todayYmd() => DateFormat('yyyy-MM-dd').format(DateTime.now());
  static String thisMonth() => DateFormat('yyyy-MM').format(DateTime.now());

  static String maskDoc(String? s) {
    if (s == null || s.isEmpty) return '—';
    if (s.length <= 4) return '••••';
    return '•••• ${s.substring(s.length - 4)}';
  }

  /// Extract likely odometer reading from raw on-device ML Kit OCR text.
  static double? extractOdoFromText(String raw) {
    final cleaned = raw
        .replaceAll(',', '')
        .replaceAll('O', '0')
        .replaceAll('o', '0');
    final matches = RegExp(r'\b\d{1,6}(?:\.\d)?\b').allMatches(cleaned);
    double? best;
    for (final m in matches) {
      final v = double.tryParse(m.group(0) ?? '');
      if (v == null || v <= 0) continue;
      if (best == null || v > best) best = v;
    }
    return best;
  }
}
