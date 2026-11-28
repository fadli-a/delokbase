import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

import 'firebase_options.dart';

/// Initializes Firebase, App Check (every callable and AI Logic request is
/// attested), Crashlytics on iOS, and an authenticated user.
Future<void> bootstrapFirebase() async {
  if (Firebase.apps.isEmpty) {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  }

  const emulatorHost = String.fromEnvironment('DELOK_FIREBASE_EMULATOR_HOST');
  if (emulatorHost.isNotEmpty) {
    if (!kDebugMode)
      throw StateError('Firebase emulators are available in debug builds.');
    await _connectEmulators(emulatorHost);
  }

  const siteKey = String.fromEnvironment('DELOK_RECAPTCHA_SITE_KEY');
  const debugAppCheck = bool.fromEnvironment('DELOK_APP_CHECK_DEBUG');
  final useDebugProvider = kDebugMode || debugAppCheck;
  if (emulatorHost.isEmpty) {
    if (kIsWeb && !useDebugProvider && siteKey.isEmpty) {
      throw StateError(
        'Set DELOK_RECAPTCHA_SITE_KEY for the Web App Check provider.',
      );
    }
    await FirebaseAppCheck.instance.activate(
      providerWeb: useDebugProvider
          ? WebDebugProvider()
          : ReCaptchaEnterpriseProvider(siteKey),
      providerAndroid: useDebugProvider
          ? const AndroidDebugProvider()
          : const AndroidPlayIntegrityProvider(),
      providerApple: useDebugProvider
          ? const AppleDebugProvider()
          : const AppleAppAttestWithDeviceCheckFallbackProvider(),
    );
  }

  // Crash reports for iOS (architecture: "Firebase Crashlytics · iOS").
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
    FlutterError.onError = FirebaseCrashlytics.instance.recordFlutterFatalError;
    PlatformDispatcher.instance.onError = (error, stack) {
      unawaited(
        FirebaseCrashlytics.instance.recordError(error, stack, fatal: true),
      );
      return true;
    };
  }

  // A Firebase anonymous account keeps inspections private without a sign-up form.
  final auth = FirebaseAuth.instance;
  if (auth.currentUser == null) await auth.signInAnonymously();
}

const functionsRegion = String.fromEnvironment(
  'DELOK_FUNCTIONS_REGION',
  defaultValue: 'asia-southeast2',
);

String? _emulatorHost;
Future<void> _connectEmulators(String host) async {
  if (_emulatorHost == host) return;
  await FirebaseAuth.instance.useAuthEmulator(
    host,
    9099,
    automaticHostMapping: false,
  );
  FirebaseFirestore.instance.useFirestoreEmulator(
    host,
    8080,
    automaticHostMapping: false,
  );
  FirebaseFunctions.instanceFor(region: functionsRegion)
      .useFunctionsEmulator(host, 5001, automaticHostMapping: false);
  await FirebaseStorage.instance.useStorageEmulator(
    host,
    9199,
    automaticHostMapping: false,
  );
  _emulatorHost = host;
}
