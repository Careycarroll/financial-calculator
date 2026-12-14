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

class ManagerSeriesPoint {
  final String date;
  final double monthlyExcess;
  final double fundWealth;
  final double benchWealth;
  final double fundDrawdown;
  final double benchDrawdown;

  const ManagerSeriesPoint({
    required this.date,
    required this.monthlyExcess,
    required this.fundWealth,
    required this.benchWealth,
    required this.fundDrawdown,
    required this.benchDrawdown,
  });
}

class AnnualExcessRow {
  final String year;
  final double fundReturn;
  final double benchReturn;
  final double excessReturn;

  const AnnualExcessRow({
    required this.year,
    required this.fundReturn,
    required this.benchReturn,
    required this.excessReturn,
  });
}

class ManagerAnalysisResult {
  final List<TrailingPeriodRow> trailing;
  final List<RollingManagerPoint> rolling;
  final List<ManagerSeriesPoint> series;
  final List<AnnualExcessRow> annual;
  final double monthlyWinRate;

  const ManagerAnalysisResult({
    required this.trailing,
    required this.rolling,
    required this.series,
    required this.annual,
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
      series: [],
      annual: [],
      monthlyWinRate: 0.0,
    );
  }
  final wins = pairs.where((p) => p.rFund > p.rBench).length;

  // Wealth, Drawdown & Monthly Excess series ($10,000 starting value)
  final series = <ManagerSeriesPoint>[];
  double fVal = 10000.0;
  double bVal = 10000.0;
  double fPeak = 10000.0;
  double bPeak = 10000.0;

  final byYear = <String, List<AlignedReturnPair>>{};
  for (final p in pairs) {
    fVal *= (1.0 + p.rFund);
    bVal *= (1.0 + p.rBench);
    fPeak = math.max(fPeak, fVal);
    bPeak = math.max(bPeak, bVal);
    series.add(ManagerSeriesPoint(
      date: p.date,
      monthlyExcess: p.rFund - p.rBench,
      fundWealth: fVal,
      benchWealth: bVal,
      fundDrawdown: (fVal - fPeak) / fPeak,
      benchDrawdown: (bVal - bPeak) / bPeak,
    ));
    final yr = p.date.length >= 4 ? p.date.substring(0, 4) : p.date;
    byYear.putIfAbsent(yr, () => []).add(p);
  }

  final years = byYear.keys.toList()..sort();
  final annual = <AnnualExcessRow>[];
  for (final yr in years) {
    double fYr = 1.0;
    double bYr = 1.0;
    for (final p in byYear[yr]!) {
      fYr *= (1.0 + p.rFund);
      bYr *= (1.0 + p.rBench);
    }
    final fRet = fYr - 1.0;
    final bRet = bYr - 1.0;
    annual.add(AnnualExcessRow(
      year: yr,
      fundReturn: fRet,
      benchReturn: bRet,
      excessReturn: fRet - bRet,
    ));
  }

  return ManagerAnalysisResult(
    trailing: computeTrailingPerformance(pairs, annualRf: annualRf),
    rolling: computeRollingManagerMetrics(pairs, windowMonths: rollingMonths),
    series: series,
    annual: annual,
    monthlyWinRate: wins / pairs.length,
  );
}

class TailRiskMetrics {
  final double arithmeticMeanAnnual;
  final double geometricMeanAnnual;
  final double downsideDeviationAnnual;
  final double skewness;
  final double excessKurtosis;
  final double historicalVar95Monthly;
  final double cvar95Monthly;
  final double positiveMonthsPct;

  const TailRiskMetrics({
    required this.arithmeticMeanAnnual,
    required this.geometricMeanAnnual,
    required this.downsideDeviationAnnual,
    required this.skewness,
    required this.excessKurtosis,
    required this.historicalVar95Monthly,
    required this.cvar95Monthly,
    required this.positiveMonthsPct,
  });
}

TailRiskMetrics computeTailRiskMetrics(
  List<double> returns, {
  double annualRf = 0.03,
}) {
  final n = returns.length;
  if (n < 3) {
    return const TailRiskMetrics(
      arithmeticMeanAnnual: 0,
      geometricMeanAnnual: 0,
      downsideDeviationAnnual: 0,
      skewness: 0,
      excessKurtosis: 0,
      historicalVar95Monthly: 0,
      cvar95Monthly: 0,
      positiveMonthsPct: 0,
    );
  }

  final mean = returns.reduce((a, b) => a + b) / n;
  final arithAnnual = math.pow(1.0 + mean, 12).toDouble() - 1.0;

  double comp = 1.0;
  for (final r in returns) {
    comp *= (1.0 + r);
  }
  final geoAnnual = math.pow(math.max(1e-9, comp), 12.0 / n).toDouble() - 1.0;

  final variance = returns.fold<double>(0.0, (s, r) => s + math.pow(r - mean, 2)) / (n - 1);
  final stdev = math.sqrt(math.max(0.0, variance));

  final monthlyRf = annualRf / 12.0;
  final downVar = returns.fold<double>(0.0, (s, r) {
        final d = math.min(0.0, r - monthlyRf);
        return s + d * d;
      }) /
      n;
  final downsideAnnual = math.sqrt(downVar) * math.sqrt(12.0);

  double m3 = 0.0;
  double m4 = 0.0;
  if (stdev > 1e-9) {
    for (final r in returns) {
      final z = (r - mean) / stdev;
      m3 += z * z * z;
      m4 += z * z * z * z;
    }
    m3 /= n;
    m4 = (m4 / n) - 3.0;
  }

  final sorted = List<double>.from(returns)..sort();
  final varIdx = math.max(0, (n * 0.05).floor() - 1);
  final var95 = sorted[varIdx];
  final tailSlice = sorted.sublist(0, varIdx + 1);
  final cvar95 = tailSlice.reduce((a, b) => a + b) / tailSlice.length;
  final posPct = (returns.where((r) => r > 0).length / n) * 100.0;

  return TailRiskMetrics(
    arithmeticMeanAnnual: arithAnnual,
    geometricMeanAnnual: geoAnnual,
    downsideDeviationAnnual: downsideAnnual,
    skewness: m3,
    excessKurtosis: m4,
    historicalVar95Monthly: var95,
    cvar95Monthly: cvar95,
    positiveMonthsPct: posPct,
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
