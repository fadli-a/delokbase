import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import '../../domain/photos.dart';
import '../../domain/services.dart';
import 'local_prompt_engine.dart';

@JS('delokLocalAI.available')
external JSPromise<JSBoolean> _available(JSBoolean image);

@JS('delokLocalAI.generate')
external JSPromise<JSString> _generate(
  JSString prompt,
  JSString? base64,
  JSString? mimeType,
);

AiEngine createOnDeviceEngine() => WebLocalEngine();

class WebLocalEngine extends LocalPromptEngine {
  @override
  String get id => 'gemini-nano';

  @override
  Future<bool> get supportsImage async =>
      (await _available(true.toJS).toDart).toDart;
  @override
  Future<bool> get supportsText async =>
      (await _available(false.toJS).toDart).toDart;

  @override
  Future<String> generate(String prompt, {Uint8List? photo}) async {
    final response = await _generate(
      prompt.toJS,
      photo == null ? null : base64Encode(photo).toJS,
      photo == null ? null : PhotoRules.mimeOf(photo)?.toJS,
    ).toDart;
    return response.toDart;
  }
}
