import 'package:financial_calculator/main.dart';
import 'package:financial_calculator/services/display_settings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('DisplaySettings presets update textScale and highContrast', () async {
    final ds = DisplaySettings.instance;
    await ds.resetToDayDefault();
    expect(ds.textScale, 1.0);
    expect(ds.highContrast, isFalse);

    await ds.applyNightComfort();
    expect(ds.textScale, 1.25);
    expect(ds.highContrast, isTrue);
    expect(ds.isNightComfort, isTrue);

    await ds.resetToDayDefault();
    expect(ds.textScale, 1.0);
    expect(ds.highContrast, isFalse);
  });

  testWidgets('AppBar Display & Readability button toggles Night Comfort', (
    tester,
  ) async {
    await DisplaySettings.instance.resetToDayDefault();
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const FinancialCalculatorApp());
    await tester.pump(const Duration(milliseconds: 100));

    final settingsBtn = find.byTooltip('Settings & Color Pattern Builder');
    expect(settingsBtn, findsOneWidget);
    await tester.tap(settingsBtn);
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Settings'), findsOneWidget);
    final nightComfort = find.text('Night Comfort (125%)');
    await tester.ensureVisible(nightComfort);
    await tester.tap(nightComfort);
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.text('Done'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(DisplaySettings.instance.isNightComfort, isTrue);
    expect(DisplaySettings.instance.textScale, 1.25);
    await DisplaySettings.instance.resetToDayDefault();
  });
}
