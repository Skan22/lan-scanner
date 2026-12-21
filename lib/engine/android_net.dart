import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

/// Calls into MainActivity.kt. Off Android (PC tests, browser) they do nothing.
class AndroidNet {
  static const _channel = MethodChannel('lan_scanner/android');

  static bool get isAndroid => !kIsWeb && Platform.isAndroid;

  /// The Wi-Fi address and prefix (e.g. 192.168.1.23 and 24), or null when Wi-Fi is not connected.
  static Future<({String ip, int prefix})?> wifi() async {
    final m = await _channel.invokeMapMethod<String, Object>('wifi');
    return m == null ? null : (ip: m['ip'] as String, prefix: m['prefix'] as int);
  }

  static Future<void> multicastLock(bool on) async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<void>('multicastLock', on);
    } on PlatformException {
      // No lock: mDNS/SSDP may get fewer answers, the scan still works.
    }
  }

  /// Location (to read the Wi-Fi name) and notifications. Denying is fine: the app still scans.
  static Future<void> requestPermissions() async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<void>('requestPermissions');
    } on PlatformException {
      // Ignore: without them we show "Wi-Fi" instead of the name and no alerts.
    }
  }
}
