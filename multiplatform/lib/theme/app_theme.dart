import 'package:material_ui/material_ui.dart';

import '../services/display_settings.dart';

class AppColors {
  static const bg = Color(0xFF090D16);
  static const surface = Color(0xFF0F172A);
  static const surfaceElevated = Color(0xFF1E293B);
  static const surfaceSubtle = Color(0xFF131E31);
  static const border = Color(0xFF26334D);
  static const borderSubtle = Color(0xFF1B2538);
  static const textPrimary = Color(0xFFF8FAFC);
  static const textSecondary = Color(0xFF94A3B8);
  static const textMuted = Color(0xFF64748B);
  static const accent = Color(0xFF38BDF8);
  static const accentHover = Color(0xFF0EA5E9);
  static const positive = Color(0xFF34D399);
  static const negative = Color(0xFFF87171);
  static const warning = Color(0xFFFBBF24);
  static const purple = Color(0xFFA855F7);
}

Color colorFromHex(String hex, {Color fallback = AppColors.accent}) {
  final cleaned = hex.replaceFirst('#', '').trim();
  if (cleaned.length == 6) {
    final val = int.tryParse('FF$cleaned', radix: 16);
    if (val != null) return Color(val);
  }
  return fallback;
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
}) {
  final bgColor = preset.bg;
  final accentColor = customAccent ?? preset.accent;
  final primaryText = highContrast ? Colors.white : AppColors.textPrimary;
  final secondaryText = highContrast
      ? const Color(0xFFE2E8F0)
      : AppColors.textSecondary;
  final borderColor = highContrast ? const Color(0xFF64748B) : preset.border;
  final cardColor = highContrast ? preset.surfaceElevated : preset.surface;

  final baseTheme = ThemeData.dark();
  final customTextTheme = baseTheme.textTheme.apply(
    bodyColor: primaryText,
    displayColor: primaryText,
  ).copyWith(
    bodyLarge: TextStyle(color: primaryText, fontSize: 13, fontFeatures: const [FontFeature.tabularFigures()]),
    bodyMedium: TextStyle(color: primaryText, fontSize: 12, fontFeatures: const [FontFeature.tabularFigures()]),
    bodySmall: TextStyle(color: secondaryText, fontSize: 11, fontFeatures: const [FontFeature.tabularFigures()]),
    titleLarge: TextStyle(color: primaryText, fontSize: 17, fontWeight: FontWeight.w700),
    titleMedium: TextStyle(color: primaryText, fontSize: 14, fontWeight: FontWeight.w600),
    titleSmall: TextStyle(color: secondaryText, fontSize: 12, fontWeight: FontWeight.w600),
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: bgColor,
    visualDensity: VisualDensity.compact,
    colorScheme: ColorScheme.dark(
      primary: accentColor,
      secondary: preset.positive,
      surface: cardColor,
      onSurface: primaryText,
      onSurfaceVariant: secondaryText,
      error: preset.negative,
      outline: borderColor,
    ),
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
      hintStyle: const TextStyle(color: AppColors.textMuted, fontSize: 11.5),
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
      backgroundColor: AppColors.surfaceElevated,
      selectedColor: AppColors.accent.withValues(alpha: 0.18),
      labelStyle: TextStyle(fontSize: 11, color: primaryText, fontWeight: FontWeight.w500),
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
