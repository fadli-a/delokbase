import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../../app/services.dart';
import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../../domain/models.dart';
import '../../domain/services.dart';
import '../catalog/rate_card_screen.dart';
import '../review/approve_screen.dart';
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
  String? _busy; // which action is running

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

  /// 07 → 08 → 08b: the inspector approves the damages, the server prices
  /// them, then the model writes the repair and prevention plan.
  Future<void> _approve(Inspection i) async {
    final review = await Navigator.of(context).push<Review>(
      MaterialPageRoute(
        settings: const RouteSettings(name: 'approve'),
        builder: (_) => ApproveScreen(inspection: i, photos: _photos ?? const [], initialPhoto: _selected),
      ),
    );
    if (review == null || !mounted) return;
    await _guard('approve', () async {
      final estimate = await _pipeline.estimate(i, review);
      if (mounted) setState(() => _busy = 'plan');
      await _pipeline.plan(i.copyWith(status: InspectionStatus.reportPending, review: review, estimate: estimate));
    });
  }

  Future<void> _writePlan(Inspection i) => _guard('plan', () => _pipeline.plan(i));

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
                          title: 'Approve & estimate',
                          icon: DsIcons.ruler,
                          child: _Approval(
                            inspection: i,
                            busy: _busy == 'approve',
                            onNoDamage:
                                _busy == null &&
                                    i.status == InspectionStatus.reviewReady &&
                                    i.detection?.findings.isEmpty == true
                                ? () => _confirmNoDamage(i)
                                : null,
                            onApprove:
                                _busy == null &&
                                    i.status == InspectionStatus.reviewReady &&
                                    i.detection?.findings.isNotEmpty == true &&
                                    _s.rateCards.containsKey(i.currency)
                                ? () => _approve(i)
                                : null,
                            onCreateRateCard: _busy == null && i.status == InspectionStatus.reviewReady
                                ? () => Navigator.of(context).push(
                                    MaterialPageRoute<bool>(builder: (_) => RateCardScreen(currency: i.currency)),
                                  )
                                : null,
                          ),
                        ),
                        _Section(
                          number: '07',
                          title: 'Repair & prevention',
                          icon: DsIcons.book,
                          trailing: i.plan == null ? null : DsBadge(engineLabel(i.plan!.engine)),
                          child: _Plan(
                            inspection: i,
                            busy: _busy == 'plan',
                            onWrite:
                                _busy == null && i.status == InspectionStatus.reportPending && i.review != null
                                ? () => _writePlan(i)
                                : null,
                          ),
                        ),
                        _Section(
                          number: '08',
                          title: 'PDF report',
                          icon: DsIcons.file,
                          child: _Report(
                            inspection: i,
                            busy: _busy,
                            onGenerate:
                                _busy == null &&
                                    i.status == InspectionStatus.reportPending &&
                                    (i.plan != null || i.review == null)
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

class _Approval extends StatelessWidget {
  const _Approval({
    required this.inspection,
    required this.busy,
    required this.onApprove,
    required this.onNoDamage,
    this.onCreateRateCard,
  });
  final Inspection inspection;
  final bool busy;
  final VoidCallback? onApprove;
  final VoidCallback? onNoDamage;

  /// Opens the rate card editor when the inspection's currency has none.
  final VoidCallback? onCreateRateCard;

  @override
  Widget build(BuildContext context) {
    final i = inspection;
    final r = i.review;
    final e = i.estimate;
    if (busy) {
      return const Row(
        children: [
          DsSpinner(),
          SizedBox(width: DsSpace.s3),
          Expanded(child: Text('Pricing the approved damages…')),
        ],
      );
    }
    if (r == null && e != null && e.lines.isEmpty) {
      return Text('Inspector confirmed no visible damage. Estimated repair cost: ${Fmt.money(e.total, e.currency)}.');
    }
    if (r == null || e == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            !ServicesScope.of(context).rateCards.containsKey(i.currency)
                ? 'There is no ${i.currency} rate card yet. Create one with the prices you use, then approve the damages.'
                : i.status == InspectionStatus.reviewReady
                ? 'Check every damage area first (Edit damage areas). Then approve them: set the photo scale to measure '
                      'each area, or enter field measurements. The report is built only from what you approve.'
                : 'Available once detection is done.',
            style: DsText.body,
          ),
          const SizedBox(height: DsSpace.s4),
          if (onNoDamage != null) ...[
            DsButton(label: 'Confirm no visible damage', icon: DsIcons.check, onPressed: onNoDamage),
            const SizedBox(height: DsSpace.s2),
          ],
          if (!ServicesScope.of(context).rateCards.containsKey(i.currency) && onCreateRateCard != null)
            DsButton(label: 'Create ${i.currency} rate card', icon: DsIcons.coins, onPressed: onCreateRateCard)
          else
            DsButton(label: 'Approve damages', icon: DsIcons.ruler, onPressed: onApprove),
        ],
      );
    }
    return _EstimateTable(estimate: e, review: r);
  }
}

/// One row per approved damage, then fees and the total.
class _EstimateTable extends StatelessWidget {
  const _EstimateTable({required this.estimate, required this.review});
  final CostEstimate estimate;
  final Review review;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    String money(double v) => Fmt.money(v, estimate.currency);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (k, line) in estimate.lines.indexed) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 24, child: Text('${k + 1}.', style: DsText.bodyStrong.copyWith(color: c.textStrong))),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(line.label, style: DsText.bodyStrong.copyWith(color: c.textStrong)),
                    Text(
                      [
                        '${Fmt.qty(line.quantity, line.unit)} × ${money(line.unitRate)}',
                        if (k < review.items.length)
                          review.items[k].method == MeasureMethod.photo
                              ? 'measured on photo ${review.items[k].photoIndex + 1}'
                              : 'field measurement',
                      ].join(' · '),
                      style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: DsSpace.s3),
              Text(money(line.amount), style: DsText.bodyStrong.copyWith(color: c.textStrong)),
            ],
          ),
          const SizedBox(height: DsSpace.s3),
        ],
        DsKeyValue(label: 'Subtotal', value: Text(money(estimate.subtotal))),
        for (final f in estimate.fees.entries) DsKeyValue(label: f.key, value: Text(money(f.value))),
        const SizedBox(height: DsSpace.s3),
        // Wrap, not Row: on a phone the rate badge drops below the total
        // instead of squeezing it to a sliver.
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.end,
          spacing: DsSpace.s3,
          runSpacing: DsSpace.s2,
          children: [
            DsStat(label: 'Estimated total', value: money(estimate.total), size: 28),
            DsBadge('${estimate.currency} · rate ${estimate.rateVersion}'),
          ],
        ),
        if (review.notes.isNotEmpty) ...[
          const SizedBox(height: DsSpace.s2),
          Text(review.notes, style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400)),
        ],
      ],
    );
  }
}

/// The model's repair and prevention plan for the approved damages.
class _Plan extends StatelessWidget {
  const _Plan({required this.inspection, required this.busy, required this.onWrite});
  final Inspection inspection;
  final bool busy;
  final VoidCallback? onWrite;

  static DsTone _tone(RepairPriority p) => switch (p) {
    RepairPriority.immediate => DsTone.danger,
    RepairPriority.soon => DsTone.warning,
    RepairPriority.planned => DsTone.info,
    RepairPriority.monitor => DsTone.success,
  };

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    final i = inspection;
    final r = i.review;
    final plan = i.plan;
    if (busy) {
      return const Row(
        children: [
          DsSpinner(),
          SizedBox(width: DsSpace.s3),
          Expanded(child: Text('Writing the repair and prevention plan…')),
        ],
      );
    }
    if (i.estimate != null && r == null) {
      return Text('No damage was approved, so there is nothing to repair.', style: DsText.body);
    }
    if (plan == null || r == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            i.status == InspectionStatus.reportPending
                ? 'The repair and prevention plan could not be written yet.'
                : 'Written by AI after you approve the damages: how to repair each one and how to keep it from coming back.',
            style: DsText.body,
          ),
          if (onWrite != null) ...[
            const SizedBox(height: DsSpace.s4),
            DsButton(label: 'Write plan', icon: DsIcons.sparkle, onPressed: onWrite),
          ],
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (plan.summary.isNotEmpty) ...[
          Text(plan.summary, style: DsText.body.copyWith(color: c.textStrong)),
          const SizedBox(height: DsSpace.s4),
        ],
        for (final p in plan.items)
          if (p.item < r.items.length)
            Padding(
              padding: const EdgeInsets.only(bottom: DsSpace.s4),
              child: Container(
                padding: const EdgeInsets.all(DsSpace.s4),
                decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(DsRadius.lg)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${p.item + 1}. ${r.items[p.item].label} · ${r.items[p.item].component}',
                            style: DsText.bodyStrong.copyWith(color: c.textStrong),
                          ),
                        ),
                        DsBadge(p.priority.label, tone: _tone(p.priority)),
                      ],
                    ),
                    const SizedBox(height: DsSpace.s3),
                    Text('Repair', style: DsText.small.copyWith(fontWeight: FontWeight.w600, color: c.textStrong)),
                    for (final (n, step) in p.repair.indexed)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text('${n + 1}. $step', style: DsText.body),
                      ),
                    if (p.prevention.isNotEmpty) ...[
                      const SizedBox(height: DsSpace.s3),
                      Text(
                        'Prevention',
                        style: DsText.small.copyWith(fontWeight: FontWeight.w600, color: c.textStrong),
                      ),
                      for (final step in p.prevention)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text('• $step', style: DsText.body),
                        ),
                    ],
                    if (p.sources.isNotEmpty) ...[
                      const SizedBox(height: DsSpace.s2),
                      Text(
                        'Sources: ${p.sources.join('; ')}',
                        style: DsText.small.copyWith(fontSize: DsFontSize.xs, color: c.textSubtle),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        Text(
          'AI-written advice. Check it with a qualified engineer before work starts.',
          style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400),
        ),
        if (onWrite != null) ...[
          const SizedBox(height: DsSpace.s3),
          Align(
            alignment: Alignment.centerLeft,
            child: DsButton(
              label: 'Rewrite plan',
              icon: DsIcons.refresh,
              size: DsButtonSize.sm,
              variant: DsButtonVariant.secondary,
              onPressed: onWrite,
            ),
          ),
        ],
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
              ? (i.plan == null && i.review != null
                    ? 'Write the repair plan first; the PDF includes it.'
                    : 'Built from what you approved: annotated photos, damages, quantities, costs, repair and prevention.')
              : 'Available once the damages are approved.',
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
