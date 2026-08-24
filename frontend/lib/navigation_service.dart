import 'package:flutter/material.dart';

/// Lets code outside the widget tree (like a push notification tap handler,
/// which fires whether or not any screen is currently visible) push a new
/// route. Passed to MaterialApp's `navigatorKey` in main.dart.
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
