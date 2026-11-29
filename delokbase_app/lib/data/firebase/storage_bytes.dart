/// Downloads a private Storage object into memory.
///
/// On the web this goes through the Firebase JS SDK's `getBytes()` (auth and
/// App Check headers, checked by storage.rules); elsewhere it is
/// `Reference.getData`.
library;

export 'storage_bytes_io.dart' if (dart.library.js_interop) 'storage_bytes_web.dart';
