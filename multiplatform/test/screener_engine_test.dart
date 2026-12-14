import 'package:flutter_test/flutter_test.dart';
import 'package:financial_calculator/engine/factor_engine.dart';
import 'package:financial_calculator/engine/screener_engine.dart';

FactorFund _makeFund(String ticker, List<double> rets) {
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
  final bench = _makeFund('BENCH', [for (int i = 0; i < 36; i++) 0.008]);
  final highSharpe = _makeFund(
    'HIGH',
    [for (int i = 0; i < 36; i++) i.isEven ? 0.025 : 0.008],
  );
  final volatileLow = _makeFund(
    'LOW',
    [for (int i = 0; i < 36; i++) i.isEven ? 0.04 : -0.035],
  );

  test('screenAndRankFunds ranks higher Sharpe fund first and filters by minSharpe', () {
    final all = screenAndRankFunds(
      funds: [volatileLow, highSharpe],
      benchmark: bench,
      sortBy: ScreenerSortField.sharpe,
    );
    expect(all.length, 2);
    expect(all.first.ticker, 'HIGH');

    final allAsc = screenAndRankFunds(
      funds: [volatileLow, highSharpe],
      benchmark: bench,
      sortBy: ScreenerSortField.sharpe,
      sortAscending: true,
    );
    expect(allAsc.first.ticker, 'LOW');

    final byTickerAsc = screenAndRankFunds(
      funds: [volatileLow, highSharpe],
      benchmark: bench,
      sortBy: ScreenerSortField.ticker,
      sortAscending: true,
    );
    expect(byTickerAsc.first.ticker, 'HIGH');
    expect(all.last.calmar, greaterThan(0));
    expect(all.first.qualityScore, greaterThan(all.last.qualityScore));

    final searched = screenAndRankFunds(
      funds: [volatileLow, highSharpe],
      benchmark: bench,
      searchQuery: 'low',
    );
    expect(searched.length, 1);
    expect(searched.first.ticker, 'LOW');

    final filtered = screenAndRankFunds(
      funds: [volatileLow, highSharpe],
      benchmark: bench,
      minSharpe: 1.0,
    );
    expect(filtered.length, 1);
    expect(filtered.first.ticker, 'HIGH');
  });

  test('computeCorrelationBreakdown identifies inversely correlated diversifiers', () {
    final up = _makeFund('UP', [for (int i = 0; i < 24; i++) i.isEven ? 0.03 : -0.01]);
    final down = _makeFund('DN', [for (int i = 0; i < 24; i++) i.isEven ? -0.01 : 0.03]);

    final res = computeCorrelationBreakdown([up, down], rollingWindowMonths: 12);
    expect(res.lowestPairs.length, 1);
    expect(res.lowestPairs.first.correlation, closeTo(-1.0, 1e-4));
    expect(res.effectiveBets, closeTo(1.0, 1e-4));
    expect(res.rollingDates.length, greaterThan(5));

    // Orthogonal assets -> 2 independent bets
    final orthA = _makeFund('OA', [for (int i = 0; i < 24; i++) i % 2 == 0 ? 0.02 : -0.02]);
    final orthB = _makeFund('OB', [for (int i = 0; i < 24; i++) (i ~/ 2) % 2 == 0 ? 0.02 : -0.02]);
    final orthRes = computeCorrelationBreakdown([orthA, orthB]);
    expect(orthRes.effectiveBets, closeTo(2.0, 0.1));

    final downOnly = computeCorrelationBreakdown(
      [up, down],
      benchmark: up,
      regime: CorrelationRegime.down,
    );
    expect(downOnly.sampleMonths, 12);
  });
}
