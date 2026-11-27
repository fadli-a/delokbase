import 'dart:math' as math;
import 'dart:ui' show Offset, Size;

/// Geometry for block 07: outline + calibrated scale → m² (or m).
///
/// Points are normalized (0..1) to the image; [imageSize] converts them to
/// pixels so a non-square photo isn't distorted.
abstract final class Measure {
  static Offset _px(Offset n, Size s) => Offset(n.dx * s.width, n.dy * s.height);

  /// Metres per pixel from a reference segment of known length.
  static double? metresPerPixel((Offset, Offset)? ref, double? lengthM, Size imageSize) {
    if (ref == null || lengthM == null || lengthM <= 0) return null;
    final d = (_px(ref.$1, imageSize) - _px(ref.$2, imageSize)).distance;
    return d < 1 ? null : lengthM / d;
  }

  /// Shoelace area of the closed outline, in m².
  static double area(List<Offset> outline, Size imageSize, double mPerPx) {
    if (outline.length < 3) return 0;
    var a = 0.0;
    for (var i = 0; i < outline.length; i++) {
      final p = _px(outline[i], imageSize);
      final q = _px(outline[(i + 1) % outline.length], imageSize);
      a += p.dx * q.dy - q.dx * p.dy;
    }
    return (a.abs() / 2) * mPerPx * mPerPx;
  }

  /// Open polyline length (cracks, joints), in m.
  static double length(List<Offset> outline, Size imageSize, double mPerPx) {
    var l = 0.0;
    for (var i = 1; i < outline.length; i++) {
      l += (_px(outline[i], imageSize) - _px(outline[i - 1], imageSize)).distance;
    }
    return l * mPerPx;
  }

  static double round(double v) => (v * 100).roundToDouble() / 100;

  static Offset clamp01(Offset o) => Offset(math.min(1, math.max(0, o.dx)), math.min(1, math.max(0, o.dy)));
}
