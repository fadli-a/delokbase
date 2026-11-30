import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import 'package:flutter/foundation.dart' show compute;

import '../../app/services.dart';
import '../../core/telemetry.dart';
import '../../domain/models.dart';
import '../../data/ai/prompts.dart';
import '../report/pdf_report.dart';
import 'damage_overlay.dart';
import 'photo_crop.dart';
import 'segmentation.dart';

/// Client-side steps of the pipeline in docs/architecture.html. Each method
/// is one numbered block; server-side blocks (02, 04, 08, 10) are calls into
/// [AppServices.backend].
class InspectionPipeline {
  InspectionPipeline(this.s);
  final AppServices s;

  /// 02 → 03. Reserve the inspection and its photo slots (rate-limited),
  /// then upload every photo; the server queues detection (04) once the last
  /// one lands. Idempotent on [requestId]; photos already in [uploaded] are
  /// skipped, so a retry after a dropped connection only sends what is left.
  Future<String> beginAndUpload({
    required String requestId,
    required String objectName,
    required String location,
    required List<Uint8List> photos,
    required String currency,
    String inspectorName = '',
    Weather? weather,
    DateTime? inspectedAt,
    Map<AdditionalCost, double> additionalCosts = const {},
    Set<int> uploaded = const {},
    void Function(int step)? onStep,
    void Function(int index)? onUploaded,
  }) async {
    onStep?.call(2);
    final id = await s.backend.beginInspection(
      requestId: requestId,
      objectName: objectName,
      location: location,
      photoCount: photos.length,
      currency: currency,
      inspectorName: inspectorName,
      weather: weather,
      inspectedAt: inspectedAt,
      additionalCosts: additionalCosts,
    );
    Telemetry.event('inspection_started', {'photo_count': photos.length, 'currency': currency});
    onStep?.call(3);
    for (var i = 0; i < photos.length; i++) {
      if (uploaded.contains(i)) continue;
      await s.backend.uploadPhoto(id, i, photos[i]);
      onUploaded?.call(i);
    }
    onStep?.call(4);
    return id;
  }

  Future<Inspection> waitForQueue(String id) async {
    final state = await s.backend
        .watchInspection(id)
        .firstWhere((i) => i.status != InspectionStatus.awaitingUpload)
        .timeout(
          const Duration(minutes: 2),
          onTimeout: () {
            throw TimeoutException('The server has not finished queuing your photos. Retry to check their status.');
          },
        );
    if (state.status == InspectionStatus.failed) throw StateError(state.error ?? 'The upload could not be processed.');
    return state;
  }

  /// 05. Claim the expiring lease, run the model on every photo, store all
  /// findings tagged with the photo they came from.
  Future<Detection> detect(String id, {List<Uint8List>? photos, void Function(int done, int total)? onProgress}) async {
    final state = await waitForQueue(id);
    if (state.detection != null) return state.detection!;
    final all = photos ?? await s.backend.loadPhotos(id);
    if (all.isEmpty || all.length != state.photoCount) throw StateError('Some inspection photos are missing.');
    final lease = await s.backend.claimDetection(id);
    try {
      final findings = <DamageFinding>[];
      final sources = <String, Object>{};
      for (var i = 0; i < all.length; i++) {
        onProgress?.call(i, all.length);
        for (final f in await _refine(all[i], await s.ai.detectDamage(all[i]))) {
          findings.add(f.copyWith(photoIndex: i));
          if (f.outlineSource case final src?) sources[src.wire] = ((sources[src.wire] as int?) ?? 0) + 1;
        }
      }
      onProgress?.call(all.length, all.length);
      final detection = Detection(findings: findings, engine: s.ai.id, at: DateTime.now());
      await s.backend.completeDetection(id, lease, detection);
      if (sources.isNotEmpty) Telemetry.event('outline_sources', sources);
      Telemetry.event('detection_completed', {
        'runtime': detection.engine,
        'photo_count': all.length,
        'findings': findings.length,
      });
      return detection;
    } catch (_) {
      try {
        await s.backend.releaseDetection(id, lease);
      } catch (_) {
        // A dropped connection or an expired lease can also prevent release.
      }
      rethrow;
    }
  }

  /// Most findings refined per photo, to bound latency and cost.
  static const maxRefinePerPhoto = 4;

  /// 05b · Precision pass on a close-up of each finding (crop around its
  /// box). See [_refineOne] for the chain; findings it cannot improve keep
  /// their first-pass outline.
  Future<List<DamageFinding>> _refine(Uint8List photo, List<DamageFinding> found) async {
    final targets = [
      for (var n = 0; n < found.length; n++)
        if (found[n].box != null) n,
    ].take(maxRefinePerPhoto).toList();
    if (targets.isEmpty) return found;
    final List<PhotoCrop?> crops;
    try {
      crops = await cropRegions(photo, [for (final n in targets) found[n].box!]);
    } catch (_) {
      return found; // Undecodable photo: keep pass one.
    }
    final better = await Future.wait([
      for (var k = 0; k < targets.length; k++) _refineOne(crops[k], found[targets[k]]),
    ]);
    final out = [...found];
    for (var k = 0; k < targets.length; k++) {
      if (better[k] case final f?) out[targets[k]] = f;
    }
    return out;
  }

  /// The most precise outline available for one finding on its close-up:
  ///
  /// * areas: the Gemini segmentation mask, or else the model's close-up
  ///   trace (or the first-pass outline, or the box), as the seed for
  ///   on-device refinement to the actual pixels; if refinement cannot
  ///   tell damage from surface, the mask, else the trace;
  /// * cracks: the close-up trace (or first-pass line) snapped onto the
  ///   crack's darkest ridge; otherwise the trace.
  ///
  /// Null keeps the first-pass outline. Every step fails soft.
  Future<DamageFinding?> _refineOne(PhotoCrop? crop, DamageFinding f) async {
    if (crop == null) return null;
    final w = crop.width, h = crop.height;
    final box = f.box;
    final seedBox = box == null ? null : Rect.fromPoints(crop.toPixels(box.topLeft), crop.toPixels(box.bottomRight));

    DamageFinding withOutline(List<Offset> pixels, OutlineSource source) {
      final points = [for (final p in pixels) crop.pixelToPhoto(p)];
      var bounds = Rect.fromPoints(points.first, points.first);
      for (final p in points) {
        bounds = bounds.expandToInclude(Rect.fromPoints(p, p));
      }
      return f.copyWith(
        // A straight crack has no height; keep pass one's box then.
        box: bounds.width > 0 && bounds.height > 0 ? bounds : box,
        outline: points,
        outlineSource: source,
      );
    }

    final crack = f.type == DamageType.crack;
    if (!crack) {
      try {
        final masks = await s.ai.segmentDamage(crop.png, type: f.type, component: f.component);
        if (masks.isNotEmpty) {
          final map = await rasterizeMasks(masks, w, h);
          final outline = await compute(_outlineFromMask, (map, w, h, seedBox));
          if (outline != null) {
            // Gemini says what is damaged; the pixels say exactly where the
            // edge is. Refine from the mask, or keep the mask as it is.
            final refined = await compute(_refineArea, (crop.rgba, w, h, outline, cueFor(f.type)));
            return refined != null
                ? withOutline(refined, OutlineSource.refined)
                : withOutline(outline, OutlineSource.mask);
          }
        }
      } catch (_) {
        // No segmentation model, or no usable mask: refine on the device below.
      }
    }

    List<Offset>? traced;
    try {
      final points = await s.ai.traceDamage(crop.png, type: f.type, component: f.component);
      if (points.length >= 2) traced = [for (final p in points) Offset(p.dx * w, p.dy * h)];
    } catch (_) {
      // Keep going with the first-pass outline.
    }
    final rough = traced ?? (f.outline.length >= 2 ? [for (final p in f.outline) crop.toPixels(p)] : null);

    if (crack) {
      if (rough != null) {
        final snapped = await compute(_snapCrack, (crop.gray, w, h, rough));
        if (snapped != null) return withOutline(snapped, OutlineSource.snapped);
      }
    } else {
      final seed = rough != null && rough.length >= 3
          ? rough
          : seedBox == null
          ? null
          : [seedBox.topLeft, seedBox.topRight, seedBox.bottomRight, seedBox.bottomLeft];
      if (seed != null) {
        final refined = await compute(_refineArea, (crop.rgba, w, h, seed, cueFor(f.type)));
        if (refined != null) return withOutline(refined, OutlineSource.refined);
      }
    }
    return traced == null ? null : withOutline(traced, OutlineSource.traced);
  }

  /// 08. Server prices the approved snapshot with the named rate version.
  Future<CostEstimate> estimate(Inspection i, Review review) async {
    final estimate = await s.backend.prepareReport(i.id, review, s.rateCardFor(i.currency).version);
    Telemetry.event('estimate_prepared', {'currency': estimate.currency, 'lines': estimate.lines.length});
    return estimate;
  }

  /// 08b · After approval, before the PDF: the model writes how to repair
  /// each approved damage and how to keep it from coming back, grounded in
  /// catalog references (retrieved per damage, cited by name). Quantities
  /// and costs stay the server's. Saved with the inspection.
  Future<RepairPlan> plan(Inspection i) async {
    final review = i.review;
    if (review == null || i.status != InspectionStatus.reportPending) {
      throw StateError('Approve the damages before writing the repair plan.');
    }
    final references = <GuidanceExcerpt>[];
    final byItem = <int, List<String>>{};
    for (var k = 0; k < review.items.length; k++) {
      final it = review.items[k];
      List<GuidanceExcerpt> found;
      try {
        found = await s.guidance.retrieve(it.type, component: it.component, query: '${it.label} ${it.material.label}', k: 2);
      } catch (_) {
        found = const []; // The plan falls back to general practice.
      }
      for (final e in found) {
        var n = references.indexWhere((r) => r.id == e.id);
        if (n < 0) {
          references.add(e);
          n = references.length - 1;
        }
        (byItem[k] ??= []).add('S${n + 1}');
      }
    }
    final prompt = AiPrompts.planPrompt(i, review, i.estimate, references: references, referencesByItem: byItem);
    final draft = await s.ai.writePlan(prompt, itemCount: review.items.length);
    String? cite(String id) {
      final m = RegExp(r'^\[?S(\d+)\]?$').firstMatch(id.trim());
      final n = m == null ? -1 : int.parse(m.group(1)!) - 1;
      return n >= 0 && n < references.length ? '${references[n].source}: ${references[n].title}' : null;
    }

    final plan = RepairPlan(
      summary: draft.summary,
      engine: draft.engine,
      at: draft.at,
      items: [
        for (final p in draft.items)
          PlanItem(
            item: p.item,
            priority: p.priority,
            repair: p.repair,
            prevention: p.prevention,
            sources: {for (final id in p.sources) ?cite(id)}.toList(),
          ),
      ],
    );
    await s.backend.savePlan(i.id, plan);
    Telemetry.event('repair_plan_written', {'runtime': plan.engine, 'items': plan.items.length});
    return plan;
  }

  /// 09 → 10. Build the PDF on the device, then store it privately.
  Future<Uint8List> report(Inspection i, {List<Uint8List>? photos}) async {
    if (i.status == InspectionStatus.reported) return s.backend.loadReport(i.id);
    if (i.status != InspectionStatus.reportPending) throw StateError('Approve the estimate before building its PDF.');
    final raw = photos ?? await s.backend.loadPhotos(i.id);
    final pdf = await buildInspectionPdf(i, photos: await annotatedPhotos(i, raw));
    await s.backend.uploadReport(i.id, pdf);
    Telemetry.event('report_generated', {'bytes': pdf.length});
    return pdf;
  }
}

/// Photos with their damage areas burned in, for the PDF and downloads:
/// once approved, the approved polygons numbered as in the report;
/// before that, the detected (or edited) ones. Photos without located
/// damage stay as they are.
Future<List<Uint8List>> annotatedPhotos(Inspection i, List<Uint8List> photos) async {
  final review = i.review;
  final (List<DamageFinding> findings, List<String>? captions) = review == null
      ? (i.detection?.findings ?? const <DamageFinding>[], null)
      : (
          [
            for (final it in review.items)
              DamageFinding(
                type: it.type,
                severity: it.severity,
                description: '',
                confidence: 1,
                photoIndex: it.photoIndex,
                outline: it.outline,
                box: _bounds(it.outline),
                label: it.label,
              ),
          ],
          [for (final (k, it) in review.items.indexed) '${k + 1}. ${it.label}'],
        );
  return Future.wait([
    for (var n = 0; n < photos.length; n++)
      () async {
        final here = [
          for (var k = 0; k < findings.length; k++)
            if (findings[k].photoIndex == n && (findings[k].box != null || findings[k].outline.isNotEmpty)) k,
        ];
        if (here.isEmpty) return photos[n];
        try {
          return await annotatePhoto(
            photos[n],
            [for (final k in here) findings[k]],
            captions: captions == null ? null : [for (final k in here) captions[k]],
          );
        } catch (_) {
          return photos[n]; // An undecodable photo still goes into the report as is.
        }
      }(),
  ]);
}

Rect? _bounds(List<Offset> points) {
  if (points.length < 2) return null;
  var r = Rect.fromPoints(points.first, points.first);
  for (final p in points) {
    r = r.expandToInclude(Rect.fromPoints(p, p));
  }
  return r.width > 0 && r.height > 0 ? r : null;
}

// Pixel work for [compute]: top-level so it can run on another isolate
// (inline on the web).
List<Offset>? _outlineFromMask((Uint8List, int, int, Rect?) job) =>
    maskOutline(BinaryMask.threshold(job.$1, job.$2, job.$3), seed: job.$4);

List<Offset>? _snapCrack((Uint8List, int, int, List<Offset>) job) => snapCrackLine(job.$1, job.$2, job.$3, job.$4);

List<Offset>? _refineArea((Uint8List, int, int, List<Offset>, RefineCue) job) =>
    refineRegionOutline(job.$1, job.$2, job.$3, polygonMask(job.$4, job.$2, job.$3), cue: job.$5);

/// What sets each damage type apart from sound surface, for on-device refinement.
RefineCue cueFor(DamageType type) => switch (type) {
  DamageType.corrosion => RefineCue.rust,
  DamageType.moisture => RefineCue.stain,
  DamageType.coatingFailure => RefineCue.contrast,
  _ => RefineCue.texture,
};
