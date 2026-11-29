import 'dart:math' as math;

import 'models.dart';

/// The inspector's own unit rate, saved in `users/{uid}/rateOverrides` and
/// reused: for one damage name on one element, for a damage type on one
/// element, or for a damage type everywhere (`*` = any). The most specific
/// match wins over the rate card; the server applies the same rule.
class RateOverride {
  const RateOverride({
    required this.id,
    required this.currency,
    required this.category,
    required this.element,
    required this.name,
    required this.unit,
    required this.unitRate,
    required this.label,
    required this.source,
  });

  static const any = '*';

  final String id;
  final String currency;
  final DamageType category;
  final String element;
  final String name;
  final String unit;
  final double unitRate;
  final String label;
  final String source;

  /// Own name and element (3) > own name (2) > element (1) > type (0).
  int get specificity => (element != any ? 1 : 0) + (name != any ? 2 : 0);

  bool matches(DamageType type, String component, String damageName) =>
      category == type &&
      (element == any || element == component) &&
      (name == any || name.toLowerCase() == damageName.toLowerCase());

  /// Stable document id for a scope, so saving again updates it.
  static String keyOf(String currency, DamageType category, String element, String name) {
    String slug(String s) => s == any ? 'any' : s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');
    return '$currency~${category.wire}~${slug(element)}~${slug(name)}';
  }

  Map<String, Object?> toMap() => {
    'currency': currency,
    'category': category.wire,
    'element': element,
    'name': name,
    'unit': unit,
    'unitRate': unitRate,
    'label': label,
    'source': source,
  };

  static RateOverride? tryFrom(String id, Map<String, Object?> m) {
    final rate = m['unitRate'];
    if (rate is! num || !DamageType.values.any((t) => t.wire == m['category'])) return null;
    if (!const ['m', 'm2', 'unit'].contains(m['unit'])) return null;
    return RateOverride(
      id: id,
      currency: '${m['currency']}',
      category: DamageType.fromWire(m['category'] as String?),
      element: (m['element'] as String?) ?? any,
      name: (m['name'] as String?) ?? any,
      unit: m['unit'] as String,
      unitRate: rate.toDouble(),
      label: (m['label'] as String?) ?? '',
      source: (m['source'] as String?) ?? '',
    );
  }
}

/// A resolved unit rate for one damage.
typedef ResolvedRate = ({String label, String unit, double unitRate, bool custom});

/// 08 · Rate card: unit rates per damage type, a severity factor, and fees,
/// all in one currency. There is one card per currency (no conversion): the
/// inspection's currency picks the card.
///
/// An immutable Firestore rate card used for the preview and server estimate.
class RateCard {
  const RateCard({
    required this.version,
    required this.currency,
    required this.items,
    required this.severityFactor,
    required this.mobilization,
    required this.overheadPct,
    required this.taxPct,
    this.taxLabel = 'VAT',
    this.minorUnits = 0,
    this.source = '',
  });

  final String version;
  final String currency;
  final Map<DamageType, ({String label, String unit, double unitRate})> items;
  final Map<Severity, double> severityFactor;
  final double mobilization;
  final double overheadPct;
  final double taxPct;

  /// What the tax is called where this currency is used (VAT, GST, …).
  final String taxLabel;

  /// Decimal places money is rounded to: 0 for IDR, 2 for USD/SGD.
  final int minorUnits;

  /// Where the prices come from (a quote, a published price list).
  final String source;

  /// The inspector's own card (versions start with `personal-`), not the
  /// project's shared one.
  bool get personal => version.startsWith('personal-');

  /// The same card under another version (saving makes a new version).
  RateCard withVersion(String v) => RateCard(
    version: v,
    currency: currency,
    items: items,
    severityFactor: severityFactor,
    mobilization: mobilization,
    overheadPct: overheadPct,
    taxPct: taxPct,
    taxLabel: taxLabel,
    minorUnits: minorUnits,
    source: source,
  );

  /// The Firestore document (`rateCards`, `users/{uid}/rateCards`).
  Map<String, Object?> toJson() => {
    'version': version,
    'currency': currency,
    'minorUnits': minorUnits,
    'items': {
      for (final e in items.entries)
        e.key.wire: {'label': e.value.label, 'unit': e.value.unit, 'unitRate': e.value.unitRate},
    },
    'severityFactor': {for (final e in severityFactor.entries) e.key.wire: e.value},
    'fees': {'mobilization': mobilization, 'overheadPct': overheadPct, 'taxPct': taxPct, 'taxLabel': taxLabel},
    'source': source,
    'active': true,
  };

  /// Key used to look a card up: `2026-11:IDR`.
  String get key => keyOf(version, currency);
  static String keyOf(String version, String currency) => '$version:$currency';

  factory RateCard.fromJson(Map<String, Object?> j) {
    final items = Map<String, Object?>.from(j['items'] as Map);
    final sev = Map<String, Object?>.from(j['severityFactor'] as Map);
    final fees = Map<String, Object?>.from(j['fees'] as Map);
    return RateCard(
      version: j['version'] as String,
      currency: j['currency'] as String,
      minorUnits: ((j['minorUnits'] as num?) ?? 0).toInt(),
      items: {
        for (final e in items.entries)
          DamageType.fromWire(e.key): (
            label: (e.value as Map)['label'] as String,
            unit: (e.value as Map)['unit'] as String,
            unitRate: ((e.value as Map)['unitRate'] as num).toDouble(),
          ),
      },
      severityFactor: {
        for (final e in sev.entries)
          Severity.fromWire(e.key): (e.value as num).toDouble(),
      },
      mobilization: (fees['mobilization'] as num).toDouble(),
      overheadPct: (fees['overheadPct'] as num).toDouble(),
      taxPct: (fees['taxPct'] as num).toDouble(),
      taxLabel: (fees['taxLabel'] as String?) ?? 'VAT',
      source: (j['source'] as String?) ?? '',
    );
  }

  /// Unit the rate card expects for [type] (what to measure in step 07).
  String unitFor(DamageType type) => _itemFor(type).unit;

  ({String label, String unit, double unitRate}) _itemFor(DamageType type) =>
      items[type] ?? (throw StateError('No quote for ${type.label}.'));

  /// 2.0 → "2", 2.5 → "2.5".
  static String _pct(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  double _round(double v) {
    final f = math.pow(10, minorUnits);
    return (v * f).roundToDouble() / f;
  }

  /// [additional]: indirect costs as a percentage of the direct cost
  /// (e.g. {AdditionalCost.projectManagement: 3}). They are added before
  /// overhead and tax, which then apply to them too.
  CostEstimate estimate(
    Review review, {
    Map<AdditionalCost, double> additional = const {},
    List<RateOverride> overrides = const [],
  }) => _price([
    for (final item in review.items)
      _line(item.type, item.severity, item.component, item.quantity, name: item.label, overrides: overrides),
  ], additional);

  /// Whether this card can price [type] (has a rate for it).
  bool prices(DamageType type) => items.containsKey(type);

  /// The rate for one damage: the most specific custom rate in this
  /// currency, else the card's rate for the type; null when neither exists.
  ResolvedRate? rateFor(
    DamageType type, {
    required String element,
    required String name,
    List<RateOverride> overrides = const [],
  }) {
    RateOverride? best;
    for (final o in overrides) {
      if (o.currency != currency || !o.matches(type, element, name)) continue;
      if (best == null || o.specificity > best.specificity) best = o;
    }
    if (best != null) return (label: best.label, unit: best.unit, unitRate: best.unitRate, custom: true);
    final item = items[type];
    return item == null ? null : (label: item.label, unit: item.unit, unitRate: item.unitRate, custom: false);
  }

  CostLine _line(
    DamageType type,
    Severity severity,
    String component,
    double quantity, {
    String? name,
    List<RateOverride> overrides = const [],
  }) {
    final rate =
        rateFor(type, element: component, name: name ?? type.label, overrides: overrides) ??
        (throw StateError('No quote for ${type.label}.'));
    final factor = severityFactor[severity] ?? 1;
    final what = name == null || name == rate.label ? rate.label : '$name · ${rate.label}';
    return CostLine(
      label: '$what · $component (${severity.label})',
      quantity: quantity,
      unit: rate.unit,
      unitRate: _round(rate.unitRate * factor),
    );
  }

  CostEstimate _price(
    List<CostLine> lines,
    Map<AdditionalCost, double> additional,
  ) {
    final subtotal = _round(lines.fold<double>(0, (a, l) => a + l.amount));
    final extras = <String, double>{
      for (final c in AdditionalCost.values)
        if ((additional[c] ?? 0) > 0)
          '${c.label} ${_pct(additional[c]!)}%': _round(
            subtotal * additional[c]! / 100,
          ),
    };
    final extraSum = extras.values.fold<double>(0, (a, b) => a + b);
    final overhead = _round((subtotal + mobilization + extraSum) * overheadPct);
    final tax = _round(
      (subtotal + mobilization + extraSum + overhead) * taxPct,
    );
    return CostEstimate(
      rateVersion: version,
      currency: currency,
      lines: lines,
      fees: {
        'Mobilization': mobilization,
        ...extras,
        'Overhead ${(overheadPct * 100).round()}%': overhead,
        if (taxPct > 0) '$taxLabel ${(taxPct * 100).round()}%': tax,
      },
    );
  }
}
