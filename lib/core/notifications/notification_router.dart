import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../utils/app_logger.dart';

/// Routes a tapped notification to the screen that lets the user act on it.
///
/// Never sends anyone to the home screen: a notification that does not land on
/// something actionable is a notification that should not have been sent.
class NotificationRouter {
  const NotificationRouter._();

  static GoRouter? _router;

  /// Set when a notification is tapped before the router exists — typically a
  /// cold start from a notification. Applied as soon as [attach] is called.
  static String? _pendingRoute;

  static void attach(GoRouter router) {
    _router = router;
    final pending = _pendingRoute;
    if (pending == null) return;
    _pendingRoute = null;
    // The router is attached during the first build; navigating synchronously
    // from there throws.
    WidgetsBinding.instance.addPostFrameCallback((_) => _go(pending));
  }

  static void handlePayload(String? payload) {
    final route = _routeFrom(payload);
    if (route == null) return;
    if (_router == null) {
      _pendingRoute = route;
      return;
    }
    _go(route);
  }

  static String? _routeFrom(String? payload) {
    if (payload == null || payload.isEmpty) return null;
    try {
      final decoded = jsonDecode(payload);
      if (decoded is! Map) return null;
      final route = decoded['route'];
      if (route is! String || route.isEmpty) return null;
      return route;
    } catch (e) {
      AppLogger.error('notification payload decode', e);
      return null;
    }
  }

  static void _go(String route) {
    try {
      _router?.go(route);
    } catch (e) {
      AppLogger.error('notification deep link "$route"', e);
    }
  }
}
