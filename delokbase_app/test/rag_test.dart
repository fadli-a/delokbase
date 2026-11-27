import 'dart:io';

import 'package:delokbase_app/data/rag/local_guidance_retriever.dart';
import 'package:delokbase_app/domain/models.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Serves assets straight from disk.
class _DiskBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async => ByteData.sublistView(File(key).readAsBytesSync());
}

void main() {
  final retriever = LocalGuidanceRetriever(bundle: _DiskBundle());

  test('specific excerpts for the damage type rank first', () async {
    final r = await retriever.retrieve(DamageType.crack, k: 3);
    expect(r.take(2).every((e) => e.damageTypes.contains(DamageType.crack)), isTrue);
    expect(r.first.damageTypes.length, 1, reason: 'catch-all passage must not outrank a specific one');
  });

  test('query terms break ties', () async {
    final r = await retriever.retrieve(DamageType.crack, query: 'epoxy injection port', k: 1);
    expect(r.single.id, 'kb-crack-02');
  });

  test('every damage type has at least one excerpt', () async {
    for (final t in DamageType.values) {
      expect(await retriever.retrieve(t), isNotEmpty, reason: t.name);
    }
  });
}
