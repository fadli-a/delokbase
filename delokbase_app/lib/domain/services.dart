/// Inspection, AI and guidance services used by the application.
library;

import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import 'models.dart';

/// 02 · `beginInspection` or `consumeChatQuota` refused because a quota is full.
class RateLimitedException implements Exception {
  const RateLimitedException(this.retryAfter, {this.message});
  final Duration retryAfter;
  final String? message;
  @override
  String toString() => message ?? 'RateLimitedException(retryAfter: $retryAfter)';
}

/// Remaining daily cloud chat allowance for the signed-in user.
class ChatQuota {
  const ChatQuota({required this.remaining, required this.limit});
  final int remaining;
  final int limit;
}

/// 05 · Another app holds the detection lease, or it expired.
class LeaseException implements Exception {
  const LeaseException(this.message);
  final String message;
  @override
  String toString() => 'LeaseException: $message';
}

class DetectionLease {
  const DetectionLease({required this.leaseId, required this.expiresAt});
  final String leaseId;
  final DateTime expiresAt;
}

abstract interface class InspectionBackend {
  /// Short name shown in the UI for the inspection store.
  String get name;

  Stream<List<Inspection>> watchInspections();
  Stream<Inspection> watchInspection(String id);

  /// 02 · Auth + App Check + per-UID counter in one transaction. Reserves
  /// [photoCount] photo slots, priced in [currency]. Idempotent on [requestId].
  /// Throws [RateLimitedException].
  Future<String> beginInspection({
    required String requestId,
    required String objectName,
    required String location,
    required int photoCount,
    required String currency,
    String inspectorName = '',
    Weather? weather,
    DateTime? inspectedAt,
    Map<AdditionalCost, double> additionalCosts = const {},
  });

  /// 03 · Private, create-only `photos/{index}`. Once every reserved slot is
  /// filled the server queues detection (04).
  Future<void> uploadPhoto(String inspectionId, int index, Uint8List bytes);

  /// All photos of the inspection, in order.
  Future<List<Uint8List>> loadPhotos(String inspectionId);

  /// 05 · Expiring lease so only one app runs detection.
  Future<DetectionLease> claimDetection(String inspectionId);

  /// Release a failed attempt so the next client can immediately retry.
  Future<void> releaseDetection(String inspectionId, DetectionLease lease);

  /// 05 · Stores findings and moves the inspection to `review_ready`.
  Future<void> completeDetection(String inspectionId, DetectionLease lease, Detection detection);

  /// 07 · The inspector's corrections to the findings (moved or redrawn
  /// areas, removed false positives). Only during review.
  Future<void> reviseFindings(String inspectionId, List<DamageFinding> findings);

  /// 06 · Persists the guidance shown to the inspector.
  Future<void> saveGuidance(String inspectionId, RepairGuidance guidance);

  /// 08b · The model's repair and prevention plan, after approval and
  /// before the PDF (`report_pending`).
  Future<void> savePlan(String inspectionId, RepairPlan plan);

  /// 08 · Server computes the cost from the rate card and freezes the
  /// approved snapshot → `report_pending`.
  Future<CostEstimate> prepareReport(String inspectionId, Review? review, String? rateVersion);

  /// 10 · Private `report.pdf`; the server marks the inspection `reported`.
  Future<void> uploadReport(String inspectionId, Uint8List pdf);

  /// Reads the privately stored, approved report.
  Future<Uint8List> loadReport(String inspectionId);

  /// Consumes one cloud chat message from the user's daily quota, or throws
  /// [RateLimitedException].
  Future<ChatQuota> consumeChatQuota();
}

/// One message in the report chat.
class ChatTurn {
  const ChatTurn({required this.fromUser, required this.text});
  final bool fromUser;
  final String text;
}

/// One segmentation mask from the model, relative to the image it was given
/// (a crop): [box] normalized 0..1, and either a [png] probability map
/// (0..255, stretched over the box) or a [polygon] normalized 0..1.
class SegmentMask {
  const SegmentMask({required this.box, this.png, this.polygon = const []});
  final Rect box;
  final Uint8List? png;
  final List<Offset> polygon;
}

/// Model runtime behind damage detection (05) and guidance writing (06).
abstract interface class AiEngine {
  /// Short id stored with results, e.g. `gemini-nano`, `gemini-cloud`.
  String get id;

  /// Whether this runtime can analyse an image here and now.
  Future<bool> get supportsImage;

  /// Whether this runtime can generate text here and now.
  Future<bool> get supportsText;

  Future<List<DamageFinding>> detectDamage(Uint8List jpeg);

  /// Second, zoomed-in pass: traces one damaged region precisely on a
  /// close-up [crop] of it. Points are normalized to the crop (0..1): along
  /// the line for a crack, around the edge for an area. Empty when the
  /// damage is not visible in the crop.
  Future<List<Offset>> traceDamage(Uint8List crop, {required DamageType type, String? component});

  /// Pixel segmentation masks of the damage in a close-up [crop], from a
  /// model that supports segmentation. Empty when it found none; throws
  /// [UnsupportedError] where segmentation is not available.
  Future<List<SegmentMask>> segmentDamage(Uint8List crop, {required DamageType type, String? component});

  /// 08b · Repair and prevention advice for the [itemCount] approved
  /// damages described in [prompt] (built by AiPrompts.planPrompt).
  /// Throws FormatException when the reply is not a usable plan.
  Future<RepairPlan> writePlan(String prompt, {required int itemCount});

  Future<String> writeGuidance({
    required DamageType type,
    required String component,
    required ObjectMaterial material,
    required Severity severity,
    required List<GuidanceExcerpt> excerpts,
  });

  /// Answers [question] about one inspection report, using only [report]
  /// (plain text built by `reportContext`) and the earlier [history].
  Future<String> chat({required String report, required List<ChatTurn> history, required String question});

  /// Up to [count] short questions to offer after the last answer in
  /// [history]: answerable from [report] and not already asked. Throws
  /// FormatException when the reply holds no usable question.
  Future<List<String>> suggestQuestions({required String report, required List<ChatTurn> history, int count = 3});
}

/// 06 · Local retrieval over the bundled repair-guidance corpus.
abstract interface class GuidanceRetriever {
  Future<List<GuidanceExcerpt>> retrieve(DamageType type, {String? component, String? query, int k = 3});
}
