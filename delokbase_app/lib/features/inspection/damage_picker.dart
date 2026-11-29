import 'package:material_ui/material_ui.dart';

import '../../app/services.dart';
import '../../core/design/design.dart';
import '../../domain/models.dart';
import 'status_ui.dart';

/// What the inspector picked: the base type (colour, refinement, rate), an
/// optional own name, and the element it is on.
typedef DamageChoice = ({DamageType type, String? label, String element});

/// Bottom sheet to choose what a damage is: the common damage for the
/// element (project defaults), the inspector's own saved names, a basic
/// type, or a new name saved to the damage catalog for next time.
Future<DamageChoice?> pickDamage(BuildContext context, {required String element}) => showModalBottomSheet<DamageChoice>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => ServicesScope(services: ServicesScope.of(context), child: _DamagePicker(element: element)),
);

class _DamagePicker extends StatefulWidget {
  const _DamagePicker({required this.element});
  final String element;

  @override
  State<_DamagePicker> createState() => _DamagePickerState();
}

class _DamagePickerState extends State<_DamagePicker> {
  late String _element = widget.element;
  Future<List<DamageName>>? _names;
  final _name = TextEditingController();
  DamageType _category = DamageType.other;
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

  void _pick(DamageType type, String? label) => Navigator.of(context).pop<DamageChoice>((type: type, label: label, element: _element));

  Future<void> _saveOwn() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a name for this damage.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ServicesScope.of(context).addDamageName(element: _element, name: name, category: _category);
      if (mounted) _pick(_category, name);
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not save it: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    Widget heading(String t) => Padding(
      padding: const EdgeInsets.only(top: DsSpace.s5, bottom: DsSpace.s2),
      child: Text(t, style: DsText.small.copyWith(fontWeight: FontWeight.w600, color: c.textStrong)),
    );
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .85),
        child: FutureBuilder<List<DamageName>>(
          future: _names,
          builder: (context, snap) {
            final all = snap.data ?? const <DamageName>[];
            final here = all.where((d) => d.element == _element).toList();
            final defaults = here.where((d) => !d.custom).toList();
            final own = here.where((d) => d.custom).toList();
            return ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(DsSpace.s6),
              children: [
                Text('What is this damage?', style: DsText.h3.copyWith(color: c.textStrong)),
                const SizedBox(height: DsSpace.s4),
                DsSelect<String>(
                  label: 'Element',
                  value: _element,
                  options: [for (final e in {...objectElements, _element}) DsOption(e, e)],
                  onChanged: (v) => setState(() => _element = v),
                ),
                if (snap.connectionState == ConnectionState.waiting) ...[
                  const SizedBox(height: DsSpace.s4),
                  const Center(child: DsSpinner()),
                ],
                if (defaults.isNotEmpty) ...[
                  heading('Common on ${_element.toLowerCase()}'),
                  Wrap(
                    spacing: DsSpace.s2,
                    runSpacing: DsSpace.s2,
                    children: [for (final d in defaults) DsChip(d.name, selected: false, onTap: () => _pick(d.category, d.name))],
                  ),
                ],
                if (own.isNotEmpty) ...[
                  heading('Your damage names'),
                  Wrap(
                    spacing: DsSpace.s2,
                    runSpacing: DsSpace.s2,
                    children: [for (final d in own) DsChip(d.name, selected: false, onTap: () => _pick(d.category, d.name))],
                  ),
                ],
                heading('Basic types'),
                Wrap(
                  spacing: DsSpace.s2,
                  runSpacing: DsSpace.s2,
                  children: [for (final t in DamageType.values) DsChip(t.label, selected: false, onTap: () => _pick(t, null))],
                ),
                heading('Add your own'),
                DsTextField(
                  label: 'Damage name',
                  controller: _name,
                  placeholder: 'e.g. Honeycombing at column head',
                  error: _error,
                ),
                const SizedBox(height: DsSpace.s3),
                DsSelect<DamageType>(
                  label: 'Basic type (colour, refinement and default rate)',
                  value: _category,
                  options: [
                    for (final t in DamageType.values) DsOption(t, t.label),
                  ],
                  onChanged: (v) => setState(() => _category = v),
                ),
                const SizedBox(height: DsSpace.s4),
                DsButton(
                  label: 'Save & use',
                  icon: DsIcons.tag,
                  block: true,
                  loading: _saving,
                  onPressed: _saving ? null : _saveOwn,
                ),
                const SizedBox(height: DsSpace.s2),
                Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(color: _category.color, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: DsSpace.s2),
                    Expanded(
                      child: Text(
                        'Saved to your damage catalog for ${_element.toLowerCase()}, so you can pick it next time.',
                        style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400),
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
