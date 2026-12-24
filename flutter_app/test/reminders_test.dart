import 'package:flutter_test/flutter_test.dart';
import 'package:my_bike/services/reminders.dart';

void main() {
  Map<String, Object> due(String title, String date,
          {String kind = 'document',
          bool about = false,
          String bike = 'Shine'}) =>
      {
        'title': title,
        'date': date,
        'kind': kind,
        'about': about,
        'bike_name': bike
      };

  test('papers are said 15, 7 and 1 days before and on the day', () {
    final r = remindersFrom(
        [due('PUC certificate', '2027-01-20')], DateTime(2026, 12, 24, 12));
    expect([
      for (final x in r) x.at
    ], [
      DateTime(2027, 1, 5, 9, 10),
      DateTime(2027, 1, 13, 9, 10),
      DateTime(2027, 1, 19, 9, 10),
      DateTime(2027, 1, 20, 9, 10),
    ]);
    expect(r[0].title, 'PUC certificate ends in 15 days');
    expect(r[2].title, 'PUC certificate ends tomorrow');
    expect(r[3].title, 'PUC certificate ends today');
  });

  test('what is past is left out, and one day is one notice', () {
    final r = remindersFrom([
      due('PUC certificate', '2026-12-31'),
      due('Engine oil', '2026-12-27', kind: 'service', bike: 'Activa'),
      due('Broken', 'soon'),
    ], DateTime(2026, 12, 24, 8));
    // Seven days before the one and three before the other are the same day.
    expect(r.first.at, DateTime(2026, 12, 24, 9, 10));
    expect(r.first.title, '2 bike alerts need attention');
    expect(r.first.body,
        'PUC certificate ends in 7 days, Engine oil is due in 3 days');
    expect(r[1].title, 'Engine oil is due today');
    expect(r[1].body, 'Activa', reason: 'whose it is, with several vehicles');
    expect(
        remindersFrom([due('PUC certificate', '2026-12-31')],
            DateTime(2026, 12, 31, 9, 10)),
        isEmpty);
  });

  test('a day worked out from kilometres is only said to be near', () {
    final r = remindersFrom(
        [due('Engine oil', '2027-01-10', kind: 'service', about: true)],
        DateTime(2026, 12, 24));
    expect(r.single.at, DateTime(2027, 1, 7, 9, 10));
    expect(r.single.title, 'Engine oil is probably due soon');
  });
}
