import 'dart:async';

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Firebase Analytics and Crashlytics behind one small API.
///
/// Analytics runs on web, Android, iOS and macOS; Crashlytics on Android,
/// iOS and macOS. Calls are no-ops until [init] runs and on platforms
/// without the SDK (Windows, Linux), so screens and tests can call freely.
abstract final class Telemetry {
  static FirebaseAnalytics? _analytics;
  static bool _crashlytics = false;

  static bool get _analyticsPlatform =>
      kIsWeb ||
      const {TargetPlatform.android, TargetPlatform.iOS, TargetPlatform.macOS}.contains(defaultTargetPlatform);

  static bool get _crashlyticsPlatform =>
      !kIsWeb &&
      const {TargetPlatform.android, TargetPlatform.iOS, TargetPlatform.macOS}.contains(defaultTargetPlatform);

  /// Call once after Firebase.initializeApp.
  static Future<void> init() async {
    if (_analyticsPlatform) _analytics = FirebaseAnalytics.instance;
    if (_crashlyticsPlatform) {
      _crashlytics = true;
      final crashlytics = FirebaseCrashlytics.instance;
      await crashlytics.setCrashlyticsCollectionEnabled(!kDebugMode);
      FlutterError.onError = crashlytics.recordFlutterFatalError;
      PlatformDispatcher.instance.onError = (error, stack) {
        unawaited(crashlytics.recordError(error, stack, fatal: true));
        return true;
      };
    }
  }

  /// Screen views for every named or page route.
  static List<NavigatorObserver> get observers => [
    if (_analytics != null) FirebaseAnalyticsObserver(analytics: _analytics!),
  ];

  /// Ties analytics and crash reports to the signed-in account (uid only, never email).
  static void setUser(String? uid) {
    unawaited(_analytics?.setUserId(id: uid));
    if (_crashlytics) unawaited(FirebaseCrashlytics.instance.setUserIdentifier(uid ?? ''));
  }

  static void login(String method) => unawaited(_analytics?.logLogin(loginMethod: method));
  static void signUp(String method) => unawaited(_analytics?.logSignUp(signUpMethod: method));

  static void event(String name, [Map<String, Object>? params]) =>
      unawaited(_analytics?.logEvent(name: name, parameters: params));

  /// Non-fatal error, e.g. an on-device model that failed and fell back to the cloud.
  static void recordError(Object error, StackTrace? stack, {String? reason}) {
    if (_crashlytics) unawaited(FirebaseCrashlytics.instance.recordError(error, stack, reason: reason));
  }

  static void log(String message) {
    if (_crashlytics) unawaited(FirebaseCrashlytics.instance.log(message));
  }
}
