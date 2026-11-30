import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/services.dart';
import '../../core/design/design.dart';
import '../../core/util/amount_input.dart';
import '../../core/util/format.dart';
import '../../domain/cost_calculator.dart';
import '../../domain/models.dart';
import '../inspection/damage_overlay.dart';
import '../catalog/rate_card_screen.dart';
import '../inspection/status_ui.dart';
import 'measure.dart';

/// 07 · The inspector approves the damages for the report: every polygon
/// from detection (as edited), with its element, severity and quantity,
/// measured on the photo once its scale is calibrated, or entered from a
/// field measurement. Pops with the approved [Review].
class ApproveScreen extends StatefulWidget {
  const ApproveScreen({super.key, required this.inspection, required this.photos, this.initialPhoto = 0});

  final Inspection inspection;
  final List<Uint8List> photos;
  final int initialPhoto;

  @override
  State<ApproveScreen> createState() => _ApproveScreenState();
}

/// One finding being reviewed.
class _Draft {
  _Draft(this.finding, this.index)
    : component = finding.component ?? objectElements.last,
      severity = finding.severity,
      material = finding.material ?? ObjectMaterial.other;

  final DamageFinding finding;

  /// Index in the detection's findings.
  final int index;
  bool include = true;
  String component;
  Severity severity;
  ObjectMaterial material;

  /// Quantity typed in from the field instead of measured on the photo.
  bool manual = false;
  final qty = TextEditingController();
}

class _ApproveScreenState extends State<ApproveScreen> {
  late final List<_Draft> _drafts = [
    for (final (n, f) in (widget.inspection.detection?.findings ?? const <DamageFinding>[]).indexed) _Draft(f, n),
  ];
  late int _photo = widget.photos.isEmpty ? 0 : widget.initialPhoto.clamp(0, widget.photos.length - 1);

  /// Reference segment per photo (up to two points, normalized).
  final _refs = <int, List<Offset>>{};
  final _refLength = <int, TextEditingController>{};
  final _sizes = <int, Size>{};
  final _notes = TextEditingController();

  @override
  void initState() {
    super.initState();
    for (var n = 0; n < widget.photos.length; n++) {
      _decodeSize(n);
    }
  }

  @override
  void dispose() {
    for (final d in _drafts) {
      d.qty.dispose();
    }
    for (final c in _refLength.values) {
      c.dispose();
    }
    _notes.dispose();
    super.dispose();
  }

  Future<void> _decodeSize(int n) async {
    try {
      final codec = await ui.instantiateImageCodec(widget.photos[n]);
      final frame = await codec.getNextFrame();
      codec.dispose();
      final size = Size(frame.image.width.toDouble(), frame.image.height.toDouble());
      frame.image.dispose();
      if (mounted) setState(() => _sizes[n] = size);
    } catch (_) {
      // Undecodable photo: its damages need field measurements.
    }
  }

  TextEditingController _lengthFor(int photo) => _refLength.putIfAbsent(photo, TextEditingController.new);

  RateCard? get _card {
    final s = ServicesScope.of(context);
    return s.rateCards[widget.inspection.currency];
  }

  List<RateOverride> get _overrides => ServicesScope.of(context).rateOverrides;

  /// This damage's rate: the inspector's most specific custom rate, else the card's.
  ResolvedRate? _rate(_Draft d) =>
      _card?.rateFor(d.finding.type, element: d.component, name: d.finding.name, overrides: _overrides);

  String? _unit(_Draft d) => _rate(d)?.unit;

  Future<void> _customRate(_Draft d) async {
    final card = _card;
    if (card == null) return;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => ServicesScope(
        services: ServicesScope.of(context),
        child: _RateSheet(draft: d, card: card, current: _rate(d)),
      ),
    );
    if (saved == true && mounted) setState(() {});
  }

  /// Accepts "1.5" and "1,250.5"; a lone comma ("1,5") is read as a decimal point.
  static double? _parse(String s) {
    final t = s.trim();
    final normalized = t.contains('.') ? t.replaceAll(',', '') : t.replaceAll(',', '.');
    final value = double.tryParse(normalized);
    return value != null && value.isFinite ? value : null;
  }

  double? _mPerPx(int photo) {
    final ref = _refs[photo], size = _sizes[photo];
    if (ref == null || ref.length < 2 || size == null) return null;
    return Measure.metresPerPixel((ref[0], ref[1]), _parse(_lengthFor(photo).text), size);
  }

  /// Quantity measured on the calibrated photo, in the rate's unit.
  double? _measured(_Draft d) {
    final unit = _unit(d), photo = d.finding.photoIndex;
    final k = _mPerPx(photo), size = _sizes[photo], outline = d.finding.outline;
    return switch (unit) {
      'unit' => 1,
      'm2' when k != null && size != null && outline.length >= 3 => Measure.round(Measure.area(outline, size, k)),
      'm' when k != null && size != null && outline.length >= 2 => Measure.round(Measure.length(outline, size, k)),
      _ => null,
    };
  }

  double? _quantity(_Draft d) => d.manual ? _parse(d.qty.text) : _measured(d);

  /// Why [d] cannot be approved yet, or null.
  String? _problem(_Draft d) {
    if (!d.include) return null;
    final unit = _unit(d);
    if (unit == null) {
      return 'No rate for ${d.finding.type.label} in ${widget.inspection.currency}. '
          'Set a custom rate, or leave this damage out.';
    }
    final q = _quantity(d);
    if (q == null || q <= 0) {
      return d.manual || d.finding.outline.isEmpty
          ? 'Enter the field measurement in ${Fmt.unit(unit)}.'
          : 'Set the scale on photo ${d.finding.photoIndex + 1}, or enter a field measurement.';
    }
    return null;
  }

  List<_Draft> get _included => _drafts.where((d) => d.include).toList();

  /// Every damage on [photo] is either excluded or has a valid rate and quantity.
  bool _photoReady(int photo) =>
      _drafts.where((d) => d.finding.photoIndex == photo).every((d) => _problem(d) == null);

  bool get _ready => _included.isNotEmpty && _included.every((d) => _problem(d) == null);

  Review _review() => Review(
    items: [
      for (final d in _included)
        ApprovedItem(
          type: d.finding.type,
          label: d.finding.name,
          component: d.component,
          material: d.material,
          severity: d.severity,
          photoIndex: d.finding.photoIndex,
          quantity: _quantity(d)!,
          unit: _unit(d)!,
          method: !d.manual && _unit(d) != 'unit' ? MeasureMethod.photo : MeasureMethod.field,
          outline: d.finding.outline,
          findingIndex: d.index,
        ),
    ],
    scales: [
      for (final MapEntry(key: photo, value: ref) in _refs.entries)
        if (ref.length == 2 && (_parse(_lengthFor(photo).text) ?? 0) > 0)
          PhotoScale(photoIndex: photo, reference: (ref[0], ref[1]), lengthM: _parse(_lengthFor(photo).text)!),
    ],
    notes: _notes.text.trim(),
  );

  void _tap(Offset normalized) => setState(() {
    final ref = _refs.putIfAbsent(_photo, () => []);
    if (ref.length == 2) ref.clear();
    ref.add(normalized);
  });

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    final card = _card;
    final onPhoto = _drafts.where((d) => d.finding.photoIndex == _photo).toList();
    final ready = _ready;
    final preview = ready && card != null
        ? card.estimate(_review(), additional: widget.inspection.additionalCosts, overrides: _overrides)
        : null;
    return Scaffold(
      appBar: AppBar(title: const Text('Approve damages')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.all(DsSpace.s4),
              children: [
                Text(
                  'Check each damage, set the photo scale to measure it, then approve. '
                  'The report is built only from what you approve.',
                  style: DsText.body.copyWith(color: c.textSubtle),
                ),
                const SizedBox(height: DsSpace.s4),
                if (widget.photos.length > 1) ...[
                  Wrap(
                    spacing: DsSpace.s2,
                    runSpacing: DsSpace.s2,
                    children: [
                      for (var n = 0; n < widget.photos.length; n++)
                        DsChip(
                          [
                            'Photo ${n + 1}',
                            '${_drafts.where((d) => d.finding.photoIndex == n).length} damage',
                            if (_mPerPx(n) != null) 'scaled',
                          ].join(' · '),
                          selected: n == _photo,
                          checked: _photoReady(n),
                          onTap: () => setState(() => _photo = n),
                        ),
                    ],
                  ),
                  const SizedBox(height: DsSpace.s3),
                ],
                if (widget.photos.isNotEmpty) ..._photoScale(c, onPhoto),
                const SizedBox(height: DsSpace.s5),
                Text(
                  'Damages on photo ${_photo + 1}',
                  style: DsText.bodyStrong.copyWith(color: c.textStrong),
                ),
                const SizedBox(height: DsSpace.s2),
                if (onPhoto.isEmpty)
                  Text('No damages on this photo.', style: DsText.body.copyWith(color: c.textSubtle))
                else
                  for (final d in onPhoto)
                    _DraftCard(
                      draft: d,
                      unit: _unit(d),
                      rate: _rate(d),
                      onCustomRate: card == null ? null : () => _customRate(d),
                      currency: widget.inspection.currency,
                      measured: _measured(d),
                      problem: _problem(d),
                      onChanged: () => setState(() {}),
                    ),
                const SizedBox(height: DsSpace.s4),
                DsTextField(label: 'Notes for the report', controller: _notes, placeholder: 'Optional'),
                const SizedBox(height: DsSpace.s5),
                DsPanel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '${_included.length} of ${_drafts.length} damages included',
                        style: DsText.bodyStrong.copyWith(color: c.textStrong),
                      ),
                      const SizedBox(height: DsSpace.s1),
                      Text(
                        preview != null
                            ? 'Estimated total ${Fmt.money(preview.total, preview.currency)} '
                                  '(the server prices it on approval).'
                            : card == null
                            ? 'There is no ${widget.inspection.currency} rate card yet. Create one to price these damages.'
                            : 'Every included damage needs a rate and a quantity.',
                        style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400),
                      ),
                      const SizedBox(height: DsSpace.s4),
                      if (card == null) ...[
                        DsButton(
                          label: 'Create ${widget.inspection.currency} rate card',
                          icon: DsIcons.coins,
                          size: DsButtonSize.lg,
                          block: true,
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute<bool>(builder: (_) => RateCardScreen(currency: widget.inspection.currency)),
                          ),
                        ),
                        const SizedBox(height: DsSpace.s2),
                      ],
                      DsButton(
                        label: 'Approve ${_included.length} damage${_included.length == 1 ? '' : 's'}',
                        icon: DsIcons.check,
                        size: DsButtonSize.lg,
                        block: true,
                        onPressed: ready && card != null ? () => Navigator.of(context).pop(_review()) : null,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _photoScale(DsColors c, List<_Draft> onPhoto) {
    final size = _sizes[_photo];
    final ref = _refs[_photo] ?? const <Offset>[];
    final k = _mPerPx(_photo);
    return [
      Text(
        k != null
            ? 'Scale set: 1 pixel = ${Fmt.num(k * 1000)} mm. Areas below are measured from it.'
            : ref.length < 2
            ? 'Set the scale: tap both ends of something of known length on the photo (a tape, a tile, a door).'
            : 'Enter the real length of the line you drew.',
        style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400),
      ),
      const SizedBox(height: DsSpace.s2),
      ClipRRect(
        borderRadius: BorderRadius.circular(DsRadius.lg),
        child: AspectRatio(
          aspectRatio: size == null ? 4 / 3 : size.width / size.height,
          child: LayoutBuilder(
            builder: (context, box) => GestureDetector(
              onTapUp: (d) =>
                  _tap(Measure.clamp01(Offset(d.localPosition.dx / box.maxWidth, d.localPosition.dy / box.maxHeight))),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.memory(widget.photos[_photo], fit: BoxFit.fill, gaplessPlayback: true),
                  CustomPaint(
                    painter: DamagePainter(findings: [for (final d in onPhoto) if (d.include) d.finding]),
                  ),
                  CustomPaint(painter: _ScalePainter([...ref])),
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
              label: 'Reference length on photo ${_photo + 1}',
              controller: _lengthFor(_photo),
              suffix: 'm',
              placeholder: 'e.g. 1.0',
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
              onChanged: (_) => setState(() {}),
            ),
          ),
          const SizedBox(width: DsSpace.s2),
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: DsIconButton(
              icon: DsIcons.trash,
              tooltip: 'Clear scale',
              variant: DsButtonVariant.danger,
              onPressed: ref.isEmpty ? null : () => setState(() => _refs.remove(_photo)),
            ),
          ),
        ],
      ),
    ];
  }
}

class _DraftCard extends StatelessWidget {
  const _DraftCard({
    required this.draft,
    required this.unit,
    required this.rate,
    required this.onCustomRate,
    required this.currency,
    required this.measured,
    required this.problem,
    required this.onChanged,
  });

  final _Draft draft;
  final String? unit;
  final ResolvedRate? rate;
  final VoidCallback? onCustomRate;
  final String currency;
  final double? measured;
  final String? problem;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    final d = draft;
    final f = d.finding;
    return Padding(
      padding: const EdgeInsets.only(bottom: DsSpace.s3),
      child: Container(
        padding: const EdgeInsets.all(DsSpace.s4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(DsRadius.lg),
          border: Border.all(color: d.include ? f.type.color : c.line, width: d.include ? 2 : 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(color: f.type.color, shape: BoxShape.circle),
                ),
                const SizedBox(width: DsSpace.s3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(f.name, style: DsText.bodyStrong.copyWith(color: c.textStrong)),
                      if (f.name != f.type.label)
                        Text(
                          f.type.label,
                          style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400),
                        ),
                    ],
                  ),
                ),
                DsSwitch(
                  value: d.include,
                  label: 'Include',
                  onChanged: (v) {
                    d.include = v;
                    onChanged();
                  },
                ),
              ],
            ),
            if (d.include) ...[
              const SizedBox(height: DsSpace.s3),
              Wrap(
                spacing: DsSpace.s3,
                runSpacing: DsSpace.s3,
                children: [
                  SizedBox(
                    width: 200,
                    child: DsSelect<String>(
                      label: 'Element',
                      value: d.component,
                      options: [for (final e in {...objectElements, d.component}) DsOption(e, e)],
                      onChanged: (v) {
                        d.component = v;
                        onChanged();
                      },
                    ),
                  ),
                  SizedBox(
                    width: 200,
                    child: DsSelect<Severity>(
                      label: 'Severity',
                      value: d.severity,
                      options: [for (final s in Severity.values) DsOption(s, s.label)],
                      onChanged: (v) {
                        d.severity = v;
                        onChanged();
                      },
                    ),
                  ),
                  SizedBox(
                    width: 200,
                    child: DsSelect<ObjectMaterial>(
                      label: 'Material',
                      value: d.material,
                      options: [for (final m in ObjectMaterial.values) DsOption(m, m.label)],
                      onChanged: (v) {
                        d.material = v;
                        onChanged();
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: DsSpace.s3),
              if (unit != null && !d.manual && measured != null)
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        unit == 'unit'
                            ? '1 ${Fmt.unit('unit')} (counted)'
                            : '${Fmt.qty(measured!, unit!)} measured on the photo',
                        style: DsText.bodyStrong.copyWith(color: c.textStrong),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        d.manual = true;
                        d.qty.text = Fmt.num(measured!).replaceAll(',', '');
                        onChanged();
                      },
                      child: const Text('Enter manually'),
                    ),
                  ],
                )
              else if (unit != null)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: DsTextField(
                        label: unit == 'unit' ? 'Count' : 'Field measurement',
                        controller: d.qty,
                        suffix: Fmt.unit(unit!),
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                        onChanged: (_) {
                          d.manual = true;
                          onChanged();
                        },
                      ),
                    ),
                    if (d.manual && f.outline.isNotEmpty)
                      TextButton(
                        onPressed: () {
                          d.manual = false;
                          d.qty.clear();
                          onChanged();
                        },
                        child: const Text('Use photo'),
                      ),
                  ],
                ),
              const SizedBox(height: DsSpace.s2),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      rate == null
                          ? 'No rate yet'
                          : '${rate!.custom ? 'Your rate' : 'Rate card'}: ${rate!.label}, '
                                '${Fmt.money(rate!.unitRate, currency)} / ${Fmt.unit(rate!.unit)} before the severity factor',
                      style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400),
                    ),
                  ),
                  if (onCustomRate != null)
                    TextButton(onPressed: onCustomRate, child: Text(rate?.custom == true ? 'Change rate' : 'Set custom rate')),
                ],
              ),
              if (problem != null) ...[
                const SizedBox(height: DsSpace.s2),
                Text(problem!, style: DsText.small.copyWith(color: c.danger)),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

enum _RateScope { damage, element }

/// Saves the inspector's own unit rate for this damage, its element, or the
/// whole damage type, reused in later inspections (users/{uid}/rateOverrides).
class _RateSheet extends StatefulWidget {
  const _RateSheet({required this.draft, required this.card, required this.current});
  final _Draft draft;
  final RateCard card;
  final ResolvedRate? current;

  @override
  State<_RateSheet> createState() => _RateSheetState();
}

class _RateSheetState extends State<_RateSheet> {
  late final _label = TextEditingController(text: widget.current?.label ?? widget.draft.finding.name);
  late final _rate = TextEditingController(
    text: widget.current == null ? '' : Fmt.num(widget.current!.unitRate, digits: widget.card.minorUnits),
  );
  final _source = TextEditingController();
  late _RateScope _scope = widget.draft.finding.name != widget.draft.finding.type.label ? _RateScope.damage : _RateScope.element;
  late String _unit = widget.card.items[widget.draft.finding.type]?.unit ?? widget.current?.unit ?? 'm2';
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _label.dispose();
    _rate.dispose();
    _source.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final rate = Fmt.parseAmount(_rate.text, decimals: widget.card.minorUnits);
    if (rate == null || rate < 0) return setState(() => _error = 'Enter the unit rate as a number.');
    if (_label.text.trim().isEmpty || _source.text.trim().isEmpty) {
      return setState(() => _error = 'Name the work item and say where the price comes from.');
    }
    final d = widget.draft;
    final o = RateOverride(
      id: '',
      currency: widget.card.currency,
      category: d.finding.type,
      element: d.component,
      name: _scope == _RateScope.damage ? d.finding.name : RateOverride.any,
      unit: _unit,
      unitRate: rate,
      label: _label.text.trim(),
      source: _source.text.trim(),
    );
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ServicesScope.of(context).saveRateOverride(o);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not save the rate: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    final d = widget.draft;
    final fixedUnit = widget.card.items[d.finding.type]?.unit;
    final type = d.finding.type.label.toLowerCase();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.all(DsSpace.s6),
        children: [
          Text('Your rate', style: DsText.h3.copyWith(color: c.textStrong)),
          const SizedBox(height: DsSpace.s1),
          Text(
            'Saved for reuse in ${widget.card.currency}. It replaces the rate card\'s default for this damage; '
            'edit the defaults in the rate card itself.',
            style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400),
          ),
          const SizedBox(height: DsSpace.s4),
          DsSelect<_RateScope>(
            label: 'Applies to',
            value: _scope,
            options: [
              if (d.finding.name != d.finding.type.label)
                DsOption(_RateScope.damage, '${d.finding.name} on ${d.component.toLowerCase()}'),
              DsOption(_RateScope.element, 'All $type on ${d.component.toLowerCase()}'),
            ],
            onChanged: (v) => setState(() => _scope = v),
          ),
          const SizedBox(height: DsSpace.s3),
          DsTextField(label: 'Work item', controller: _label, placeholder: 'e.g. Epoxy mortar patch repair'),
          const SizedBox(height: DsSpace.s3),
          if (fixedUnit == null) ...[
            DsSelect<String>(
              label: 'Unit',
              value: _unit,
              options: [for (final u in const ['m2', 'm', 'unit']) DsOption(u, Fmt.unit(u))],
              onChanged: (v) => setState(() => _unit = v),
            ),
            const SizedBox(height: DsSpace.s3),
          ],
          DsTextField(
            label: 'Unit rate',
            controller: _rate,
            suffix: '${widget.card.currency} / ${Fmt.unit(_unit)}',
            keyboardType: AmountInputFormatter.keyboard(widget.card.minorUnits),
            inputFormatters: [AmountInputFormatter(decimals: widget.card.minorUnits)],
          ),
          const SizedBox(height: DsSpace.s3),
          DsTextField(
            label: 'Price source',
            controller: _source,
            placeholder: 'e.g. Contractor quote no. 045, Nov 2026',
            error: _error,
          ),
          const SizedBox(height: DsSpace.s5),
          DsButton(label: 'Save rate', icon: DsIcons.coins, block: true, loading: _saving, onPressed: _saving ? null : _save),
        ],
      ),
    );
  }
}

/// The calibration segment: end points and the line between them.
class _ScalePainter extends CustomPainter {
  _ScalePainter(this.points);
  final List<Offset> points;

  @override
  void paint(Canvas canvas, Size size) {
    final px = [for (final p in points) Offset(p.dx * size.width, p.dy * size.height)];
    if (px.length == 2) {
      canvas.drawLine(
        px[0],
        px[1],
        Paint()
          ..color = DsAccent.blue
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round,
      );
    }
    for (final p in px) {
      canvas.drawCircle(p, 8, Paint()..color = Colors.white);
      canvas.drawCircle(p, 6, Paint()..color = DsAccent.blue);
    }
  }

  @override
  bool shouldRepaint(_ScalePainter old) =>
      old.points.length != points.length || [for (var i = 0; i < points.length; i++) old.points[i] != points[i]].any((x) => x);
}
