import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import 'package:delokbase_app/domain/models.dart';
import 'package:delokbase_app/domain/services.dart';

class TestAi implements AiEngine {
  TestAi({this.masks = const [], this.type = DamageType.crack});

  /// Damage type of the one finding [detectDamage] reports.
  final DamageType type;

  /// What [segmentDamage] returns (none by default, so tests take the
  /// trace-and-refine path unless they set masks).
  final List<SegmentMask> masks;

  @override
  String get id => 'test-engine';
  @override
  Future<bool> get supportsText async => true;
  @override
  Future<bool> get supportsImage async => true;
  @override
  Future<List<DamageFinding>> detectDamage(Uint8List image) async => [
    DamageFinding(
      type: type,
      severity: Severity.moderate,
      component: 'Wall',
      material: ObjectMaterial.concrete,
      description: 'Test finding',
      confidence: .8,
      box: Rect.fromLTRB(.1, .2, .6, .7),
      outline: [Offset(.1, .2), Offset(.4, .5), Offset(.6, .7)],
    ),
  ];
  /// Crop-relative trace: a diamond touching the middle of each crop edge,
  /// so tests can check the mapping back to the photo.
  @override
  Future<List<Offset>> traceDamage(Uint8List crop, {required DamageType type, String? component}) async =>
      const [Offset(.5, 0), Offset(1, .5), Offset(.5, 1), Offset(0, .5)];

  @override
  Future<List<SegmentMask>> segmentDamage(Uint8List crop, {required DamageType type, String? component}) async =>
      masks;

  /// Prompt the last [writePlan] received, for assertions.
  String? lastPlanPrompt;

  @override
  Future<RepairPlan> writePlan(String prompt, {required int itemCount}) async {
    lastPlanPrompt = prompt;
    return RepairPlan(
      summary: 'Repair the spalled column first.',
      items: [
        for (var k = 0; k < itemCount; k++)
          PlanItem(
            item: k,
            priority: k == 0 ? RepairPriority.immediate : RepairPriority.planned,
            repair: ['Test repair step ${k + 1}'],
            prevention: ['Test prevention ${k + 1}'],
            sources: const ['Test source'],
          ),
      ],
      engine: id,
      at: DateTime.utc(2026, 11, 29),
    );
  }

  @override
  Future<String> writeGuidance({
    required DamageType type,
    required String component,
    required ObjectMaterial material,
    required Severity severity,
    required List<GuidanceExcerpt> excerpts,
  }) async => excerpts.first.text;
  /// Makes [suggestQuestions] fail, to exercise the fallback questions.
  bool failSuggestions = false;

  /// Makes [suggestQuestions] never answer, to exercise the timeout.
  bool hangSuggestions = false;

  /// Fresh questions each round, so tests can tell rounds apart.
  @override
  Future<List<String>> suggestQuestions({
    required String report,
    required List<ChatTurn> history,
    int count = 3,
  }) async {
    if (failSuggestions) throw const FormatException('No follow-up questions in the reply.');
    if (hangSuggestions) return Completer<List<String>>().future;
    return [for (var k = 1; k <= count; k++) 'Follow-up $k after ${history.length} turns?'];
  }

  @override
  Future<String> chat({required String report, required List<ChatTurn> history, required String question}) async {
    return question.startsWith('Who')
        ? report.split('\n').firstWhere((line) => line.startsWith('Inspector:'))
        : report.split('\n').firstWhere((line) => line.contains('No approved estimate'));
  }
}
