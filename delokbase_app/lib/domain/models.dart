/// Inspection domain model, mirroring the Firestore documents written by the
/// Cloud Functions in /firebase/functions (see docs/architecture.html).
library;

import 'dart:ui' show Offset, Rect;

/// Lifecycle of `inspections/{id}.status`, in pipeline order.
enum InspectionStatus {
  /// 02 · beginInspection reserved a slot; the photo is not uploaded yet.
  awaitingUpload('awaiting_upload', 'Awaiting upload', 1),

  /// 04 · onObjectFinalized(input.jpg) created `detectionJobs/{id}`.
  queued('queued', 'Queued', 2),

  /// 05 · An app holds the detection lease (claimDetection).
  detecting('detecting', 'Detecting', 3),

  /// 05 · completeDetection stored the findings.
  reviewReady('review_ready', 'Ready for review', 4),

  /// 08 · prepareReport froze the approved snapshot and the cost.
  reportPending('report_pending', 'Report pending', 5),

  /// 10 · onObjectFinalized(report.pdf) attached the private PDF.
  reported('reported', 'Reported', 6),

  failed('failed', 'Failed', 0);

  const InspectionStatus(this.wire, this.label, this.step);
  final String wire;
  final String label;

  /// Progress through the 6 server-side states (for `DsSteps`).
  final int step;

  static const stepCount = 6;

  static InspectionStatus fromWire(String? s) => values.firstWhere((v) => v.wire == s, orElse: () => failed);
}

/// Damage that can occur on any object, whatever it is made of.
enum DamageType {
  crack('crack', 'Crack'),
  spalling('spalling', 'Spalling / chipping'),
  exposedRebar('exposed_rebar', 'Exposed reinforcement'),
  corrosion('corrosion', 'Corrosion / rust'),
  coatingFailure('coating_failure', 'Coating failure'),
  delamination('delamination', 'Delamination'),
  wear('wear', 'Wear / abrasion'),
  moisture('moisture', 'Moisture / leak'),
  decay('decay', 'Rot / decay'),
  deformation('deformation', 'Deformation'),
  breakage('breakage', 'Breakage / missing part'),
  other('other', 'Other');

  const DamageType(this.wire, this.label);
  final String wire;
  final String label;

  static DamageType fromWire(String? s) => values.firstWhere((v) => v.wire == s, orElse: () => other);
}

enum Severity {
  minor('minor', 'Minor', 1),
  moderate('moderate', 'Moderate', 2),
  severe('severe', 'Severe', 3),
  critical('critical', 'Critical', 4);

  const Severity(this.wire, this.label, this.rank);
  final String wire;
  final String label;
  final int rank;

  static Severity fromWire(String? s) => values.firstWhere((v) => v.wire == s, orElse: () => moderate);
}

/// What the damaged part is made of. Named to avoid Flutter's `Material`.
enum ObjectMaterial {
  concrete('concrete', 'Concrete'),
  steel('steel', 'Steel / metal'),
  masonry('masonry', 'Masonry / brick'),
  timber('timber', 'Timber'),
  asphalt('asphalt', 'Asphalt'),
  coating('coating', 'Paint / coating'),
  polymer('polymer', 'Plastic / polymer'),
  glass('glass', 'Glass'),
  composite('composite', 'Composite'),
  other('other', 'Other');

  const ObjectMaterial(this.wire, this.label);
  final String wire;
  final String label;

  static ObjectMaterial fromWire(String? s) => values.firstWhere((v) => v.wire == s, orElse: () => other);
}

/// Weather at the time of the inspection (affects how photos read).
enum Weather {
  sunny('sunny', 'Sunny'),
  partlyCloudy('partly_cloudy', 'Partly cloudy'),
  cloudy('cloudy', 'Cloudy'),
  rainy('rainy', 'Rainy'),
  thunderstorm('thunderstorm', 'Thunderstorm'),
  windy('windy', 'Windy'),
  foggy('foggy', 'Foggy');

  const Weather(this.wire, this.label);
  final String wire;
  final String label;

  static Weather? fromWire(String? s) => values.where((v) => v.wire == s).firstOrNull;
}

/// Indirect costs added to an estimate as a percentage of the direct cost.
enum AdditionalCost {
  miscEngineering('misc_engineering', 'Miscellaneous engineering'),
  safetyHealth('safety_health', 'Labor safety & health equipment'),
  airPollution('air_pollution', 'Air pollution prevention'),
  projectManagement('project_management', 'Project management'),
  temporaryElectricity('temporary_electricity', 'Temporary electricity');

  const AdditionalCost(this.wire, this.label);
  final String wire;
  final String label;

  /// Highest percentage the form and the server accept.
  static const maxPercent = 20.0;

  static AdditionalCost? fromWire(String? s) => values.where((v) => v.wire == s).firstOrNull;

  /// {'misc_engineering': 2.5, …} ⇄ {AdditionalCost.miscEngineering: 2.5, …}
  static Map<String, double> toWireMap(Map<AdditionalCost, double> m) => {
    for (final e in m.entries) e.key.wire: e.value,
  };

  static Map<AdditionalCost, double> fromWireMap(Object? raw) {
    if (raw is! Map) return const {};
    return {
      for (final e in raw.entries)
        if (fromWire('${e.key}') != null && e.value is num) fromWire('${e.key}')!: (e.value as num).toDouble(),
    };
  }
}

/// Generic parts of an object an inspector can attribute damage to.
const objectElements = <String>[
  'Wall',
  'Column',
  'Beam',
  'Slab / floor',
  'Roof',
  'Foundation',
  'Joint / connection',
  'Pipe / duct',
  'Tank / vessel',
  'Surface',
  'Other',
];

/// A named kind of damage for an element, from the damage catalog: the
/// project's defaults (`damageCatalog`) or the inspector's own
/// (`users/{uid}/damageCatalog`), reusable across inspections. [category]
/// is one of the base damage types, which sets the overlay colour, the
/// on-device refinement and the default rate.
class DamageName {
  const DamageName({required this.id, required this.element, required this.name, required this.category, this.custom = false, this.order = 0});

  final String id;
  final String element;
  final String name;
  final DamageType category;

  /// The inspector's own entry (not a project default).
  final bool custom;
  final int order;

  static DamageName? tryFrom(String id, Map<String, Object?> m, {bool custom = false}) {
    final name = (m['name'] as String?)?.trim() ?? '';
    final element = (m['element'] as String?)?.trim() ?? '';
    if (name.isEmpty || element.isEmpty || !DamageType.values.any((t) => t.wire == m['category'])) return null;
    return DamageName(
      id: id,
      element: element,
      name: name,
      category: DamageType.fromWire(m['category'] as String?),
      custom: custom,
      order: ((m['order'] as num?) ?? 0).toInt(),
    );
  }
}

/// How a finding's outline was obtained, from roughest to most precise.
enum OutlineSource {
  detected('detected', 'AI outline'),
  traced('traced', 'Traced by AI on a close-up'),
  mask('mask', 'Pixel mask from Gemini'),
  refined('refined', 'Refined to pixels on the device'),
  snapped('snapped', 'Snapped to the crack'),
  edited('edited', 'Edited by the inspector');

  const OutlineSource(this.wire, this.label);
  final String wire;
  final String label;

  static OutlineSource? fromWire(Object? v) => values.where((s) => s.wire == v).firstOrNull;
}

class DamageFinding {
  const DamageFinding({
    required this.type,
    required this.severity,
    required this.description,
    required this.confidence,
    this.material,
    this.component,
    this.photoIndex = 0,
    this.box,
    this.outline = const [],
    this.outlineSource,
    this.label,
  });

  final DamageType type;
  final Severity severity;
  final String description;
  final double confidence;
  final ObjectMaterial? material;
  final String? component;

  /// Which of the inspection's photos this was seen on (0-based).
  final int photoIndex;

  /// Where the damage is on the photo, in normalized image coordinates
  /// (0..1, origin top-left). Null when the model gave no location.
  final Rect? box;

  /// Damage region traced on the photo (normalized 0..1): a closed polygon
  /// for areas, or points along the line for cracks. Empty when unknown.
  final List<Offset> outline;

  /// How [outline] was made; null for findings saved before this existed.
  final OutlineSource? outlineSource;

  /// The inspector's own name for this damage (from the damage catalog);
  /// null shows the [type]'s label.
  final String? label;

  /// What to call this damage: the custom [label], or the type's label.
  String get name => (label?.trim().isNotEmpty ?? false) ? label!.trim() : type.label;

  DamageFinding copyWith({
    DamageType? type,
    Severity? severity,
    ObjectMaterial? material,
    String? component,
    String? label,
    bool clearLabel = false,
    int? photoIndex,
    Rect? box,
    List<Offset>? outline,
    OutlineSource? outlineSource,
    bool clearGeometry = false,
  }) => DamageFinding(
    type: type ?? this.type,
    severity: severity ?? this.severity,
    description: description,
    confidence: confidence,
    material: material ?? this.material,
    component: component ?? this.component,
    label: clearLabel ? null : (label ?? this.label),
    photoIndex: photoIndex ?? this.photoIndex,
    box: clearGeometry ? null : (box ?? this.box),
    outline: clearGeometry ? const [] : (outline ?? this.outline),
    outlineSource: outlineSource ?? this.outlineSource,
  );

  Map<String, Object?> toMap() => {
    'type': type.wire,
    'severity': severity.wire,
    'description': description,
    'confidence': confidence,
    'material': material?.wire,
    'component': component,
    'photoIndex': photoIndex,
    if (box case final b?) 'box': {'left': b.left, 'top': b.top, 'right': b.right, 'bottom': b.bottom},
    if (outline.isNotEmpty) 'outline': [for (final p in outline) {'x': p.dx, 'y': p.dy}],
    if (outlineSource case final s?) 'outlineSource': s.wire,
    if (label case final l? when l.trim().isNotEmpty) 'label': l.trim(),
  };

  factory DamageFinding.fromMap(Map<String, Object?> m) => DamageFinding(
    type: DamageType.fromWire(m['type'] as String?),
    severity: Severity.fromWire(m['severity'] as String?),
    description: (m['description'] as String?) ?? '',
    confidence: ((m['confidence'] as num?) ?? 0).toDouble(),
    material: m['material'] == null ? null : ObjectMaterial.fromWire(m['material'] as String?),
    component: m['component'] as String?,
    photoIndex: ((m['photoIndex'] as num?) ?? 0).toInt(),
    box: _box(m['box']),
    outlineSource: OutlineSource.fromWire(m['outlineSource']),
    label: m['label'] as String?,
    outline: [
      for (final p in (m['outline'] as List? ?? const []))
        if (p case {'x': final num x, 'y': final num y}) Offset(x.toDouble(), y.toDouble()),
    ],
  );

  static Rect? _box(Object? v) {
    if (v case {'left': final num l, 'top': final num t, 'right': final num r, 'bottom': final num b}) {
      final rect = Rect.fromLTRB(l.toDouble(), t.toDouble(), r.toDouble(), b.toDouble());
      return rect.width > 0 && rect.height > 0 ? rect : null;
    }
    return null;
  }
}

class Detection {
  const Detection({required this.findings, required this.engine, required this.at, this.editedAt});
  final List<DamageFinding> findings;

  /// When the inspector last corrected the findings (areas, deletions).
  final DateTime? editedAt;

  /// Which runtime produced it, e.g. `gemini-nano`, `gemini-cloud`.
  final String engine;
  final DateTime at;

  Map<String, Object?> toMap() => {
    'findings': [for (final f in findings) f.toMap()],
    'engine': engine,
    'at': at.toIso8601String(),
  };

  factory Detection.fromMap(Map<String, Object?> m) => Detection(
    findings: [
      for (final f in (m['findings'] as List? ?? const [])) DamageFinding.fromMap(Map<String, Object?>.from(f as Map)),
    ],
    engine: (m['engine'] as String?) ?? 'unknown',
    at: DateTime.tryParse('${m['at']}') ?? DateTime.now(),
    editedAt: m['editedAt'] == null ? null : DateTime.tryParse('${m['editedAt']}'),
  );

  Detection withFindings(List<DamageFinding> next, {DateTime? editedAt}) =>
      Detection(findings: next, engine: engine, at: at, editedAt: editedAt ?? DateTime.now());
}

/// One retrieved passage from the local repair-guidance corpus.
class GuidanceExcerpt {
  const GuidanceExcerpt({
    required this.id,
    required this.source,
    required this.title,
    required this.text,
    required this.damageTypes,
    required this.keywords,
  });

  final String id;
  final String source;
  final String title;
  final String text;
  final List<DamageType> damageTypes;
  final List<String> keywords;

  factory GuidanceExcerpt.fromMap(Map<String, Object?> m) => GuidanceExcerpt(
    id: m['id'] as String,
    source: m['source'] as String,
    title: m['title'] as String,
    text: m['text'] as String,
    damageTypes: [for (final t in m['damageTypes'] as List) DamageType.fromWire(t as String)],
    keywords: [for (final k in (m['keywords'] as List? ?? const [])) k as String],
  );

  Map<String, Object?> toCitation() => {'id': id, 'source': source, 'title': title, 'text': text};
}

class RepairGuidance {
  const RepairGuidance({required this.text, required this.sources, required this.engine});
  final String text;
  final List<Map<String, Object?>> sources;
  final String engine;

  Map<String, Object?> toMap() => {'text': text, 'sources': sources, 'engine': engine};

  factory RepairGuidance.fromMap(Map<String, Object?> m) => RepairGuidance(
    text: (m['text'] as String?) ?? '',
    sources: [for (final s in (m['sources'] as List? ?? const [])) Map<String, Object?>.from(s as Map)],
    engine: (m['engine'] as String?) ?? 'unknown',
  );
}

enum MeasureMethod { photo, field }

class Measurement {
  const Measurement({
    required this.method,
    this.photoIndex = 0,
    required this.quantity,
    required this.unit,
    this.outline = const [],
    this.reference,
    this.referenceLengthM,
  });

  final MeasureMethod method;

  /// Photo the outline and scale were drawn on (0-based).
  final int photoIndex;
  final double quantity;

  /// `m2`, `m` or `unit`.
  final String unit;

  /// Damage outline in normalized image coordinates (0..1).
  final List<Offset> outline;

  /// Calibration segment in normalized image coordinates.
  final (Offset, Offset)? reference;
  final double? referenceLengthM;

  Map<String, Object?> toMap() => {
    'method': method.name,
    'photoIndex': photoIndex,
    'quantity': quantity,
    'unit': unit,
    'outline': [
      for (final p in outline) {'x': p.dx, 'y': p.dy},
    ],
    if (reference != null)
      'reference': [
        {'x': reference!.$1.dx, 'y': reference!.$1.dy},
        {'x': reference!.$2.dx, 'y': reference!.$2.dy},
      ],
    'referenceLengthM': referenceLengthM,
  };

  factory Measurement.fromMap(Map<String, Object?> m) {
    Offset p(Object? o) {
      final mm = Map<String, Object?>.from(o as Map);
      return Offset((mm['x'] as num).toDouble(), (mm['y'] as num).toDouble());
    }

    final ref = m['reference'] as List?;
    return Measurement(
      method: MeasureMethod.values.byName((m['method'] as String?) ?? 'field'),
      photoIndex: ((m['photoIndex'] as num?) ?? 0).toInt(),
      quantity: ((m['quantity'] as num?) ?? 0).toDouble(),
      unit: (m['unit'] as String?) ?? 'm2',
      outline: [for (final o in (m['outline'] as List? ?? const [])) p(o)],
      reference: ref == null || ref.length != 2 ? null : (p(ref[0]), p(ref[1])),
      referenceLengthM: (m['referenceLengthM'] as num?)?.toDouble(),
    );
  }
}

/// Calibration of one photo: a segment of known length in the scene.
class PhotoScale {
  const PhotoScale({required this.photoIndex, required this.reference, required this.lengthM});
  final int photoIndex;

  /// Ends of the reference segment, normalized to the photo (0..1).
  final (Offset, Offset) reference;
  final double lengthM;

  Map<String, Object?> toMap() => {
    'photoIndex': photoIndex,
    'reference': [
      {'x': reference.$1.dx, 'y': reference.$1.dy},
      {'x': reference.$2.dx, 'y': reference.$2.dy},
    ],
    'lengthM': lengthM,
  };

  factory PhotoScale.fromMap(Map<String, Object?> m) {
    final r = [for (final p in m['reference'] as List) Map<String, Object?>.from(p as Map)];
    Offset at(int i) => Offset((r[i]['x'] as num).toDouble(), (r[i]['y'] as num).toDouble());
    return PhotoScale(
      photoIndex: ((m['photoIndex'] as num?) ?? 0).toInt(),
      reference: (at(0), at(1)),
      lengthM: (m['lengthM'] as num).toDouble(),
    );
  }
}

/// One damage the inspector approved for the report: its polygon, what it
/// is, and how much of it there is (measured on the calibrated photo, or in
/// the field).
class ApprovedItem {
  const ApprovedItem({
    required this.type,
    required this.label,
    required this.component,
    required this.material,
    required this.severity,
    required this.photoIndex,
    required this.quantity,
    required this.unit,
    required this.method,
    this.outline = const [],
    this.findingIndex,
  });

  final DamageType type;

  /// What the damage is called in the report (custom name or type label).
  final String label;
  final String component;
  final ObjectMaterial material;
  final Severity severity;
  final int photoIndex;
  final double quantity;

  /// `m2`, `m` or `unit`, as the rate card prices it.
  final String unit;
  final MeasureMethod method;

  /// The approved polygon (normalized to the photo).
  final List<Offset> outline;

  /// Which detection finding this came from; null when added by hand.
  final int? findingIndex;

  Map<String, Object?> toMap() => {
    'type': type.wire,
    'label': label,
    'component': component,
    'material': material.wire,
    'severity': severity.wire,
    'photoIndex': photoIndex,
    'quantity': quantity,
    'unit': unit,
    'method': method.name,
    'outline': [for (final p in outline) {'x': p.dx, 'y': p.dy}],
    'findingIndex': findingIndex,
  };

  factory ApprovedItem.fromMap(Map<String, Object?> m) {
    final type = DamageType.fromWire(m['type'] as String?);
    return ApprovedItem(
      type: type,
      label: (m['label'] as String?) ?? type.label,
      component: (m['component'] as String?) ?? objectElements.last,
      material: ObjectMaterial.fromWire(m['material'] as String?),
      severity: Severity.fromWire(m['severity'] as String?),
      photoIndex: ((m['photoIndex'] as num?) ?? 0).toInt(),
      quantity: ((m['quantity'] as num?) ?? 0).toDouble(),
      unit: (m['unit'] as String?) ?? 'm2',
      method: MeasureMethod.values.byName((m['method'] as String?) ?? 'field'),
      outline: [
        for (final p in (m['outline'] as List? ?? const []))
          if (p case {'x': final num x, 'y': final num y}) Offset(x.toDouble(), y.toDouble()),
      ],
      findingIndex: (m['findingIndex'] as num?)?.toInt(),
    );
  }
}

/// 07 · What the inspector approved for the report: every damage polygon
/// with its measured quantity, and the photo scales they were measured with.
class Review {
  const Review({required this.items, this.scales = const [], this.notes = ''});

  final List<ApprovedItem> items;
  final List<PhotoScale> scales;
  final String notes;

  Map<String, Object?> toMap() => {
    'items': [for (final i in items) i.toMap()],
    'scales': [for (final s in scales) s.toMap()],
    'notes': notes,
  };

  /// Reads both this shape and the earlier one-finding review
  /// ({component, material, damageType, severity, measurement}).
  factory Review.fromMap(Map<String, Object?> m) {
    if (m['items'] is List) {
      return Review(
        items: [for (final i in m['items'] as List) ApprovedItem.fromMap(Map<String, Object?>.from(i as Map))],
        scales: [for (final s in (m['scales'] as List? ?? const [])) PhotoScale.fromMap(Map<String, Object?>.from(s as Map))],
        notes: (m['notes'] as String?) ?? '',
      );
    }
    final legacy = Measurement.fromMap(Map<String, Object?>.from((m['measurement'] as Map?) ?? const {}));
    final type = DamageType.fromWire(m['damageType'] as String?);
    return Review(
      items: [
        ApprovedItem(
          type: type,
          label: type.label,
          component: (m['component'] as String?) ?? objectElements.last,
          material: ObjectMaterial.fromWire(m['material'] as String?),
          severity: Severity.fromWire(m['severity'] as String?),
          photoIndex: legacy.photoIndex,
          quantity: legacy.quantity,
          unit: legacy.unit,
          method: legacy.method,
          outline: legacy.outline,
        ),
      ],
      scales: [
        if (legacy.reference != null && legacy.referenceLengthM != null)
          PhotoScale(photoIndex: legacy.photoIndex, reference: legacy.reference!, lengthM: legacy.referenceLengthM!),
      ],
      notes: (m['notes'] as String?) ?? '',
    );
  }
}

/// How soon a damage should be repaired.
enum RepairPriority {
  immediate('immediate', 'Immediate'),
  soon('soon', 'Within 3 months'),
  planned('planned', 'Planned maintenance'),
  monitor('monitor', 'Monitor');

  const RepairPriority(this.wire, this.label);
  final String wire;
  final String label;

  static RepairPriority fromWire(Object? v) => values.where((p) => p.wire == v).firstOrNull ?? RepairPriority.planned;
}

/// The AI's repair and prevention advice for one approved damage.
class PlanItem {
  const PlanItem({
    required this.item,
    required this.priority,
    required this.repair,
    required this.prevention,
    this.sources = const [],
  });

  /// Index into the review's approved items.
  final int item;
  final RepairPriority priority;
  final List<String> repair;
  final List<String> prevention;

  /// Catalog references the advice drew on ("source: title").
  final List<String> sources;

  Map<String, Object?> toMap() => {
    'item': item,
    'priority': priority.wire,
    'repair': repair,
    'prevention': prevention,
    'sources': sources,
  };

  factory PlanItem.fromMap(Map<String, Object?> m) => PlanItem(
    item: ((m['item'] as num?) ?? 0).toInt(),
    priority: RepairPriority.fromWire(m['priority']),
    repair: [for (final r in (m['repair'] as List? ?? const [])) '$r'],
    prevention: [for (final r in (m['prevention'] as List? ?? const [])) '$r'],
    sources: [for (final r in (m['sources'] as List? ?? const [])) '$r'],
  );
}

/// 08b · Written by the model after approval, before the PDF: how to repair
/// each approved damage and how to keep it from coming back. Quantities and
/// costs stay the server's; the plan only explains and advises.
class RepairPlan {
  const RepairPlan({required this.summary, required this.items, required this.engine, required this.at});
  final String summary;
  final List<PlanItem> items;

  /// Runtime that wrote it, e.g. `gemini-nano`, `gemini-cloud`.
  final String engine;
  final DateTime at;

  PlanItem? forItem(int index) => items.where((p) => p.item == index).firstOrNull;

  Map<String, Object?> toMap() => {
    'summary': summary,
    'items': [for (final i in items) i.toMap()],
    'engine': engine,
    'at': at.toUtc().toIso8601String(),
  };

  factory RepairPlan.fromMap(Map<String, Object?> m) => RepairPlan(
    summary: (m['summary'] as String?) ?? '',
    items: [for (final i in (m['items'] as List? ?? const [])) PlanItem.fromMap(Map<String, Object?>.from(i as Map))],
    engine: (m['engine'] as String?) ?? 'unknown',
    at: DateTime.tryParse('${m['at']}') ?? DateTime.now(),
  );
}

class CostLine {
  const CostLine({required this.label, required this.quantity, required this.unit, required this.unitRate});
  final String label;
  final double quantity;
  final String unit;
  final double unitRate;
  double get amount => quantity * unitRate;

  Map<String, Object?> toMap() => {
    'label': label,
    'quantity': quantity,
    'unit': unit,
    'unitRate': unitRate,
    'amount': amount,
  };

  factory CostLine.fromMap(Map<String, Object?> m) => CostLine(
    label: m['label'] as String,
    quantity: (m['quantity'] as num).toDouble(),
    unit: m['unit'] as String,
    unitRate: (m['unitRate'] as num).toDouble(),
  );
}

/// 08 · Measured quantity × unit rate + fees, frozen with its rate version.
class CostEstimate {
  const CostEstimate({required this.rateVersion, required this.currency, required this.lines, required this.fees});

  final String rateVersion;
  final String currency;
  final List<CostLine> lines;

  /// Named fees already computed, e.g. {'Mobilization': 2500000, 'VAT 11%': …}.
  final Map<String, double> fees;

  double get subtotal => lines.fold(0, (s, l) => s + l.amount);
  double get total => subtotal + fees.values.fold(0, (s, f) => s + f);

  Map<String, Object?> toMap() => {
    'rateVersion': rateVersion,
    'currency': currency,
    'lines': [for (final l in lines) l.toMap()],
    'fees': fees,
    'subtotal': subtotal,
    'total': total,
  };

  factory CostEstimate.fromMap(Map<String, Object?> m) => CostEstimate(
    rateVersion: m['rateVersion'] as String,
    currency: (m['currency'] as String?) ?? 'IDR',
    lines: [for (final l in m['lines'] as List) CostLine.fromMap(Map<String, Object?>.from(l as Map))],
    fees: {for (final e in Map<String, Object?>.from(m['fees'] as Map).entries) e.key: (e.value as num).toDouble()},
  );
}

class Inspection {
  const Inspection({
    required this.id,
    required this.objectName,
    this.photoCount = 1,
    this.currency = 'IDR',
    this.inspectorName = '',
    this.weather,
    this.inspectedAt,
    this.additionalCosts = const {},
    required this.location,
    required this.status,
    required this.createdAt,
    this.detection,
    this.guidance,
    this.review,
    this.estimate,
    this.plan,
    this.reportPath,
    this.error,
  });

  final String id;
  final String objectName;

  /// Number of photos in this inspection (`photos/0.jpg` … `photos/{n-1}.jpg`).
  final int photoCount;

  /// ISO 4217 code the inspection is priced in; picks the rate card.
  final String currency;

  final String inspectorName;
  final Weather? weather;

  /// When the inspection took place on site (picked by the inspector).
  final DateTime? inspectedAt;

  /// Indirect cost percentages, e.g. {miscEngineering: 2.5}.
  final Map<AdditionalCost, double> additionalCosts;
  final String location;
  final InspectionStatus status;
  final DateTime createdAt;
  final Detection? detection;
  final RepairGuidance? guidance;
  final Review? review;
  final CostEstimate? estimate;

  /// AI repair and prevention plan, written after approval.
  final RepairPlan? plan;
  final String? reportPath;
  final String? error;

  /// The finding with the highest severity (then confidence), if any.
  DamageFinding? get primaryFinding {
    final f = [...?detection?.findings];
    if (f.isEmpty) return null;
    f.sort((a, b) {
      final s = b.severity.rank.compareTo(a.severity.rank);
      return s != 0 ? s : b.confidence.compareTo(a.confidence);
    });
    return f.first;
  }

  Inspection copyWith({
    InspectionStatus? status,
    Detection? detection,
    RepairGuidance? guidance,
    Review? review,
    CostEstimate? estimate,
    RepairPlan? plan,
    String? reportPath,
    String? error,
  }) => Inspection(
    id: id,
    objectName: objectName,
    photoCount: photoCount,
    currency: currency,
    inspectorName: inspectorName,
    weather: weather,
    inspectedAt: inspectedAt,
    additionalCosts: additionalCosts,
    location: location,
    status: status ?? this.status,
    createdAt: createdAt,
    detection: detection ?? this.detection,
    guidance: guidance ?? this.guidance,
    review: review ?? this.review,
    estimate: estimate ?? this.estimate,
    plan: plan ?? this.plan,
    reportPath: reportPath ?? this.reportPath,
    error: error ?? this.error,
  );

  factory Inspection.fromMap(String id, Map<String, Object?> m) {
    Map<String, Object?>? sub(String k) => m[k] == null ? null : Map<String, Object?>.from(m[k] as Map);
    final created = m['createdAt'];
    return Inspection(
      id: id,
      objectName: (m['objectName'] as String?) ?? '',
      photoCount: ((m['photoCount'] as num?) ?? 1).toInt(),
      currency: (m['currency'] as String?) ?? 'IDR',
      inspectorName: (m['inspectorName'] as String?) ?? '',
      weather: Weather.fromWire(m['weather'] as String?),
      inspectedAt: _date(m['inspectedAt']),
      additionalCosts: AdditionalCost.fromWireMap(m['additionalCosts']),
      location: (m['location'] as String?) ?? '',
      status: InspectionStatus.fromWire(m['status'] as String?),
      createdAt: created is DateTime
          ? created
          : (created is String ? DateTime.tryParse(created) : null) ??
                // Firestore Timestamp exposes toDate().
                ((created as dynamic)?.toDate() as DateTime?) ??
                DateTime.now(),
      detection: sub('detection') == null ? null : Detection.fromMap(sub('detection')!),
      guidance: sub('guidance') == null ? null : RepairGuidance.fromMap(sub('guidance')!),
      review: sub('review') == null ? null : Review.fromMap(sub('review')!),
      estimate: sub('estimate') == null ? null : CostEstimate.fromMap(sub('estimate')!),
      plan: sub('plan') == null ? null : RepairPlan.fromMap(sub('plan')!),
      reportPath: m['reportPath'] as String?,
      error: m['error'] as String?,
    );
  }
}

DateTime? _date(Object? v) {
  if (v == null) return null;
  if (v is DateTime) return v;
  if (v is String) return DateTime.tryParse(v);
  if (v is num) return DateTime.fromMillisecondsSinceEpoch(v.toInt());
  // Firestore Timestamp exposes toDate().
  return (v as dynamic).toDate() as DateTime?;
}
