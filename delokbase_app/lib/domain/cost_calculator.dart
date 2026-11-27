import 'dart:math' as math;

import 'models.dart';

/// 08 · Rate card: unit rates per damage type, a severity factor, and fees,
/// all in one currency. There is one card per currency (no conversion): the
/// inspection's currency picks the card.
///
/// The authoritative copy lives server-side in
/// `firebase/functions/src/rate_cards/`; prepareReport runs the same formula
/// there (functions/src/costing.ts). This client copy powers demo mode and the
/// preview before the inspector confirms.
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
      severityFactor: {for (final e in sev.entries) Severity.fromWire(e.key): (e.value as num).toDouble()},
      mobilization: (fees['mobilization'] as num).toDouble(),
      overheadPct: (fees['overheadPct'] as num).toDouble(),
      taxPct: (fees['taxPct'] as num).toDouble(),
      taxLabel: (fees['taxLabel'] as String?) ?? 'VAT',
    );
  }

  /// Unit the rate card expects for [type] (what to measure in step 07).
  String unitFor(DamageType type) => (items[type] ?? items[DamageType.other]!).unit;

  /// 2.0 → "2", 2.5 → "2.5".
  static String _pct(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  double _round(double v) {
    final f = math.pow(10, minorUnits);
    return (v * f).roundToDouble() / f;
  }

  /// [additional]: indirect costs as a percentage of the direct cost
  /// (e.g. {AdditionalCost.projectManagement: 3}). They are added before
  /// overhead and tax, which then apply to them too.
  CostEstimate estimate(Review review, {Map<AdditionalCost, double> additional = const {}}) =>
      _price([_line(review.damageType, review.severity, review.component, review.measurement.quantity)], additional);

  /// Rough figure before anything is measured: one unit of the matching
  /// repair per detected finding, plus the same fees as [estimate]. Shown
  /// as "preliminary"; the real estimate comes from the inspector's review.
  CostEstimate preliminary(List<DamageFinding> findings, {Map<AdditionalCost, double> additional = const {}}) =>
      _price([for (final f in findings) _line(f.type, f.severity, f.component ?? 'Unspecified', 1)], additional);

  CostLine _line(DamageType type, Severity severity, String component, double quantity) {
    final item = items[type] ?? items[DamageType.other]!;
    final factor = severityFactor[severity] ?? 1;
    return CostLine(
      label: '${item.label} · $component (${severity.label})',
      quantity: quantity,
      unit: item.unit,
      unitRate: _round(item.unitRate * factor),
    );
  }

  CostEstimate _price(List<CostLine> lines, Map<AdditionalCost, double> additional) {
    final subtotal = _round(lines.fold<double>(0, (a, l) => a + l.amount));
    final extras = <String, double>{
      for (final c in AdditionalCost.values)
        if ((additional[c] ?? 0) > 0) '${c.label} ${_pct(additional[c]!)}%': _round(subtotal * additional[c]! / 100),
    };
    final extraSum = extras.values.fold<double>(0, (a, b) => a + b);
    final overhead = _round((subtotal + mobilization + extraSum) * overheadPct);
    final tax = _round((subtotal + mobilization + extraSum + overhead) * taxPct);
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
