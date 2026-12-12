import 'dart:async';
import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'api.dart';
import 'unit_label.dart';

/// Must be a top-level entry point so Android can invoke it in a background isolate.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  // FCM's system-rendered notification is shown automatically while the app is backgrounded.
  // Keep this handler intentionally lightweight; the payload is routed when the user taps it.
}

class Push {
  static final FlutterLocalNotificationsPlugin _local = FlutterLocalNotificationsPlugin();
  static String? _token;
  static StreamSubscription<String>? _refresh;
  static StreamSubscription<RemoteMessage>? _foreground;
  static void Function(String visitorId)? onVisitorTap;
  static String? pendingVisitorId;
  static bool _initialized = false;

  static const AndroidNotificationChannel _visitorChannel = AndroidNotificationChannel(
    'visitor_alerts',
    'Visitor at the gate',
    description: 'Audible alerts when someone is waiting at your gate.',
    importance: Importance.max,
    playSound: true,
    enableVibration: true,
  );

  static Future<void> initialize() async {
    if (_initialized) return;
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(),
    );
    await _local.initialize(
      settings,
      onDidReceiveNotificationResponse: (response) => _handleLocalTap(response.payload),
    );
    final android = _local.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    await android?.createNotificationChannel(_visitorChannel);
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
    await _foreground?.cancel();
    _foreground = FirebaseMessaging.onMessage.listen(_showForeground);
    final launch = await _local.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp == true) {
      _handleLocalTap(launch?.notificationResponse?.payload);
    }
    _initialized = true;
    debugPrint('[FCM] Flutter local notifications initialized; channel=visitor_alerts');
  }

  static void _handleLocalTap(String? payload) {
    if (payload == null || payload.isEmpty) return;
    try {
      final data = jsonDecode(payload);
      final id = data is Map ? data['id'] : null;
      if (data is Map && data['type'] == 'visitor' && id is String && id.isNotEmpty) {
        final handler = onVisitorTap;
        if (handler == null) {
          pendingVisitorId = id;
        } else {
          handler(id);
        }
      }
    } catch (e) {
      debugPrint('[FCM] Invalid notification payload: $e');
    }
  }

  static Future<void> _showForeground(RemoteMessage message) async {
    final type = message.data['type'];
    if (type != 'visitor') return;
    final title = message.notification?.title ?? 'Visitor at the Gate';
    final body = message.notification?.body ?? applyUnitLabel('Someone is waiting at your flat gate.', 'en', societyUnitLabel.value);
    await _local.show(
      message.hashCode,
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          _visitorChannel.id,
          _visitorChannel.name,
          channelDescription: _visitorChannel.description,
          importance: Importance.max,
          priority: Priority.max,
          playSound: true,
          enableVibration: true,
          icon: '@mipmap/ic_launcher',
        ),
      ),
      payload: jsonEncode(message.data),
    );
    debugPrint('[FCM] Foreground visitor notification displayed.');
  }

  /// Registers this phone for push notifications (visitor at gate, notices, bills...).
  static Future<void> register(bool isGuard) async {
    try {
      final messaging = FirebaseMessaging.instance;
      final settings = await messaging.requestPermission(alert: true, badge: true, sound: true);
      final android = _local.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await android?.requestNotificationsPermission();
      if (settings.authorizationStatus == AuthorizationStatus.denied) {
        debugPrint('[FCM] Notification permission denied by user.');
        return;
      }
      _token = await messaging.getToken().timeout(const Duration(seconds: 30));
      if (_token == null) {
        debugPrint('[FCM] Firebase returned an empty device token.');
        return;
      }
      await _registerToken(_token!);
      await _refresh?.cancel();
      _refresh = messaging.onTokenRefresh.listen((t) {
        _token = t;
        _registerToken(t).catchError((error) {
          debugPrint('[FCM] Refreshed token registration failed: $error');
        });
      });
    } catch (error) {
      debugPrint('[FCM] Device registration failed: $error');
    }
  }

  static Future<void> _registerToken(String token) async {
    await Api.instance.post('/me/devices', {'platform': 'android', 'fcmToken': token});
    debugPrint('[FCM] Device token registered with /me/devices.');
  }

  static Future<void> unregister() async {
    await _refresh?.cancel();
    final token = _token;
    if (token == null) return;
    try {
      await Api.instance.post('/me/devices/unregister', {'fcmToken': token});
      debugPrint('[FCM] Device token unregistered.');
    } catch (error) {
      debugPrint('[FCM] Device token unregister failed: $error');
    }
    _token = null;
  }
}
