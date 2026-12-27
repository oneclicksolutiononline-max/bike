import 'dart:io';
import 'dart:math';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../api_client.dart';
import '../l10n/tongue.dart';
import '../utils.dart';
import 'ai_consent.dart';
import 'reminders.dart';

/// What the meter of the vehicle says at the start and the end of a day.
class Meter {
  /// Further than this beyond the trips is asked about first, as on the server.
  static const muchM = 300000;

  static const _at = 'mb_meter_remind', nine = 21 * 60;

  /// When to remind in the evening, in minutes of the day; null for never.
  static Future<int?> remindAt() async {
    final m = (await SharedPreferences.getInstance()).getInt(_at) ?? nine;
    return m < 0 ? null : m;
  }

  static Future<void> setRemindAt(int? minutes) async =>
      (await SharedPreferences.getInstance()).setInt(_at, minutes ?? -1);

  /// The evenings of the next week on which the closing reading is due. Who
  /// has not read the meter for a week has stopped doing it.
  static List<Reminder> reminders(Map? meter, int? minutes, DateTime now) {
    final last = DateTime.tryParse('${(meter?['last'] as Map?)?['date']}');
    if (minutes == null || last == null || meter?['used'] != true)
      return const [];
    final until = last.add(const Duration(days: 8));
    return [
      for (var i = 0; i < 7; i++)
        if (DateTime(
                now.year, now.month, now.day + i, minutes ~/ 60, minutes % 60)
            case final at
            when at.isAfter(now) &&
                at.isBefore(until) &&
                !(i == 0 && meter?['close'] != null))
          (
            at: at,
            title: tr('Read the meter'),
            body: tr('Enter the closing reading of today.')
          )
    ];
  }

  /// A reading as it stands on a meter: whole kilometres without a point.
  static String text(num metres) {
    final km = metres / 1000;
    return km == km.roundToDouble() ? '${km.round()}' : km.toStringAsFixed(1);
  }

  /// The number in a photo of the meter: read with Claude when the person
  /// allows it, otherwise on the phone. [near] is where it should stand.
  static Future<({double? km, String message})> read(
      File file, BikeApi api, num? near) async {
    if (await AiConsent.get() == true) {
      final r = await api.runCloudOcr(file, 'meter').timeout(
          const Duration(seconds: 45),
          onTimeout: () => ApiResult(0, false, const {'offline': true}));
      final km = ((r.data['data'] as Map?)?['odo_km'] as num?)?.toDouble();
      if (r.ok && km != null && km > 0) {
        return (km: km, message: 'Read from the photo. Check the number.');
      }
    }
    final km = fromText(await _textOf(file), near);
    return (
      km: km,
      message: km != null
          ? 'Read from the photo. Check the number.'
          : 'The number could not be read. Type it yourself.'
    );
  }

  static Future<String> _textOf(File file) async {
    final reader = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      return (await reader.processImage(InputImage.fromFile(file))).text;
    } catch (_) {
      return '';
    } finally {
      await reader.close();
    }
  }

  /// Speed, clock and trip meter are numbers as well. With a place to look for
  /// it is the closest one there; without, only the single long one.
  static double? fromText(String text, num? near) {
    final all = {
      for (final m in RegExp(r'(?<![\d:.])\d{3,6}(?:\.\d)?(?![\d:])')
          .allMatches(text.replaceAll(RegExp(r'(?<=\d)[ ,](?=\d{3}\b)'), '')))
        double.parse(m[0]!)
    }.toList();
    if (near != null && near > 0) {
      final km = near / 1000;
      final close = all.where((v) => v >= km - 5 && v <= km + 300).toList()
        ..sort((a, b) => (a - km).abs().compareTo((b - km).abs()));
      return close.firstOrNull;
    }
    final long = all.where((v) => v >= 1000).toList();
    return long.length == 1 ? long.single : null;
  }

  /// Said about a stretch of time: null when meter and trips agree.
  static num missing(Map? r) => (r?['missing_m'] as num?) ?? 0;

  /// The day that is being closed. In the first hours of the night it is still
  /// the one before, when that has a start and no end.
  static String dayOf(Map? meter, String kind, DateTime now) {
    final before = Fmt.ymd(DateTime(now.year, now.month, now.day - 1));
    final last = meter?['last'] as Map?;
    return kind == 'close' &&
            now.hour < 4 &&
            last?['kind'] == 'start' &&
            last?['date'] == before
        ? before
        : Fmt.ymd(now);
  }

  /// What comes next: the start in the morning, the end after it. Who has not
  /// read it in the morning only closes in the evening.
  static String nextOf(Map? meter, DateTime now) {
    if (meter?['close'] != null || meter?['start'] != null) return 'close';
    if (dayOf(meter, 'close', now) != Fmt.ymd(now)) return 'close';
    return meter?['used'] == true && now.hour >= 17 ? 'close' : 'start';
  }

  /// In the morning until it was read, and again in the evening.
  static bool due(Map? meter, DateTime now) =>
      meter?['used'] == true &&
      meter?['close'] == null &&
      (meter?['start'] == null || now.hour >= 17);

  static int whole(num metres) => max(0, metres / 1000).floor();
}
