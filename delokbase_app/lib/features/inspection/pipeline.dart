import 'dart:async';
import 'dart:typed_data';

import '../../app/services.dart';
import '../../core/telemetry.dart';
import '../../domain/models.dart';
import '../report/pdf_report.dart';
import 'damage_overlay.dart';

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
      for (var i = 0; i < all.length; i++) {
        onProgress?.call(i, all.length);
        for (final f in await s.ai.detectDamage(all[i])) {
          findings.add(
            DamageFinding(
              type: f.type,
              severity: f.severity,
              description: f.description,
              confidence: f.confidence,
              material: f.material,
              component: f.component,
              photoIndex: i,
              box: f.box,
              outline: f.outline,
            ),
          );
        }
      }
      onProgress?.call(all.length, all.length);
      final detection = Detection(findings: findings, engine: s.ai.id, at: DateTime.now());
      await s.backend.completeDetection(id, lease, detection);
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

  /// 06. Retrieve excerpts locally, send them to the text model, keep sources.
  Future<(RepairGuidance, List<GuidanceExcerpt>)> guidance(
    String id, {
    required DamageType type,
    required String component,
    required ObjectMaterial material,
    required Severity severity,
    String? description,
  }) async {
    final excerpts = await s.guidance.retrieve(
      type,
      component: component,
      query: '${material.label} ${description ?? ''}',
    );
    if (excerpts.isEmpty) {
      final guidance = RepairGuidance(
        text: 'No matching source was found in the inspection catalog.',
        sources: const [],
        engine: 'catalog',
      );
      await s.backend.saveGuidance(id, guidance);
      return (guidance, excerpts);
    }
    final text = await s.ai.writeGuidance(
      type: type,
      component: component,
      material: material,
      severity: severity,
      excerpts: excerpts,
    );
    final g = RepairGuidance(text: text, sources: [for (final e in excerpts) e.toCitation()], engine: s.ai.id);
    Telemetry.event('guidance_written', {'runtime': g.engine, 'sources': excerpts.length});
    await s.backend.saveGuidance(id, g);
    return (g, excerpts);
  }

  /// 08. Server prices the approved snapshot with the named rate version.
  Future<CostEstimate> estimate(Inspection i, Review review) async {
    final estimate = await s.backend.prepareReport(i.id, review, s.rateCardFor(i.currency).version);
    Telemetry.event('estimate_prepared', {'currency': estimate.currency, 'lines': estimate.lines.length});
    return estimate;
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

/// Photos with their detected (or edited) damage areas burned in, for the
/// PDF and for downloads. Photos without located findings stay as they are.
Future<List<Uint8List>> annotatedPhotos(Inspection i, List<Uint8List> photos) async {
  final findings = i.detection?.findings ?? const <DamageFinding>[];
  return Future.wait([
    for (var n = 0; n < photos.length; n++)
      () async {
        final here = [for (final f in findings) if (f.photoIndex == n && (f.box != null || f.outline.isNotEmpty)) f];
        if (here.isEmpty) return photos[n];
        try {
          return await annotatePhoto(photos[n], here);
        } catch (_) {
          return photos[n]; // An undecodable photo still goes into the report as is.
        }
      }(),
  ]);
}

