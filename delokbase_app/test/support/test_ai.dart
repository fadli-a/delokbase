import 'dart:typed_data';

import 'package:delokbase_app/domain/models.dart';
import 'package:delokbase_app/domain/services.dart';

class TestAi implements AiEngine {
  @override
  String get id => 'test-engine';
  @override
  Future<bool> get supportsText async => true;
  @override
  Future<bool> get supportsImage async => true;
  @override
  Future<List<DamageFinding>> detectDamage(Uint8List image) async => const [
    DamageFinding(
      type: DamageType.crack,
      severity: Severity.moderate,
      component: 'Wall',
      material: ObjectMaterial.concrete,
      description: 'Test finding',
      confidence: .8,
    ),
  ];
  @override
  Future<String> writeGuidance({
    required DamageType type,
    required String component,
    required ObjectMaterial material,
    required Severity severity,
    required List<GuidanceExcerpt> excerpts,
  }) async => excerpts.first.text;
  @override
  Future<String> chat({required String report, required List<ChatTurn> history, required String question}) async {
    return question.startsWith('Who')
        ? report.split('\n').firstWhere((line) => line.startsWith('Inspector:'))
        : report.split('\n').firstWhere((line) => line.contains('No approved estimate'));
  }
}
