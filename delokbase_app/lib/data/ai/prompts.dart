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

  /// Zoom-refine prompt: the image is a close-up crop around ONE finding, so
  /// the model can follow the edge at a much higher effective resolution.
  static String traceInstruction(DamageType type, {String? component}) {
    final what = '${type.label.toLowerCase()}${component == null ? '' : ' on the ${component.toLowerCase()}'}';
    final how = type == DamageType.crack
        ? 'Follow the centre line of the crack from one end to the other, in order, with a point at '
              'every bend (10 to 80 points). If it branches, follow the longest branch.'
        : 'Follow the outer edge of the damaged area closely (where the surface is broken, spalled, '
              'rusted, stained or missing), in order around the shape, with a point wherever the edge '
              'changes direction (12 to 80 points). Do not include sound, undamaged surface.';
    return '''
This image is a close-up crop around one damaged area: $what.
Trace that damage precisely. Reply ONLY with JSON: {"outline":[[y,x],...]}
Coordinates are integers from 0 to 1000 relative to THIS image's height (y)
and width (x), origin at the top-left.
$how
If the damage is not visible in this image, return {"outline":[]}.
''';
  }

  /// What to segment for each damage type, in the words a segmentation
  /// model responds to best.
  static String segmentTarget(DamageType type) => switch (type) {
    DamageType.crack => 'cracks',
    DamageType.spalling => 'spalled or broken-off concrete, where the surface is missing and the rough core is exposed',
    DamageType.exposedRebar => 'exposed reinforcing steel bars',
    DamageType.corrosion => 'rusted or corroded surface',
    DamageType.coatingFailure => 'peeling, flaking or blistered paint or coating',
    DamageType.delamination => 'delaminated or detached surface layer',
    DamageType.wear => 'worn or abraded surface',
    DamageType.moisture => 'water stains, damp patches or efflorescence',
    DamageType.decay => 'rotten or decayed material',
    DamageType.deformation => 'bent or deformed part',
    DamageType.breakage => 'broken or missing part',
    DamageType.other => 'damaged area',
  };

  /// Segmentation prompt in the form Google documents for Gemini masks.
  static String segmentInstruction(DamageType type, {String? component}) {
    final where = component == null ? '' : ' on the ${component.toLowerCase()}';
    return 'Give the segmentation masks for the ${segmentTarget(type)}$where in this close-up photo. '
        'Output a JSON list of segmentation masks where each entry contains the 2D bounding box in the key '
        '"box_2d", the segmentation mask in key "mask", and the text label in the key "label". '
        'Use descriptive labels.';
  }

  /// Masks from a segmentation reply. Accepts a JSON list or an object with
  /// a list under "boxes"/"masks"; each mask is either a base64 PNG
  /// probability map over its box_2d (with or without a data: prefix) or
  /// a polygon of [x, y] points on 0..1000. Malformed entries are skipped.
  static List<SegmentMask> parseMasks(String raw) {
    final opens = [raw.indexOf('['), raw.indexOf('{')].where((i) => i >= 0);
    if (opens.isEmpty) return const [];
    final start = opens.reduce((a, b) => a < b ? a : b);
    final end = raw[start] == '[' ? raw.lastIndexOf(']') : raw.lastIndexOf('}');
    if (end <= start) return const [];
    Object? decoded;
    try {
      decoded = jsonDecode(raw.substring(start, end + 1));
    } on FormatException {
      return const [];
    }
    final items = switch (decoded) {
      List() => decoded,
      {'boxes': final List l} || {'masks': final List l} => l,
      _ => const [],
    };
    final out = <SegmentMask>[];
    for (final item in items) {
      if (item is! Map) continue;
      final box = _box(item['box_2d']);
      if (box == null) continue;
      final mask = item['mask'];
      if (mask is String) {
        final comma = mask.indexOf(',');
        final data = mask.startsWith('data:') && comma > 0 ? mask.substring(comma + 1) : mask;
        try {
          final png = base64Decode(data.trim());
          // PNG signature.
          if (png.length > 8 && png[0] == 0x89 && png[1] == 0x50 && png[2] == 0x4E && png[3] == 0x47) {
            out.add(SegmentMask(box: box, png: png));
          }
        } on FormatException {
          continue;
        }
      } else if (mask is List) {
        final polygon = <Offset>[
          for (final p in mask)
            if (p is List && p.length == 2 && p.every((n) => n is num && n.isFinite))
              Offset(((p[0] as num) / 1000).clamp(0.0, 1.0).toDouble(), ((p[1] as num) / 1000).clamp(0.0, 1.0).toDouble()),
        ];
        if (polygon.length >= 3) out.add(SegmentMask(box: box, polygon: polygon));
      }
    }
    return out;
  }

  /// JSON Schema for [traceInstruction].
  static final Map<String, Object?> traceSchema = {
    'type': 'object',
    'properties': {
      'outline': {
        'type': 'array',
        'items': {
          'type': 'array',
          'items': {'type': 'integer'},
          'minItems': 2,
          'maxItems': 2,
        },
        'maxItems': 80,
      },
    },
    'required': ['outline'],
  };

  /// Points from a [traceInstruction] reply, normalized to the crop.
  static List<Offset> parseTrace(String raw) {
    final start = raw.indexOf('{');
    final end = raw.lastIndexOf('}');
    if (start < 0 || end <= start) throw const FormatException('Missing outline JSON.');
    final decoded = jsonDecode(raw.substring(start, end + 1));
    if (decoded is! Map) throw const FormatException('Expected an outline object.');
    return _outline(decoded['outline'], max: 80);
  }

  /// 08b · The repair and prevention plan, written after approval. Every
  /// number comes from the approved review and the server's estimate; the
  /// model only advises. [references] are catalog passages per approved
  /// item, cited as S1, S2… in the reply.
  static String planPrompt(
    Inspection i,
    Review review,
    CostEstimate? estimate, {
    required List<GuidanceExcerpt> references,
    required Map<int, List<String>> referencesByItem,
  }) {
    final b = StringBuffer()
      ..writeln('You are a building and asset maintenance engineer writing the repair section of an inspection report.')
      ..writeln()
      ..writeln('INSPECTION')
      ..writeln('Object: ${i.objectName}${i.location.isEmpty ? '' : '; location: ${i.location}'}'
          '${i.weather == null ? '' : '; weather: ${i.weather!.label}'}.')
      ..writeln()
      ..writeln('APPROVED DAMAGES (quantities and costs are final: never change or invent numbers)');
    for (var k = 0; k < review.items.length; k++) {
      final it = review.items[k];
      final line = estimate != null && k < estimate.lines.length ? estimate.lines[k] : null;
      final refs = referencesByItem[k] ?? const [];
      b.writeln('[$k] ${it.label} (${it.type.label}) on ${it.component}, ${it.material.label.toLowerCase()}, '
          'severity ${it.severity.label.toLowerCase()}; quantity ${_qty(it.quantity)} ${it.unit}'
          '${line == null ? '' : '; estimated cost ${_qty(line.amount)} ${estimate!.currency}'}'
          '${refs.isEmpty ? '' : '; references ${refs.join(', ')}'}.');
    }
    if (references.isNotEmpty) {
      b
        ..writeln()
        ..writeln('REFERENCES (cite by id; use only these)');
      for (var n = 0; n < references.length; n++) {
        final r = references[n];
        b.writeln('[S${n + 1}] ${r.source} - ${r.title}: ${r.text}');
      }
    }
    b
      ..writeln()
      ..writeln('For each damage give:')
      ..writeln('- priority: "immediate" (safety risk or fast deterioration), "soon" (within 3 months), '
          '"planned" (next maintenance cycle) or "monitor".')
      ..writeln('- repair: 3 to 6 short, ordered steps (preparation, method, materials, quality check) '
          'suited to the material and severity.')
      ..writeln('- prevention: 2 to 4 measures that stop it coming back by addressing the cause '
          '(water, cover, coating, drainage, loads, ventilation, maintenance).')
      ..writeln('- sources: the reference ids you used, e.g. ["S1"]; [] when none.')
      ..writeln('When no reference covers a damage, give sound general practice and end the repair steps '
          'with "Verify with a qualified engineer."')
      ..writeln('Then a summary of 2 to 3 sentences for the owner: what is most urgent and why.')
      ..writeln('Reply ONLY with JSON: {"summary":"...","items":[{"item":0,"priority":"soon",'
          '"repair":["..."],"prevention":["..."],"sources":["S1"]}]}. Write in English.');
    return b.toString();
  }

  static String _qty(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  /// JSON Schema for [planPrompt].
  static final Map<String, Object?> planSchema = {
    'type': 'object',
    'properties': {
      'summary': {'type': 'string'},
      'items': {
        'type': 'array',
        'items': {
          'type': 'object',
          'properties': {
            'item': {'type': 'integer'},
            'priority': {
              'type': 'string',
              'enum': RepairPriority.values.map((p) => p.wire).toList(),
            },
            'repair': {'type': 'array', 'items': {'type': 'string'}},
            'prevention': {'type': 'array', 'items': {'type': 'string'}},
            'sources': {'type': 'array', 'items': {'type': 'string'}},
          },
          'required': ['item', 'priority', 'repair', 'prevention'],
        },
      },
    },
    'required': ['summary', 'items'],
  };

  /// A plan from the model's reply, trimmed to what the server accepts:
  /// one entry per approved item (missing ones get an on-site note),
  /// at most 10 steps of 600 characters each. Throws when there is no plan.
  static RepairPlan parsePlan(String raw, {required int itemCount, required String engine}) {
    final start = raw.indexOf('{');
    final end = raw.lastIndexOf('}');
    if (start < 0 || end <= start) throw const FormatException('Missing plan JSON.');
    final decoded = jsonDecode(raw.substring(start, end + 1));
    if (decoded is! Map || decoded['items'] is! List) throw const FormatException('Expected a plan with items.');
    List<String> steps(Object? v, int max) => [
      for (final s in (v is List ? v : const []))
        if ('$s'.trim().isNotEmpty) '$s'.trim().length > 600 ? '$s'.trim().substring(0, 600) : '$s'.trim(),
    ].take(max).toList();
    final byItem = <int, PlanItem>{};
    for (final e in decoded['items'] as List) {
      if (e is! Map) continue;
      final k = e['item'];
      if (k is! num || k < 0 || k >= itemCount || byItem.containsKey(k.toInt())) continue;
      final repair = steps(e['repair'], 10);
      if (repair.isEmpty) continue;
      byItem[k.toInt()] = PlanItem(
        item: k.toInt(),
        priority: RepairPriority.fromWire(e['priority']),
        repair: repair,
        prevention: steps(e['prevention'], 10),
        sources: steps(e['sources'], 10).map((s) => s.length > 400 ? s.substring(0, 400) : s).toList(),
      );
    }
    if (byItem.isEmpty && itemCount > 0) throw const FormatException('The plan covers none of the damages.');
    final summary = '${decoded['summary'] ?? ''}'.trim();
    return RepairPlan(
      summary: summary.length > 4000 ? summary.substring(0, 4000) : summary,
      items: [
        for (var k = 0; k < itemCount; k++)
          byItem[k] ??
              PlanItem(
                item: k,
                priority: RepairPriority.planned,
                repair: const ['No advice was generated for this damage. Assess it on site with a qualified engineer.'],
                prevention: const [],
              ),
      ],
      engine: engine,
      at: DateTime.now(),
    );
  }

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

  /// Next questions for the report chat (see AiEngine.suggestQuestions).
  static String followUpPrompt(String report, List<ChatTurn> history, int count) {
    final b = StringBuffer()
      ..writeln('''
You suggest what to ask next about ONE inspection report, shown below.
Write $count follow-up questions the user could ask after the last answer.
Each is ONE short question of at most 6 words ending with "?", with no answer,
no bullet or number, and no explanation. Each must be answerable from the
report, must not repeat or rephrase a question already asked, and together they
should cover different topics (findings, priority, repair, prevention, cost,
details), the first one building on the last answer. Use the language of the
conversation. Reply with a JSON array of strings only, for example:
["Which damage is most urgent?", "How can rust be prevented?"]

REPORT
$report

CONVERSATION''');
    for (final t in history) {
      b.writeln('${t.fromUser ? 'User' : 'Assistant'}: ${t.text}');
    }
    return b.toString();
  }

  static final Map<String, Object?> questionsSchema = {
    'type': 'array',
    'items': {'type': 'string'},
  };

  /// Longest follow-up question shown, so a chip fits on one or two lines.
  static const maxQuestionLength = 48;

  /// Tolerates code fences and prose around the JSON array. Each item is cut
  /// to its question (no bullet, number or trailing answer); items still too
  /// long, blank or duplicated (ignoring case) are dropped. Throws
  /// FormatException when nothing usable is left.
  static List<String> parseQuestions(String raw, {int max = 3}) {
    Object? decoded;
    final start = raw.indexOf('['), end = raw.lastIndexOf(']');
    if (start >= 0 && end > start) {
      try {
        decoded = jsonDecode(raw.substring(start, end + 1));
      } on FormatException {
        decoded = null;
      }
    }
    final seen = <String>{};
    final out = <String>[];
    if (decoded is List) {
      for (final item in decoded) {
        if (item is! String) continue;
        final q = _cleanQuestion(item);
        if (q != null && seen.add(q.toLowerCase())) out.add(q);
      }
    }
    if (out.isEmpty) throw const FormatException('No follow-up questions in the reply.');
    return out.take(max).toList();
  }

  /// "- 2. Is rust spreading? Yes, the report…" → "Is rust spreading?"
  static String? _cleanQuestion(String raw) {
    var q = raw.trim().replaceFirst(RegExp(r'^([-*•·]|\d+[.)])\s*'), '').trim();
    final mark = q.indexOf('?');
    if (mark >= 0) q = q.substring(0, mark + 1);
    q = q.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (q.length < 4 || q.length > maxQuestionLength || q.endsWith('...') || q.endsWith('…')) return null;
    return q;
  }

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
    final outline = _outline(entry['outline']);
    return DamageFinding.fromMap(entry).copyWith(
      box: _box(entry['box_2d']),
      outline: outline,
      outlineSource: outline.isEmpty ? null : OutlineSource.detected,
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
  static List<Offset> _outline(Object? v, {int max = 40}) {
    if (v is! List) return const [];
    final points = <Offset>[
      for (final p in v.take(max))
        if (p is List && p.length == 2 && p.every((n) => n is num && n.isFinite))
          Offset(((p[1] as num) / 1000).clamp(0.0, 1.0).toDouble(), ((p[0] as num) / 1000).clamp(0.0, 1.0).toDouble()),
    ];
    return points.length >= 2 ? points : const [];
  }
}
