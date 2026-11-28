import 'dart:typed_data';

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
          useLimitedUseAppCheckTokens: true,
        )
      : FirebaseAI.googleAI(useLimitedUseAppCheckTokens: true);

  late final _vision = _ai.generativeModel(
    model: _modelName,
    systemInstruction: Content.system(AiPrompts.detectionInstruction),
    generationConfig: GenerationConfig(
      temperature: 0.1,
      responseMimeType: 'application/json',
      responseJsonSchema: AiPrompts.detectionSchema,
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
        maxOutputTokens: 600,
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
