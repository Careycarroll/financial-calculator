import 'package:flutter_test/flutter_test.dart';
import 'package:financial_calculator/engine/monte_carlo_engine.dart';

void main() {
  test('Monte Carlo percentiles stay ordered P10 <= P25 <= P50 <= P75 <= P90', () {
    final res = runMonteCarloSimulation(
      initialBalance: 100000,
      horizonYears: 20,
      numSimulations: 300,
      model: MonteCarloModel.parameterized,
      expectedAnnualReturn: 0.08,
      annualVolatility: 0.14,
    );

    expect(res.yearBands.length, 21);
    for (final b in res.yearBands) {
      expect(b.realP10, lessThanOrEqualTo(b.realP25));
      expect(b.realP25, lessThanOrEqualTo(b.realP50));
      expect(b.realP50, lessThanOrEqualTo(b.realP75));
      expect(b.realP75, lessThanOrEqualTo(b.realP90));
    }
    expect(res.successRatePct, greaterThan(80.0));
  });

  test('Sequence-of-returns worst5 stress reduces median ending wealth under withdrawals', () {
    const goals = [
      FinancialGoal(
        name: 'Retirement Draw',
        type: GoalCashflowType.withdrawal,
        annualAmount: 4500,
        startYear: 1,
        endYear: 20,
      ),
    ];

    final base = runMonteCarloSimulation(
      initialBalance: 100000,
      horizonYears: 20,
      numSimulations: 300,
      model: MonteCarloModel.parameterized,
      expectedAnnualReturn: 0.08,
      annualVolatility: 0.16,
      goals: goals,
      sequenceStress: SequenceRiskStress.none,
    );

    final stressed = runMonteCarloSimulation(
      initialBalance: 100000,
      horizonYears: 20,
      numSimulations: 300,
      model: MonteCarloModel.parameterized,
      expectedAnnualReturn: 0.08,
      annualVolatility: 0.16,
      goals: goals,
      sequenceStress: SequenceRiskStress.worst5,
    );

    expect(stressed.medianFinalReal, lessThan(base.medianFinalReal));
  });

  test('Guyton-Klinger guardrails improve survival vs fixed under high draw', () {
    const goals = [
      FinancialGoal(
        name: 'High Draw',
        type: GoalCashflowType.withdrawal,
        annualAmount: 7500,
        startYear: 1,
        endYear: 25,
      ),
    ];

    final fixed = runMonteCarloSimulation(
      initialBalance: 100000,
      horizonYears: 25,
      numSimulations: 300,
      model: MonteCarloModel.fatTailStudentT,
      expectedAnnualReturn: 0.08,
      annualVolatility: 0.16,
      goals: goals,
      withdrawalRule: WithdrawalRule.fixed,
      computeSwrTargets: false,
    );

    final gk = runMonteCarloSimulation(
      initialBalance: 100000,
      horizonYears: 25,
      numSimulations: 300,
      model: MonteCarloModel.fatTailStudentT,
      expectedAnnualReturn: 0.08,
      annualVolatility: 0.16,
      goals: goals,
      withdrawalRule: WithdrawalRule.guytonKlinger,
      computeSwrTargets: false,
    );

    expect(gk.successRatePct, greaterThanOrEqualTo(fixed.successRatePct));
  });
}
