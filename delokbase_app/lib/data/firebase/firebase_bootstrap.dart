import 'dart:async';

import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

import 'firebase_options.dart';

/// Initializes Firebase, App Check (every callable and AI Logic request is
/// attested), Crashlytics on iOS, and an authenticated user.
Future<void> bootstrapFirebase() async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  const siteKey = String.fromEnvironment('DELOK_RECAPTCHA_SITE_KEY');
  await FirebaseAppCheck.instance.activate(
    providerWeb: kDebugMode || siteKey.isEmpty ? WebDebugProvider() : ReCaptchaEnterpriseProvider(siteKey),
    providerApple: kDebugMode ? const AppleDebugProvider() : const AppleAppAttestWithDeviceCheckFallbackProvider(),
  );

  // Crash reports for iOS (architecture: "Firebase Crashlytics · iOS").
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
    FlutterError.onError = FirebaseCrashlytics.instance.recordFlutterFatalError;
    PlatformDispatcher.instance.onError = (error, stack) {
      unawaited(FirebaseCrashlytics.instance.recordError(error, stack, fatal: true));
      return true;
    };
  }

  // TODO(auth): replace anonymous sign-in with inspector accounts
  // (email link / SSO) before production; rules already key on request.auth.uid.
  final auth = FirebaseAuth.instance;
  if (auth.currentUser == null) await auth.signInAnonymously();
}
