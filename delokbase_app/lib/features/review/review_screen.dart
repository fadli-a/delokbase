import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/services.dart';
import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../../domain/cost_calculator.dart';
import '../../domain/models.dart';
import '../inspection/status_ui.dart';
import 'measure.dart';

/// Block 07: the inspector confirms component and damage type, then measures
/// on the photo (outline + calibrated scale) or enters a field measurement.
/// Pops with the [Review].
class ReviewScreen extends StatefulWidget {
  const ReviewScreen({super.key, required this.inspection, required this.photos, this.initialPhoto = 0});
  final Inspection inspection;
  final List<Uint8List> photos;

  /// Photo shown first when there is no earlier measurement.
  final int initialPhoto;

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

enum _Tool { outline, scale }

class _ReviewScreenState extends State<ReviewScreen> {
  late String _component;
  late ObjectMaterial _material;
  late DamageType _type;
  late Severity _severity;
  late MeasureMethod _method;

  _Tool _tool = _Tool.scale;
  List<Offset> _outline = [];
  final List<Offset> _ref = [];
  final _refLength = TextEditingController();
  final _fieldQty = TextEditingController();
  final _notes = TextEditingController();
  Size? _imageSize;
  int _photoIndex = 0;

  Uint8List? get _photo => widget.photos.isEmpty ? null : widget.photos[_photoIndex];

  @override
  void initState() {
    super.initState();
    final r = widget.inspection.review;
    final f = widget.inspection.primaryFinding;
    _component = r?.component ?? f?.component ?? objectElements.last;
    _material = r?.material ?? f?.material ?? ObjectMaterial.other;
    _type = r?.damageType ?? f?.type ?? DamageType.other;
    _severity = r?.severity ?? f?.severity ?? Severity.moderate;
    _photoIndex = (r?.measurement.photoIndex ?? widget.initialPhoto).clamp(
      0,
      widget.photos.isEmpty ? 0 : widget.photos.length - 1,
    );
    _method = widget.photos.isEmpty ? MeasureMethod.field : (r?.measurement.method ?? MeasureMethod.photo);
    if (r != null) {
      _notes.text = r.notes;
      final m = r.measurement;
      if (m.method == MeasureMethod.field) _fieldQty.text = Fmt.num(m.quantity).replaceAll(',', '');
      _outline = [...m.outline];
      if (m.reference != null) _ref.addAll([m.reference!.$1, m.reference!.$2]);
      if (m.referenceLengthM != null) _refLength.text = Fmt.num(m.referenceLengthM!);
      if (_ref.length == 2) _tool = _Tool.outline;
    } else {
      _outline = _detectedOutline();
    }
    if (_photo != null) unawaited(_decodeSize(_photo!));
  }

  /// The detected (or inspector-edited) damage area on the current photo,
  /// as a starting point for the measurement outline. The same damage type
  /// first, then any finding on the photo.
  List<Offset> _detectedOutline() {
    final onPhoto = [
      ...?widget.inspection.detection?.findings.where((f) => f.photoIndex == _photoIndex && f.outline.length >= 2),
    ];
    final match = onPhoto.where((f) => f.type == _type).firstOrNull ?? onPhoto.firstOrNull;
    return [...?match?.outline];
  }

  Future<void> _decodeSize(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    try {
      final frame = await codec.getNextFrame();
      if (mounted && identical(bytes, _photo)) {
        setState(() => _imageSize = Size(frame.image.width.toDouble(), frame.image.height.toDouble()));
      }
      frame.image.dispose();
    } finally {
      codec.dispose();
    }
  }

  @override
  void dispose() {
    _refLength.dispose();
    _fieldQty.dispose();
    _notes.dispose();
    super.dispose();
  }

  RateCard get _card => ServicesScope.of(context).rateCardFor(widget.inspection.currency);

  String? get _unit => _card.items[_type]?.unit;

  /// Accepts "1.5" and "1,250.5"; a lone comma ("1,5") is read as a decimal point.
  static double? _parse(String s) {
    final t = s.trim();
    final normalized = t.contains('.') ? t.replaceAll(',', '') : t.replaceAll(',', '.');
    final value = double.tryParse(normalized);
    return value != null && value.isFinite ? value : null;
  }

  double? get _mPerPx => _imageSize == null || _ref.length < 2
      ? null
      : Measure.metresPerPixel((_ref[0], _ref[1]), _parse(_refLength.text), _imageSize!);

  /// Photo quantity in the rate card's unit, or null if not measurable yet.
  double? get _photoQty {
    final k = _mPerPx;
    if (k == null) return null;
    return switch (_unit) {
      'm2' => _outline.length >= 3 ? Measure.round(Measure.area(_outline, _imageSize!, k)) : null,
      'm' => _outline.length >= 2 ? Measure.round(Measure.length(_outline, _imageSize!, k)) : null,
      _ => null,
    };
  }

  double? get _quantity => _method == MeasureMethod.photo ? _photoQty : _parse(_fieldQty.text);

  void _tap(Offset normalized) {
    setState(() {
      if (_tool == _Tool.scale) {
        if (_ref.length == 2) _ref.clear();
        _ref.add(normalized);
        if (_ref.length == 2) _tool = _Tool.outline;
      } else {
        _outline = [..._outline, normalized];
      }
    });
  }

  void _submit() {
    final q = _quantity;
    final unit = _unit;
    if (q == null || q <= 0 || unit == null) return;
    Navigator.of(context).pop(
      Review(
        component: _component,
        material: _material,
        damageType: _type,
        severity: _severity,
        notes: _notes.text.trim(),
        measurement: Measurement(
          method: _method,
          photoIndex: _photoIndex,
          quantity: q,
          unit: unit,
          outline: _method == MeasureMethod.photo ? _outline : const [],
          reference: _method == MeasureMethod.photo && _ref.length == 2 ? (_ref[0], _ref[1]) : null,
          referenceLengthM: _method == MeasureMethod.photo ? _parse(_refLength.text) : null,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    final unit = _unit;
    final photoMeasurable = _photo != null && (unit == 'm2' || unit == 'm');
    if (!photoMeasurable && _method == MeasureMethod.photo) _method = MeasureMethod.field;
    final qty = _quantity;

    return Scaffold(
      appBar: AppBar(
        leading: Padding(
          padding: const EdgeInsets.only(left: DsSpace.s2),
          child: Center(
            child: DsIconButton(
              icon: DsIcons.close,
              tooltip: 'Close',
              size: DsButtonSize.sm,
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ),
        ),
        title: const Text('Review & measure'),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.all(DsSpace.s4),
              children: [
                _Label('Element'),
                Wrap(
                  spacing: DsSpace.s2,
                  runSpacing: DsSpace.s2,
                  children: [
                    for (final k in objectElements)
                      DsChip(k, selected: k == _component, onTap: () => setState(() => _component = k)),
                  ],
                ),
                const SizedBox(height: DsSpace.s5),
                _Label('Material'),
                Wrap(
                  spacing: DsSpace.s2,
                  runSpacing: DsSpace.s2,
                  children: [
                    for (final m in ObjectMaterial.values)
                      DsChip(m.label, selected: m == _material, onTap: () => setState(() => _material = m)),
                  ],
                ),
                const SizedBox(height: DsSpace.s5),
                _Label('Damage type'),
                Wrap(
                  spacing: DsSpace.s2,
                  runSpacing: DsSpace.s2,
                  children: [
                    for (final t in DamageType.values)
                      DsChip(
                        t.label,
                        selected: t == _type,
                        onTap: () => setState(() {
                          final unitChanged = _card.items[t]?.unit != _unit;
                          _type = t;
                          if (unitChanged) {
                            _outline = [];
                            _fieldQty.clear();
                          }
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: DsSpace.s5),
                _Label('Severity'),
                DsSegmented<Severity>(
                  options: {for (final s in Severity.values) s: s.label},
                  value: _severity,
                  onChanged: (s) => setState(() => _severity = s),
                ),
                const SizedBox(height: DsSpace.s8),
                Row(
                  children: [
                    const Expanded(child: DsSectionTag('Measurement')),
                    if (unit != null) DsBadge('unit ${Fmt.unit(unit)}', tone: DsTone.info),
                  ],
                ),
                const SizedBox(height: DsSpace.s3),
                if (photoMeasurable)
                  DsSegmented<MeasureMethod>(
                    options: const {MeasureMethod.photo: 'On photo', MeasureMethod.field: 'Field'},
                    value: _method,
                    onChanged: (m) => setState(() => _method = m),
                  ),
                const SizedBox(height: DsSpace.s4),
                if (unit == null)
                  Text(
                    'Your ${widget.inspection.currency} rate card has no rate for ${_type.label}. Add a quote for this damage type in the inspection catalog.',
                  )
                else if (_method == MeasureMethod.photo)
                  ..._photoTools(c, unit)
                else
                  ..._fieldTools(unit),
                const SizedBox(height: DsSpace.s5),
                DsTextField(label: 'Notes', controller: _notes, placeholder: 'Optional, printed on the report'),
                const SizedBox(height: DsSpace.s6),
                DsPanel(
                  padding: const EdgeInsets.all(DsSpace.s5),
                  child: Row(
                    children: [
                      Expanded(
                        child: DsStat(
                          label: 'Quantity',
                          value: qty == null ? '—' : Fmt.num(qty),
                          unit: unit == null ? null : Fmt.unit(unit),
                          size: 32,
                        ),
                      ),
                      _severity.badge(),
                    ],
                  ),
                ),
                const SizedBox(height: DsSpace.s4),
                DsButton(
                  label: 'Continue to estimate',
                  icon: DsIcons.calculator,
                  size: DsButtonSize.lg,
                  block: true,
                  onPressed: unit == null || qty == null || qty <= 0 ? null : _submit,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _photoTools(DsColors c, String unit) {
    final aspect = _imageSize == null ? 4 / 3 : _imageSize!.width / _imageSize!.height;
    final hint = _tool == _Tool.scale
        ? (_ref.isEmpty ? 'Tap both ends of something of known length (e.g. a tape measure).' : 'Tap the other end.')
        : _outline.isNotEmpty && widget.inspection.review == null
        ? 'The detected damage area is outlined. Tap to add points, or clear and redraw.'
        : unit == 'm2'
        ? 'Tap the corners of the damaged area to outline it.'
        : 'Tap along the crack or joint to measure its length.';
    return [
      if (widget.photos.length > 1) ...[
        Text(
          'Measure on photo',
          style: DsText.small.copyWith(fontWeight: FontWeight.w600, color: c.textStrong),
        ),
        const SizedBox(height: DsSpace.s2),
        Wrap(
          spacing: DsSpace.s2,
          runSpacing: DsSpace.s2,
          children: [
            for (var n = 0; n < widget.photos.length; n++)
              DsChip(
                'Photo ${n + 1}',
                selected: n == _photoIndex,
                onTap: () {
                  if (n == _photoIndex) return;
                  setState(() {
                    _photoIndex = n;
                    _imageSize = null;
                    _outline = _detectedOutline();
                    _ref.clear();
                    _tool = _Tool.scale;
                  });
                  unawaited(_decodeSize(widget.photos[n]));
                },
              ),
          ],
        ),
        const SizedBox(height: DsSpace.s3),
      ],
      DsSegmented<_Tool>(
        options: const {_Tool.scale: '1 · Scale', _Tool.outline: '2 · Outline'},
        value: _tool,
        onChanged: (t) => setState(() => _tool = t),
      ),
      const SizedBox(height: DsSpace.s3),
      Text(
        hint,
        style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400),
      ),
      const SizedBox(height: DsSpace.s3),
      ClipRRect(
        borderRadius: BorderRadius.circular(DsRadius.lg),
        child: AspectRatio(
          aspectRatio: aspect,
          child: LayoutBuilder(
            builder: (context, box) => GestureDetector(
              onTapUp: (d) =>
                  _tap(Measure.clamp01(Offset(d.localPosition.dx / box.maxWidth, d.localPosition.dy / box.maxHeight))),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.memory(_photo!, fit: BoxFit.fill, gaplessPlayback: true),
                  CustomPaint(
                    painter: _OverlayPainter(
                      outline: _outline,
                      ref: _ref,
                      closed: unit == 'm2',
                      outlineColor: DsAccent.orange,
                      refColor: DsAccent.blue,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: DsSpace.s3),
      Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: DsTextField(
              label: 'Reference length',
              controller: _refLength,
              suffix: 'm',
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
              onChanged: (_) => setState(() {}),
            ),
          ),
          const SizedBox(width: DsSpace.s2),
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: DsIconButton(
              icon: DsIcons.undo,
              tooltip: 'Undo point',
              onPressed: () => setState(() {
                if (_tool == _Tool.outline && _outline.isNotEmpty) {
                  _outline = _outline.sublist(0, _outline.length - 1);
                } else if (_ref.isNotEmpty) {
                  _ref.removeLast();
                  _tool = _Tool.scale;
                }
              }),
            ),
          ),
          const SizedBox(width: DsSpace.s2),
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: DsIconButton(
              icon: DsIcons.trash,
              tooltip: 'Clear all',
              variant: DsButtonVariant.danger,
              onPressed: () => setState(() {
                _outline = [];
                _ref.clear();
                _tool = _Tool.scale;
              }),
            ),
          ),
        ],
      ),
    ];
  }

  List<Widget> _fieldTools(String unit) => [
    DsTextField(
      label: unit == 'unit' ? 'Count' : 'Field measurement',
      controller: _fieldQty,
      suffix: Fmt.unit(unit),
      hint: 'Measurements taken directly on site are accepted too.',
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
      onChanged: (_) => setState(() {}),
    ),
  ];
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: DsSpace.s2),
    child: Text(
      text,
      style: DsText.small.copyWith(fontWeight: FontWeight.w600, color: context.ds.textStrong),
    ),
  );
}

class _OverlayPainter extends CustomPainter {
  _OverlayPainter({
    required this.outline,
    required this.ref,
    required this.closed,
    required this.outlineColor,
    required this.refColor,
  });

  final List<Offset> outline;
  final List<Offset> ref;
  final bool closed;
  final Color outlineColor;
  final Color refColor;

  @override
  void paint(Canvas canvas, Size size) {
    Offset px(Offset n) => Offset(n.dx * size.width, n.dy * size.height);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final dot = Paint();
    final halo = Paint()..color = Colors.white;

    if (outline.isNotEmpty) {
      final path = Path()..moveTo(px(outline.first).dx, px(outline.first).dy);
      for (final p in outline.skip(1)) {
        path.lineTo(px(p).dx, px(p).dy);
      }
      if (closed && outline.length >= 3) {
        path.close();
        canvas.drawPath(path, Paint()..color = outlineColor.withValues(alpha: .25));
      }
      canvas.drawPath(path, stroke..color = outlineColor);
      for (final p in outline) {
        canvas.drawCircle(px(p), 6, halo);
        canvas.drawCircle(px(p), 4, dot..color = outlineColor);
      }
    }
    if (ref.isNotEmpty) {
      if (ref.length == 2) canvas.drawLine(px(ref[0]), px(ref[1]), stroke..color = refColor);
      for (final p in ref) {
        canvas.drawCircle(px(p), 7, halo);
        canvas.drawCircle(px(p), 5, dot..color = refColor);
      }
    }
  }

  @override
  bool shouldRepaint(_OverlayPainter old) =>
      old.outline != outline || old.ref.length != ref.length || old.closed != closed;
}
