import 'package:material_ui/material_ui.dart';

import '../icons.dart';
import '../theme.dart';
import '../tokens.dart';

/// `.spinner`
class DsSpinner extends StatelessWidget {
  const DsSpinner({super.key, this.size = 20, this.color, this.track});
  final double size;
  final Color? color;
  final Color? track;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CircularProgressIndicator(
      strokeWidth: size >= 20 ? 2.5 : 2,
      color: color ?? context.ds.textStrong,
      backgroundColor: track ?? context.ds.line,
      strokeCap: StrokeCap.round,
    ),
  );
}

/// `.skeleton`: placeholder that gently fades between surface and surface-2
/// (solid colours only, no gradient sweep).
class DsSkeleton extends StatefulWidget {
  const DsSkeleton({super.key, this.width, this.height = 12, this.radius = DsRadius.sm});
  final double? width;
  final double height;
  final double radius;

  @override
  State<DsSkeleton> createState() => _DsSkeletonState();
}

class _DsSkeletonState extends State<DsSkeleton> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ds = context.ds;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) => Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(widget.radius),
          color: Color.lerp(ds.surface, ds.surface2, Curves.easeInOut.transform(_c.value)),
        ),
      ),
    );
  }
}

/// `.toast`: pill notification at the bottom of the screen.
abstract final class DsToast {
  static void show(BuildContext context, String message, {bool error = false}) {
    final c = context.ds;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(milliseconds: 2200),
        content: Center(
          child: Container(
            padding: const EdgeInsets.fromLTRB(DsSpace.s3, DsSpace.s3, DsSpace.s4, DsSpace.s3),
            decoration: BoxDecoration(
              color: c.primary,
              borderRadius: BorderRadius.circular(DsRadius.pill),
              boxShadow: DsShadow.sh3,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(color: error ? c.danger : c.success, shape: BoxShape.circle),
                  alignment: Alignment.center,
                  child: DsIcon(error ? DsIcons.close : DsIcons.check, size: 16, strokeWidth: 3, color: Colors.white),
                ),
                const SizedBox(width: DsSpace.s3),
                Flexible(
                  // Clamped: a raw exception can run to many lines and push a
                  // floating SnackBar off the top of the screen.
                  child: Text(
                    message,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: DsText.body.copyWith(fontWeight: FontWeight.w500, color: c.onPrimary),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// `.steps`: segmented progress bar.
class DsSteps extends StatelessWidget {
  const DsSteps({super.key, required this.total, required this.done});
  final int total;
  final int done;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Row(
      children: [
        for (var i = 0; i < total; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Container(
                height: 6,
                color: c.surface2,
                alignment: Alignment.centerLeft,
                child: AnimatedFractionallySizedBox(
                  duration: DsMotion.slow,
                  curve: DsMotion.easeOut,
                  widthFactor: i < done ? 1 : 0,
                  child: Container(color: c.success),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
