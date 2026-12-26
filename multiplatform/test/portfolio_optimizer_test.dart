import 'package:flutter_test/flutter_test.dart';
import 'package:financial_calculator/engine/factor_engine.dart';
import 'package:financial_calculator/engine/portfolio_optimizer_engine.dart';

FactorFund _fund(String ticker, List<double> rets) {
  return FactorFund(
    ticker: ticker,
    name: ticker,
    returns: [
      for (int i = 0; i < rets.length; i++)
        MonthlyReturnPoint(
          date: '${2022 + i ~/ 12}-${((i % 12) + 1).toString().padLeft(2, '0')}',
          ret: rets[i],
        ),
    ],
  );
}

void main() {
  final eq = _fund('EQ', [for (int i = 0; i < 36; i++) i.isEven ? 0.045 : -0.025]);
  final bond = _fund('BND', [for (int i = 0; i < 36; i++) (i ~/ 2).isEven ? 0.008 : 0.001]);
  final gold = _fund('GLD', [for (int i = 0; i < 36; i++) i % 3 == 0 ? 0.025 : -0.006]);
  final funds = [eq, bond, gold];

  test('All optimization mandates produce valid bounded weights summing to 1', () {
    for (final goal in OptimizationGoal.values) {
      final res = runMultiObjectiveOptimization(
        funds: funds,
        goal: goal,
        covEstimator: CovarianceEstimator.ledoitWolf,
        assetBoundsPct: const {
          'EQ': (min: 5.0, max: 80.0),
          'BND': (min: 5.0, max: 80.0),
          'GLD': (min: 5.0, max: 80.0),
        },
      );
      final sumW = res.assetRows.fold<double>(0.0, (s, r) => s + r.optimalWeight);
      expect(sumW, closeTo(1.0, 1e-4), reason: 'Failed sum=1 for $goal');
      for (final r in res.assetRows) {
        expect(r.optimalWeight, greaterThanOrEqualTo(0.05 - 1e-3));
        expect(r.optimalWeight, lessThanOrEqualTo(0.80 + 1e-3));
      }
      expect(res.dates.length, 36);
      expect(res.optimalGrowth.length, 36);
    }
  });

  test('Ledoit-Wolf shrinkage produces finite condition number and Risk Parity increases ENB', () {
    final rp = runMultiObjectiveOptimization(
      funds: funds,
      goal: OptimizationGoal.riskParity,
      benchmark: eq,
      covEstimator: CovarianceEstimator.ledoitWolf,
    );
    expect(rp.shrinkageIntensity, greaterThan(0.0));
    expect(rp.usedConditionNumber, lessThanOrEqualTo(rp.sampleConditionNumber + 1e-6));
    expect(rp.optimalMetrics.effectiveBets, greaterThanOrEqualTo(2.0));
    expect(rp.benchmarkTicker, 'EQ');
    expect(rp.annualRows.length, 3);
    expect(rp.optimalMetrics.trailing1Y, isNotNull);
    expect(rp.rolling3YDates, isNotEmpty);
    expect(rp.corrMatrix.length, 3);
    expect(rp.frontier.length, greaterThanOrEqualTo(2));
    expect(rp.regimeRows.length, greaterThanOrEqualTo(2));

    final robust = runMultiObjectiveOptimization(
      funds: funds,
      goal: OptimizationGoal.maxSharpe,
      benchmark: eq,
      robustOptimization: true,
      maxTurnoverPct: 25.0,
      transactionCostBps: 20.0,
      assetGroups: const {'EQ': AssetGroup.equities, 'BND': AssetGroup.fixedIncome, 'GLD': AssetGroup.hedges},
      groupBoundsPct: const {AssetGroup.equities: (min: 10.0, max: 50.0)},
    );
    final sumRob = robust.assetRows.fold<double>(0.0, (s, r) => s + r.optimalWeight);
    expect(sumRob, closeTo(1.0, 1e-4));
    expect(robust.mandateComparison.length, 6);
    expect(robust.walkForwardOos, isNotNull);
    expect(robust.oneWayTurnoverPct, lessThanOrEqualTo(25.5));
    expect(robust.netCagr, lessThanOrEqualTo(robust.optimalMetrics.cagr + 1e-9));
  });

  test('FF6 factor attribution populates all 6 loadings including mom', () {
    final factors = [
      for (int i = 0; i < 36; i++)
        FactorObservation(
          date: '${2022 + i ~/ 12}-${((i % 12) + 1).toString().padLeft(2, '0')}',
          mktRf: 0.005 + 0.03 * ((i % 5) - 2) / 2.0,
          smb: 0.002 * ((i % 3) - 1),
          hml: 0.003 * ((i % 4) - 1.5),
          rmw: 0.0015 * ((i % 7) - 3) / 3.0,
          cma: 0.0025 * ((i % 6) - 2.5) / 2.5,
          mom: 0.004 * (i.isEven ? 1.0 : -1.0) + 0.001 * ((i % 5) - 2),
          rf: 0.002,
        ),
    ];
    final res = runMultiObjectiveOptimization(
      funds: funds,
      goal: OptimizationGoal.maxSharpe,
      factorSeries: factors,
    );
    expect(res.optimalFactorReg, isNotNull);
    expect(res.providedFactorReg, isNotNull);
    expect(
      res.optimalFactorReg!.loadings.map((l) => l.key).toList(),
      const ['mkt_rf', 'smb', 'hml', 'rmw', 'cma', 'mom'],
    );
    expect(
      res.providedFactorReg!.loadings.map((l) => l.key).toList(),
      const ['mkt_rf', 'smb', 'hml', 'rmw', 'cma', 'mom'],
    );
    expect(res.optimalFactorReg!.loadings.last.beta.isFinite, isTrue);
  });
}
