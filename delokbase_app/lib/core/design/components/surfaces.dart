import 'package:material_ui/material_ui.dart';

import '../icons.dart';
import '../theme.dart';
import '../tokens.dart';
import 'button.dart';

/// `.card` (+ `.card-pad`).
class DsCard extends StatelessWidget {
  const DsCard({super.key, required this.child, this.padding = const EdgeInsets.all(DsSpace.s5), this.onTap});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Container(
      decoration: BoxDecoration(
        color: c.bg,
        borderRadius: BorderRadius.circular(DsRadius.lg),
        border: Border.all(color: c.line),
        boxShadow: DsShadow.sh2,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(DsRadius.lg),
          hoverColor: c.surface.withValues(alpha: .5),
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// Filled surface block (`.balance`): color before shadow.
class DsPanel extends StatelessWidget {
  const DsPanel({super.key, required this.child, this.padding = const EdgeInsets.all(DsSpace.s6)});
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: padding,
    decoration: BoxDecoration(color: context.ds.surface, borderRadius: BorderRadius.circular(DsRadius.xl)),
    child: child,
  );
}

/// `.row`: leading avatar/icon, title + sub, trailing value.
class DsListRow extends StatelessWidget {
  const DsListRow({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.padding,
  });
  final Widget? leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        hoverColor: c.surface,
        borderRadius: BorderRadius.circular(DsRadius.md),
        child: Padding(
          padding: padding ?? const EdgeInsets.all(DsSpace.s3),
          child: Row(
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: DsSpace.s3)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DsText.bodyStrong.copyWith(color: c.textStrong),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: DsText.small.copyWith(fontWeight: FontWeight.w400, color: c.textSubtle),
                      ),
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: DsSpace.s3), trailing!],
            ],
          ),
        ),
      ),
    );
  }
}

/// Two-line trailing value for a [DsListRow] (`.row-end`).
class DsRowEnd extends StatelessWidget {
  const DsRowEnd({super.key, required this.value, this.caption, this.captionColor});
  final String value;
  final String? caption;
  final Color? captionColor;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(value, style: DsText.bodyStrong.copyWith(color: c.textStrong)),
        if (caption != null)
          Text(
            caption!,
            style: DsText.small.copyWith(fontSize: DsFontSize.xs, color: captionColor ?? c.textSubtle),
          ),
      ],
    );
  }
}

/// `.stat-*`: headline number.
class DsStat extends StatelessWidget {
  const DsStat({
    super.key,
    required this.label,
    required this.value,
    this.unit,
    this.delta,
    this.deltaColor,
    this.size = 40,
  });
  final String label;
  final String value;
  final String? unit;
  final String? delta;
  final Color? deltaColor;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: DsText.small.copyWith(color: c.textSubtle)),
        Text.rich(
          TextSpan(
            text: value,
            children: [
              if (unit != null)
                TextSpan(
                  text: ' $unit',
                  style: DsText.bodyLg.copyWith(fontSize: 18, color: c.textSubtle, letterSpacing: 0),
                ),
            ],
          ),
          style: DsText.h2.copyWith(
            fontSize: size,
            fontWeight: FontWeight.w600,
            letterSpacing: size * -.03,
            color: c.textStrong,
            height: 1.1,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        if (delta != null)
          Text(
            delta!,
            style: DsText.small.copyWith(fontWeight: FontWeight.w600, color: deltaColor ?? c.success),
          ),
      ],
    );
  }
}

/// `.action`: accent icon tile with a label; springs on press.
class DsActionTile extends StatefulWidget {
  const DsActionTile({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
    this.count = 0,
  });
  final DsIcons icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  /// Small counter pill on the tile's corner (hidden when 0).
  final int count;

  @override
  State<DsActionTile> createState() => _DsActionTileState();
}

class _DsActionTileState extends State<DsActionTile> {
  double _scale = 1;
  double _turn = 0;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Semantics(
      button: true,
      label: widget.label,
      excludeSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() {
          _scale = 1.06;
          _turn = -3 / 360;
        }),
        onExit: (_) => setState(() {
          _scale = 1;
          _turn = 0;
        }),
        child: GestureDetector(
          onTapDown: (_) => setState(() => _scale = .94),
          onTapUp: (_) => setState(() => _scale = 1),
          onTapCancel: () => setState(() => _scale = 1),
          onTap: widget.onTap,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedRotation(
                turns: _turn,
                duration: DsMotion.base,
                curve: DsMotion.easeSpring,
                child: AnimatedScale(
                  scale: _scale,
                  duration: DsMotion.base,
                  curve: DsMotion.easeSpring,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(color: widget.color, borderRadius: BorderRadius.circular(18)),
                        alignment: Alignment.center,
                        child: DsIcon(widget.icon, color: Colors.white),
                      ),
                      if (widget.count > 0)
                        Positioned(
                          right: -6,
                          top: -6,
                          child: Container(
                            height: 22,
                            constraints: const BoxConstraints(minWidth: 22),
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: c.primary,
                              borderRadius: BorderRadius.circular(DsRadius.pill),
                              // Ring in the page colour, like `.avatar-group`.
                              border: Border.all(color: c.bg, width: 2),
                            ),
                            child: Text(
                              widget.count > 99 ? '99+' : '${widget.count}',
                              style: DsText.small.copyWith(
                                fontSize: DsFontSize.xs,
                                fontWeight: FontWeight.w600,
                                color: c.onPrimary,
                                height: 1,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: DsSpace.s2),
              Text(
                widget.label,
                textAlign: TextAlign.center,
                maxLines: 2,
                style: DsText.small.copyWith(fontWeight: FontWeight.w600, color: c.textStrong),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// `.accordion-item`: question row with a rotating plus.
class DsAccordionItem extends StatefulWidget {
  const DsAccordionItem({super.key, required this.title, required this.child, this.initiallyOpen = false});
  final String title;
  final Widget child;
  final bool initiallyOpen;

  @override
  State<DsAccordionItem> createState() => _DsAccordionItemState();
}

class _DsAccordionItemState extends State<DsAccordionItem> {
  late bool _open = widget.initiallyOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: _open,
            child: InkWell(
              onTap: () => setState(() => _open = !_open),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: DsSpace.s4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(widget.title, style: DsText.bodyStrong.copyWith(color: c.textStrong)),
                    ),
                    const SizedBox(width: DsSpace.s4),
                    AnimatedRotation(
                      turns: _open ? .125 : 0,
                      duration: DsMotion.base,
                      curve: DsMotion.easeOut,
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(color: c.surface, shape: BoxShape.circle),
                        alignment: Alignment.center,
                        child: DsIcon.sm(DsIcons.plus, color: c.textStrong),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: DsMotion.slow,
            curve: DsMotion.easeOut,
            alignment: Alignment.topCenter,
            child: _open
                ? Padding(
                    padding: const EdgeInsets.only(bottom: DsSpace.s5),
                    child: widget.child,
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

/// `.sheet`: bottom sheet with a grip, title, body and actions.
abstract final class DsSheet {
  static Future<T?> show<T>(
    BuildContext context, {
    required String title,
    required WidgetBuilder body,
    String? confirmLabel,
    String cancelLabel = 'Cancel',
    VoidCallback? onConfirm,
  }) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 480),
      builder: (context) {
        final c = context.ds;
        return Padding(
          padding: EdgeInsets.fromLTRB(
            DsSpace.s6,
            DsSpace.s4,
            DsSpace.s6,
            DsSpace.s6 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 5,
                  decoration: BoxDecoration(color: c.line, borderRadius: BorderRadius.circular(5)),
                ),
              ),
              const SizedBox(height: DsSpace.s5),
              Text(title, style: DsText.h3.copyWith(color: c.textStrong)),
              const SizedBox(height: DsSpace.s4),
              Flexible(child: SingleChildScrollView(child: body(context))),
              if (confirmLabel != null) ...[
                const SizedBox(height: DsSpace.s5),
                DsButton(label: confirmLabel, size: DsButtonSize.lg, block: true, onPressed: onConfirm),
                const SizedBox(height: DsSpace.s2),
                DsButton(
                  label: cancelLabel,
                  variant: DsButtonVariant.ghost,
                  block: true,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// Key/value line used inside sheets and summaries.
class DsKeyValue extends StatelessWidget {
  const DsKeyValue({super.key, required this.label, required this.value, this.divider = true});
  final String label;
  final Widget value;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: divider ? Border(bottom: BorderSide(color: c.line)) : null,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: DsText.small.copyWith(fontWeight: FontWeight.w400, color: c.textSubtle),
            ),
          ),
          DefaultTextStyle.merge(
            style: DsText.bodyStrong.copyWith(color: c.textStrong),
            child: value,
          ),
        ],
      ),
    );
  }
}

/// Section label: same plain, sentence-case style as field labels
/// (no uppercase, no letter-spacing, no step numbers).
class DsSectionTag extends StatelessWidget {
  const DsSectionTag(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: DsText.small.copyWith(fontWeight: FontWeight.w600, color: context.ds.textStrong),
  );
}
