import 'package:financial_calculator/navigation/studio_registry.dart';
import 'package:financial_calculator/screens/retirement_guided_screen.dart';
import 'package:financial_calculator/services/retirement_plan_store.dart';
import 'package:financial_calculator/services/workspace_context.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('studio_registry and guidedWorkflows include retirement-guided', () {
    final tools = buildStudioTools();
    expect(tools.any((t) => t.id == 'retirement-guided'), isTrue);
    expect(guidedWorkflows.any((w) => w.id == 'plan-retirement'), isTrue);
  });

  testWidgets('RetirementGuidedScreen walks through all 4 steps', (
    tester,
  ) async {
    await RetirementPlanStore.instance.resetToDefaults();
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: RetirementGuidedScreen())),
    );
    await tester.pumpAndSettle();

    // Step 1
    expect(find.text('Retirement Guided Flow'), findsOneWidget);
    expect(find.text('Regular FIRE Target'), findsOneWidget);

    // Step 2
    final next2 = find.text('Next: 2. Savings & Growth');
    await tester.ensureVisible(next2);
    await tester.tap(next2);
    await tester.pumpAndSettle();
    expect(
      find.text('Accumulation Fan (Real CPI-Adjusted Dollars)'),
      findsOneWidget,
    );

    // Step 3
    final next3 = find.text('Next: 3. Income & Guardrails');
    await tester.ensureVisible(next3);
    await tester.tap(next3);
    await tester.pumpAndSettle();
    expect(
      find.text('Annual Portfolio Drawdown vs. Social Security Bridge'),
      findsOneWidget,
    );

    // Step 4
    final next4 = find.text('Next: 4. Plan & Stress Test');
    await tester.ensureVisible(next4);
    await tester.tap(next4);
    await tester.pumpAndSettle();
    expect(
      find.text('Lifetime Portfolio Trajectory (Age 34 → Age 92)'),
      findsOneWidget,
    );
    expect(
      find.text('Retirement Drawdown Stress Test (Real Dollars)'),
      findsOneWidget,
    );
    expect(
      find.text('Safe Withdrawal Rate Sensitivity Matrix'),
      findsOneWidget,
    );
    expect(find.text('+2 yrs Retirement Age'), findsOneWidget);

    // Test quick lever action chip
    await tester.tap(find.text('+2 yrs Retirement Age'));
    await tester.pumpAndSettle();
    expect(find.textContaining('at Age 64'), findsOneWidget);
    await RetirementPlanStore.instance.resetToDefaults();
  });
}
