import 'package:lottie/lottie.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../../domain/models.dart';

/// What the user picked in the summary dialog.
enum SummaryAction { viewReport, home }

/// Celebration shown when processing completes: confetti, then the totals
/// counting up (photos, damage found, preliminary cost) and a button to the
/// report. A centred dialog on wide screens, a bottom sheet on phones.
Future<SummaryAction?> showInspectionSummary(
  BuildContext context, {
  required String title,
  required int photos,
  required int findings,
  required CostEstimate preliminary,
}) {
  Widget body(bool sheet) =>
      _SummaryDialog(title: title, photos: photos, findings: findings, preliminary: preliminary, sheet: sheet);
  final Future<SummaryAction?> shown;
  if (MediaQuery.sizeOf(context).width < 600) {
    shown = showModalBottomSheet<SummaryAction>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      isScrollControlled: true,
      useSafeArea: true,
      clipBehavior: Clip.antiAlias,
      builder: (_) => body(true),
    );
  } else {
    shown = showDialog<SummaryAction>(context: context, barrierDismissible: false, builder: (_) => body(false));
  }
  _celebrate(context, until: shown);
  return shown;
}

const _confetti = 'assets/images/confetti on transparent background.lottie';

/// Picks the animation JSON out of the dotLottie (.lottie) zip.
Future<LottieComposition?> _decodeDotLottie(List<int> bytes) => LottieComposition.decodeZip(
  bytes,
  filePicker: (files) => files.where((f) => f.name.startsWith('animations/') && f.name.endsWith('.json')).firstOrNull,
);

/// Plays the confetti once across the whole screen, above the dialog or
/// sheet and its barrier, without blocking taps. Removed when it finishes or
/// when the summary closes, whichever comes first.
void _celebrate(BuildContext context, {required Future<void> until}) {
  final overlay = Overlay.of(context, rootOverlay: true);
  OverlayEntry? entry;
  void remove() {
    entry?.remove();
    entry = null;
  }

  entry = OverlayEntry(builder: (_) => _Confetti(onDone: remove));
  // After the route's own entries, so the confetti sits on top of them.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (entry != null) overlay.insert(entry!);
  });
  until.whenComplete(remove);
}

class _SummaryDialog extends StatelessWidget {
  const _SummaryDialog({
    required this.title,
    required this.photos,
    required this.findings,
    required this.preliminary,
    required this.sheet,
  });

  /// Bottom-sheet layout (phones) instead of a centred dialog.
  final bool sheet;

  final String title;
  final int photos;
  final int findings;
  final CostEstimate preliminary;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    final cost = findings == 0 ? 0.0 : preliminary.total;
    final content = Stack(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(DsSpace.s6, sheet ? DsSpace.s4 : DsSpace.s8, DsSpace.s6, DsSpace.s5),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (sheet) ...[
                // Brandkit `.sheet-grip`.
                Center(
                  child: Container(
                    width: 36,
                    height: 5,
                    decoration: BoxDecoration(color: c.line, borderRadius: BorderRadius.circular(5)),
                  ),
                ),
                const SizedBox(height: DsSpace.s5),
              ],
              Center(
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: DsMotion.slow,
                  curve: DsMotion.easeSpring,
                  builder: (_, t, child) => Transform.scale(scale: t, child: child),
                  child: Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(color: c.success, shape: BoxShape.circle),
                    alignment: Alignment.center,
                    child: const DsIcon(DsIcons.check, color: Colors.white, size: 32, strokeWidth: 2.6),
                  ),
                ),
              ),
              const SizedBox(height: DsSpace.s4),
              Text(
                'Inspection ready',
                textAlign: TextAlign.center,
                style: DsText.h3.copyWith(color: c.textStrong),
              ),
              const SizedBox(height: 2),
              Text(
                title,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400),
              ),
              const SizedBox(height: DsSpace.s5),
              // Counts side by side, cost across the full width: big numbers.
              Row(
                children: [
                  Expanded(
                    child: _Figure(
                      icon: DsIcons.image,
                      color: DsAccent.blue,
                      label: 'Total images',
                      value: photos.toDouble(),
                      format: (v) => '${v.round()}',
                    ),
                  ),
                  const SizedBox(width: DsSpace.s3),
                  Expanded(
                    child: _Figure(
                      icon: DsIcons.scan,
                      color: DsAccent.orange,
                      label: 'Damage found',
                      value: findings.toDouble(),
                      format: (v) => '${v.round()}',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: DsSpace.s3),
              _Figure(
                icon: DsIcons.calculator,
                color: DsAccent.purple,
                label: 'Estimated cost',
                caption: findings == 0 ? 'No damage to price' : 'Preliminary · 1 unit per finding, before measurement',
                value: cost,
                format: (v) => Fmt.money(v, preliminary.currency),
                size: 30,
              ),
              const SizedBox(height: DsSpace.s6),
              DsButton(
                label: 'View report',
                icon: DsIcons.file,
                size: DsButtonSize.lg,
                block: true,
                onPressed: () => Navigator.of(context).pop(SummaryAction.viewReport),
              ),
              const SizedBox(height: DsSpace.s2),
              DsButton(
                label: 'Back to home',
                variant: DsButtonVariant.ghost,
                block: true,
                onPressed: () => Navigator.of(context).pop(SummaryAction.home),
              ),
            ],
          ),
        ),
      ],
    );
    if (sheet) return content;
    return Dialog(
      backgroundColor: c.bg,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(DsSpace.s4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(DsRadius.xl)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: content),
    );
  }
}

/// One total as a surface tile (brandkit `.balance` / `.stat-*`): icon, then
/// label, then a large value that counts up from zero, then an
/// optional caption.
class _Figure extends StatelessWidget {
  const _Figure({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
    required this.format,
    this.caption,
    this.size = 40,
  });

  final DsIcons icon;
  final Color color;
  final String label;
  final String? caption;
  final double value;
  final String Function(double) format;

  /// Font size of the value (`.stat-value` is 40).
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Container(
      padding: const EdgeInsets.all(DsSpace.s4),
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(DsRadius.lg)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Icon above the label so the label keeps the tile's full width.
          DsAvatar(icon: icon, color: color, square: true, size: 32),
          const SizedBox(height: DsSpace.s3),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: DsText.small.copyWith(color: c.textSubtle),
          ),
          const SizedBox(height: 2),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: value),
            duration: const Duration(milliseconds: 1400),
            curve: Curves.easeOutCubic,
            builder: (_, v, _) => FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                format(v),
                maxLines: 1,
                style: DsText.h2.copyWith(
                  fontSize: size,
                  fontWeight: FontWeight.w600,
                  letterSpacing: size * -.03,
                  height: 1.1,
                  color: c.textStrong,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          if (caption != null) ...[
            const SizedBox(height: DsSpace.s1),
            Text(
              caption!,
              style: DsText.small.copyWith(fontSize: DsFontSize.xs, color: c.textSubtle, fontWeight: FontWeight.w400),
            ),
          ],
        ],
      ),
    );
  }
}

/// Full-screen confetti driven by its own controller, so it can report when
/// the animation has played once.
class _Confetti extends StatefulWidget {
  const _Confetti({required this.onDone});
  final VoidCallback onDone;

  @override
  State<_Confetti> createState() => _ConfettiState();
}

class _ConfettiState extends State<_Confetti> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Positioned.fill(
    child: IgnorePointer(
      child: Lottie.asset(
        _confetti,
        decoder: _decodeDotLottie,
        controller: _controller,
        fit: BoxFit.cover,
        onLoaded: (composition) {
          _controller
            ..duration = composition.duration
            ..forward().whenComplete(() {
              if (mounted) widget.onDone();
            });
        },
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
    ),
  );
}
