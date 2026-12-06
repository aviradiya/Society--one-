import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/services.dart';

import 'api.dart';

/// Registers this phone for push notifications (visitor at gate, notices, bills...).
class Push {
  static String? _token;
  static StreamSubscription<String>? _refresh;

  static Future<void> register(bool isGuard) async {
    try {
      final messaging = FirebaseMessaging.instance;
      final settings = await messaging.requestPermission();
      if (settings.authorizationStatus == AuthorizationStatus.denied) return;
      _token = await messaging.getToken().timeout(const Duration(seconds: 30));
      if (_token == null) return;
      await Api.instance.post('/me/devices', {'platform': 'android', 'fcmToken': _token});
      // One listener only, however often the society is (re)loaded.
      await _refresh?.cancel();
      _refresh = messaging.onTokenRefresh.listen((t) {
        _token = t;
        Api.instance.post('/me/devices', {'platform': 'android', 'fcmToken': t}).catchError((_) => null);
      });
    } catch (_) {
      // Notifications are optional; the app works without them.
    }
  }

  static const _alert = MethodChannel('society_one/alert');

  /// Plays the phone's notification sound. Used when a visitor message arrives while the app is
  /// open: Android then shows no notification, so without this it would be silent.
  static Future<void> ring() async {
    try {
      await _alert.invokeMethod('ring');
    } catch (_) {}
  }

  static Future<void> unregister() async {
    final token = _token;
    if (token == null) return;
    try {
      await Api.instance.post('/me/devices/unregister', {'fcmToken': token});
    } catch (_) {}
    _token = null;
  }
}
