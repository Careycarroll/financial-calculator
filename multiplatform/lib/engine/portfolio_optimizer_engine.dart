import 'dart:math' as math;
import 'factor_engine.dart';
import 'optimization_engine.dart';
import 'pca_engine.dart';

enum OptimizationGoal {
  maxSharpe('Mean Variance - Maximize Sharpe Ratio'),
  targetReturn('Mean Variance - Minimize Volatility subject to...'),
  targetRisk('Mean Variance - Maximize Return subject to...'),
  minVol('Mean Variance - Minimize Variance'),
  minCvar('CVaR - Minimize Conditional Value-at-Risk'),
  minCvarTargetRet('CVaR - Minimize CVaR subject to...'),
  maxRetTargetCvar('CVaR - Maximize Return subject to...'),
  riskParity('Risk Parity (ERC)'),
  hrp('Hierarchical Risk Parity (HRP)'),
  minTrackingError('Tracking Error - Minimize Tracking Error'),
  maxInfoRatio('Tracking Error - Maximize Information Ratio'),
  maxExcessTargetTe('Tracking Error - Maximize Excess Return subject to...'),
  maxKelly('Maximize Kelly Criterion'),
  minMaxDrawdown('Minimize Maximum Drawdown subject to...'),
  maxOmega('Maximize Omega Ratio subject to...'),
  maxSortino('Maximize Sortino Ratio subject to...'),
  maxUtility('Maximize Expected Utility');

  final String label;
  const OptimizationGoal(this.label);
}

enum OptimizerBaseline {
  equalWeight('Equal Weighted (1/N)'),
  workspaceWeights('Current Workspace Weights'),
  sixtyForty('60/40 Proxy (First 2+ Assets)');

  final String label;
  const OptimizerBaseline(this.label);
}

enum CovarianceEstimator {
  ledoitWolf('Ledoit-Wolf Shrunk'),
  sample('Sample Covariance');

  final String label;
  const CovarianceEstimator(this.label);
}

class OptimizerAssetRow {
  final String ticker;
  final String name;
  final double optimalWeight;
  final double baselineWeight;
  final double optimalRiskContrib;
  final double baselineRiskContrib;
  final double optimalReturnContrib;
  final double baselineReturnContrib;
  final double expectedReturn;
  final double standaloneVol;
  final double standaloneSharpe;

  const OptimizerAssetRow({
    required this.ticker,
    required this.name,
    required this.optimalWeight,
    required this.baselineWeight,
    required this.optimalRiskContrib,
    required this.baselineRiskContrib,
    required this.optimalReturnContrib,
    required this.baselineReturnContrib,
    required this.expectedReturn,
    required this.standaloneVol,
    required this.standaloneSharpe,
  });
}

class PortfolioSummaryMetrics {
  final double expectedReturn;
  final double cagr;
  final double endBalance;
  final double volatility;
  final double sharpe;
  final double sortino;
  final double cvar95;
  final double maxDrawdown;
  final double bestYear;
  final double worstYear;
  final double benchCorr;
  final double expectedUtility;
  final double effectiveBets;
  final double? trailing1Y;
  final double? trailing3Y;
  final double? trailing5Y;

  const PortfolioSummaryMetrics({
    required this.expectedReturn,
    required this.cagr,
    required this.endBalance,
    required this.volatility,
    required this.sharpe,
    required this.sortino,
    required this.cvar95,
    required this.maxDrawdown,
    required this.bestYear,
    required this.worstYear,
    required this.benchCorr,
    required this.expectedUtility,
    required this.effectiveBets,
    this.trailing1Y,
    this.trailing3Y,
    this.trailing5Y,
  });
}

class OptimizerAnnualReturnRow {
  final String year;
  final double optimalReturn;
  final double baselineReturn;
  final double benchmarkReturn;

  const OptimizerAnnualReturnRow({
    required this.year,
    required this.optimalReturn,
    required this.baselineReturn,
    required this.benchmarkReturn,
  });
}

class OptimizerDrawdownPeriod {
  final String start;
  final String trough;
  final String recovery;
  final double depthPct;
  final int lengthMonths;

  const OptimizerDrawdownPeriod({
    required this.start,
    required this.trough,
    required this.recovery,
    required this.depthPct,
    required this.lengthMonths,
  });
}

enum AssetGroup {
  equities('Equities'),
  fixedIncome('Fixed Income'),
  hedges('Hedges / Real Assets'),
  other('Other');

  final String label;
  const AssetGroup(this.label);
}

class MandateComparisonRow {
  final OptimizationGoal goal;
  final double cagr;
  final double volatility;
  final double sharpe;
  final double sortino;
  final double maxDrawdown;
  final double cvar95;
  final double effectiveBets;
  final double oneWayTurnoverPct;
  final List<double> weights;

  const MandateComparisonRow({
    required this.goal,
    required this.cagr,
    required this.volatility,
    required this.sharpe,
    required this.sortino,
    required this.maxDrawdown,
    required this.cvar95,
    required this.effectiveBets,
    required this.oneWayTurnoverPct,
    required this.weights,
  });
}

class WalkForwardOosSummary {
  final List<String> dates;
  final List<double> oosGrowth;
  final List<double> baselineGrowth;
  final double oosCagr;
  final double oosVol;
  final double oosSharpe;
  final double oosMaxDd;
  final int rebalanceCount;

  const WalkForwardOosSummary({
    required this.dates,
    required this.oosGrowth,
    required this.baselineGrowth,
    required this.oosCagr,
    required this.oosVol,
    required this.oosSharpe,
    required this.oosMaxDd,
    required this.rebalanceCount,
  });
}

class OptimizerRegimeRow {
  final String regime;
  final int months;
  final double providedCagr;
  final double optimalCagr;
  final double benchmarkCagr;

  const OptimizerRegimeRow({
    required this.regime,
    required this.months,
    required this.providedCagr,
    required this.optimalCagr,
    required this.benchmarkCagr,
  });
}

class PortfolioOptimizationResult {
  final OptimizationGoal goal;
  final CovarianceEstimator covEstimator;
  final OptimizerBaseline baseline;
  final String benchmarkTicker;
  final List<String> tickers;
  final List<OptimizerAssetRow> assetRows;
  final PortfolioSummaryMetrics optimalMetrics;
  final PortfolioSummaryMetrics baselineMetrics;
  final PortfolioSummaryMetrics benchmarkMetrics;
  final double shrinkageIntensity;
  final double sampleConditionNumber;
  final double usedConditionNumber;
  final int sampleMonths;
  final String startDate;
  final String endDate;
  final List<String> dates;
  final List<double> optimalGrowth;
  final List<double> baselineGrowth;
  final List<double> benchmarkGrowth;
  final List<double> optimalDrawdownPct;
  final List<double> baselineDrawdownPct;
  final List<OptimizerAnnualReturnRow> annualRows;
  final List<OptimizerDrawdownPeriod> optimalTopDrawdowns;
  final List<String> rolling3YDates;
  final List<double> rolling3YOpt;
  final List<double> rolling3YBase;
  final List<double> rolling3YBench;
  final List<List<double>> corrMatrix;
  final List<PortfolioOptPoint> frontier;
  final List<OptimizerRegimeRow> regimeRows;
  final List<MandateComparisonRow> mandateComparison;
  final WalkForwardOosSummary? walkForwardOos;
  final double oneWayTurnoverPct;
  final double netCagr;
  final double netSharpe;
  final RegressionResult? optimalFactorReg;
  final RegressionResult? providedFactorReg;

  const PortfolioOptimizationResult({
    required this.goal,
    required this.covEstimator,
    required this.baseline,
    required this.benchmarkTicker,
    required this.tickers,
    required this.assetRows,
    required this.optimalMetrics,
    required this.baselineMetrics,
    required this.benchmarkMetrics,
    required this.shrinkageIntensity,
    required this.sampleConditionNumber,
    required this.usedConditionNumber,
    required this.sampleMonths,
    required this.startDate,
    required this.endDate,
    required this.dates,
    required this.optimalGrowth,
    required this.baselineGrowth,
    required this.benchmarkGrowth,
    required this.optimalDrawdownPct,
    required this.baselineDrawdownPct,
    required this.annualRows,
    required this.optimalTopDrawdowns,
    required this.rolling3YDates,
    required this.rolling3YOpt,
    required this.rolling3YBase,
    required this.rolling3YBench,
    required this.corrMatrix,
    required this.frontier,
    required this.regimeRows,
    required this.mandateComparison,
    this.walkForwardOos,
    required this.oneWayTurnoverPct,
    required this.netCagr,
    required this.netSharpe,
    this.optimalFactorReg,
    this.providedFactorReg,
  });
}

/// Projects [v] onto bounded simplex: sum(w) = 1, lower[i] <= w[i] <= upper[i].
List<double> _projectPerAssetBounds(
  List<double> v,
  List<double> lower,
  List<double> upper,
) {
  final n = v.length;
  if (n == 0) return const [];
  final sumLo = lower.fold<double>(0.0, (a, b) => a + b);
  final sumHi = upper.fold<double>(0.0, (a, b) => a + b);
  final loB = sumLo <= 1.0 + 1e-6 ? lower : List<double>.filled(n, 0.0);
  final hiB = sumHi >= 1.0 - 1e-6 ? upper : List<double>.filled(n, 1.0);

  double lo = -10.0;
  double hi = 10.0;
  for (int i = 0; i < n; i++) {
    lo = math.min(lo, v[i] - hiB[i]);
    hi = math.max(hi, v[i] - loB[i]);
  }
  for (int iter = 0; iter < 55; iter++) {
    final mid = 0.5 * (lo + hi);
    double s = 0.0;
    for (int i = 0; i < n; i++) {
      s += (v[i] - mid).clamp(loB[i], hiB[i]);
    }
    if (s > 1.0) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  final lam = 0.5 * (lo + hi);
  final out = [
    for (int i = 0; i < n; i++) (v[i] - lam).clamp(loB[i], hiB[i]).toDouble(),
  ];
  final s = out.fold<double>(0.0, (a, b) => a + b);
  if (s > 1e-9) {
    for (int i = 0; i < n; i++) {
      out[i] /= s;
    }
  }
  return out;
}

({List<List<double>> shrunkCov, double delta}) _ledoitWolfShrink(
  List<List<double>> sampleCov,
  List<double> vols,
  int t,
) {
  final k = sampleCov.length;
  if (k <= 1) return (shrunkCov: sampleCov, delta: 0.0);
  double sumCorr = 0.0;
  int cnt = 0;
  for (int i = 0; i < k; i++) {
    for (int j = i + 1; j < k; j++) {
      final denom = vols[i] * vols[j];
      if (denom > 1e-12) {
        sumCorr += (sampleCov[i][j] / denom).clamp(-1.0, 1.0);
        cnt++;
      }
    }
  }
  final avgR = cnt > 0 ? sumCorr / cnt : 0.0;
  final target = List.generate(k, (_) => List<double>.filled(k, 0.0));
  for (int i = 0; i < k; i++) {
    for (int j = 0; j < k; j++) {
      target[i][j] = i == j ? sampleCov[i][i] : avgR * vols[i] * vols[j];
    }
  }
  // Analytical heuristic shrinkage intensity scaled by k/T (bounded 0.05..0.65).
  final delta = (k / math.max(12.0, t.toDouble())).clamp(0.05, 0.65);
  final out = List.generate(k, (_) => List<double>.filled(k, 0.0));
  for (int i = 0; i < k; i++) {
    for (int j = 0; j < k; j++) {
      out[i][j] = delta * target[i][j] + (1.0 - delta) * sampleCov[i][j];
    }
  }
  return (shrunkCov: out, delta: delta);
}

double _conditionNumber(List<List<double>> mat) {
  if (mat.isEmpty) return 1.0;
  final jac = jacobiEigenvalues(mat);
  final maxEv = jac.eigenvalues.reduce(math.max);
  final minEv = math.max(1e-9, jac.eigenvalues.reduce(math.min));
  return maxEv / minEv;
}

List<double> _riskContributions(List<double> w, List<List<double>> cov) {
  final n = w.length;
  final mrc = List<double>.filled(n, 0.0);
  double pVar = 0.0;
  for (int i = 0; i < n; i++) {
    double s = 0.0;
    for (int j = 0; j < n; j++) {
      s += cov[i][j] * w[j];
    }
    mrc[i] = s;
    pVar += w[i] * s;
  }
  if (pVar <= 1e-12) return List<double>.filled(n, 1.0 / n);
  return [for (int i = 0; i < n; i++) (w[i] * mrc[i]) / pVar];
}

List<double> _solveHrp(
  List<List<double>> cov,
  List<List<double>> corr,
  List<double> lower,
  List<double> upper,
) {
  final n = cov.length;
  // Greedy correlation seriation order
  final visited = <int>{0};
  final order = <int>[0];
  while (order.length < n) {
    final last = order.last;
    int best = -1;
    double bestSim = -999.0;
    for (int j = 0; j < n; j++) {
      if (!visited.contains(j) && corr[last][j] > bestSim) {
        bestSim = corr[last][j];
        best = j;
      }
    }
    visited.add(best);
    order.add(best);
  }

  final weights = List<double>.filled(n, 1.0);

  double clusterVar(List<int> items) {
    if (items.length == 1) return math.max(1e-9, cov[items.first][items.first]);
    final invV = [for (final i in items) 1.0 / math.max(1e-9, cov[i][i])];
    final sumInv = invV.fold<double>(0.0, (a, b) => a + b);
    final w = [for (final iv in invV) iv / sumInv];
    double v = 0.0;
    for (int a = 0; a < items.length; a++) {
      for (int b = 0; b < items.length; b++) {
        v += w[a] * w[b] * cov[items[a]][items[b]];
      }
    }
    return math.max(1e-9, v);
  }

  void bisect(List<int> cluster) {
    if (cluster.length <= 1) return;
    final mid = cluster.length ~/ 2;
    final left = cluster.sublist(0, mid);
    final right = cluster.sublist(mid);
    final vL = clusterVar(left);
    final vR = clusterVar(right);
    final alpha = 1.0 - vL / (vL + vR);
    for (final i in left) {
      weights[i] *= alpha;
    }
    for (final i in right) {
      weights[i] *= (1.0 - alpha);
    }
    bisect(left);
    bisect(right);
  }

  bisect(order);
  return _projectPerAssetBounds(weights, lower, upper);
}

List<double> _solveMinCvar(
  List<List<double>> series,
  List<double> lower,
  List<double> upper,
) {
  final n = series.length;
  final t = series.first.length;
  var w = _projectPerAssetBounds(List<double>.filled(n, 1.0 / n), lower, upper);
  final tailCount = math.max(1, (t * 0.05).ceil());

  for (int iter = 0; iter < 180; iter++) {
    final portRets = List<({int idx, double ret})>.generate(t, (m) {
      double r = 0.0;
      for (int i = 0; i < n; i++) {
        r += w[i] * series[i][m];
      }
      return (idx: m, ret: r);
    })..sort((a, b) => a.ret.compareTo(b.ret));

    // Subgradient of -CVaR (maximize worst 5% average return -> minimize tail loss)
    final grad = List<double>.filled(n, 0.0);
    for (int k = 0; k < tailCount; k++) {
      final m = portRets[k].idx;
      for (int i = 0; i < n; i++) {
        grad[i] += series[i][m] / tailCount;
      }
    }
    final step = 0.15 / math.sqrt(iter + 1);
    final cand = [for (int i = 0; i < n; i++) w[i] + step * grad[i]];
    w = _projectPerAssetBounds(cand, lower, upper);
  }
  return w;
}

List<double> _solveMaxUtility(
  List<double> mu,
  List<List<double>> cov,
  double riskAversion,
  List<double> lower,
  List<double> upper,
) {
  final n = mu.length;
  var w = _projectPerAssetBounds(List<double>.filled(n, 1.0 / n), lower, upper);
  for (int iter = 0; iter < 220; iter++) {
    final grad = List<double>.filled(n, 0.0);
    for (int i = 0; i < n; i++) {
      double covW = 0.0;
      for (int j = 0; j < n; j++) {
        covW += cov[i][j] * w[j];
      }
      grad[i] = mu[i] - riskAversion * covW;
    }
    final step = 0.12 / math.sqrt(iter + 1);
    final cand = [for (int i = 0; i < n; i++) w[i] + step * grad[i]];
    w = _projectPerAssetBounds(cand, lower, upper);
  }
  return w;
}

List<double> _maximizeObjective(
  int n,
  List<double> lower,
  List<double> upper,
  double Function(List<double> w) objective, {
  int iters = 140,
}) {
  var w = _projectPerAssetBounds(List<double>.filled(n, 1.0 / n), lower, upper);
  var bestW = List<double>.from(w);
  var bestVal = objective(w);
  const eps = 1e-4;

  for (int iter = 0; iter < iters; iter++) {
    final base = objective(w);
    final grad = List<double>.filled(n, 0.0);
    double norm = 0.0;
    for (int i = 0; i < n; i++) {
      final wp = List<double>.from(w);
      wp[i] += eps;
      final d = (objective(wp) - base) / eps;
      grad[i] = d;
      norm += d * d;
    }
    norm = math.sqrt(norm);
    if (norm < 1e-10) break;
    final step = 0.12 / math.sqrt(iter + 1);
    final cand = _projectPerAssetBounds(
      [for (int i = 0; i < n; i++) w[i] + step * (grad[i] / norm)],
      lower,
      upper,
    );
    final candVal = objective(cand);
    if (candVal >= bestVal) {
      bestVal = candVal;
      bestW = List<double>.from(cand);
    }
    w = cand;
  }
  return bestW;
}

List<double> _solveGoalWeights({
  required OptimizationGoal goal,
  required List<double> mu,
  required List<List<double>> cov,
  required List<List<double>> corr,
  required List<List<double>> series,
  required List<double> benchRets,
  required double rf,
  required double riskAversion,
  required double targetValue,
  required List<double> lower,
  required List<double> upper,
}) {
  final n = mu.length;
  final t = series.first.length;

  List<double> portSeries(List<double> w) => List<double>.generate(t, (m) {
        double r = 0.0;
        for (int i = 0; i < n; i++) {
          r += w[i] * series[i][m];
        }
        return r;
      });

  double portCvar95(List<double> rets) {
    final s = List<double>.from(rets)..sort();
    final cnt = math.max(1, (t * 0.05).ceil());
    return (s.take(cnt).fold<double>(0.0, (a, b) => a + b) / cnt) * math.sqrt(12.0);
  }

  double portTe(List<double> rets) {
    final diff = [for (int m = 0; m < t; m++) rets[m] - benchRets[m]];
    final mDiff = diff.reduce((a, b) => a + b) / t;
    final v = diff.fold<double>(0.0, (s, d) => s + math.pow(d - mDiff, 2)) /
        math.max(1, t - 1);
    return math.sqrt(math.max(1e-12, v)) * math.sqrt(12.0);
  }
  double portRet(List<double> w) {
    double s = 0.0;
    for (int i = 0; i < n; i++) {
      s += w[i] * mu[i];
    }
    return s;
  }

  double portVol(List<double> w) {
    double v = 0.0;
    for (int i = 0; i < n; i++) {
      for (int j = 0; j < n; j++) {
        v += w[i] * w[j] * cov[i][j];
      }
    }
    return math.sqrt(math.max(1e-12, v));
  }

  // Use general projected-gradient/analytic solvers that honor per-asset bounds.
  switch (goal) {
    case OptimizationGoal.minVol:
      var w = _projectPerAssetBounds(List<double>.filled(n, 1.0 / n), lower, upper);
      for (int iter = 0; iter < 250; iter++) {
        final grad = List<double>.filled(n, 0.0);
        for (int i = 0; i < n; i++) {
          double covW = 0.0;
          for (int j = 0; j < n; j++) {
            covW += cov[i][j] * w[j];
          }
          grad[i] = -2.0 * covW;
        }
        final step = 0.25 / math.sqrt(iter + 1);
        w = _projectPerAssetBounds([for (int i = 0; i < n; i++) w[i] + step * grad[i]], lower, upper);
      }
      return w;

    case OptimizationGoal.maxSharpe:
      var bestW = _projectPerAssetBounds(List<double>.filled(n, 1.0 / n), lower, upper);
      double bestSharpe = -999.0;
      for (int iter = 0; iter < 260; iter++) {
        final r = portRet(bestW);
        final v = portVol(bestW);
        final sr = (r - rf) / v;
        if (sr > bestSharpe) bestSharpe = sr;
        final grad = List<double>.filled(n, 0.0);
        for (int i = 0; i < n; i++) {
          double covW = 0.0;
          for (int j = 0; j < n; j++) {
            covW += cov[i][j] * bestW[j];
          }
          grad[i] = (mu[i] * v - (r - rf) * (covW / v)) / (v * v);
        }
        final step = 0.15 / math.sqrt(iter + 1);
        bestW = _projectPerAssetBounds(
          [for (int i = 0; i < n; i++) bestW[i] + step * grad[i]],
          lower,
          upper,
        );
      }
      return bestW;

    case OptimizationGoal.riskParity:
      // Multiplicative-weight ERC with positive floor + renormalization so no
      // weight collapses to zero during intermediate iterations.
      var w = _projectPerAssetBounds(List<double>.filled(n, 1.0 / n), lower, upper);
      for (int iter = 0; iter < 300; iter++) {
        final sigmaW = List<double>.filled(n, 0.0);
        double variance = 0.0;
        for (int i = 0; i < n; i++) {
          double s = 0.0;
          for (int j = 0; j < n; j++) {
            s += cov[i][j] * w[j];
          }
          sigmaW[i] = s;
          variance += w[i] * s;
        }
        final targetRc = variance / n;
        final next = List<double>.filled(n, 0.0);
        for (int i = 0; i < n; i++) {
          final rc = w[i] * sigmaW[i];
          final scale = rc > 1e-12
              ? math.pow((targetRc / rc).clamp(0.25, 4.0), 0.30).toDouble()
              : 1.5;
          next[i] = math.max(1e-4, w[i] * scale).clamp(lower[i], upper[i]);
        }
        final sumNext = next.fold<double>(0.0, (a, b) => a + b);
        if (sumNext > 1e-9) {
          for (int i = 0; i < n; i++) {
            next[i] /= sumNext;
          }
        }
        w = _projectPerAssetBounds(next, lower, upper);
      }
      return w;

    case OptimizationGoal.hrp:
      return _solveHrp(cov, corr, lower, upper);

    case OptimizationGoal.minCvar:
      return _solveMinCvar(series, lower, upper);

    case OptimizationGoal.maxUtility:
      return _solveMaxUtility(mu, cov, riskAversion, lower, upper);

    case OptimizationGoal.targetReturn:
      var w = _projectPerAssetBounds(List<double>.filled(n, 1.0 / n), lower, upper);
      for (int iter = 0; iter < 260; iter++) {
        final r = portRet(w);
        final penalty = r < targetValue ? 20.0 * (targetValue - r) : 0.0;
        final grad = List<double>.filled(n, 0.0);
        for (int i = 0; i < n; i++) {
          double covW = 0.0;
          for (int j = 0; j < n; j++) {
            covW += cov[i][j] * w[j];
          }
          grad[i] = -2.0 * covW + penalty * mu[i];
        }
        final step = 0.12 / math.sqrt(iter + 1);
        w = _projectPerAssetBounds([for (int i = 0; i < n; i++) w[i] + step * grad[i]], lower, upper);
      }
      return w;

    case OptimizationGoal.targetRisk:
      var w = _projectPerAssetBounds(List<double>.filled(n, 1.0 / n), lower, upper);
      for (int iter = 0; iter < 260; iter++) {
        final v = portVol(w);
        final penalty = v > targetValue ? 25.0 * (v - targetValue) : 0.0;
        final grad = List<double>.filled(n, 0.0);
        for (int i = 0; i < n; i++) {
          double covW = 0.0;
          for (int j = 0; j < n; j++) {
            covW += cov[i][j] * w[j];
          }
          grad[i] = mu[i] - penalty * (covW / v);
        }
        final step = 0.12 / math.sqrt(iter + 1);
        w = _projectPerAssetBounds([for (int i = 0; i < n; i++) w[i] + step * grad[i]], lower, upper);
      }
      return w;

    case OptimizationGoal.minCvarTargetRet:
      return _maximizeObjective(n, lower, upper, (w) {
        final r = portRet(w);
        final cvar = portCvar95(portSeries(w)); // negative
        final pen = r < targetValue ? 25.0 * (targetValue - r) : 0.0;
        return cvar - pen;
      });

    case OptimizationGoal.maxRetTargetCvar:
      return _maximizeObjective(n, lower, upper, (w) {
        final r = portRet(w);
        final cvarAbs = portCvar95(portSeries(w)).abs();
        final pen = cvarAbs > targetValue ? 25.0 * (cvarAbs - targetValue) : 0.0;
        return r - pen;
      });

    case OptimizationGoal.minTrackingError:
      return _maximizeObjective(n, lower, upper, (w) => -portTe(portSeries(w)));

    case OptimizationGoal.maxInfoRatio:
      return _maximizeObjective(n, lower, upper, (w) {
        final rets = portSeries(w);
        final diff = [for (int m = 0; m < t; m++) rets[m] - benchRets[m]];
        final exAnn = (diff.reduce((a, b) => a + b) / t) * 12.0;
        return exAnn / math.max(1e-4, portTe(rets));
      });

    case OptimizationGoal.maxExcessTargetTe:
      return _maximizeObjective(n, lower, upper, (w) {
        final rets = portSeries(w);
        final diff = [for (int m = 0; m < t; m++) rets[m] - benchRets[m]];
        final exAnn = (diff.reduce((a, b) => a + b) / t) * 12.0;
        final te = portTe(rets);
        final pen = te > targetValue ? 25.0 * (te - targetValue) : 0.0;
        return exAnn - pen;
      });

    case OptimizationGoal.maxKelly:
      return _maximizeObjective(n, lower, upper, (w) {
        final rets = portSeries(w);
        double logSum = 0.0;
        for (final r in rets) {
          logSum += math.log(math.max(1e-4, 1.0 + r));
        }
        return (logSum / t) * 12.0;
      });

    case OptimizationGoal.minMaxDrawdown:
      return _maximizeObjective(n, lower, upper, (w) {
        final rets = portSeries(w);
        double g = 1.0, peak = 1.0, mdd = 0.0;
        for (final r in rets) {
          g *= (1.0 + r);
          if (g > peak) peak = g;
          final dd = (g - peak) / peak;
          if (dd < mdd) mdd = dd;
        }
        final r = portRet(w);
        final pen = r < targetValue ? 20.0 * (targetValue - r) : 0.0;
        return mdd - pen; // mdd is negative; maximizing moves it toward 0
      });

    case OptimizationGoal.maxOmega:
      return _maximizeObjective(n, lower, upper, (w) {
        final rets = portSeries(w);
        final mar = rf / 12.0;
        double gains = 0.0, losses = 0.0;
        for (final r in rets) {
          if (r > mar) {
            gains += r - mar;
          } else {
            losses += mar - r;
          }
        }
        final omega = gains / math.max(1e-6, losses);
        final r = portRet(w);
        final pen = r < targetValue ? 15.0 * (targetValue - r) : 0.0;
        return omega - pen;
      });

    case OptimizationGoal.maxSortino:
      return _maximizeObjective(n, lower, upper, (w) {
        final rets = portSeries(w);
        final mar = rf / 12.0;
        final dv = rets.fold<double>(0.0, (s, r) {
              final d = math.min(0.0, r - mar);
              return s + d * d;
            }) /
            t;
        final downDev = math.sqrt(math.max(1e-10, dv)) * math.sqrt(12.0);
        final r = portRet(w);
        final pen = r < targetValue ? 15.0 * (targetValue - r) : 0.0;
        return ((r - rf) / downDev) - pen;
      });
  }
}

PortfolioSummaryMetrics _evaluateSeriesMetrics({
  required List<double> portRets,
  required List<String> dates,
  required List<double> benchRets,
  required double expectedReturn,
  required double volatility,
  required double rf,
  required double riskAversion,
  required double effectiveBets,
}) {
  final t = portRets.length;
  final sharpe = volatility > 1e-6 ? (expectedReturn - rf) / volatility : 0.0;

  final mRf = rf / 12.0;
  final downVar = portRets.fold<double>(0.0, (s, r) {
        final d = math.min(0.0, r - mRf);
        return s + d * d;
      }) /
      t;
  final downDev = math.sqrt(downVar) * math.sqrt(12.0);
  final sortino = downDev > 1e-4 ? (expectedReturn - rf) / downDev : 0.0;

  final sorted = List<double>.from(portRets)..sort();
  final tailCount = math.max(1, (t * 0.05).ceil());
  final monthlyCvar =
      sorted.take(tailCount).fold<double>(0.0, (a, b) => a + b) / tailCount;
  final cvar95 = monthlyCvar * math.sqrt(12.0);

  double g = 1.0;
  double peak = 1.0;
  double maxDd = 0.0;
  for (final r in portRets) {
    g *= (1.0 + r);
    if (g > peak) peak = g;
    final dd = (g - peak) / peak;
    if (dd < maxDd) maxDd = dd;
  }
  final cagr = math.pow(math.max(1e-9, g), 12.0 / t).toDouble() - 1.0;
  final endBalance = 10000.0 * g;

  // Annualized calendar-year returns for Best / Worst year
  final byYear = <String, List<double>>{};
  for (int i = 0; i < t; i++) {
    final yr = dates[i].substring(0, 4);
    byYear.putIfAbsent(yr, () => []).add(portRets[i]);
  }
  final yrRets = <double>[];
  for (final e in byYear.entries) {
    if (e.value.length >= 6) {
      double yg = 1.0;
      for (final r in e.value) {
        yg *= (1.0 + r);
      }
      yrRets.add(yg - 1.0);
    }
  }
  final bestYear = yrRets.isNotEmpty ? yrRets.reduce(math.max) : cagr;
  final worstYear = yrRets.isNotEmpty ? yrRets.reduce(math.min) : maxDd;

  // Correlation with benchmark
  double benchCorr = 1.0;
  if (benchRets.length == t && t >= 3) {
    final mp = portRets.reduce((a, b) => a + b) / t;
    final mb = benchRets.reduce((a, b) => a + b) / t;
    double num = 0.0, dp = 0.0, db = 0.0;
    for (int i = 0; i < t; i++) {
      final x = portRets[i] - mp;
      final y = benchRets[i] - mb;
      num += x * y;
      dp += x * x;
      db += y * y;
    }
    final den = math.sqrt(dp * db);
    benchCorr = den > 1e-12 ? (num / den).clamp(-1.0, 1.0) : 0.0;
  }

  double? trailing(int months) {
    if (t < months) return null;
    double tg = 1.0;
    for (int i = t - months; i < t; i++) {
      tg *= (1.0 + portRets[i]);
    }
    return months <= 12
        ? (tg - 1.0)
        : (math.pow(math.max(1e-9, tg), 12.0 / months).toDouble() - 1.0);
  }

  final util = expectedReturn - 0.5 * riskAversion * volatility * volatility;

  return PortfolioSummaryMetrics(
    expectedReturn: expectedReturn,
    cagr: cagr,
    endBalance: endBalance,
    volatility: volatility,
    sharpe: sharpe,
    sortino: sortino,
    cvar95: cvar95,
    maxDrawdown: maxDd,
    bestYear: bestYear,
    worstYear: worstYear,
    benchCorr: benchCorr,
    expectedUtility: util,
    effectiveBets: effectiveBets,
    trailing1Y: trailing(12),
    trailing3Y: trailing(36),
    trailing5Y: trailing(60),
  );
}

List<OptimizerDrawdownPeriod> _topDrawdownPeriods(
  List<String> dates,
  List<double> growth,
) {
  final out = <OptimizerDrawdownPeriod>[];
  double peak = growth.first;
  int peakIdx = 0;
  double trough = peak;
  int troughIdx = 0;
  bool inDd = false;

  for (int i = 1; i < growth.length; i++) {
    final val = growth[i];
    if (val >= peak) {
      if (inDd) {
        final depth = (trough - peak) / peak * 100.0;
        if (depth < -1.0) {
          out.add(OptimizerDrawdownPeriod(
            start: dates[peakIdx],
            trough: dates[troughIdx],
            recovery: dates[i],
            depthPct: depth,
            lengthMonths: i - peakIdx,
          ));
        }
        inDd = false;
      }
      peak = val;
      peakIdx = i;
      trough = val;
      troughIdx = i;
    } else {
      inDd = true;
      if (val < trough) {
        trough = val;
        troughIdx = i;
      }
    }
  }
  if (inDd) {
    final depth = (trough - peak) / peak * 100.0;
    if (depth < -1.0) {
      out.add(OptimizerDrawdownPeriod(
        start: dates[peakIdx],
        trough: dates[troughIdx],
        recovery: 'Unrecovered',
        depthPct: depth,
        lengthMonths: growth.length - 1 - peakIdx,
      ));
    }
  }
  out.sort((a, b) => a.depthPct.compareTo(b.depthPct));
  return out.take(5).toList();
}

List<double> _applyGroupAndTurnoverConstraints(
  List<double> w,
  List<double> baseW,
  List<double> lower,
  List<double> upper, {
  List<AssetGroup>? assetGroups,
  Map<AssetGroup, ({double min, double max})>? groupBoundsPct,
  double? maxTurnoverPct,
}) {
  var out = _projectPerAssetBounds(w, lower, upper);
  if (assetGroups != null && groupBoundsPct != null && groupBoundsPct.isNotEmpty) {
    for (int pass = 0; pass < 4; pass++) {
      for (final entry in groupBoundsPct.entries) {
        final grp = entry.key;
        final minG = (entry.value.min / 100.0).clamp(0.0, 1.0);
        final maxG = (entry.value.max / 100.0).clamp(0.0, 1.0);
        final idx = [for (int i = 0; i < out.length; i++) if (assetGroups[i] == grp) i];
        if (idx.isEmpty) continue;
        final gSum = idx.fold<double>(0.0, (s, i) => s + out[i]);
        if (gSum > maxG && gSum > 1e-9) {
          final scale = maxG / gSum;
          for (final i in idx) {
            out[i] *= scale;
          }
        } else if (gSum < minG) {
          final deficit = minG - gSum;
          final addEach = deficit / idx.length;
          for (final i in idx) {
            out[i] += addEach;
          }
        }
        out = _projectPerAssetBounds(out, lower, upper);
      }
    }
  }
  if (maxTurnoverPct != null && maxTurnoverPct < 100.0) {
    final cap = (maxTurnoverPct / 100.0).clamp(0.0, 1.0);
    double to = 0.0;
    for (int i = 0; i < out.length; i++) {
      to += (out[i] - baseW[i]).abs();
    }
    to *= 0.5;
    if (to > cap && to > 1e-9) {
      final alpha = cap / to;
      out = [for (int i = 0; i < out.length; i++) baseW[i] + alpha * (out[i] - baseW[i])];
      out = _projectPerAssetBounds(out, lower, upper);
    }
  }
  return out;
}

PortfolioOptimizationResult runMultiObjectiveOptimization({
  required List<FactorFund> funds,
  required OptimizationGoal goal,
  FactorFund? benchmark,
  List<FactorObservation>? factorSeries,
  CovarianceEstimator covEstimator = CovarianceEstimator.ledoitWolf,
  OptimizerBaseline baseline = OptimizerBaseline.equalWeight,
  bool robustOptimization = false,
  bool compareAllMandates = true,
  bool includeWalkForward = true,
  Map<String, double>? workspaceWeights,
  Map<String, ({double min, double max})>? assetBoundsPct,
  Map<String, AssetGroup>? assetGroups,
  Map<AssetGroup, ({double min, double max})>? groupBoundsPct,
  double? maxTurnoverPct,
  double transactionCostBps = 10.0,
  double rf = 0.03,
  double riskAversion = 3.0,
  double targetValue = 0.10,
  int? maxMonths,
}) {
  if (funds.length < 2) {
    throw StateError('Select at least 2 assets for portfolio optimization.');
  }

  final maps = [
    for (final f in funds) {for (final r in f.returns) r.date: r.ret},
  ];
  var commonDates = maps.first.keys
      .where((d) => maps.every((m) => m.containsKey(d)))
      .toList()
    ..sort();
  if (maxMonths != null && commonDates.length > maxMonths) {
    commonDates = commonDates.sublist(commonDates.length - maxMonths);
  }
  final t = commonDates.length;
  final k = funds.length;
  if (t < 6) {
    throw StateError('Need at least 6 overlapping months across assets (found $t).');
  }

  final series = <List<double>>[
    for (int i = 0; i < k; i++) [for (final d in commonDates) maps[i][d]!],
  ];

  final stats = computeAssetOptimizationStats(funds, maxMonths: maxMonths);
  final sampleCov = stats.covMatrix;
  final sampleCond = _conditionNumber(sampleCov);

  List<List<double>> usedCov = sampleCov;
  double delta = 0.0;
  if (covEstimator == CovarianceEstimator.ledoitWolf) {
    final lw = _ledoitWolfShrink(sampleCov, stats.volatilities, t);
    usedCov = lw.shrunkCov;
    delta = lw.delta;
  }
  final usedCond = _conditionNumber(usedCov);

  final lower = <double>[
    for (final f in funds)
      ((assetBoundsPct?[f.ticker]?.min ?? 0.0) / 100.0).clamp(0.0, 1.0),
  ];
  final upper = <double>[
    for (final f in funds)
      ((assetBoundsPct?[f.ticker]?.max ?? 100.0) / 100.0).clamp(0.0, 1.0),
  ];

  // Benchmark monthly series aligned on commonDates (fallback to equal-weight if null)
  final benchMap = benchmark != null
      ? {for (final r in benchmark.returns) r.date: r.ret}
      : <String, double>{};
  final benchRets = List<double>.generate(t, (m) {
    if (benchMap.containsKey(commonDates[m])) return benchMap[commonDates[m]]!;
    double s = 0.0;
    for (int i = 0; i < k; i++) {
      s += series[i][m] / k;
    }
    return s;
  });

  List<double> solveForGoal(
    OptimizationGoal gTarget,
    List<double> muVec,
    List<List<double>> covMat,
    List<List<double>> corrMat,
    List<List<double>> ser,
    List<double> bRets,
  ) {
    return _solveGoalWeights(
      goal: gTarget,
      mu: muVec,
      cov: covMat,
      corr: corrMat,
      series: ser,
      benchRets: bRets,
      rf: rf,
      riskAversion: riskAversion,
      targetValue: targetValue,
      lower: lower,
      upper: upper,
    );
  }

  // Baseline weights (computed before optW so turnover cap can reference it)
  final baseW = List<double>.filled(k, 1.0 / k);
  if (baseline == OptimizerBaseline.workspaceWeights && workspaceWeights != null) {
    final raw = [for (final f in funds) math.max(0.0, workspaceWeights[f.ticker] ?? 0.0)];
    final s = raw.fold<double>(0.0, (a, b) => a + b);
    if (s > 1e-6) {
      for (int i = 0; i < k; i++) {
        baseW[i] = raw[i] / s;
      }
    }
  } else if (baseline == OptimizerBaseline.sixtyForty && k >= 2) {
    for (int i = 0; i < k; i++) {
      baseW[i] = i == 0 ? 0.60 : (0.40 / (k - 1));
    }
  }

  final groupList = assetGroups != null
      ? [for (final f in funds) assetGroups[f.ticker] ?? AssetGroup.other]
      : null;

  List<double> optW;
  if (!robustOptimization) {
    optW = solveForGoal(goal, stats.expectedReturns, usedCov, stats.corrMatrix, series, benchRets);
  } else {
    // Michaud-style deterministic bootstrap resampling (12 resamples)
    final rng = math.Random(42);
    final acc = List<double>.filled(k, 0.0);
    const resamples = 12;
    for (int rIdx = 0; rIdx < resamples; rIdx++) {
      final picks = [for (int m = 0; m < t; m++) rng.nextInt(t)];
      final bootSeries = [
        for (int i = 0; i < k; i++) [for (final p in picks) series[i][p]],
      ];
      final bootMu = [
        for (int i = 0; i < k; i++)
          math.pow(1.0 + bootSeries[i].reduce((a, b) => a + b) / t, 12).toDouble() - 1.0,
      ];
      final wSample = solveForGoal(goal, bootMu, usedCov, stats.corrMatrix, bootSeries, benchRets);
      for (int i = 0; i < k; i++) {
        acc[i] += wSample[i] / resamples;
      }
    }
    optW = acc;
  }

  optW = _applyGroupAndTurnoverConstraints(
    optW,
    baseW,
    lower,
    upper,
    assetGroups: groupList,
    groupBoundsPct: groupBoundsPct,
    maxTurnoverPct: maxTurnoverPct,
  );

  double calcTurnoverPct(List<double> w) {
    double s = 0.0;
    for (int i = 0; i < k; i++) {
      s += (w[i] - baseW[i]).abs();
    }
    return s * 0.5 * 100.0;
  }

  final oneWayTurnoverPct = calcTurnoverPct(optW);

  final optRc = _riskContributions(optW, usedCov);
  final baseRc = _riskContributions(baseW, usedCov);

  final optRets = List<double>.generate(t, (m) {
    double s = 0.0;
    for (int i = 0; i < k; i++) {
      s += optW[i] * series[i][m];
    }
    return s;
  });
  final baseRets = List<double>.generate(t, (m) {
    double s = 0.0;
    for (int i = 0; i < k; i++) {
      s += baseW[i] * series[i][m];
    }
    return s;
  });

  double portExpRet(List<double> w) {
    double s = 0.0;
    for (int i = 0; i < k; i++) {
      s += w[i] * stats.expectedReturns[i];
    }
    return s;
  }

  double portVol(List<double> w) {
    double v = 0.0;
    for (int i = 0; i < k; i++) {
      for (int j = 0; j < k; j++) {
        v += w[i] * w[j] * usedCov[i][j];
      }
    }
    return math.sqrt(math.max(1e-12, v));
  }

  double enbFromRc(List<double> rc) {
    final sq = rc.fold<double>(0.0, (a, b) => a + b * b);
    return sq > 1e-9 ? (1.0 / sq).clamp(1.0, k.toDouble()) : 1.0;
  }

  final optMetrics = _evaluateSeriesMetrics(
    portRets: optRets,
    dates: commonDates,
    benchRets: benchRets,
    expectedReturn: portExpRet(optW),
    volatility: portVol(optW),
    rf: rf,
    riskAversion: riskAversion,
    effectiveBets: enbFromRc(optRc),
  );
  final baseMetrics = _evaluateSeriesMetrics(
    portRets: baseRets,
    dates: commonDates,
    benchRets: benchRets,
    expectedReturn: portExpRet(baseW),
    volatility: portVol(baseW),
    rf: rf,
    riskAversion: riskAversion,
    effectiveBets: enbFromRc(baseRc),
  );

  final bMean = benchRets.reduce((a, b) => a + b) / t;
  final bVar = benchRets.fold<double>(0.0, (s, r) => s + math.pow(r - bMean, 2)) /
      math.max(1, t - 1);
  final bVol = math.sqrt(math.max(1e-12, bVar)) * math.sqrt(12.0);
  double bComp = 1.0;
  for (final r in benchRets) {
    bComp *= (1.0 + r);
  }
  final bCagr = math.pow(math.max(1e-9, bComp), 12.0 / t).toDouble() - 1.0;
  final benchmarkMetrics = _evaluateSeriesMetrics(
    portRets: benchRets,
    dates: commonDates,
    benchRets: benchRets,
    expectedReturn: bCagr,
    volatility: bVol,
    rf: rf,
    riskAversion: riskAversion,
    effectiveBets: 1.0,
  );

  final optTotalExp = portExpRet(optW);
  final baseTotalExp = portExpRet(baseW);
  final assetRows = [
    for (int i = 0; i < k; i++)
      OptimizerAssetRow(
        ticker: funds[i].ticker,
        name: funds[i].name,
        optimalWeight: optW[i],
        baselineWeight: baseW[i],
        optimalRiskContrib: optRc[i],
        baselineRiskContrib: baseRc[i],
        optimalReturnContrib: optTotalExp.abs() > 1e-6
            ? (optW[i] * stats.expectedReturns[i]) / optTotalExp
            : optW[i],
        baselineReturnContrib: baseTotalExp.abs() > 1e-6
            ? (baseW[i] * stats.expectedReturns[i]) / baseTotalExp
            : baseW[i],
        expectedReturn: stats.expectedReturns[i],
        standaloneVol: stats.volatilities[i],
        standaloneSharpe: stats.volatilities[i] > 1e-6
            ? (stats.expectedReturns[i] - rf) / stats.volatilities[i]
            : 0.0,
      ),
  ];

  // Historical cumulative growth ($10,000 start) & drawdown (%)
  final optGrowth = <double>[];
  final baseGrowth = <double>[];
  final benchGrowth = <double>[];
  final optDd = <double>[];
  final baseDd = <double>[];
  double og = 10000.0;
  double bg = 10000.0;
  double mkg = 10000.0;
  double oPeak = 10000.0;
  double bPeak = 10000.0;
  for (int m = 0; m < t; m++) {
    og *= (1.0 + optRets[m]);
    bg *= (1.0 + baseRets[m]);
    mkg *= (1.0 + benchRets[m]);
    if (og > oPeak) oPeak = og;
    if (bg > bPeak) bPeak = bg;
    optGrowth.add(og);
    baseGrowth.add(bg);
    benchGrowth.add(mkg);
    optDd.add(((og - oPeak) / oPeak) * 100.0);
    baseDd.add(((bg - bPeak) / bPeak) * 100.0);
  }

  // Annual returns table
  final yearBuckets = <String, List<int>>{};
  for (int m = 0; m < t; m++) {
    final yr = commonDates[m].substring(0, 4);
    yearBuckets.putIfAbsent(yr, () => []).add(m);
  }
  final annualRows = <OptimizerAnnualReturnRow>[];
  for (final e in yearBuckets.entries) {
    double oy = 1.0, by = 1.0, ky = 1.0;
    for (final m in e.value) {
      oy *= (1.0 + optRets[m]);
      by *= (1.0 + baseRets[m]);
      ky *= (1.0 + benchRets[m]);
    }
    annualRows.add(OptimizerAnnualReturnRow(
      year: e.key,
      optimalReturn: oy - 1.0,
      baselineReturn: by - 1.0,
      benchmarkReturn: ky - 1.0,
    ));
  }

  // Rolling 36M annualized returns
  final rollWin = math.min(36, math.max(12, t ~/ 2));
  final rDates = <String>[];
  final rOpt = <double>[];
  final rBase = <double>[];
  final rBench = <double>[];
  if (t >= rollWin) {
    for (int end = rollWin; end <= t; end++) {
      final start = end - rollWin;
      double ogR = 1.0, bgR = 1.0, kgR = 1.0;
      for (int i = start; i < end; i++) {
        ogR *= (1.0 + optRets[i]);
        bgR *= (1.0 + baseRets[i]);
        kgR *= (1.0 + benchRets[i]);
      }
      rDates.add(commonDates[end - 1]);
      rOpt.add((math.pow(math.max(1e-9, ogR), 12.0 / rollWin).toDouble() - 1.0) * 100.0);
      rBase.add((math.pow(math.max(1e-9, bgR), 12.0 / rollWin).toDouble() - 1.0) * 100.0);
      rBench.add((math.pow(math.max(1e-9, kgR), 12.0 / rollWin).toDouble() - 1.0) * 100.0);
    }
  }

  List<PortfolioOptPoint> frontier = const [];
  try {
    frontier = computeEfficientFrontierAnalysis(
      funds,
      annualRf: rf,
      minWeight: lower.reduce(math.min),
      maxWeight: upper.reduce(math.max),
      maxMonths: maxMonths,
    ).frontier;
  } catch (_) {}

  // Market Regime Performance (Bull, Bear, High Vol, Low Vol)
  double regimeCagr(List<double> rets, List<int> indices) {
    if (indices.isEmpty) return 0.0;
    double g = 1.0;
    for (final idx in indices) {
      g *= (1.0 + rets[idx]);
    }
    return math.pow(math.max(1e-9, g), 12.0 / indices.length).toDouble() - 1.0;
  }

  final bullIdx = [for (int i = 0; i < t; i++) if (benchRets[i] >= 0) i];
  final bearIdx = [for (int i = 0; i < t; i++) if (benchRets[i] < 0) i];
  final absBench = [for (final r in benchRets) r.abs()]..sort();
  final volMedian = absBench[absBench.length ~/ 2];
  final lowVolIdx = [for (int i = 0; i < t; i++) if (benchRets[i].abs() <= volMedian) i];
  final highVolIdx = [for (int i = 0; i < t; i++) if (benchRets[i].abs() > volMedian) i];

  final regimeRows = <OptimizerRegimeRow>[
    if (bullIdx.isNotEmpty)
      OptimizerRegimeRow(
        regime: 'Bull Markets (Bench >= 0%)',
        months: bullIdx.length,
        providedCagr: regimeCagr(baseRets, bullIdx),
        optimalCagr: regimeCagr(optRets, bullIdx),
        benchmarkCagr: regimeCagr(benchRets, bullIdx),
      ),
    if (bearIdx.isNotEmpty)
      OptimizerRegimeRow(
        regime: 'Bear Markets (Bench < 0%)',
        months: bearIdx.length,
        providedCagr: regimeCagr(baseRets, bearIdx),
        optimalCagr: regimeCagr(optRets, bearIdx),
        benchmarkCagr: regimeCagr(benchRets, bearIdx),
      ),
    if (lowVolIdx.isNotEmpty)
      OptimizerRegimeRow(
        regime: 'Low Volatility Months',
        months: lowVolIdx.length,
        providedCagr: regimeCagr(baseRets, lowVolIdx),
        optimalCagr: regimeCagr(optRets, lowVolIdx),
        benchmarkCagr: regimeCagr(benchRets, lowVolIdx),
      ),
    if (highVolIdx.isNotEmpty)
      OptimizerRegimeRow(
        regime: 'High Volatility Months',
        months: highVolIdx.length,
        providedCagr: regimeCagr(baseRets, highVolIdx),
        optimalCagr: regimeCagr(optRets, highVolIdx),
        benchmarkCagr: regimeCagr(benchRets, highVolIdx),
      ),
  ];

  // 1. All-Mandate Comparison Matrix
  final mandateComparison = <MandateComparisonRow>[];
  if (compareAllMandates) {
    const coreGoals = [
      OptimizationGoal.maxSharpe,
      OptimizationGoal.minVol,
      OptimizationGoal.riskParity,
      OptimizationGoal.hrp,
      OptimizationGoal.minCvar,
      OptimizationGoal.maxKelly,
    ];
    for (final gItem in coreGoals) {
      final wItem = _applyGroupAndTurnoverConstraints(
        solveForGoal(gItem, stats.expectedReturns, usedCov, stats.corrMatrix, series, benchRets),
        baseW,
        lower,
        upper,
        assetGroups: groupList,
        groupBoundsPct: groupBoundsPct,
        maxTurnoverPct: maxTurnoverPct,
      );
      final rItem = List<double>.generate(t, (m) {
        double s = 0.0;
        for (int i = 0; i < k; i++) {
          s += wItem[i] * series[i][m];
        }
        return s;
      });
      final rcItem = _riskContributions(wItem, usedCov);
      final mItem = _evaluateSeriesMetrics(
        portRets: rItem,
        dates: commonDates,
        benchRets: benchRets,
        expectedReturn: portExpRet(wItem),
        volatility: portVol(wItem),
        rf: rf,
        riskAversion: riskAversion,
        effectiveBets: enbFromRc(rcItem),
      );
      mandateComparison.add(MandateComparisonRow(
        goal: gItem,
        cagr: mItem.cagr,
        volatility: mItem.volatility,
        sharpe: mItem.sharpe,
        sortino: mItem.sortino,
        maxDrawdown: mItem.maxDrawdown,
        cvar95: mItem.cvar95,
        effectiveBets: mItem.effectiveBets,
        oneWayTurnoverPct: calcTurnoverPct(wItem),
        weights: wItem,
      ));
    }
  }

  // 2. Out-of-Sample Walk-Forward Backtest (annual 12M rebalance)
  WalkForwardOosSummary? walkForwardOos;
  if (includeWalkForward && t >= 24) {
    final initWin = math.min(24, t ~/ 2);
    final oosDates = <String>[];
    final oosRets = <double>[];
    final oosBaseRets = <double>[];
    final oosGrowth = <double>[];
    final oosBaseGrowth = <double>[];
    double ogOos = 10000.0;
    double bgOos = 10000.0;
    double peakOos = 10000.0;
    double maxDdOos = 0.0;
    int rebalCount = 0;
    var curW = List<double>.from(baseW);

    for (int m = initWin; m < t; m++) {
      if ((m - initWin) % 12 == 0) {
        rebalCount++;
        final subSeries = [for (int i = 0; i < k; i++) series[i].sublist(0, m)];
        final subMu = [
          for (int i = 0; i < k; i++)
            math.pow(1.0 + subSeries[i].reduce((a, b) => a + b) / m, 12).toDouble() - 1.0,
        ];
        final subCov = List.generate(k, (_) => List<double>.filled(k, 0.0));
        final subVols = List<double>.filled(k, 0.0);
        for (int i = 0; i < k; i++) {
          final mi = subSeries[i].reduce((a, b) => a + b) / m;
          for (int j = i; j < k; j++) {
            final mj = subSeries[j].reduce((a, b) => a + b) / m;
            double s = 0.0;
            for (int x = 0; x < m; x++) {
              s += (subSeries[i][x] - mi) * (subSeries[j][x] - mj);
            }
            subCov[i][j] = (s / math.max(1, m - 1)) * 12.0;
            subCov[j][i] = subCov[i][j];
          }
          subVols[i] = math.sqrt(math.max(1e-9, subCov[i][i]));
        }
        final subUsedCov = covEstimator == CovarianceEstimator.ledoitWolf
            ? _ledoitWolfShrink(subCov, subVols, m).shrunkCov
            : subCov;
        final subCorr = List.generate(k, (i) => List.generate(k, (j) {
              if (i == j) return 1.0;
              final d = subVols[i] * subVols[j];
              return d > 1e-12 ? (subCov[i][j] / d).clamp(-1.0, 1.0) : 0.0;
            }));
        curW = _applyGroupAndTurnoverConstraints(
          solveForGoal(goal, subMu, subUsedCov, subCorr, subSeries, benchRets.sublist(0, m)),
          curW,
          lower,
          upper,
          assetGroups: groupList,
          groupBoundsPct: groupBoundsPct,
          maxTurnoverPct: maxTurnoverPct,
        );
      }

      double rO = 0.0;
      double rB = 0.0;
      for (int i = 0; i < k; i++) {
        rO += curW[i] * series[i][m];
        rB += baseW[i] * series[i][m];
      }
      ogOos *= (1.0 + rO);
      bgOos *= (1.0 + rB);
      if (ogOos > peakOos) peakOos = ogOos;
      final dd = (ogOos - peakOos) / peakOos;
      if (dd < maxDdOos) maxDdOos = dd;
      oosDates.add(commonDates[m]);
      oosRets.add(rO);
      oosBaseRets.add(rB);
      oosGrowth.add(ogOos);
      oosBaseGrowth.add(bgOos);
    }

    if (oosRets.length >= 6) {
      final nOos = oosRets.length;
      final cagrOos = math.pow(math.max(1e-9, ogOos / 10000.0), 12.0 / nOos).toDouble() - 1.0;
      final mOos = oosRets.reduce((a, b) => a + b) / nOos;
      final vOos = oosRets.fold<double>(0.0, (s, r) => s + math.pow(r - mOos, 2)) /
          math.max(1, nOos - 1);
      final volOos = math.sqrt(math.max(1e-12, vOos)) * math.sqrt(12.0);
      walkForwardOos = WalkForwardOosSummary(
        dates: oosDates,
        oosGrowth: oosGrowth,
        baselineGrowth: oosBaseGrowth,
        oosCagr: cagrOos,
        oosVol: volOos,
        oosSharpe: (cagrOos - rf) / volOos,
        oosMaxDd: maxDdOos,
        rebalanceCount: rebalCount,
      );
    }
  }

  // 3. FF6 Factor Attribution (Provided vs. Optimal)
  RegressionResult? optimalFactorReg;
  RegressionResult? providedFactorReg;
  if (factorSeries != null && factorSeries.isNotEmpty) {
    final fMap = {for (final f in factorSeries) f.date: f};
    final optAligned = <AlignedFactorPoint>[];
    final baseAligned = <AlignedFactorPoint>[];
    for (int m = 0; m < t; m++) {
      final fPt = fMap[commonDates[m]];
      if (fPt == null) continue;
      optAligned.add(AlignedFactorPoint(
        date: commonDates[m],
        fundReturn: optRets[m],
        rf: fPt.rf,
        fundExcess: optRets[m] - fPt.rf,
        factors: fPt,
      ));
      baseAligned.add(AlignedFactorPoint(
        date: commonDates[m],
        fundReturn: baseRets[m],
        rf: fPt.rf,
        fundExcess: baseRets[m] - fPt.rf,
        factors: fPt,
      ));
    }
    const ff6Keys = ['mkt_rf', 'smb', 'hml', 'rmw', 'cma', 'mom'];
    if (optAligned.length > ff6Keys.length + 3) {
      try {
        optimalFactorReg = runMultivariateRegression(optAligned, ff6Keys);
        providedFactorReg = runMultivariateRegression(baseAligned, ff6Keys);
      } catch (_) {}
    }
  }

  final annualCostDrag = (oneWayTurnoverPct / 100.0) * (transactionCostBps / 10000.0);
  final netCagr = optMetrics.cagr - annualCostDrag;
  final netSharpe = optMetrics.volatility > 1e-6
      ? (netCagr - rf) / optMetrics.volatility
      : 0.0;

  return PortfolioOptimizationResult(
    goal: goal,
    covEstimator: covEstimator,
    baseline: baseline,
    benchmarkTicker: benchmark?.ticker ?? 'EW',
    tickers: stats.tickers,
    assetRows: assetRows,
    optimalMetrics: optMetrics,
    baselineMetrics: baseMetrics,
    benchmarkMetrics: benchmarkMetrics,
    shrinkageIntensity: delta,
    sampleConditionNumber: sampleCond,
    usedConditionNumber: usedCond,
    sampleMonths: t,
    startDate: commonDates.first,
    endDate: commonDates.last,
    dates: commonDates,
    optimalGrowth: optGrowth,
    baselineGrowth: baseGrowth,
    benchmarkGrowth: benchGrowth,
    optimalDrawdownPct: optDd,
    baselineDrawdownPct: baseDd,
    annualRows: annualRows,
    optimalTopDrawdowns: _topDrawdownPeriods(commonDates, optGrowth),
    rolling3YDates: rDates,
    rolling3YOpt: rOpt,
    rolling3YBase: rBase,
    rolling3YBench: rBench,
    corrMatrix: stats.corrMatrix,
    frontier: frontier,
    regimeRows: regimeRows,
    mandateComparison: mandateComparison,
    walkForwardOos: walkForwardOos,
    oneWayTurnoverPct: oneWayTurnoverPct,
    netCagr: netCagr,
    netSharpe: netSharpe,
    optimalFactorReg: optimalFactorReg,
    providedFactorReg: providedFactorReg,
  );
}

/// Public wrapper exposing Ledoit-Wolf shrinkage for [walk_forward_engine.dart]
/// so out-of-sample validation shares the exact production estimator (#301).
({List<List<double>> shrunkCov, double delta}) ledoitWolfShrinkMatrix(
  List<List<double>> sampleCov,
  List<double> vols,
  int sampleMonths,
) =>
    _ledoitWolfShrink(sampleCov, vols, sampleMonths);

/// Public wrapper exposing the production objective solver for
/// [walk_forward_engine.dart] without duplicating solver equations (#301).
List<double> solveGoalWeightsForWindow({
  required OptimizationGoal goal,
  required List<double> mu,
  required List<List<double>> cov,
  required List<List<double>> corr,
  required List<List<double>> series,
  required List<double> benchRets,
  required double rf,
  double riskAversion = 3.0,
  double targetValue = 0.10,
  required List<double> lower,
  required List<double> upper,
}) =>
    _solveGoalWeights(
      goal: goal,
      mu: mu,
      cov: cov,
      corr: corr,
      series: series,
      benchRets: benchRets,
      rf: rf,
      riskAversion: riskAversion,
      targetValue: targetValue,
      lower: lower,
      upper: upper,
    );
