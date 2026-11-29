import 'dart:convert';

import 'package:delokbase_app/app/services.dart';
import 'package:delokbase_app/core/design/design.dart';
import 'package:delokbase_app/core/util/amount_input.dart';
import 'package:delokbase_app/core/util/format.dart';
import 'package:delokbase_app/data/catalog/catalog_screen.dart';
import 'package:delokbase_app/domain/cost_calculator.dart';
import 'package:delokbase_app/domain/models.dart';
import 'package:delokbase_app/domain/reference_rates.dart';
import 'package:delokbase_app/features/catalog/rate_card_screen.dart';
import 'package:delokbase_app/features/inspection/pipeline.dart';
import 'package:delokbase_app/features/review/approve_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/test_ai.dart';
import 'support/test_backend.dart';
import 'support/test_catalog.dart';

AppServices services() {
  final cards = testCards();
  return AppServices(
    backend: TestBackend(rateCards: cards, latency: Duration.zero),
    ai: TestAi(),
    guidance: TestGuidance(),
    rateCards: cards,
  );
}

Widget host(AppServices s, Widget child) => ServicesScope(
  services: s,
  child: MaterialApp(theme: DsTheme.light(), home: child),
);

Finder field(String label) => find.descendant(of: find.widgetWithText(DsTextField, label), matching: find.byType(TextField));

void main() {
  setUpAll(() {
    DsText.useGoogleFonts = false;
    DsText.reset();
  });

  group('Fmt.parseAmount', () {
    test('rupiah, yen and won: dots and commas group thousands', () {
      expect(Fmt.parseAmount('1.250.000', decimals: 0), 1250000);
      expect(Fmt.parseAmount('1,250,000', decimals: 0), 1250000);
      expect(Fmt.parseAmount('450000', decimals: 0), 450000);
      expect(Fmt.parseAmount(' 2 500 000 ', decimals: 0), 2500000);
    });

    test('two-decimal currencies: the last separator is the decimal point when it can be', () {
      expect(Fmt.parseAmount('1,250.50'), 1250.5);
      expect(Fmt.parseAmount('1.250,50'), 1250.5);
      expect(Fmt.parseAmount('12,5'), 12.5);
      expect(Fmt.parseAmount('12.75'), 12.75);
      expect(Fmt.parseAmount('1,250'), 1250, reason: 'three digits after one separator group thousands');
      expect(Fmt.parseAmount('1.000'), 1000);
      expect(Fmt.parseAmount('1.250.000,5'), 1250000.5);
    });

    test('factors and percentages read a comma as the decimal point', () {
      expect(Fmt.parseAmount('1,35', decimals: 4), 1.35);
      expect(Fmt.parseAmount('7,5', decimals: 4), 7.5);
      expect(Fmt.parseAmount('11', decimals: 4), 11);
    });

    test('anything else is not a number', () {
      expect(Fmt.parseAmount(''), isNull);
      expect(Fmt.parseAmount('abc'), isNull);
      expect(Fmt.parseAmount('12a'), isNull);
      expect(Fmt.parseAmount('.,'), isNull);
      expect(Fmt.parseAmount('-5'), isNull);
    });
  });

  group('AmountInputFormatter', () {
    TextEditingValue edit(AmountInputFormatter f, String before, String after, {int? cursor}) => f.formatEditUpdate(
      TextEditingValue(text: before, selection: TextSelection.collapsed(offset: before.length)),
      TextEditingValue(text: after, selection: TextSelection.collapsed(offset: cursor ?? after.length)),
    );

    test('groups thousands while digits are typed', () {
      const f = AmountInputFormatter();
      expect(edit(f, '125', '1250').text, '1,250');
      expect(edit(f, '125,050', '1,250,500').text, '1,250,500');
      expect(edit(f, '1,250,500', '1,250,500.').text, '1,250,500.');
      expect(edit(f, '1,250,500.7', '1,250,500.75').text, '1,250,500.75');
      expect(edit(f, '1,250,500.75', '1,250,500.755').text, '1,250,500.75', reason: 'two decimals at most');
      expect(edit(f, '1,250', '1,250,').text, '1,250', reason: 'the field puts the commas in');
      expect(edit(f, '', '.').text, '0.');
      expect(edit(f, '0', '05').text, '5');
      expect(edit(f, '5', '').text, '');
    });

    test('zero-decimal currencies have no decimal point', () {
      const f = AmountInputFormatter(decimals: 0);
      expect(edit(f, '1', '1.').text, '1');
      expect(edit(f, '321,312', '321,3123').text, '3,213,123');
      expect(AmountInputFormatter.keyboard(0), TextInputType.number);
    });

    test('pasted amounts are read in either style', () {
      expect(edit(const AmountInputFormatter(), '', '1.250,50').text, '1,250.5');
      expect(edit(const AmountInputFormatter(), '', '1,250,500.75').text, '1,250,500.75');
      expect(edit(const AmountInputFormatter(decimals: 0), '', '1.250.000').text, '1,250,000');
      expect(edit(const AmountInputFormatter(), '12', 'abc').text, '12', reason: 'not a number: nothing changes');
    });

    test('the cursor stays next to the digit it was next to', () {
      const f = AmountInputFormatter(decimals: 0);
      final typed = edit(f, '1,250', '1,9250', cursor: 3);
      expect(typed.text, '19,250');
      expect(typed.selection.baseOffset, 3);
      // Backspace right after a comma removes the digit before it.
      final back = f.formatEditUpdate(
        const TextEditingValue(text: '1,250', selection: TextSelection.collapsed(offset: 2)),
        const TextEditingValue(text: '1250', selection: TextSelection.collapsed(offset: 1)),
      );
      expect(back.text, '250');
      expect(back.selection.baseOffset, 0);
    });
  });

  group('Reference prices', () {
    test('cover every currency and damage type, in the suggested units', () {
      expect(referenceRates.keys.toSet(), Fmt.currencies.keys.toSet());
      for (final MapEntry(key: code, value: r) in referenceRates.entries) {
        expect(r.unitRates.keys.toSet(), DamageType.values.toSet(), reason: code);
        for (final MapEntry(key: t, value: v) in r.unitRates.entries) {
          expect(v, greaterThan(0), reason: '$code ${t.wire}');
          if (Fmt.currencies[code]!.$2 == 0) expect(v, v.roundToDouble(), reason: '$code has no minor units');
        }
        expect(r.mobilization, greaterThanOrEqualTo(0), reason: code);
        expect(r.taxPct, inInclusiveRange(0, .3), reason: code);
        expect(r.taxLabel, isNotEmpty, reason: code);
        expect(r.market, isNotEmpty, reason: code);
      }
    });
  });

  group('RateCard', () {
    test('saves and reads back every part, including the source', () {
      final card = testCards().first.withVersion('personal-1-x');
      final back = RateCard.fromJson(jsonDecode(jsonEncode({...card.toJson(), 'source': 'Quote A'})) as Map<String, Object?>);
      expect(back.version, 'personal-1-x');
      expect(back.personal, isTrue);
      expect(back.source, 'Quote A');
      expect(back.items[DamageType.crack], card.items[DamageType.crack]);
      expect(back.severityFactor, card.severityFactor);
      expect(back.mobilization, card.mobilization);
      expect(back.overheadPct, card.overheadPct);
      expect(back.taxPct, card.taxPct);
      expect(back.taxLabel, card.taxLabel);
      expect(card.toJson()['active'], isTrue);
      expect(testCards().first.personal, isFalse);
    });
  });

  group('Rate card editor', () {
    Finder price(String key) => find.byKey(ValueKey('price-$key'));

    /// Scrolls the editor, which is longer than the screen, until [target] shows.
    Future<void> reveal(WidgetTester tester, Finder target) async {
      await tester.dragUntilVisible(target, find.byType(ListView).first, const Offset(0, -300));
      await tester.pumpAndSettle();
    }

    testWidgets('a new card starts from reference prices, and saves only the rows given a price', (tester) async {
      tester.view.physicalSize = const Size(900, 3200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      String text(Finder f) => tester.widget<TextField>(f).controller!.text;
      final s = services();
      await tester.pumpWidget(host(s, const RateCardScreen(currency: 'EUR')));
      await tester.pumpAndSettle();
      expect(find.text('EUR rate card'), findsOneWidget);
      final reference = referenceRates['EUR']!;
      expect(find.textContaining('No EUR rate card yet. The prices are prefilled'), findsOneWidget);
      // Every damage type, with common repair work and its typical price.
      for (final t in DamageType.values) {
        expect(text(price('default-${t.wire}')), Fmt.num(reference.unitRates[t]!), reason: t.label);
      }
      expect(find.text('Crack injection or sealing'), findsOneWidget);
      expect(find.text('Concrete patch repair'), findsOneWidget);
      expect(text(field('Price source')), reference.source);
      expect(text(field('Mobilization')), Fmt.num(reference.mobilization));
      expect(text(field('Tax')), Fmt.num(reference.taxPct * 100));
      expect(text(field('Tax name')), reference.taxLabel);
      expect(find.textContaining('Fill empty rows'), findsNothing, reason: 'a new card has no empty rows');

      await tester.enterText(field('Price source'), '');
      await tester.tap(find.text('Save rate card'));
      await tester.pump();
      expect(find.textContaining('Say where these prices come from'), findsOneWidget);
      await tester.enterText(field('Price source'), 'Contractor quote no. 045, 28 Nov 2026');
      for (final t in DamageType.values) {
        await tester.enterText(price('default-${t.wire}'), '');
      }
      await tester.tap(find.text('Save rate card'));
      await tester.pump();
      expect(find.text('Enter at least one rate.'), findsOneWidget);

      await tester.enterText(price('default-crack'), '1.250,50');
      await tester.enterText(field('Severe'), '1,5');
      await tester.enterText(field('Mobilization'), '1.000');
      await tester.enterText(field('Overhead'), '10');
      await tester.enterText(field('Tax'), '20');
      await tester.pump();
      expect(find.textContaining('the estimate would total'), findsOneWidget);

      // A different price for spalling on columns.
      await tester.tap(find.text('Column'));
      await tester.pumpAndSettle();
      await tester.enterText(price('Column-spalling'), '900');
      await tester.pump();
      expect(find.text('Column · 1 own rate'), findsOneWidget);

      await reveal(tester, find.text('Save rate card'));
      await tester.tap(find.text('Save rate card'));
      await tester.pumpAndSettle();
      final card = s.rateCards['EUR']!;
      expect(card.personal, isTrue);
      expect(card.source, 'Contractor quote no. 045, 28 Nov 2026');
      expect(card.items.keys, [DamageType.crack], reason: 'rows without a price are not priced');
      expect(card.items[DamageType.crack], (label: 'Crack injection or sealing', unit: 'm', unitRate: 1250.5));
      expect(card.severityFactor[Severity.severe], 1.5);
      expect(card.severityFactor[Severity.minor], 1);
      expect(card.mobilization, 1000);
      expect(card.overheadPct, closeTo(.1, 1e-12));
      expect(card.taxPct, closeTo(.2, 1e-12));
      final column = s.rateOverrides.single;
      expect((column.currency, column.element, column.name, column.category), ('EUR', 'Column', RateOverride.any, DamageType.spalling));
      expect((column.unit, column.unitRate, column.label), ('m2', 900.0, 'Concrete patch repair'));
      expect(card.rateFor(DamageType.spalling, element: 'Column', name: 'Spalling', overrides: s.rateOverrides)!.unitRate, 900);
      expect(card.rateFor(DamageType.spalling, element: 'Beam', name: 'Spalling', overrides: s.rateOverrides), isNull);
    });

    testWidgets('editing starts from the current card and the element rates', (tester) async {
      tester.view.physicalSize = const Size(900, 3200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = services();
      await s.writeRateOverrides(
        upserts: const [
          RateOverride(id: '', currency: 'IDR', category: DamageType.crack, element: 'Beam', name: RateOverride.any, unit: 'm', unitRate: 600000, label: 'Seal', source: 'Quote'),
        ],
      );
      await tester.pumpWidget(host(s, const RateCardScreen(currency: 'IDR')));
      await tester.pumpAndSettle();
      expect(find.textContaining("Starting from the project's shared IDR card"), findsOneWidget);
      expect(find.text('Patch'), findsOneWidget);
      expect(find.text('Seal'), findsOneWidget);
      expect(tester.widget<TextField>(price('default-crack')).controller!.text, '450,000');
      expect(tester.widget<TextField>(price('default-spalling')).controller!.text, '1,850,000');
      expect(tester.widget<TextField>(field('Mobilization')).controller!.text, '2,500,000');
      expect(tester.widget<TextField>(field('Tax')).controller!.text, '11');
      expect(find.text('Beam · 1 own rate'), findsOneWidget);

      // Clearing an element rate removes it on save.
      await tester.enterText(field('Price source'), 'Contractor quote no. 046');
      await reveal(tester, find.text('Beam · 1 own rate'));
      await tester.tap(find.text('Beam · 1 own rate'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(price('Beam-crack')).controller!.text, '600,000');
      await tester.enterText(price('Beam-crack'), '');
      await reveal(tester, find.text('Save rate card'));
      await tester.tap(find.text('Save rate card'));
      await tester.pumpAndSettle();
      expect(s.rateOverrides, isEmpty);
      expect(s.rateCards['IDR']!.personal, isTrue);
    });

    testWidgets('fills the empty rows of an existing card with reference prices', (tester) async {
      tester.view.physicalSize = const Size(900, 3200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      String text(Finder f) => tester.widget<TextField>(f).controller!.text;
      await tester.pumpWidget(host(services(), const RateCardScreen(currency: 'IDR')));
      await tester.pumpAndSettle();
      final reference = referenceRates['IDR']!;
      expect(text(price('default-corrosion')), '');
      await tester.tap(find.text('Fill empty rows with ${reference.market} reference prices'));
      await tester.pump();
      expect(text(price('default-crack')), '450,000', reason: 'priced rows keep their price');
      expect(text(price('default-corrosion')), Fmt.num(reference.unitRates[DamageType.corrosion]!, digits: 0));
      expect(text(field('Price source')), reference.source);
      expect(find.textContaining('Fill empty rows'), findsNothing);
    });

    testWidgets('fits a phone screen with an element open', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = services();
      await s.addDamageName(element: 'Column', name: 'Spalled column head', category: DamageType.spalling);
      await tester.pumpWidget(host(s, const RateCardScreen(currency: 'IDR')));
      await tester.pumpAndSettle();
      await reveal(tester, find.text('Column'));
      await tester.tap(find.text('Column'));
      await tester.pumpAndSettle();
      // Damage common on columns comes first, named as in the damage catalog.
      expect(find.text('Spalled column head'), findsOneWidget);
      expect(price('Column-spalling'), findsOneWidget);
      expect(price('Column-decay'), findsNothing);
      await reveal(tester, find.text('Show all damage types'));
      await tester.tap(find.text('Show all damage types'));
      await tester.pumpAndSettle();
      for (final t in DamageType.values) {
        expect(price('Column-${t.wire}'), findsOneWidget, reason: t.label);
      }
      // Scrolling to the end lays out every row; an overflow would throw.
      await reveal(tester, find.text('Save rate card'));
      expect(tester.takeException(), isNull);
    });
  });

  group('Catalog', () {
    testWidgets('lists rate cards and the inspector\'s own rates, which can be removed', (tester) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = services();
      await s.saveRateOverride(
        const RateOverride(
          id: '',
          currency: 'IDR',
          category: DamageType.spalling,
          element: 'Column',
          name: 'Honeycombing',
          unit: 'm2',
          unitRate: 700000,
          label: 'Honeycomb repair',
          source: 'Quote C',
        ),
      );
      await tester.pumpWidget(host(s, const CatalogScreen()));
      await tester.pumpAndSettle();
      expect(find.text('IDR · Indonesian rupiah'), findsOneWidget);
      expect(find.text('Honeycombing on column'), findsOneWidget);
      await tester.tap(find.byTooltip('Remove rate'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(s.rateOverrides, isEmpty);
      expect(find.text('Honeycombing on column'), findsNothing);
    });

    testWidgets('damage names can be added for reuse', (tester) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = services();
      await tester.pumpWidget(host(s, const CatalogScreen(tab: CatalogTab.damage)));
      await tester.pumpAndSettle();
      expect(find.text('No project defaults are published yet.'), findsOneWidget);
      await tester.enterText(field('Name'), 'Honeycombing at column head');
      await tester.tap(find.text('Save name'));
      await tester.pumpAndSettle();
      expect(find.text('Honeycombing at column head  Wall · Other', findRichText: true), findsOneWidget);
      expect((await s.loadDamageNames()).single.custom, isTrue);
    });
  });

  testWidgets('approving in a currency without a rate card offers to create one', (tester) async {
    tester.view.physicalSize = const Size(900, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // The inspector has no IDR card (e.g. the shared one was withdrawn).
    final cards = testCards();
    final s = AppServices(
      backend: TestBackend(rateCards: cards, latency: Duration.zero),
      ai: TestAi(),
      guidance: TestGuidance(),
      rateCards: [for (final c in cards) if (c.currency != 'IDR') c],
    );
    late Inspection detected;
    final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==');
    await tester.runAsync(() async {
      final p = InspectionPipeline(s);
      final id = await p.beginAndUpload(requestId: 'idr', objectName: 'Wall', location: '', photos: [png], currency: 'IDR');
      await p.detect(id);
      detected = await s.backend.watchInspection(id).first;
    });
    await tester.pumpWidget(host(s, ApproveScreen(inspection: detected, photos: [png])));
    await tester.pumpAndSettle();
    expect(find.text('Create IDR rate card'), findsOneWidget);
    await tester.tap(find.text('Create IDR rate card'));
    await tester.pumpAndSettle();
    expect(find.text('IDR rate card'), findsOneWidget);
    expect(find.textContaining('No IDR rate card yet'), findsOneWidget);
  });
}
