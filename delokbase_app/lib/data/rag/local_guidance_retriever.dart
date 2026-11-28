import '../../domain/models.dart';
import '../../domain/services.dart';

/// Ranks Firestore passages locally before sending the selected excerpts to AI.
class LocalGuidanceRetriever implements GuidanceRetriever {
  LocalGuidanceRetriever(this.loadPassages);

  final Future<List<GuidanceExcerpt>> Function(DamageType type) loadPassages;

  static Set<String> _terms(String s) => s
      .toLowerCase()
      .split(RegExp(r'[^a-z0-9à-ÿ]+'))
      .where((t) => t.length > 2)
      .toSet();

  @override
  Future<List<GuidanceExcerpt>> retrieve(
    DamageType type, {
    String? component,
    String? query,
    int k = 3,
  }) async {
    final corpus = await loadPassages(type);
    final terms = _terms('${component ?? ''} ${query ?? ''}');
    final scored = <(double, GuidanceExcerpt)>[];
    for (final excerpt in corpus) {
      if (!excerpt.damageTypes.contains(type)) continue;
      final words = _terms(
        '${excerpt.title} ${excerpt.keywords.join(' ')} ${excerpt.text}',
      );
      final score =
          10 / excerpt.damageTypes.length + terms.intersection(words).length;
      scored.add((score, excerpt));
    }
    scored.sort((a, b) => b.$1.compareTo(a.$1));
    return [for (final entry in scored.take(k)) entry.$2];
  }
}
