import 'package:material_ui/material_ui.dart';

import '../icons.dart';
import '../theme.dart';
import '../tokens.dart';

/// One choice in a [DsSelect].
class DsOption<T> {
  const DsOption(this.value, this.label, {this.caption, this.leading, this.flag, this.icon});
  final T value;
  final String label;

  /// Secondary text on the right of the menu row (e.g. "Rp").
  final String? caption;

  /// Short leading mark, e.g. a currency code.
  final String? leading;

  /// Flag emoji shown first, e.g. 🇮🇩.
  final String? flag;

  /// Leading icon, e.g. a weather glyph.
  final DsIcons? icon;
}

/// Flag, icon and code chip for an option, in that order.
List<Widget> _marks(DsOption<Object?> o, Color iconColor) => [
  if (o.flag != null) ...[
    Text(o.flag!, style: const TextStyle(fontSize: 18, height: 1)),
    const SizedBox(width: DsSpace.s2),
  ],
  if (o.icon != null) ...[DsIcon(o.icon!, color: iconColor), const SizedBox(width: DsSpace.s2)],
  if (o.leading != null) ...[_Code(o.leading!), const SizedBox(width: DsSpace.s2)],
];

/// Select field: looks like `.field` + `.input` (surface fill, strong outline
/// when open) and opens a brandkit `.menu` (bg, hairline border, radius lg,
/// sh-3) anchored under it.
class DsSelect<T> extends StatefulWidget {
  const DsSelect({
    super.key,
    required this.label,
    required this.options,
    required this.value,
    required this.onChanged,
    this.hint,
    this.enabled = true,
  });

  final String label;
  final List<DsOption<T>> options;
  final T value;
  final ValueChanged<T> onChanged;
  final String? hint;
  final bool enabled;

  @override
  State<DsSelect<T>> createState() => _DsSelectState<T>();
}

class _DsSelectState<T> extends State<DsSelect<T>> {
  final _menu = MenuController();
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    final current = widget.options.where((o) => o.value == widget.value).firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.label,
          style: DsText.small.copyWith(fontWeight: FontWeight.w600, color: c.textStrong),
        ),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (context, box) => MenuAnchor(
            controller: _menu,
            onOpen: () => setState(() => _open = true),
            onClose: () => setState(() => _open = false),
            alignmentOffset: const Offset(0, 6),
            style: MenuStyle(
              backgroundColor: WidgetStatePropertyAll(c.bg),
              surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
              elevation: const WidgetStatePropertyAll(12),
              shadowColor: const WidgetStatePropertyAll(Color(0x33000000)),
              padding: const WidgetStatePropertyAll(EdgeInsets.all(6)),
              minimumSize: WidgetStatePropertyAll(Size(box.maxWidth, 0)),
              maximumSize: WidgetStatePropertyAll(Size(box.maxWidth, 360)),
              shape: WidgetStatePropertyAll(
                RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(DsRadius.lg),
                  side: BorderSide(color: c.line),
                ),
              ),
            ),
            menuChildren: [
              for (final o in widget.options)
                MenuItemButton(
                  onPressed: () => widget.onChanged(o.value),
                  style: ButtonStyle(
                    minimumSize: WidgetStatePropertyAll(Size(box.maxWidth - 12, 44)),
                    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
                    shape: const WidgetStatePropertyAll(
                      RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(DsRadius.sm))),
                    ),
                    backgroundColor: WidgetStateProperty.resolveWith(
                      (s) => s.contains(WidgetState.hovered) || s.contains(WidgetState.focused)
                          ? c.surface
                          : Colors.transparent,
                    ),
                    overlayColor: const WidgetStatePropertyAll(Colors.transparent),
                  ),
                  child: _Row(option: o, selected: o.value == widget.value),
                ),
            ],
            child: Semantics(
              button: true,
              enabled: widget.enabled,
              label: '${widget.label}: ${current?.label ?? ''}',
              child: MouseRegion(
                cursor: widget.enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
                child: GestureDetector(
                  onTap: widget.enabled ? () => _open ? _menu.close() : _menu.open() : null,
                  child: AnimatedContainer(
                    duration: DsMotion.base,
                    height: 48,
                    padding: const EdgeInsets.symmetric(horizontal: DsSpace.s4),
                    decoration: BoxDecoration(
                      color: _open ? c.bg : c.surface,
                      borderRadius: BorderRadius.circular(DsRadius.md),
                      border: Border.all(width: 1.5, color: _open ? c.textStrong : Colors.transparent),
                    ),
                    child: Opacity(
                      opacity: widget.enabled ? 1 : .5,
                      child: Row(
                        children: [
                          if (current != null) ..._marks(current, c.textStrong),
                          Expanded(
                            child: Text(
                              current?.label ?? '',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: DsText.body.copyWith(color: c.textStrong),
                            ),
                          ),
                          AnimatedRotation(
                            turns: _open ? -.25 : .25,
                            duration: DsMotion.base,
                            curve: DsMotion.easeOut,
                            child: DsIcon.sm(DsIcons.chevronRight, color: c.textSubtle),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (widget.hint != null) ...[
          const SizedBox(height: 6),
          Text(
            widget.hint!,
            style: DsText.small.copyWith(fontSize: DsFontSize.xs, color: c.textSubtle),
          ),
        ],
      ],
    );
  }
}

class _Row<T> extends StatelessWidget {
  const _Row({required this.option, required this.selected});
  final DsOption<T> option;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Row(
      children: [
        ..._marks(option, c.textMuted),
        const SizedBox(width: DsSpace.s1),
        Expanded(
          child: Text(
            option.label,
            style: DsText.body.copyWith(fontWeight: FontWeight.w500, color: c.text),
          ),
        ),
        if (option.caption != null) ...[
          Text(option.caption!, style: DsText.small.copyWith(color: c.textSubtle)),
          const SizedBox(width: DsSpace.s2),
        ],
        SizedBox(width: 16, child: selected ? DsIcon.sm(DsIcons.check, color: c.success) : null),
      ],
    );
  }
}

/// Monospace code chip, e.g. "IDR".
class _Code extends StatelessWidget {
  const _Code(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(DsRadius.xs)),
      child: Text(
        text,
        style: DsText.mono(size: 11, w: FontWeight.w500).copyWith(color: c.textStrong),
      ),
    );
  }
}
