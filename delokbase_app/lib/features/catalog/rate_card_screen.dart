import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/services.dart';
import '../../core/design/design.dart';
import '../../core/util/amount_input.dart';
import '../../core/util/format.dart';
import '../../domain/cost_calculator.dart';
import '../../domain/models.dart';
import '../../domain/reference_rates.dart';
import '../inspection/status_ui.dart';

/// One default rate: the repair work, its unit, and the price typed in.
class _DefaultRow {
  _DefaultRow({required this.label, required this.unit, String price = ''}) : price = TextEditingController(text: price);
  String label;
  String unit;
  final TextEditingController price;
}

/// Creates or edits the inspector's rate card for one currency.
///
/// Every damage type is listed with common repair work and a unit; the
/// inspector types the prices in. Below, each element can have its own
/// price per damage type; left empty, it uses the default. Factors per
/// severity and the fees added once per estimate (mobilization, overhead,
/// tax) complete the card, with the source of the prices.
///
/// Saving makes a new version of the card (inspections priced earlier keep
/// theirs) and stores the element prices as the inspector's own rates.
/// Pops `true` when saved.
class RateCardScreen extends StatefulWidget {
  const RateCardScreen({super.key, this.currency});

  /// The currency to edit; null lets the inspector choose.
  final String? currency;

  @override
  State<RateCardScreen> createState() => _RateCardScreenState();
}

class _RateCardScreenState extends State<RateCardScreen> {
  String? _currency;
  RateCard? _base;

  /// Reference prices a new card was prefilled with, or null.
  ReferenceRates? _prefilled;
  final Map<DamageType, _DefaultRow> _rows = {};

  /// Element prices being edited, created when first shown.
  final Map<(String, DamageType), TextEditingController> _elementPrices = {};

  /// The inspector's element rates saved earlier for this currency.
  Map<(String, DamageType), RateOverride> _savedElementRates = {};

  /// Damage names per element and type, from the damage catalog.
  Map<(String, DamageType), List<String>> _catalog = {};
  final Set<String> _showAllTypes = {};

  final _source = TextEditingController();
  final _factors = {for (final s in Severity.values) s: TextEditingController()};
  final _mobilization = TextEditingController();
  final _overhead = TextEditingController();
  final _tax = TextEditingController();
  final _taxLabel = TextEditingController();
  bool _started = false;
  bool _saving = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (widget.currency != null) _load(widget.currency!);
    ServicesScope.of(context).loadDamageNames().then((names) {
      if (!mounted) return;
      final byKey = <(String, DamageType), List<String>>{};
      for (final d in names) {
        (byKey[(d.element, d.category)] ??= []).add(d.name);
      }
      setState(() => _catalog = byKey);
    }, onError: (_) {});
  }

  @override
  void dispose() {
    for (final c in [_source, _mobilization, _overhead, _tax, _taxLabel, ..._factors.values]) {
      c.dispose();
    }
    for (final r in _rows.values) {
      r.price.dispose();
    }
    for (final c in _elementPrices.values) {
      c.dispose();
    }
    super.dispose();
  }

  int get _decimals => Fmt.currencies[_currency]?.$2 ?? 2;

  String _amount(double v) => Fmt.num(v, digits: _decimals);

  /// Fills the form from the current card and element rates for [currency].
  void _load(String currency) {
    final s = ServicesScope.of(context);
    final card = s.rateCards[currency];
    final reference = card == null ? referenceRates[currency] : null;
    _currency = currency;
    _base = card;
    _prefilled = reference;
    final decimals = Fmt.currencies[currency]?.$2 ?? 2;
    for (final r in _rows.values) {
      r.price.dispose();
    }
    _rows
      ..clear()
      ..addAll({
        for (final t in DamageType.values)
          t: switch (card?.items[t]) {
            final item? => _DefaultRow(label: item.label, unit: item.unit, price: Fmt.num(item.unitRate, digits: decimals)),
            null => _DefaultRow(
              label: suggestedRepair[t]!.$1,
              unit: suggestedRepair[t]!.$2,
              price: switch (reference?.unitRates[t]) {
                final v? => Fmt.num(v, digits: decimals),
                null => '',
              },
            ),
          },
      });
    for (final c in _elementPrices.values) {
      c.dispose();
    }
    _elementPrices.clear();
    _savedElementRates = {
      for (final o in s.rateOverrides)
        if (o.currency == currency && o.name == RateOverride.any && o.element != RateOverride.any) (o.element, o.category): o,
    };
    _source.text = card?.source ?? reference?.source ?? '';
    for (final sv in Severity.values) {
      _factors[sv]!.text = Fmt.num(card?.severityFactor[sv] ?? 1);
    }
    _mobilization.text = Fmt.num(card?.mobilization ?? reference?.mobilization ?? 0, digits: decimals);
    _overhead.text = Fmt.num((card?.overheadPct ?? 0) * 100);
    _tax.text = Fmt.num((card?.taxPct ?? reference?.taxPct ?? 0) * 100);
    _taxLabel.text = card?.taxLabel ?? reference?.taxLabel ?? 'VAT';
    _error = null;
  }

  TextEditingController _elementPrice(String element, DamageType type) => _elementPrices.putIfAbsent(
    (element, type),
    () => TextEditingController(
      text: switch (_savedElementRates[(element, type)]) {
        final o? => _amount(o.unitRate),
        null => '',
      },
    ),
  );

  double? _price(TextEditingController c) => Fmt.parseAmount(c.text, decimals: _decimals);

  /// Element rates typed in or saved earlier, for the element's badge.
  int _elementCount(String element) => [
    for (final t in DamageType.values)
      if (_elementPrices[(element, t)] case final c?)
        c.text.trim().isNotEmpty
      else
        _savedElementRates.containsKey((element, t)),
  ].where((x) => x).length;

  Future<void> _editWork(DamageType type) async {
    final row = _rows[type]!;
    final result = await showModalBottomSheet<(String, String)>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _WorkSheet(type: type, label: row.label, unit: row.unit),
    );
    if (result == null || !mounted) return;
    setState(() {
      row.label = result.$1;
      row.unit = result.$2;
    });
  }

  /// Rows of an existing card that reference prices could fill.
  List<DamageType> _fillable(ReferenceRates reference) => [
    for (final MapEntry(key: t, value: r) in _rows.entries)
      if (r.price.text.trim().isEmpty && r.unit == suggestedRepair[t]!.$2 && reference.unitRates.containsKey(t)) t,
  ];

  void _fillEmptyRows(ReferenceRates reference) => setState(() {
    for (final t in _fillable(reference)) {
      _rows[t]!.price.text = Fmt.num(reference.unitRates[t]!, digits: _decimals);
    }
    final source = _source.text.trim();
    if (source.isEmpty) {
      _source.text = reference.source;
    } else if (!source.contains(reference.source)) {
      _source.text = '$source; other rows: ${reference.source}';
    }
  });

  /// Why the card cannot be saved yet, or null.
  String? _problem() {
    if (_currency == null) return 'Choose a currency.';
    final source = _source.text.trim();
    if (source.isEmpty) return 'Say where these prices come from: a quote, a contract or a published price list.';
    if (source.length > 500) return 'Keep the price source under 500 characters.';
    var priced = 0;
    for (final MapEntry(key: t, value: r) in _rows.entries) {
      if (r.price.text.trim().isEmpty) continue;
      final v = _price(r.price);
      if (v == null || v > 1e12) return 'The ${t.label.toLowerCase()} rate is not a valid amount.';
      priced++;
    }
    for (final MapEntry(key: (element, t), value: c) in _elementPrices.entries) {
      if (c.text.trim().isEmpty) continue;
      final v = _price(c);
      if (v == null || v > 1e12) return 'The ${t.label.toLowerCase()} rate on ${element.toLowerCase()} is not a valid amount.';
      priced++;
    }
    priced += _savedElementRates.keys.where((k) => !_elementPrices.containsKey(k)).length;
    if (priced == 0) return 'Enter at least one rate.';
    for (final s in Severity.values) {
      final f = Fmt.parseAmount(_factors[s]!.text, decimals: 4);
      if (f == null || f < .1 || f > 10) return 'Each severity factor must be between 0.1 and 10.';
    }
    final mobilization = Fmt.parseAmount(_mobilization.text, decimals: _decimals);
    if (mobilization == null || mobilization > 1e12) return 'Enter the mobilization cost (0 when there is none).';
    for (final (label, c) in [('Overhead', _overhead), ('Tax', _tax)]) {
      final v = Fmt.parseAmount(c.text, decimals: 4);
      if (v == null || v > 100) return '$label must be a percentage from 0 to 100.';
    }
    final taxLabel = _taxLabel.text.trim();
    if (taxLabel.isEmpty || taxLabel.length > 100) return 'Name the tax, for example VAT, GST or sales tax.';
    return null;
  }

  Future<void> _save() async {
    final problem = _problem();
    if (problem != null) return setState(() => _error = problem);
    final currency = _currency!;
    final source = _source.text.trim();
    final draft = RateCard(
      version: 'draft',
      currency: currency,
      minorUnits: _decimals,
      items: {
        for (final MapEntry(key: t, value: r) in _rows.entries)
          if (r.price.text.trim().isNotEmpty) t: (label: r.label, unit: r.unit, unitRate: _price(r.price)!),
      },
      severityFactor: {for (final s in Severity.values) s: Fmt.parseAmount(_factors[s]!.text, decimals: 4)!},
      mobilization: Fmt.parseAmount(_mobilization.text, decimals: _decimals)!,
      overheadPct: Fmt.parseAmount(_overhead.text, decimals: 4)! / 100,
      taxPct: Fmt.parseAmount(_tax.text, decimals: 4)! / 100,
      taxLabel: _taxLabel.text.trim(),
      source: source,
    );
    final upserts = <RateOverride>[];
    final removals = <RateOverride>[];
    for (final MapEntry(key: (element, t), value: c) in _elementPrices.entries) {
      final row = _rows[t]!;
      if (c.text.trim().isEmpty) {
        if (_savedElementRates[(element, t)] case final saved?) removals.add(saved);
        continue;
      }
      upserts.add(
        RateOverride(
          id: '',
          currency: currency,
          category: t,
          element: element,
          name: RateOverride.any,
          unit: row.unit,
          unitRate: _price(c)!,
          label: row.label,
          source: source,
        ),
      );
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final s = ServicesScope.of(context);
      await s.saveRateCard(draft);
      if (upserts.isNotEmpty || removals.isNotEmpty) await s.writeRateOverrides(upserts: upserts, removals: removals);
      if (!mounted) return;
      DsToast.show(context, 'Saved the $currency rate card');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not save the rate card. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    final currency = _currency;
    final base = _base;
    return Scaffold(
      appBar: AppBar(title: Text(currency == null ? 'New rate card' : '$currency rate card')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.all(DsSpace.s4),
              children: [
                Text(
                  'Rate cards price the damages you approve: quantity × unit rate × severity factor, '
                  'then mobilization, overhead and tax once per estimate.',
                  style: DsText.body.copyWith(color: c.textSubtle),
                ),
                const SizedBox(height: DsSpace.s4),
                if (widget.currency == null) ...[
                  DsSelect<String?>(
                    label: 'Currency',
                    value: currency,
                    hint: 'One rate card per currency.',
                    options: [
                      for (final code in Fmt.currencies.keys)
                        DsOption<String?>(
                          code,
                          Fmt.currencies[code]!.$3,
                          leading: code,
                          flag: Fmt.flags[code],
                          caption: ServicesScope.of(context).rateCards.containsKey(code) ? 'has a card' : null,
                        ),
                    ],
                    onChanged: (v) => setState(() {
                      if (v != null) _load(v);
                    }),
                  ),
                  const SizedBox(height: DsSpace.s4),
                ],
                if (currency != null) ...[
                  DsPanel(
                    padding: const EdgeInsets.all(DsSpace.s4),
                    child: Row(
                      children: [
                        DsIcon(base == null ? DsIcons.plus : DsIcons.coins, color: c.textStrong),
                        const SizedBox(width: DsSpace.s3),
                        Expanded(
                          child: Text(
                            base == null
                                ? switch (_prefilled) {
                                    final r? =>
                                      'No $currency rate card yet. The prices are prefilled with typical market prices '
                                          'in ${r.market} from public cost guides ($referenceRatesDate), before tax. '
                                          'Check them, or replace them with your own quote.',
                                    null => 'No $currency rate card yet. Type your prices in; rows left empty are not priced.',
                                  }
                                : base.personal
                                ? 'Editing your current $currency card. Saving makes a new version; '
                                      'inspections priced earlier keep the one they used.'
                                : 'Starting from the project\'s shared $currency card. Saving makes your own copy; '
                                      'the shared card stays as it is.',
                            style: DsText.small.copyWith(color: c.textStrong, fontWeight: FontWeight.w400),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: DsSpace.s5),
                  DsTextField(
                    label: 'Price source',
                    controller: _source,
                    icon: DsIcons.file,
                    placeholder: 'e.g. Contractor quote no. 045, 28 Nov 2026',
                    hint: 'Where these prices come from, so every estimate can be traced back to them.',
                  ),
                  const _Heading(
                    'Default rates',
                    'Per damage type, for every element. Edit the repair work or unit with the pencil.',
                  ),
                  if (base != null)
                    if (referenceRates[currency] case final reference? when _fillable(reference).isNotEmpty)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: DsSpace.s2),
                          child: TextButton(
                            onPressed: () => _fillEmptyRows(reference),
                            child: Text('Fill empty rows with ${reference.market} reference prices'),
                          ),
                        ),
                      ),
                  for (final t in DamageType.values)
                    _DefaultRateRow(
                      type: t,
                      row: _rows[t]!,
                      currency: currency,
                      onEditWork: () => _editWork(t),
                      onChanged: () => setState(() {}),
                    ),
                  const _Heading(
                    'Rates per element',
                    'Optional. A price here replaces the default for that damage on that element.',
                  ),
                  for (final element in objectElements) _elementSection(c, element),
                  const _Heading('Severity factors', 'Multiply the unit rate by severity. 1 keeps the rate as it is.'),
                  Wrap(
                    spacing: DsSpace.s3,
                    runSpacing: DsSpace.s3,
                    children: [
                      for (final s in Severity.values)
                        SizedBox(
                          width: 150,
                          child: DsTextField(
                            label: s.label,
                            controller: _factors[s],
                            suffix: '×',
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                    ],
                  ),
                  const _Heading('Fees', 'Added once per estimate, after the repair items.'),
                  DsTextField(
                    label: 'Mobilization',
                    controller: _mobilization,
                    suffix: currency,
                    hint: 'Site setup, transport and access. 0 when there is none.',
                    keyboardType: AmountInputFormatter.keyboard(_decimals),
                    inputFormatters: [AmountInputFormatter(decimals: _decimals)],
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: DsSpace.s3),
                  Wrap(
                    spacing: DsSpace.s3,
                    runSpacing: DsSpace.s3,
                    children: [
                      SizedBox(
                        width: 200,
                        child: DsTextField(
                          label: 'Overhead',
                          controller: _overhead,
                          suffix: '%',
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      SizedBox(
                        width: 200,
                        child: DsTextField(
                          label: 'Tax',
                          controller: _tax,
                          suffix: '%',
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      SizedBox(
                        width: 200,
                        child: DsTextField(label: 'Tax name', controller: _taxLabel, placeholder: 'VAT, GST, sales tax'),
                      ),
                    ],
                  ),
                  if (_example() case final example?) ...[
                    const SizedBox(height: DsSpace.s5),
                    DsPanel(
                      padding: const EdgeInsets.all(DsSpace.s4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Example', style: DsText.bodyStrong.copyWith(color: c.textStrong)),
                          const SizedBox(height: DsSpace.s1),
                          Text(example, style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400)),
                        ],
                      ),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: DsSpace.s4),
                    Text(_error!, style: DsText.small.copyWith(color: c.danger)),
                  ],
                  const SizedBox(height: DsSpace.s5),
                  DsButton(
                    label: 'Save rate card',
                    icon: DsIcons.check,
                    size: DsButtonSize.lg,
                    block: true,
                    loading: _saving,
                    onPressed: _saving ? null : _save,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _elementSection(DsColors c, String element) {
    final count = _elementCount(element);
    final common = {for (final t in DamageType.values) if (_catalog.containsKey((element, t))) t};
    final all = _showAllTypes.contains(element) || common.isEmpty;
    final types = [
      for (final t in DamageType.values)
        if (all ||
            common.contains(t) ||
            _savedElementRates.containsKey((element, t)) ||
            (_elementPrices[(element, t)]?.text.trim().isNotEmpty ?? false))
          t,
    ];
    return DsAccordionItem(
      key: ValueKey('element-$element'),
      title: count == 0 ? element : '$element · $count own rate${count == 1 ? '' : 's'}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final t in types)
            _ElementRateRow(
              type: t,
              examples: _catalog[(element, t)] ?? const [],
              unit: _rows[t]!.unit,
              decimals: _decimals,
              price: _elementPrice(element, t),
              fieldKey: ValueKey('price-$element-${t.wire}'),
              placeholder: switch (_price(_rows[t]!.price)) {
                final v? => 'Default ${_amount(v)}',
                null => 'No default',
              },
              onChanged: () => setState(() {}),
            ),
          if (common.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() {
                  if (!_showAllTypes.remove(element)) _showAllTypes.add(element);
                }),
                child: Text(_showAllTypes.contains(element) ? 'Show common damage only' : 'Show all damage types'),
              ),
            ),
        ],
      ),
    );
  }

  /// One worked line, so the inspector sees what the numbers do.
  String? _example() {
    final currency = _currency;
    if (currency == null) return null;
    final first = _rows.entries.where((e) => _price(e.value.price) != null).firstOrNull;
    if (first == null) return null;
    final rate = _price(first.value.price)!;
    final severe = Fmt.parseAmount(_factors[Severity.severe]!.text, decimals: 4);
    final mob = Fmt.parseAmount(_mobilization.text, decimals: _decimals);
    final oh = Fmt.parseAmount(_overhead.text, decimals: 4);
    final tax = Fmt.parseAmount(_tax.text, decimals: 4);
    if (severe == null || mob == null || oh == null || tax == null) return null;
    final line = rate * severe;
    final base = line + mob;
    final total = (base + base * oh / 100) * (1 + tax / 100);
    final taxName = _taxLabel.text.trim().isEmpty ? 'tax' : _taxLabel.text.trim();
    return '1 ${Fmt.unit(first.value.unit)} of ${first.value.label.toLowerCase()} at severe severity: '
        '${Fmt.money(line, currency)}. With mobilization ${Fmt.money(mob, currency)}, '
        'overhead ${Fmt.num(oh)}% and $taxName ${Fmt.num(tax)}%, the estimate would total ${Fmt.money(total, currency)}.';
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.title, this.subtitle);
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Padding(
      padding: const EdgeInsets.only(top: DsSpace.s6, bottom: DsSpace.s3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: DsText.bodyStrong.copyWith(color: c.textStrong)),
          Text(subtitle, style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400)),
        ],
      ),
    );
  }
}

/// A compact amount input for rows: right-aligned, with its unit.
class _PriceField extends StatelessWidget {
  const _PriceField({
    required this.controller,
    required this.suffix,
    required this.decimals,
    required this.onChanged,
    this.placeholder,
    this.fieldKey,
  });
  final TextEditingController controller;
  final int decimals;
  final String suffix;
  final String? placeholder;
  final VoidCallback onChanged;
  final Key? fieldKey;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Container(
      width: 168,
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: DsSpace.s3),
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(DsRadius.md)),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              key: fieldKey,
              controller: controller,
              onTapOutside: dsDismissKeyboard,
              textAlign: TextAlign.right,
              keyboardType: AmountInputFormatter.keyboard(decimals),
              inputFormatters: [AmountInputFormatter(decimals: decimals)],
              onChanged: (_) => onChanged(),
              style: DsText.body.copyWith(color: c.textStrong, fontFeatures: const [FontFeature.tabularFigures()]),
              cursorColor: c.textStrong,
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: placeholder,
                hintStyle: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text(suffix, style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _DefaultRateRow extends StatelessWidget {
  const _DefaultRateRow({required this.type, required this.row, required this.currency, required this.onEditWork, required this.onChanged});
  final DamageType type;
  final _DefaultRow row;
  final String currency;
  final VoidCallback onEditWork;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Padding(
      padding: const EdgeInsets.only(bottom: DsSpace.s2),
      child: Row(
        children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: type.color, shape: BoxShape.circle)),
          const SizedBox(width: DsSpace.s3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(type.label, style: DsText.bodyStrong.copyWith(color: c.textStrong)),
                Text(
                  row.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400),
                ),
              ],
            ),
          ),
          DsIconButton(
            icon: DsIcons.edit,
            tooltip: 'Edit ${type.label} work and unit',
            size: DsButtonSize.sm,
            variant: DsButtonVariant.ghost,
            onPressed: onEditWork,
          ),
          const SizedBox(width: DsSpace.s1),
          _PriceField(
            controller: row.price,
            decimals: Fmt.currencies[currency]?.$2 ?? 2,
            fieldKey: ValueKey('price-default-${type.wire}'),
            suffix: '/ ${Fmt.unit(row.unit)}',
            placeholder: 'Rate',
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _ElementRateRow extends StatelessWidget {
  const _ElementRateRow({
    required this.type,
    required this.examples,
    required this.unit,
    required this.price,
    required this.placeholder,
    required this.decimals,
    required this.onChanged,
    this.fieldKey,
  });
  final DamageType type;
  final int decimals;
  final List<String> examples;
  final String unit;
  final TextEditingController price;
  final String placeholder;
  final VoidCallback onChanged;
  final Key? fieldKey;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Padding(
      padding: const EdgeInsets.only(bottom: DsSpace.s2),
      child: Row(
        children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: type.color, shape: BoxShape.circle)),
          const SizedBox(width: DsSpace.s3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(type.label, style: DsText.body.copyWith(color: c.textStrong)),
                if (examples.isNotEmpty)
                  Text(
                    examples.join(', '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400),
                  ),
              ],
            ),
          ),
          const SizedBox(width: DsSpace.s2),
          _PriceField(
            controller: price,
            decimals: decimals,
            fieldKey: fieldKey,
            suffix: '/ ${Fmt.unit(unit)}',
            placeholder: placeholder,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

/// Edits the repair work and unit of one default rate. Pops (work, unit).
class _WorkSheet extends StatefulWidget {
  const _WorkSheet({required this.type, required this.label, required this.unit});
  final DamageType type;
  final String label;
  final String unit;

  @override
  State<_WorkSheet> createState() => _WorkSheetState();
}

class _WorkSheetState extends State<_WorkSheet> {
  late final _label = TextEditingController(text: widget.label);
  late String _unit = widget.unit;
  String? _error;

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }

  void _done() {
    final label = _label.text.trim();
    if (label.isEmpty || label.length > 300) return setState(() => _error = 'Name the repair work, e.g. "Epoxy injection".');
    Navigator.of(context).pop((label, _unit));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.all(DsSpace.s6),
        children: [
          Text(widget.type.label, style: DsText.h3.copyWith(color: c.textStrong)),
          const SizedBox(height: DsSpace.s4),
          DsTextField(
            label: 'Repair work',
            controller: _label,
            placeholder: 'e.g. Patch repair with polymer mortar',
            error: _error,
          ),
          const SizedBox(height: DsSpace.s3),
          DsSelect<String>(
            label: 'Measured in',
            value: _unit,
            options: const [
              DsOption('m2', 'Square metres (area)'),
              DsOption('m', 'Metres (length, e.g. cracks)'),
              DsOption('unit', 'Units (count)'),
            ],
            onChanged: (v) => setState(() => _unit = v),
          ),
          const SizedBox(height: DsSpace.s5),
          DsButton(label: 'Done', icon: DsIcons.check, block: true, onPressed: _done),
        ],
      ),
    );
  }
}
