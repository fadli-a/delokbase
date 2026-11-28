import 'package:delokbase_app/domain/cost_calculator.dart';
import 'package:delokbase_app/domain/models.dart';
import 'package:delokbase_app/domain/services.dart';

List<RateCard> testCards() => [
  for (final currency in ['IDR', 'USD', 'SGD'])
    RateCard(
      version: '2026-11',
      currency: currency,
      minorUnits: currency == 'IDR' ? 0 : 2,
      items: {
        DamageType.spalling: (label: 'Patch', unit: 'm2', unitRate: currency == 'IDR' ? 1850000.0 : 120.0),
        DamageType.crack: (label: 'Seal', unit: 'm', unitRate: currency == 'IDR' ? 450000.0 : 50.0),
      },
      severityFactor: const {Severity.moderate: 1, Severity.severe: 1.35, Severity.critical: 1.75},
      mobilization: currency == 'IDR'
          ? 2500000
          : currency == 'USD'
          ? 165
          : 200,
      overheadPct: .1,
      taxPct: currency == 'IDR'
          ? .11
          : currency == 'SGD'
          ? .09
          : 0,
      taxLabel: currency == 'SGD' ? 'GST' : 'VAT',
    ),
];

class TestGuidance implements GuidanceRetriever {
  @override
  Future<List<GuidanceExcerpt>> retrieve(DamageType type, {String? component, String? query, int k = 3}) async => [
    GuidanceExcerpt(
      id: 'test-reference',
      source: 'Test manual',
      title: 'Test passage',
      text: 'Test repair text.',
      damageTypes: [type],
      keywords: const [],
    ),
  ];
}
