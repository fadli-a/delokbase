import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:delokbase_app/domain/cost_calculator.dart';
import 'package:delokbase_app/domain/models.dart';
import 'package:delokbase_app/domain/photos.dart';
import 'package:delokbase_app/domain/services.dart';

/// In-memory stand-in for the Firebase backend. It enforces the same rules
/// the Cloud Functions do (rate limit, one job per inspection, expiring
/// lease, status transitions) so the UI behaves the same in both modes.
class TestBackend implements InspectionBackend {
  TestBackend({
    required this.rateCards,
    this.limitPerWindow = 5,
    this.chatDailyLimit = 10,
    this.window = const Duration(minutes: 10),
    this.leaseDuration = const Duration(minutes: 2),
    this.latency = const Duration(milliseconds: 450),
    this.rateOverrides = const [],
  });

  /// The inspector's own unit rates, applied like the server does.
  List<RateOverride> rateOverrides;

  /// Every rate card, any version and currency.
  final List<RateCard> rateCards;
  final int limitPerWindow;
  final int chatDailyLimit;
  final Duration window;
  final Duration leaseDuration;
  final Duration latency;

  final _inspections = <String, Inspection>{};

  /// inspectionId → photo slots (null until uploaded).
  final _photos = <String, List<Uint8List?>>{};
  final _reports = <String, Uint8List>{};
  final _requests = <String, String>{};
  final _leases = <String, DetectionLease>{};
  final _starts = <DateTime>[];
  final _chatTurns = <DateTime>[];
  final _changes = StreamController<void>.broadcast();
  final _rand = Random();

  @override
  String get name => 'Test';

  Future<void> _wait() => Future.delayed(latency);

  void _put(Inspection i) {
    _inspections[i.id] = i;
    _changes.add(null);
  }

  Inspection _get(String id) => _inspections[id] ?? (throw StateError('Inspection $id not found'));

  List<Inspection> _sorted() => _inspections.values.toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  @override
  Stream<List<Inspection>> watchInspections() async* {
    yield _sorted();
    yield* _changes.stream.map((_) => _sorted());
  }

  @override
  Stream<Inspection> watchInspection(String id) async* {
    yield _get(id);
    yield* _changes.stream.map((_) => _inspections[id]).where((i) => i != null).cast<Inspection>();
  }

  @override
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
  }) async {
    if (additionalCosts.values.any((v) => v < 0 || v > AdditionalCost.maxPercent)) {
      throw ArgumentError('Additional costs must be 0–${AdditionalCost.maxPercent.toStringAsFixed(0)}%');
    }
    if (!rateCards.any((c) => c.currency == currency)) throw ArgumentError('No rate card for $currency');
    if (photoCount < 1 || photoCount > PhotoRules.maxCount) {
      throw ArgumentError('photoCount must be 1–${PhotoRules.maxCount}');
    }
    await _wait();
    final existing = _requests[requestId];
    if (existing != null) return existing;

    final now = DateTime.now();
    _starts.removeWhere((t) => now.difference(t) > window);
    if (_starts.length >= limitPerWindow) {
      throw RateLimitedException(_starts.first.add(window).difference(now));
    }
    _starts.add(now);

    final id = 'test-${now.millisecondsSinceEpoch.toRadixString(36)}${_rand.nextInt(1 << 16).toRadixString(36)}';
    _requests[requestId] = id;
    _photos[id] = List.filled(photoCount, null);
    _put(
      Inspection(
        id: id,
        objectName: objectName,
        location: location,
        photoCount: photoCount,
        currency: currency,
        inspectorName: inspectorName,
        weather: weather,
        inspectedAt: inspectedAt,
        additionalCosts: additionalCosts,
        status: InspectionStatus.awaitingUpload,
        createdAt: now,
      ),
    );
    return id;
  }

  @override
  Future<void> uploadPhoto(String inspectionId, int index, Uint8List bytes) async {
    final i = _get(inspectionId);
    final slots = _photos[inspectionId]!;
    if (i.status != InspectionStatus.awaitingUpload || index < 0 || index >= slots.length || slots[index] != null) {
      throw StateError('photos/$index is create-only and must be a reserved slot');
    }
    if (PhotoRules.mimeOf(bytes) == null || bytes.length > PhotoRules.maxBytes) {
      throw ArgumentError('Only JPEG or PNG photos up to 15 MB are accepted.');
    }
    await _wait();
    slots[index] = bytes;
    // 04 · onObjectFinalized(photos/*) → once every slot is filled,
    // detectionJobs/{id} → queued.
    if (slots.every((p) => p != null)) _put(i.copyWith(status: InspectionStatus.queued));
  }

  @override
  Future<List<Uint8List>> loadPhotos(String inspectionId) async => [...?_photos[inspectionId]?.whereType<Uint8List>()];

  @override
  Future<DetectionLease> claimDetection(String inspectionId) async {
    await _wait();
    final i = _get(inspectionId);
    final held = _leases[inspectionId];
    if (i.status == InspectionStatus.detecting && held != null && held.expiresAt.isAfter(DateTime.now())) {
      throw const LeaseException('Another device is running detection.');
    }
    if (i.status != InspectionStatus.queued && i.status != InspectionStatus.detecting) {
      throw LeaseException('Status ${i.status.wire} cannot be claimed.');
    }
    final lease = DetectionLease(
      leaseId: 'lease-${_rand.nextInt(1 << 30)}',
      expiresAt: DateTime.now().add(leaseDuration),
    );
    _leases[inspectionId] = lease;
    _put(i.copyWith(status: InspectionStatus.detecting));
    return lease;
  }

  @override
  Future<Uint8List> loadReport(String inspectionId) async => _reports[inspectionId]!;

  @override
  Future<void> releaseDetection(String inspectionId, DetectionLease lease) async {
    if (_leases[inspectionId]?.leaseId != lease.leaseId) throw const LeaseException('Expired lease');
    _leases.remove(inspectionId);
    _put(_get(inspectionId).copyWith(status: InspectionStatus.queued));
  }

  @override
  Future<void> completeDetection(String inspectionId, DetectionLease lease, Detection detection) async {
    await _wait();
    final held = _leases[inspectionId];
    if (held == null || held.leaseId != lease.leaseId || held.expiresAt.isBefore(DateTime.now())) {
      throw const LeaseException('The detection lease has expired.');
    }
    _leases.remove(inspectionId);
    _put(_get(inspectionId).copyWith(status: InspectionStatus.reviewReady, detection: detection));
  }

  @override
  Future<void> reviseFindings(String inspectionId, List<DamageFinding> findings) async {
    await _wait();
    final i = _get(inspectionId);
    if (i.status != InspectionStatus.reviewReady || i.detection == null) {
      throw StateError('Findings are only editable during review.');
    }
    if (findings.any((f) => f.photoIndex >= i.photoCount)) throw ArgumentError('Finding refers to a missing photo.');
    _put(i.copyWith(detection: i.detection!.withFindings(findings)));
  }

  @override
  Future<void> saveGuidance(String inspectionId, RepairGuidance guidance) async {
    _put(_get(inspectionId).copyWith(guidance: guidance));
  }

  @override
  Future<void> savePlan(String inspectionId, RepairPlan plan) async {
    await _wait();
    final i = _get(inspectionId);
    if (i.status != InspectionStatus.reportPending) throw StateError('Approve the damages before writing the plan.');
    if (plan.items.any((p) => p.item >= (i.review?.items.length ?? 0))) {
      throw ArgumentError('The plan refers to a damage that was not approved.');
    }
    _put(i.copyWith(plan: plan));
  }

  @override
  Future<CostEstimate> prepareReport(String inspectionId, Review? review, String? rateVersion) async {
    await _wait();
    final i = _get(inspectionId);
    if (i.status != InspectionStatus.reviewReady && i.status != InspectionStatus.reportPending) {
      throw StateError('The inspection is not ready to be priced.');
    }
    if (review == null) {
      if (i.detection?.findings.isEmpty != true) throw StateError('Review the findings first.');
      final estimate = CostEstimate(
        currency: i.currency,
        rateVersion: 'not-applicable',
        fees: const {},
        lines: const [],
      );
      _put(i.copyWith(status: InspectionStatus.reportPending, estimate: estimate));
      return estimate;
    }
    if (rateVersion == null) throw ArgumentError('Missing rate version.');
    // The card must match both the requested version and the inspection's currency.
    final card =
        rateCards.where((c) => c.key == RateCard.keyOf(rateVersion, i.currency)).firstOrNull ??
        (throw ArgumentError('Unknown rate card $rateVersion for ${i.currency}'));
    final estimate = card.estimate(review, additional: i.additionalCosts, overrides: rateOverrides);
    _put(i.copyWith(status: InspectionStatus.reportPending, review: review, estimate: estimate));
    return estimate;
  }

  @override
  Future<void> uploadReport(String inspectionId, Uint8List pdf) async {
    await _wait();
    final i = _get(inspectionId);
    if (i.status != InspectionStatus.reportPending && i.status != InspectionStatus.reported) {
      throw StateError('The report can only be uploaded after prepareReport.');
    }
    _reports[inspectionId] = pdf;
    // 10 · onObjectFinalized(report.pdf) → reported.
    _put(i.copyWith(status: InspectionStatus.reported, reportPath: 'test://$inspectionId/report.pdf'));
  }

  @override
  Future<ChatQuota> consumeChatQuota() async {
    await _wait();
    final now = DateTime.now();
    _chatTurns.removeWhere((t) => now.difference(t) > const Duration(hours: 24));
    if (_chatTurns.length >= chatDailyLimit) {
      throw RateLimitedException(
        _chatTurns.first.add(const Duration(hours: 24)).difference(now),
        message: 'Daily cloud chat limit reached ($chatDailyLimit per day).',
      );
    }
    _chatTurns.add(now);
    return ChatQuota(remaining: chatDailyLimit - _chatTurns.length, limit: chatDailyLimit);
  }
}
