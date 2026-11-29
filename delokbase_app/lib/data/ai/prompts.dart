import 'dart:convert';
import 'dart:ui' show Offset, Rect;

import '../../domain/models.dart';
import '../../domain/services.dart';

/// Prompts and response parsing shared by every model runtime, so on-device
/// and cloud models are asked exactly the same thing.
abstract final class AiPrompts {
  static final detectionInstruction =
      '''
You are a structural inspection assistant. Analyze the photo of the object and
report the visible damage. Reply ONLY with JSON:
{"findings":[{"type":<type>,"severity":<severity>,"material":<material>,"component":<component>,"description":<short English text>,"confidence":<0..1>,"box_2d":[ymin,xmin,ymax,xmax],"outline":[[y,x],...]}]}
type: ${DamageType.values.map((d) => d.wire).join(', ')}
severity: ${Severity.values.map((s) => s.wire).join(', ')}
material: ${ObjectMaterial.values.map((m) => m.wire).join(', ')}
component: ${objectElements.join(', ')}
The object can be anything (building, structure, equipment, pipe, tank, vehicle part, furniture);
judge the material from what is visible.
Locate every finding on the photo. Coordinates are integers from 0 to 1000,
relative to the image height (y) and width (x), origin at the top-left.
box_2d is the tight box around the damaged region. outline traces the damage
itself with 4 to 40 points: around the edge of the damaged area, or, for a
crack, along the crack line from one end to the other.
Report each distinct damaged region as its own finding.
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
            'type': {
              'type': 'string',
              'enum': DamageType.values.map((d) => d.wire).toList(),
            },
            'severity': {
              'type': 'string',
              'enum': Severity.values.map((s) => s.wire).toList(),
            },
            'material': {
              'type': 'string',
              'enum': ObjectMaterial.values.map((m) => m.wire).toList(),
            },
            'component': {'type': 'string', 'enum': objectElements},
            'description': {'type': 'string'},
            'confidence': {'type': 'number'},
            'box_2d': {
              'type': 'array',
              'items': {'type': 'integer'},
              'minItems': 4,
              'maxItems': 4,
            },
            'outline': {
              'type': 'array',
              'items': {
                'type': 'array',
                'items': {'type': 'integer'},
                'minItems': 2,
                'maxItems': 2,
              },
              'maxItems': 40,
            },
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
    if (excerpts.isEmpty) {
      throw StateError('No reference material is available for this finding.');
    }
    final ctx = excerpts
        .map((e) => '[${e.source}] ${e.title}\n${e.text}')
        .join('\n\n');
    return '''
Damage: ${type.label} on $component (${material.label.toLowerCase()}), ${severity.label.toLowerCase()} severity.

Guideline excerpts:
$ctx

Write short repair guidance (at most 6 numbered points) in English, based ONLY
on the excerpts above. End every point with its source in square brackets,
e.g. [${excerpts.first.source}]. If the excerpts are not enough, say
that an expert assessment is needed.
''';
  }

  /// System instruction for the report chat: grounded in one report only.
  static String chatSystem(String report) =>
      '''
You are the Delokbase report assistant. Answer questions about ONE inspection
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
    if (start < 0 || end <= start)
      throw const FormatException('Missing detection JSON.');
    final decoded = jsonDecode(raw.substring(start, end + 1));
    if (decoded is! Map || decoded['findings'] is! List) {
      throw const FormatException('Expected a findings list.');
    }
    return [for (final entry in decoded['findings'] as List) _finding(entry)];
  }

  static DamageFinding _finding(Object? entry) {
    if (entry is! Map<String, dynamic>)
      throw const FormatException('Invalid finding.');
    final confidence = entry['confidence'];
    final description = entry['description'];
    if (confidence is! num ||
        !confidence.isFinite ||
        confidence < 0 ||
        confidence > 1 ||
        description is! String ||
        description.trim().isEmpty ||
        !DamageType.values.any((t) => t.wire == entry['type']) ||
        !Severity.values.any((s) => s.wire == entry['severity']) ||
        (entry['material'] != null &&
            !ObjectMaterial.values.any((m) => m.wire == entry['material'])) ||
        (entry['component'] != null &&
            !objectElements.contains(entry['component']))) {
      throw const FormatException(
        'The model returned an incomplete or unrecognized finding.',
      );
    }
    final finding = DamageFinding.fromMap(entry);
    return DamageFinding(
      type: finding.type,
      severity: finding.severity,
      description: finding.description,
      confidence: finding.confidence,
      material: finding.material,
      component: finding.component,
      box: _box(entry['box_2d']),
      outline: _outline(entry['outline']),
    );
  }

  /// Gemini's spatial convention: [ymin, xmin, ymax, xmax] on 0..1000.
  /// Anything malformed drops the location, never the finding.
  static Rect? _box(Object? v) {
    if (v is! List || v.length != 4 || v.any((n) => n is! num || !n.isFinite)) return null;
    final [y0, x0, y1, x1] = [for (final n in v.cast<num>()) (n / 1000).clamp(0.0, 1.0).toDouble()];
    final rect = Rect.fromLTRB(x0 < x1 ? x0 : x1, y0 < y1 ? y0 : y1, x0 < x1 ? x1 : x0, y0 < y1 ? y1 : y0);
    return rect.width > 0.002 && rect.height > 0.002 ? rect : null;
  }

  /// [[y, x], ...] on 0..1000 to normalized offsets; at most 40 points.
  static List<Offset> _outline(Object? v) {
    if (v is! List) return const [];
    final points = <Offset>[
      for (final p in v.take(40))
        if (p is List && p.length == 2 && p.every((n) => n is num && n.isFinite))
          Offset(((p[1] as num) / 1000).clamp(0.0, 1.0).toDouble(), ((p[0] as num) / 1000).clamp(0.0, 1.0).toDouble()),
    ];
    return points.length >= 2 ? points : const [];
  }
}
