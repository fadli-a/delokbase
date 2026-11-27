import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import '../../domain/models.dart';
import '../../domain/photos.dart';
import '../../domain/services.dart';
import 'prompts.dart';

AiEngine? createOnDeviceEngine() => ChromePromptApiEngine();

/// Gemini Nano through Chrome's built-in Prompt API (`LanguageModel`).
///
/// Only used when Chrome reports the model as `available`, so we never start
/// a multi-GB download on the inspector's behalf. Anything else → cloud.
class ChromePromptApiEngine implements AiEngine {
  @override
  String get id => 'gemini-nano';

  JSObject? get _lm => globalContext.has('LanguageModel') ? globalContext['LanguageModel'] as JSObject? : null;

  Future<bool> _available(JSObject options) async {
    final lm = _lm;
    if (lm == null) return false;
    try {
      final p = lm.callMethod<JSPromise<JSString>>('availability'.toJS, options);
      return (await p.toDart).toDart == 'available';
    } catch (_) {
      return false;
    }
  }

  static JSObject _opts({required bool image}) =>
      {
            'expectedInputs': [
              {
                'type': 'text',
                'languages': ['en'],
              },
              if (image) {'type': 'image'},
            ],
            'expectedOutputs': [
              {
                'type': 'text',
                'languages': ['en'],
              },
            ],
          }.jsify()!
          as JSObject;

  @override
  Future<bool> get supportsImage => _available(_opts(image: true));

  @override
  Future<bool> get supportsText => _available(_opts(image: false));

  Future<JSObject> _session({required bool image, String? system}) async {
    final options = _opts(image: image);
    if (system != null) {
      options['initialPrompts'] = [
        {'role': 'system', 'content': system},
      ].jsify();
    }
    return (await _lm!.callMethod<JSPromise<JSObject>>('create'.toJS, options).toDart);
  }

  Future<String> _prompt(JSObject session, JSAny input, {Map<String, Object?>? schema}) async {
    try {
      final opts = schema == null ? null : {'responseConstraint': schema}.jsify();
      final r = await session.callMethod<JSPromise<JSString>>('prompt'.toJS, input, opts).toDart;
      return r.toDart;
    } finally {
      session.callMethod<JSAny?>('destroy'.toJS);
    }
  }

  @override
  Future<List<DamageFinding>> detectDamage(Uint8List jpeg) async {
    final session = await _session(image: true, system: AiPrompts.detectionInstruction);
    final blob = web.Blob([jpeg.toJS].toJS, web.BlobPropertyBag(type: PhotoRules.mimeOf(jpeg) ?? 'image/jpeg'));
    // jsify() can't carry a Blob, so the message is assembled by hand.
    JSObject part(String type, JSAny value) => JSObject()
      ..['type'] = type.toJS
      ..['value'] = value;
    final message = JSObject()
      ..['role'] = 'user'.toJS
      ..['content'] = [part('text', 'Analyze this photo.'.toJS), part('image', blob)].toJS;
    final raw = await _prompt(session, [message].toJS, schema: AiPrompts.detectionSchema);
    return AiPrompts.parseFindings(raw);
  }

  @override
  Future<String> chat({required String report, required List<ChatTurn> history, required String question}) async {
    final session = await _session(image: false, system: AiPrompts.chatSystem(report));
    return _prompt(session, AiPrompts.chatTranscript(history, question).toJS);
  }

  @override
  Future<String> writeGuidance({
    required DamageType type,
    required String component,
    required ObjectMaterial material,
    required Severity severity,
    required List<GuidanceExcerpt> excerpts,
  }) async {
    final session = await _session(image: false);
    final prompt = AiPrompts.guidancePrompt(
      type: type,
      component: component,
      material: material,
      severity: severity,
      excerpts: excerpts,
    );
    return _prompt(session, prompt.toJS);
  }
}
