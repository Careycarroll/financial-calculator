import 'package:material_ui/material_ui.dart';

import '../services/display_settings.dart';

class _AppPalette {
  final Brightness brightness;
  final Color bg;
  final Color surface;
  final Color surfaceElevated;
  final Color surfaceSubtle;
  final Color border;
  final Color borderSubtle;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color accent;
  final Color accentHover;
  final Color positive;
  final Color negative;
  final Color warning;
  final Color purple;

  const _AppPalette({
    required this.brightness,
    required this.bg,
    required this.surface,
    required this.surfaceElevated,
    required this.surfaceSubtle,
    required this.border,
    required this.borderSubtle,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.accent,
    required this.accentHover,
    required this.positive,
    required this.negative,
    required this.warning,
    required this.purple,
  });

  static const darkDefault = _AppPalette(
    brightness: Brightness.dark,
    bg: Color(0xFF090D16),
    surface: Color(0xFF0F172A),
    surfaceElevated: Color(0xFF1E293B),
    surfaceSubtle: Color(0xFF131E31),
    border: Color(0xFF26334D),
    borderSubtle: Color(0xFF1B2538),
    textPrimary: Color(0xFFF8FAFC),
    textSecondary: Color(0xFF94A3B8),
    textMuted: Color(0xFF64748B),
    accent: Color(0xFF38BDF8),
    accentHover: Color(0xFF0EA5E9),
    positive: Color(0xFF34D399),
    negative: Color(0xFFF87171),
    warning: Color(0xFFFBBF24),
    purple: Color(0xFFA855F7),
  );
}

/// Active theme-aware design tokens. Updated via [AppColors.applyPreset] when
/// [DisplaySettings] switches between dark presets, light preset, or system mode.
class AppColors {
  static _AppPalette _active = _AppPalette.darkDefault;

  static Brightness get brightness => _active.brightness;
  static bool get isDark => _active.brightness == Brightness.dark;
  static bool get isLight => _active.brightness == Brightness.light;

  static Color get bg => _active.bg;
  static Color get surface => _active.surface;
  static Color get surfaceElevated => _active.surfaceElevated;
  static Color get surfaceSubtle => _active.surfaceSubtle;
  static Color get border => _active.border;
  static Color get borderSubtle => _active.borderSubtle;
  static Color get textPrimary => _active.textPrimary;
  static Color get textSecondary => _active.textSecondary;
  static Color get textMuted => _active.textMuted;
  static Color get accent => _active.accent;
  static Color get accentHover => _active.accentHover;
  static Color get positive => _active.positive;
  static Color get negative => _active.negative;
  static Color get warning => _active.warning;
  static Color get purple => _active.purple;

  /// Subtle surface tint for chips, pill tracks, and hover highlights.
  static Color get overlaySubtle =>
      isDark ? const Color(0x10FFFFFF) : const Color(0x100F172A);

  /// Subtle border outline helper matching the active polarity.
  static Color get hairline =>
      isDark ? const Color(0x3DFFFFFF) : const Color(0x2E0F172A);

  /// Theme-aware foreground ink at a given opacity (replaces `Colors.white*`).
  static Color ink([double alpha = 1.0]) =>
      _active.textPrimary.withValues(alpha: alpha);

  /// Context-bound foreground ink helper for widgets & `investment_db` screens.
  static Color inkOf(BuildContext context, [double alpha = 1.0]) =>
      Theme.of(context).colorScheme.onSurface.withValues(alpha: alpha);

  /// Updates the active global palette to match [preset].
  static void applyPreset(
    AppThemePreset preset, {
    bool highContrast = false,
    Color? customAccent,
  }) {
    final accentColor = customAccent ?? preset.accent;
    if (preset.isLight) {
      final primaryText =
          highContrast ? const Color(0xFF020617) : const Color(0xFF0F172A);
      final secondaryText =
          highContrast ? const Color(0xFF1E293B) : const Color(0xFF334155);
      final mutedText =
          highContrast ? const Color(0xFF334155) : const Color(0xFF64748B);
      final borderColor =
          highContrast ? const Color(0xFF64748B) : preset.border;
      _active = _AppPalette(
        brightness: Brightness.light,
        bg: preset.bg,
        surface: preset.surface,
        surfaceElevated: preset.surfaceElevated,
        surfaceSubtle: const Color(0xFFEEF2F7),
        border: borderColor,
        borderSubtle: const Color(0xFFE2E8F0),
        textPrimary: primaryText,
        textSecondary: secondaryText,
        textMuted: mutedText,
        accent: accentColor,
        accentHover: accentColor.withValues(alpha: 0.85),
        positive: preset.positive,
        negative: preset.negative,
        warning: const Color(0xFFB45309),
        purple: const Color(0xFF7E22CE),
      );
      return;
    }

    final primaryText =
        highContrast ? Colors.white : const Color(0xFFF8FAFC);
    final secondaryText =
        highContrast ? const Color(0xFFE2E8F0) : const Color(0xFF94A3B8);
    final mutedText =
        highContrast ? const Color(0xFFCBD5E1) : const Color(0xFF64748B);
    final borderColor =
        highContrast ? const Color(0xFF64748B) : preset.border;
    _active = _AppPalette(
      brightness: Brightness.dark,
      bg: preset.bg,
      surface: preset.surface,
      surfaceElevated: preset.surfaceElevated,
      surfaceSubtle: Color.lerp(preset.bg, preset.surfaceElevated, 0.35)!,
      border: borderColor,
      borderSubtle: Color.lerp(preset.bg, preset.border, 0.65)!,
      textPrimary: primaryText,
      textSecondary: secondaryText,
      textMuted: mutedText,
      accent: accentColor,
      accentHover: accentColor.withValues(alpha: 0.85),
      positive: preset.positive,
      negative: preset.negative,
      warning: const Color(0xFFFBBF24),
      purple: const Color(0xFFA855F7),
    );
  }
}

ThemeMode parseThemeMode(String modeName) => switch (modeName) {
      'light' => ThemeMode.light,
      'system' => ThemeMode.system,
      _ => ThemeMode.dark,
    };

Color colorFromHex(String hex, {Color? fallback}) {
  final cleaned = hex.replaceFirst('#', '').trim();
  if (cleaned.length == 6) {
    final val = int.tryParse('FF$cleaned', radix: 16);
    if (val != null) return Color(val);
  }
  return fallback ?? AppColors.accent;
}

/// Returns green/red when comparing a portfolio/fund metric against a benchmark.
Color benchmarkCompareColor(
  double value,
  double benchmark, {
  bool higherIsBetter = true,
}) {
  if ((value - benchmark).abs() < 1e-6) return AppColors.textPrimary;
  final better = higherIsBetter ? value > benchmark : value < benchmark;
  return better ? AppColors.positive : AppColors.negative;
}

ThemeData buildAppTheme({
  bool highContrast = false,
  AppThemePreset preset = AppThemePreset.midnightNavy,
  Color? customAccent,
  bool applyGlobalPalette = true,
}) {
  if (applyGlobalPalette) {
    AppColors.applyPreset(
      preset,
      highContrast: highContrast,
      customAccent: customAccent,
    );
  }
  final isLight = preset.isLight;
  final bgColor = preset.bg;
  final accentColor = customAccent ?? preset.accent;
  final primaryText = isLight
      ? (highContrast ? const Color(0xFF020617) : const Color(0xFF0F172A))
      : (highContrast ? Colors.white : const Color(0xFFF8FAFC));
  final secondaryText = isLight
      ? (highContrast ? const Color(0xFF1E293B) : const Color(0xFF334155))
      : (highContrast ? const Color(0xFFE2E8F0) : const Color(0xFF94A3B8));
  final mutedText = isLight
      ? (highContrast ? const Color(0xFF334155) : const Color(0xFF64748B))
      : (highContrast ? const Color(0xFFCBD5E1) : const Color(0xFF64748B));
  final borderColor = highContrast ? const Color(0xFF64748B) : preset.border;
  final cardColor = isLight
      ? preset.surface
      : (highContrast ? preset.surfaceElevated : preset.surface);

  final baseTheme = isLight ? ThemeData.light() : ThemeData.dark();
  final colorScheme = isLight
      ? ColorScheme.light(
          primary: accentColor,
          secondary: preset.positive,
          surface: cardColor,
          onSurface: primaryText,
          onSurfaceVariant: secondaryText,
          error: preset.negative,
          outline: borderColor,
        )
      : ColorScheme.dark(
          primary: accentColor,
          secondary: preset.positive,
          surface: cardColor,
          onSurface: primaryText,
          onSurfaceVariant: secondaryText,
          error: preset.negative,
          outline: borderColor,
        );

  final customTextTheme = baseTheme.textTheme
      .apply(
        bodyColor: primaryText,
        displayColor: primaryText,
      )
      .copyWith(
        bodyLarge: TextStyle(
          color: primaryText,
          fontSize: 13,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
        bodyMedium: TextStyle(
          color: primaryText,
          fontSize: 12,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
        bodySmall: TextStyle(
          color: secondaryText,
          fontSize: 11,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
        titleLarge: TextStyle(
          color: primaryText,
          fontSize: 17,
          fontWeight: FontWeight.w700,
        ),
        titleMedium: TextStyle(
          color: primaryText,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
        titleSmall: TextStyle(
          color: secondaryText,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      );

  return ThemeData(
    useMaterial3: true,
    brightness: isLight ? Brightness.light : Brightness.dark,
    scaffoldBackgroundColor: bgColor,
    visualDensity: VisualDensity.compact,
    colorScheme: colorScheme,
    textTheme: customTextTheme,
    cardTheme: CardThemeData(
      color: cardColor,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(7),
        side: BorderSide(color: borderColor, width: highContrast ? 1.25 : 1),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: preset.surfaceElevated,
      contentTextStyle: TextStyle(color: primaryText, fontSize: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(7),
        side: BorderSide(color: borderColor, width: 1),
      ),
      elevation: 6,
      width: 340,
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: bgColor,
      labelStyle: TextStyle(color: secondaryText, fontSize: 12),
      hintStyle: TextStyle(color: mutedText, fontSize: 11.5),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: BorderSide(color: borderColor),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: BorderSide(color: borderColor),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: BorderSide(color: accentColor, width: 1.25),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
    ),
    chipTheme: ChipThemeData(
      labelPadding: const EdgeInsets.symmetric(horizontal: 4),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(5),
        side: BorderSide(color: borderColor),
      ),
      backgroundColor: preset.surfaceElevated,
      selectedColor: accentColor.withValues(alpha: 0.18),
      labelStyle: TextStyle(
        fontSize: 11,
        color: primaryText,
        fontWeight: FontWeight.w500,
      ),
    ),
    dataTableTheme: DataTableThemeData(
      headingRowHeight: 28,
      dataRowMinHeight: 28,
      dataRowMaxHeight: 34,
      horizontalMargin: 10,
      columnSpacing: 14,
      dividerThickness: 1,
      headingTextStyle: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        color: secondaryText,
        letterSpacing: 0.3,
      ),
      dataTextStyle: TextStyle(
        fontSize: 11.5,
        color: primaryText,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        visualDensity: VisualDensity.compact,
        minimumSize: const Size(0, 30),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
        textStyle: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        minimumSize: const Size(0, 30),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        side: BorderSide(color: borderColor),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
        textStyle: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        visualDensity: VisualDensity.compact,
        minimumSize: const Size(0, 28),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
        textStyle: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
      ),
    ),
  );
}
