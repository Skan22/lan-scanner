import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../models/device.dart';

/// Shows the "new device on your network" alert on the phone.
class NotificationService {
  final _plugin = FlutterLocalNotificationsPlugin();

  Future<void> init() async {
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );
  }

  Future<void> notifyNewDevices(List<Device> devices) async {
    final title = devices.length == 1 ? 'New device on your network' : '${devices.length} new devices on your network';
    final body = devices.map((d) => '${d.name} (${d.ip})').join(', ');
    await _show(1, title, body);
  }

  /// Another phone found it: the hub told us over the WebSocket.
  Future<void> notifyFromHub(String title, String body) => _show(2, title, body);

  Future<void> _show(int id, String title, String body) async {
    await _plugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'new_devices',
          'New devices',
          channelDescription: 'Alert when an unknown device joins your Wi-Fi',
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
    );
  }
}
