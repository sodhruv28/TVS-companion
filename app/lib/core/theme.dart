import 'package:flutter/material.dart';

@immutable
class IQubePalette extends ThemeExtension<IQubePalette> {
  const IQubePalette({
    required this.bg,
    required this.surface,
    required this.raised,
    required this.border,
    required this.text,
    required this.textSecondary,
    required this.accent,
    required this.good,
    required this.warning,
    required this.danger,
  });

  final Color bg;
  final Color surface;
  final Color raised;
  final Color border;
  final Color text;
  final Color textSecondary;
  final Color accent;
  final Color good;
  final Color warning;
  final Color danger;

  static const dark = IQubePalette(
    bg: Color(0xFF0E1013),
    surface: Color(0xFF16191D),
    raised: Color(0xFF1E2227),
    border: Color(0xFF2A2F36),
    text: Color(0xFFECEFF2),
    textSecondary: Color(0xFF9AA3AD),
    accent: Color(0xFF5A87C6),
    good: Color(0xFF4A9C7E),
    warning: Color(0xFFD9A441),
    danger: Color(0xFFE05A5A),
  );

  static const light = IQubePalette(
    bg: Color(0xFFF4F5F7),
    surface: Color(0xFFFFFFFF),
    raised: Color(0xFFECEEF1),
    border: Color(0xFFD9DDE2),
    text: Color(0xFF14171A),
    textSecondary: Color(0xFF5B636C),
    accent: Color(0xFF2F5FA8),
    good: Color(0xFF2E7D5F),
    warning: Color(0xFFB87A14),
    danger: Color(0xFFC93B3B),
  );

  @override
  IQubePalette copyWith({
    Color? bg,
    Color? surface,
    Color? raised,
    Color? border,
    Color? text,
    Color? textSecondary,
    Color? accent,
    Color? good,
    Color? warning,
    Color? danger,
  }) {
    return IQubePalette(
      bg: bg ?? this.bg,
      surface: surface ?? this.surface,
      raised: raised ?? this.raised,
      border: border ?? this.border,
      text: text ?? this.text,
      textSecondary: textSecondary ?? this.textSecondary,
      accent: accent ?? this.accent,
      good: good ?? this.good,
      warning: warning ?? this.warning,
      danger: danger ?? this.danger,
    );
  }

  @override
  IQubePalette lerp(ThemeExtension<IQubePalette>? other, double t) {
    if (other is! IQubePalette) return this;
    return IQubePalette(
      bg: Color.lerp(bg, other.bg, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      raised: Color.lerp(raised, other.raised, t)!,
      border: Color.lerp(border, other.border, t)!,
      text: Color.lerp(text, other.text, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      good: Color.lerp(good, other.good, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
    );
  }
}

extension IQubeContextExt on BuildContext {
  IQubePalette get iq =>
      Theme.of(this).extension<IQubePalette>() ?? IQubePalette.dark;
}

class IQubeTheme {
  static ThemeData dark() => _build(IQubePalette.dark, Brightness.dark);

  static ThemeData light() => _build(IQubePalette.light, Brightness.light);

  static ThemeData _build(IQubePalette p, Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final onAccent = isDark ? p.bg : Colors.white;

    final scheme = ColorScheme(
      brightness: brightness,
      primary: p.accent,
      onPrimary: onAccent,
      primaryContainer: p.accent.withValues(alpha: 0.16),
      onPrimaryContainer: p.text,
      secondary: p.good,
      onSecondary: onAccent,
      secondaryContainer: p.good.withValues(alpha: 0.16),
      onSecondaryContainer: p.text,
      tertiary: p.warning,
      onTertiary: onAccent,
      tertiaryContainer: p.warning.withValues(alpha: 0.16),
      onTertiaryContainer: p.text,
      error: p.danger,
      onError: Colors.white,
      errorContainer: p.danger.withValues(alpha: 0.18),
      onErrorContainer: isDark ? const Color(0xFFFFB4B4) : const Color(0xFF690005),
      surface: p.surface,
      onSurface: p.text,
      onSurfaceVariant: p.textSecondary,
      surfaceContainerLowest: p.bg,
      surfaceContainerLow: p.surface,
      surfaceContainer: p.surface,
      surfaceContainerHigh: p.raised,
      surfaceContainerHighest: p.border,
      outline: p.border,
      outlineVariant: p.border.withValues(alpha: 0.65),
      shadow: Colors.black,
      scrim: Colors.black.withValues(alpha: 0.56),
      inverseSurface: p.text,
      onInverseSurface: p.bg,
      inversePrimary: p.accent,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: p.bg,
      canvasColor: p.bg,
      extensions: [p],
      appBarTheme: AppBarTheme(
        backgroundColor: p.bg,
        foregroundColor: p.text,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        titleTextStyle: TextStyle(
          color: p.text,
          fontSize: 22,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.3,
        ),
      ),
      cardTheme: CardThemeData(
        color: p.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.accent,
          foregroundColor: onAccent,
          elevation: 0,
          minimumSize: const Size(0, 52),
          textStyle: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.text,
          side: BorderSide(color: p.border),
          minimumSize: const Size(0, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.accent,
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.raised,
        labelStyle: TextStyle(color: p.textSecondary, fontSize: 13),
        hintStyle: TextStyle(color: p.textSecondary),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: p.accent, width: 1.2),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        modalBarrierColor: Colors.black.withValues(alpha: 0.56),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: p.border,
        thickness: 0.7,
        space: 1,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: p.raised,
        contentTextStyle: TextStyle(color: p.text),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}
