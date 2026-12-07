import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:flutter_timezone/flutter_timezone.dart';

/// Локальные напоминания по заметкам (без серверных push).
final FlutterLocalNotificationsPlugin localNotifications = FlutterLocalNotificationsPlugin();

bool _notificationsReady = false;

Future<void> initLocalNotifications() async {
  if (_notificationsReady) return;
  try {
    tzdata.initializeTimeZones();
    final name = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(name));

    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const ios = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );

    await localNotifications.initialize(
      const InitializationSettings(android: android, iOS: ios),
    );

    final androidPlugin = localNotifications.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    await androidPlugin?.requestNotificationsPermission();

    _notificationsReady = true;
  } catch (e) {
    debugPrint('Local notifications init failed: $e');
  }
}

int noteNotificationId(String noteId) {
  // Стабильный int из id заметки.
  var h = 0;
  for (final c in noteId.codeUnits) {
    h = 0x1fffffff & (h + c);
    h = 0x1fffffff & (h + ((0x0007ffff & h) << 10));
    h ^= h >> 6;
  }
  h = 0x1fffffff & (h + ((0x03ffffff & h) << 3));
  h ^= h >> 11;
  return (h % 2000000000).abs();
}

Future<void> scheduleNoteReminder({
  required String noteId,
  required String title,
  required String body,
  required DateTime when,
}) async {
  if (!_notificationsReady) await initLocalNotifications();
  if (!_notificationsReady) return;

  final id = noteNotificationId(noteId);
  if (when.isBefore(DateTime.now())) return;

  try {
    await localNotifications.zonedSchedule(
      id,
      title.trim().isEmpty ? 'Напоминание' : title.trim(),
      body.trim().isEmpty ? 'Открой заметку в LEVELUP' : (body.length > 120 ? '${body.substring(0, 120)}…' : body),
      tz.TZDateTime.from(when, tz.local),
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'notes_reminders',
          'Напоминания по заметкам',
          channelDescription: 'Напоминания, привязанные к заметкам',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
      ),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
      payload: 'note:$noteId',
    );
  } catch (e) {
    debugPrint('scheduleNoteReminder failed: $e');
  }
}

Future<void> cancelNoteReminder(String noteId) async {
  if (!_notificationsReady) return;
  try {
    await localNotifications.cancel(noteNotificationId(noteId));
  } catch (e) {
    debugPrint('cancelNoteReminder failed: $e');
  }
}
