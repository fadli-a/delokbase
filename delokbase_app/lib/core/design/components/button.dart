import 'package:material_ui/material_ui.dart';

import '../icons.dart';
import '../theme.dart';
import '../tokens.dart';
import 'feedback.dart';

enum DsButtonVariant { primary, secondary, ghost, danger }

enum DsButtonSize {
  sm(32, DsSpace.s3, DsFontSize.sm),
  md(40, DsSpace.s4, DsFontSize.md),
  lg(52, DsSpace.s6, DsFontSize.lg);

  const DsButtonSize(this.height, this.padding, this.fontSize);
  final double height, padding, fontSize;
}

/// `.btn`: always a pill. One primary button per visible area.
class DsButton extends StatefulWidget {
  const DsButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = DsButtonVariant.primary,
    this.size = DsButtonSize.md,
    this.icon,
    this.block = false,
    this.loading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final DsButtonVariant variant;
  final DsButtonSize size;
  final DsIcons? icon;
  final bool block;
  final bool loading;

  @override
  State<DsButton> createState() => _DsButtonState();
}

class _DsButtonState extends State<DsButton> {
  bool _down = false;
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    final enabled = widget.onPressed != null && !widget.loading;
    final (Color bg, Color fg, Color hoverBg) = switch (widget.variant) {
      DsButtonVariant.primary => (c.primary, c.onPrimary, c.primary.withValues(alpha: .88)),
      DsButtonVariant.secondary => (c.surface, c.textStrong, c.surface2),
      DsButtonVariant.ghost => (Colors.transparent, c.textMuted, c.surface),
      DsButtonVariant.danger => (c.danger.withValues(alpha: .14), c.danger, c.danger.withValues(alpha: .2)),
    };
    final fgNow = widget.variant == DsButtonVariant.ghost && _hover ? c.textStrong : fg;

    final content = Row(
      mainAxisSize: widget.block ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (widget.loading) ...[
          DsSpinner(size: 16, color: fgNow, track: fgNow.withValues(alpha: .25)),
          const SizedBox(width: DsSpace.s2),
        ] else if (widget.icon != null) ...[
          DsIcon(widget.icon!, color: fgNow, size: widget.size == DsButtonSize.sm ? 16 : 20),
          const SizedBox(width: DsSpace.s2),
        ],
        Flexible(
          child: Text(
            widget.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: DsText.body.copyWith(
              fontSize: widget.size.fontSize,
              fontWeight: FontWeight.w500,
              color: fgNow,
              height: 1,
            ),
          ),
        ),
      ],
    );

    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      excludeSemantics: true,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTapDown: enabled ? (_) => setState(() => _down = true) : null,
          onTapCancel: () => setState(() => _down = false),
          onTapUp: (_) => setState(() => _down = false),
          onTap: enabled ? widget.onPressed : null,
          child: AnimatedScale(
            scale: _down ? .96 : 1,
            duration: DsMotion.fast,
            curve: DsMotion.easeOut,
            child: AnimatedOpacity(
              opacity: enabled || widget.loading ? 1 : .4,
              duration: DsMotion.base,
              child: AnimatedContainer(
                duration: DsMotion.base,
                height: widget.size.height,
                width: widget.block ? double.infinity : null,
                padding: EdgeInsets.symmetric(horizontal: widget.size.padding),
                decoration: BoxDecoration(
                  color: _hover && enabled ? hoverBg : bg,
                  borderRadius: BorderRadius.circular(DsRadius.pill),
                ),
                child: content,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// `.btn-icon`: square pill button holding just an icon.
class DsIconButton extends StatelessWidget {
  const DsIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    required this.tooltip,
    this.variant = DsButtonVariant.secondary,
    this.size = DsButtonSize.md,
  });

  final DsIcons icon;
  final VoidCallback? onPressed;
  final String tooltip;
  final DsButtonVariant variant;
  final DsButtonSize size;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    final (bg, fg) = switch (variant) {
      DsButtonVariant.primary => (c.primary, c.onPrimary),
      DsButtonVariant.secondary => (c.surface, c.textStrong),
      DsButtonVariant.ghost => (Colors.transparent, c.textMuted),
      DsButtonVariant.danger => (c.danger.withValues(alpha: .14), c.danger),
    };
    return Tooltip(
      message: tooltip,
      child: Material(
        color: bg,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onPressed,
          child: SizedBox.square(
            dimension: size.height,
            child: Center(
              child: DsIcon(icon, color: fg, size: size == DsButtonSize.sm ? 16 : 20),
            ),
          ),
        ),
      ),
    );
  }
}
