import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:financial_calculator/engine/factor_engine.dart';
import 'package:financial_calculator/engine/portfolio_backtest_engine.dart';

void main() {
  group('PortfolioBacktestEngine', () {
    test('shouldRebalance respects monthly, quarterly, annual, and none schedules', () {
      expect(shouldRebalance(RebalanceFrequency.none, 12, '2023-12'), isFalse);
      expect(shouldRebalance(RebalanceFrequency.monthly, 1, '2023-02'), isTrue);
      expect(shouldRebalance(RebalanceFrequency.quarterly, 2, '2023-03'), isTrue);
      expect(shouldRebalance(RebalanceFrequency.quarterly, 1, '2023-02'), isFalse);
      expect(shouldRebalance(RebalanceFrequency.annual, 11, '2023-12'), isTrue);
      expect(shouldRebalance(RebalanceFrequency.annual, 5, '2023-06'), isFalse);
    });

    test('runPortfolioBacktest simulates 50/50 IJS+IWN vs VBR empirically', () {
      final file = File('assets/data/factor_data.json');
      final raw = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final ds = FactorDataset.fromJson(raw);

      final ijs = ds.preloadedFunds.firstWhere((f) => f.ticker == 'IJS');
      final iwn = ds.preloadedFunds.firstWhere((f) => f.ticker == 'IWN');
      final vbr = ds.preloadedFunds.firstWhere((f) => f.ticker == 'VBR');

      final res = runPortfolioBacktest(
        holdings: [ijs, iwn],
        weightsPct: {'IJS': 50, 'IWN': 50},
        benchmark: vbr,
        initialBalance: 10000,
        rebalance: RebalanceFrequency.annual,
        annualRf: 0.03,
      );

      expect(res.months, greaterThan(100));
      expect(res.portfolioStats.finalBalance, greaterThan(10000));
      expect(res.portfolioStats.maxDrawdown, lessThan(0));
      expect(res.annualReturns.isNotEmpty, isTrue);
    });
  });
}
