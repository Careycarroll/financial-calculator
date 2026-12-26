import 'package:financial_calculator/engine/regime_switching_engine.dart';
import 'package:financial_calculator/models/tool_validation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Analytical Markov helpers', () {
    test('stationary distribution matches closed-form 2-state Markov chain', () {
      // P = [[0.9, 0.1], [0.2, 0.8]] -> pi = [2/3, 1/3]
      const mat = [
        [0.9, 0.1],
        [0.2, 0.8],
      ];
      final pi = computeStationaryDistribution(mat);
      expect(pi[0], closeTo(2 / 3, 1e-6));
      expect(pi[1], closeTo(1 / 3, 1e-6));

      final durations = expectedRegimeDurationMonths(mat);
      expect(durations[0], closeTo(10.0, 1e-6));
      expect(durations[1], closeTo(5.0, 1e-6));
    });

    test('default transition matrix produces valid stationary distribution',
        () {
      final pi = computeStationaryDistribution(defaultTransitionMatrix());
      expect(pi.length, 4);
      final sum = pi.reduce((a, b) => a + b);
      expect(sum, closeTo(1.0, 1e-8));
      expect(pi.every((p) => p > 0), isTrue);
    });

    test('rejects invalid transition matrices and weights', () {
      expect(
        () => computeStationaryDistribution(const [
          [0.9, 0.2],
          [0.2, 0.8],
        ]),
        throwsA(isA<ToolValidationException>()),
      );
      expect(
        () => runRegimeSwitchingStress(
          equityWeight: 0.5,
          bondWeight: 0.5,
          cashWeight: 0.2,
        ),
        throwsA(isA<ToolValidationException>()),
      );
    });
  });

  group('Staged regime-switching simulation & O(1) scaling', () {
    test('is deterministic for a fixed seed and scales O(1) by balance', () {
      final plan = generateRegimeShockPlan(
        horizonMonths: 60,
        simulations: 1000,
        seed: 77,
      );
      final r1 = evaluateWeightsOnPlan(
        plan,
        equityWeight: 0.6,
        bondWeight: 0.3,
        cashWeight: 0.1,
        initialBalance: 100000,
      );
      final r2 = runRegimeSwitchingStress(
        equityWeight: 0.6,
        bondWeight: 0.3,
        cashWeight: 0.1,
        horizonMonths: 60,
        simulations: 1000,
        seed: 77,
        initialBalance: 100000,
      );
      expect(r1.p50, closeTo(r2.p50, 1e-9));
      expect(r1.maxDrawdownP95, closeTo(r2.maxDrawdownP95, 1e-9));

      // O(1) balance scaling matches direct evaluation identically.
      final scaled = scaleRegimeStressResult(r1, 250000);
      expect(scaled.p5, closeTo(r1.p5 * 2.5, 1e-6));
      expect(scaled.p50, closeTo(r1.p50 * 2.5, 1e-6));
      expect(scaled.p95, closeTo(r1.p95 * 2.5, 1e-6));
      expect(scaled.var95TerminalReturn, closeTo(r1.var95TerminalReturn, 1e-9));
      expect(
        scaled.gaussianBaseline.terminalP50,
        closeTo(r1.gaussianBaseline.terminalP50 * 2.5, 1e-6),
      );
    });

    test('reusing cached plan yields lower worst drawdown for higher cash', () {
      final plan = generateRegimeShockPlan(
        horizonMonths: 60,
        simulations: 1200,
        initialRegime: MacroRegime.liquidityCrunch,
        seed: 13,
      );
      final aggressive = evaluateWeightsOnPlan(
        plan,
        equityWeight: 1.0,
        bondWeight: 0.0,
        cashWeight: 0.0,
      );
      final defensive = evaluateWeightsOnPlan(
        plan,
        equityWeight: 0.3,
        bondWeight: 0.2,
        cashWeight: 0.5,
      );
      expect(defensive.maxDrawdownP95, greaterThan(aggressive.maxDrawdownP95));
      expect(
        defensive.cvar95TerminalReturn,
        greaterThan(aggressive.cvar95TerminalReturn),
      );
    });

    test('starting in liquidityCrunch hurts short horizon vs disinflation', () {
      final crunch = runRegimeSwitchingStress(
        equityWeight: 0.8,
        bondWeight: 0.2,
        cashWeight: 0.0,
        horizonMonths: 12,
        simulations: 1500,
        initialRegime: MacroRegime.liquidityCrunch,
        seed: 55,
      );
      final calm = runRegimeSwitchingStress(
        equityWeight: 0.8,
        bondWeight: 0.2,
        cashWeight: 0.0,
        horizonMonths: 12,
        simulations: 1500,
        initialRegime: MacroRegime.disinflation,
        seed: 55,
      );
      expect(crunch.p50, lessThan(calm.p50));
      expect(crunch.maxDrawdownP95, lessThan(calm.maxDrawdownP95));
    });
  });

  group('Deterministic scripted stress path', () {
    test('models multi-phase crunch -> recovery path accurately', () {
      final res = runDeterministicStressPath(
        initialBalance: 100000,
        equityWeight: 0.6,
        bondWeight: 0.4,
        cashWeight: 0.0,
        phases: const [
          ScriptedPhase(regime: MacroRegime.liquidityCrunch, months: 12),
          ScriptedPhase(regime: MacroRegime.disinflation, months: 24),
        ],
      );
      expect(res.monthlyBalances.length, 37);
      expect(res.maxDrawdown, lessThan(-0.10));
      expect(res.finalBalance, greaterThan(res.monthlyBalances[12]));
    });
  });
}
