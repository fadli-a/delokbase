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
  const DsIcon(this.icon, {super.key, this.size = 20, this.color, this.strokeWidth = 2});

  /// Small variant (16px) with a slightly heavier stroke, like `.ic-sm`.
  const DsIcon.sm(this.icon, {super.key, this.color}) : size = 16, strokeWidth = 2.2;

  final DsIcons icon;
  final double size;
  final Color? color;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    final c = color ?? IconTheme.of(context).color ?? DefaultTextStyle.of(context).style.color!;
    return HugeIcon(icon: icon.data, color: c, size: size, strokeWidth: strokeWidth);
  }
}
