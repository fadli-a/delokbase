import 'dart:io' show Platform;

import 'package:flutter/services.dart';

import '../../domain/services.dart';
import 'local_prompt_engine.dart';

AiEngine? createOnDeviceEngine() =>
    Platform.isIOS || Platform.isAndroid ? NativeLocalEngine() : null;

class NativeLocalEngine extends LocalPromptEngine {
  static const _channel = MethodChannel('delokbase/hybrid_ai');
  String _runtime = Platform.isIOS ? 'apple-foundation-models' : 'gemini-nano';

  @override
  String get id => _runtime;

  @override
  Future<bool> get supportsImage async =>
      Platform.isAndroid && await supportsText;
  @override
  Future<bool> get supportsText async =>
      await _channel.invokeMethod<bool>('isAvailable', {
        'model': cloudModelName,
      }) ??
      false;

  @override
  Future<String> generate(String prompt, {Uint8List? photo}) async {
    final answer = await _channel.invokeMapMethod<String, String>('generate', {
      'prompt': prompt,
      'model': cloudModelName,
      if (Platform.isIOS) ...{
        'useAgentPlatform': useAgentPlatform,
        'agentPlatformLocation': agentPlatformLocation,
      },
      if (photo != null) 'photo': photo,
    });
    final text = answer?['text'];
    if (text == null || text.trim().isEmpty)
      throw StateError('Empty model response.');
    _runtime = answer!['runtime']!;
    return text;
  }
}
