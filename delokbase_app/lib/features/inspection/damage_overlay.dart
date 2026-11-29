import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/design/design.dart';
import '../../domain/models.dart';
import 'status_ui.dart';

/// A photo with the detected damage drawn on top: the traced region filled
/// in the damage type's colour (cracks as a line), its box, and a label with
/// the confidence. Coordinates are normalized, so the overlay follows the
/// photo through [fit] (cover crops, contain letterboxes).
class DamagePhoto extends StatefulWidget {
  const DamagePhoto({
    super.key,
    required this.bytes,
    required this.findings,
    this.showOverlay = true,
    this.fit = BoxFit.cover,
  });

  final Uint8List bytes;

  /// Findings on this photo only.
  final List<DamageFinding> findings;
  final bool showOverlay;
  final BoxFit fit;

  @override
  State<DamagePhoto> createState() => _DamagePhotoState();
}

class _DamagePhotoState extends State<DamagePhoto> {
  Size? _size;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  @override
  void didUpdateWidget(DamagePhoto old) {
    super.didUpdateWidget(old);
    if (!identical(old.bytes, widget.bytes)) {
      _size = null;
      _measure();
    }
  }

  ImageStream? _stream;
  ImageStreamListener? _listener;

  /// Pixel size of the decoded photo, as displayed (after EXIF rotation).
  /// Resolves the same [MemoryImage] that [Image.memory] shows, so the image
  /// cache decodes it once. (ImageDescriptor is not available on the web.)
  void _measure() {
    _unlisten();
    final bytes = widget.bytes;
    final stream = MemoryImage(bytes).resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener(
      (info, _) {
        final size = Size(info.image.width.toDouble(), info.image.height.toDouble());
        info.dispose();
        if (mounted && identical(bytes, widget.bytes) && size != _size) setState(() => _size = size);
      },
      // Undecodable photo: it shows as broken, without the overlay.
      onError: (_, _) {},
    );
    stream.addListener(listener);
    _stream = stream;
    _listener = listener;
  }

  void _unlisten() {
    if (_listener case final l?) _stream?.removeListener(l);
    _stream = null;
    _listener = null;
  }

  @override
  void dispose() {
    _unlisten();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = _size;
    final located = widget.findings.where((f) => f.box != null || f.outline.isNotEmpty).toList();
    final image = Image.memory(widget.bytes, fit: BoxFit.fill, gaplessPlayback: true);
    if (size == null) return Image.memory(widget.bytes, fit: widget.fit, gaplessPlayback: true);
    return LayoutBuilder(
      builder: (context, constraints) => ClipRect(
        child: FittedBox(
          fit: widget.fit,
          child: SizedBox.fromSize(
            size: size,
            child: Stack(
              fit: StackFit.expand,
              children: [
                image,
                if (widget.showOverlay && located.isNotEmpty)
                  // Painted at the photo's pixel size; strokes and labels are
                  // divided by the fit's scale to stay constant on screen.
                  CustomPaint(
                    painter: DamagePainter(
                      findings: located,
                      screenScale: _screenScale(constraints.biggest, size),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Photo pixels per screen pixel after the fit.
  double _screenScale(Size shown, Size photo) {
    if (!shown.isFinite || shown.isEmpty) return 1;
    final sx = shown.width / photo.width, sy = shown.height / photo.height;
    final scale = switch (widget.fit) {
      BoxFit.contain || BoxFit.scaleDown => sx < sy ? sx : sy,
      _ => sx > sy ? sx : sy,
    };
    return scale <= 0 ? 1 : 1 / scale;
  }
}

/// Draws findings in normalized coordinates over a canvas of any size.
/// [screenScale] converts on-screen sizes (stroke, label) to canvas units.
class DamagePainter extends CustomPainter {
  DamagePainter({required this.findings, this.screenScale = 1, this.captions});

  final List<DamageFinding> findings;

  /// Label per finding instead of "type confidence%", e.g. "1. Honeycomb".
  final List<String>? captions;

  /// Multiply screen sizes (px) by this to get photo-space sizes.
  final double screenScale;

  @override
  void paint(Canvas canvas, Size size) {
    Offset at(Offset p) => Offset(p.dx * size.width, p.dy * size.height);
    final px = screenScale;

    for (final (index, f) in findings.indexed) {
      // Nothing to draw yet (a damage just added, before its area is drawn).
      if (f.box == null && f.outline.isEmpty) continue;
      final color = f.type.color;
      final line = f.type == DamageType.crack;

      if (f.outline.length >= 2) {
        final path = Path()..addPolygon([for (final p in f.outline) at(p)], !line);
        if (line) {
          canvas.drawPath(
            path,
            Paint()
              ..color = color.withValues(alpha: .85)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 5 * px
              ..strokeCap = StrokeCap.round
              ..strokeJoin = StrokeJoin.round,
          );
        } else {
          canvas.drawPath(path, Paint()..color = color.withValues(alpha: .4));
          canvas.drawPath(
            path,
            Paint()
              ..color = color
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2 * px
              ..strokeJoin = StrokeJoin.round,
          );
        }
      }

      final box = f.box;
      final rect = box == null
          ? null
          : Rect.fromPoints(at(box.topLeft), at(box.bottomRight));
      if (rect != null) {
        if (f.outline.length < 2) canvas.drawRect(rect, Paint()..color = color.withValues(alpha: .18));
        canvas.drawRect(
          rect,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2 * px,
        );
      }

      // Label at the top-left of the box (or of the outline's bounds).
      final anchor = rect?.topLeft ?? _bounds(f.outline.map(at)).topLeft;
      final text = TextPainter(
        text: TextSpan(
          text: captions != null && index < captions!.length
              ? captions![index]
              : '${f.name.split(' / ').first} ${(f.confidence * 100).round()}%',
          style: TextStyle(
            color: Colors.white,
            fontSize: 12 * px,
            fontWeight: FontWeight.w600,
            height: 1.2,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final pad = 4 * px;
      var origin = Offset(anchor.dx, anchor.dy - text.height - pad * 2);
      if (origin.dy < 0) origin = Offset(anchor.dx, anchor.dy); // no room above: inside the box
      if (origin.dx + text.width + pad * 2 > size.width) {
        origin = Offset(size.width - text.width - pad * 2, origin.dy);
      }
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(origin.dx, origin.dy, text.width + pad * 2, text.height + pad * 2),
          Radius.circular(4 * px),
        ),
        Paint()..color = color,
      );
      text.paint(canvas, origin + Offset(pad, pad));
    }
  }

  static Rect _bounds(Iterable<Offset> points) {
    var r = Rect.fromPoints(points.first, points.first);
    for (final p in points) {
      r = r.expandToInclude(Rect.fromPoints(p, p));
    }
    return r;
  }

  @override
  bool shouldRepaint(DamagePainter old) =>
      old.findings != findings || old.screenScale != screenScale || old.captions != captions;
}

/// Small pill on the photo that toggles the overlay.
class OverlayToggle extends StatelessWidget {
  const OverlayToggle({super.key, required this.value, required this.onChanged, required this.count});
  final bool value;
  final ValueChanged<bool> onChanged;
  final int count;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Semantics(
      button: true,
      toggled: value,
      label: value ? 'Hide damage overlay' : 'Show damage overlay',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: () => onChanged(!value),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: DsSpace.s3, vertical: 6),
          decoration: BoxDecoration(
            color: c.bg.withValues(alpha: .92),
            borderRadius: BorderRadius.circular(DsRadius.pill),
            boxShadow: DsShadow.sh1,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              DsIcon(value ? DsIcons.eye : DsIcons.eyeOff, size: 16, color: c.textStrong),
              const SizedBox(width: 6),
              Text(
                value ? 'Damage $count' : 'Overlay off',
                style: DsText.small.copyWith(color: c.textStrong, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The photo with its findings burned in, as PNG: for the PDF report and for
/// downloading. Large photos are scaled down to [maxSide] pixels, and the
/// overlay is drawn as it would look on an 800-pixel-wide screen image.
Future<Uint8List> annotatePhoto(
  Uint8List bytes,
  List<DamageFinding> findings, {
  int maxSide = 1600,
  List<String>? captions,
}) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final ui.Image photo;
  try {
    photo = (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
  try {
    final scale = [1.0, maxSide / photo.width, maxSide / photo.height].reduce((a, b) => a < b ? a : b);
    final size = Size((photo.width * scale).roundToDouble(), (photo.height * scale).roundToDouble());
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawImageRect(
      photo,
      Rect.fromLTWH(0, 0, photo.width.toDouble(), photo.height.toDouble()),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.medium,
    );
    final keep = [
      for (var n = 0; n < findings.length; n++)
        if (findings[n].box != null || findings[n].outline.isNotEmpty) n,
    ];
    DamagePainter(
      findings: [for (final n in keep) findings[n]],
      captions: captions == null ? null : [for (final n in keep) if (n < captions.length) captions[n]],
      screenScale: size.width / 800,
    ).paint(canvas, size);
    final out = await recorder.endRecording().toImage(size.width.toInt(), size.height.toInt());
    try {
      final png = await out.toByteData(format: ui.ImageByteFormat.png);
      return png!.buffer.asUint8List();
    } finally {
      out.dispose();
    }
  } finally {
    photo.dispose();
  }
}
