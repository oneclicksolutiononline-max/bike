import 'dart:async';
import 'dart:io';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import '../api_client.dart';
import '../utils.dart';
import 'ai_consent.dart';

/// What was read from a paper. Anything not clearly readable is null.
class PaperRead {
  final String? type, title, number, vehicle, issuer;

  /// Days, as 2027-03-24.
  final String? issued, validFrom, expires;
  final double? cost;
  final String message;
  const PaperRead(
      {this.type,
      this.title,
      this.number,
      this.vehicle,
      this.issuer,
      this.issued,
      this.validFrom,
      this.expires,
      this.cost,
      this.message = ''});

  bool get foundSomething =>
      expires != null || number != null || issued != null || cost != null;
}

/// Reads the papers of a vehicle: with Claude when the person allows it,
/// otherwise what the phone itself can find in a photo.
class OcrService {
  static const _good = 'Filled in from the paper. Check it before saving.';

  static Future<PaperRead> scanDocument(File file, BikeApi api) async {
    final pdf = file.path.toLowerCase().endsWith('.pdf');
    ApiResult? r;
    if (await AiConsent.get() == true) {
      r = await api.runCloudOcr(file, 'document').timeout(
          const Duration(seconds: 60),
          onTimeout: () => ApiResult(0, false, const {'offline': true}));
      if (r.ok && r.data['data'] is Map) {
        final read = fromCloud(r.data['data'] as Map);
        if (read.foundSomething) return read;
      }
    }
    if (!pdf) {
      final read = fromText(await _textOf(file));
      if (read.foundSomething) return read;
    }
    return PaperRead(
        message: r == null
            ? pdf
                ? 'File attached. My Bike may not read it, so fill it in yourself.'
                : 'File attached, but it could not be read clearly. Fill it in yourself.'
            : r.ok
                ? 'File attached, but it could not be read clearly. Fill it in yourself.'
                : r.isOffline
                    ? 'File kept. The internet is too weak to read it, so fill it in yourself.'
                    : 'File attached. ${r.error}');
  }

  static String? _word(Object? v) {
    final t = '${v ?? ''}'.trim();
    return t.isEmpty || t == 'null' ? null : t;
  }

  static String? _day(Object? v) {
    final d = DateTime.tryParse(_word(v) ?? '');
    return d == null || d.year < 1990 || d.year > 2100 ? null : Fmt.ymd(d);
  }

  static PaperRead fromCloud(Map d) => PaperRead(
      type: _word(d['doc_type']),
      title: _word(d['title']),
      number: _word(d['doc_number']),
      vehicle: _word(d['vehicle_number']),
      issuer: _word(d['issuer']),
      issued: _day(d['issue_date']),
      validFrom: _day(d['valid_from']),
      expires: _day(d['expiry_date']),
      cost: (d['cost'] as num?)?.toDouble(),
      message: _good);

  static const _months = [
    'jan', 'feb', 'mar', 'apr', 'may', 'jun', //
    'jul', 'aug', 'sep', 'oct', 'nov', 'dec'
  ];

  /// The kind of paper by its own words, and the last day that is printed on
  /// it when there are several: until then it is valid.
  static PaperRead fromText(String text) {
    final low = text.toLowerCase();
    final type = low.contains('pollution') || low.contains('pucc')
        ? 'PUC'
        : low.contains('insurance') || low.contains('policy')
            ? 'INSURANCE'
            : RegExp(r'driving\s+licen[cs]e').hasMatch(low)
                ? 'LICENSE'
                : RegExp(r'registration\s+(certificate|date|no)|regn')
                        .hasMatch(low)
                    ? 'RC'
                    : null;
    final days = <DateTime>{};
    void add(int y, int m, int d) {
      final at = DateTime(y, m, d);
      if (at.month == m && at.day == d && y >= 1990 && y <= 2100) days.add(at);
    }

    for (final m
        in RegExp(r'\b(\d{1,2})[/.\- ](\d{1,2})[/.\- ](20\d{2}|19\d{2})\b')
            .allMatches(low)) {
      add(int.parse(m[3]!), int.parse(m[2]!), int.parse(m[1]!));
    }
    for (final m in RegExp(r'\b(20\d{2})-(\d{2})-(\d{2})\b').allMatches(low)) {
      add(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
    }
    for (final m
        in RegExp(r'\b(\d{1,2})[/.\- ]([a-z]{3})[a-z]*[/.\-, ]+(20\d{2})\b')
            .allMatches(low)) {
      final at = _months.indexOf(m[2]!);
      if (at >= 0) add(int.parse(m[3]!), at + 1, int.parse(m[1]!));
    }
    if (type == null || days.length < 2) return const PaperRead();
    final by = days.toList()..sort();
    return PaperRead(
        type: type,
        // The first day of an old registration is no day of issue.
        issued: type == 'PUC' ? Fmt.ymd(by[by.length - 2]) : null,
        expires: Fmt.ymd(by.last),
        message: _good);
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
}
