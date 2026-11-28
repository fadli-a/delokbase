import 'package:cloud_firestore/cloud_firestore.dart';

import '../../domain/cost_calculator.dart';
import '../../domain/models.dart';

/// Shared catalogs are published by the project owner. Quotes and references
/// entered in the app are private to the signed-in inspector.
class FirestoreCatalog {
  FirestoreCatalog(this.db, String uid)
    : _owner = db.collection('users').doc(uid);

  final FirebaseFirestore db;
  final DocumentReference<Map<String, dynamic>> _owner;

  Future<List<RateCard>> loadRateCards() async {
    final snapshots = await Future.wait([
      db.collection('rateCards').where('active', isEqualTo: true).get(),
      _owner.collection('rateCards').orderBy('version', descending: true).get(),
    ]);
    final latestByCurrency = <String, RateCard>{};
    for (final snapshot in snapshots) {
      final cards = [
        for (final doc in snapshot.docs)
          if (doc.data()['source'] case final String source when source.trim().isNotEmpty)
            RateCard.fromJson(doc.data()),
      ]..sort((a, b) => a.version.compareTo(b.version));
      for (final card in cards) {
        latestByCurrency[card.currency] = card;
      }
    }
    return latestByCurrency.values.toList();
  }

  Future<List<GuidanceExcerpt>> loadGuidance(DamageType type) async {
    const maxPassages = 50;
    final snapshots = await Future.wait([
      db
          .collection('repairGuidance')
          .where('damageTypes', arrayContains: type.wire)
          .limit(maxPassages)
          .get(),
      _owner
          .collection('repairGuidance')
          .where('damageTypes', arrayContains: type.wire)
          .limit(maxPassages)
          .get(),
    ]);
    return [
      for (final snapshot in snapshots)
        for (final doc in snapshot.docs)
          GuidanceExcerpt.fromMap({...doc.data(), 'id': doc.id}),
    ];
  }

  Future<void> saveRate({
    required String currency,
    required int minorUnits,
    required Map<DamageType, ({String label, String unit, double unitRate})>
    rates,
    required String source,
  }) async {
    final cards = _owner.collection('rateCards');
    final suffix = cards.doc().id;
    final version =
        'personal-${DateTime.now().toUtc().microsecondsSinceEpoch}-$suffix';
    await cards.doc(RateCard.keyOf(version, currency)).set({
      'version': version,
      'currency': currency,
      'minorUnits': minorUnits,
      'items': {
        for (final item in rates.entries)
          item.key.wire: {
            'label': item.value.label,
            'unit': item.value.unit,
            'unitRate': item.value.unitRate,
          },
      },
      'source': source,
      'active': true,
      'severityFactor': {
        for (final severity in Severity.values) severity.wire: 1,
      },
      'fees': {'mobilization': 0, 'overheadPct': 0, 'taxPct': 0},
    });
  }

  Future<void> addGuidance({
    required DamageType type,
    required String title,
    required String source,
    required String text,
  }) async {
    final doc = _owner.collection('repairGuidance').doc();
    await doc.set({
      'id': doc.id,
      'title': title,
      'source': source,
      'text': text,
      'damageTypes': [type.wire],
      'keywords': <String>[],
    });
  }
}
