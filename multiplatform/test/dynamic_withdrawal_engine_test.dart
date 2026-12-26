import 'package:financial_calculator/engine/dynamic_withdrawal_engine.dart';
import 'package:financial_calculator/models/tool_validation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Mortality & longevity tables', () {
    test('survival decreases monotonically and female longevity exceeds male',
        () {
      final s70 = survivalProbabilityToAge(65, 70, table: MortalityTable.unisex);
      final s85 = survivalProbabilityToAge(65, 85, table: MortalityTable.unisex);
      final s95 = survivalProbabilityToAge(65, 95, table: MortalityTable.unisex);
      expect(s70, greaterThan(s85));
      expect(s85, greaterThan(s95));

      final leMale = lifeExpectancyYears(65, table: MortalityTable.male);
      final leFemale = lifeExpectancyYears(65, table: MortalityTable.female);
      expect(leFemale, greaterThan(leMale));
      expect(leMale, inInclusiveRange(15.0, 23.0));
      expect(leFemale, inInclusiveRange(18.0, 26.0));
    });

    test('joint last-survivor survival strictly exceeds either single life',
        () {
      final sMale = survivalProbabilityToAge(65, 88, table: MortalityTable.male);
      final sFemale =
          survivalProbabilityToAge(65, 88, table: MortalityTable.female);
      final sJoint = survivalProbabilityToAge(
        65,
        88,
        table: MortalityTable.jointLastSurvivor,
        secondStartAge: 65,
      );
      expect(sJoint, greaterThan(sMale));
      expect(sJoint, greaterThan(sFemale));
    });
  });

  group('VPW & CAPE math', () {
    test('VPW rate starts near 1/N at 0% return and rises near horizon end', () {
      expect(
        computeVpwRate(remainingYears: 20, expectedRealReturn: 0.0),
        closeTo(0.05, 1e-6),
      );
      expect(
        computeVpwRate(remainingYears: 1, expectedRealReturn: 0.05),
        closeTo(1.0, 1e-6),
      );
      final r30 =
          computeVpwRate(remainingYears: 30, expectedRealReturn: 0.045);
      final r10 =
          computeVpwRate(remainingYears: 10, expectedRealReturn: 0.045);
      expect(r10, greaterThan(r30));
    });

    test('higher starting CAPE lowers initial spending vs lower CAPE', () {
      final plan = generateWithdrawalReturnPlan(
        horizonYears: 30,
        simulations: 500,
        meanRealReturn: 0.05,
        volAnnual: 0.12,
        seed: 12,
      );
      final rich = evaluateWithdrawalStrategyOnPlan(
        plan,
        cfg: const WithdrawalStrategyConfig(
          strategy: DynamicWithdrawalStrategy.capeBased,
          initialCape: 38.0,
          capeMeanReversionSpeed: 0.0,
        ),
      );
      final cheap = evaluateWithdrawalStrategyOnPlan(
        plan,
        cfg: const WithdrawalStrategyConfig(
          strategy: DynamicWithdrawalStrategy.capeBased,
          initialCape: 14.0,
          capeMeanReversionSpeed: 0.0,
        ),
      );
      expect(rich.p50AnnualSpend, lessThan(cheap.p50AnnualSpend));
    });
  });

  group('Staged plan, comparison & O(1) scaling', () {
    test('compareWithdrawalStrategies runs all 4 rules on same cached plan', () {
      final plan = generateWithdrawalReturnPlan(
        horizonYears: 30,
        simulations: 1000,
        meanRealReturn: 0.05,
        volAnnual: 0.14,
        seed: 42,
      );
      final all = compareWithdrawalStrategies(
        plan,
        initialBalance: 1000000,
        initialWithdrawalRate: 0.045,
        startAge: 65,
      );
      expect(all.length, 4);
      final fixed = all.firstWhere(
        (r) => r.strategy == DynamicWithdrawalStrategy.fixedReal,
      );
      final vpw = all.firstWhere(
        (r) => r.strategy == DynamicWithdrawalStrategy.vpw,
      );
      // Dynamic VPW adapts spending and achieves >= fixed survival rate.
      expect(
        vpw.fixedHorizonSurvivalRate,
        greaterThanOrEqualTo(fixed.fixedHorizonSurvivalRate),
      );
      // Mortality-weighted survival >= fixed-horizon survival (death can occur
      // before depletion).
      expect(
        fixed.mortalityWeightedSurvivalRate,
        greaterThanOrEqualTo(fixed.fixedHorizonSurvivalRate),
      );

      // O(1) balance scaling matches direct evaluation.
      final scaled = scaleWithdrawalResult(fixed, 2500000);
      expect(scaled.meanAnnualSpend, closeTo(fixed.meanAnnualSpend * 2.5, 1e-6));
      expect(scaled.endingWealthP50, closeTo(fixed.endingWealthP50 * 2.5, 1e-6));
      expect(
        scaled.fixedHorizonSurvivalRate,
        closeTo(fixed.fixedHorizonSurvivalRate, 1e-9),
      );
    });
  });

  group('Sequence-of-Returns Risk analyzer', () {
    test('worst-first depletes earlier / ends far lower than best-first', () {
      // Identical set of annual returns in different orders.
      const returns = [
        -0.25, -0.18, -0.10, -0.04, 0.01,
        0.05, 0.07, 0.09, 0.12, 0.14,
        0.16, 0.18, 0.20, 0.22, 0.25,
      ];
      final res = analyzeSequenceOfReturns(
        initialBalance: 1000000,
        realReturns: returns,
        cfg: const WithdrawalStrategyConfig(
          strategy: DynamicWithdrawalStrategy.fixedReal,
          initialWithdrawalRate: 0.06,
        ),
      );

      expect(res.worstFirst.endingBalance, lessThan(res.bestFirst.endingBalance));
      expect(res.worstVsBestWealthGap, greaterThan(500000));
    });

    test('validates invalid inputs with ToolValidationException', () {
      expect(
        () => survivalProbabilityToAge(120, 125),
        throwsA(isA<ToolValidationException>()),
      );
      expect(
        () => generateWithdrawalReturnPlan(horizonYears: 0),
        throwsA(isA<ToolValidationException>()),
      );
      expect(
        () => analyzeSequenceOfReturns(
          initialBalance: 0,
          realReturns: const [0.05, 0.06],
          cfg: const WithdrawalStrategyConfig(),
        ),
        throwsA(isA<ToolValidationException>()),
      );
    });
  });
}
