import 'dart:convert';

import '../../domain/models.dart';
import '../../domain/services.dart';

/// Prompts and response parsing shared by every model runtime, so on-device
/// and cloud models are asked exactly the same thing.
abstract final class AiPrompts {
  static final detectionInstruction =
      '''
You are a structural inspection assistant. Analyze the photo of the object and
report the visible damage. Reply ONLY with JSON:
{"findings":[{"type":<type>,"severity":<severity>,"material":<material>,"component":<component>,"description":<short English text>,"confidence":<0..1>}]}
type: ${DamageType.values.map((d) => d.wire).join(', ')}
severity: ${Severity.values.map((s) => s.wire).join(', ')}
material: ${ObjectMaterial.values.map((m) => m.wire).join(', ')}
component: ${objectElements.join(', ')}
The object can be anything (building, structure, equipment, pipe, tank, vehicle part, furniture);
judge the material from what is visible.
If there is no damage, return {"findings":[]}. Do not guess beyond what is visible.
''';

  /// JSON Schema for the detection response (Prompt API responseConstraint,
  /// Gemini responseJsonSchema).
  static final Map<String, Object?> detectionSchema = {
    'type': 'object',
    'properties': {
      'findings': {
        'type': 'array',
        'items': {
          'type': 'object',
          'properties': {
            'type': {'type': 'string', 'enum': DamageType.values.map((d) => d.wire).toList()},
            'severity': {'type': 'string', 'enum': Severity.values.map((s) => s.wire).toList()},
            'material': {'type': 'string', 'enum': ObjectMaterial.values.map((m) => m.wire).toList()},
            'component': {'type': 'string', 'enum': objectElements},
            'description': {'type': 'string'},
            'confidence': {'type': 'number'},
          },
          'required': ['type', 'severity', 'description', 'confidence'],
        },
      },
    },
    'required': ['findings'],
  };

  static String guidancePrompt({
    required DamageType type,
    required String component,
    required ObjectMaterial material,
    required Severity severity,
    required List<GuidanceExcerpt> excerpts,
  }) {
    final ctx = excerpts.map((e) => '[${e.source}] ${e.title}\n${e.text}').join('\n\n');
    return '''
Damage: ${type.label} on $component (${material.label.toLowerCase()}), ${severity.label.toLowerCase()} severity.

Guideline excerpts:
$ctx

Write short repair guidance (at most 6 numbered points) in English, based ONLY
on the excerpts above. End every point with its source in square brackets,
e.g. [${excerpts.isEmpty ? 'KB-DB §1.1' : excerpts.first.source}]. If the excerpts are not enough, say
that an expert assessment is needed.
''';
  }

  /// System instruction for the report chat: grounded in one report only.
  static String chatSystem(String report) =>
      '''
You are the DelokBase report assistant. Answer questions about ONE inspection
report, using only the report below. If the report does not contain the
answer, say so plainly and suggest what the inspector could check. Do not
invent figures, standards, or prices. Reply in the language of the question,
in at most 6 short sentences or bullet points. Quote amounts exactly as they
appear in the report.

REPORT
$report
''';

  /// Earlier turns plus the new question, for runtimes that take one prompt.
  static String chatTranscript(List<ChatTurn> history, String question) {
    final b = StringBuffer();
    for (final t in history) {
      b.writeln('${t.fromUser ? 'User' : 'Assistant'}: ${t.text}');
    }
    b.write('User: $question\nAssistant:');
    return b.toString();
  }

  /// Tolerates code fences and stray prose around the JSON object.
  static List<DamageFinding> parseFindings(String raw) {
    final start = raw.indexOf('{');
    final end = raw.lastIndexOf('}');
    if (start < 0 || end <= start) return const [];
    final decoded = jsonDecode(raw.substring(start, end + 1));
    if (decoded is! Map) return const [];
    final list = decoded['findings'];
    if (list is! List) return const [];
    return [
      for (final f in list)
        if (f is Map) DamageFinding.fromMap(Map<String, Object?>.from(f)),
    ];
  }
}
