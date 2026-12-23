import 'package:intl/intl.dart';
import '../l10n/strings.dart';
import '../l10n/tongue.dart';

class Fmt {
  static final _num1 = NumberFormat('#,##0.0', 'en_IN');
  static final _num2 = NumberFormat('#,##0.00', 'en_IN');
  static final _rs0 = NumberFormat('#,##0', 'en_IN');

  /// "AM" and "PM" are understood in every language of the app.
  static final _timeFmt = DateFormat('h:mm a', 'en_US');

  /// Made again for each language.
  static DateFormat get _dateFmt => DateFormat('d MMM yyyy');
  static DateFormat get _monthFull => DateFormat('MMMM yyyy');

  static String km(num? meters) {
    if (meters == null) return '—';
    return _num1.format(meters / 1000.0);
  }

  static String km2(num? meters) {
    if (meters == null) return '—';
    return _num2.format(meters / 1000.0);
  }

  static String litres(num? ml) {
    if (ml == null) return '—';
    return _num2.format(ml / 1000.0);
  }

  static String litresShort(num? ml) {
    if (ml == null) return '—';
    final l = ml / 1000.0;
    return l % 1 == 0 ? l.toStringAsFixed(0) : l.toStringAsFixed(1);
  }

  static String rs(num? paise) {
    if (paise == null) return '—';
    return '${_sign(paise)}₹${_num2.format(paise.abs() / 100.0)}';
  }

  static String _sign(num v) => v < 0 ? '−' : '';

  static String rsShort(num? paise) {
    if (paise == null) return '—';
    final v = paise.abs() / 100.0;
    return '${_sign(paise)}₹${(v % 1 == 0 ? _rs0 : _num2).format(v)}';
  }

  /// 12,34,567 as it is, and from ten million on in short.
  static String count(num v) => v.abs() >= 1e7
      ? NumberFormat.compact(locale: 'en_US').format(v)
      : NumberFormat('#,##0', 'en_IN').format(v);

  /// Rounded to whole rupees, for headline figures.
  static String rsWhole(num? paise) {
    if (paise == null) return '—';
    final v = (paise / 100).round();
    return '${_sign(v)}₹${_rs0.format(v.abs())}';
  }

  static String date(String? ymd) {
    if (ymd == null || ymd.isEmpty) return '—';
    final d = DateTime.tryParse(ymd);
    return d == null ? ymd : _dateFmt.format(d);
  }

  static String time(String? iso) {
    if (iso == null || iso.isEmpty) return '—';
    final d = DateTime.tryParse(iso)?.toLocal();
    return d == null ? '—' : _timeFmt.format(d);
  }

  /// "24 Dec, 2:30 PM"
  static String moment(String? iso) {
    final d = DateTime.tryParse(iso ?? '')?.toLocal();
    return d == null ? '—' : '${dayMonth(d)}, ${_timeFmt.format(d)}';
  }

  /// Who rode a lent vehicle, in their own spelling.
  static String rider(Object? name) =>
      name == 'Someone else' ? 'Someone else' : own('${name ?? ''}');

  static String todayRelativeTime(String? iso) {
    if (iso == null || iso.isEmpty) return 'No verified reading';
    final d = DateTime.tryParse(iso)?.toLocal();
    if (d == null) return 'No verified reading';
    final now = DateTime.now();
    final sameDay =
        d.year == now.year && d.month == now.month && d.day == now.day;
    return sameDay
        ? 'Today, ${_timeFmt.format(d)}'
        : '${DateFormat('d MMM').format(d)}, ${_timeFmt.format(d)}';
  }

  static String duration(int? seconds) {
    if (seconds == null || seconds < 0) return '—';
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    final s = seconds % 60;
    if (h > 0) return '${h}h ${m.toString().padLeft(2, '0')}m';
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  static String elapsedMinutes(String? startIso) {
    if (startIso == null) return '0';
    final d = DateTime.tryParse(startIso)?.toLocal();
    if (d == null) return '0';
    final mins = DateTime.now().difference(d).inMinutes;
    return mins < 0 ? '0' : '$mins';
  }

  static String monthTitle(String ym) {
    final d = DateTime.tryParse('$ym-01');
    return d == null ? ym : _monthFull.format(d);
  }

  static String shiftMonth(String ym, int delta) {
    final parts = ym.split('-');
    if (parts.length != 2) return ym;
    final d = DateTime(int.parse(parts[0]), int.parse(parts[1]) + delta, 1);
    return DateFormat('yyyy-MM', 'en_US').format(d);
  }

  static String todayYmd() =>
      DateFormat('yyyy-MM-dd', 'en_US').format(DateTime.now());
  static String ymd(DateTime d) => DateFormat('yyyy-MM-dd', 'en_US').format(d);
  static String dayMonth(DateTime d) => DateFormat('d MMM').format(d);
  static String clock(DateTime d) => _timeFmt.format(d);

  /// "Today", "Yesterday" or the date.
  static String dayTitle(String? ymdStr) {
    final now = DateTime.now();
    if (ymdStr == ymd(now)) return 'Today';
    if (ymdStr == ymd(DateTime(now.year, now.month, now.day - 1))) {
      return 'Yesterday';
    }
    return date(ymdStr);
  }

  static String purpose(Object? p) => switch (p?.toString()) {
        'rapido' => 'Rapido',
        'other_work' => 'Other work',
        _ => 'Personal',
      };

  static String distanceSource(Object? s) => switch (s?.toString()) {
        'gps' => 'GPS',
        'manual_review' => 'Entered by hand',
        null || '' || 'odo' => 'Odometer',
        final other => capitalize(other),
      };

  static String capitalize(Object? v) {
    final t = '${v ?? ''}'.replaceAll('_', ' ').trim();
    return t.isEmpty ? t : t[0].toUpperCase() + t.substring(1);
  }

  static String trip(Map ride) =>
      ride['trip_no'] == null ? 'Trip' : 'Trip ${ride['trip_no']}';

  /// "Baner → Wakad", or null when neither end is known.
  static String? route(Map ride) {
    final ends = [ride['start_place'], ride['end_place']]
        .map((x) => '${x ?? ''}'.trim())
        .where((x) => x.isNotEmpty);
    return ends.isEmpty ? null : ends.join(' → ');
  }

  /// "9:10 AM – 9:57 AM", or just the start while a trip is open.
  static String timeSpan(Object? from, Object? to) => [from, to]
      .whereType<String>()
      .where((x) => x.isNotEmpty)
      .map(time)
      .join(' – ');

  static String thisMonth() =>
      DateFormat('yyyy-MM', 'en_US').format(DateTime.now());

  static String maskDoc(String? s) {
    if (s == null || s.isEmpty) return '—';
    if (s.length <= 4) return '••••';
    return '•••• ${s.substring(s.length - 4)}';
  }

  static String bytesHuman(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    final mb = bytes / (1024 * 1024);
    return mb < 1024
        ? '${mb.toStringAsFixed(1)} MB'
        : '${(mb / 1024).toStringAsFixed(1)} GB';
  }

  static double? extractOdoFromText(String raw) {
    final cleaned = AppStrings.normalizeDigits(raw)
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
