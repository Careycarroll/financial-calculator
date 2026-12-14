import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:financial_calculator/engine/factor_engine.dart';
import 'package:financial_calculator/engine/optimization_engine.dart';

void main() {
  group('OptimizationEngine', () {
    test('solveGmvPortfolio matches analytical 2-asset uncorrelated weights (80/20)', () {
      // var1 = 0.01 (vol=10%), var2 = 0.04 (vol=20%), cov=0 => w1 = 0.04 / 0.05 = 0.80
      final gmv = solveGmvPortfolio(
        [0.08, 0.12],
        [
          [0.01, 0.0],
          [0.0, 0.04],
        ],
      );
      expect(gmv.weights[0], closeTo(0.80, 1e-2));
      expect(gmv.weights[1], closeTo(0.20, 1e-2));
    });

    test('solveRiskParityPortfolio equalizes risk contributions', () {
      final erc = solveRiskParityPortfolio(
        [0.08, 0.12],
        [
          [0.01, 0.0],
          [0.0, 0.04],
        ],
      );
      expect(erc.riskContributionsPct[0], closeTo(50.0, 0.5));
      expect(erc.riskContributionsPct[1], closeTo(50.0, 0.5));
    });

    test('computeEfficientFrontierAnalysis produces valid frontier on SCV basket', () {
      final file = File('assets/data/factor_data.json');
      final raw = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final ds = FactorDataset.fromJson(raw);

      final scv = ['IJS', 'IWN', 'RZV', 'VBR']
          .map((t) => ds.preloadedFunds.firstWhere((f) => f.ticker == t))
          .toList();

      final res = computeEfficientFrontierAnalysis(scv, annualRf: 0.03);
      expect(res.frontier.length, greaterThanOrEqualTo(10));
      expect(res.tangency.sharpeRatio, greaterThanOrEqualTo(res.gmv.sharpeRatio - 1e-4));
      expect(res.gmv.volatility, lessThanOrEqualTo(res.equalWeight.volatility + 1e-4));
    });
  });
}
