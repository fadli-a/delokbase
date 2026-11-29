import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;

import '../../core/telemetry.dart';
import '../../domain/models.dart';
import '../../domain/services.dart';

/// Routes each task to the best runtime available on this device, per the
/// "AI runtime" row of docs/architecture.html:
///
/// * Flutter Web and Android: Gemini Nano on compatible devices for photo + text.
/// * Flutter iOS: Gemini cloud for photos, Apple Foundation Models for text.
/// * Gemini cloud: fallback everywhere (separate Firebase AI Logic quota).
class HybridAiEngine implements AiEngine {
  HybridAiEngine({required this.onDevice, required this.cloud});

  final AiEngine? onDevice;
  final AiEngine cloud;

  /// Id of the runtime that served the most recent call.
  String _last = '';

  @override
  String get id => _last.isEmpty ? cloud.id : _last;

  @override
  Future<bool> get supportsImage async => true;

  @override
  Future<bool> get supportsText async => true;

  Future<T> _route<T>(
    Future<bool> Function(AiEngine) can,
    Future<T> Function(AiEngine) run,
  ) async {
    final local = onDevice;
    if (local != null) {
      try {
        if (await can(local)) {
          final r = await run(local);
          _last = local.id;
          return r;
        }
      } catch (e, stack) {
        if (e is PlatformException && e.code == 'cloud_inference') rethrow;
        // On-device models can be evicted or fail on odd inputs; the cloud
        // path is the documented fallback.
        debugPrint('On-device ${local.id} failed, using ${cloud.id}: $e');
        Telemetry.event('ai_fallback', {'from': local.id, 'to': cloud.id});
        Telemetry.recordError(e, stack, reason: 'on-device ${local.id} fell back to ${cloud.id}');
      }
    }
    final r = await run(cloud);
    _last = cloud.id;
    return r;
  }

  @override
  Future<List<DamageFinding>> detectDamage(Uint8List jpeg) =>
      _route((e) => e.supportsImage, (e) => e.detectDamage(jpeg));

  /// Always the cloud model: the zoomed-in tracing pass is about geometric
  /// precision, where on-device models are weakest. Detection itself can
  /// still run on the device.
  @override
  Future<List<Offset>> traceDamage(Uint8List crop, {required DamageType type, String? component}) =>
      cloud.traceDamage(crop, type: type, component: component);

  /// On the device when it can write text (Gemini Nano, Apple Foundation
  /// Models); an unusable reply falls back to the cloud.
  @override
  Future<RepairPlan> writePlan(String prompt, {required int itemCount}) =>
      _route((e) => e.supportsText, (e) => e.writePlan(prompt, itemCount: itemCount));

  /// Masks come from the cloud segmentation model only.
  @override
  Future<List<SegmentMask>> segmentDamage(Uint8List crop, {required DamageType type, String? component}) =>
      cloud.segmentDamage(crop, type: type, component: component);

  @override
  Future<String> chat({
    required String report,
    required List<ChatTurn> history,
    required String question,
  }) => _route(
    (e) => e.supportsText,
    (e) => e.chat(report: report, history: history, question: question),
  );

  /// Always the cloud model: it is held to a JSON schema, while on-device
  /// models answer the questions instead of listing them, and the native
  /// session has no timeout (the chips would wait forever).
  @override
  Future<List<String>> suggestQuestions({
    required String report,
    required List<ChatTurn> history,
    int count = 3,
  }) async {
    final r = await cloud.suggestQuestions(report: report, history: history, count: count);
    _last = cloud.id;
    return r;
  }

  @override
  Future<String> writeGuidance({
    required DamageType type,
    required String component,
    required ObjectMaterial material,
    required Severity severity,
    required List<GuidanceExcerpt> excerpts,
  }) => _route(
    (e) => e.supportsText,
    (e) => e.writeGuidance(
      type: type,
      component: component,
      material: material,
      severity: severity,
      excerpts: excerpts,
    ),
  );
}
