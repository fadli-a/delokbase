import 'package:material_ui/material_ui.dart';

import 'theme.dart';
import 'tokens.dart';

/// The DelokBase mark, from the brand artwork in
/// assets/images/delokbase-logo.png (transparent background).
class DsLogoMark extends StatelessWidget {
  const DsLogoMark({super.key, this.size = 24});
  final double size;

  static const asset = 'assets/images/delokbase-logo.png';

  @override
  Widget build(BuildContext context) {
    // Decode at the displayed size, not the 2000px source.
    final px = (size * MediaQuery.devicePixelRatioOf(context)).ceil();
    return Image.asset(
      asset,
      width: size,
      height: size,
      cacheWidth: px,
      filterQuality: FilterQuality.medium,
      semanticLabel: 'DelokBase',
    );
  }
}

/// Mark + wordmark (brandkit `.logo`).
class DsLogo extends StatelessWidget {
  const DsLogo({super.key, this.label = 'DelokBase', this.size = 28});
  final String label;
  final double size;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      ExcludeSemantics(child: DsLogoMark(size: size)),
      const SizedBox(width: DsSpace.s2),
      Text(label, style: DsText.bodyStrong.copyWith(color: context.ds.textStrong)),
    ],
  );
}
