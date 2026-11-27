import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';

import '../../domain/models.dart';
import '../../domain/photos.dart';
import '../../domain/services.dart';

/// The production backend from docs/architecture.html. Server logic lives in
/// /firebase/functions; this class only calls it and reads Firestore.
///
/// Storage layout (enforced by storage.rules):
///   inspections/{uid}/{inspectionId}/photos/{i}  — private, create-only, JPEG/PNG
///   inspections/{uid}/{inspectionId}/report.pdf  — private, create-only
class FirebaseBackend implements InspectionBackend {
  FirebaseBackend({FirebaseFirestore? db, FirebaseStorage? storage, FirebaseFunctions? functions, FirebaseAuth? auth})
    : _db = db ?? FirebaseFirestore.instance,
      _storage = storage ?? FirebaseStorage.instance,
      _fn =
          functions ??
          FirebaseFunctions.instanceFor(
            region: const String.fromEnvironment('DELOK_FUNCTIONS_REGION', defaultValue: 'asia-southeast2'),
          ),
      _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _db;
  final FirebaseStorage _storage;
  final FirebaseFunctions _fn;
  final FirebaseAuth _auth;

  @override
  String get name => 'Firebase';

  String get _uid => _auth.currentUser?.uid ?? (throw StateError('Not signed in.'));

  Reference _object(String inspectionId, String file) => _storage.ref('inspections/$_uid/$inspectionId/$file');

  Future<Map<String, Object?>> _call(String name, Map<String, Object?> data) async {
    try {
      final res = await _fn.httpsCallable(name).call<Object?>(data);
      return Map<String, Object?>.from((res.data as Map?) ?? const {});
    } on FirebaseFunctionsException catch (e) {
      final details = e.details is Map ? Map<String, Object?>.from(e.details as Map) : const <String, Object?>{};
      if (e.code == 'resource-exhausted' && details['retryAfterMs'] is num) {
        throw RateLimitedException(Duration(milliseconds: (details['retryAfterMs'] as num).toInt()));
      }
      if (e.code == 'failed-precondition' && details['reason'] == 'lease') {
        throw LeaseException(e.message ?? 'Invalid lease.');
      }
      rethrow;
    }
  }

  @override
  Stream<List<Inspection>> watchInspections() => _db
      .collection('inspections')
      .where('ownerUid', isEqualTo: _uid)
      .orderBy('createdAt', descending: true)
      .limit(50)
      .snapshots()
      .map((s) => [for (final d in s.docs) Inspection.fromMap(d.id, d.data())]);

  @override
  Stream<Inspection> watchInspection(String id) =>
      _db.doc('inspections/$id').snapshots().where((d) => d.exists).map((d) => Inspection.fromMap(d.id, d.data()!));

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
    final r = await _call('beginInspection', {
      'requestId': requestId,
      'objectName': objectName,
      'location': location,
      'photoCount': photoCount,
      'currency': currency,
      'inspectorName': inspectorName,
      'weather': weather?.wire,
      'inspectedAt': inspectedAt?.toUtc().toIso8601String(),
      'additionalCosts': AdditionalCost.toWireMap(additionalCosts),
    });
    return r['inspectionId']! as String;
  }

  @override
  Future<void> uploadPhoto(String inspectionId, int index, Uint8List bytes) async {
    final mime = PhotoRules.mimeOf(bytes) ?? (throw ArgumentError('Only JPEG or PNG photos are supported.'));
    await _object(inspectionId, 'photos/$index').putData(bytes, SettableMetadata(contentType: mime));
  }

  @override
  Future<List<Uint8List>> loadPhotos(String inspectionId) async {
    final doc = await _db.doc('inspections/$inspectionId').get();
    final count = ((doc.data()?['photoCount'] as num?) ?? 1).toInt();
    final photos = await Future.wait([
      for (var i = 0; i < count; i++) _object(inspectionId, 'photos/$i').getData(PhotoRules.maxBytes),
    ]);
    return [...photos.whereType<Uint8List>()];
  }

  @override
  Future<DetectionLease> claimDetection(String inspectionId) async {
    final r = await _call('claimDetection', {'inspectionId': inspectionId});
    return DetectionLease(
      leaseId: r['leaseId']! as String,
      expiresAt: DateTime.fromMillisecondsSinceEpoch((r['expiresAtMs']! as num).toInt()),
    );
  }

  @override
  Future<void> completeDetection(String inspectionId, DetectionLease lease, Detection detection) => _call(
    'completeDetection',
    {'inspectionId': inspectionId, 'leaseId': lease.leaseId, 'detection': detection.toMap()},
  );

  @override
  Future<void> saveGuidance(String inspectionId, RepairGuidance guidance) =>
      _call('saveGuidance', {'inspectionId': inspectionId, 'guidance': guidance.toMap()});

  @override
  Future<CostEstimate> prepareReport(String inspectionId, Review review, String rateVersion) async {
    final r = await _call('prepareReport', {
      'inspectionId': inspectionId,
      'review': review.toMap(),
      'rateVersion': rateVersion,
    });
    return CostEstimate.fromMap(Map<String, Object?>.from(r['estimate']! as Map));
  }

  @override
  Future<void> uploadReport(String inspectionId, Uint8List pdf) async {
    await _object(inspectionId, 'report.pdf').putData(pdf, SettableMetadata(contentType: 'application/pdf'));
  }
}
