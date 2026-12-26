import 'dart:math' as math;

import 'package:financial_calculator/engine/tail_risk_engine.dart';
import 'package:financial_calculator/models/tool_validation.dart';
import 'package:flutter_test/flutter_test.dart';

List<double> _normalSample(int n, {int seed = 1, double mean = 0.0, double sd = 0.02}) {
  final rng = math.Random(seed);
  final out = <double>[];
  for (int i = 0; i < n; i += 2) {
    final u1 = math.max(rng.nextDouble(), 1e-12);
    final u2 = rng.nextDouble();
    final r = math.sqrt(-2.0 * math.log(u1));
    final th = 2.0 * math.pi * u2;
    out.add(mean + sd * r * math.cos(th));
    if (out.length < n) out.add(mean + sd * r * math.sin(th));
  }
  return out;
}

void main() {
  group('Special functions', () {
    test('normalInverseCdf matches standard critical quantiles', () {
      expect(normalInverseCdf(0.5), closeTo(0.0, 1e-7));
      expect(normalInverseCdf(0.05), closeTo(-1.6448536, 1e-5));
      expect(normalInverseCdf(0.025), closeTo(-1.9599640, 1e-5));
      expect(normalInverseCdf(0.01), closeTo(-2.3263479, 1e-5));
      expect(normalInverseCdf(0.95), closeTo(1.6448536, 1e-5));
    });

    test('studentTCdf matches known df=4 values and symmetry', () {
      expect(studentTCdf(0.0, 4.0), closeTo(0.5, 1e-8));
      // One-sided 95% critical value for df=4 is 2.131847
      expect(studentTCdf(2.131847, 4.0), closeTo(0.95, 1e-4));
      expect(studentTCdf(-2.131847, 4.0), closeTo(0.05, 1e-4));
    });
  });

  group('Cornish-Fisher VaR/CVaR', () {
    test('stays close to Gaussian VaR on near-normal draws', () {
      final data = _normalSample(2000, seed: 7);
      final res = computeCornishFisherVar(data, confidence: 0.95);
      expect(res.cfMonotonic, isTrue);
      expect(res.warning, isNull);
      expect(res.cornishFisherVar, closeTo(res.gaussianVar, 0.004));
      expect(res.historicalCvar, lessThan(res.historicalVar));
    });

    test('flags deeper tail loss than Gaussian on fat-tailed left-skewed series',
        () {
      final data = _normalSample(300, seed: 9, mean: 0.005, sd: 0.02);
      // Inject occasional crash months to create negative skew + fat tails.
      data[10] = -0.18;
      data[55] = -0.15;
      data[120] = -0.22;
      data[210] = -0.16;

      final res = computeCornishFisherVar(data, confidence: 0.99);
      expect(res.moments.skewness, lessThan(0.0));
      expect(res.moments.excessKurtosis, greaterThan(1.0));
      expect(res.cornishFisherVar, lessThan(res.gaussianVar));
      expect(res.nonNormalTailPenalty, greaterThan(0.0));
    });

    test('flags non-monotonic Cornish-Fisher expansion on extreme outliers', () {
      final data = List<double>.filled(100, 0.01);
      data[0] = -0.90;
      data[1] = 0.80;
      final res = computeCornishFisherVar(data, confidence: 0.95);
      expect(res.cfMonotonic, isFalse);
      expect(res.warning, isNotNull);
    });
  });

  group('Bootstrap resampling', () {
    test('is deterministic for a fixed seed', () {
      final data = _normalSample(120, seed: 3);
      final a = runCircularBlockBootstrap(data, iterations: 500, seed: 99);
      final b = runCircularBlockBootstrap(data, iterations: 500, seed: 99);
      expect(a.cumulativeVar, b.cumulativeVar);
      expect(a.cumulativeCvar, b.cumulativeCvar);
      expect(a.meanLag1AbsAutocorr, b.meanLag1AbsAutocorr);
    });

    test('block bootstrap preserves volatility clustering better than IID', () {
      // Alternating calm regime (sd=0.005) and turbulent regime (sd=0.08).
      final calm1 = _normalSample(60, seed: 11, sd: 0.005);
      final wild1 = _normalSample(60, seed: 12, sd: 0.08);
      final calm2 = _normalSample(60, seed: 13, sd: 0.005);
      final wild2 = _normalSample(60, seed: 14, sd: 0.08);
      final series = [...calm1, ...wild1, ...calm2, ...wild2];

      final summary = computeTailRiskSummary(
        series,
        bootstrapIterations: 600,
        blockLength: 10,
        seed: 21,
      );

      expect(
        summary.blockBootstrap.meanLag1AbsAutocorr,
        greaterThan(summary.iidBootstrap.meanLag1AbsAutocorr + 0.15),
      );
    });
  });

  group('Gaussian & Student-t Copula simulation', () {
    test('Student-t copula produces stronger joint lower-tail crash dependence',
        () {
      final a = _normalSample(250, seed: 101, sd: 0.03);
      final noise = _normalSample(250, seed: 102, sd: 0.025);
      final b = [for (int i = 0; i < 250; i++) 0.65 * a[i] + 0.75 * noise[i]];

      final gauss = simulateCopulaReturns(
        assetReturns: [a, b],
        weights: const [0.5, 0.5],
        copulaType: CopulaType.gaussian,
        simulations: 6000,
        seed: 77,
      );
      final tCop = simulateCopulaReturns(
        assetReturns: [a, b],
        weights: const [0.5, 0.5],
        copulaType: CopulaType.studentT,
        degreesOfFreedom: 4.0,
        simulations: 6000,
        seed: 77,
      );

      expect(
        tCop.avgLowerTailCoExceedance5,
        greaterThan(gauss.avgLowerTailCoExceedance5),
      );
      expect(tCop.portfolioCvar, lessThan(tCop.portfolioVar));
    });

    test('validates inputs with ToolValidationException', () {
      expect(
        () => computeCornishFisherVar(const [0.01, 0.02]),
        throwsA(isA<ToolValidationException>()),
      );
      expect(
        () => computeCornishFisherVar(_normalSample(20), confidence: 1.5),
        throwsA(isA<ToolValidationException>()),
      );
      expect(
        () => runCircularBlockBootstrap(_normalSample(20), blockLength: 0),
        throwsA(isA<ToolValidationException>()),
      );
      expect(
        () => simulateCopulaReturns(
          assetReturns: [_normalSample(20), _normalSample(20)],
          weights: const [0.5, 0.5],
          copulaType: CopulaType.studentT,
          degreesOfFreedom: 2.0,
        ),
        throwsA(isA<ToolValidationException>()),
      );
    });
  });
}
