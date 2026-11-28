import 'package:delokbase_app/data/rag/local_guidance_retriever.dart';
import 'package:delokbase_app/domain/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const broad = GuidanceExcerpt(
    id: 'broad',
    source: 'Fixture',
    title: 'General inspection',
    text: 'Inspect the affected area.',
    damageTypes: [DamageType.crack, DamageType.wear],
    keywords: [],
  );
  const crack = GuidanceExcerpt(
    id: 'crack',
    source: 'Fixture',
    title: 'Crack documentation',
    text: 'Record the length and location.',
    damageTypes: [DamageType.crack],
    keywords: [],
  );
  const injection = GuidanceExcerpt(
    id: 'injection',
    source: 'Fixture',
    title: 'Injection procedure',
    text: 'Check the epoxy injection port.',
    damageTypes: [DamageType.crack],
    keywords: [],
  );
  final retriever = LocalGuidanceRetriever(
    (_) async => [broad, crack, injection],
  );

  test(
    'specific excerpts for the damage type rank before broad passages',
    () async {
      final results = await retriever.retrieve(DamageType.crack);
      expect(
        results.take(2).map((e) => e.id),
        unorderedEquals(['crack', 'injection']),
      );
      expect(results.last.id, 'broad');
    },
  );

  test('query terms break ties between equally specific passages', () async {
    final results = await retriever.retrieve(
      DamageType.crack,
      query: 'epoxy injection port',
      k: 1,
    );
    expect(results.single.id, 'injection');
  });

  test('no match returns an empty list', () async {
    expect(await retriever.retrieve(DamageType.corrosion), isEmpty);
  });
}
