import 'dart:math' as math;
import 'dart:typed_data';

import '../models/engine_execution_limits.dart';
import '../models/tool_validation.dart';

/// Copula dependence family for multivariate tail-risk simulation.
enum CopulaType {
  gaussian(label: 'Gaussian Copula'),
  studentT(label: 'Student-t Copula');

  final String label;

  const CopulaType({required this.label});
}

/// Sample distribution moments and serial-dependence diagnostics.
class DistributionMoments {
  final int count;
  final double mean;
  final double stdDev;
  final double skewness;

  /// Excess kurtosis (0.0 for a normal distribution; > 0 indicates fat tails).
  final double excessKurtosis;
  final double lag1Autocorr;

  /// Lag-1 autocorrelation of `|r_t - mean|` (volatility clustering measure).
  final double lag1AbsAutocorr;

  const DistributionMoments({
    required this.count,
    required this.mean,
    required this.stdDev,
    required this.skewness,
    required this.excessKurtosis,
    required this.lag1Autocorr,
    required this.lag1AbsAutocorr,
  });
}

/// Parametric (Gaussian & Cornish-Fisher) vs. historical VaR/CVaR snapshot.
class CornishFisherResult {
  final double confidence;
  final double gaussianZ;
  final double cornishFisherZ;
  final double gaussianVar;
  final double gaussianCvar;
  final double cornishFisherVar;
  final double historicalVar;
  final double historicalCvar;
  final bool cfMonotonic;
  final String? warning;
  final DistributionMoments moments;

  const CornishFisherResult({
    required this.confidence,
    required this.gaussianZ,
    required this.cornishFisherZ,
    required this.gaussianVar,
    required this.gaussianCvar,
    required this.cornishFisherVar,
    required this.historicalVar,
    required this.historicalCvar,
    required this.cfMonotonic,
    this.warning,
    required this.moments,
  });

  /// Positive when Cornish-Fisher detects deeper tail loss than Gaussian.
  double get nonNormalTailPenalty => gaussianVar - cornishFisherVar;
}

/// Result from univariate IID or circular block bootstrap resampling.
class BootstrapRiskResult {
  final bool isBlockBootstrap;
  final int blockLength;
  final int iterations;
  final int horizonLength;
  final double confidence;
  final double periodVar;
  final double periodCvar;
  final double cumulativeVar;
  final double cumulativeCvar;
  final double meanLag1AbsAutocorr;

  const BootstrapRiskResult({
    required this.isBlockBootstrap,
    required this.blockLength,
    required this.iterations,
    required this.horizonLength,
    required this.confidence,
    required this.periodVar,
    required this.periodCvar,
    required this.cumulativeVar,
    required this.cumulativeCvar,
    required this.meanLag1AbsAutocorr,
  });
}

/// Result from multivariate Gaussian or Student-t copula simulation.
class CopulaSimulationResult {
  final CopulaType copulaType;
  final double degreesOfFreedom;
  final int assetCount;
  final int simulations;
  final double confidence;
  final double portfolioVar;
  final double portfolioCvar;
  final double portfolioMean;
  final double portfolioStdDev;

  /// Average empirical probability that two assets simultaneously fall in
  /// their worst 5% tail (`P(U_i <= 0.05 && U_j <= 0.05)`).
  final double avgLowerTailCoExceedance5;

  const CopulaSimulationResult({
    required this.copulaType,
    required this.degreesOfFreedom,
    required this.assetCount,
    required this.simulations,
    required this.confidence,
    required this.portfolioVar,
    required this.portfolioCvar,
    required this.portfolioMean,
    required this.portfolioStdDev,
    required this.avgLowerTailCoExceedance5,
  });
}

/// Unified comparison across normal, Cornish-Fisher, historical, IID bootstrap,
/// and circular block bootstrap tail-risk estimators.
class TailRiskSummary {
  final CornishFisherResult parametricAndHistorical;
  final BootstrapRiskResult iidBootstrap;
  final BootstrapRiskResult blockBootstrap;

  const TailRiskSummary({
    required this.parametricAndHistorical,
    required this.iidBootstrap,
    required this.blockBootstrap,
  });
}

// ---------------------------------------------------------------------------
// Special functions (Acklam inverse normal, normal PDF/CDF, Student-t CDF)
// ---------------------------------------------------------------------------

/// Peter Acklam's rational approximation for the inverse standard normal CDF.
/// Accurate to ~1.15e-9 across `(0, 1)`.
double normalInverseCdf(double p) {
  if (!p.isFinite || p <= 0.0 || p >= 1.0) {
    throw ToolValidationException(
      code: ToolErrorCodes.invalidBounds,
      field: 'confidence',
      message: 'Probability must lie strictly inside (0, 1), got $p.',
    );
  }
  const a1 = -3.969683028665376e+01;
  const a2 = 2.209460984245205e+02;
  const a3 = -2.759285104469687e+02;
  const a4 = 1.383577518672690e+02;
  const a5 = -3.066479806614716e+01;
  const a6 = 2.506628277459239e+00;

  const b1 = -5.447609879822406e+01;
  const b2 = 1.615858368580409e+02;
  const b3 = -1.556989798598866e+02;
  const b4 = 6.680131188771972e+01;
  const b5 = -1.328068155288572e+01;

  const c1 = -7.784894002430293e-03;
  const c2 = -3.223964580411365e-01;
  const c3 = -2.400758277161838e+00;
  const c4 = -2.549732539343734e+00;
  const c5 = 4.374664141464968e+00;
  const c6 = 2.938163982698783e+00;

  const d1 = 7.784695709041462e-03;
  const d2 = 3.224671290700398e-01;
  const d3 = 2.445134137142996e+00;
  const d4 = 3.754408661907416e+00;

  const pLow = 0.02425;
  const pHigh = 1.0 - pLow;

  if (p < pLow) {
    final q = math.sqrt(-2.0 * math.log(p));
    return (((((c1 * q + c2) * q + c3) * q + c4) * q + c5) * q + c6) /
        ((((d1 * q + d2) * q + d3) * q + d4) * q + 1.0);
  } else if (p <= pHigh) {
    final q = p - 0.5;
    final r = q * q;
    return (((((a1 * r + a2) * r + a3) * r + a4) * r + a5) * r + a6) *
        q /
        (((((b1 * r + b2) * r + b3) * r + b4) * r + b5) * r + 1.0);
  } else {
    final q = math.sqrt(-2.0 * math.log(1.0 - p));
    return -(((((c1 * q + c2) * q + c3) * q + c4) * q + c5) * q + c6) /
        ((((d1 * q + d2) * q + d3) * q + d4) * q + 1.0);
  }
}

double normalPdf(double z) =>
    math.exp(-0.5 * z * z) / math.sqrt(2.0 * math.pi);

/// Standard normal CDF via Abramowitz & Stegun 7.1.26 (`~1.5e-7` accuracy).
double normalCdf(double z) {
  final sign = z < 0 ? -1.0 : 1.0;
  final x = z.abs() / math.sqrt(2.0);
  const p = 0.3275911;
  const a1 = 0.254829592;
  const a2 = -0.284496736;
  const a3 = 1.421413741;
  const a4 = -1.453152027;
  const a5 = 1.061405429;
  final t = 1.0 / (1.0 + p * x);
  final erf =
      1.0 - (((((a5 * t + a4) * t) + a3) * t + a2) * t + a1) * t * math.exp(-x * x);
  return 0.5 * (1.0 + sign * erf);
}

double _logGamma(double x) {
  const c = [
    76.18009172947146,
    -86.50532032941677,
    24.01409824083091,
    -1.231739572450155,
    0.1208650973866179e-2,
    -0.5395239384953e-5,
  ];
  var y = x;
  var tmp = x + 5.5;
  tmp -= (x + 0.5) * math.log(tmp);
  var ser = 1.000000000190015;
  for (final coef in c) {
    y += 1.0;
    ser += coef / y;
  }
  return -tmp + math.log(2.5066282746310005 * ser / x);
}

double _betaContinuedFraction(double a, double b, double x) {
  const maxIter = 200;
  const eps = 3.0e-12;
  const fpMin = 1.0e-30;
  final qab = a + b;
  final qap = a + 1.0;
  final qam = a - 1.0;
  var c = 1.0;
  var d = 1.0 - qab * x / qap;
  if (d.abs() < fpMin) d = fpMin;
  d = 1.0 / d;
  var h = d;
  for (int m = 1; m <= maxIter; m++) {
    final m2 = 2 * m;
    var aa = m * (b - m) * x / ((qam + m2) * (a + m2));
    d = 1.0 + aa * d;
    if (d.abs() < fpMin) d = fpMin;
    c = 1.0 + aa / c;
    if (c.abs() < fpMin) c = fpMin;
    d = 1.0 / d;
    h *= d * c;
    aa = -(a + m) * (qab + m) * x / ((a + m2) * (qap + m2));
    d = 1.0 + aa * d;
    if (d.abs() < fpMin) d = fpMin;
    c = 1.0 + aa / c;
    if (c.abs() < fpMin) c = fpMin;
    d = 1.0 / d;
    final del = d * c;
    h *= del;
    if ((del - 1.0).abs() <= eps) break;
  }
  return h;
}

double _regularizedIncompleteBeta(double x, double a, double b) {
  if (x <= 0.0) return 0.0;
  if (x >= 1.0) return 1.0;
  final bt = math.exp(
    _logGamma(a + b) -
        _logGamma(a) -
        _logGamma(b) +
        a * math.log(x) +
        b * math.log(1.0 - x),
  );
  if (x < (a + 1.0) / (a + b + 2.0)) {
    return bt * _betaContinuedFraction(a, b, x) / a;
  }
  return 1.0 - bt * _betaContinuedFraction(b, a, 1.0 - x) / b;
}

/// Student-t CDF for arbitrary positive degrees of freedom [df].
double studentTCdf(double t, double df) {
  if (!t.isFinite) return t.isNegative ? 0.0 : 1.0;
  final x = df / (df + t * t);
  final ib = _regularizedIncompleteBeta(x, 0.5 * df, 0.5);
  return t >= 0.0 ? 1.0 - 0.5 * ib : 0.5 * ib;
}

// ---------------------------------------------------------------------------
// Internal RNG helpers (Box-Muller & Marsaglia-Tsang Gamma / Chi-Square)
// ---------------------------------------------------------------------------

class _StdNormalRng {
  final math.Random _rng;
  double? _spare;

  _StdNormalRng(this._rng);

  double next() {
    if (_spare != null) {
      final v = _spare!;
      _spare = null;
      return v;
    }
    var u1 = _rng.nextDouble();
    while (u1 <= 1e-12) {
      u1 = _rng.nextDouble();
    }
    final u2 = _rng.nextDouble();
    final r = math.sqrt(-2.0 * math.log(u1));
    final theta = 2.0 * math.pi * u2;
    _spare = r * math.sin(theta);
    return r * math.cos(theta);
  }

  /// Draws from `Gamma(shape, scale = 1)` using Marsaglia-Tsang (2000).
  double nextGamma(double shape) {
    if (shape < 1.0) {
      var u = _rng.nextDouble();
      while (u <= 1e-12) {
        u = _rng.nextDouble();
      }
      return nextGamma(shape + 1.0) * math.pow(u, 1.0 / shape).toDouble();
    }
    final d = shape - 1.0 / 3.0;
    final c = 1.0 / math.sqrt(9.0 * d);
    while (true) {
      final x = next();
      var v = 1.0 + c * x;
      if (v <= 0.0) continue;
      v = v * v * v;
      final u = _rng.nextDouble();
      if (u < 1.0 - 0.0331 * x * x * x * x) return d * v;
      if (math.log(math.max(u, 1e-15)) < 0.5 * x * x + d * (1.0 - v + math.log(v))) {
        return d * v;
      }
    }
  }

  double nextChiSquare(double df) => 2.0 * nextGamma(0.5 * df);
}

void _validateReturnsAndConfidence(
  List<double> returns,
  double confidence, {
  int minCount = 5,
}) {
  if (returns.length < minCount) {
    throw ToolValidationException(
      code: ToolErrorCodes.insufficientObservations,
      field: 'returns',
      message: 'Need at least $minCount observations, got ${returns.length}.',
    );
  }
  if (!confidence.isFinite || confidence <= 0.0 || confidence >= 1.0) {
    throw ToolValidationException(
      code: ToolErrorCodes.invalidBounds,
      field: 'confidence',
      message: 'Confidence must be strictly in (0, 1), got $confidence.',
    );
  }
}

double _lag1AutocorrFromList(List<double> values, double mean, {bool absCentered = false}) {
  final n = values.length;
  if (n < 3) return 0.0;
  double numSum = 0.0;
  double denSum = 0.0;
  double prev;
  if (absCentered) {
    double absMean = 0.0;
    for (int i = 0; i < n; i++) {
      absMean += (values[i] - mean).abs();
    }
    absMean /= n;
    prev = (values[0] - mean).abs() - absMean;
    denSum += prev * prev;
    for (int i = 1; i < n; i++) {
      final cur = (values[i] - mean).abs() - absMean;
      numSum += prev * cur;
      denSum += cur * cur;
      prev = cur;
    }
  } else {
    prev = values[0] - mean;
    denSum += prev * prev;
    for (int i = 1; i < n; i++) {
      final cur = values[i] - mean;
      numSum += prev * cur;
      denSum += cur * cur;
      prev = cur;
    }
  }
  return denSum > 0.0 ? numSum / denSum : 0.0;
}

/// Computes sample mean, stdDev, adjusted skewness, excess kurtosis, and lag-1
/// serial & volatility-clustering autocorrelations.
DistributionMoments computeDistributionMoments(List<double> returns) {
  final n = returns.length;
  if (n < 2) {
    throw ToolValidationException(
      code: ToolErrorCodes.insufficientObservations,
      field: 'returns',
      message: 'Need at least 2 observations, got $n.',
    );
  }

  double sum = 0.0;
  for (int i = 0; i < n; i++) {
    sum += returns[i];
  }
  final mean = sum / n;

  double m2 = 0.0;
  double m3 = 0.0;
  double m4 = 0.0;
  for (int i = 0; i < n; i++) {
    final d = returns[i] - mean;
    final d2 = d * d;
    m2 += d2;
    m3 += d2 * d;
    m4 += d2 * d2;
  }

  final variance = m2 / (n - 1);
  final stdDev = math.sqrt(math.max(0.0, variance));

  double skewness = 0.0;
  double excessKurtosis = 0.0;
  if (stdDev > 1e-12) {
    final invS = 1.0 / stdDev;
    if (n >= 3) {
      final s3 = m3 * invS * invS * invS;
      skewness = (n / ((n - 1.0) * (n - 2.0))) * s3;
    }
    if (n >= 4) {
      final s4 = m4 * invS * invS * invS * invS;
      excessKurtosis =
          ((n * (n + 1.0)) / ((n - 1.0) * (n - 2.0) * (n - 3.0))) * s4 -
              (3.0 * (n - 1.0) * (n - 1.0)) / ((n - 2.0) * (n - 3.0));
    }
  }

  return DistributionMoments(
    count: n,
    mean: mean,
    stdDev: stdDev,
    skewness: skewness,
    excessKurtosis: excessKurtosis,
    lag1Autocorr: _lag1AutocorrFromList(returns, mean),
    lag1AbsAutocorr: _lag1AutocorrFromList(returns, mean, absCentered: true),
  );
}

(double varVal, double cvarVal) _empiricalVarCvar(
  Float64List data,
  double confidence,
) {
  final n = data.length;
  final sorted = Float64List.fromList(data)..sort();
  final tailProb = 1.0 - confidence;
  final tailCount = math.max(1, (n * tailProb).floor());
  final varVal = sorted[math.min(n - 1, tailCount - 1)];
  double sum = 0.0;
  for (int i = 0; i < tailCount; i++) {
    sum += sorted[i];
  }
  return (varVal, sum / tailCount);
}

/// Checks whether the Cornish-Fisher polynomial stays strictly monotonic across
/// realistic standardized quantiles `z ∈ [-4.5, 4.5]`.
bool _isCornishFisherMonotonic(double skew, double excessKurt) {
  for (int i = -90; i <= 90; i++) {
    final z = i * 0.05;
    final z2 = z * z;
    final deriv = 1.0 +
        (skew / 3.0) * z +
        (excessKurt / 8.0) * (z2 - 1.0) -
        (skew * skew / 36.0) * (6.0 * z2 - 5.0);
    if (deriv <= 0.0) return false;
  }
  return true;
}

/// Computes Gaussian, Cornish-Fisher modified, and historical VaR/CVaR side by
/// side at [confidence] (default `0.95`).
CornishFisherResult computeCornishFisherVar(
  List<double> returns, {
  double confidence = 0.95,
}) {
  _validateReturnsAndConfidence(returns, confidence);
  final moments = computeDistributionMoments(returns);
  final tailProb = 1.0 - confidence;
  final z = normalInverseCdf(tailProb); // negative for confidence > 0.5
  final z2 = z * z;
  final z3 = z2 * z;
  final s = moments.skewness;
  final k = moments.excessKurtosis;

  final zCf = z +
      (1.0 / 6.0) * (z2 - 1.0) * s +
      (1.0 / 24.0) * (z3 - 3.0 * z) * k -
      (1.0 / 36.0) * (2.0 * z3 - 5.0 * z) * s * s;

  final cfMonotonic = _isCornishFisherMonotonic(s, k);
  final gaussianVar = moments.mean + z * moments.stdDev;
  final gaussianCvar = moments.mean - moments.stdDev * (normalPdf(z) / tailProb);
  final cornishFisherVar = moments.mean + zCf * moments.stdDev;

  final (histVar, histCvar) =
      _empiricalVarCvar(Float64List.fromList(returns), confidence);

  String? warning;
  if (!cfMonotonic) {
    warning =
        'Extreme skewness (${s.toStringAsFixed(2)}) or excess kurtosis (${k.toStringAsFixed(2)}) causes Cornish-Fisher non-monotonicity; prefer historical or bootstrap CVaR.';
  }

  return CornishFisherResult(
    confidence: confidence,
    gaussianZ: z,
    cornishFisherZ: zCf,
    gaussianVar: gaussianVar,
    gaussianCvar: gaussianCvar,
    cornishFisherVar: cornishFisherVar,
    historicalVar: histVar,
    historicalCvar: histCvar,
    cfMonotonic: cfMonotonic,
    warning: warning,
    moments: moments,
  );
}

int defaultBlockLength(int observationCount) =>
    math.max(2, math.pow(observationCount, 1.0 / 3.0).round());

BootstrapRiskResult _runBootstrap({
  required List<double> returns,
  required bool blockMode,
  int? blockLength,
  required int iterations,
  int? horizonLength,
  required double confidence,
  required int seed,
}) {
  _validateReturnsAndConfidence(returns, confidence);
  final safeIter = EngineExecutionLimits.defaults.enforceSimulations(
    iterations,
    field: 'iterations',
  );
  final n = returns.length;
  final hLen = horizonLength ?? n;
  if (hLen < 2) {
    throw ToolValidationException(
      code: ToolErrorCodes.invalidHorizon,
      field: 'horizonLength',
      message: 'Horizon length must be >= 2, got $hLen.',
    );
  }
  final bLen = blockMode ? (blockLength ?? defaultBlockLength(n)) : 1;
  if (bLen < 1 || bLen > n) {
    throw ToolValidationException(
      code: ToolErrorCodes.invalidBounds,
      field: 'blockLength',
      message: 'Block length must be in [1, $n], got $bLen.',
    );
  }

  final rng = _StdNormalRng(math.Random(seed));
  final samplePeriodReturns = Float64List(safeIter);
  final cumulativeReturns = Float64List(safeIter);
  final path = Float64List(hLen);
  double absAutoSum = 0.0;

  for (int sim = 0; sim < safeIter; sim++) {
    double wealth = 1.0;
    double pathSum = 0.0;
    int t = 0;
    while (t < hLen) {
      if (blockMode) {
        final start = rng._rng.nextInt(n);
        final end = math.min(hLen, t + bLen);
        for (int j = 0; t < end; j++, t++) {
          final r = returns[(start + j) % n];
          path[t] = r;
          wealth *= 1.0 + r;
          pathSum += r;
        }
      } else {
        final r = returns[rng._rng.nextInt(n)];
        path[t] = r;
        wealth *= 1.0 + r;
        pathSum += r;
        t++;
      }
    }
    // Use the terminal step as a representative i.i.d./block-drawn period
    // observation (exact stationary marginal), and record path stats.
    samplePeriodReturns[sim] = path[hLen - 1];
    cumulativeReturns[sim] = wealth - 1.0;
    final pathMean = pathSum / hLen;
    absAutoSum += _lag1AutocorrFromList(path, pathMean, absCentered: true);
  }

  final (periodVar, periodCvar) =
      _empiricalVarCvar(samplePeriodReturns, confidence);
  final (cumVar, cumCvar) = _empiricalVarCvar(cumulativeReturns, confidence);

  return BootstrapRiskResult(
    isBlockBootstrap: blockMode,
    blockLength: bLen,
    iterations: safeIter,
    horizonLength: hLen,
    confidence: confidence,
    periodVar: periodVar,
    periodCvar: periodCvar,
    cumulativeVar: cumVar,
    cumulativeCvar: cumCvar,
    meanLag1AbsAutocorr: absAutoSum / safeIter,
  );
}

/// Deterministic IID bootstrap preserving empirical marginals but destroying
/// serial autocorrelation and volatility clustering.
BootstrapRiskResult runIidBootstrap(
  List<double> returns, {
  int iterations = 2000,
  int? horizonLength,
  double confidence = 0.95,
  int seed = 42,
}) =>
    _runBootstrap(
      returns: returns,
      blockMode: false,
      iterations: iterations,
      horizonLength: horizonLength,
      confidence: confidence,
      seed: seed,
    );

/// Deterministic circular block bootstrap preserving empirical marginals,
/// autocorrelation, and volatility clustering.
BootstrapRiskResult runCircularBlockBootstrap(
  List<double> returns, {
  int? blockLength,
  int iterations = 2000,
  int? horizonLength,
  double confidence = 0.95,
  int seed = 42,
}) =>
    _runBootstrap(
      returns: returns,
      blockMode: true,
      blockLength: blockLength,
      iterations: iterations,
      horizonLength: horizonLength,
      confidence: confidence,
      seed: seed,
    );

/// Computes parametric, historical, IID bootstrap, and circular block bootstrap
/// tail-risk metrics in one cohesive summary.
TailRiskSummary computeTailRiskSummary(
  List<double> returns, {
  double confidence = 0.95,
  int bootstrapIterations = 2000,
  int? blockLength,
  int? horizonLength,
  int seed = 42,
}) =>
    TailRiskSummary(
      parametricAndHistorical: computeCornishFisherVar(
        returns,
        confidence: confidence,
      ),
      iidBootstrap: runIidBootstrap(
        returns,
        iterations: bootstrapIterations,
        horizonLength: horizonLength,
        confidence: confidence,
        seed: seed,
      ),
      blockBootstrap: runCircularBlockBootstrap(
        returns,
        blockLength: blockLength,
        iterations: bootstrapIterations,
        horizonLength: horizonLength,
        confidence: confidence,
        seed: seed,
      ),
    );

// ---------------------------------------------------------------------------
// Multivariate Gaussian & Student-t Copula Simulation
// ---------------------------------------------------------------------------

List<List<double>> _choleskyWithJitter(List<List<double>> matrix) {
  final k = matrix.length;
  for (final jitter in [0.0, 1e-8, 1e-6, 1e-4, 1e-2]) {
    final l = [for (int i = 0; i < k; i++) List<double>.filled(k, 0.0)];
    bool ok = true;
    for (int i = 0; i < k; i++) {
      for (int j = 0; j <= i; j++) {
        double sum = matrix[i][j] + (i == j ? jitter : 0.0);
        for (int p = 0; p < j; p++) {
          sum -= l[i][p] * l[j][p];
        }
        if (i == j) {
          if (sum <= 0.0) {
            ok = false;
            break;
          }
          l[i][j] = math.sqrt(sum);
        } else {
          l[i][j] = sum / l[j][j];
        }
      }
      if (!ok) break;
    }
    if (ok) return l;
  }
  // Safe identity fallback for degenerate matrices.
  return [
    for (int i = 0; i < k; i++)
      [for (int j = 0; j < k; j++) i == j ? 1.0 : 0.0],
  ];
}

double _interpolateSortedQuantile(Float64List sorted, double u) {
  final n = sorted.length;
  final clamped = u.clamp(0.0, 1.0);
  final pos = clamped * (n - 1);
  final lo = pos.floor();
  final hi = math.min(n - 1, lo + 1);
  final frac = pos - lo;
  return sorted[lo] * (1.0 - frac) + sorted[hi] * frac;
}

/// Simulates multivariate portfolio returns using either a **Gaussian** or
/// **Student-t** copula paired with each asset's empirical marginal quantiles.
///
/// The Student-t copula produces stronger joint lower-tail crash dependence
/// while preserving each asset's observed skewness and kurtosis.
CopulaSimulationResult simulateCopulaReturns({
  required List<List<double>> assetReturns,
  required List<double> weights,
  CopulaType copulaType = CopulaType.studentT,
  double degreesOfFreedom = 4.0,
  int simulations = 5000,
  double confidence = 0.95,
  int seed = 42,
}) {
  final k = EngineExecutionLimits.defaults.enforceAssets(
    assetReturns.length,
    field: 'assetReturns',
  );
  if (weights.length != k) {
    throw ToolValidationException(
      code: ToolErrorCodes.invalidBounds,
      field: 'weights',
      message: 'weights length (${weights.length}) must match asset count ($k).',
    );
  }
  if (!confidence.isFinite || confidence <= 0.0 || confidence >= 1.0) {
    throw ToolValidationException(
      code: ToolErrorCodes.invalidBounds,
      field: 'confidence',
      message: 'Confidence must lie strictly in (0, 1), got $confidence.',
    );
  }
  if (copulaType == CopulaType.studentT &&
      (!degreesOfFreedom.isFinite || degreesOfFreedom <= 2.0)) {
    throw ToolValidationException(
      code: ToolErrorCodes.invalidBounds,
      field: 'degreesOfFreedom',
      message: 'Student-t degreesOfFreedom must be > 2, got $degreesOfFreedom.',
    );
  }
  final safeSims = EngineExecutionLimits.defaults.enforceSimulations(
    simulations,
    field: 'simulations',
  );

  final tLen = assetReturns[0].length;
  if (tLen < 10) {
    throw ToolValidationException(
      code: ToolErrorCodes.insufficientObservations,
      field: 'assetReturns',
      message: 'Need at least 10 aligned observations per asset, got $tLen.',
    );
  }
  for (int i = 1; i < k; i++) {
    if (assetReturns[i].length != tLen) {
      throw const ToolValidationException(
        code: ToolErrorCodes.invalidBounds,
        field: 'assetReturns',
        message: 'All asset return series must have identical length.',
      );
    }
  }

  // Sort each asset for O(1) empirical quantile inversion and compute normal
  // scores for rank-based correlation estimation.
  final sortedMarginals = <Float64List>[];
  final normalScores = <Float64List>[];

  for (int a = 0; a < k; a++) {
    final series = assetReturns[a];
    sortedMarginals.add(Float64List.fromList(series)..sort());

    final idx = List<int>.generate(tLen, (i) => i)
      ..sort((i, j) => series[i].compareTo(series[j]));
    final scores = Float64List(tLen);
    for (int r = 0; r < tLen; r++) {
      final u = (r + 1.0) / (tLen + 1.0);
      scores[idx[r]] = normalInverseCdf(u);
    }
    normalScores.add(scores);
  }

  // Build correlation matrix of normal scores.
  final corr = [for (int i = 0; i < k; i++) List<double>.filled(k, 0.0)];
  final means = Float64List(k);
  final stds = Float64List(k);
  for (int i = 0; i < k; i++) {
    double s = 0.0;
    for (int t = 0; t < tLen; t++) {
      s += normalScores[i][t];
    }
    means[i] = s / tLen;
    double ss = 0.0;
    for (int t = 0; t < tLen; t++) {
      final d = normalScores[i][t] - means[i];
      ss += d * d;
    }
    stds[i] = math.sqrt(math.max(1e-12, ss));
  }
  for (int i = 0; i < k; i++) {
    corr[i][i] = 1.0;
    for (int j = i + 1; j < k; j++) {
      double cov = 0.0;
      for (int t = 0; t < tLen; t++) {
        cov += (normalScores[i][t] - means[i]) * (normalScores[j][t] - means[j]);
      }
      final r = (cov / (stds[i] * stds[j])).clamp(-0.9999, 0.9999);
      corr[i][j] = r;
      corr[j][i] = r;
    }
  }

  final chol = _choleskyWithJitter(corr);
  final rng = _StdNormalRng(math.Random(seed));
  final eps = Float64List(k);
  final uDraw = Float64List(k);
  final portDraws = Float64List(safeSims);

  final pairCount = k >= 2 ? (k * (k - 1)) ~/ 2 : 0;
  int jointTailHits = 0;
  double portSum = 0.0;

  for (int sim = 0; sim < safeSims; sim++) {
    for (int a = 0; a < k; a++) {
      eps[a] = rng.next();
    }
    final tScale = copulaType == CopulaType.studentT
        ? math.sqrt(degreesOfFreedom / rng.nextChiSquare(degreesOfFreedom))
        : 1.0;

    double portRet = 0.0;
    for (int a = 0; a < k; a++) {
      double z = 0.0;
      for (int p = 0; p <= a; p++) {
        z += chol[a][p] * eps[p];
      }
      final u = copulaType == CopulaType.studentT
          ? studentTCdf(z * tScale, degreesOfFreedom)
          : normalCdf(z);
      uDraw[a] = u;
      portRet += weights[a] * _interpolateSortedQuantile(sortedMarginals[a], u);
    }

    if (pairCount > 0) {
      for (int i = 0; i < k; i++) {
        if (uDraw[i] > 0.05) continue;
        for (int j = i + 1; j < k; j++) {
          if (uDraw[j] <= 0.05) jointTailHits++;
        }
      }
    }

    portDraws[sim] = portRet;
    portSum += portRet;
  }

  final portMean = portSum / safeSims;
  double portVarSum = 0.0;
  for (int sim = 0; sim < safeSims; sim++) {
    final d = portDraws[sim] - portMean;
    portVarSum += d * d;
  }
  final portStd = math.sqrt(portVarSum / math.max(1, safeSims - 1));
  final (pVar, pCvar) = _empiricalVarCvar(portDraws, confidence);

  final avgCoEx = pairCount > 0 ? jointTailHits / (safeSims * pairCount) : 0.0;

  return CopulaSimulationResult(
    copulaType: copulaType,
    degreesOfFreedom: copulaType == CopulaType.studentT ? degreesOfFreedom : double.infinity,
    assetCount: k,
    simulations: safeSims,
    confidence: confidence,
    portfolioVar: pVar,
    portfolioCvar: pCvar,
    portfolioMean: portMean,
    portfolioStdDev: portStd,
    avgLowerTailCoExceedance5: avgCoEx,
  );
}
