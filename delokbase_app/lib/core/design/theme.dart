import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// Text styles from the brandkit type scale. Inter for all text; headings
/// weight 500 at −2% tracking, labels in JetBrains Mono.
abstract final class DsText {
  /// Set to false in tests so no font is fetched over the network.
  static bool useGoogleFonts = true;

  static TextStyle _inter(double size, FontWeight w, double trackingEm) {
    final base = TextStyle(
      fontSize: size,
      fontWeight: w,
      letterSpacing: size * trackingEm,
      height: size >= DsFontSize.h3 ? 1.15 : 1.5,
    );
    return useGoogleFonts ? GoogleFonts.inter(textStyle: base) : base;
  }

  static TextStyle display = _inter(DsFontSize.display, FontWeight.w500, -.02);
  static TextStyle h1 = _inter(DsFontSize.h1, FontWeight.w500, -.02);
  static TextStyle h2 = _inter(DsFontSize.h2, FontWeight.w500, -.02);
  static TextStyle h3 = _inter(DsFontSize.h3, FontWeight.w600, -.01);
  static TextStyle bodyLg = _inter(DsFontSize.lg, FontWeight.w500, -.013);
  static TextStyle body = _inter(DsFontSize.md, FontWeight.w400, 0);
  static TextStyle bodyStrong = _inter(DsFontSize.md, FontWeight.w600, 0);
  static TextStyle small = _inter(DsFontSize.sm, FontWeight.w500, 0);
  static TextStyle caption = _inter(DsFontSize.xs, FontWeight.w600, .08);

  static TextStyle mono({double size = 12, FontWeight w = FontWeight.w400}) {
    final base = TextStyle(fontSize: size, fontWeight: w, height: 1.4);
    return useGoogleFonts ? GoogleFonts.jetBrainsMono(textStyle: base) : base.copyWith(fontFamily: 'monospace');
  }

  /// Rebuild the cached styles (after toggling [useGoogleFonts]).
  static void reset() {
    display = _inter(DsFontSize.display, FontWeight.w500, -.02);
    h1 = _inter(DsFontSize.h1, FontWeight.w500, -.02);
    h2 = _inter(DsFontSize.h2, FontWeight.w500, -.02);
    h3 = _inter(DsFontSize.h3, FontWeight.w600, -.01);
    bodyLg = _inter(DsFontSize.lg, FontWeight.w500, -.013);
    body = _inter(DsFontSize.md, FontWeight.w400, 0);
    bodyStrong = _inter(DsFontSize.md, FontWeight.w600, 0);
    small = _inter(DsFontSize.sm, FontWeight.w500, 0);
    caption = _inter(DsFontSize.xs, FontWeight.w600, .08);
  }
}

abstract final class DsTheme {
  static ThemeData light() => _build(Brightness.light, DsColors.light);
  static ThemeData dark() => _build(Brightness.dark, DsColors.dark);

  static ThemeData _build(Brightness b, DsColors c) {
    final scheme = ColorScheme(
      brightness: b,
      primary: c.primary,
      onPrimary: c.onPrimary,
      secondary: c.surface,
      onSecondary: c.textStrong,
      error: c.danger,
      onError: DsNeutral.n0,
      surface: c.bg,
      onSurface: c.text,
      surfaceContainerLowest: c.bg,
      surfaceContainerLow: c.surface,
      surfaceContainer: c.surface,
      surfaceContainerHigh: c.surface2,
      surfaceContainerHighest: c.surface2,
      outline: c.line,
      outlineVariant: c.line,
    );
    final text = TextTheme(
      displayLarge: DsText.display,
      headlineLarge: DsText.h1,
      headlineMedium: DsText.h2,
      titleLarge: DsText.h3,
      titleMedium: DsText.bodyLg,
      bodyLarge: DsText.bodyLg,
      bodyMedium: DsText.body,
      bodySmall: DsText.small,
      labelLarge: DsText.bodyStrong,
      labelSmall: DsText.caption,
    ).apply(bodyColor: c.textMuted, displayColor: c.textStrong);

    return ThemeData(
      useMaterial3: true,
      brightness: b,
      colorScheme: scheme,
      scaffoldBackgroundColor: c.bg,
      textTheme: text,
      fontFamily: DsText.body.fontFamily,
      extensions: [c],
      dividerTheme: DividerThemeData(color: c.line, thickness: 1, space: 1),
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      appBarTheme: AppBarTheme(
        backgroundColor: c.bg,
        foregroundColor: c.textStrong,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: DsText.bodyStrong.copyWith(color: c.textStrong),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: c.textStrong, circularTrackColor: c.line),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.bg,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: c.bg,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(DsRadius.xl))),
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: c.bg,
        surfaceTintColor: Colors.transparent,
        headerBackgroundColor: c.bg,
        headerForegroundColor: c.textStrong,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(DsRadius.xl)),
        todayBorder: BorderSide(color: c.textStrong),
        dayShape: const WidgetStatePropertyAll(CircleBorder()),
      ),
      timePickerTheme: TimePickerThemeData(
        backgroundColor: c.bg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(DsRadius.xl)),
        hourMinuteShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(DsRadius.md)),
        dayPeriodShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(DsRadius.md)),
        dialBackgroundColor: c.surface,
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
    );
  }
}
