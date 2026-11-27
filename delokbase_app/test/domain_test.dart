import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:delokbase_app/core/util/format.dart';
import 'package:delokbase_app/data/ai/prompts.dart';
import 'package:delokbase_app/data/demo/demo_backend.dart';
import 'package:delokbase_app/domain/cost_calculator.dart';
import 'package:delokbase_app/domain/models.dart';
import 'package:delokbase_app/domain/photos.dart';
import 'package:delokbase_app/domain/services.dart';
import 'package:delokbase_app/features/review/measure.dart';
import 'package:flutter_test/flutter_test.dart';

RateCard loadCard([String file = '2026-11.json']) =>
    RateCard.fromJson(jsonDecode(File('assets/rate_cards/$file').readAsStringSync()) as Map<String, Object?>);

List<RateCard> allCards() => [
  for (final f in Directory('assets/rate_cards').listSync().whereType<File>().where((f) => f.path.endsWith('.json')))
    loadCard(f.uri.pathSegments.last),
];

Review review({double qty = 2, Severity sev = Severity.moderate, DamageType type = DamageType.spalling}) => Review(
  component: 'Beam',
  material: ObjectMaterial.concrete,
  damageType: type,
  severity: sev,
  measurement: Measurement(method: MeasureMethod.field, quantity: qty, unit: 'm2'),
);

final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0, 0]);
final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);

void main() {
  test('PhotoRules.mimeOf sniffs magic bytes', () {
    expect(PhotoRules.mimeOf(jpeg), 'image/jpeg');
    expect(PhotoRules.mimeOf(png), 'image/png');
    expect(PhotoRules.mimeOf(Uint8List.fromList(utf8.encode('GIF89a'))), isNull);
  });

  group('RateCard', () {
    test('quantity × unit rate × severity + mobilization, overhead, tax', () {
      final e = loadCard().estimate(review(qty: 2));
      // spalling 1.850.000/m² × 2 m² × 1.0
      expect(e.subtotal, 3700000);
      expect(e.fees['Mobilization'], 2500000);
      expect(e.fees['Overhead 10%'], 620000); // (3.7M + 2.5M) × 10%
      expect(e.fees['VAT 11%'], 750200); // (3.7M + 2.5M + 0.62M) × 11%
      expect(e.total, 3700000 + 2500000 + 620000 + 750200);
      expect(e.rateVersion, '2026-11');
    });

    test('severity factor raises the unit rate', () {
      final card = loadCard();
      final moderate = card.estimate(review(sev: Severity.moderate)).lines.single.unitRate;
      final critical = card.estimate(review(sev: Severity.critical)).lines.single.unitRate;
      expect(critical, moderate * 1.75);
    });

    test('estimate survives a Firestore round trip', () {
      final e = loadCard().estimate(review());
      final back = CostEstimate.fromMap(jsonDecode(jsonEncode(e.toMap())) as Map<String, Object?>);
      expect(back.total, e.total);
      expect(back.fees, e.fees);
    });
  });

  test('additional costs: share of direct cost, before overhead and tax (mirrors costing.test.ts)', () {
    final e = loadCard().estimate(
      review(),
      additional: {
        AdditionalCost.projectManagement: 3,
        AdditionalCost.miscEngineering: 2.5,
        AdditionalCost.airPollution: 0,
      },
    );
    expect(e.fees['Project management 3%'], 111000);
    expect(e.fees['Miscellaneous engineering 2.5%'], 92500);
    expect(e.fees.keys.any((k) => k.startsWith('Air pollution')), isFalse, reason: '0% is left out');
    expect(e.fees['Overhead 10%'], 640350);
    expect(e.fees['VAT 11%'], 774824);
  });

  test('preliminary estimate: one unit per finding, fees once', () {
    final card = loadCard();
    final e = card.preliminary(const [
      DamageFinding(type: DamageType.spalling, severity: Severity.moderate, description: '', confidence: .9),
      DamageFinding(type: DamageType.crack, severity: Severity.severe, description: '', confidence: .8),
    ]);
    // 1 m² spalling × 1,850,000 + 1 m crack × 450,000 × 1.35
    expect(e.lines, hasLength(2));
    expect(e.subtotal, 1850000 + 607500);
    expect(e.fees['Mobilization'], 2500000, reason: 'mobilization is charged once');
    // Same fee maths as a full estimate.
    final overhead = ((1850000 + 607500 + 2500000) * .1).roundToDouble();
    expect(e.fees['Overhead 10%'], overhead);
  });

  group('RateCard per currency', () {
    test('USD: cents and no tax line (mirrors costing.test.ts)', () {
      final e = loadCard('2026-11-usd.json').estimate(review(qty: 1.5, sev: Severity.severe));
      expect(e.lines.single.unitRate, 162);
      expect(e.fees['Overhead 10%'], 40.8);
      expect(e.fees.keys.any((k) => k.startsWith('Sales tax')), isFalse);
      expect(e.total, closeTo(243 + 165 + 40.8, 1e-9));
    });

    test('SGD: GST label (mirrors costing.test.ts)', () {
      final e = loadCard('2026-11-sgd.json').estimate(
        Review(
          component: 'Wall',
          material: ObjectMaterial.concrete,
          damageType: DamageType.crack,
          severity: Severity.moderate,
          measurement: const Measurement(method: MeasureMethod.field, quantity: 2, unit: 'm'),
        ),
      );
      expect(e.fees['GST 9%'], 29.7);
    });

    test('at least 10 currencies, each with display info and a valid card', () {
      final cards = allCards();
      final codes = {for (final c in cards) c.currency};
      expect(codes.length, greaterThanOrEqualTo(10));
      expect(codes.length, cards.length, reason: 'one card per currency');
      for (final c in cards) {
        expect(Fmt.currencies.containsKey(c.currency), isTrue, reason: '${c.currency} has no symbol/name');
        expect(c.minorUnits, Fmt.currencies[c.currency]!.$2, reason: '${c.currency} rounding matches display');
        expect(c.items.keys.toSet(), DamageType.values.toSet(), reason: '${c.currency} prices every damage type');
      }
    });

    test('app and server rate cards are identical', () {
      final names = [
        for (final c in allCards()) c.currency == 'IDR' ? '2026-11.json' : '2026-11-${c.currency.toLowerCase()}.json',
      ];
      expect(File('../firebase/functions/src/rate_cards/index.ts').readAsStringSync(), contains(names.first));
      for (final f in names) {
        expect(
          File('assets/rate_cards/$f').readAsStringSync(),
          File('../firebase/functions/src/rate_cards/$f').readAsStringSync(),
          reason: f,
        );
      }
    });
  });

  group('Measure', () {
    const img = Size(2000, 1000);
    // Reference 0.1 width = 200 px = 1 m → 0.005 m/px.
    final k = Measure.metresPerPixel((const Offset(0, 0), const Offset(.1, 0)), 1, img)!;

    test('calibration', () => expect(k, closeTo(.005, 1e-9)));

    test('area of a 400×200 px rectangle is 2 m² × 1 m = 2 m²', () {
      final rect = [const Offset(.1, .1), const Offset(.3, .1), const Offset(.3, .3), const Offset(.1, .3)];
      expect(Measure.area(rect, img, k), closeTo(2 * 1, 1e-9));
    });

    test('polyline length', () {
      expect(Measure.length([const Offset(0, .5), const Offset(.2, .5)], img, k), closeTo(2, 1e-9));
    });

    test('no scale without a usable reference', () {
      expect(Measure.metresPerPixel(null, 1, img), isNull);
      expect(Measure.metresPerPixel((const Offset(.5, .5), const Offset(.5, .5)), 1, img), isNull);
      expect(Measure.metresPerPixel((const Offset(0, 0), const Offset(.1, 0)), 0, img), isNull);
    });
  });

  group('AiPrompts.parseFindings', () {
    test('reads fenced JSON and maps wire names', () {
      final f = AiPrompts.parseFindings('''```json
{"findings":[{"type":"exposed_rebar","severity":"severe","material":"steel","component":"Pipe / duct","description":"x","confidence":0.7}]}
```''');
      expect(f.single.type, DamageType.exposedRebar);
      expect(f.single.severity, Severity.severe);
      expect(f.single.component, 'Pipe / duct');
      expect(f.single.material, ObjectMaterial.steel);
    });

    test('garbage gives no findings instead of throwing', () {
      expect(AiPrompts.parseFindings('sorry, I cannot help with that'), isEmpty);
    });
  });

  group('Fmt', () {
    test('rupiah and English number format', () {
      expect(Fmt.idr(12500000), 'Rp12,500,000');
      expect(Fmt.num(1234.5), '1,234.5');
      expect(Fmt.num(2), '2');
      expect(Fmt.qty(3.25, 'm2'), '3.25 m²');
      expect(Fmt.money(1234.5, 'USD'), r'$1,234.50');
      expect(Fmt.money(29.7, 'SGD'), r'S$29.70');
      expect(Fmt.money(12500000, 'IDR'), 'Rp12,500,000');
      expect(Fmt.money(5, 'XYZ'), 'XYZ 5.00');
    });
  });

  group('DemoBackend', () {
    late DemoBackend b;
    setUp(() => b = DemoBackend(rateCards: allCards(), latency: Duration.zero, limitPerWindow: 2));

    Future<String> begin(String rid, {int photos = 1, String currency = 'IDR'}) =>
        b.beginInspection(requestId: rid, objectName: 'Test', location: '', photoCount: photos, currency: currency);

    Future<void> toReview(String id) async {
      await b.uploadPhoto(id, 0, jpeg);
      final lease = await b.claimDetection(id);
      await b.completeDetection(id, lease, Detection(findings: const [], engine: 't', at: DateTime(2026)));
    }

    test('the inspection currency picks the rate card', () async {
      final id = await begin('a', currency: 'USD');
      expect((await b.watchInspection(id).first).currency, 'USD');
      await toReview(id);
      final e = await b.prepareReport(id, review(), '2026-11');
      expect(e.currency, 'USD');
      expect(e.lines.single.unitRate, 120, reason: 'USD spalling rate, not the rupiah one');
    });

    test('inspection details are stored and additional costs reach the estimate', () async {
      final when = DateTime(2026, 11, 28, 9, 30);
      final id = await b.beginInspection(
        requestId: 'd',
        objectName: 'Tank T-01',
        location: 'Site A',
        photoCount: 1,
        currency: 'IDR',
        inspectorName: 'Rina',
        weather: Weather.cloudy,
        inspectedAt: when,
        additionalCosts: {AdditionalCost.projectManagement: 3},
      );
      final i = await b.watchInspection(id).first;
      expect(i.inspectorName, 'Rina');
      expect(i.weather, Weather.cloudy);
      expect(i.inspectedAt, when);
      await toReview(id);
      final e = await b.prepareReport(id, review(), '2026-11');
      expect(e.fees['Project management 3%'], 111000);
    });

    test('additional costs above the limit are refused', () {
      expect(
        () => b.beginInspection(
          requestId: 'x',
          objectName: 'T',
          location: '',
          photoCount: 1,
          currency: 'IDR',
          additionalCosts: {AdditionalCost.miscEngineering: 25},
        ),
        throwsArgumentError,
      );
    });

    test('a currency without a rate card is refused', () {
      expect(() => begin('a', currency: 'XYZ'), throwsArgumentError);
    });

    test('beginInspection is idempotent on requestId', () async {
      expect(await begin('a'), await begin('a'));
    });

    test('rate limit returns retryAfter', () async {
      await begin('a');
      await begin('b');
      expect(
        begin('c'),
        throwsA(isA<RateLimitedException>().having((e) => e.retryAfter.inMinutes, 'retryAfter', greaterThan(0))),
      );
    });

    test('full pipeline walks every status in order', () async {
      final id = await begin('a');
      final seen = <InspectionStatus>[];
      final sub = b.watchInspection(id).listen((i) => seen.add(i.status));

      await b.uploadPhoto(id, 0, jpeg);
      expect(() => b.uploadPhoto(id, 0, jpeg), throwsStateError, reason: 'photos/0 is create-only');

      final lease = await b.claimDetection(id);
      await expectLater(b.claimDetection(id), throwsA(isA<LeaseException>()), reason: 'one job per inspection');
      await b.completeDetection(id, lease, Detection(findings: const [], engine: 'test', at: DateTime(2026)));
      await expectLater(
        b.completeDetection(id, lease, Detection(findings: const [], engine: 'test', at: DateTime(2026))),
        throwsA(isA<LeaseException>()),
        reason: 'a lease completes once',
      );
      await b.prepareReport(id, review(), '2026-11');
      await b.uploadReport(id, Uint8List(4));
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();

      expect(seen.toSet().toList(), [
        InspectionStatus.awaitingUpload,
        InspectionStatus.queued,
        InspectionStatus.detecting,
        InspectionStatus.reviewReady,
        InspectionStatus.reportPending,
        InspectionStatus.reported,
      ]);
    });

    test('prepareReport rejects an unknown rate version', () async {
      final id = await begin('a');
      await b.uploadPhoto(id, 0, jpeg);
      final lease = await b.claimDetection(id);
      await b.completeDetection(id, lease, Detection(findings: const [], engine: 't', at: DateTime(2026)));
      expect(b.prepareReport(id, review(), '1999-01'), throwsArgumentError);
    });

    test('several photos: queued only after the last slot is filled', () async {
      final id = await begin('a', photos: 3);
      await b.uploadPhoto(id, 2, png);
      await b.uploadPhoto(id, 0, jpeg);
      expect((await b.watchInspection(id).first).status, InspectionStatus.awaitingUpload);
      await expectLater(b.claimDetection(id), throwsA(isA<LeaseException>()), reason: 'not queued yet');
      await b.uploadPhoto(id, 1, jpeg);
      final i = await b.watchInspection(id).first;
      expect(i.status, InspectionStatus.queued);
      expect(i.photoCount, 3);
      expect((await b.loadPhotos(id)).map(PhotoRules.mimeOf), ['image/jpeg', 'image/jpeg', 'image/png']);
    });

    test('photo slots are bounded and typed', () async {
      expect(() => begin('x', photos: 0), throwsArgumentError);
      expect(() => begin('y', photos: PhotoRules.maxCount + 1), throwsArgumentError);
      final id = await begin('a', photos: 2);
      expect(() => b.uploadPhoto(id, 2, jpeg), throwsStateError, reason: 'outside the reserved slots');
      expect(() => b.uploadPhoto(id, 0, Uint8List.fromList([1, 2, 3])), throwsArgumentError, reason: 'not an image');
    });
  });
}
