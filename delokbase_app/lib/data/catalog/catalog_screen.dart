import 'package:material_ui/material_ui.dart';

import '../../app/services.dart';
import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../../domain/cost_calculator.dart';
import '../../domain/models.dart';
import '../../features/catalog/rate_card_screen.dart';
import '../../features/inspection/status_ui.dart';

enum CatalogTab { rates, damage, references }

/// The inspector's catalog: rate cards per currency and their own unit
/// rates, the damage names they reuse, and repair references for the AI
/// plan. Everything is stored in Firestore and reused across inspections.
class CatalogScreen extends StatefulWidget {
  const CatalogScreen({super.key, this.tab = CatalogTab.rates});
  final CatalogTab tab;

  @override
  State<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<CatalogScreen> {
  late CatalogTab _tab = widget.tab;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Inspection catalog')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.all(DsSpace.s4),
              children: [
                DsSegmented<CatalogTab>(
                  options: const {
                    CatalogTab.rates: 'Rates',
                    CatalogTab.damage: 'Damage names',
                    CatalogTab.references: 'References',
                  },
                  value: _tab,
                  onChanged: (t) => setState(() => _tab = t),
                ),
                const SizedBox(height: DsSpace.s5),
                switch (_tab) {
                  CatalogTab.rates => const _RatesTab(),
                  CatalogTab.damage => const _DamageTab(),
                  CatalogTab.references => const _ReferencesTab(),
                },
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.title, this.subtitle, {this.trailing});
  final String title;
  final String subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Padding(
      padding: const EdgeInsets.only(bottom: DsSpace.s3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: DsText.bodyStrong.copyWith(color: c.textStrong)),
                Text(subtitle, style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400)),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

Future<bool> _confirm(BuildContext context, String title, String body) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Remove')),
        ],
      ),
    ) ??
    false;

// --- rates --------------------------------------------------------------------

class _RatesTab extends StatelessWidget {
  const _RatesTab();

  static String scope(RateOverride o) {
    final type = o.category.label.toLowerCase();
    final element = o.element.toLowerCase();
    if (o.name != RateOverride.any && o.element != RateOverride.any) return '${o.name} on $element';
    if (o.name != RateOverride.any) return '${o.name}, any element';
    if (o.element != RateOverride.any) return 'All $type on $element';
    return 'All $type';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    final s = ServicesScope.of(context);
    final overrides = [...s.rateOverrides]
      ..sort((a, b) {
        final cur = a.currency.compareTo(b.currency);
        if (cur != 0) return cur;
        final t = a.category.index.compareTo(b.category.index);
        return t != 0 ? t : b.specificity.compareTo(a.specificity);
      });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Heading(
          'Rate cards',
          'One per currency. They price approved damages: unit rate × severity factor, then fees.',
          trailing: DsButton(
            label: 'Add',
            icon: DsIcons.plus,
            size: DsButtonSize.sm,
            variant: DsButtonVariant.secondary,
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<bool>(builder: (_) => const RateCardScreen())),
          ),
        ),
        if (s.currencies.isEmpty)
          Text(
            'No rate cards yet. Add one with prices from a quote or a published price list.',
            style: DsText.body.copyWith(color: c.textSubtle),
          )
        else
          for (final code in s.currencies)
            _CardRow(
              card: s.rateCards[code]!,
              onTap: () => Navigator.of(context).push(MaterialPageRoute<bool>(builder: (_) => RateCardScreen(currency: code))),
            ),
        const SizedBox(height: DsSpace.s6),
        const _Heading(
          'Your rates',
          'Set while approving damages. The most specific one wins over the rate card: a damage name on an element, '
              'then an element, then the damage type.',
        ),
        if (overrides.isEmpty)
          Text('None yet.', style: DsText.body.copyWith(color: c.textSubtle))
        else
          for (final o in overrides)
            Padding(
              padding: const EdgeInsets.only(bottom: DsSpace.s2),
              child: Container(
                padding: const EdgeInsets.all(DsSpace.s3),
                decoration: BoxDecoration(border: Border.all(color: c.line), borderRadius: BorderRadius.circular(DsRadius.md)),
                child: Row(
                  children: [
                    Container(width: 12, height: 12, decoration: BoxDecoration(color: o.category.color, shape: BoxShape.circle)),
                    const SizedBox(width: DsSpace.s3),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(scope(o), style: DsText.bodyStrong.copyWith(color: c.textStrong)),
                          Text(
                            '${o.label} · ${Fmt.money(o.unitRate, o.currency)} / ${Fmt.unit(o.unit)} · ${o.source}',
                            style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400),
                          ),
                        ],
                      ),
                    ),
                    DsBadge(o.currency),
                    const SizedBox(width: DsSpace.s2),
                    DsIconButton(
                      icon: DsIcons.trash,
                      tooltip: 'Remove rate',
                      size: DsButtonSize.sm,
                      variant: DsButtonVariant.danger,
                      onPressed: () async {
                        if (!await _confirm(context, 'Remove this rate?', 'Estimates already approved keep their prices.')) return;
                        try {
                          await s.removeRateOverride(o);
                        } catch (e) {
                          if (context.mounted) DsToast.show(context, 'Could not remove it: $e', error: true);
                        }
                      },
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}

class _CardRow extends StatelessWidget {
  const _CardRow({required this.card, required this.onTap});
  final RateCard card;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    final (_, _, name) = Fmt.currencies[card.currency] ?? ('', 2, card.currency);
    return Padding(
      padding: const EdgeInsets.only(bottom: DsSpace.s2),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(DsRadius.md),
          child: Container(
            padding: const EdgeInsets.all(DsSpace.s3),
            decoration: BoxDecoration(border: Border.all(color: c.line), borderRadius: BorderRadius.circular(DsRadius.md)),
            child: Row(
              children: [
                Text(Fmt.flags[card.currency] ?? '', style: const TextStyle(fontSize: 22)),
                const SizedBox(width: DsSpace.s3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${card.currency} · $name', style: DsText.bodyStrong.copyWith(color: c.textStrong)),
                      Text(
                        [
                          card.personal ? 'Your card' : 'Shared card',
                          '${card.items.length} repair item${card.items.length == 1 ? '' : 's'}',
                          if (card.source.isNotEmpty) card.source,
                        ].join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400),
                      ),
                    ],
                  ),
                ),
                DsIcon(DsIcons.chevronRight, color: c.textSubtle),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// --- damage names ---------------------------------------------------------

class _DamageTab extends StatefulWidget {
  const _DamageTab();

  @override
  State<_DamageTab> createState() => _DamageTabState();
}

class _DamageTabState extends State<_DamageTab> {
  Future<List<DamageName>>? _names;
  String _element = objectElements.first;
  DamageType _category = DamageType.other;
  final _name = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _names ??= ServicesScope.of(context).loadDamageNames();
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _reload() => setState(() => _names = ServicesScope.of(context).loadDamageNames());

  Future<void> _add() async {
    final name = _name.text.trim();
    if (name.isEmpty || name.length > 120) return setState(() => _error = 'Enter a name of up to 120 characters.');
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ServicesScope.of(context).addDamageName(element: _element, name: name, category: _category);
      _name.clear();
      if (mounted) _reload();
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not save it: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return FutureBuilder<List<DamageName>>(
      future: _names,
      builder: (context, snap) {
        final all = snap.data ?? const <DamageName>[];
        final defaults = all.where((d) => !d.custom).toList();
        final own = all.where((d) => d.custom).toList();
        final perElement = <String, int>{};
        for (final d in defaults) {
          perElement[d.element] = (perElement[d.element] ?? 0) + 1;
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _Heading(
              'Damage names',
              'Offered when you add or rename a damage area. Each has a basic type, which sets its colour, '
                  'pixel refinement and default rate.',
            ),
            if (snap.connectionState == ConnectionState.waiting)
              const Center(child: DsSpinner())
            else ...[
              Text(
                defaults.isEmpty
                    ? 'No project defaults are published yet.'
                    : 'Project defaults: ${defaults.length} names for ${perElement.length} elements.',
                style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400),
              ),
              if (perElement.isNotEmpty) ...[
                const SizedBox(height: DsSpace.s2),
                Wrap(
                  spacing: DsSpace.s2,
                  runSpacing: DsSpace.s2,
                  children: [for (final e in perElement.entries) DsBadge('${e.key} ${e.value}')],
                ),
              ],
              const SizedBox(height: DsSpace.s5),
              Text('Yours', style: DsText.bodyStrong.copyWith(color: c.textStrong)),
              const SizedBox(height: DsSpace.s2),
              if (own.isEmpty)
                Text('None yet.', style: DsText.body.copyWith(color: c.textSubtle))
              else
                for (final d in own)
                  Padding(
                    padding: const EdgeInsets.only(bottom: DsSpace.s2),
                    child: Row(
                      children: [
                        Container(width: 10, height: 10, decoration: BoxDecoration(color: d.category.color, shape: BoxShape.circle)),
                        const SizedBox(width: DsSpace.s3),
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              text: d.name,
                              style: DsText.body.copyWith(color: c.textStrong),
                              children: [
                                TextSpan(
                                  text: '  ${d.element} · ${d.category.label}',
                                  style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400),
                                ),
                              ],
                            ),
                          ),
                        ),
                        DsIconButton(
                          icon: DsIcons.trash,
                          tooltip: 'Remove ${d.name}',
                          size: DsButtonSize.sm,
                          variant: DsButtonVariant.danger,
                          onPressed: () async {
                            if (!await _confirm(context, 'Remove "${d.name}"?', 'Damages already named this keep the name.')) return;
                            if (!context.mounted) return;
                            await ServicesScope.of(context).removeDamageName(d);
                            if (mounted) _reload();
                          },
                        ),
                      ],
                    ),
                  ),
            ],
            const SizedBox(height: DsSpace.s5),
            DsPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Add a damage name', style: DsText.bodyStrong.copyWith(color: c.textStrong)),
                  const SizedBox(height: DsSpace.s3),
                  DsSelect<String>(
                    label: 'Element',
                    value: _element,
                    options: [for (final e in objectElements) DsOption(e, e)],
                    onChanged: (v) => setState(() => _element = v),
                  ),
                  const SizedBox(height: DsSpace.s3),
                  DsTextField(label: 'Name', controller: _name, placeholder: 'e.g. Honeycombing at column head', error: _error),
                  const SizedBox(height: DsSpace.s3),
                  DsSelect<DamageType>(
                    label: 'Basic type',
                    value: _category,
                    options: [for (final t in DamageType.values) DsOption(t, t.label)],
                    onChanged: (v) => setState(() => _category = v),
                  ),
                  const SizedBox(height: DsSpace.s4),
                  DsButton(label: 'Save name', icon: DsIcons.tag, block: true, loading: _saving, onPressed: _saving ? null : _add),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

// --- references -----------------------------------------------------------

class _ReferencesTab extends StatefulWidget {
  const _ReferencesTab();

  @override
  State<_ReferencesTab> createState() => _ReferencesTabState();
}

class _ReferencesTabState extends State<_ReferencesTab> {
  final _title = TextEditingController();
  final _document = TextEditingController();
  final _passage = TextEditingController();
  DamageType _type = DamageType.spalling;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _document.dispose();
    _passage.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final catalog = ServicesScope.of(context).catalog;
    final title = _title.text.trim(), document = _document.text.trim(), passage = _passage.text.trim();
    if (title.isEmpty || document.isEmpty || passage.isEmpty) {
      return setState(() => _error = 'Fill in the title, the document and the passage.');
    }
    if (catalog == null) return setState(() => _error = 'Sign in to save references.');
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await catalog.addGuidance(type: _type, title: title, source: document, text: passage);
      _passage.clear();
      if (mounted) DsToast.show(context, 'Saved the reference');
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not save it. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Heading(
          'Repair references',
          'Passages from manuals or specifications you trust. The AI repair plan cites them, '
              'and falls back to general practice where none applies.',
        ),
        DsTextField(label: 'Title', controller: _title, placeholder: 'e.g. Patch repair of spalled concrete'),
        const SizedBox(height: DsSpace.s3),
        DsTextField(label: 'Document and page, or URL', controller: _document, placeholder: 'e.g. ACI 546R-14, section 5.2'),
        const SizedBox(height: DsSpace.s3),
        DsSelect<DamageType>(
          label: 'Damage type',
          value: _type,
          options: [for (final t in DamageType.values) DsOption(t, t.label)],
          onChanged: (v) => setState(() => _type = v),
        ),
        const SizedBox(height: DsSpace.s3),
        Text('Passage', style: DsText.small.copyWith(fontWeight: FontWeight.w600, color: c.textStrong)),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: DsSpace.s4, vertical: DsSpace.s3),
          decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(DsRadius.md)),
          child: TextField(
            controller: _passage,
            onTapOutside: dsDismissKeyboard,
            minLines: 4,
            maxLines: 10,
            maxLength: 8000,
            style: DsText.body.copyWith(color: c.textStrong),
            decoration: InputDecoration(
              isCollapsed: true,
              border: InputBorder.none,
              counterText: '',
              hintText: 'Paste the passage the plan should follow.',
              hintStyle: DsText.body.copyWith(color: c.textSubtle),
            ),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: DsSpace.s3),
          Text(_error!, style: DsText.small.copyWith(color: c.danger)),
        ],
        const SizedBox(height: DsSpace.s4),
        DsButton(label: 'Save reference', icon: DsIcons.book, block: true, loading: _saving, onPressed: _saving ? null : _save),
      ],
    );
  }
}
