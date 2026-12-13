import 'dart:math' as math;
import 'capm_engine.dart';
import 'factor_engine.dart';

class TrailingPeriodRow {
  final String label;
  final int months;
  final double fundReturn;
  final double benchReturn;
  final double excessReturn;
  final double trackingError;
  final double informationRatio;
  final double alpha;
  final double beta;
  final double rSquared;

  const TrailingPeriodRow({
    required this.label,
    required this.months,
    required this.fundReturn,
    required this.benchReturn,
    required this.excessReturn,
    required this.trackingError,
    required this.informationRatio,
    required this.alpha,
    required this.beta,
    required this.rSquared,
  });
}

class RollingManagerPoint {
  final String date;
  final double excessReturn;
  final double trackingError;
  final double informationRatio;

  const RollingManagerPoint({
    required this.date,
    required this.excessReturn,
    required this.trackingError,
    required this.informationRatio,
  });
}

class ManagerAnalysisResult {
  final List<TrailingPeriodRow> trailing;
  final List<RollingManagerPoint> rolling;
  final double monthlyWinRate;

  const ManagerAnalysisResult({
    required this.trailing,
    required this.rolling,
    required this.monthlyWinRate,
  });
}

({double trackingError, double meanExcess}) calculateTrackingError(
  List<double> excessReturns,
) {
  final n = excessReturns.length;
  if (n < 2) return (trackingError: 0.0, meanExcess: 0.0);

  final mean = excessReturns.reduce((a, b) => a + b) / n;
  final variance =
      excessReturns.fold<double>(0.0, (acc, r) => acc + math.pow(r - mean, 2)) /
          (n - 1);
  final te = math.sqrt(math.max(0.0, variance)) * math.sqrt(12.0);
  return (trackingError: te, meanExcess: mean);
}

List<TrailingPeriodRow> computeTrailingPerformance(
  List<AlignedReturnPair> pairs, {
  double annualRf = 0.03,
}) {
  final n = pairs.length;
  if (n < 3) return const [];

  final windows = [
    (label: '1 Year', months: 12),
    (label: '3 Years', months: 36),
    (label: '5 Years', months: 60),
    (label: '10 Years', months: 120),
    (label: 'Full Period', months: n),
  ];

  final rows = <TrailingPeriodRow>[];
  for (final w in windows) {
    if (w.months > n) continue;
    final slice = pairs.sublist(n - w.months);
    final k = slice.length;
    final years = k / 12.0;

    double fundComp = 1.0;
    double benchComp = 1.0;
    final diffs = <double>[];
    for (final p in slice) {
      fundComp *= (1.0 + p.rFund);
      benchComp *= (1.0 + p.rBench);
      diffs.add(p.rFund - p.rBench);
    }

    final fundCagr = math.pow(math.max(1e-9, fundComp), 1.0 / years).toDouble() - 1.0;
    final benchCagr = math.pow(math.max(1e-9, benchComp), 1.0 / years).toDouble() - 1.0;
    final teData = calculateTrackingError(diffs);
    final excess = fundCagr - benchCagr;
    final ir = teData.trackingError > 1e-6 ? excess / teData.trackingError : 0.0;
    final capm = runCapmRegression(slice, annualRf: annualRf);

    rows.add(
      TrailingPeriodRow(
        label: w.label,
        months: k,
        fundReturn: fundCagr,
        benchReturn: benchCagr,
        excessReturn: excess,
        trackingError: teData.trackingError,
        informationRatio: ir,
        alpha: capm.annualizedAlpha,
        beta: capm.beta,
        rSquared: capm.rSquared,
      ),
    );
  }
  return rows;
}

List<RollingManagerPoint> computeRollingManagerMetrics(
  List<AlignedReturnPair> pairs, {
  int windowMonths = 36,
}) {
  final n = pairs.length;
  if (n < windowMonths) return const [];

  final results = <RollingManagerPoint>[];
  final years = windowMonths / 12.0;

  for (int i = windowMonths - 1; i < n; i++) {
    final slice = pairs.sublist(i - windowMonths + 1, i + 1);
    double fundComp = 1.0;
    double benchComp = 1.0;
    final diffs = <double>[];

    for (final p in slice) {
      fundComp *= (1.0 + p.rFund);
      benchComp *= (1.0 + p.rBench);
      diffs.add(p.rFund - p.rBench);
    }

    final fundCagr = math.pow(math.max(1e-9, fundComp), 1.0 / years).toDouble() - 1.0;
    final benchCagr = math.pow(math.max(1e-9, benchComp), 1.0 / years).toDouble() - 1.0;
    final excessAnnual = fundCagr - benchCagr;
    final teData = calculateTrackingError(diffs);
    final ir = teData.trackingError > 1e-6 ? excessAnnual / teData.trackingError : 0.0;

    results.add(
      RollingManagerPoint(
        date: pairs[i].date,
        excessReturn: excessAnnual,
        trackingError: teData.trackingError,
        informationRatio: ir,
      ),
    );
  }
  return results;
}

ManagerAnalysisResult analyzeManagerPerformance(
  FactorFund manager,
  FactorFund benchmark, {
  double annualRf = 0.03,
  int rollingMonths = 36,
  int? maxMonths,
}) {
  final pairs = alignFundAndBenchmark(
    manager.returns,
    benchmark.returns,
    maxMonths: maxMonths,
  );
  if (pairs.length < 3) {
    return const ManagerAnalysisResult(
      trailing: [],
      rolling: [],
      monthlyWinRate: 0.0,
    );
  }
  final wins = pairs.where((p) => p.rFund > p.rBench).length;
  return ManagerAnalysisResult(
    trailing: computeTrailingPerformance(pairs, annualRf: annualRf),
    rolling: computeRollingManagerMetrics(pairs, windowMonths: rollingMonths),
    monthlyWinRate: wins / pairs.length,
  );
}

// -------------------------------------------------------------------
// Factor Exposure Style-Matching Optimizer
// -------------------------------------------------------------------

List<double> projectOntoSimplex(List<double> v) {
  final n = v.length;
  if (n == 0) return const [];
  if (n == 1) return const [1.0];

  final u = List<double>.from(v)..sort((a, b) => b.compareTo(a));
  double cssv = 0.0;
  int rho = 0;
  for (int i = 0; i < n; i++) {
    cssv += u[i];
    if (u[i] + (1.0 - cssv) / (i + 1) > 0) {
      rho = i;
    }
  }

  double sumUptoRho = 0.0;
  for (int i = 0; i <= rho; i++) {
    sumUptoRho += u[i];
  }
  final theta = (sumUptoRho - 1.0) / (rho + 1);
  return [for (final val in v) math.max(0.0, val - theta)];
}

class MatchExposuresResult {
  final List<double> weights;
  final List<double> matchedBetas;
  final double rmse;

  const MatchExposuresResult({
    required this.weights,
    required this.matchedBetas,
    required this.rmse,
  });
}

/// Solves min_w || betaTarget - B * w ||_2^2 subject to sum(w) = 1, w >= 0.
/// [candidateBetas] is K factors x M candidate funds.
MatchExposuresResult solveMatchExposures(
  List<double> targetBetas,
  List<List<double>> candidateBetas, {
  List<double>? factorWeights,
  int maxIterations = 250,
  double tol = 1e-8,
}) {
  final k = targetBetas.length;
  final m = candidateBetas.isNotEmpty ? candidateBetas[0].length : 0;
  if (k == 0 || m == 0) {
    throw StateError('Candidate funds and target betas must not be empty.');
  }

  final fWeights = factorWeights ?? List<double>.filled(k, 1.0);
  var w = List<double>.filled(m, 1.0 / m);

  double frobSq = 0.0;
  for (int j = 0; j < m; j++) {
    for (int l = 0; l < m; l++) {
      double btb = 0.0;
      for (int f = 0; f < k; f++) {
        btb += candidateBetas[f][j] * fWeights[f] * candidateBetas[f][l];
      }
      frobSq += btb * btb;
    }
  }
  final stepSize = 1.0 / math.max(0.1, math.sqrt(frobSq));
  double prevLoss = double.infinity;

  for (int iter = 0; iter < maxIterations; iter++) {
    final syn = List<double>.filled(k, 0.0);
    for (int f = 0; f < k; f++) {
      double sum = 0.0;
      for (int j = 0; j < m; j++) {
        sum += candidateBetas[f][j] * w[j];
      }
      syn[f] = sum;
    }

    double loss = 0.0;
    for (int f = 0; f < k; f++) {
      final d = syn[f] - targetBetas[f];
      loss += fWeights[f] * d * d;
    }
    if ((prevLoss - loss).abs() < tol) break;
    prevLoss = loss;

    final nextV = List<double>.filled(m, 0.0);
    for (int j = 0; j < m; j++) {
      double grad = 0.0;
      for (int f = 0; f < k; f++) {
        grad += candidateBetas[f][j] * fWeights[f] * (syn[f] - targetBetas[f]);
      }
      nextV[j] = w[j] - stepSize * grad;
    }
    w = projectOntoSimplex(nextV);
  }

  final matched = List<double>.filled(k, 0.0);
  double sqErr = 0.0;
  for (int f = 0; f < k; f++) {
    double sum = 0.0;
    for (int j = 0; j < m; j++) {
      sum += candidateBetas[f][j] * w[j];
    }
    matched[f] = sum;
    sqErr += math.pow(sum - targetBetas[f], 2);
  }

  return MatchExposuresResult(
    weights: w,
    matchedBetas: matched,
    rmse: math.sqrt(sqErr / k),
  );
}
