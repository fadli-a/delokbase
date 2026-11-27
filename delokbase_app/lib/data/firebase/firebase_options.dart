// PLACEHOLDER — regenerate with the FlutterFire CLI once the Firebase
// project exists:
//
//   dart pub global activate flutterfire_cli
//   flutterfire configure --platforms=web,ios --out=lib/data/firebase/firebase_options.dart
//
// Until then the app runs in demo mode (the default) and never reads this.

import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) return _missing('web');
    return switch (defaultTargetPlatform) {
      TargetPlatform.iOS => _missing('ios'),
      _ => throw UnsupportedError('DelokBase targets Web and iOS only.'),
    };
  }

  static Never _missing(String platform) => throw UnsupportedError(
    'Firebase is not configured for $platform. Run `flutterfire configure`, '
    'or run without --dart-define=DELOK_BACKEND=firebase for demo mode.',
  );
}
