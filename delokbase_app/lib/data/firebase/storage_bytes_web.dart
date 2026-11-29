import 'dart:js_interop';
import 'dart:typed_data';

import 'package:firebase_storage/firebase_storage.dart';

@JS('delokStorage.getBytes')
external JSPromise<JSUint8Array> _getBytes(JSString path, JSNumber maxSize);

/// JS Storage errors carry a `code` such as `storage/unauthorized`.
extension type _StorageError(JSObject _) implements JSObject {
  external String? get code;
  external String? get message;
}

Future<Uint8List?> readStorageBytes(Reference ref, int maxSize) async {
  try {
    return (await _getBytes(ref.fullPath.toJS, maxSize.toJS).toDart).toDart;
  } catch (e) {
    final js = e as JSAny?;
    if (js == null || !js.isA<JSObject>()) rethrow;
    final error = _StorageError(js as JSObject);
    final code = (error.code ?? 'unknown').replaceFirst('storage/', '');
    throw FirebaseException(plugin: 'firebase_storage', code: code, message: error.message);
  }
}
