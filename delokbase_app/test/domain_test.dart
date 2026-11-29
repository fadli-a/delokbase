import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';

import 'package:delokbase_app/core/util/format.dart';
import 'package:delokbase_app/data/ai/prompts.dart';

import 'support/test_backend.dart';
import 'support/test_catalog.dart';

import 'package:delokbase_app/domain/cost_calculator.dart';
import 'package:delokbase_app/domain/models.dart';
import 'package:delokbase_app/domain/photos.dart';
import 'package:delokbase_app/domain/services.dart';
import 'package:delokbase_app/features/review/measure.dart';
import 'package:flutter_test/flutter_test.dart';

RateCard loadCard([String currency = 'IDR']) => testCards().singleWhere((c) => c.currency == currency);

ApprovedItem item({
  double qty = 2,
  Severity sev = Severity.moderate,
  DamageType type = DamageType.spalling,
  String unit = 'm2',
  String? label,
  String component = 'Beam',
}) => ApprovedItem(
  type: type,
  label: label ?? type.label,
  component: component,
  material: ObjectMaterial.concrete,
  severity: sev,
  photoIndex: 0,
  quantity: qty,
  unit: unit,
  method: MeasureMethod.field,
);

Review review({double qty = 2, Severity sev = Severity.moderate, DamageType type = DamageType.spalling}) =>
    Review(items: [item(qty: qty, sev: sev, type: type)]);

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

  group('RateCard per currency', () {
    test('USD: cents and no tax line (mirrors costing.test.ts)', () {
      final e = loadCard('USD').estimate(review(qty: 1.5, sev: Severity.severe));
      expect(e.lines.single.unitRate, 162);
      expect(e.fees['Overhead 10%'], 40.8);
      expect(e.fees.keys.any((k) => k.startsWith('Sales tax')), isFalse);
      expect(e.total, closeTo(243 + 165 + 40.8, 1e-9));
    });

    test('SGD: GST label (mirrors costing.test.ts)', () {
      final e = loadCard('SGD').estimate(
        Review(items: [item(type: DamageType.crack, unit: 'm', component: 'Wall')]),
      );
      expect(e.fees['GST 9%'], 29.7);
    });

    test('missing damage quotes cannot price unrelated repairs', () {
      expect(() => loadCard().estimate(review(type: DamageType.corrosion)), throwsStateError);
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

    test('only an explicit empty list is a clean result', () {
      expect(AiPrompts.parseFindings('{"findings":[]}'), isEmpty);
      for (final raw in ['model refusal', '{}', '{"findings":[{}]}']) {
        expect(() => AiPrompts.parseFindings(raw), throwsFormatException);
      }
    });
  });

  group('Approved damages', () {
    test('every approved damage is its own priced line; fees apply once', () {
      final e = loadCard().estimate(
        Review(
          items: [
            item(qty: 2, label: 'Honeycomb', component: 'Column', sev: Severity.severe),
            item(qty: 3, type: DamageType.crack, unit: 'm', component: 'Beam'),
          ],
        ),
      );
      expect(e.lines, hasLength(2));
      expect(e.lines[0].label, 'Honeycomb · Patch · Column (Severe)');
      expect(e.lines[0].amount, 2 * 1850000 * 1.35);
      // Same rule as the server: damage name · work item, unless they are equal.
      expect(e.lines[1].label, 'Crack · Seal · Beam (Moderate)');
      expect(e.subtotal, 2 * 1850000 * 1.35 + 3 * 450000);
      expect(e.fees['Mobilization'], 2500000);
    });

    test('a review saved before multi-damage approval still reads', () {
      final r = Review.fromMap({
        'component': 'Wall',
        'material': 'masonry',
        'damageType': 'crack',
        'severity': 'severe',
        'notes': 'old',
        'measurement': {
          'method': 'photo',
          'photoIndex': 1,
          'quantity': 2.5,
          'unit': 'm',
          'outline': [
            {'x': .1, 'y': .2},
            {'x': .3, 'y': .4},
          ],
          'reference': [
            {'x': 0, 'y': 0},
            {'x': .5, 'y': 0},
          ],
          'referenceLengthM': 1,
        },
      });
      expect(r.items.single.type, DamageType.crack);
      expect(r.items.single.quantity, 2.5);
      expect(r.items.single.method, MeasureMethod.photo);
      expect(r.scales.single.photoIndex, 1);
      expect(r.notes, 'old');
      final again = Review.fromMap(jsonDecode(jsonEncode(r.toMap())) as Map<String, Object?>);
      expect(again.items.single.label, 'Crack');
      expect(again.scales.single.lengthM, 1);
    });
  });

  group('Custom rates', () {
    RateOverride rate(double unitRate, {String element = RateOverride.any, String name = RateOverride.any, DamageType type = DamageType.spalling, String currency = 'IDR', String unit = 'm2'}) =>
        RateOverride(id: '', currency: currency, category: type, element: element, name: name, unit: unit, unitRate: unitRate, label: 'Rate $unitRate', source: 'Quote');

    final overrides = [
      rate(500000),
      rate(600000, element: 'Column'),
      rate(700000, element: 'Column', name: 'Honeycombing'),
      rate(1, currency: 'USD'),
      rate(150000, type: DamageType.corrosion, unit: 'm2'),
    ];

    test('the most specific custom rate wins over the rate card', () {
      final card = loadCard();
      expect(card.rateFor(DamageType.spalling, element: 'Column', name: 'Honeycombing', overrides: overrides)!.unitRate, 700000);
      expect(card.rateFor(DamageType.spalling, element: 'Column', name: 'Spalling', overrides: overrides)!.unitRate, 600000);
      expect(card.rateFor(DamageType.spalling, element: 'Beam', name: 'Spalling', overrides: overrides)!.unitRate, 500000);
      expect(card.rateFor(DamageType.spalling, element: 'Beam', name: 'Spalling')!.unitRate, 1850000, reason: 'rate card');
      expect(card.rateFor(DamageType.spalling, element: 'Beam', name: 'Spalling')!.custom, isFalse);
    });

    test('a custom rate prices a damage the rate card has no rate for', () {
      final card = loadCard();
      expect(card.rateFor(DamageType.corrosion, element: 'Beam', name: 'Rust'), isNull);
      final e = card.estimate(Review(items: [item(type: DamageType.corrosion, qty: 2)]), overrides: overrides);
      expect(e.lines.single.unitRate, 150000);
      expect(e.lines.single.label, 'Corrosion / rust · Rate 150000.0 · Beam (Moderate)');
    });
  });

  group('Repair plan', () {
    test('the prompt carries the approved numbers and forbids inventing new ones', () {
      final i = Inspection(id: 'x', objectName: 'Tank T-01', location: 'Site A', status: InspectionStatus.reportPending, createdAt: DateTime(2026));
      final r = Review(items: [item(qty: 2.5, label: 'Honeycomb')]);
      final prompt = AiPrompts.planPrompt(
        i,
        r,
        loadCard().estimate(r),
        references: [
          const GuidanceExcerpt(id: 'g1', source: 'Manual', title: 'Patching', text: 'Cut back to sound concrete.', damageTypes: [DamageType.spalling], keywords: []),
        ],
        referencesByItem: const {0: ['S1']},
      );
      expect(prompt, contains('[0] Honeycomb (Spalling / chipping) on Beam'));
      expect(prompt, contains('quantity 2.50 m2'));
      expect(prompt, contains('never change or invent numbers'));
      expect(prompt, contains('[S1] Manual - Patching: Cut back to sound concrete.'));
    });

    test('a reply becomes one entry per damage, trimmed to what the server accepts', () {
      final plan = AiPrompts.parsePlan(
        '```json\n{"summary":"Fix the column first.","items":['
        '{"item":0,"priority":"immediate","repair":["Cut back","Patch"],"prevention":["Seal"],"sources":["S1"]},'
        '{"item":7,"priority":"soon","repair":["Out of range"],"prevention":[]},'
        '{"item":1,"priority":"weird","repair":[],"prevention":[]}]}\n```',
        itemCount: 2,
        engine: 'gemini-cloud',
      );
      expect(plan.summary, 'Fix the column first.');
      expect(plan.items, hasLength(2));
      expect(plan.items[0].priority, RepairPriority.immediate);
      expect(plan.items[0].repair, ['Cut back', 'Patch']);
      expect(plan.items[1].repair.single, contains('Assess it on site'), reason: 'no usable advice for item 1');
      expect(plan.engine, 'gemini-cloud');
    });

    test('a reply without any usable advice is rejected (the hybrid engine then asks the cloud)', () {
      expect(() => AiPrompts.parsePlan('{"summary":"x","items":[]}', itemCount: 1, engine: 'nano'), throwsFormatException);
      expect(() => AiPrompts.parsePlan('no json', itemCount: 1, engine: 'nano'), throwsFormatException);
    });
  });

  group('Damage location', () {
    test('box_2d and outline convert from 0..1000 [y, x] to normalized x/y', () {
      final f = AiPrompts.parseFindings(
        '{"findings":[{"type":"crack","severity":"minor","description":"Hairline crack","confidence":0.7,'
        '"box_2d":[200,100,700,600],"outline":[[200,100],[450,350],[700,600]]}]}',
      ).single;
      expect(f.box, const Rect.fromLTRB(.1, .2, .6, .7));
      expect(f.outline, const [Offset(.1, .2), Offset(.35, .45), Offset(.6, .7)]);
    });

    test('malformed geometry drops the location, not the finding', () {
      final f = AiPrompts.parseFindings(
        '{"findings":[{"type":"spalling","severity":"severe","description":"Spall","confidence":0.9,'
        '"box_2d":[10,20],"outline":[[1,2,3],"x"]}]}',
      ).single;
      expect(f.type, DamageType.spalling);
      expect(f.box, isNull);
      expect(f.outline, isEmpty);
    });

    test('survives the Firestore round trip', () {
      const f = DamageFinding(
        type: DamageType.corrosion,
        severity: Severity.critical,
        description: 'Rust',
        confidence: .99,
        photoIndex: 1,
        box: Rect.fromLTRB(.25, .5, .75, 1),
        outline: [Offset(.25, .5), Offset(.75, .5), Offset(.5, 1)],
      );
      final back = DamageFinding.fromMap(jsonDecode(jsonEncode(f.toMap())) as Map<String, Object?>);
      expect(back.box, f.box);
      expect(back.outline, f.outline);
      expect(DamageFinding.fromMap(const {'type': 'crack', 'severity': 'minor'}).box, isNull);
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

  group('TestBackend', () {
    late TestBackend b;
    setUp(() => b = TestBackend(rateCards: testCards(), latency: Duration.zero, limitPerWindow: 2));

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
