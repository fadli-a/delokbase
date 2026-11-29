import 'dart:typed_data';
import 'dart:ui' show Offset;

import '../../domain/models.dart';
import '../../domain/services.dart';
import 'prompts.dart';

/// Uses the same single-turn prompts for each platform's local runtime.
abstract class LocalPromptEngine implements AiEngine {
  Future<String> generate(String prompt, {Uint8List? photo});

  @override
  Future<List<DamageFinding>> detectDamage(Uint8List jpeg) async =>
      AiPrompts.parseFindings(
        await generate(AiPrompts.detectionInstruction, photo: jpeg),
      );

  @override
  Future<List<Offset>> traceDamage(Uint8List crop, {required DamageType type, String? component}) async =>
      AiPrompts.parseTrace(await generate(AiPrompts.traceInstruction(type, component: component), photo: crop));

  @override
  Future<RepairPlan> writePlan(String prompt, {required int itemCount}) async =>
      AiPrompts.parsePlan(await generate(prompt), itemCount: itemCount, engine: id);

  /// On-device models do not produce segmentation masks.
  @override
  Future<List<SegmentMask>> segmentDamage(Uint8List crop, {required DamageType type, String? component}) =>
      throw UnsupportedError('On-device models do not segment.');

  @override
  Future<String> chat({
    required String report,
    required List<ChatTurn> history,
    required String question,
  }) => generate(
    '${AiPrompts.chatSystem(report)}\n${AiPrompts.chatTranscript(history, question)}',
  );

  @override
  Future<List<String>> suggestQuestions({
    required String report,
    required List<ChatTurn> history,
    int count = 3,
  }) async => AiPrompts.parseQuestions(
    await generate(AiPrompts.followUpPrompt(report, history, count)),
    max: count,
  );

  @override
  Future<String> writeGuidance({
    required DamageType type,
    required String component,
    required ObjectMaterial material,
    required Severity severity,
    required List<GuidanceExcerpt> excerpts,
  }) => generate(
    AiPrompts.guidancePrompt(
      type: type,
      component: component,
      material: material,
      severity: severity,
      excerpts: excerpts,
    ),
  );
}

const useAgentPlatform = bool.fromEnvironment('DELOK_USE_AGENT_PLATFORM');
const agentPlatformLocation = String.fromEnvironment(
  'DELOK_AGENT_PLATFORM_LOCATION',
  defaultValue: 'global',
);

const cloudModelName = String.fromEnvironment(
  'DELOK_GEMINI_MODEL',
  defaultValue: 'gemini-3.5-flash-lite',
);
