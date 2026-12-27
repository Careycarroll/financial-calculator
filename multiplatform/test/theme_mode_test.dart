import 'package:financial_calculator/services/display_settings.dart';
import 'package:financial_calculator/theme/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await DisplaySettings.instance.reload();
    AppColors.applyPreset(AppThemePreset.midnightNavy);
  });

  test('AppThemePreset.crispDaylight and AppColors switch polarity cleanly (#294)', () {
    expect(AppThemePreset.crispDaylight.isLight, isTrue);
    expect(AppThemePreset.midnightNavy.isLight, isFalse);

    // Dark polarity
    AppColors.applyPreset(AppThemePreset.midnightNavy);
    expect(AppColors.isDark, isTrue);
    expect(AppColors.bg.computeLuminance(), lessThan(0.1));
    expect(AppColors.textPrimary.computeLuminance(), greaterThan(0.7));

    // Light polarity
    AppColors.applyPreset(AppThemePreset.crispDaylight);
    expect(AppColors.isLight, isTrue);
    expect(AppColors.bg.computeLuminance(), greaterThan(0.8));
    expect(AppColors.textPrimary.computeLuminance(), lessThan(0.1));

    // Built ThemeData matches polarity
    final lightTheme = buildAppTheme(preset: AppThemePreset.crispDaylight);
    final darkTheme = buildAppTheme(preset: AppThemePreset.midnightNavy);
    expect(lightTheme.brightness, Brightness.light);
    expect(darkTheme.brightness, Brightness.dark);
    expect(lightTheme.colorScheme.onSurface.computeLuminance(), lessThan(0.1));
    expect(darkTheme.colorScheme.onSurface.computeLuminance(), greaterThan(0.7));
  });

  test('DisplaySettings persists themeModeName and resolves system mode (#294)', () async {
    final ds = DisplaySettings.instance;
    await ds.setThemeModeName('light');
    expect(ds.themeModeName, 'light');
    expect(ds.effectivePreset(Brightness.dark).isLight, isTrue);

    await ds.setThemeModeName('system');
    expect(ds.effectivePreset(Brightness.light).isLight, isTrue);
    expect(ds.effectivePreset(Brightness.dark).isLight, isFalse);

    // Reload verifies SharedPreferences persistence
    await ds.reload();
    expect(ds.themeModeName, 'system');

    await ds.setPreset(AppThemePreset.emeraldQuant.id);
    expect(ds.themeModeName, 'dark');
    expect(ds.preset.id, 'emerald_quant');
  });
}
