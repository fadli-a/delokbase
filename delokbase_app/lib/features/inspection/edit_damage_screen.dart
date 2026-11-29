import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../app/services.dart';
import '../../core/design/design.dart';
import '../../core/telemetry.dart';
import '../../domain/models.dart';
import 'damage_overlay.dart';
import 'damage_picker.dart';
import 'status_ui.dart';

/// Matches the server's limit on points per outline.
const maxOutlinePoints = 160;

/// The inspector corrects the AI's damage areas before review: drag a point
/// to move it, tap to add one, redraw an area from scratch, or delete a
/// finding that is not damage. Saved with `reviseFindings`.
class EditDamageScreen extends StatefulWidget {
  const EditDamageScreen({super.key, required this.inspection, required this.photos, this.initialPhoto = 0});

  final Inspection inspection;
  final List<Uint8List> photos;
  final int initialPhoto;

  @override
  State<EditDamageScreen> createState() => _EditDamageScreenState();
}

class _EditDamageScreenState extends State<EditDamageScreen> {
  late List<DamageFinding> _findings = [...?widget.inspection.detection?.findings];
  late int _photo = widget.initialPhoto.clamp(0, widget.photos.length - 1);
  int? _selected;
  int? _dragging;
  final _history = <List<DamageFinding>>[];
  bool _saving = false;
  Size? _imageSize;
  ImageStream? _stream;
  ImageStreamListener? _listener;

  /// Touch target around a point, in screen pixels.
  static const _grab = 22.0;

  @override
  void initState() {
    super.initState();
    _selected = _firstOnPhoto();
    _measure();
  }

  @override
  void dispose() {
    _unlisten();
    super.dispose();
  }

  bool get _changed => _history.isNotEmpty;

  List<int> get _onPhoto => [
    for (var n = 0; n < _findings.length; n++)
      if (_findings[n].photoIndex == _photo) n,
  ];

  int? _firstOnPhoto() => _onPhoto.firstOrNull;

  void _measure() {
    _unlisten();
    _imageSize = null;
    final bytes = widget.photos[_photo];
    final stream = MemoryImage(bytes).resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener((info, _) {
      final size = Size(info.image.width.toDouble(), info.image.height.toDouble());
      info.dispose();
      if (mounted && identical(bytes, widget.photos[_photo])) setState(() => _imageSize = size);
    }, onError: (_, _) {});
    stream.addListener(listener);
    _stream = stream;
    _listener = listener;
  }

  void _unlisten() {
    if (_listener case final l?) _stream?.removeListener(l);
    _stream = null;
    _listener = null;
  }

  void _remember() => _history.add([..._findings]);

  void _replace(int index, List<Offset> outline) {
    final f = _findings[index];
    Rect? box = f.box;
    if (outline.length >= 2) {
      var r = Rect.fromPoints(outline.first, outline.first);
      for (final p in outline) {
        r = r.expandToInclude(Rect.fromPoints(p, p));
      }
      box = r.width > 0 && r.height > 0 ? r : f.box;
    } else if (outline.isEmpty) {
      box = null;
    }
    _findings[index] = outline.isEmpty && box == null
        ? f.copyWith(clearGeometry: true, outlineSource: OutlineSource.edited)
        : f.copyWith(box: box, outline: outline, outlineSource: OutlineSource.edited);
  }

  Offset _norm(Offset local, Size size) =>
      Offset((local.dx / size.width).clamp(0.0, 1.0), (local.dy / size.height).clamp(0.0, 1.0));

  int? _vertexAt(Offset local, Size size) {
    final sel = _selected;
    if (sel == null) return null;
    final pts = _findings[sel].outline;
    int? best;
    var bestDist = _grab;
    for (var n = 0; n < pts.length; n++) {
      final d = (Offset(pts[n].dx * size.width, pts[n].dy * size.height) - local).distance;
      if (d <= bestDist) {
        best = n;
        bestDist = d;
      }
    }
    return best;
  }

  void _tap(Offset local, Size size) {
    if (_vertexAt(local, size) != null) return;
    final sel = _selected;
    final p = _norm(local, size);
    if (sel == null) {
      // Pick the finding whose box was tapped.
      for (final n in _onPhoto.reversed) {
        if (_findings[n].box?.contains(p) ?? false) {
          setState(() => _selected = n);
          return;
        }
      }
      return;
    }
    final f = _findings[sel];
    final pts = [...f.outline];
    if (pts.length >= maxOutlinePoints) {
      DsToast.show(context, 'An area can have at most $maxOutlinePoints points.', error: true);
      return;
    }
    if (f.type == DamageType.crack || pts.length < 3) {
      pts.add(p);
    } else {
      // Insert where it lengthens the polygon least, i.e. on the nearest edge.
      var at = pts.length;
      var cost = double.infinity;
      for (var n = 0; n < pts.length; n++) {
        final a = pts[n], b = pts[(n + 1) % pts.length];
        final c = (a - p).distance + (p - b).distance - (a - b).distance;
        if (c < cost) {
          cost = c;
          at = n + 1;
        }
      }
      pts.insert(at, p);
    }
    setState(() {
      _remember();
      _replace(sel, pts);
    });
  }

  void _panStart(Offset local, Size size) {
    final v = _vertexAt(local, size);
    if (v == null) return;
    _remember();
    _dragging = v;
  }

  void _panUpdate(Offset local, Size size) {
    final sel = _selected, v = _dragging;
    if (sel == null || v == null) return;
    final pts = [..._findings[sel].outline];
    pts[v] = _norm(local, size);
    setState(() => _replace(sel, pts));
  }

  void _undo() {
    if (_history.isEmpty) return;
    setState(() {
      _findings = _history.removeLast();
      if (_selected != null && _selected! >= _findings.length) _selected = _firstOnPhoto();
    });
  }

  void _redraw() {
    final sel = _selected;
    if (sel == null) return;
    setState(() {
      _remember();
      _replace(sel, const []);
    });
  }

  void _removeLastPoint() {
    final sel = _selected;
    if (sel == null || _findings[sel].outline.isEmpty) return;
    setState(() {
      _remember();
      final pts = [..._findings[sel].outline]..removeLast();
      _replace(sel, pts);
    });
  }

  /// Changes what the selected damage is (type, own name, element).
  Future<void> _changeType() async {
    final sel = _selected;
    if (sel == null) return;
    final f = _findings[sel];
    final choice = await pickDamage(context, element: f.component ?? objectElements.last);
    if (choice == null || !mounted) return;
    setState(() {
      _remember();
      _findings[sel] = f.copyWith(
        type: choice.type,
        label: choice.label,
        clearLabel: choice.label == null,
        component: choice.element,
      );
    });
  }

  /// A damage the model missed: pick what it is, then draw it on the photo.
  Future<void> _addDamage() async {
    final onPhoto = _onPhoto;
    final element = onPhoto.isEmpty ? objectElements.first : (_findings[onPhoto.first].component ?? objectElements.last);
    final choice = await pickDamage(context, element: element);
    if (choice == null || !mounted) return;
    setState(() {
      _remember();
      _findings.add(
        DamageFinding(
          type: choice.type,
          severity: Severity.moderate,
          description: 'Added by the inspector',
          confidence: 1,
          component: choice.element,
          label: choice.label,
          photoIndex: _photo,
          outlineSource: OutlineSource.edited,
        ),
      );
      _selected = _findings.length - 1;
    });
  }

  Future<void> _delete() async {
    final sel = _selected;
    if (sel == null) return;
    final f = _findings[sel];
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove this finding?'),
        content: Text('${f.type.label} on photo ${f.photoIndex + 1} will be removed from the report.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Remove')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _remember();
      _findings.removeAt(sel);
      _selected = _firstOnPhoto();
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await ServicesScope.of(context).backend.reviseFindings(widget.inspection.id, _findings);
      Telemetry.event('findings_revised', {
        'before': widget.inspection.detection?.findings.length ?? 0,
        'after': _findings.length,
      });
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) DsToast.show(context, 'Could not save the changes: $e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<bool> _confirmDiscard() async {
    if (!_changed) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard your changes?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep editing')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Discard')),
        ],
      ),
    );
    return ok == true;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    final size = _imageSize;
    final onPhoto = _onPhoto;
    final sel = _selected;
    final selFinding = sel == null ? null : _findings[sel];
    return PopScope(
      canPop: !_changed,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmDiscard() && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Edit damage areas')),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(
                padding: const EdgeInsets.all(DsSpace.s4),
                children: [
                  if (widget.photos.length > 1) ...[
                    Wrap(
                      spacing: DsSpace.s2,
                      runSpacing: DsSpace.s2,
                      children: [
                        for (var n = 0; n < widget.photos.length; n++)
                          DsChip(
                            'Photo ${n + 1}',
                            selected: n == _photo,
                            onTap: () {
                              if (n == _photo) return;
                              setState(() {
                                _photo = n;
                                _selected = _firstOnPhoto();
                              });
                              _measure();
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: DsSpace.s3),
                  ],
                  Text(
                    selFinding == null
                        ? 'Select a finding below, or tap its box on the photo.'
                        : selFinding.outline.isEmpty
                        ? (selFinding.type == DamageType.crack
                              ? 'Tap along the crack to draw it.'
                              : 'Tap around the damaged area to draw it.')
                        : 'Drag a point to move it. Tap to add a point.',
                    style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400),
                  ),
                  const SizedBox(height: DsSpace.s3),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(DsRadius.lg),
                    child: AspectRatio(
                      aspectRatio: size == null ? 4 / 3 : size.width / size.height,
                      child: LayoutBuilder(
                        builder: (context, box) {
                          final area = box.biggest;
                          return GestureDetector(
                            onTapUp: (d) => _tap(d.localPosition, area),
                            onPanStart: (d) => _panStart(d.localPosition, area),
                            onPanUpdate: (d) => _panUpdate(d.localPosition, area),
                            onPanEnd: (_) => _dragging = null,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                Image.memory(widget.photos[_photo], fit: BoxFit.fill, gaplessPlayback: true),
                                CustomPaint(
                                  painter: DamagePainter(findings: [for (final n in onPhoto) _findings[n]]),
                                ),
                                if (selFinding != null)
                                  CustomPaint(painter: _Handles(selFinding, dragging: _dragging)),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: DsSpace.s3),
                  Row(
                    children: [
                      DsIconButton(icon: DsIcons.undo, tooltip: 'Undo', onPressed: _changed ? _undo : null),
                      const SizedBox(width: DsSpace.s2),
                      Expanded(
                        child: DsButton(
                          label: 'Remove last point',
                          variant: DsButtonVariant.secondary,
                          size: DsButtonSize.sm,
                          onPressed: selFinding?.outline.isNotEmpty == true ? _removeLastPoint : null,
                        ),
                      ),
                      const SizedBox(width: DsSpace.s2),
                      Expanded(
                        child: DsButton(
                          label: 'Redraw',
                          icon: DsIcons.refresh,
                          variant: DsButtonVariant.secondary,
                          size: DsButtonSize.sm,
                          onPressed: selFinding?.outline.isNotEmpty == true ? _redraw : null,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: DsSpace.s5),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Findings on photo ${_photo + 1}',
                          style: DsText.small.copyWith(fontWeight: FontWeight.w600, color: c.textStrong),
                        ),
                      ),
                      DsButton(
                        label: 'Add damage',
                        icon: DsIcons.addArea,
                        size: DsButtonSize.sm,
                        variant: DsButtonVariant.secondary,
                        onPressed: _addDamage,
                      ),
                    ],
                  ),
                  const SizedBox(height: DsSpace.s2),
                  if (onPhoto.isEmpty)
                    Text('No findings on this photo.', style: DsText.body.copyWith(color: c.textSubtle))
                  else
                    for (final n in onPhoto)
                      _FindingTile(
                        finding: _findings[n],
                        selected: n == sel,
                        onTap: () => setState(() => _selected = n),
                        onDelete: n == sel ? _delete : null,
                        onChangeType: n == sel ? _changeType : null,
                      ),
                  const SizedBox(height: DsSpace.s6),
                  DsButton(
                    label: 'Save changes',
                    icon: DsIcons.check,
                    size: DsButtonSize.lg,
                    block: true,
                    loading: _saving,
                    onPressed: _changed && !_saving ? _save : null,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Draggable points of the selected finding.
class _Handles extends CustomPainter {
  _Handles(this.finding, {this.dragging});
  final DamageFinding finding;
  final int? dragging;

  @override
  void paint(Canvas canvas, Size size) {
    final color = finding.type.color;
    for (var n = 0; n < finding.outline.length; n++) {
      final p = Offset(finding.outline[n].dx * size.width, finding.outline[n].dy * size.height);
      final r = n == dragging ? 9.0 : 7.0;
      canvas.drawCircle(p, r + 2, Paint()..color = Colors.white);
      canvas.drawCircle(p, r, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_Handles old) => old.finding != finding || old.dragging != dragging;
}

class _FindingTile extends StatelessWidget {
  const _FindingTile({
    required this.finding,
    required this.selected,
    required this.onTap,
    this.onDelete,
    this.onChangeType,
  });
  final DamageFinding finding;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onDelete;
  final VoidCallback? onChangeType;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    final f = finding;
    return Padding(
      padding: const EdgeInsets.only(bottom: DsSpace.s2),
      child: Material(
        color: selected ? c.surface : Colors.transparent,
        borderRadius: BorderRadius.circular(DsRadius.md),
        child: InkWell(
          borderRadius: BorderRadius.circular(DsRadius.md),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(DsSpace.s3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(DsRadius.md),
              border: Border.all(color: selected ? f.type.color : c.line, width: selected ? 2 : 1),
            ),
            child: Row(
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
                      Text(
                        [
                          if (f.name != f.type.label) f.type.label,
                          ?f.component,
                          if (f.outline.isEmpty) 'no area drawn' else '${f.outline.length} points',
                          if (f.outline.isNotEmpty) ?f.outlineSource?.label.toLowerCase(),
                        ].join(' · '),
                        style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400),
                      ),
                    ],
                  ),
                ),
                f.severity.badge(),
                if (onChangeType != null) ...[
                  const SizedBox(width: DsSpace.s2),
                  DsIconButton(
                    icon: DsIcons.edit,
                    tooltip: 'Change damage type',
                    size: DsButtonSize.sm,
                    onPressed: onChangeType,
                  ),
                ],
                if (onDelete != null) ...[
                  const SizedBox(width: DsSpace.s2),
                  DsIconButton(
                    icon: DsIcons.trash,
                    tooltip: 'Remove finding',
                    size: DsButtonSize.sm,
                    variant: DsButtonVariant.danger,
                    onPressed: onDelete,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
