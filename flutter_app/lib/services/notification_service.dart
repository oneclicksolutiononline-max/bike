import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;
import '../l10n/tongue.dart';
import 'reminders.dart';

/// Native Android notifications for due/overdue service & expiring RC/PUC/Insurance.
class NotificationService {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  /// Rises when the notification about alerts was tapped.
  static final tapped = ValueNotifier(0);

  /// The same for the one about the meter.
  static final meterTapped = ValueNotifier(0);

  static Future<void> init() async {
    if (_ready) return;
    const android = AndroidInitializationSettings('@drawable/ic_stat_bike');
    await _plugin.initialize(const InitializationSettings(android: android),
        onDidReceiveNotificationResponse: (r) {
      _opened(r.id);
    });
    _ready = true;
    // My Bike was opened by that tap.
    final by = await _plugin.getNotificationAppLaunchDetails();
    if (by?.didNotificationLaunchApp == true) {
      _opened(by?.notificationResponse?.id);
    }
  }

  static void _opened(int? id) {
    if ((id ?? 0) >= _meter) {
      meterTapped.value++;
    } else if (_ours(id)) {
      tapped.value++;
    }
  }

  static const _alerts = 1001;

  /// Reminders set for later have the numbers from here on.
  static const _later = 3000, _meter = 4000;
  static bool _ours(int? id) => id == _alerts || (id ?? 0) >= _later;

  static NotificationDetails get _look => NotificationDetails(
        android: AndroidNotificationDetails(
          'bike_alerts',
          tr('Bike Alerts'),
          channelDescription: tr('Service due and document expiry reminders'),
          importance: Importance.high,
          priority: Priority.high,
        ),
      );

  static const _kSet = 'mb_reminders';

  /// Hands the phone what to remind of while My Bike is closed. The phone keeps
  /// it over a restart. Nothing is done when nothing has changed.
  static Future<void> remind(List<Reminder> dates,
      {List<Reminder> meter = const []}) async {
    if (!_ready) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final all = [
        for (final (i, r) in dates.indexed) (id: _later + i, r: r),
        for (final (i, r) in meter.indexed) (id: _meter + i, r: r),
      ];
      final mark = sha256
          .convert(utf8.encode([
            for (final (id: _, :r) in all)
              '${r.at.millisecondsSinceEpoch} ${r.title} ${r.body}'
          ].join('\n')))
          .toString();
      if (prefs.getString(_kSet) == mark) return;
      await forgetReminders();
      for (final (:id, :r) in all) {
        await _plugin.zonedSchedule(
            id, r.title, r.body, tz.TZDateTime.from(r.at, tz.UTC), _look,
            // To the minute does not matter, and needs no permission.
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            uiLocalNotificationDateInterpretation:
                UILocalNotificationDateInterpretation.absoluteTime);
      }
      await prefs.setString(_kSet, mark);
    } catch (_) {
      // Tried again with the next answer from the server.
    }
  }

  /// For signing out: nothing about this person's vehicle appears any more.
  static Future<void> forgetReminders() async {
    if (!_ready) return;
    try {
      for (final p in await _plugin.pendingNotificationRequests()) {
        if (p.id >= _later) await _plugin.cancel(p.id);
      }
      await (await SharedPreferences.getInstance()).remove(_kSet);
    } catch (_) {}
  }

  /// Takes the notification away, and with it the dot on the app's icon.
  static Future<void> clearAlerts() async {
    if (_ready) await _plugin.cancel(_alerts);
  }

  /// Tells about [unread] alerts that need something soon.
  static Future<void> syncAlertSummary(List<Map> unread) async {
    if (!_ready) return;
    final urgent = unread
        .where((a) => a['severity'] == 'error' || a['severity'] == 'warning')
        .toList();
    if (urgent.isEmpty) return clearAlerts();
    final top = urgent.first;
    await _plugin.show(
      _alerts,
      tr(urgent.length == 1
          ? '1 bike alert needs attention'
          : '${urgent.length} bike alerts need attention'),
      '${tr('${top['title']}')} — ${tr('${top['subtitle']}')}',
      _look,
    );
  }
}
