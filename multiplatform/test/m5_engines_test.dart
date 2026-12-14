import 'package:flutter_test/flutter_test.dart';
import 'package:financial_calculator/engine/dca_engine.dart';
import 'package:financial_calculator/engine/factor_engine.dart';
import 'package:financial_calculator/engine/tactical_engine.dart';
import 'package:financial_calculator/engine/timeseries_engine.dart';

FactorFund _fund(String ticker, List<double> rets) {
  return FactorFund(
    ticker: ticker,
    name: ticker,
    returns: [
      for (int i = 0; i < rets.length; i++)
        MonthlyReturnPoint(
          date: '${2021 + i ~/ 12}-${((i % 12) + 1).toString().padLeft(2, '0')}',
          ret: rets[i],
        ),
    ],
  );
}

void main() {
  final spy = _fund('SPY', [for (int i = 0; i < 48; i++) i % 5 == 0 ? -0.04 : 0.02]);
  final tlt = _fund('TLT', [for (int i = 0; i < 48; i++) i % 5 == 0 ? 0.03 : 0.002]);
  final gld = _fund('GLD', [for (int i = 0; i < 48; i++) i.isEven ? 0.015 : -0.005]);

  test('Tactical backtest evaluates all 6 models cleanly', () {
    final res = runTacticalBacktest(
      riskFunds: [spy, gld],
      safeHavenFund: tlt,
      model: TacticalModel.dualMomentum,
      lookbackMonths: 6,
    );
    expect(res.dates.length, 48);
    expect(res.modelComparison.length, TacticalModel.values.length);
    expect(res.tacticalGrowth.length, 48);
    expect(res.tacticalSharpe.isFinite, isTrue);
  });

  test('DCA vs Lump Sum computes curves, IRR, and rolling win rate', () {
    final res = runDcaComparison(
      funds: [spy, tlt],
      totalCapital: 120000,
      dcaMonths: 12,
    );
    expect(res.lumpSumCurve.length, 48);
    expect(res.dcaTotalCurve.length, 48);
    expect(res.rollingStats.windowCount, greaterThan(5));
    expect(res.perFundRows.length, 2);
    expect(res.dcaIrr.isFinite, isTrue);
  });

  test('Time-series workbench computes rolling series and tail-risk moments', () {
    final res = computeTimeSeriesWorkbench(
      funds: [spy, gld],
      focusTicker: 'SPY',
      rollingWindowMonths: 12,
    );
    expect(res.tailRiskRows.length, 2);
    expect(res.rollingSeries.first.rollingSharpe.length, 37);
    expect(res.tailRiskRows.first.var95Monthly, lessThan(0));
    expect(res.tailRiskRows.first.cvar95Monthly, lessThanOrEqualTo(res.tailRiskRows.first.var95Monthly));
    expect(res.focusMonthlyReturnsPct.length, 48);
  });
}
