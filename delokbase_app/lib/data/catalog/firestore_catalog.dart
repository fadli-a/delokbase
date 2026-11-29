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

  /// The inspector's own unit rates (all currencies).
  Future<List<RateOverride>> loadRateOverrides() async {
    final snapshot = await _owner.collection('rateOverrides').get();
    return [for (final doc in snapshot.docs) ?RateOverride.tryFrom(doc.id, doc.data())];
  }

  /// Saves (or replaces) a custom rate for its scope.
  Future<void> saveRateOverride(RateOverride o) => _owner
      .collection('rateOverrides')
      .doc(RateOverride.keyOf(o.currency, o.category, o.element, o.name))
      .set({...o.toMap(), 'updatedAt': FieldValue.serverTimestamp()});

  Future<void> removeRateOverride(String id) => _owner.collection('rateOverrides').doc(id).delete();

  /// Saves and removes several of the inspector's rates in one batch.
  Future<void> writeRateOverrides({List<RateOverride> upserts = const [], List<RateOverride> removals = const []}) async {
    final rates = _owner.collection('rateOverrides');
    final batch = db.batch();
    for (final o in upserts) {
      batch.set(rates.doc(RateOverride.keyOf(o.currency, o.category, o.element, o.name)), {
        ...o.toMap(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
    for (final o in removals) {
      batch.delete(rates.doc(o.id.isNotEmpty ? o.id : RateOverride.keyOf(o.currency, o.category, o.element, o.name)));
    }
    await batch.commit();
  }

  /// The damage catalog: project defaults per element, then the
  /// inspector's own names. Entries that do not parse are skipped.
  Future<List<DamageName>> loadDamageNames() async {
    final snapshots = await Future.wait([
      db.collection('damageCatalog').get(),
      _owner.collection('damageCatalog').get(),
    ]);
    return [
      for (final (n, snapshot) in snapshots.indexed)
        for (final doc in snapshot.docs) ?DamageName.tryFrom(doc.id, doc.data(), custom: n == 1),
    ]..sort((a, b) {
      final e = a.element.compareTo(b.element);
      if (e != 0) return e;
      if (a.custom != b.custom) return a.custom ? 1 : -1;
      final o = a.order.compareTo(b.order);
      return o != 0 ? o : a.name.compareTo(b.name);
    });
  }

  /// Saves the inspector's own damage name for [element], for reuse.
  Future<DamageName> addDamageName({required String element, required String name, required DamageType category}) async {
    final doc = _owner.collection('damageCatalog').doc();
    await doc.set({
      'element': element,
      'name': name.trim(),
      'category': category.wire,
      'createdAt': FieldValue.serverTimestamp(),
    });
    return DamageName(id: doc.id, element: element, name: name.trim(), category: category, custom: true);
  }

  Future<void> removeDamageName(String id) => _owner.collection('damageCatalog').doc(id).delete();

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

  /// Saves [draft] as the inspector's current card for its currency: a new
  /// `personal-…` version, so inspections priced earlier keep theirs.
  Future<RateCard> saveRateCard(RateCard draft) async {
    final cards = _owner.collection('rateCards');
    final version = 'personal-${DateTime.now().toUtc().microsecondsSinceEpoch}-${cards.doc().id}';
    final card = draft.withVersion(version);
    await cards.doc(RateCard.keyOf(version, card.currency)).set(card.toJson());
    return card;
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
