/// Picks the on-device runtime for the current platform:
/// Gemini Nano on Chrome/Android and Apple Foundation Models on iOS.
library;

export 'on_device_stub.dart'
    if (dart.library.js_interop) 'web_local_engine.dart'
    if (dart.library.io) 'native_local_engine.dart';
