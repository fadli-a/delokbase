/// Opens a link in a new browser tab. Only the web build opens anything;
/// other platforms do nothing.
library;

export 'open_url_io.dart' if (dart.library.js_interop) 'open_url_web.dart';
