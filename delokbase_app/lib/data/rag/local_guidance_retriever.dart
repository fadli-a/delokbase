import 'dart:convert';

import 'package:flutter/services.dart' show AssetBundle, rootBundle;

import '../../domain/models.dart';
import '../../domain/services.dart';

/// 06 · Local RAG retrieval: runs on the device over the bundled corpus
/// (assets/kb/repair_guidance.json), so no excerpt leaves the app until the
/// selected passages are sent to the text model.
///
/// Scoring: damage-type match dominates; component and free-text terms break
/// ties via keyword overlap. Small corpus, so a linear scan is enough.
class LocalGuidanceRetriever implements GuidanceRetriever {
  LocalGuidanceRetriever({this.assetPath = 'assets/kb/repair_guidance.json', AssetBundle? bundle})
    : _bundle = bundle ?? rootBundle;

  final String assetPath;
  final AssetBundle _bundle;
  List<GuidanceExcerpt>? _corpus;

  Future<List<GuidanceExcerpt>> _load() async {
    if (_corpus != null) return _corpus!;
    final json = jsonDecode(await _bundle.loadString(assetPath)) as Map<String, Object?>;
    return _corpus = [
      for (final e in json['excerpts'] as List) GuidanceExcerpt.fromMap(Map<String, Object?>.from(e as Map)),
    ];
  }

  static Set<String> _terms(String s) =>
      s.toLowerCase().split(RegExp(r'[^a-z0-9à-ÿ]+')).where((t) => t.length > 2).toSet();

  @override
  Future<List<GuidanceExcerpt>> retrieve(DamageType type, {String? component, String? query, int k = 3}) async {
    final corpus = await _load();
    final q = _terms('${component ?? ''} ${query ?? ''}');
    final scored = <(double, GuidanceExcerpt)>[];
    for (final e in corpus) {
      var score = 0.0;
      if (e.damageTypes.contains(type)) {
        // Specific passages outrank catch-all ones.
        score += 10 / e.damageTypes.length + 5;
      }
      final words = _terms('${e.title} ${e.keywords.join(' ')} ${e.text}');
      score += q.intersection(words).length;
      if (score > 0) scored.add((score, e));
    }
    scored.sort((a, b) => b.$1.compareTo(a.$1));
    return [for (final s in scored.take(k)) s.$2];
  }
}
