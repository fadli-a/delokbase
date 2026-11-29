import 'package:material_ui/material_ui.dart';

import '../icons.dart';
import '../theme.dart';
import '../tokens.dart';

enum DsTone { neutral, success, warning, danger, info }

extension DsToneColors on DsTone {
  /// (background, foreground) for a tone, per `.badge-*`.
  (Color, Color) colors(DsColors c) => switch (this) {
    DsTone.neutral => (c.surface, c.textSubtle),
    DsTone.success => (c.success.withValues(alpha: .16), c.success),
    DsTone.warning => (c.warning.withValues(alpha: .22), DsAccent.yellowInk),
    DsTone.danger => (c.danger.withValues(alpha: .14), c.danger),
    DsTone.info => (c.info.withValues(alpha: .16), c.info),
  };
}

/// `.badge`: short status label. [dot] marks a live status.
class DsBadge extends StatelessWidget {
  const DsBadge(this.label, {super.key, this.tone = DsTone.neutral, this.dot = false});
  final String label;
  final DsTone tone;
  final bool dot;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = tone.colors(context.ds);
    return AnimatedContainer(
      duration: DsMotion.base,
      height: 22,
      padding: const EdgeInsets.symmetric(horizontal: DsSpace.s2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(DsRadius.pill)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
            ),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: DsText.small.copyWith(fontSize: DsFontSize.xs, fontWeight: FontWeight.w600, color: fg, height: 1),
            ),
          ),
        ],
      ),
    );
  }
}

/// `.chip`: static feature item (with a check) or selectable filter.
class DsChip extends StatelessWidget {
  const DsChip(this.label, {super.key, this.selected, this.onTap, this.checked = false});
  final String label;
  final bool? selected;
  final VoidCallback? onTap;
  final bool checked;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    final on = selected ?? false;
    final chip = AnimatedContainer(
      duration: DsMotion.base,
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: DsSpace.s3),
      decoration: BoxDecoration(color: on ? c.primary : c.surface, borderRadius: BorderRadius.circular(DsRadius.pill)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (checked) ...[DsIcon.sm(DsIcons.check, color: c.success), const SizedBox(width: 6)],
          Text(
            label,
            style: DsText.body.copyWith(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: on ? c.onPrimary : c.text,
              height: 1,
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return chip;
    return Semantics(
      button: true,
      selected: on,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(onTap: onTap, child: chip),
      ),
    );
  }
}

/// `.avatar` / `.avatar-sq` holding initials or an icon.
class DsAvatar extends StatelessWidget {
  const DsAvatar({
    super.key,
    this.label,
    this.icon,
    required this.color,
    this.size = 40,
    this.square = false,
    this.foreground = Colors.white,
  });
  final String? label;
  final DsIcons? icon;
  final Color color;
  final Color foreground;
  final double size;
  final bool square;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: color,
      shape: square ? BoxShape.rectangle : BoxShape.circle,
      borderRadius: square ? BorderRadius.circular(DsRadius.md) : null,
    ),
    child: icon != null
        ? DsIcon(icon!, color: foreground, size: size >= 40 ? 20 : 16)
        : Text(label ?? '', style: DsText.bodyStrong.copyWith(color: foreground, height: 1)),
  );
}
