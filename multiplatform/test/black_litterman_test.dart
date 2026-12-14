import 'package:flutter_test/flutter_test.dart';
import 'package:financial_calculator/engine/black_litterman_engine.dart';
import 'package:financial_calculator/engine/factor_engine.dart';

FactorFund _syntheticFund(String ticker, List<double> rets) {
  return FactorFund(
    ticker: ticker,
    name: ticker,
    returns: [
      for (int i = 0; i < rets.length; i++)
        MonthlyReturnPoint(
          date: '${2020 + i ~/ 12}-${((i % 12) + 1).toString().padLeft(2, '0')}',
          ret: rets[i],
        ),
    ],
  );
}

void main() {
  final fA = _syntheticFund(
    'AAA',
    [for (int i = 0; i < 48; i++) i.isEven ? 0.025 : -0.005],
  );
  final fB = _syntheticFund(
    'BBB',
    [for (int i = 0; i < 48; i++) i.isEven ? -0.004 : 0.022],
  );

  test('Black-Litterman with zero views matches implied equilibrium prior', () {
    final res = runBlackLitterman(
      funds: [fA, fB],
      priorWeights: const [0.5, 0.5],
      views: const [],
      rollingLookbackMonths: 24,
    );

    expect(res.assets.length, 2);
    expect(res.assets[0].posteriorReturn, closeTo(res.assets[0].impliedReturn, 1e-6));
    expect(res.assets[1].posteriorReturn, closeTo(res.assets[1].impliedReturn, 1e-6));
    expect(res.rollingWeights, isNotEmpty);
    final totalRollingW = res.rollingWeights.first.weights.reduce((a, b) => a + b);
    expect(totalRollingW, closeTo(1.0, 1e-4));
  });

  test('Bullish absolute view increases posterior return and optimal weight', () {
    final base = runBlackLitterman(
      funds: [fA, fB],
      priorWeights: const [0.5, 0.5],
      views: const [],
      rollingLookbackMonths: 24,
    );
    final tilted = runBlackLitterman(
      funds: [fA, fB],
      priorWeights: const [0.5, 0.5],
      views: const [
        BlInvestorView(
          type: BlViewType.absolute,
          assetA: 'AAA',
          expectedReturnPct: 24.0,
          confidencePct: 80.0,
        ),
      ],
      rollingLookbackMonths: 24,
    );

    expect(tilted.assets[0].posteriorReturn, greaterThan(base.assets[0].posteriorReturn));
    expect(tilted.assets[0].blWeight, greaterThan(base.assets[0].blWeight));
    expect(tilted.trackingErrorVsPrior, greaterThan(0.0));
  });

  test('Confidence sweep & Bear/Base/Bull scenario matrix produce monotonic shifts', () {
    const views = [
      BlInvestorView(
        type: BlViewType.absolute,
        assetA: 'AAA',
        expectedReturnPct: 22.0,
        confidencePct: 60.0,
      ),
    ];
    final sweep = runBlConfidenceSweep(
      funds: [fA, fB],
      priorWeights: const [0.5, 0.5],
      views: views,
      targetBenchmarkReturn: 0.11,
    );
    expect(sweep.length, 11);
    expect(sweep.last.weights[0], greaterThanOrEqualTo(sweep.first.weights[0]));

    final scenarios = runBlScenarioMatrix(
      funds: [fA, fB],
      priorWeights: const [0.5, 0.5],
      views: views,
    );
    expect(scenarios.length, 3);
    expect(scenarios[2].expectedReturn, greaterThan(scenarios[0].expectedReturn));
  });
}
