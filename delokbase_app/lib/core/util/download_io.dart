import 'dart:typed_data';

const bool canDownloadFiles = false;

Future<void> downloadBytes(Uint8List bytes, {required String filename, required String mimeType}) =>
    throw UnsupportedError('Direct downloads are only available on the web.');
