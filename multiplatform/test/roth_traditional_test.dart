import 'package:financial_calculator/engine/roth_traditional_engine.dart';
import 'package:financial_calculator/navigation/studio_registry.dart';
import 'package:financial_calculator/screens/roth_traditional_screen.dart';
import 'package:financial_calculator/widgets/studio_templates.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('estimateMarginalTaxRate computes federal + state marginal brackets', () {
    final single = estimateMarginalTaxRate(
      grossIncome: 120000,
      status: FilingStatus.single,
      stateTaxPct: 5.0,
    );
    // 120k - 15k std ded = 105k -> 24% federal bracket + 5% state = 29%
    expect(single.taxableIncome, 105000);
    expect(single.federalMarginalPct, 24);
    expect(single.totalMarginalPct, 29);

    final mfj = estimateMarginalTaxRate(
      grossIncome: 120000,
      status: FilingStatus.marriedJoint,
      stateTaxPct: 0.0,
    );
    // 120k - 30k std ded = 90k -> 12% federal bracket
    expect(mfj.taxableIncome, 90000);
    expect(mfj.federalMarginalPct, 12);
    expect(mfj.totalMarginalPct, 12);
  });

  test('computeRothVsTraditional favors Roth when retirement tax > current', () {
    final res = computeRothVsTraditional(
      yearsToRetirement: 25,
      annualContribution: 15000,
      currentMarginalTaxPct: 12,
      retirementEffectiveTaxPct: 24,
      expectedNominalReturnPct: 8.0,
      inflationPct: 2.5,
    );
    expect(res.winner, 'Roth');
    expect(res.rothFinalAfterTax, greaterThan(res.tradWithSideFinalAfterTax));
  });

  test('computeRothVsTraditional favors Traditional when current tax >> retirement', () {
    final res = computeRothVsTraditional(
      yearsToRetirement: 25,
      annualContribution: 15000,
      currentMarginalTaxPct: 32,
      retirementEffectiveTaxPct: 12,
      expectedNominalReturnPct: 8.0,
      inflationPct: 2.5,
      investTaxSavings: true,
    );
    expect(res.winner, 'Traditional');
    expect(res.tradWithSideFinalAfterTax, greaterThan(res.rothFinalAfterTax));
  });

  testWidgets('RothTraditionalScreen renders verdict, chart & sensitivity table',
      (tester) async {
    expect(
      buildStudioTools().any((t) => t.id == 'roth-traditional'),
      isTrue,
    );
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: RothTraditionalScreen()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    final scaffold = tester.widget<StudioScaffold>(find.byType(StudioScaffold));
    expect(scaffold.title, 'Roth vs. Traditional Tax Analyzer');
    expect(find.text('Retirement Tax Rate Sensitivity'), findsOneWidget);
  });
}
