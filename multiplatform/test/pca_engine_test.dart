import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:financial_calculator/engine/factor_engine.dart';
import 'package:financial_calculator/engine/pca_engine.dart';

void main() {
  group('PcaEngine unit tests', () {
    test('jacobiEigenvalues recovers exact eigenvalues for 2x2 symmetric matrix', () {
      final res = jacobiEigenvalues([
        [2.0, 1.0],
        [1.0, 2.0],
      ]);
      expect(res.eigenvalues[0], closeTo(3.0, 1e-9));
      expect(res.eigenvalues[1], closeTo(1.0, 1e-9));
    });

    test('PCA on SCV basket produces valid variance decomposition', () {
      final file = File('assets/data/factor_data.json');
      final raw = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final ds = FactorDataset.fromJson(raw);

      final scv = ['IJS', 'IWN', 'RZV', 'VBR']
          .map((t) => ds.preloadedFunds.firstWhere((f) => f.ticker == t))
          .toList();

      final pca = runPrincipalComponentAnalysis(scv);
      final sumVar = pca.varianceRatios.reduce((a, b) => a + b);
      expect(sumVar, closeTo(1.0, 1e-6));
      expect(pca.pc1Pct, greaterThan(75.0));
      expect(pca.kaiserCount, greaterThanOrEqualTo(1));
    });
  });
}
