import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../domain/services.dart' show SegmentMask;

/// A close-up of one region of a photo, and exactly where it came from.
class PhotoCrop {
  const PhotoCrop(this.png, this.region, this.rgba, this.width, this.height);

  /// The cropped pixels, PNG-encoded (sent to the model).
  final Uint8List png;

  /// The crop's area in the full photo, normalized (0..1), after rounding
  /// to whole pixels. Use it to map crop points back with [toPhoto].
  final Rect region;

  /// The same pixels, raw RGBA row by row (for on-device refinement).
  final Uint8List rgba;
  final int width, height;

  /// Luminance 0..255, row-major.
  Uint8List get gray {
    final out = Uint8List(width * height);
    for (var i = 0, j = 0; i < out.length; i++, j += 4) {
      out[i] = ((rgba[j] * 299 + rgba[j + 1] * 587 + rgba[j + 2] * 114) ~/ 1000);
    }
    return out;
  }

  /// A point normalized to the crop, as a point normalized to the photo.
  Offset toPhoto(Offset p) => Offset(region.left + p.dx * region.width, region.top + p.dy * region.height);

  /// A point normalized to the photo, in this crop's pixels.
  Offset toPixels(Offset photo) =>
      Offset((photo.dx - region.left) / region.width * width, (photo.dy - region.top) / region.height * height);

  /// A crop pixel position, normalized to the photo.
  Offset pixelToPhoto(Offset px) => toPhoto(Offset(px.dx / width, px.dy / height));
}

/// Crops [photo] around each of [boxes] (normalized) with [margin] of the
/// box size on every side, so the model sees the damage and its
/// surroundings. Decodes the photo once. Crops are at most [maxSide] pixels
/// (Gemini reads images in 768-pixel tiles); a box that collapses to
/// nothing gives null.
Future<List<PhotoCrop?>> cropRegions(
  Uint8List photo,
  List<Rect> boxes, {
  double margin = .25,
  int maxSide = 768,
}) async {
  if (boxes.isEmpty) return const [];
  final codec = await ui.instantiateImageCodec(photo);
  final ui.Image image;
  try {
    image = (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
  try {
    final w = image.width.toDouble(), h = image.height.toDouble();
    return [
      for (final box in boxes) await _crop(image, w, h, box, margin, maxSide),
    ];
  } finally {
    image.dispose();
  }
}

Future<PhotoCrop?> _crop(ui.Image image, double w, double h, Rect box, double margin, int maxSide) async {
  // At least 3% of the photo around small boxes, so a hairline crack keeps context.
  final mx = (box.width * margin).clamp(.03, 1.0), my = (box.height * margin).clamp(.03, 1.0);
  final grown = Rect.fromLTRB(
    (box.left - mx).clamp(0.0, 1.0),
    (box.top - my).clamp(0.0, 1.0),
    (box.right + mx).clamp(0.0, 1.0),
    (box.bottom + my).clamp(0.0, 1.0),
  );
  // Whole pixels, then back to normalized so the mapping is exact.
  final px = Rect.fromLTRB(
    (grown.left * w).floorToDouble(),
    (grown.top * h).floorToDouble(),
    (grown.right * w).ceilToDouble(),
    (grown.bottom * h).ceilToDouble(),
  );
  if (px.width < 1 || px.height < 1) return null;
  final scale = [1.0, maxSide / px.width, maxSide / px.height].reduce((a, b) => a < b ? a : b);
  final side = maxSide.toDouble();
  final out = Size(
    (px.width * scale).roundToDouble().clamp(1.0, side),
    (px.height * scale).roundToDouble().clamp(1.0, side),
  );

  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawImageRect(image, px, Offset.zero & out, Paint()..filterQuality = FilterQuality.high);
  final picture = recorder.endRecording();
  final cropped = await picture.toImage(out.width.toInt(), out.height.toInt());
  picture.dispose();
  try {
    final png = await cropped.toByteData(format: ui.ImageByteFormat.png);
    final rgba = await cropped.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (png == null || rgba == null) return null;
    return PhotoCrop(
      png.buffer.asUint8List(),
      Rect.fromLTRB(px.left / w, px.top / h, px.right / w, px.bottom / h),
      rgba.buffer.asUint8List(),
      cropped.width,
      cropped.height,
    );
  } finally {
    cropped.dispose();
  }
}

/// The model's segmentation masks painted onto a [width] x [height] canvas
/// (the crop), as a 0..255 map (the brightest mask wins where they
/// overlap). PNG masks are probability maps stretched over their box;
/// polygon masks are filled.
Future<Uint8List> rasterizeMasks(List<SegmentMask> masks, int width, int height) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..drawRect(Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()), Paint()..color = Colors.black);
  final size = Size(width.toDouble(), height.toDouble());
  for (final m in masks) {
    final box = Rect.fromLTRB(m.box.left * size.width, m.box.top * size.height, m.box.right * size.width, m.box.bottom * size.height);
    if (m.png case final png?) {
      try {
        final codec = await ui.instantiateImageCodec(png);
        final image = (await codec.getNextFrame()).image;
        codec.dispose();
        canvas.drawImageRect(
          image,
          Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
          box,
          Paint()
            ..blendMode = BlendMode.lighten
            ..filterQuality = FilterQuality.medium,
        );
        image.dispose();
      } catch (_) {
        // A mask that is not a valid image is skipped.
      }
    } else if (m.polygon.length >= 3) {
      canvas.drawPath(
        Path()..addPolygon([for (final p in m.polygon) Offset(p.dx * size.width, p.dy * size.height)], true),
        Paint()
          ..color = Colors.white
          ..blendMode = BlendMode.lighten,
      );
    }
  }
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  picture.dispose();
  try {
    final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
    final out = Uint8List(width * height);
    for (var i = 0, j = 0; i < out.length; i++, j += 4) {
      out[i] = data[j];
    }
    return out;
  } finally {
    image.dispose();
  }
}
