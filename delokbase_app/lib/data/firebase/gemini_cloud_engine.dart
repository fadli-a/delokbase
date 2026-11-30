import 'dart:typed_data';
import 'dart:ui' show Offset;

import 'package:firebase_ai/firebase_ai.dart';

import '../../domain/models.dart';
import '../../domain/photos.dart';
import '../../domain/services.dart';
import '../ai/local_prompt_engine.dart' show agentPlatformLocation, cloudModelName, useAgentPlatform;
import '../ai/prompts.dart';

/// Gemini in the cloud through Firebase AI Logic (App Check-protected,
/// separate quota). Photo analysis on iOS and the fallback everywhere.
class GeminiCloudEngine implements AiEngine {
  GeminiCloudEngine({String? model}) : _modelName = model ?? cloudModelName;

  final String _modelName;

  late final _ai = useAgentPlatform
      ? FirebaseAI.agentPlatform(
          location: agentPlatformLocation,
          useLimitedUseAppCheckTokens: false,
        )
      : FirebaseAI.googleAI(useLimitedUseAppCheckTokens: false);

  late final _vision = _ai.generativeModel(
    model: _modelName,
    systemInstruction: Content.system(AiPrompts.detectionInstruction),
    generationConfig: GenerationConfig(
      temperature: 0.1,
      responseMimeType: 'application/json',
      responseJsonSchema: AiPrompts.detectionSchema,
    ),
  );

  /// Zoom-refine tracer: deterministic, thinking off (Google's guidance for
  /// spatial tasks). Falls back to the model's default thinking if the model
  /// rejects the thinking level.
  GenerativeModel _tracer({required bool minimalThinking}) => _ai.generativeModel(
    model: _modelName,
    generationConfig: GenerationConfig(
      temperature: 0,
      responseMimeType: 'application/json',
      responseJsonSchema: AiPrompts.traceSchema,
      thinkingConfig: minimalThinking ? ThinkingConfig.withThinkingLevel(ThinkingLevel.minimal) : null,
    ),
  );
  late final _tracerFast = _tracer(minimalThinking: true);
  late final _tracerPlain = _tracer(minimalThinking: false);
  bool _thinkingLevelRejected = false;

  /// Segmentation model: Gemini 3.x does not return masks, so this is a
  /// separate model (DELOK_SEGMENT_MODEL, empty to disable), with thinking
  /// off as Google recommends for segmentation.
  static const segmentModelName = String.fromEnvironment('DELOK_SEGMENT_MODEL', defaultValue: 'gemini-2.5-flash');
  late final _segmenter = _ai.generativeModel(
    model: segmentModelName,
    generationConfig: GenerationConfig(
      responseMimeType: 'application/json',
      thinkingConfig: segmentModelName.startsWith('gemini-2.')
          ? ThinkingConfig.withThinkingBudget(0)
          : ThinkingConfig.withThinkingLevel(ThinkingLevel.minimal),
    ),
  );
  bool _segmentationOff = segmentModelName.isEmpty;

  late final _planner = _ai.generativeModel(
    model: _modelName,
    generationConfig: GenerationConfig(
      temperature: 0.3,
      maxOutputTokens: 4096,
      responseMimeType: 'application/json',
      responseJsonSchema: AiPrompts.planSchema,
    ),
  );

  late final _text = _ai.generativeModel(
    model: _modelName,
    generationConfig: GenerationConfig(temperature: 0.2, maxOutputTokens: 1024),
  );

  @override
  String get id => 'gemini-cloud';

  @override
  Future<bool> get supportsImage async => true;

  @override
  Future<bool> get supportsText async => true;

  @override
  Future<List<DamageFinding>> detectDamage(Uint8List jpeg) async {
    final res = await _vision.generateContent([
      Content.multi([
        TextPart('Analyze this photo.'),
        InlineDataPart(PhotoRules.mimeOf(jpeg) ?? 'image/jpeg', jpeg),
      ]),
    ]);
    return AiPrompts.parseFindings(res.text ?? '');
  }

  @override
  Future<List<Offset>> traceDamage(Uint8List crop, {required DamageType type, String? component}) async {
    final prompt = [
      Content.multi([
        TextPart(AiPrompts.traceInstruction(type, component: component)),
        // The crop is small; ask for the highest detail the model offers.
        InlineDataPart(PhotoRules.mimeOf(crop) ?? 'image/png', crop, mediaResolution: MediaResolution.high),
      ]),
    ];
    if (!_thinkingLevelRejected) {
      try {
        return AiPrompts.parseTrace((await _tracerFast.generateContent(prompt)).text ?? '');
      } on FirebaseAIException catch (e) {
        if (!e.message.toLowerCase().contains('thinking')) rethrow;
        _thinkingLevelRejected = true;
      }
    }
    return AiPrompts.parseTrace((await _tracerPlain.generateContent(prompt)).text ?? '');
  }

  @override
  Future<List<SegmentMask>> segmentDamage(Uint8List crop, {required DamageType type, String? component}) async {
    if (_segmentationOff) throw UnsupportedError('Segmentation is turned off.');
    try {
      final res = await _segmenter.generateContent([
        Content.multi([
          TextPart(AiPrompts.segmentInstruction(type, component: component)),
          InlineDataPart(PhotoRules.mimeOf(crop) ?? 'image/png', crop),
        ]),
      ]);
      return AiPrompts.parseMasks(res.text ?? '');
    } on FirebaseAIException catch (e) {
      // The model is not available to this project: stop asking this session.
      final m = e.message.toLowerCase();
      if (m.contains('not found') || m.contains('not supported') || m.contains('permission') || m.contains('404')) {
        _segmentationOff = true;
      }
      rethrow;
    }
  }

  @override
  Future<RepairPlan> writePlan(String prompt, {required int itemCount}) async {
    final res = await _planner.generateContent([Content.text(prompt)]);
    return AiPrompts.parsePlan(res.text ?? '', itemCount: itemCount, engine: id);
  }

  @override
  Future<String> chat({
    required String report,
    required List<ChatTurn> history,
    required String question,
  }) async {
    // The report rides in the system instruction, so a model per conversation.
    final model = _ai.generativeModel(
      model: _modelName,
      systemInstruction: Content.system(AiPrompts.chatSystem(report)),
      generationConfig: GenerationConfig(
        temperature: 0.2,
        maxOutputTokens: 2048,
      ),
    );
    final res = await model.generateContent([
      for (final t in history)
        Content(t.fromUser ? 'user' : 'model', [TextPart(t.text)]),
      Content.text(question),
    ]);
    final text = res.text;
    if (text == null || text.trim().isEmpty)
      throw StateError('The model returned no answer.');
    return text.trim();
  }

  late final _questions = _ai.generativeModel(
    model: _modelName,
    generationConfig: GenerationConfig(
      temperature: 0.5,
      maxOutputTokens: 300,
      responseMimeType: 'application/json',
      responseJsonSchema: AiPrompts.questionsSchema,
    ),
  );

  @override
  Future<List<String>> suggestQuestions({
    required String report,
    required List<ChatTurn> history,
    int count = 3,
  }) async {
    final res = await _questions.generateContent([
      Content.text(AiPrompts.followUpPrompt(report, history, count)),
    ]);
    return AiPrompts.parseQuestions(res.text ?? '', max: count);
  }

  @override
  Future<String> writeGuidance({
    required DamageType type,
    required String component,
    required ObjectMaterial material,
    required Severity severity,
    required List<GuidanceExcerpt> excerpts,
  }) async {
    final res = await _text.generateContent([
      Content.text(
        AiPrompts.guidancePrompt(
          type: type,
          component: component,
          material: material,
          severity: severity,
          excerpts: excerpts,
        ),
      ),
    ]);
    final text = res.text;
    if (text == null || text.trim().isEmpty)
      throw StateError('The model returned no answer.');
    return text.trim();
  }
}
