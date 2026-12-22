import 'package:material_ui/material_ui.dart';

class AppColors {
  static const bg = Color(0xFF0B1120);
  static const surface = Color(0xFF111827);
  static const surfaceElevated = Color(0xFF1E293B);
  static const border = Color(0xFF334155);
  static const textPrimary = Color(0xFFF1F5F9);
  static const textSecondary = Color(0xFF94A3B8);
  static const accent = Color(0xFF38BDF8);
  static const positive = Color(0xFF34D399);
  static const negative = Color(0xFFF87171);
  static const warning = Color(0xFFFBBF24);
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

ThemeData buildAppTheme({bool highContrast = false}) {
  final primaryText = highContrast ? Colors.white : AppColors.textPrimary;
  final secondaryText = highContrast
      ? const Color(0xFFE2E8F0)
      : AppColors.textSecondary;
  final borderColor = highContrast ? const Color(0xFF64748B) : AppColors.border;
  final cardColor = highContrast ? const Color(0xFF131C2E) : AppColors.surface;

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: AppColors.bg,
    colorScheme: ColorScheme.dark(
      primary: AppColors.accent,
      secondary: AppColors.positive,
      surface: cardColor,
      onSurface: primaryText,
      onSurfaceVariant: secondaryText,
      error: AppColors.negative,
    ),
    textTheme: ThemeData.dark().textTheme.apply(
      bodyColor: primaryText,
      displayColor: primaryText,
    ),
    cardTheme: CardThemeData(
      color: cardColor,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: borderColor, width: highContrast ? 1.25 : 1),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.surfaceElevated,
      contentTextStyle: TextStyle(color: primaryText, fontSize: 13),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: borderColor, width: 1),
      ),
      elevation: 6,
      width: 360,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.bg,
      labelStyle: TextStyle(color: secondaryText),
      hintStyle: TextStyle(color: secondaryText),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: borderColor),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: borderColor),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: AppColors.accent, width: 1.5),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    ),
  );
}
