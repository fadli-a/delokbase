/// Design tokens from docs/brandkit.html (v1.0 · Atomic Design).
///
/// Every color, size, radius, shadow and duration used by the UI comes from
/// here. Don't scatter literal values through widgets: add a token instead.
library;

import 'package:material_ui/material_ui.dart';

/// Neutral scale `--n-0 … --n-950` (warm neutrals).
abstract final class DsNeutral {
  static const n0 = Color(0xFFFFFFFF);
  static const n50 = Color(0xFFF6F4EF);
  static const n100 = Color(0xFFEFECE5);
  static const n200 = Color(0xFFE7E4DD);
  static const n300 = Color(0xFFD3CFC6);
  static const n400 = Color(0xFFA9A59D);
  static const n500 = Color(0xFF8A8884);
  static const n600 = Color(0xFF5E5C59);
  static const n700 = Color(0xFF474645);
  static const n800 = Color(0xFF343433);
  static const n900 = Color(0xFF171717);
  static const n950 = Color(0xFF121212);
}

/// Accent colors. Use sparingly: icons, illustrations and status.
abstract final class DsAccent {
  static const blue = Color(0xFF4AA3FF);
  static const green = Color(0xFF2FC26B);
  static const orange = Color(0xFFFF7A2F);
  static const yellow = Color(0xFFFFC53D);
  static const red = Color(0xFFFF4D4D);
  static const purple = Color(0xFF8C6BFF);
  static const pink = Color(0xFFFF6FB5);

  /// Readable text on a yellow-tinted badge (`.badge-warning`).
  static const yellowInk = Color(0xFFB07800);
}

/// Semantic palette (`--bg`, `--surface`, `--primary` …) for one brightness.
@immutable
class DsColors extends ThemeExtension<DsColors> {
  const DsColors({
    required this.bg,
    required this.surface,
    required this.surface2,
    required this.line,
    required this.textStrong,
    required this.text,
    required this.textMuted,
    required this.textSubtle,
    required this.primary,
    required this.onPrimary,
    this.success = DsAccent.green,
    this.warning = DsAccent.yellow,
    this.danger = DsAccent.red,
    this.info = DsAccent.blue,
  });

  static const light = DsColors(
    bg: DsNeutral.n0,
    surface: DsNeutral.n50,
    surface2: DsNeutral.n100,
    line: DsNeutral.n200,
    textStrong: DsNeutral.n950,
    text: DsNeutral.n800,
    textMuted: DsNeutral.n700,
    textSubtle: DsNeutral.n500,
    primary: DsNeutral.n900,
    onPrimary: DsNeutral.n0,
  );

  static const dark = DsColors(
    bg: Color(0xFF0F0F0E),
    surface: Color(0xFF1A1917),
    surface2: Color(0xFF23221F),
    line: Color(0xFF2C2B28),
    textStrong: Color(0xFFF5F4F0),
    text: Color(0xFFE6E4DE),
    textMuted: Color(0xFFB4B1AA),
    textSubtle: Color(0xFF7D7A74),
    primary: Color(0xFFF5F4F0),
    onPrimary: Color(0xFF121212),
  );

  final Color bg, surface, surface2, line;
  final Color textStrong, text, textMuted, textSubtle;
  final Color primary, onPrimary;
  final Color success, warning, danger, info;

  @override
  DsColors copyWith({
    Color? bg,
    Color? surface,
    Color? surface2,
    Color? line,
    Color? textStrong,
    Color? text,
    Color? textMuted,
    Color? textSubtle,
    Color? primary,
    Color? onPrimary,
  }) => DsColors(
    bg: bg ?? this.bg,
    surface: surface ?? this.surface,
    surface2: surface2 ?? this.surface2,
    line: line ?? this.line,
    textStrong: textStrong ?? this.textStrong,
    text: text ?? this.text,
    textMuted: textMuted ?? this.textMuted,
    textSubtle: textSubtle ?? this.textSubtle,
    primary: primary ?? this.primary,
    onPrimary: onPrimary ?? this.onPrimary,
  );

  @override
  DsColors lerp(DsColors? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return DsColors(
      bg: l(bg, other.bg),
      surface: l(surface, other.surface),
      surface2: l(surface2, other.surface2),
      line: l(line, other.line),
      textStrong: l(textStrong, other.textStrong),
      text: l(text, other.text),
      textMuted: l(textMuted, other.textMuted),
      textSubtle: l(textSubtle, other.textSubtle),
      primary: l(primary, other.primary),
      onPrimary: l(onPrimary, other.onPrimary),
    );
  }
}

/// Type scale `--fs-*`.
abstract final class DsFontSize {
  static const display = 68.0;
  static const h1 = 44.0;
  static const h2 = 32.0;
  static const h3 = 22.0;
  static const lg = 17.0;
  static const md = 15.0;
  static const sm = 13.0;
  static const xs = 12.0;
}

/// Spacing on a 4pt grid `--s-*`.
abstract final class DsSpace {
  static const s1 = 4.0;
  static const s2 = 8.0;
  static const s3 = 12.0;
  static const s4 = 16.0;
  static const s5 = 20.0;
  static const s6 = 24.0;
  static const s8 = 32.0;
  static const s10 = 40.0;
  static const s12 = 48.0;
  static const s16 = 64.0;
}

/// Radius `--r-*`. Buttons are always pills; cards use lg/xl.
abstract final class DsRadius {
  static const xs = 6.0;
  static const sm = 10.0;
  static const md = 14.0;
  static const lg = 20.0;
  static const xl = 28.0;
  static const pill = 999.0;
}

/// Elevation `--sh-1 … --sh-3`. Prefer a surface color before a shadow.
abstract final class DsShadow {
  static const sh1 = [BoxShadow(color: Color(0x0D000000), offset: Offset(0, 1), blurRadius: 2)];
  static const sh2 = [
    BoxShadow(color: Color(0x0A000000), offset: Offset(0, 1), blurRadius: 2),
    BoxShadow(color: Color(0x0F000000), offset: Offset(0, 6), blurRadius: 16),
  ];
  static const sh3 = [
    BoxShadow(color: Color(0x0A000000), offset: Offset(0, 2), blurRadius: 4),
    BoxShadow(color: Color(0x1A000000), offset: Offset(0, 16), blurRadius: 40),
  ];
}

/// Motion: fast response, soft landing. Spring for things that "jump".
abstract final class DsMotion {
  static const easeOut = Cubic(.2, .8, .2, 1);
  static const easeSpring = Cubic(.34, 1.56, .64, 1);
  static const fast = Duration(milliseconds: 120);
  static const base = Duration(milliseconds: 220);
  static const slow = Duration(milliseconds: 400);
}

extension DsContext on BuildContext {
  DsColors get ds => Theme.of(this).extension<DsColors>()!;
}
