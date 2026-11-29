/// Saves bytes as a file the user can keep. On the web this triggers a
/// browser download; other platforms report it as unsupported.
library;

export 'download_io.dart' if (dart.library.js_interop) 'download_web.dart';
