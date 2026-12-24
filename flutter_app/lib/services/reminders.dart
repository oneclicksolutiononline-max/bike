import '../l10n/tongue.dart';

/// One notice for later.
typedef Reminder = ({DateTime at, String title, String body});

/// What to remind of and when, from the dates the server knows. Papers take a
/// visit somewhere, so they come earlier than a service. All of one day is one
/// notice.
List<Reminder> remindersFrom(List upcoming, DateTime now) {
  final days = <DateTime, List<String>>{}, whose = <DateTime, Set<String>>{};
  final several =
      {for (final j in upcoming.whereType<Map>()) j['bike_name']}.length > 1;
  for (final j in upcoming.whereType<Map>()) {
    final due = DateTime.tryParse('${j['date']}');
    if (due == null) continue;
    final paper = j['kind'] == 'document', about = j['about'] == true;
    final what = '${j['title']}';
    for (final left in paper ? const [15, 7, 1, 0] : const [3, 0]) {
      // Said together with the day itself only when the day is certain.
      if (about && left == 0) continue;
      final at = DateTime(due.year, due.month, due.day - left, 9, 10);
      if (!at.isAfter(now)) continue;
      (whose[at] ??= {}).add('${j['bike_name']}');
      (days[at] ??= []).add(tr(about
          ? '$what is probably due soon'
          : switch ((paper, left)) {
              (true, 0) => '$what ends today',
              (true, 1) => '$what ends tomorrow',
              (true, _) => '$what ends in $left days',
              (_, 0) => '$what is due today',
              _ => '$what is due in $left days',
            }));
    }
  }
  final dates = days.keys.toList()..sort();
  return [
    // Android keeps a limited number of them for one app.
    for (final d in dates.take(60))
      (
        at: d,
        title: days[d]!.length == 1
            ? days[d]!.single
            : tr('${days[d]!.length} bike alerts need attention'),
        body: days[d]!.length == 1
            ? several
                ? whose[d]!.single
                : tr('Open My Bike to see it.')
            : days[d]!.join(', ')
      )
  ];
}
