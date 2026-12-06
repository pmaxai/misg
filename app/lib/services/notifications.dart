import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// A local notification to show at a set time.
class PlannedNotification {
  const PlannedNotification({required this.id, required this.at, required this.title, required this.body});

  final int id;
  final DateTime at;
  final String title;
  final String body;
}

/// Local notifications for finished timers (PRG-07, PRG-08). No server involved.
abstract interface class NotificationService {
  Future<void> init();

  Future<bool> requestPermission();

  /// Replaces every scheduled notification with [planned].
  Future<void> replaceAll(List<PlannedNotification> planned);
}

/// Does nothing; used in tests and where notifications are not supported.
class NoNotifications implements NotificationService {
  const NoNotifications();

  @override
  Future<void> init() async {}

  @override
  Future<bool> requestPermission() async => false;

  @override
  Future<void> replaceAll(List<PlannedNotification> planned) async {}
}

/// iOS, iPadOS and macOS notifications through flutter_local_notifications.
class LocalNotificationService implements NotificationService {
  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  /// iOS keeps at most 64 pending notifications per app.
  static const int maxPending = 48;

  @override
  Future<void> init() async {
    tzdata.initializeTimeZones();
    const darwin = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    await _plugin.initialize(const InitializationSettings(iOS: darwin, macOS: darwin));
    _ready = true;
  }

  @override
  Future<bool> requestPermission() async {
    if (!_ready) {
      return false;
    }
    final ios = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    final mac = _plugin.resolvePlatformSpecificImplementation<MacOSFlutterLocalNotificationsPlugin>();
    final granted = await ios?.requestPermissions(alert: true, sound: true) ??
        await mac?.requestPermissions(alert: true, sound: true);
    return granted ?? false;
  }

  @override
  Future<void> replaceAll(List<PlannedNotification> planned) async {
    if (!_ready) {
      return;
    }
    await _plugin.cancelAll();
    const details = NotificationDetails(iOS: DarwinNotificationDetails(), macOS: DarwinNotificationDetails());
    final now = DateTime.now();
    for (final n in planned.take(maxPending)) {
      if (!n.at.isAfter(now)) {
        continue;
      }
      await _plugin.zonedSchedule(
        n.id,
        n.title,
        n.body,
        tz.TZDateTime.from(n.at.toUtc(), tz.UTC),
        details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }
}
