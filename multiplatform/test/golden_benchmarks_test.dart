import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:financial_calculator/models/golden_benchmarks.dart';

void main() {
  group('GoldenBenchmarks', () {
    test('exposes all built-in benchmarks and supports lookup by id', () {
      expect(GoldenBenchmarks.all.length, 3);
      expect(
        GoldenBenchmarks.byId('textbook_capm_exact'),
        same(GoldenBenchmarks.textbookCapm),
      );
      expect(GoldenBenchmarks.byId('nonexistent'), isNull);
    });

    test('textbook CAPM series satisfies exact beta=1.2 identity', () {
      const bench = GoldenBenchmarks.textbookCapm;
      final mkt = (bench.inputs['marketExcessReturns'] as List).cast<double>();
      final port =
          (bench.inputs['portfolioExcessReturns'] as List).cast<double>();
      expect(mkt.length, port.length);
      for (var i = 0; i < mkt.length; i++) {
        expect(port[i], closeTo(1.2 * mkt[i], 1e-9));
      }
      expect(
        bench.verify({'beta': 1.2, 'alpha': 0.0, 'rSquared': 1.0}),
        isEmpty,
      );
    });

    test('fama-french miniature series matches exact 3-factor loadings', () {
      const bench = GoldenBenchmarks.famaFrenchMini;
      final mkt = (bench.inputs['mktRf'] as List).cast<double>();
      final smb = (bench.inputs['smb'] as List).cast<double>();
      final hml = (bench.inputs['hml'] as List).cast<double>();
      final port =
          (bench.inputs['portfolioExcessReturns'] as List).cast<double>();
      for (var i = 0; i < mkt.length; i++) {
        final expected = 1.0 * mkt[i] + 0.5 * smb[i] - 0.3 * hml[i];
        expect(port[i], closeTo(expected, 1e-9));
      }
    });

    test('two-asset zero-correlation benchmark verifies volatility and Sharpe', () {
      const bench = GoldenBenchmarks.twoAssetZeroCorr;
      final vol = 0.20 / math.sqrt(2);
      final sharpe = (0.10 - 0.02) / vol;
      expect(
        bench.verify({
          'annualReturn': 0.10,
          'volatility': vol,
          'sharpe': sharpe,
        }),
        isEmpty,
      );
      final failures = bench.verify({'annualReturn': 0.10, 'volatility': 0.20});
      expect(failures.keys, containsAll(['volatility', 'sharpe']));
    });
  });
}
