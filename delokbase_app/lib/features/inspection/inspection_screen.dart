import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../../app/services.dart';
import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../../domain/models.dart';
import '../../domain/services.dart';
import '../review/review_screen.dart';
import 'pipeline.dart';
import 'report_chat.dart';
import '../../core/telemetry.dart';
import '../../core/util/download.dart';
import 'damage_overlay.dart';
import 'edit_damage_screen.dart';
import 'status_ui.dart';

/// One inspection from detection to shared report (blocks 05–10).
class InspectionScreen extends StatefulWidget {
  const InspectionScreen({super.key, required this.inspectionId});
  final String inspectionId;

  @override
  State<InspectionScreen> createState() => _InspectionScreenState();
}

class _InspectionScreenState extends State<InspectionScreen> {
  late final AppServices _s = ServicesScope.of(context);
  late final InspectionPipeline _pipeline = InspectionPipeline(_s);
  late final Stream<Inspection> _stream = _s.backend.watchInspection(widget.inspectionId);

  List<Uint8List>? _photos;
  int _selected = 0;
  List<GuidanceExcerpt> _excerpts = const [];
  String? _busy; // which action is running
  bool _guidanceRequested = false;

  String? _photoError;

  /// Damage overlay on the photo (segmentation), on by default.
  bool _overlay = true;
  bool _loadingPhotos = false;
  int _loadedSlots = 0;

  Future<void> _loadPhotos() async {
    if (_loadingPhotos || !mounted) return;
    setState(() {
      _loadingPhotos = true;
      _photoError = null;
    });
    try {
      final photos = await _s.backend.loadPhotos(widget.inspectionId);
      if (mounted) setState(() => _photos = photos);
    } catch (e) {
      if (mounted) setState(() => _photoError = 'Could not load inspection photos: $e');
    } finally {
      if (mounted) setState(() => _loadingPhotos = false);
    }
  }

  Future<void> _guard(String key, Future<void> Function() action) async {
    if (!mounted || _busy != null) return;
    setState(() => _busy = key);
    try {
      await action();
    } on LeaseException catch (e) {
      if (mounted) DsToast.show(context, e.message, error: true);
    } catch (e) {
      if (mounted) DsToast.show(context, 'Failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _detect() => _guard('detect', () => _pipeline.detect(widget.inspectionId, photos: _photos));

  Future<void> _guidance(Inspection i) => _guard('guidance', () async {
    final type = i.review?.damageType ?? i.primaryFinding?.type ?? DamageType.other;
    final (_, excerpts) = await _pipeline.guidance(
      i.id,
      type: type,
      component: i.review?.component ?? i.primaryFinding?.component ?? objectElements.last,
      material: i.review?.material ?? i.primaryFinding?.material ?? ObjectMaterial.other,
      severity: i.review?.severity ?? i.primaryFinding?.severity ?? Severity.moderate,
      description: i.primaryFinding?.description,
    );
    if (mounted) setState(() => _excerpts = excerpts);
  });

  Future<void> _review(Inspection i) async {
    final review = await Navigator.of(context).push<Review>(
      MaterialPageRoute(
        builder: (_) => ReviewScreen(inspection: i, photos: _photos ?? const [], initialPhoto: _selected),
      ),
    );
    if (review == null || !mounted) return;
    final preview = _s.rateCardFor(i.currency).estimate(review, additional: i.additionalCosts);
    await DsSheet.show<void>(
      context,
      title: 'Confirm estimate',
      confirmLabel: 'Approve & calculate',
      onConfirm: () {
        Navigator.of(context).pop();
        unawaited(
          _guard('estimate', () async {
            // Guidance should follow the type and material the inspector confirmed.
            final f = i.primaryFinding;
            if (i.guidance == null ||
                (review.damageType != f?.type ||
                    review.material != f?.material ||
                    review.component != f?.component ||
                    review.severity != f?.severity)) {
              final (_, ex) = await _pipeline.guidance(
                i.id,
                type: review.damageType,
                component: review.component,
                material: review.material,
                severity: review.severity,
                description: review.notes,
              );
              if (mounted) setState(() => _excerpts = ex);
            }
            await _pipeline.estimate(i, review);
          }),
        );
      },
      body: (context) => _EstimateTable(estimate: preview, review: review),
    );
  }

  Future<void> _confirmNoDamage(Inspection i) async {
    await DsSheet.show<void>(
      context,
      title: 'Confirm no damage',
      confirmLabel: 'Approve report',
      body: (_) => const Text(
        'Confirm that you reviewed the inspection photos and found no visible damage. The report will record zero repair cost.',
      ),
      onConfirm: () {
        Navigator.of(context).pop();
        unawaited(
          _guard('estimate', () async {
            await _s.backend.prepareReport(i.id, null, null);
          }),
        );
      },
    );
  }

  Future<void> _report(Inspection i) => _guard('report', () async {
    await _pipeline.report(i, photos: _photos);
    if (mounted) DsToast.show(context, 'Report saved');
  });

  Future<void> _share(Inspection i) => _guard('share', () async {
    final pdf = await _s.backend.loadReport(i.id);
    await Printing.sharePdf(bytes: pdf, filename: 'delokbase-${i.id}.pdf');
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: Padding(
          padding: const EdgeInsets.only(left: DsSpace.s2),
          child: Center(
            child: DsIconButton(
              icon: DsIcons.arrowLeft,
              tooltip: 'Back',
              size: DsButtonSize.sm,
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ),
        ),
        title: const Text('Inspection'),
      ),
      body: StreamBuilder<Inspection>(
        stream: _stream,
        builder: (context, snap) {
          final i = snap.data;
          if (i == null) {
            return Center(child: snap.hasError ? Text('${snap.error}') : const DsSpinner());
          }
          if (i.status != InspectionStatus.awaitingUpload && i.photoCount > _loadedSlots) {
            _loadedSlots = i.photoCount;
            WidgetsBinding.instance.addPostFrameCallback((_) => _loadPhotos());
          }
          // 06 runs by itself once findings arrive.
          if (i.status == InspectionStatus.reviewReady &&
              i.guidance == null &&
              !_guidanceRequested &&
              i.primaryFinding != null) {
            _guidanceRequested = true;
            WidgetsBinding.instance.addPostFrameCallback((_) => _guidance(i));
          }
          // The report chat floats over the page (Messenger-style chat head).
          return Stack(
            children: [
              SafeArea(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: ListView(
                      // Bottom room so the chat head never covers the last buttons.
                      padding: const EdgeInsets.fromLTRB(DsSpace.s4, 0, DsSpace.s4, 112),
                      children: [
                        if (_photoError != null)
                          ListTile(
                            title: Text(_photoError!),
                            trailing: TextButton(onPressed: _loadPhotos, child: const Text('Retry')),
                          ),
                        _Header(
                          inspection: i,
                          photos: _photos,
                          selected: _selected,
                          onSelect: (n) => setState(() => _selected = n),
                          overlay: _overlay,
                          onOverlay: (v) => setState(() => _overlay = v),
                        ),
                        const SizedBox(height: DsSpace.s8),
                        _Section(
                          number: '05',
                          title: 'Damage detection',
                          icon: DsIcons.scan,
                          trailing: i.detection == null ? null : DsBadge(engineLabel(i.detection!.engine)),
                          child: _Findings(
                            inspection: i,
                            busy: _busy == 'detect',
                            onDetect:
                                _busy == null &&
                                    (i.status == InspectionStatus.queued || i.status == InspectionStatus.detecting) &&
                                    _photos?.isNotEmpty == true
                                ? _detect
                                : null,
                            onShowPhoto: (n) => setState(() => _selected = n),
                            onEdit:
                                _busy == null &&
                                    i.status == InspectionStatus.reviewReady &&
                                    i.detection?.findings.isNotEmpty == true &&
                                    _photos?.isNotEmpty == true
                                ? () => Navigator.of(context).push(
                                    MaterialPageRoute<bool>(
                                      settings: const RouteSettings(name: 'edit_damage'),
                                      builder: (_) =>
                                          EditDamageScreen(inspection: i, photos: _photos!, initialPhoto: _selected),
                                    ),
                                  )
                                : null,
                          ),
                        ),
                        _Section(
                          number: '06',
                          title: 'Repair guidance',
                          icon: DsIcons.book,
                          trailing: i.guidance == null ? null : DsBadge(engineLabel(i.guidance!.engine)),
                          child: _Guidance(
                            inspection: i,
                            excerpts: _excerpts,
                            busy: _busy == 'guidance',
                            onGenerate:
                                _busy == null && i.status == InspectionStatus.reviewReady && i.primaryFinding != null
                                ? () => _guidance(i)
                                : null,
                          ),
                        ),
                        _Section(
                          number: '07 · 08',
                          title: 'Review, measure & estimate',
                          icon: DsIcons.ruler,
                          child: _ReviewAndCost(
                            inspection: i,
                            busy: _busy == 'estimate',
                            onNoDamage:
                                _busy == null &&
                                    i.status == InspectionStatus.reviewReady &&
                                    i.detection?.findings.isEmpty == true
                                ? () => _confirmNoDamage(i)
                                : null,
                            onReview:
                                _busy == null &&
                                    i.status == InspectionStatus.reviewReady &&
                                    _s.rateCards.containsKey(i.currency)
                                ? () => _review(i)
                                : null,
                          ),
                        ),
                        _Section(
                          number: '09 · 10',
                          title: 'PDF report',
                          icon: DsIcons.file,
                          child: _Report(
                            inspection: i,
                            busy: _busy,
                            onGenerate: _busy == null && i.status == InspectionStatus.reportPending
                                ? () => _report(i)
                                : null,
                            onShare: _busy == null && i.status == InspectionStatus.reported ? () => _share(i) : null,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              ReportChat(inspection: i),
            ],
          );
        },
      ),
    );
  }
}

/// Saves the shown photo with its damage areas burned in (web).
class _DownloadAnnotated extends StatefulWidget {
  const _DownloadAnnotated({required this.inspection, required this.photo, required this.index, required this.findings});
  final Inspection inspection;
  final Uint8List photo;
  final int index;
  final List<DamageFinding> findings;

  @override
  State<_DownloadAnnotated> createState() => _DownloadAnnotatedState();
}

class _DownloadAnnotatedState extends State<_DownloadAnnotated> {
  bool _busy = false;

  Future<void> _download() async {
    setState(() => _busy = true);
    try {
      final png = await annotatePhoto(widget.photo, widget.findings);
      final name = widget.inspection.objectName.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-').toLowerCase();
      await downloadBytes(png, filename: 'delokbase-$name-photo-${widget.index + 1}.png', mimeType: 'image/png');
      Telemetry.event('annotated_photo_downloaded');
    } catch (e) {
      if (mounted) DsToast.show(context, 'Could not prepare the photo: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Tooltip(
      message: 'Download annotated photo',
      child: Semantics(
        button: true,
        label: 'Download annotated photo',
        excludeSemantics: true,
        child: GestureDetector(
          onTap: _busy ? null : _download,
          child: Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: c.bg.withValues(alpha: .92),
              shape: BoxShape.circle,
              boxShadow: DsShadow.sh1,
            ),
            child: _busy
                ? DsSpinner(size: 14, color: c.textStrong)
                : DsIcon(DsIcons.receive, size: 16, color: c.textStrong),
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.inspection,
    required this.photos,
    required this.selected,
    required this.onSelect,
    required this.overlay,
    required this.onOverlay,
  });
  final Inspection inspection;
  final bool overlay;
  final ValueChanged<bool> onOverlay;
  final List<Uint8List>? photos;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    final i = inspection;
    final shown = photos == null || photos!.isEmpty ? 0 : selected.clamp(0, photos!.length - 1);
    final onPhoto = [...?i.detection?.findings.where((f) => f.photoIndex == shown)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(DsRadius.xl),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: photos == null || photos!.isEmpty
                ? const DsSkeleton(radius: DsRadius.xl)
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      DamagePhoto(
                        bytes: photos![shown],
                        findings: onPhoto,
                        showOverlay: overlay,
                      ),
                      if (onPhoto.any((f) => f.box != null || f.outline.isNotEmpty))
                        Positioned(
                          left: DsSpace.s3,
                          top: DsSpace.s3,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              OverlayToggle(value: overlay, onChanged: onOverlay, count: onPhoto.length),
                              if (canDownloadFiles) ...[
                                const SizedBox(width: DsSpace.s2),
                                _DownloadAnnotated(inspection: i, photo: photos![shown], index: shown, findings: onPhoto),
                              ],
                            ],
                          ),
                        ),
                      if (photos!.length > 1)
                        Positioned(
                          right: DsSpace.s3,
                          top: DsSpace.s3,
                          child: DsBadge('Photo ${selected + 1} of ${photos!.length}'),
                        ),
                    ],
                  ),
          ),
        ),
        if (photos != null && photos!.length > 1) ...[
          const SizedBox(height: DsSpace.s2),
          SizedBox(
            height: 56,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: photos!.length,
              separatorBuilder: (_, _) => const SizedBox(width: DsSpace.s2),
              itemBuilder: (context, n) => Semantics(
                button: true,
                selected: n == selected,
                label: 'Photo ${n + 1}',
                child: GestureDetector(
                  onTap: () => onSelect(n),
                  child: AnimatedContainer(
                    duration: DsMotion.base,
                    width: 56,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(DsRadius.sm),
                      border: Border.all(color: n == selected ? c.textStrong : Colors.transparent, width: 2),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(DsRadius.sm - 2),
                      child: Image.memory(photos![n], fit: BoxFit.cover, cacheWidth: 120),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: DsSpace.s5),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(i.objectName, style: DsText.h2.copyWith(color: c.textStrong, fontSize: 28)),
                  const SizedBox(height: DsSpace.s1),
                  Text(
                    [
                      if (i.location.isNotEmpty) i.location,
                      Fmt.date(i.inspectedAt ?? i.createdAt),
                      if (i.weather != null) i.weather!.label,
                      if (i.inspectorName.isNotEmpty) 'by ${i.inspectorName}',
                    ].join(' · '),
                    style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400),
                  ),
                ],
              ),
            ),
            const SizedBox(width: DsSpace.s3),
            i.status.badge(),
          ],
        ),
        const SizedBox(height: DsSpace.s4),
        DsSteps(total: InspectionStatus.stepCount, done: i.status.step),
        if (i.error != null) ...[
          const SizedBox(height: DsSpace.s3),
          Text(i.error!, style: DsText.small.copyWith(color: c.danger)),
        ],
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.number, required this.title, required this.icon, required this.child, this.trailing});
  final String number;
  final String title;
  final DsIcons icon;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Padding(
      padding: const EdgeInsets.only(bottom: DsSpace.s4),
      child: DsCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                DsAvatar(icon: icon, color: c.surface, foreground: c.textStrong, square: true, size: 36),
                const SizedBox(width: DsSpace.s3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(number, style: DsText.mono(size: 11).copyWith(color: c.info)),
                      Text(title, style: DsText.bodyStrong.copyWith(color: c.textStrong)),
                    ],
                  ),
                ),
                ?trailing,
              ],
            ),
            const SizedBox(height: DsSpace.s4),
            child,
          ],
        ),
      ),
    );
  }
}

class _Findings extends StatelessWidget {
  const _Findings({
    required this.inspection,
    required this.busy,
    required this.onDetect,
    required this.onShowPhoto,
    this.onEdit,
  });
  final Inspection inspection;
  final bool busy;
  final VoidCallback? onDetect;
  final ValueChanged<int> onShowPhoto;

  /// Opens the damage-area editor (review only).
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    final i = inspection;
    final findings = i.detection?.findings ?? const <DamageFinding>[];
    if (i.detection == null) {
      final waiting = i.status == InspectionStatus.detecting;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            waiting
                ? 'Another device is running detection. Its lease expires if it disconnects.'
                : i.status == InspectionStatus.awaitingUpload
                ? 'Waiting for all inspection photos to finish uploading.'
                : i.status == InspectionStatus.failed
                ? 'Detection could not be completed.'
                : 'The photos are queued. Run detection from this device.',
            style: DsText.body,
          ),
          const SizedBox(height: DsSpace.s4),
          Align(
            alignment: Alignment.centerLeft,
            child: DsButton(label: 'Detect now', icon: DsIcons.sparkle, loading: busy, onPressed: onDetect),
          ),
        ],
      );
    }
    if (findings.isEmpty) {
      return Text('The model found no visible damage. Check on site anyway.', style: DsText.body);
    }
    return Column(
      children: [
        for (final f in findings)
          DsListRow(
            padding: const EdgeInsets.symmetric(vertical: DsSpace.s2),
            leading: DsAvatar(icon: DsIcons.scan, color: f.type.color, square: true),
            title: [f.type.label, ?f.material?.label, ?f.component].join(' · '),
            subtitle: i.photoCount > 1 ? 'Photo ${f.photoIndex + 1} · ${f.description}' : f.description,
            onTap: i.photoCount > 1 ? () => onShowPhoto(f.photoIndex) : null,
            trailing: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                f.severity.badge(),
                const SizedBox(height: 4),
                Text(
                  '${Fmt.percent(f.confidence)} confidence',
                  style: DsText.small.copyWith(fontSize: DsFontSize.xs, color: c.textSubtle),
                ),
              ],
            ),
          ),
        if (i.detection?.editedAt != null || onEdit != null) ...[
          const SizedBox(height: DsSpace.s3),
          Row(
            children: [
              if (i.detection?.editedAt != null)
                const Expanded(child: Align(alignment: Alignment.centerLeft, child: DsBadge('Areas edited by inspector')))
              else
                const Spacer(),
              if (onEdit != null)
                DsButton(
                  label: 'Edit damage areas',
                  icon: DsIcons.ruler,
                  variant: DsButtonVariant.secondary,
                  size: DsButtonSize.sm,
                  onPressed: onEdit,
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _Guidance extends StatelessWidget {
  const _Guidance({required this.inspection, required this.excerpts, required this.busy, required this.onGenerate});
  final Inspection inspection;
  final List<GuidanceExcerpt> excerpts;
  final bool busy;
  final VoidCallback? onGenerate;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    final g = inspection.guidance;
    if (busy) {
      return const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DsSkeleton(height: 12),
          SizedBox(height: 8),
          FractionallySizedBox(widthFactor: .8, child: DsSkeleton(height: 12)),
          SizedBox(height: 8),
          FractionallySizedBox(widthFactor: .6, child: DsSkeleton(height: 12)),
        ],
      );
    }
    if (g == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Find guideline excerpts for the damage type, then summarize them with a text model.',
            style: DsText.body,
          ),
          const SizedBox(height: DsSpace.s4),
          DsButton(
            label: 'Find guidance',
            icon: DsIcons.book,
            variant: DsButtonVariant.secondary,
            onPressed: onGenerate,
          ),
        ],
      );
    }
    final byId = {for (final e in excerpts) e.id: e};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SelectableText(g.text, style: DsText.body.copyWith(color: c.text)),
        const SizedBox(height: DsSpace.s4),
        if (g.sources.isNotEmpty) const DsSectionTag('Sources'),
        for (final s in g.sources)
          DsAccordionItem(
            title: '${s['source']} · ${s['title']}',
            child: Text(
              s['text'] as String? ?? byId[s['id']]?.text ?? 'Passage text was not recorded with this report.',
              style: DsText.body,
            ),
          ),
        const SizedBox(height: DsSpace.s3),
        Align(
          alignment: Alignment.centerLeft,
          child: DsButton(
            label: 'Refresh',
            icon: DsIcons.refresh,
            size: DsButtonSize.sm,
            variant: DsButtonVariant.ghost,
            onPressed: onGenerate,
          ),
        ),
      ],
    );
  }
}

class _ReviewAndCost extends StatelessWidget {
  const _ReviewAndCost({
    required this.inspection,
    required this.busy,
    required this.onReview,
    required this.onNoDamage,
  });
  final Inspection inspection;
  final bool busy;
  final VoidCallback? onReview;
  final VoidCallback? onNoDamage;

  @override
  Widget build(BuildContext context) {
    final r = inspection.review;
    final e = inspection.estimate;
    if (busy) return const Center(child: DsSpinner());
    if (r == null && e != null && e.lines.isEmpty && inspection.detection?.findings.isEmpty == true) {
      return Text('Inspector confirmed no visible damage. Estimated repair cost: ${Fmt.money(e.total, e.currency)}.');
    }
    if (r == null || e == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            !ServicesScope.of(context).rateCards.containsKey(inspection.currency)
                ? 'Add a rate card for ${inspection.currency} in the inspection catalog to price this inspection.'
                : 'Confirm the element, material, and damage type, then measure the area on the photo with a calibrated '
                      'scale or enter a field measurement. The server prices it from the rate card.',
            style: DsText.body,
          ),
          const SizedBox(height: DsSpace.s4),
          if (onNoDamage != null) ...[
            DsButton(label: 'Confirm no visible damage', icon: DsIcons.check, onPressed: onNoDamage),
            const SizedBox(height: DsSpace.s2),
          ],
          DsButton(label: 'Review & measure', icon: DsIcons.ruler, onPressed: onReview),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _EstimateTable(estimate: e, review: r),
        if (onReview != null) ...[
          const SizedBox(height: DsSpace.s3),
          Align(
            alignment: Alignment.centerLeft,
            child: DsButton(
              label: 'Edit review',
              icon: DsIcons.ruler,
              size: DsButtonSize.sm,
              variant: DsButtonVariant.secondary,
              onPressed: onReview,
            ),
          ),
        ],
      ],
    );
  }
}

class _EstimateTable extends StatelessWidget {
  const _EstimateTable({required this.estimate, required this.review});
  final CostEstimate estimate;
  final Review review;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    final line = estimate.lines.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DsKeyValue(label: 'Element', value: Text(review.component)),
        DsKeyValue(label: 'Material', value: Text(review.material.label)),
        DsKeyValue(label: 'Damage', value: Text('${review.damageType.label} · ${review.severity.label}')),
        DsKeyValue(
          label: review.measurement.method == MeasureMethod.photo ? 'Quantity (photo)' : 'Quantity (field)',
          value: Text(Fmt.qty(line.quantity, line.unit)),
        ),
        DsKeyValue(
          label: 'Unit rate',
          value: Text('${Fmt.money(line.unitRate, estimate.currency)} / ${Fmt.unit(line.unit)}'),
        ),
        DsKeyValue(label: 'Subtotal', value: Text(Fmt.money(estimate.subtotal, estimate.currency))),
        for (final f in estimate.fees.entries)
          DsKeyValue(label: f.key, value: Text(Fmt.money(f.value, estimate.currency))),
        const SizedBox(height: DsSpace.s3),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: DsStat(label: 'Estimated total', value: Fmt.money(estimate.total, estimate.currency), size: 28),
            ),
            DsBadge('${estimate.currency} · rate ${estimate.rateVersion}'),
          ],
        ),
        const SizedBox(height: DsSpace.s2),
        Text(
          line.label,
          style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400),
        ),
      ],
    );
  }
}

class _Report extends StatelessWidget {
  const _Report({required this.inspection, required this.busy, required this.onGenerate, required this.onShare});
  final Inspection inspection;
  final String? busy;
  final VoidCallback? onGenerate;
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) {
    final i = inspection;
    final reported = i.status == InspectionStatus.reported;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          reported
              ? 'The PDF is stored privately. Share or print it from here.'
              : i.status == InspectionStatus.reportPending
              ? 'Built from the approved snapshot: photos, findings, guidance, and cost.'
              : 'Available once the estimate is approved.',
          style: DsText.body,
        ),
        const SizedBox(height: DsSpace.s4),
        Wrap(
          spacing: DsSpace.s2,
          runSpacing: DsSpace.s2,
          children: [
            if (!reported)
              DsButton(label: 'Build & save PDF', icon: DsIcons.file, loading: busy == 'report', onPressed: onGenerate),
            DsButton(
              label: 'Share',
              icon: DsIcons.share,
              variant: reported ? DsButtonVariant.primary : DsButtonVariant.secondary,
              loading: busy == 'share',
              onPressed: onShare,
            ),
          ],
        ),
      ],
    );
  }
}
