import 'package:hugeicons/hugeicons.dart';
import 'package:material_ui/material_ui.dart';

/// App icon set, drawn with Hugeicons (stroke rounded).
///
/// Screens use these semantic names, never Hugeicons directly, so swapping
/// a glyph is a one-line change here. Sizes follow the brandkit: 16 (sm) and
/// 20 (default), 2px stroke with round caps and joins.
enum DsIcons {
  send(HugeIcons.strokeRoundedSent),
  receive(HugeIcons.strokeRoundedArrowDown02),
  plus(HugeIcons.strokeRoundedAdd01),
  scan(HugeIcons.strokeRoundedScan),
  copy(HugeIcons.strokeRoundedCopy01),
  search(HugeIcons.strokeRoundedSearch01),
  bell(HugeIcons.strokeRoundedNotification01),
  shield(HugeIcons.strokeRoundedSecurityCheck),
  eye(HugeIcons.strokeRoundedView),
  trash(HugeIcons.strokeRoundedDelete02),
  check(HugeIcons.strokeRoundedTick02),
  close(HugeIcons.strokeRoundedCancel01),

  // Pipeline steps (docs/architecture.html).
  camera(HugeIcons.strokeRoundedCamera01),
  image(HugeIcons.strokeRoundedImage01),
  timer(HugeIcons.strokeRoundedTimer01),
  upload(HugeIcons.strokeRoundedUpload01),
  list(HugeIcons.strokeRoundedLeftToRightListNumber),
  book(HugeIcons.strokeRoundedBook02),
  ruler(HugeIcons.strokeRoundedRuler),
  calculator(HugeIcons.strokeRoundedCalculator),
  file(HugeIcons.strokeRoundedFile01),
  share(HugeIcons.strokeRoundedShare01),
  sparkle(HugeIcons.strokeRoundedSparkles),
  cube(HugeIcons.strokeRoundedCube),
  arrowLeft(HugeIcons.strokeRoundedArrowLeft02),
  arrowUp(HugeIcons.strokeRoundedArrowUp02),
  github(HugeIcons.strokeRoundedGithub),
  chevronRight(HugeIcons.strokeRoundedArrowRight01),
  refresh(HugeIcons.strokeRoundedRefresh),
  alert(HugeIcons.strokeRoundedAlert02),
  sun(HugeIcons.strokeRoundedSun03),
  moon(HugeIcons.strokeRoundedMoon02),
  undo(HugeIcons.strokeRoundedUndo),
  cpu(HugeIcons.strokeRoundedCpu),
  cloud(HugeIcons.strokeRoundedCloud),

  // Inspection details.
  calendar(HugeIcons.strokeRoundedCalendar03),
  clock(HugeIcons.strokeRoundedClock01),
  user(HugeIcons.strokeRoundedUserCircle),
  location(HugeIcons.strokeRoundedLocation01),
  coins(HugeIcons.strokeRoundedCoins01),
  percent(HugeIcons.strokeRoundedPercentCircle),

  // Weather.
  sunny(HugeIcons.strokeRoundedSun03),
  partlyCloudy(HugeIcons.strokeRoundedSunCloud02),
  cloudy(HugeIcons.strokeRoundedCloud),
  rainy(HugeIcons.strokeRoundedCloudMidRain),
  thunderstorm(HugeIcons.strokeRoundedCloudAngledZap),
  windy(HugeIcons.strokeRoundedFastWind),
  foggy(HugeIcons.strokeRoundedCloudFog),

  // Report chat.
  chat(HugeIcons.strokeRoundedBubbleChat),
  aiChat(HugeIcons.strokeRoundedAiChat02),

  // Account.
  mail(HugeIcons.strokeRoundedMail01),
  lock(HugeIcons.strokeRoundedSquareLock02),
  eyeOff(HugeIcons.strokeRoundedViewOffSlash),
  google(HugeIcons.strokeRoundedGoogle),
  login(HugeIcons.strokeRoundedLogin03),
  logout(HugeIcons.strokeRoundedLogout03),

  // Editing.
  edit(HugeIcons.strokeRoundedPencilEdit02),
  tag(HugeIcons.strokeRoundedTag01),
  addArea(HugeIcons.strokeRoundedAddSquare);

  const DsIcons(this.data);
  final List<List<dynamic>> data;
}

class DsIcon extends StatelessWidget {
  const DsIcon(
    this.icon, {
    super.key,
    this.size = 20,
    this.color,
    this.strokeWidth = 2,
  });

  /// Small variant (16px) with a slightly heavier stroke, like `.ic-sm`.
  const DsIcon.sm(this.icon, {super.key, this.color})
    : size = 16,
      strokeWidth = 2.2;

  final DsIcons icon;
  final double size;
  final Color? color;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    if (icon == DsIcons.google) {
      return SizedBox.square(
        dimension: size,
        child: const CustomPaint(painter: _GoogleLogoPainter()),
      );
    }
    final c =
        color ??
        IconTheme.of(context).color ??
        DefaultTextStyle.of(context).style.color!;
    return HugeIcon(
      icon: icon.data,
      color: c,
      size: size,
      strokeWidth: strokeWidth,
    );
  }
}

class _GoogleLogoPainter extends CustomPainter {
  const _GoogleLogoPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);

    final blue = Path()
      ..moveTo(22.56, 12.25)
      ..cubicTo(22.56, 11.47, 22.49, 10.72, 22.36, 10.0)
      ..lineTo(12.0, 10.0)
      ..lineTo(12.0, 14.26)
      ..lineTo(17.92, 14.26)
      ..cubicTo(17.66, 15.63, 16.88, 16.79, 15.71, 17.57)
      ..lineTo(15.71, 20.34)
      ..lineTo(19.28, 20.34)
      ..cubicTo(21.36, 18.42, 22.56, 15.60, 22.56, 12.25)
      ..close();

    final green = Path()
      ..moveTo(12.0, 23.0)
      ..cubicTo(14.97, 23.0, 17.46, 22.02, 19.28, 20.34)
      ..lineTo(15.71, 17.57)
      ..cubicTo(14.73, 18.23, 13.48, 18.63, 12.0, 18.63)
      ..cubicTo(9.14, 18.63, 6.71, 16.70, 5.84, 14.10)
      ..lineTo(2.18, 14.10)
      ..lineTo(2.18, 16.94)
      ..cubicTo(3.99, 20.53, 7.7, 23.0, 12.0, 23.0)
      ..close();

    final yellow = Path()
      ..moveTo(5.84, 14.09)
      ..cubicTo(5.62, 13.43, 5.49, 12.73, 5.49, 12.0)
      ..cubicTo(5.49, 11.27, 5.62, 10.57, 5.84, 9.91)
      ..lineTo(5.84, 7.07)
      ..lineTo(2.18, 7.07)
      ..cubicTo(1.43, 8.55, 1.0, 10.22, 1.0, 12.0)
      ..cubicTo(1.0, 13.78, 1.43, 15.45, 2.18, 16.93)
      ..lineTo(5.03, 14.71)
      ..lineTo(5.84, 14.09)
      ..close();

    final red = Path()
      ..moveTo(12.0, 5.38)
      ..cubicTo(13.62, 5.38, 15.06, 5.94, 16.21, 7.02)
      ..lineTo(19.36, 3.87)
      ..cubicTo(17.45, 2.09, 14.97, 1.0, 12.0, 1.0)
      ..cubicTo(7.7, 1.0, 3.99, 3.47, 2.18, 7.07)
      ..lineTo(5.84, 9.91)
      ..cubicTo(6.71, 7.31, 9.14, 5.38, 12.0, 5.38)
      ..close();

    canvas.drawPath(blue, Paint()..color = const Color(0xFF4285F4));
    canvas.drawPath(green, Paint()..color = const Color(0xFF34A853));
    canvas.drawPath(yellow, Paint()..color = const Color(0xFFFBBC05));
    canvas.drawPath(red, Paint()..color = const Color(0xFFEA4335));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
