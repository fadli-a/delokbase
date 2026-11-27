/// Picks the on-device runtime for the current platform:
/// Chrome's built-in Gemini Nano on web, Apple Foundation Models on iOS.
library;

export 'on_device_stub.dart'
    if (dart.library.js_interop) 'chrome_prompt_api_engine.dart'
    if (dart.library.io) 'apple_foundation_models_engine.dart';
