import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

import '../db/app_database.dart';

class NotificationService {
  NotificationService();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  static const _channelId = 'iqube_service_reminders';
  static const _channelName = 'Service & EV Reminders';
  static const _channelDesc =
      'Notifications for TVS iQube service, tyre pressure, and insurance renewals';

  Future<void> init() async {
    if (_initialized) return;
    tz.initializeTimeZones();

    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettings = InitializationSettings(android: androidInit);
    await _plugin.initialize(settings: initSettings);
    _initialized = true;
  }

  Future<bool> areNotificationsEnabled() async {
    await init();
    if (!Platform.isAndroid) return true;
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    return await android?.areNotificationsEnabled() ?? true;
  }

  Future<bool> requestPermissions() async {
    await init();
    if (!Platform.isAndroid) return true;
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    final granted = await android?.requestNotificationsPermission() ?? true;
    await android?.requestExactAlarmsPermission();
    return granted;
  }

  int _notificationIdFor(String serviceId) {
    return serviceId.hashCode & 0x7fffffff;
  }

  Future<void> scheduleItem(ServiceItem item, {required int leadDays}) async {
    await init();
    final notifId = _notificationIdFor(item.id);
    await _plugin.cancel(id: notifId);

    if (item.deletedAt != null || item.doneAt != null || item.dueDate == null) {
      return;
    }

    final targetLocal = item.dueDate!.toLocal();
    final fireLocal = DateTime(
      targetLocal.year,
      targetLocal.month,
      targetLocal.day,
      9,
      0,
    ).subtract(Duration(days: leadDays));

    final now = DateTime.now();
    if (!fireLocal.isAfter(now)) {
      return;
    }

    final tzDate = tz.TZDateTime.from(fireLocal, tz.local);
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDesc,
        importance: Importance.high,
        priority: Priority.high,
      ),
    );

    final body = leadDays > 0
        ? '${item.title} is due in $leadDays days'
        : '${item.title} is due today';

    try {
      await _plugin.zonedSchedule(
        id: notifId,
        title: 'iQube Service Reminder',
        body: body,
        scheduledDate: tzDate,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      );
    } catch (_) {
      await _plugin.zonedSchedule(
        id: notifId,
        title: 'iQube Service Reminder',
        body: body,
        scheduledDate: tzDate,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }

  Future<void> rescheduleAll(
    List<ServiceItem> activeItems, {
    required int leadDays,
  }) async {
    await init();
    await _plugin.cancelAll();
    for (final item in activeItems) {
      await scheduleItem(item, leadDays: leadDays);
    }
  }

  Future<void> showInstantNotification({
    required int id,
    required String title,
    required String body,
  }) async {
    await init();
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'iqube_bt_automation',
        'Scooter Automation',
        channelDescription:
            'Ride start and auto-parking alerts triggered by scooter Bluetooth',
        importance: Importance.high,
        priority: Priority.high,
      ),
    );
    await _plugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: details,
    );
  }

  Future<void> scheduleChargingAlarm({
    required Duration delay,
    required int targetPercent,
  }) async {
    await init();
    final safeDelay = delay.inSeconds < 5 ? const Duration(seconds: 5) : delay;
    final scheduled = tz.TZDateTime.now(tz.local).add(safeDelay);
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        'iqube_charge_alarms',
        'Charging Alerts',
        channelDescription: 'Estimated 80% and 100% charge completion alerts',
        importance: Importance.high,
        priority: Priority.high,
      ),
    );
    try {
      await _plugin.zonedSchedule(
        id: 4400 + targetPercent,
        title: 'iQube ~ $targetPercent% Charged',
        body: 'Estimated $targetPercent% battery reached — check or unplug charger.',
        scheduledDate: scheduled,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      );
    } catch (_) {
      await _plugin.zonedSchedule(
        id: 4400 + targetPercent,
        title: 'iQube ~ $targetPercent% Charged',
        body: 'Estimated $targetPercent% battery reached — check or unplug charger.',
        scheduledDate: scheduled,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }
}
