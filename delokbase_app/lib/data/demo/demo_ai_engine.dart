import 'dart:typed_data';

import '../../domain/models.dart';
import '../../domain/services.dart';

/// Deterministic stand-in for the model runtimes. Picks a plausible finding
/// from the photo bytes so the same photo always gives the same result.
class DemoAiEngine implements AiEngine {
  const DemoAiEngine();

  @override
  String get id => 'demo';

  @override
  Future<bool> get supportsImage async => true;

  @override
  Future<bool> get supportsText async => true;

  static const _samples = <DamageFinding>[
    DamageFinding(
      type: DamageType.spalling,
      severity: Severity.moderate,
      material: ObjectMaterial.concrete,
      component: 'Wall',
      description: 'Concrete spalled from the wall face; part of the cover is gone.',
      confidence: .86,
    ),
    DamageFinding(
      type: DamageType.crack,
      severity: Severity.severe,
      material: ObjectMaterial.concrete,
      component: 'Slab / floor',
      description: 'Long crack across the slab, visible width > 0.3 mm.',
      confidence: .81,
    ),
    DamageFinding(
      type: DamageType.corrosion,
      severity: Severity.moderate,
      material: ObjectMaterial.steel,
      component: 'Pipe / duct',
      description: 'Surface rust and pitting along the steel pipe.',
      confidence: .9,
    ),
    DamageFinding(
      type: DamageType.coatingFailure,
      severity: Severity.minor,
      material: ObjectMaterial.coating,
      component: 'Tank / vessel',
      description: 'Paint blistering and peeling on the tank shell.',
      confidence: .84,
    ),
    DamageFinding(
      type: DamageType.decay,
      severity: Severity.severe,
      material: ObjectMaterial.timber,
      component: 'Beam',
      description: 'Soft, darkened timber at the beam end, consistent with rot.',
      confidence: .74,
    ),
  ];

  @override
  Future<List<DamageFinding>> detectDamage(Uint8List jpeg) async {
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    var h = 0;
    for (var i = 0; i < jpeg.length; i += 97) {
      h = (h * 31 + jpeg[i]) & 0x7fffffff;
    }
    final first = _samples[h % _samples.length];
    final second = _samples[(h ~/ 7 + 1) % _samples.length];
    return [
      first,
      if (second.type != first.type)
        DamageFinding(
          type: second.type,
          severity: Severity.minor,
          material: second.material,
          component: second.component,
          description: second.description,
          confidence: second.confidence - .25,
        ),
    ];
  }

  /// Topic → keywords (English and Indonesian) → report section.
  static const _topics = <(String, List<String>)>[
    ('Estimate', ['cost', 'price', 'budget', 'total', 'estimate', 'money', 'biaya', 'harga', 'anggaran', 'berapa']),
    ('Repair guidance', ['repair', 'fix', 'guidance', 'how', 'method', 'perbaik', 'panduan', 'cara', 'tangani']),
    (
      'Details',
      [
        'inspector',
        'weather',
        'date',
        'when',
        'where',
        'location',
        'who',
        'photo',
        'inspektur',
        'cuaca',
        'tanggal',
        'kapan',
        'lokasi',
        'siapa',
        'foto',
      ],
    ),
    ('Review', ['measure', 'quantity', 'area', 'size', 'review', 'ukur', 'luas', 'tinjau']),
    (
      'Findings',
      [
        'damage',
        'finding',
        'crack',
        'corrosion',
        'severity',
        'worst',
        'critical',
        'what',
        'found',
        'priority',
        'first',
        'kerusakan',
        'temuan',
        'retak',
        'korosi',
        'parah',
        'prioritas',
        'apa',
      ],
    ),
  ];

  static String? _section(String report, String name) {
    final start = report.indexOf('## $name\n');
    if (start < 0) return null;
    final body = report.substring(start + name.length + 4);
    final end = body.indexOf('\n## ');
    return (end < 0 ? body : body.substring(0, end)).trim();
  }

  /// Answers from the matching report section, so the demo stays grounded in
  /// the open report just like the real models are told to.
  @override
  Future<String> chat({required String report, required List<ChatTurn> history, required String question}) async {
    await Future<void>.delayed(const Duration(milliseconds: 700));
    final q = question.toLowerCase();
    final topic = _topics.where((t) => t.$2.any(q.contains)).firstOrNull?.$1;
    if (topic == null) {
      final findings = _section(report, 'Findings') ?? '';
      final total = (_section(report, 'Estimate') ?? '').split('\n').where((l) => l.startsWith('Total:')).firstOrNull;
      return [
        'Here is a short summary of this report.',
        findings.split('\n').first,
        ?total,
        'Ask me about the damage, the repair steps, the cost, or the inspection details.',
      ].join('\n');
    }
    final body = _section(report, topic);
    if (body == null || body.isEmpty) return "This report doesn't include that yet.";
    final intro = switch (topic) {
      'Estimate' => 'From the approved estimate:',
      'Repair guidance' => 'The repair guidance in this report says:',
      'Details' => 'Inspection details:',
      'Review' => "From the inspector's review:",
      _ => 'Damage found in this report:',
    };
    final lines = body.split('\n').where((l) => l.trim().isNotEmpty).take(7).join('\n');
    return '$intro\n$lines';
  }

  @override
  Future<String> writeGuidance({
    required DamageType type,
    required String component,
    required ObjectMaterial material,
    required Severity severity,
    required List<GuidanceExcerpt> excerpts,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 700));
    if (excerpts.isEmpty) {
      return '1. No guideline excerpts for ${type.label.toLowerCase()} yet; a structural expert assessment is needed.';
    }
    final lines = <String>[];
    for (final e in excerpts) {
      final sentences = e.text.split(RegExp(r'(?<=\.)\s+')).where((s) => s.trim().isNotEmpty);
      for (final s in sentences.take(2)) {
        lines.add('${s.trim()} [${e.source}]');
      }
    }
    if (severity.rank >= Severity.severe.rank) {
      lines.insert(
        0,
        '${severity.label} severity: schedule repair of the $component in this year\'s maintenance budget. [${excerpts.last.source}]',
      );
    }
    return [for (var i = 0; i < lines.length && i < 6; i++) '${i + 1}. ${lines[i]}'].join('\n');
  }
}
