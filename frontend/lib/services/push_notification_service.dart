import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:provider/provider.dart';

import '../navigation_service.dart';
import '../providers/auth_provider.dart';
import '../screens/customer/order_detail_screen.dart' show OrderDetailScreen;
import '../screens/staff/staff_order_detail_screen.dart' show StaffOrderDetailScreen;
import 'auth_service.dart';

/// Must be a top-level function (not a class method) per firebase_messaging requirements.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  // Runs in a separate isolate when the app is backgrounded/terminated.
  // Kept minimal -- the OS already shows the system notification.
}

class PushNotificationService {
  static final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  static final FlutterLocalNotificationsPlugin _localNotifications = FlutterLocalNotificationsPlugin();
  static final AuthService _authService = AuthService();

  /// Call once after Firebase.initializeApp() and after the user is logged in.
  static Future<void> initialize() async {
    try {
      final settings = await _messaging.requestPermission(alert: true, badge: true, sound: true);
      debugPrint('[Push] Permission status: ${settings.authorizationStatus}');
    } catch (e, st) {
      debugPrint('[Push] requestPermission() threw: $e');
      debugPrint('$st');
    }

    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const iosInit = DarwinInitializationSettings();
    try {
      await _localNotifications.initialize(
        const InitializationSettings(android: androidInit, iOS: iosInit),
        // Tapping the notification while the app is in the FOREGROUND (so it's
        // shown via flutter_local_notifications rather than the system tray).
        onDidReceiveNotificationResponse: (response) {
          final orderId = response.payload;
          if (orderId != null && orderId.isNotEmpty) {
            _navigateToOrder(orderId);
          }
        },
      );
    } catch (e) {
      debugPrint('[Push] Local notifications init failed: $e');
    }

    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

    // Foreground messages: FCM does not auto-show a system tray notification
    // while the app is open, so we display one via flutter_local_notifications.
    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      debugPrint('[Push] Foreground message received: ${message.notification?.title}');
      final notification = message.notification;
      if (notification != null) {
        _localNotifications.show(
          notification.hashCode,
          notification.title,
          notification.body,
          const NotificationDetails(
            android: AndroidNotificationDetails(
              'gas_cylinder_channel',
              'Order Updates',
              channelDescription: 'Notifications about your gas cylinder orders, payments, and deliveries.',
              importance: Importance.high,
              priority: Priority.high,
            ),
            iOS: DarwinNotificationDetails(),
          ),
          payload: message.data['order_id'],
        );
      }
    });

    // Tapping the SYSTEM notification while the app is backgrounded (not
    // fully closed) brings the app to the foreground and fires this.
    FirebaseMessaging.onMessageOpenedApp.listen((message) {
      final orderId = message.data['order_id'];
      if (orderId != null && orderId.isNotEmpty) {
        _navigateToOrder(orderId);
      }
    });

    // Tapping the SYSTEM notification when the app was fully terminated --
    // this is only available once, right after a cold start caused by that tap.
    final initialMessage = await _messaging.getInitialMessage();
    if (initialMessage != null) {
      final orderId = initialMessage.data['order_id'];
      if (orderId != null && orderId.isNotEmpty) {
        // Wait a frame so the app has finished its first build (login/auth
        // check) before we try to push another route on top of it.
        WidgetsBinding.instance.addPostFrameCallback((_) => _navigateToOrder(orderId));
      }
    }

    await syncTokenWithBackend();
    _messaging.onTokenRefresh.listen((newToken) {
      debugPrint('[Push] Token refreshed: $newToken');
      syncTokenWithBackend();
    });
  }

  /// Opens the order this notification was about -- the customer's own order
  /// detail screen for customers, or the staff processing screen for
  /// staff/management, since those are different screens with different
  /// capabilities.
  static void _navigateToOrder(String orderId) {
    final context = navigatorKey.currentContext;
    if (context == null) {
      debugPrint('[Push] No navigator context available yet -- cannot navigate.');
      return;
    }
    final user = Provider.of<AuthProvider>(context, listen: false).user;
    if (user == null) {
      debugPrint('[Push] No logged-in user yet -- cannot navigate.');
      return;
    }

    final route = user.isCustomer
        ? MaterialPageRoute(builder: (_) => OrderDetailScreen(orderId: orderId))
        : MaterialPageRoute(builder: (_) => StaffOrderDetailScreen(orderId: orderId));

    navigatorKey.currentState?.push(route);
  }

  static Future<void> syncTokenWithBackend() async {
    String? token;
    try {
      token = await _messaging.getToken().timeout(const Duration(seconds: 10));
      debugPrint('[Push] getToken() returned: $token');
    } catch (e, st) {
      debugPrint('[Push] getToken() FAILED: $e');
      debugPrint('$st');
      return;
    }

    if (token == null) {
      debugPrint('[Push] getToken() returned null -- nothing to register.');
      return;
    }

    try {
      await _authService.registerFcmToken(token).timeout(const Duration(seconds: 10));
      debugPrint('[Push] Token registered with backend successfully.');
    } catch (e, st) {
      debugPrint('[Push] registerFcmToken() FAILED: $e');
      debugPrint('$st');
    }
  }
}
