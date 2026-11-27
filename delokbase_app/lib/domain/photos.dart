import 'dart:typed_data';

/// Limits shared by the capture screen, the backends, and storage.rules.
abstract final class PhotoRules {
  /// Photos per inspection.
  static const maxCount = 10;

  /// Bytes per photo (storage.rules allows up to 15 MB).
  static const maxBytes = 15 * 1024 * 1024;

  /// Detects JPEG or PNG from the file's magic bytes, so a renamed or
  /// extension-less file still gets the right content type. Null = unsupported.
  static String? mimeOf(Uint8List b) {
    if (b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return 'image/jpeg';
    if (b.length >= 8 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return 'image/png';
    return null;
  }
}
