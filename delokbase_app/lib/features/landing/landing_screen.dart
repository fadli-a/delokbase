import 'package:material_ui/material_ui.dart';

import '../../core/design/design.dart';
import '../../core/util/open_url.dart';

/// Screens of the app shown on the landing page (captured from the live web
/// app with the sample photos).
abstract final class LandingShots {
  static const home = 'assets/images/landing/home.jpg';
  static const detect = 'assets/images/landing/detect.jpg';
  static const findings = 'assets/images/landing/findings.jpg';
  static const review = 'assets/images/landing/review.jpg';
  static const estimate = 'assets/images/landing/estimate.jpg';
  static const chat = 'assets/images/landing/chat.jpg';
}

/// Public page for web visitors who are not signed in. "Try now" opens the
/// account screen; the mobile apps skip this page.
class LandingScreen extends StatelessWidget {
  const LandingScreen({super.key, required this.onTryNow, required this.onSignIn});

  /// Opens the account screen to create an account.
  final VoidCallback onTryNow;

  /// Opens the account screen to sign in.
  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Scaffold(
      backgroundColor: c.bg,
      body: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 900;
          return CustomScrollView(
            slivers: [
              SliverPersistentHeader(
                pinned: true,
                delegate: _NavDelegate(onTryNow: onTryNow, onSignIn: onSignIn),
              ),
              SliverList.list(
                children: [
                  _Hero(wide: wide, onTryNow: onTryNow, onSignIn: onSignIn),
                  _Bento(wide: wide),
                  const _Steps(),
                  _Feature(
                    wide: wide,
                    shot: LandingShots.findings,
                    shotLabel: 'Inspection with a crack outlined and the list of findings',
                    icon: DsIcons.scan,
                    tint: DsAccent.orange,
                    tag: 'Detect',
                    title: 'Point, shoot, and see every defect.',
                    body:
                        'Cracks, spalling, corrosion and stains are outlined on your photo in seconds, with a severity '
                        'for each. Works on walls, columns, pipes, tanks and equipment.',
                    points: const [
                      'Outlines traced to the pixel',
                      'Severity and material per finding',
                      'Add or redraw any area',
                    ],
                  ),
                  _Feature(
                    wide: wide,
                    flip: true,
                    shot: LandingShots.review,
                    shotLabel: 'Approve screen with the photo scale set',
                    icon: DsIcons.ruler,
                    tint: DsAccent.blue,
                    tag: 'Review',
                    title: 'You stay the inspector.',
                    body:
                        'Approve what the AI found, rename it from the damage catalog, and measure area or length from '
                        'the photo scale or your own field measurement.',
                    points: const [
                      'Approve or reject each finding',
                      'Area and length from the photo',
                      'Your own damage names',
                    ],
                  ),
                  _Feature(
                    wide: wide,
                    shot: LandingShots.estimate,
                    shotLabel: 'Rate card with repair prices',
                    icon: DsIcons.calculator,
                    tint: DsAccent.green,
                    tag: 'Estimate',
                    title: 'A cost estimate from real rates.',
                    body:
                        'Every approved defect becomes a line item priced with your rate card or your own unit rates, '
                        'next to a repair and prevention plan.',
                    points: const [
                      'Your rates win over defaults',
                      'Repair priority per item',
                      'Frozen PDF report to share',
                    ],
                  ),
                  _Feature(
                    wide: wide,
                    flip: true,
                    shot: LandingShots.chat,
                    keyboard: true,
                    shotLabel: 'Report assistant with suggested questions',
                    icon: DsIcons.aiChat,
                    tint: DsAccent.pink,
                    tag: 'Ask',
                    title: 'Ask the report anything.',
                    body:
                        'Chat with the finished report. Answers come only from that inspection, with suggested next '
                        'questions after every reply.',
                    points: const ['Grounded in your report', 'Suggested follow-ups', 'In the language you ask in'],
                  ),
                  const _AiLogic(),
                  _FinalCta(onTryNow: onTryNow),
                  const _Footer(),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The project's source code.
const _githubUrl = 'https://github.com/fadli-a/delokbase';

/// Page body text: 16px, as the design guides ask for marketing copy.
TextStyle get _body => DsText.body.copyWith(fontSize: 16, height: 1.55);

/// A heading, announced as one to screen readers.
Widget _heading(String text, TextStyle style, {TextAlign? align}) => Semantics(
  header: true,
  child: Text(text, style: style, textAlign: align),
);

/// Max content width and side gutter for each section.
class _Section extends StatelessWidget {
  const _Section({required this.child, this.top = DsSpace.s16, this.bottom = DsSpace.s16});
  final Widget child;
  final double top, bottom;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(DsSpace.s5, top, DsSpace.s5, bottom),
    child: Center(
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1120), child: child),
    ),
  );
}

class _NavDelegate extends SliverPersistentHeaderDelegate {
  _NavDelegate({required this.onTryNow, required this.onSignIn});
  final VoidCallback onTryNow, onSignIn;

  @override
  double get minExtent => 68;
  @override
  double get maxExtent => 68;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final c = context.ds;
    final scrolled = overlapsContent || shrinkOffset > 0;
    // Phones keep only "Try now" in the bar; the hero has "Sign in".
    final narrow = MediaQuery.sizeOf(context).width < 480;
    return AnimatedContainer(
      duration: DsMotion.base,
      decoration: BoxDecoration(
        color: c.bg,
        border: Border(bottom: BorderSide(color: scrolled ? c.line : c.bg.withValues(alpha: 0))),
      ),
      padding: const EdgeInsets.symmetric(horizontal: DsSpace.s5),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: Row(
            children: [
              const DsLogo(size: 28),
              const Spacer(),
              if (narrow)
                DsIconButton(
                  icon: DsIcons.github,
                  tooltip: 'GitHub',
                  variant: DsButtonVariant.ghost,
                  size: DsButtonSize.sm,
                  onPressed: () => openUrl(_githubUrl),
                )
              else
                DsButton(
                  label: 'GitHub',
                  icon: DsIcons.github,
                  variant: DsButtonVariant.ghost,
                  size: DsButtonSize.sm,
                  onPressed: () => openUrl(_githubUrl),
                ),
              const SizedBox(width: DsSpace.s1),
              if (!narrow) ...[
                DsButton(label: 'Sign in', variant: DsButtonVariant.ghost, size: DsButtonSize.sm, onPressed: onSignIn),
                const SizedBox(width: DsSpace.s2),
              ],
              DsButton(label: 'Try now', size: DsButtonSize.sm, onPressed: onTryNow),
            ],
          ),
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(_NavDelegate old) => old.onTryNow != onTryNow || old.onSignIn != onSignIn;
}

/// A headline word in a cream brand pill with its icon.
WidgetSpan _pill(DsIcons icon, String word, TextStyle title) {
  final size = title.fontSize ?? DsFontSize.h1;
  return WidgetSpan(
    alignment: PlaceholderAlignment.middle,
    child: Container(
      margin: EdgeInsets.symmetric(horizontal: size * .06, vertical: size * .05),
      padding: EdgeInsets.fromLTRB(size * .24, size * .08, size * .34, size * .08),
      decoration: BoxDecoration(color: DsNeutral.n100, borderRadius: BorderRadius.circular(DsRadius.pill)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          DsIcon(icon, color: DsNeutral.n950, size: size * .8),
          SizedBox(width: size * .12),
          Text(word, style: title.copyWith(color: DsNeutral.n950, height: 1.1)),
        ],
      ),
    ),
  );
}

class _Hero extends StatelessWidget {
  const _Hero({required this.wide, required this.onTryNow, required this.onSignIn});
  final bool wide;
  final VoidCallback onTryNow, onSignIn;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    final title = wide ? DsText.display : DsText.h1.copyWith(fontSize: 40);
    final phoneWidth = MediaQuery.sizeOf(context).width < 480;
    return _Section(
      top: wide ? DsSpace.s16 : DsSpace.s10,
      bottom: DsSpace.s8,
      child: Column(
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: Semantics(
              header: true,
              child: Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(text: 'From '),
                    _pill(DsIcons.camera, 'photo', title),
                    const TextSpan(text: ' to verified '),
                    _pill(DsIcons.file, 'report', title),
                  ],
                ),
                textAlign: TextAlign.center,
                style: title.copyWith(color: c.textStrong, height: 1.2),
              ),
            ),
          ),
          const SizedBox(height: DsSpace.s5),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Text(
              'For inspectors and facility teams. Delokbase finds damage on buildings, structures and equipment '
              'from a photo, prices the repair and writes the report. You approve every step.',
              textAlign: TextAlign.center,
              style: DsText.bodyLg.copyWith(color: c.textMuted, fontWeight: FontWeight.w400, height: 1.55),
            ),
          ),
          const SizedBox(height: DsSpace.s8),
          if (phoneWidth)
            // Full-width buttons on a phone.
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DsButton(label: 'Try now', size: DsButtonSize.lg, block: true, onPressed: onTryNow),
                const SizedBox(height: DsSpace.s3),
                DsButton(
                  label: 'Sign in',
                  variant: DsButtonVariant.secondary,
                  size: DsButtonSize.lg,
                  block: true,
                  onPressed: onSignIn,
                ),
              ],
            )
          else
            Wrap(
              alignment: WrapAlignment.center,
              spacing: DsSpace.s3,
              runSpacing: DsSpace.s3,
              children: [
                DsButton(label: 'Try now', size: DsButtonSize.lg, onPressed: onTryNow),
                DsButton(
                  label: 'Sign in',
                  variant: DsButtonVariant.secondary,
                  size: DsButtonSize.lg,
                  onPressed: onSignIn,
                ),
              ],
            ),
          const SizedBox(height: DsSpace.s4),
          Text('Web, Android and iOS', style: DsText.small.copyWith(color: c.textSubtle)),
          SizedBox(height: wide ? DsSpace.s16 : DsSpace.s12),
          _HeroVisual(wide: wide),
        ],
      ),
    );
  }
}

/// Three phones with floating result cards.
class _HeroVisual extends StatelessWidget {
  const _HeroVisual({required this.wide});
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final phone = wide ? 300.0 : 236.0;
    return SizedBox(
      width: double.infinity,
      height: phone * 2.05 + DsSpace.s8,
      child: LayoutBuilder(builder: (context, box) => _stack(phone, box.maxWidth)),
    );
  }

  Widget _stack(double phone, double width) {
    // The first card sits just under the inspection title, over its address
    // line; the second overlaps the findings list by 40px.
    const card = 250.0;
    final edge = ((width - phone) / 2 - card + 40).clamp(0.0, double.infinity);
    final address = ((width - phone) / 2 - 40).clamp(0.0, double.infinity);
    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        if (wide) ...[
          Transform.translate(
            offset: Offset(-phone * 1.02, DsSpace.s10),
            child: Transform.rotate(
              angle: -.06,
              child: _Phone(shot: LandingShots.home, width: phone * .9, label: 'Home screen with inspection totals'),
            ),
          ),
          Transform.translate(
            offset: Offset(phone * 1.02, DsSpace.s10),
            child: Transform.rotate(
              angle: .06,
              child: _Phone(shot: LandingShots.estimate, width: phone * .9, label: 'Rate card with repair prices'),
            ),
          ),
        ],
        _Phone(shot: LandingShots.detect, width: phone, label: 'Inspection with spalling outlined on the photo'),
        Positioned(
          left: address,
          // The phone sits 16px down in its box; the address line starts just above 101%.
          top: DsSpace.s4 + phone * 1.005,
          child: const _FloatCard(
            icon: DsIcons.scan,
            color: DsAccent.orange,
            title: 'Spalling · moderate',
            sub: '0.45 m² · 95% confidence',
          ),
        ),
        Positioned(
          right: edge,
          top: phone * 1.7,
          child: const _FloatCard(
            icon: DsIcons.check,
            color: DsAccent.green,
            title: '4 damages found',
            sub: '3 photos · Gemini cloud',
          ),
        ),
      ],
    );
  }
}

/// A light phone keyboard, drawn to the phone's width.
class _Keyboard extends StatelessWidget {
  const _Keyboard({required this.width});
  final double width;

  static const _letters = ['qwertyuiop', 'asdfghjkl', 'zxcvbnm'];

  @override
  Widget build(BuildContext context) {
    final gap = width * .014;
    final keyH = width * .105;
    final label = DsText.body.copyWith(fontSize: width * .05, color: DsNeutral.n900, height: 1);
    Widget key(String text, {int flex = 2, bool dark = false, DsIcons? icon}) => Expanded(
      flex: flex,
      child: Container(
        height: keyH,
        margin: EdgeInsets.symmetric(horizontal: gap / 2),
        decoration: BoxDecoration(
          color: dark ? const Color(0xFFADB2BC) : DsNeutral.n0,
          borderRadius: BorderRadius.circular(width * .016),
          boxShadow: const [BoxShadow(color: Color(0x40000000), offset: Offset(0, 1))],
        ),
        alignment: Alignment.center,
        child: icon != null
            ? DsIcon(icon, color: DsNeutral.n900, size: width * .05)
            : Text(text, style: label.copyWith(fontSize: text.length > 1 ? width * .036 : null)),
      ),
    );
    Widget row(List<Widget> keys, {double inset = 0}) => Padding(
      padding: EdgeInsets.fromLTRB(inset, gap * 1.6, inset, 0),
      child: Row(children: keys),
    );
    return Container(
      color: const Color(0xFFD3D6DC),
      padding: EdgeInsets.fromLTRB(gap, 0, gap, width * .09),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          row([for (final ch in _letters[0].split('')) key(ch)]),
          row([for (final ch in _letters[1].split('')) key(ch)], inset: width * .045),
          row([
            key('', flex: 3, dark: true, icon: DsIcons.arrowUp),
            for (final ch in _letters[2].split('')) key(ch),
            key('', flex: 3, dark: true, icon: DsIcons.arrowLeft),
          ]),
          row([key('123', flex: 5, dark: true), key('space', flex: 10), key('return', flex: 5, dark: true)]),
        ],
      ),
    );
  }
}

/// A phone frame around one app screenshot.
class _Phone extends StatelessWidget {
  const _Phone({required this.shot, required this.width, required this.label, this.keyboard = false});
  final String shot;
  final double width;

  /// Shows the on-screen keyboard under the screenshot, as while typing.
  final bool keyboard;

  /// What the screenshot shows, for screen readers.
  final String label;

  // Where the chat screenshot (700 × 1516) has its welcome block and input bar.
  static const _shotAspect = 1516 / 700;
  static const _welcomeCentre = 710 / 1516;
  static const _inputTop = 1398 / 1516;

  Widget _image(BuildContext context, Alignment alignment, {String? label}) => Image.asset(
    shot,
    width: double.infinity,
    fit: BoxFit.cover,
    alignment: alignment,
    cacheWidth: (width * MediaQuery.devicePixelRatioOf(context)).ceil(),
    filterQuality: FilterQuality.medium,
    semanticLabel: label,
    excludeFromSemantics: label == null,
    errorBuilder: (_, _, _) => Center(child: DsLogoMark(size: width * .2)),
  );

  /// The chat as while typing: the welcome block centred in the space left
  /// above the keyboard, with the input bar right on top of it.
  Widget _typing(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final imageH = box.maxWidth * _shotAspect;
      final inputH = imageH * (1 - _inputTop);
      final viewH = box.maxHeight - inputH;
      final top = (_welcomeCentre * imageH - viewH / 2).clamp(0.0, imageH - viewH);
      final y = imageH > viewH ? top / (imageH - viewH) * 2 - 1 : 0.0;
      return Column(
        children: [
          Expanded(child: _image(context, Alignment(0, y), label: label)),
          SizedBox(height: inputH, child: _image(context, Alignment.bottomCenter)),
        ],
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    final radius = width * .14;
    final bezel = width * .035;
    return Container(
      width: width,
      height: width * 2.05,
      padding: EdgeInsets.all(bezel),
      decoration: BoxDecoration(
        color: DsNeutral.n950,
        borderRadius: BorderRadius.circular(radius),
        boxShadow: DsShadow.sh3,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius - bezel),
        child: ColoredBox(
          color: c.surface,
          child: Column(
            children: [
              Expanded(child: keyboard ? _typing(context) : _image(context, Alignment.topCenter, label: label)),
              if (keyboard) ExcludeSemantics(child: _Keyboard(width: width - bezel * 2)),
            ],
          ),
        ),
      ),
    );
  }
}

class _FloatCard extends StatelessWidget {
  const _FloatCard({required this.icon, required this.color, required this.title, required this.sub});
  final DsIcons icon;
  final Color color;
  final String title, sub;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Container(
      padding: const EdgeInsets.fromLTRB(DsSpace.s3, DsSpace.s3, DsSpace.s4, DsSpace.s3),
      decoration: BoxDecoration(
        color: c.bg,
        borderRadius: BorderRadius.circular(DsRadius.lg),
        border: Border.all(color: c.line),
        boxShadow: DsShadow.sh3,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: color.withValues(alpha: .16), shape: BoxShape.circle),
            child: Center(child: DsIcon(icon, color: color, size: 18)),
          ),
          const SizedBox(width: DsSpace.s3),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: DsText.bodyStrong.copyWith(color: c.textStrong, height: 1.3)),
              Text(sub, style: DsText.small.copyWith(color: c.textSubtle, height: 1.3)),
            ],
          ),
        ],
      ),
    );
  }
}

class _Steps extends StatelessWidget {
  const _Steps();

  static const _items = [
    (DsIcons.camera, 'Take photos', 'Up to 10 photos per inspection, from the phone or the browser.'),
    (DsIcons.sparkle, 'AI finds damage', 'On the device when it can, in the cloud when it must.'),
    (DsIcons.ruler, 'Review and measure', 'Approve each finding and measure its size.'),
    (DsIcons.file, 'Share the report', 'Cost estimate, repair plan and PDF in one place.'),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return _Section(
      top: DsSpace.s12,
      bottom: DsSpace.s8,
      child: Column(
        children: [
          _heading('How it works', DsText.h2.copyWith(color: c.textStrong), align: TextAlign.center),
          const SizedBox(height: DsSpace.s10),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1120),
            child: LayoutBuilder(
              builder: (context, box) {
                final cols = box.maxWidth >= 880 ? 4 : (box.maxWidth >= 560 ? 2 : 1);
                Widget card((DsIcons, String, String) s) => _FoldedCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      DsIcon(s.$1, color: c.textSubtle, size: 32),
                      const SizedBox(height: DsSpace.s4),
                      Text(s.$2, style: DsText.bodyLg.copyWith(color: c.textStrong)),
                      const SizedBox(height: DsSpace.s1),
                      Text(s.$3, style: DsText.body.copyWith(color: c.textMuted, height: 1.5)),
                    ],
                  ),
                );
                // One height per row: each row is as tall as its tallest card.
                return Column(
                  children: [
                    for (var i = 0; i < _items.length; i += cols) ...[
                      if (i > 0) const SizedBox(height: DsSpace.s6),
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var j = i; j < i + cols && j < _items.length; j++) ...[
                              if (j > i) const SizedBox(width: DsSpace.s6),
                              Expanded(child: card(_items[j])),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Outlined card with its top-right corner folded over, like a page.
class _FoldedCard extends StatelessWidget {
  const _FoldedCard({required this.child});
  final Widget child;

  static const fold = 20.0;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return CustomPaint(
      painter: _FoldPainter(line: c.line, fill: c.bg, flap: c.surface),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(DsSpace.s5, DsSpace.s5, DsSpace.s8, DsSpace.s5),
        child: SizedBox(width: double.infinity, child: child),
      ),
    );
  }
}

class _FoldPainter extends CustomPainter {
  _FoldPainter({required this.line, required this.fill, required this.flap});
  final Color line, fill, flap;

  @override
  void paint(Canvas canvas, Size size) {
    const f = _FoldedCard.fold, r = DsRadius.xs;
    final w = size.width, h = size.height;
    // Outline: rounded corners except the folded top-right one.
    final outline = Path()
      ..moveTo(r, 0)
      ..lineTo(w - f, 0)
      ..lineTo(w, f)
      ..lineTo(w, h - r)
      ..arcToPoint(Offset(w - r, h), radius: const Radius.circular(r))
      ..lineTo(r, h)
      ..arcToPoint(Offset(0, h - r), radius: const Radius.circular(r))
      ..lineTo(0, r)
      ..arcToPoint(const Offset(r, 0), radius: const Radius.circular(r))
      ..close();
    final flapPath = Path()
      ..moveTo(w - f, 0)
      ..lineTo(w - f, f)
      ..lineTo(w, f)
      ..close();
    final stroke = Paint()
      ..color = line
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawPath(outline, Paint()..color = fill);
    canvas.drawPath(outline, stroke);
    canvas.drawPath(flapPath, Paint()..color = flap);
    canvas.drawPath(flapPath, stroke);
  }

  @override
  bool shouldRepaint(_FoldPainter old) => old.line != line || old.fill != fill || old.flap != flap;
}

/// Text beside one screenshot; [flip] puts the screenshot on the left.
class _Feature extends StatelessWidget {
  const _Feature({
    required this.wide,
    required this.shot,
    required this.shotLabel,
    required this.icon,
    required this.tint,
    required this.tag,
    required this.title,
    required this.body,
    required this.points,
    this.flip = false,
    this.keyboard = false,
  });

  /// Shows the phone with its keyboard up (the chat).
  final bool keyboard;

  final bool wide, flip;
  final String shot, shotLabel, tag, title, body;
  final DsIcons icon;

  /// Colour of the section's tag icon.
  final Color tint;
  final List<String> points;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(color: tint.withValues(alpha: .16), shape: BoxShape.circle),
              child: Center(child: DsIcon(icon, color: tint, size: 18)),
            ),
            const SizedBox(width: DsSpace.s2),
            Text(tag, style: DsText.bodyStrong.copyWith(color: c.textStrong)),
          ],
        ),
        const SizedBox(height: DsSpace.s5),
        _heading(title, (wide ? DsText.h1 : DsText.h2).copyWith(color: c.textStrong)),
        const SizedBox(height: DsSpace.s4),
        Text(
          body,
          style: DsText.bodyLg.copyWith(color: c.textMuted, fontWeight: FontWeight.w400, height: 1.55),
        ),
        const SizedBox(height: DsSpace.s6),
        for (final p in points)
          Padding(
            padding: const EdgeInsets.only(bottom: DsSpace.s3),
            child: Row(
              children: [
                DsIcon(DsIcons.check, color: c.textStrong, size: 20),
                const SizedBox(width: DsSpace.s3),
                Expanded(
                  child: Text(p, style: _body.copyWith(color: c.text)),
                ),
              ],
            ),
          ),
      ],
    );
    final visual = Container(
      height: wide ? 600 : 500,
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(DsRadius.xl + 8)),
      alignment: Alignment.center,
      child: _Phone(shot: shot, width: wide ? 250 : 210, label: shotLabel, keyboard: keyboard),
    );
    return _Section(
      top: wide ? DsSpace.s12 : DsSpace.s10,
      bottom: wide ? DsSpace.s12 : DsSpace.s10,
      child: wide
          ? Row(
              children: [
                Expanded(
                  child: flip
                      ? visual
                      : Padding(
                          padding: const EdgeInsets.only(right: DsSpace.s16),
                          child: text,
                        ),
                ),
                if (flip) const SizedBox(width: DsSpace.s16),
                Expanded(child: flip ? text : visual),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                text,
                const SizedBox(height: DsSpace.s8),
                visual,
              ],
            ),
    );
  }
}

/// Five cards, each a small piece of the product UI above a short caption:
/// one tall card on the left and a 2 × 2 grid beside it (stacked on phones).
class _Bento extends StatelessWidget {
  const _Bento({required this.wide});
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    const gap = DsSpace.s6;
    const small = 320.0;
    const steps = _BentoCard(
      title: 'Simple',
      body: 'From the first photo to the PDF in four steps, whether it is your first inspection or your hundredth.',
      visual: _StepList(),
    );
    const private = _BentoCard(
      title: 'Private',
      body: 'Photos and reports stay in your account. Nothing is shared until you share it.',
      visual: _PrivatePill(),
    );
    const fast = _BentoCard(
      title: 'Fast',
      body: 'Findings in minutes, with every step of the upload and detection shown live.',
      visual: _Timeline(),
    );
    const hybrid = _BentoCard(
      title: 'Hybrid AI',
      body: 'Gemini Nano and Apple Foundation Models on the device first, Gemini in the cloud when needed.',
      visual: _Runtime(),
    );
    const grounded = _BentoCard(
      title: 'Grounded',
      body: 'Ask the finished report anything. Answers come only from that inspection.',
      visual: _ChatPreview(),
    );
    return _Section(
      top: DsSpace.s12,
      bottom: DsSpace.s8,
      child: Column(
        children: [
          _heading('Everything an inspection needs.', DsText.h2.copyWith(color: c.textStrong), align: TextAlign.center),
          const SizedBox(height: DsSpace.s10),
          if (wide)
            SizedBox(
              height: small * 2 + gap,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Expanded(child: steps),
                  const SizedBox(width: gap),
                  Expanded(
                    flex: 2,
                    child: Column(
                      children: [
                        Expanded(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: const [
                              Expanded(child: private),
                              SizedBox(width: gap),
                              Expanded(child: fast),
                            ],
                          ),
                        ),
                        const SizedBox(height: gap),
                        Expanded(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: const [
                              Expanded(child: hybrid),
                              SizedBox(width: gap),
                              Expanded(child: grounded),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (card, height) in [
                  (steps, 470.0),
                  (private, 160.0),
                  (fast, 180.0),
                  (hybrid, 160.0),
                  (grounded, 200.0),
                ]) ...[card.stacked(height), if (card != grounded) const SizedBox(height: DsSpace.s4)],
              ],
            ),
        ],
      ),
    );
  }
}

/// A bento card: the visual fills the top (clipped at the card's edges), the
/// caption sits at the bottom.
class _BentoCard extends StatelessWidget {
  const _BentoCard({required this.title, required this.body, required this.visual, this.visualHeight});
  final String title, body;
  final Widget visual;

  /// Fixed height of the visual (stacked on phones); null fills the space
  /// the caption leaves in a grid cell.
  final double? visualHeight;

  _BentoCard stacked(double height) => _BentoCard(title: title, body: body, visual: visual, visualHeight: height);

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Container(
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(DsRadius.lg)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (visualHeight case final h?)
            SizedBox(
              height: h,
              child: ExcludeSemantics(child: visual),
            )
          else
            Expanded(child: ExcludeSemantics(child: visual)),
          Padding(
            padding: const EdgeInsets.fromLTRB(DsSpace.s6, DsSpace.s5, DsSpace.s6, DsSpace.s6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: DsText.bodyLg.copyWith(color: c.textStrong)),
                const SizedBox(height: DsSpace.s2),
                Text(body, style: DsText.body.copyWith(color: c.textMuted, height: 1.5)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Dark list of the four steps, running off the card's right edge.
class _StepList extends StatelessWidget {
  const _StepList();

  static const _rows = [
    (DsIcons.camera, DsAccent.blue, 'Photo', 'Take up to 10 photos of one object.', '3 photos'),
    (DsIcons.scan, DsAccent.orange, 'Detect', 'AI outlines every defect it finds.', '4 found'),
    (DsIcons.ruler, DsAccent.green, 'Approve', 'Measure and confirm each finding.', '0.45 m²'),
    (DsIcons.file, DsAccent.pink, 'Report', 'Cost estimate, repair plan and PDF.', ''),
  ];

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.hardEdge,
    children: [
      // A dark panel running off the card's right and bottom edges.
      Positioned(
        left: DsSpace.s6,
        top: DsSpace.s6,
        right: -DsSpace.s10,
        bottom: -DsSpace.s6,
        child: Container(
          padding: const EdgeInsets.fromLTRB(DsSpace.s5, DsSpace.s5, DsSpace.s12, DsSpace.s10),
          decoration: BoxDecoration(color: DsNeutral.n950, borderRadius: BorderRadius.circular(DsRadius.xl)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Warehouse B2',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DsText.bodyStrong.copyWith(color: DsNeutral.n0),
                    ),
                  ),
                  const SizedBox(width: DsSpace.s2),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: DsSpace.s2, vertical: 3),
                    decoration: BoxDecoration(
                      color: DsAccent.blue.withValues(alpha: .2),
                      borderRadius: BorderRadius.circular(DsRadius.pill),
                    ),
                    child: Text(
                      'Step 4 of 4',
                      style: DsText.small.copyWith(color: DsAccent.blue, fontSize: DsFontSize.xs, height: 1.2),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: DsSpace.s4),
              for (final (i, r) in _rows.indexed) Expanded(child: _row(i, r)),
            ],
          ),
        ),
      ),
    ],
  );

  Widget _row(int i, (DsIcons, Color, String, String, String) r) {
    final last = i == _rows.length - 1;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: DsSpace.s3),
      decoration: last ? BoxDecoration(color: DsNeutral.n800, borderRadius: BorderRadius.circular(DsRadius.md)) : null,
      child: Row(
        children: [
          // Icon on a line that joins the steps.
          SizedBox(
            width: 40,
            child: Column(
              children: [
                Expanded(child: Container(width: 2, color: i == 0 ? Colors.transparent : DsNeutral.n700)),
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: r.$2, shape: BoxShape.circle),
                  child: Center(child: DsIcon(r.$1, color: DsNeutral.n0, size: 20)),
                ),
                Expanded(child: Container(width: 2, color: last ? Colors.transparent : DsNeutral.n700)),
              ],
            ),
          ),
          const SizedBox(width: DsSpace.s3),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(r.$3, style: DsText.bodyLg.copyWith(color: DsNeutral.n0, height: 1.3)),
                Text(
                  r.$4,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: DsText.body.copyWith(color: DsNeutral.n400, height: 1.4),
                ),
              ],
            ),
          ),
          const SizedBox(width: DsSpace.s3),
          if (last)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: DsSpace.s3, vertical: DsSpace.s1),
              decoration: BoxDecoration(color: DsNeutral.n0, borderRadius: BorderRadius.circular(DsRadius.pill)),
              child: Text('PDF', style: DsText.small.copyWith(color: DsNeutral.n950, height: 1.3)),
            )
          else
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(r.$5, style: DsText.small.copyWith(color: DsNeutral.n400)),
                const SizedBox(width: DsSpace.s2),
                const DsIcon(DsIcons.check, color: DsAccent.green, size: 16),
              ],
            ),
        ],
      ),
    );
  }
}

/// "Private by default" pill inside a soft ring.
class _PrivatePill extends StatelessWidget {
  const _PrivatePill();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(DsSpace.s6),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Container(
        padding: const EdgeInsets.all(DsSpace.s2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(DsRadius.pill),
          border: Border.all(color: DsAccent.blue.withValues(alpha: .35), width: 3),
        ),
        child: Container(
          padding: const EdgeInsets.fromLTRB(DsSpace.s4, DsSpace.s3, DsSpace.s5, DsSpace.s3),
          decoration: BoxDecoration(color: DsAccent.blue, borderRadius: BorderRadius.circular(DsRadius.pill)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const DsIcon(DsIcons.lock, color: DsNeutral.n0, size: 22),
              const SizedBox(width: DsSpace.s2),
              Text('Private by default', style: DsText.h3.copyWith(color: DsNeutral.n0, height: 1.1)),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The processing timeline from the app, mid-run.
class _Timeline extends StatelessWidget {
  const _Timeline();

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    Widget row(String label, String time, {bool done = false, bool now = false}) {
      final color = done || now ? DsAccent.blue : c.textSubtle;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: DsSpace.s2),
        child: Row(
          children: [
            Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: done ? DsAccent.blue : null,
                border: done ? null : Border.all(color: color, width: 2),
              ),
              child: done
                  ? const Center(child: DsIcon(DsIcons.check, color: DsNeutral.n0, size: 12))
                  : now
                  ? Center(
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: const BoxDecoration(color: DsAccent.blue, shape: BoxShape.circle),
                      ),
                    )
                  : null,
            ),
            const SizedBox(width: DsSpace.s3),
            Expanded(
              child: Text(
                label,
                style: DsText.body.copyWith(color: color, fontWeight: FontWeight.w500),
              ),
            ),
            Text(time, style: DsText.small.copyWith(color: c.textSubtle)),
          ],
        ),
      );
    }

    return Stack(
      children: [
        Positioned(
          left: DsSpace.s6,
          top: DsSpace.s6,
          right: -DsSpace.s10,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: DsSpace.s4, vertical: DsSpace.s2),
            decoration: BoxDecoration(
              color: c.bg,
              borderRadius: BorderRadius.circular(DsRadius.md),
              border: Border.all(color: c.line),
            ),
            child: Column(
              children: [
                row('Uploading photos', '21:10 · 3 of 3', done: true),
                row('Detecting damage', 'Photo 2 of 3', now: true),
                row('Completed', ''),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// On the device first, the cloud as the fallback.
class _Runtime extends StatelessWidget {
  const _Runtime();

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: DsSpace.s6),
        padding: const EdgeInsets.fromLTRB(DsSpace.s5, DsSpace.s4, DsSpace.s4, DsSpace.s4),
        decoration: BoxDecoration(
          color: c.bg,
          borderRadius: BorderRadius.circular(DsRadius.md),
          border: Border.all(color: c.line),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('On device', style: DsText.h3.copyWith(color: c.textStrong)),
                  const SizedBox(height: DsSpace.s1),
                  Text('Gemini Nano · Apple FM', style: DsText.body.copyWith(color: c.textSubtle)),
                ],
              ),
            ),
            const SizedBox(width: DsSpace.s4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: DsSpace.s2, vertical: DsSpace.s2),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(DsRadius.pill),
                border: Border.all(color: c.line),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const DsIcon(DsIcons.cpu, color: DsAccent.blue, size: 18),
                  const SizedBox(height: DsSpace.s2),
                  DsIcon(DsIcons.cloud, color: c.textSubtle, size: 18),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One question and its answer from the report chat.
class _ChatPreview extends StatelessWidget {
  const _ChatPreview();

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    Widget bubble(String text, {required bool mine}) => Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 260),
        padding: const EdgeInsets.symmetric(horizontal: DsSpace.s4, vertical: DsSpace.s3),
        decoration: BoxDecoration(
          color: mine ? DsAccent.blue : c.bg,
          border: mine ? null : Border.all(color: c.line),
          borderRadius: BorderRadius.circular(DsRadius.lg),
        ),
        child: Text(text, style: DsText.body.copyWith(color: mine ? DsNeutral.n0 : c.text, height: 1.4)),
      ),
    );
    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(DsSpace.s6, DsSpace.s8, DsSpace.s6, DsSpace.s4),
      child: Column(
        children: [
          bubble('What should be fixed first?', mine: true),
          const SizedBox(height: DsSpace.s2),
          bubble('The spalled area on photo 2: the reinforcement is exposed.', mine: false),
        ],
      ),
    );
  }
}

/// How the AI runs, as a flow chart: every task goes through Firebase AI
/// Logic, which picks an on-device model or falls back to Gemini in the
/// cloud (per the app's README).
class _AiLogic extends StatelessWidget {
  const _AiLogic();

  static const _gap = DsSpace.s5;

  /// Path colours: each runtime keeps one colour from its curve to its card.
  static const _deviceTint = DsAccent.green;
  static const _cloudTint = DsAccent.orange;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    const task = _FlowStep(
      icon: DsIcons.camera,
      title: 'AI task',
      body: 'Detect damage, write the repair plan, answer the chat.',
    );
    const hub = _FlowHub();
    const device = _FlowBranch(
      icon: DsIcons.cpu,
      tint: _deviceTint,
      when: 'If the device has a model',
      title: 'On device',
      rows: [('Web (Chrome)', 'Gemini Nano'), ('Android', 'Gemini Nano'), ('iOS', 'Apple Foundation Models')],
    );
    const cloud = _FlowBranch(
      icon: DsIcons.cloud,
      tint: _cloudTint,
      when: 'Otherwise, and for photos on iOS',
      title: 'Gemini in the cloud',
      rows: [('Every platform', 'Gemini')],
    );
    const result = _FlowStep(icon: DsIcons.check, title: 'Result', body: 'Saved with the runtime that produced it.');
    return _Section(
      top: DsSpace.s12,
      bottom: DsSpace.s8,
      child: Column(
        children: [
          _heading(
            'On the device first, the cloud when needed.',
            DsText.h2.copyWith(color: c.textStrong),
            align: TextAlign.center,
          ),
          const SizedBox(height: DsSpace.s3),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Text(
              'Every AI task goes through Firebase AI Logic hybrid inference: an on-device model where the platform has '
              'one, Gemini in the cloud otherwise.',
              textAlign: TextAlign.center,
              style: _body.copyWith(color: c.textMuted),
            ),
          ),
          const SizedBox(height: DsSpace.s12),
          LayoutBuilder(
            builder: (context, box) {
              if (box.maxWidth < 880) {
                // Phones and tablets: top to bottom, the two runtimes stacked.
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    task,
                    const _Curve.down(),
                    hub,
                    const _Curve.down(),
                    device,
                    const _OrDivider(),
                    cloud,
                    const _Curve.down(),
                    result,
                  ],
                );
              }
              // Wide: left to right; the hub forks into the two runtimes and
              // they join again at the result.
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Expanded(flex: 3, child: Center(child: task)),
                    const _Curve.right(),
                    const Expanded(flex: 3, child: Center(child: hub)),
                    const _Curve.fork(gap: _gap, top: _deviceTint, bottom: _cloudTint),
                    Expanded(
                      flex: 5,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: const [
                          Expanded(child: Center(child: device)),
                          SizedBox(height: _gap),
                          Expanded(child: Center(child: cloud)),
                        ],
                      ),
                    ),
                    const _Curve.merge(gap: _gap, top: _deviceTint, bottom: _cloudTint),
                    const Expanded(flex: 3, child: Center(child: result)),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// An open step (no box): icon, title, one line of copy.
class _FlowStep extends StatelessWidget {
  const _FlowStep({required this.icon, required this.title, required this.body});
  final DsIcons icon;
  final String title, body;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: c.surface,
            shape: BoxShape.circle,
            border: Border.all(color: c.line),
          ),
          child: Center(child: DsIcon(icon, color: c.textStrong, size: 20)),
        ),
        const SizedBox(height: DsSpace.s3),
        Text(title, style: DsText.bodyLg.copyWith(color: c.textStrong)),
        const SizedBox(height: DsSpace.s1),
        Text(body, style: _body.copyWith(color: c.textMuted)),
      ],
    );
  }
}

/// The one emphasised step: Firebase AI Logic, in ink.
class _FlowHub extends StatelessWidget {
  const _FlowHub();

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(DsSpace.s5),
      decoration: BoxDecoration(color: c.primary, borderRadius: BorderRadius.circular(DsRadius.xl)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: c.onPrimary.withValues(alpha: .12), shape: BoxShape.circle),
            child: Center(child: DsIcon(DsIcons.sparkle, color: c.onPrimary, size: 20)),
          ),
          const SizedBox(height: DsSpace.s3),
          Text('Firebase AI Logic', style: DsText.bodyLg.copyWith(color: c.onPrimary)),
          const SizedBox(height: DsSpace.s1),
          Text('Hybrid inference picks the runtime.', style: _body.copyWith(color: c.onPrimary.withValues(alpha: .7))),
        ],
      ),
    );
  }
}

/// One runtime: when it applies, then platform → model rows.
class _FlowBranch extends StatelessWidget {
  const _FlowBranch({
    required this.icon,
    required this.tint,
    required this.when,
    required this.title,
    required this.rows,
  });
  final DsIcons icon;
  final Color tint;
  final String when, title;
  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(DsSpace.s5),
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(DsRadius.xl)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              DsIcon(icon, color: tint, size: 20),
              const SizedBox(width: DsSpace.s2),
              Expanded(
                child: Text(title, style: DsText.bodyLg.copyWith(color: c.textStrong)),
              ),
            ],
          ),
          const SizedBox(height: DsSpace.s1),
          Text(when, style: DsText.small.copyWith(color: c.textSubtle)),
          const SizedBox(height: DsSpace.s3),
          for (final (i, r) in rows.indexed)
            Container(
              padding: const EdgeInsets.symmetric(vertical: DsSpace.s2),
              decoration: BoxDecoration(
                border: i == 0 ? null : Border(top: BorderSide(color: c.line)),
              ),
              child: Row(
                children: [
                  Text(r.$1, style: _body.copyWith(color: c.textMuted)),
                  const SizedBox(width: DsSpace.s3),
                  Expanded(
                    child: Text(
                      r.$2,
                      textAlign: TextAlign.end,
                      style: _body.copyWith(color: c.textStrong, fontWeight: FontWeight.w500),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

enum _CurveKind { right, down, fork, merge }

/// A curved connector between flow chart steps, ending in an arrowhead.
class _Curve extends StatelessWidget {
  const _Curve.right() : kind = _CurveKind.right, gap = 0, top = null, bottom = null;
  const _Curve.down() : kind = _CurveKind.down, gap = 0, top = null, bottom = null;

  /// One line in from the left that curves out to the centres of two boxes
  /// stacked with [gap] between them.
  const _Curve.fork({required this.gap, this.top, this.bottom}) : kind = _CurveKind.fork;

  /// The two lines curving back into one.
  const _Curve.merge({required this.gap, this.top, this.bottom}) : kind = _CurveKind.merge;

  final _CurveKind kind;
  final double gap;
  final Color? top, bottom;

  @override
  Widget build(BuildContext context) {
    final ink = context.ds.textSubtle;
    final painter = _CurvePainter(kind: kind, gap: gap, ink: ink, top: top ?? ink, bottom: bottom ?? ink);
    return switch (kind) {
      _CurveKind.down => SizedBox(
        height: DsSpace.s10,
        child: CustomPaint(painter: painter),
      ),
      _CurveKind.right => SizedBox(
        width: DsSpace.s12,
        child: CustomPaint(painter: painter),
      ),
      _ => SizedBox(
        width: DsSpace.s16,
        child: CustomPaint(painter: painter),
      ),
    };
  }
}

class _CurvePainter extends CustomPainter {
  _CurvePainter({required this.kind, required this.gap, required this.ink, required this.top, required this.bottom});
  final _CurveKind kind;
  final double gap;
  final Color ink, top, bottom;

  static const _head = 7.0;

  Paint _stroke(Color c) => Paint()
    ..color = c
    ..strokeWidth = 1.75
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;

  /// An S-curve from [a] to [b], leaving and arriving horizontally.
  Path _horizontal(Offset a, Offset b) {
    final mx = (a.dx + b.dx) / 2;
    return Path()
      ..moveTo(a.dx, a.dy)
      ..cubicTo(mx, a.dy, mx, b.dy, b.dx, b.dy);
  }

  void _arrowRight(Canvas canvas, Offset tip, Color c) => canvas.drawPath(
    Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(tip.dx - _head, tip.dy - _head * .6)
      ..quadraticBezierTo(tip.dx - _head * .7, tip.dy, tip.dx - _head, tip.dy + _head * .6)
      ..close(),
    Paint()..color = c,
  );

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height, mid = h / 2;
    // Centres of two boxes stacked in the full height with [gap] between.
    final upper = (h - gap) / 4, lower = h - (h - gap) / 4;
    const inset = 4.0;
    switch (kind) {
      case _CurveKind.right:
        canvas.drawLine(Offset(inset, mid), Offset(w - inset - _head + 1, mid), _stroke(ink));
        _arrowRight(canvas, Offset(w - inset, mid), ink);
      case _CurveKind.down:
        final x = w / 2;
        canvas.drawLine(Offset(x, inset), Offset(x, h - inset - _head + 1), _stroke(ink));
        canvas.drawPath(
          Path()
            ..moveTo(x, h - inset)
            ..lineTo(x - _head * .6, h - inset - _head)
            ..quadraticBezierTo(x, h - inset - _head * .7, x + _head * .6, h - inset - _head)
            ..close(),
          Paint()..color = ink,
        );
      case _CurveKind.fork:
        for (final (y, color) in [(upper, top), (lower, bottom)]) {
          canvas.drawPath(_horizontal(Offset(inset, mid), Offset(w - inset - _head + 1, y)), _stroke(color));
          _arrowRight(canvas, Offset(w - inset, y), color);
        }
      case _CurveKind.merge:
        for (final (y, color) in [(upper, top), (lower, bottom)]) {
          canvas.drawPath(_horizontal(Offset(inset, y), Offset(w - inset - _head + 1, mid)), _stroke(color));
        }
        _arrowRight(canvas, Offset(w - inset, mid), ink);
    }
  }

  @override
  bool shouldRepaint(_CurvePainter old) =>
      old.kind != kind || old.gap != gap || old.ink != ink || old.top != top || old.bottom != bottom;
}

/// "or" between the two runtimes when they are stacked.
class _OrDivider extends StatelessWidget {
  const _OrDivider();

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: DsSpace.s3),
      child: Row(
        children: [
          Expanded(child: Divider(color: c.line, height: 1)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: DsSpace.s3),
            child: Text('or', style: DsText.small.copyWith(color: c.textSubtle)),
          ),
          Expanded(child: Divider(color: c.line, height: 1)),
        ],
      ),
    );
  }
}

class _FinalCta extends StatelessWidget {
  const _FinalCta({required this.onTryNow});
  final VoidCallback onTryNow;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return _Section(
      top: DsSpace.s8,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: DsSpace.s6, vertical: DsSpace.s16),
        decoration: BoxDecoration(color: c.primary, borderRadius: BorderRadius.circular(DsRadius.xl + 8)),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            const DsLogoMark(size: 56),
            const SizedBox(height: DsSpace.s6),
            _heading(
              'Your next inspection, done today.',
              DsText.h1.copyWith(color: c.onPrimary),
              align: TextAlign.center,
            ),
            const SizedBox(height: DsSpace.s3),
            Text(
              'Create an account and run your first inspection in the browser.',
              textAlign: TextAlign.center,
              style: DsText.bodyLg.copyWith(color: c.onPrimary.withValues(alpha: .7), fontWeight: FontWeight.w400),
            ),
            const SizedBox(height: DsSpace.s8),
            Theme(
              // Inverted button on the dark band.
              data: Theme.of(context).copyWith(
                extensions: [c.copyWith(primary: c.onPrimary, onPrimary: c.primary)],
              ),
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: DsSpace.s3,
                runSpacing: DsSpace.s3,
                children: [
                  DsButton(label: 'Try now', size: DsButtonSize.lg, onPressed: onTryNow),
                  DsButton(
                    label: 'View on GitHub',
                    icon: DsIcons.github,
                    variant: DsButtonVariant.secondary,
                    size: DsButtonSize.lg,
                    onPressed: () => openUrl(_githubUrl),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer();

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return _Section(
      top: 0,
      bottom: DsSpace.s10,
      child: Column(
        children: [
          Divider(color: c.line, height: 1),
          const SizedBox(height: DsSpace.s6),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: DsSpace.s4,
            runSpacing: DsSpace.s3,
            children: [
              const DsLogo(size: 22),
              Text(
                '© ${DateTime.now().year} Delokbase. Automated findings must be verified by an authorized inspector.',
                style: DsText.small.copyWith(color: c.textSubtle),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
