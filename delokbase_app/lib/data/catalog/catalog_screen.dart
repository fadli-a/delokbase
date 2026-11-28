import 'package:material_ui/material_ui.dart';

import '../../app/services.dart';
import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../../domain/models.dart';

typedef _Rate = ({String label, String unit, double unitRate});

class CatalogScreen extends StatefulWidget {
  const CatalogScreen({super.key});

  @override
  State<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<CatalogScreen> {
  final _quote = GlobalKey<FormState>();
  final _reference = GlobalKey<FormState>();
  final _source = TextEditingController();
  final _title = TextEditingController();
  final _document = TextEditingController();
  final _passage = TextEditingController();
  final _rateLabel = TextEditingController();
  final _rateAmount = TextEditingController();
  final Map<DamageType, _Rate> _rates = {};
  String? _currency;
  String _unit = 'm2';
  DamageType? _rateType;
  DamageType? _referenceType;
  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    for (final field in [
      _source,
      _title,
      _document,
      _passage,
      _rateLabel,
      _rateAmount,
    ]) {
      field.dispose();
    }
    super.dispose();
  }

  void _addRate() {
    final type = _rateType;
    final amount = double.tryParse(_rateAmount.text.trim());
    if (type == null ||
        _rateLabel.text.trim().isEmpty ||
        amount == null ||
        !amount.isFinite ||
        amount < 0 ||
        amount > 1e12) {
      setState(
        () => _message =
            'Choose a damage type and enter a repair item and a valid rate.',
      );
      return;
    }
    setState(() {
      _rates[type] = (
        label: _rateLabel.text.trim(),
        unit: _unit,
        unitRate: amount,
      );
      _rateLabel.clear();
      _rateAmount.clear();
      _rateType = null;
      _message = null;
    });
  }

  Future<void> _save(
    Future<void> Function() action,
    String confirmation,
  ) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await action();
      if (mounted) setState(() => _message = confirmation);
    } catch (e) {
      debugPrint('Catalog save failed: ${e.runtimeType}');
      if (mounted)
        setState(
          () =>
              _message = 'Could not save. Check your connection and try again.',
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(
    String label,
    TextEditingController controller, {
    int max = 300,
    int lines = 1,
  }) => TextFormField(
    controller: controller,
    maxLength: max,
    maxLines: lines,
    decoration: InputDecoration(labelText: label, counterText: ''),
    validator: (value) =>
        value == null || value.trim().isEmpty ? 'Enter $label.' : null,
  );

  List<DropdownMenuItem<DamageType>> get _damageTypes => [
    for (final type in DamageType.values)
      DropdownMenuItem(value: type, child: Text(type.label)),
  ];

  @override
  Widget build(BuildContext context) {
    final services = ServicesScope.of(context);
    final catalog = services.catalog;
    return Scaffold(
      appBar: AppBar(title: const Text('Inspection catalog')),
      body: catalog == null
          ? const SizedBox.shrink()
          : ListView(
              padding: const EdgeInsets.all(DsSpace.s5),
              children: [
                Align(
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    width: 680,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_message != null) ...[
                          Semantics(
                            liveRegion: true,
                            child: Text(_message!, style: DsText.bodyStrong),
                          ),
                          const SizedBox(height: DsSpace.s4),
                        ],
                        DsPanel(
                          child: Form(
                            key: _quote,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text('Repair quote', style: DsText.bodyStrong),
                                const Text(
                                  'Enter unit prices from a quote you have. Saving makes this the current quote for its currency.',
                                ),
                                DropdownButtonFormField<String>(
                                  initialValue: _currency,
                                  decoration: const InputDecoration(
                                    labelText: 'Currency',
                                  ),
                                  items: [
                                    for (final code in Fmt.currencies.keys)
                                      DropdownMenuItem(
                                        value: code,
                                        child: Text(
                                          '$code · ${Fmt.currencies[code]!.$3}',
                                        ),
                                      ),
                                  ],
                                  onChanged: _busy
                                      ? null
                                      : (value) =>
                                            setState(() => _currency = value),
                                  validator: (value) => value == null
                                      ? 'Choose a currency.'
                                      : null,
                                ),
                                _field('Quote source', _source, max: 500),
                                DropdownButtonFormField<DamageType>(
                                  key: ValueKey(_rateType),
                                  initialValue: _rateType,
                                  decoration: const InputDecoration(
                                    labelText: 'Damage type',
                                  ),
                                  items: _damageTypes,
                                  onChanged: _busy
                                      ? null
                                      : (value) =>
                                            setState(() => _rateType = value),
                                ),
                                TextField(
                                  controller: _rateLabel,
                                  maxLength: 300,
                                  decoration: const InputDecoration(
                                    labelText: 'Repair item',
                                    counterText: '',
                                  ),
                                ),
                                DropdownButtonFormField<String>(
                                  initialValue: _unit,
                                  decoration: const InputDecoration(
                                    labelText: 'Unit',
                                  ),
                                  items: const [
                                    DropdownMenuItem(
                                      value: 'm2',
                                      child: Text('Square metre'),
                                    ),
                                    DropdownMenuItem(
                                      value: 'm',
                                      child: Text('Metre'),
                                    ),
                                    DropdownMenuItem(
                                      value: 'unit',
                                      child: Text('Piece'),
                                    ),
                                  ],
                                  onChanged: _busy
                                      ? null
                                      : (value) =>
                                            setState(() => _unit = value!),
                                ),
                                TextField(
                                  controller: _rateAmount,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                  decoration: const InputDecoration(
                                    labelText: 'Price per unit',
                                  ),
                                ),
                                const SizedBox(height: DsSpace.s4),
                                DsButton(
                                  label: 'Add repair item',
                                  variant: DsButtonVariant.secondary,
                                  onPressed: _busy ? null : _addRate,
                                ),
                                for (final item in _rates.entries)
                                  ListTile(
                                    title: Text(
                                      '${item.key.label} · ${item.value.label}',
                                    ),
                                    subtitle: Text(
                                      '${item.value.unitRate} / ${Fmt.unit(item.value.unit)}',
                                    ),
                                    trailing: TextButton(
                                      onPressed: _busy
                                          ? null
                                          : () => setState(
                                              () => _rates.remove(item.key),
                                            ),
                                      child: const Text('Remove'),
                                    ),
                                  ),
                                const SizedBox(height: DsSpace.s4),
                                DsButton(
                                  label: 'Save quote',
                                  onPressed: _busy || _rates.isEmpty
                                      ? null
                                      : () {
                                          if (!_quote.currentState!.validate())
                                            return;
                                          final currency = _currency!;
                                          final rates =
                                              Map<DamageType, _Rate>.of(_rates);
                                          final source = _source.text.trim();
                                          _save(() async {
                                            await catalog.saveRate(
                                              currency: currency,
                                              minorUnits:
                                                  Fmt.currencies[currency]!.$2,
                                              rates: rates,
                                              source: source,
                                            );
                                            if (mounted)
                                              setState(() => _rates.clear());
                                            await services.refreshRateCards();
                                          }, 'Saved quote for $currency.');
                                        },
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: DsSpace.s5),
                        DsPanel(
                          child: Form(
                            key: _reference,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  'Repair reference',
                                  style: DsText.bodyStrong,
                                ),
                                const Text(
                                  'Add a passage from a manual or specification you use for inspections.',
                                ),
                                _field('Title', _title, max: 500),
                                _field(
                                  'Document and page or URL',
                                  _document,
                                  max: 2048,
                                ),
                                DropdownButtonFormField<DamageType>(
                                  initialValue: _referenceType,
                                  decoration: const InputDecoration(
                                    labelText: 'Damage type',
                                  ),
                                  items: _damageTypes,
                                  onChanged: _busy
                                      ? null
                                      : (value) => setState(
                                          () => _referenceType = value,
                                        ),
                                  validator: (value) => value == null
                                      ? 'Choose a damage type.'
                                      : null,
                                ),
                                _field(
                                  'Reference passage',
                                  _passage,
                                  max: 8000,
                                  lines: 5,
                                ),
                                const SizedBox(height: DsSpace.s4),
                                DsButton(
                                  label: 'Save reference',
                                  onPressed: _busy
                                      ? null
                                      : () {
                                          if (!_reference.currentState!
                                              .validate())
                                            return;
                                          _save(() async {
                                            await catalog.addGuidance(
                                              type: _referenceType!,
                                              title: _title.text.trim(),
                                              source: _document.text.trim(),
                                              text: _passage.text.trim(),
                                            );
                                            if (mounted) _passage.clear();
                                          }, 'Saved reference.');
                                        },
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
