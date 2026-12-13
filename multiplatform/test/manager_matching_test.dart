import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:financial_calculator/engine/factor_engine.dart';
import 'package:financial_calculator/engine/manager_matching_engine.dart';

void main() {
  group('Manager & Factor Matching Engine', () {
    test('projectOntoSimplex produces non-negative weights summing to 1.0', () {
      final w = projectOntoSimplex([0.8, -0.3, 0.5]);
      final sum = w.reduce((a, b) => a + b);
      expect(sum, closeTo(1.0, 1e-9));
      for (final x in w) {
        expect(x, greaterThanOrEqualTo(0.0));
      }
    });

    test('solveMatchExposures concentrates weight on exact-matching candidate', () {
      // Target: [1.0, 0.7, 0.3], Candidates: [A=(1.0,0.7,0.3), B=(1.0,-0.2,-0.1)]
      final res = solveMatchExposures(
        [1.0, 0.7, 0.3],
        [
          [1.0, 1.0],
          [0.7, -0.2],
          [0.3, -0.1],
        ],
      );
      expect(res.weights[0], greaterThan(0.95));
      expect(res.rmse, lessThan(0.05));
    });

    test('analyzeManagerPerformance computes trailing & rolling metrics on IJS vs IWN', () {
      final file = File('assets/data/factor_data.json');
      final raw = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final ds = FactorDataset.fromJson(raw);

      final ijs = ds.preloadedFunds.firstWhere((f) => f.ticker == 'IJS');
      final iwn = ds.preloadedFunds.firstWhere((f) => f.ticker == 'IWN');

      final res = analyzeManagerPerformance(ijs, iwn, annualRf: 0.03);
      expect(res.trailing.isNotEmpty, isTrue);
      expect(res.rolling.isNotEmpty, isTrue);
      expect(res.monthlyWinRate, inInclusiveRange(0.0, 1.0));
    });
  });
}
