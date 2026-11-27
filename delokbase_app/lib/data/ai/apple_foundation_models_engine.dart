import 'dart:io' show Platform;

import 'package:flutter/services.dart';

import '../../domain/models.dart';
import '../../domain/services.dart';
import 'prompts.dart';

AiEngine? createOnDeviceEngine() => Platform.isIOS ? AppleFoundationModelsEngine() : null;

/// Apple Foundation Models (on-device, text only) through the platform
/// channel in ios/Runner/FoundationModelsChannel.swift. Photos go to Gemini
/// cloud on iOS, so [supportsImage] is always false.
class AppleFoundationModelsEngine implements AiEngine {
  static const _channel = MethodChannel('delokbase/foundation_models');

  @override
  String get id => 'apple-foundation-models';

  bool? _available;

  @override
  Future<bool> get supportsImage async => false;

  @override
  Future<bool> get supportsText async {
    if (_available != null) return _available!;
    try {
      return _available = await _channel.invokeMethod<bool>('isAvailable') ?? false;
    } on MissingPluginException {
      return _available = false;
    } on PlatformException {
      return _available = false;
    }
  }

  @override
  Future<List<DamageFinding>> detectDamage(Uint8List jpeg) =>
      throw UnsupportedError('Apple Foundation Models does not analyze photos here.');

  @override
  Future<String> chat({required String report, required List<ChatTurn> history, required String question}) async {
    final text = await _channel.invokeMethod<String>('generate', {
      'prompt': '${AiPrompts.chatSystem(report)}\n${AiPrompts.chatTranscript(history, question)}',
    });
    if (text == null || text.trim().isEmpty) throw StateError('Empty response from Foundation Models');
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
    final text = await _channel.invokeMethod<String>('generate', {
      'prompt': AiPrompts.guidancePrompt(
        type: type,
        component: component,
        material: material,
        severity: severity,
        excerpts: excerpts,
      ),
    });
    if (text == null || text.trim().isEmpty) throw StateError('Empty response from Foundation Models');
    return text;
  }
}
