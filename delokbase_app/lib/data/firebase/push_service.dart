import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

// The Admin SDK sends to FCM registration tokens (sendEachForMulticast);
// the newer register()/onRegistered API yields installation IDs instead.
// ignore_for_file: deprecated_member_use

import '../../core/telemetry.dart';

/// A push notification about one inspection, sent by the
/// `notifyInspectionStatus` Cloud Function.
class InspectionPush {
  const InspectionPush({required this.inspectionId, required this.title, required this.body});
  final String inspectionId;
  final String title;
  final String body;

  static InspectionPush? from(RemoteMessage m) {
    final id = m.data['inspectionId'];
    if (id is! String || id.isEmpty) return null;
    return InspectionPush(
      inspectionId: id,
      title: m.notification?.title ?? 'Delokbase',
      body: m.notification?.body ?? '',
    );
  }
}

/// Firebase Cloud Messaging: registers this device for the signed-in user
/// under `users/{uid}/devices/{token}` so Functions can tell the inspector
/// when detection finishes or a report is ready, even with the app closed.
///
/// Supported on Android, iOS, macOS and the web (the web needs a VAPID key:
/// `--dart-define=DELOK_VAPID_KEY=...`). Windows and Linux have no FCM SDK.
class PushService {
  PushService({FirebaseFirestore? db}) : _db = db ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;
  final _subs = <StreamSubscription<Object?>>[];
  String? _uid;
  String? _token;

  static const _vapidKey = String.fromEnvironment('DELOK_VAPID_KEY');

  static bool get supported =>
      (kIsWeb && _vapidKey.isNotEmpty) ||
      (!kIsWeb &&
          const {TargetPlatform.android, TargetPlatform.iOS, TargetPlatform.macOS}.contains(defaultTargetPlatform));

  /// Asks for permission, stores the token and listens for messages.
  /// [onForeground] shows a message that arrives while the app is open;
  /// [onOpen] handles a tap on a notification.
  Future<void> start(
    String uid, {
    required void Function(InspectionPush push) onForeground,
    required void Function(InspectionPush push) onOpen,
  }) async {
    if (!supported || _uid == uid) return;
    await stop();
    _uid = uid;
    final messaging = FirebaseMessaging.instance;
    try {
      final settings = await messaging.requestPermission();
      Telemetry.event('push_permission', {'status': settings.authorizationStatus.name});
      if (settings.authorizationStatus == AuthorizationStatus.denied) return;

      if (defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.macOS) {
        // Without an APNs token (simulator, or APNs not configured) getToken throws.
        if (await messaging.getAPNSToken() == null) return;
      }
      await _save(await messaging.getToken(vapidKey: kIsWeb ? _vapidKey : null));
      _subs
        ..add(messaging.onTokenRefresh.listen(_save))
        ..add(
          FirebaseMessaging.onMessage.listen((m) {
            final push = InspectionPush.from(m);
            if (push != null) onForeground(push);
          }),
        )
        ..add(
          FirebaseMessaging.onMessageOpenedApp.listen((m) {
            final push = InspectionPush.from(m);
            if (push != null) onOpen(push);
          }),
        );
      final initial = await messaging.getInitialMessage();
      final push = initial == null ? null : InspectionPush.from(initial);
      if (push != null) onOpen(push);
    } catch (e, s) {
      // Notifications are a convenience; the app works without them.
      debugPrint('Push setup failed: $e');
      Telemetry.recordError(e, s, reason: 'push setup');
    }
  }

  Future<void> _save(String? token) async {
    final uid = _uid;
    if (token == null || uid == null) return;
    _token = token;
    await _db.doc('users/$uid/devices/$token').set({
      'token': token,
      'platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Unregisters this device, so a signed-out phone gets no more pushes.
  Future<void> stop() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    final uid = _uid, token = _token;
    _uid = null;
    _token = null;
    if (uid == null || token == null) return;
    try {
      await _db.doc('users/$uid/devices/$token').delete();
      await FirebaseMessaging.instance.deleteToken();
    } catch (e) {
      debugPrint('Push cleanup failed: $e');
    }
  }
}
