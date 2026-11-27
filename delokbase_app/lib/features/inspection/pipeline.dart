import 'dart:typed_data';

import '../../app/services.dart';
import '../../domain/models.dart';
import '../report/pdf_report.dart';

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
    onStep?.call(3);
    for (var i = 0; i < photos.length; i++) {
      if (uploaded.contains(i)) continue;
      await s.backend.uploadPhoto(id, i, photos[i]);
      onUploaded?.call(i);
    }
    onStep?.call(4);
    return id;
  }

  /// 05. Claim the expiring lease, run the model on every photo, store all
  /// findings tagged with the photo they came from.
  Future<Detection> detect(String id, {List<Uint8List>? photos, void Function(int done, int total)? onProgress}) async {
    final all = photos ?? await s.backend.loadPhotos(id);
    if (all.isEmpty) throw StateError('Photos not found.');
    final lease = await s.backend.claimDetection(id);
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
          ),
        );
      }
    }
    onProgress?.call(all.length, all.length);
    final detection = Detection(findings: findings, engine: s.ai.id, at: DateTime.now());
    await s.backend.completeDetection(id, lease, detection);
    return detection;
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
    final text = await s.ai.writeGuidance(
      type: type,
      component: component,
      material: material,
      severity: severity,
      excerpts: excerpts,
    );
    final g = RepairGuidance(text: text, sources: [for (final e in excerpts) e.toCitation()], engine: s.ai.id);
    await s.backend.saveGuidance(id, g);
    return (g, excerpts);
  }

  /// 08. Server prices the approved snapshot with the named rate version.
  Future<CostEstimate> estimate(Inspection i, Review review) =>
      s.backend.prepareReport(i.id, review, s.rateCardFor(i.currency).version);

  /// 09 → 10. Build the PDF on the device, then store it privately.
  Future<Uint8List> report(Inspection i, {List<Uint8List>? photos}) async {
    final pdf = await buildInspectionPdf(i, photos: photos ?? await s.backend.loadPhotos(i.id));
    if (i.status != InspectionStatus.reported) {
      await s.backend.uploadReport(i.id, pdf);
    }
    return pdf;
  }
}
