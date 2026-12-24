import 'dart:math' as math;
import 'factor_engine.dart';

class AssetOptimizationStats {
  final List<String> tickers;
  final List<double> expectedReturns;
  final List<double> volatilities;
  final List<List<double>> covMatrix;
  final List<List<double>> corrMatrix;
  final int sampleMonths;

  const AssetOptimizationStats({
    required this.tickers,
    required this.expectedReturns,
    required this.volatilities,
    required this.covMatrix,
    this.corrMatrix = const [],
    required this.sampleMonths,
  });
}

class PortfolioOptPoint {
  final String label;
  final List<double> weights;
  final double expectedReturn;
  final double volatility;
  final double sharpeRatio;
  final List<double> riskContributionsPct;
  final double diversificationRatio;
  final double effectiveBets;

  const PortfolioOptPoint({
    required this.label,
    required this.weights,
    required this.expectedReturn,
    required this.volatility,
    required this.sharpeRatio,
    required this.riskContributionsPct,
    this.diversificationRatio = 1.0,
    this.effectiveBets = 1.0,
  });
}

class WalkForwardStrategyStats {
  final String label;
  final double cagr;
  final double annualVolatility;
  final double sharpeRatio;
  final double maxDrawdown;
  final double finalWealth;

  const WalkForwardStrategyStats({
    required this.label,
    required this.cagr,
    required this.annualVolatility,
    required this.sharpeRatio,
    required this.maxDrawdown,
    required this.finalWealth,
  });
}

class WalkForwardResult {
  final List<String> dates;
  final List<double> tangencyWealth;
  final List<double> gmvWealth;
  final List<double> riskParityWealth;
  final List<double> equalWeightWealth;
  final WalkForwardStrategyStats tangencyStats;
  final WalkForwardStrategyStats gmvStats;
  final WalkForwardStrategyStats riskParityStats;
  final WalkForwardStrategyStats equalWeightStats;
  final int lookbackMonths;
  final int rebalanceCount;

  const WalkForwardResult({
    required this.dates,
    required this.tangencyWealth,
    required this.gmvWealth,
    required this.riskParityWealth,
    required this.equalWeightWealth,
    required this.tangencyStats,
    required this.gmvStats,
    required this.riskParityStats,
    required this.equalWeightStats,
    required this.lookbackMonths,
    required this.rebalanceCount,
  });
}

class EfficientFrontierResult {
  final AssetOptimizationStats stats;
  final PortfolioOptPoint gmv;
  final PortfolioOptPoint tangency;
  final PortfolioOptPoint riskParity;
  final PortfolioOptPoint equalWeight;
  final List<PortfolioOptPoint> frontier;

  const EfficientFrontierResult({
    required this.stats,
    required this.gmv,
    required this.tangency,
    required this.riskParity,
    required this.equalWeight,
    required this.frontier,
  });
}

AssetOptimizationStats computeAssetOptimizationStats(
  List<FactorFund> funds, {
  String? startYm,
  String? endYm,
  int? maxMonths,
}) {
  if (funds.length < 2) {
    throw StateError('Portfolio Optimization requires at least 2 active assets.');
  }

  final maps = [
    for (final f in funds) {for (final r in f.returns) r.date: r.ret},
  ];
  var commonDates = maps.first.keys
      .where((d) => maps.every((m) => m.containsKey(d)))
      .toList()
    ..sort();
  if (startYm != null && startYm.isNotEmpty) {
    commonDates = commonDates.where((d) => d.compareTo(startYm) >= 0).toList();
  }
  if (endYm != null && endYm.isNotEmpty) {
    commonDates = commonDates.where((d) => d.compareTo(endYm) <= 0).toList();
  }
  if (maxMonths != null && commonDates.length > maxMonths) {
    commonDates = commonDates.sublist(commonDates.length - maxMonths);
  }

  final t = commonDates.length;
  final k = funds.length;
  if (t < 6) {
    throw StateError('Need at least 6 overlapping months across assets (found $t).');
  }

  final series = [
    for (int i = 0; i < k; i++) [for (final d in commonDates) maps[i][d]!],
  ];
  final means = [for (final s in series) s.reduce((a, b) => a + b) / t];
  final expectedReturns = [
    for (final m in means) math.pow(1.0 + m, 12).toDouble() - 1.0,
  ];

  final cov = List.generate(k, (_) => List<double>.filled(k, 0.0));
  final vols = List<double>.filled(k, 0.0);

  for (int i = 0; i < k; i++) {
    for (int j = i; j < k; j++) {
      double sum = 0.0;
      for (int m = 0; m < t; m++) {
        sum += (series[i][m] - means[i]) * (series[j][m] - means[j]);
      }
      final annCov = (sum / (t - 1)) * 12.0;
      cov[i][j] = annCov;
      cov[j][i] = annCov;
    }
    vols[i] = math.sqrt(math.max(0.0, cov[i][i]));
  }

  final corr = List.generate(k, (_) => List<double>.filled(k, 0.0));
  for (int i = 0; i < k; i++) {
    for (int j = 0; j < k; j++) {
      if (i == j) {
        corr[i][j] = 1.0;
      } else {
        final denom = vols[i] * vols[j];
        corr[i][j] = denom > 1e-12 ? (cov[i][j] / denom).clamp(-1.0, 1.0) : 0.0;
      }
    }
  }

  return AssetOptimizationStats(
    tickers: [for (final f in funds) f.ticker],
    expectedReturns: expectedReturns,
    volatilities: vols,
    covMatrix: cov,
    corrMatrix: corr,
    sampleMonths: t,
  );
}

/// Projects vector [v] onto bounded simplex: sum(w) = 1, lower <= w_i <= upper,
/// and optional group sum constraints.
List<double> projectBoundedSimplex(
  List<double> v, {
  double lower = 0.0,
  double upper = 1.0,
  List<int>? groupAssignments,
  List<({double min, double max})>? groupBounds,
}) {
  final n = v.length;
  if (n == 0) return const [];
  final effLower = math.min(lower, 1.0 / n);
  final effUpper = math.max(upper, 1.0 / n);

  List<double> projectSimple(List<double> vec) {
    double lo = vec.reduce(math.min) - effUpper;
    double hi = vec.reduce(math.max) - effLower;
    for (int iter = 0; iter < 50; iter++) {
      final mid = 0.5 * (lo + hi);
      double sum = 0.0;
      for (int i = 0; i < n; i++) {
        sum += (vec[i] - mid).clamp(effLower, effUpper);
      }
      if (sum > 1.0) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final lambda = 0.5 * (lo + hi);
    final out = [
      for (int i = 0; i < n; i++)
        (vec[i] - lambda).clamp(effLower, effUpper).toDouble(),
    ];
    final total = out.reduce((a, b) => a + b);
    if (total > 0) {
      return [for (final x in out) x / total];
    }
    return List<double>.filled(n, 1.0 / n);
  }

  var w = projectSimple(v);
  if (groupAssignments == null ||
      groupBounds == null ||
      groupAssignments.length != n ||
      groupBounds.isEmpty) {
    return w;
  }

  // Alternating projection to enforce group min/max sum constraints
  for (int pass = 0; pass < 12; pass++) {
    for (int g = 0; g < groupBounds.length; g++) {
      final members = [
        for (int i = 0; i < n; i++)
          if (groupAssignments[i] == g) i,
      ];
      if (members.isEmpty) continue;
      final gSum = members.fold<double>(0.0, (s, idx) => s + w[idx]);
      final bound = groupBounds[g];
      if (gSum < bound.min || gSum > bound.max) {
        final target = gSum.clamp(bound.min, bound.max);
        final diff = target - gSum;
        final adj = diff / members.length;
        for (final idx in members) {
          w[idx] = (w[idx] + adj).clamp(effLower, effUpper);
        }
      }
    }
    w = projectSimple(w);
  }
  return w;
}

PortfolioOptPoint evaluatePortfolio(
  String label,
  List<double> weights,
  List<double> expectedReturns,
  List<List<double>> cov, {
  double annualRf = 0.03,
}) {
  final n = weights.length;
  double expRet = 0.0;
  for (int i = 0; i < n; i++) {
    expRet += weights[i] * expectedReturns[i];
  }

  final sigmaW = List<double>.filled(n, 0.0);
  double variance = 0.0;
  for (int i = 0; i < n; i++) {
    double s = 0.0;
    for (int j = 0; j < n; j++) {
      s += cov[i][j] * weights[j];
    }
    sigmaW[i] = s;
    variance += weights[i] * s;
  }

  final vol = math.sqrt(math.max(0.0, variance));
  final sharpe = vol > 1e-6 ? (expRet - annualRf) / vol : 0.0;
  final rcPct = [
    for (int i = 0; i < n; i++)
      variance > 1e-12 ? ((weights[i] * sigmaW[i]) / variance) * 100.0 : (100.0 / n),
  ];

  double weightedVolSum = 0.0;
  double sumWSq = 0.0;
  for (int i = 0; i < n; i++) {
    weightedVolSum += weights[i] * math.sqrt(math.max(0.0, cov[i][i]));
    sumWSq += weights[i] * weights[i];
  }
  final divRatio = vol > 1e-8 ? weightedVolSum / vol : 1.0;
  final enb = sumWSq > 1e-8 ? 1.0 / sumWSq : n.toDouble();

  return PortfolioOptPoint(
    label: label,
    weights: weights,
    expectedReturn: expRet,
    volatility: vol,
    sharpeRatio: sharpe,
    riskContributionsPct: rcPct,
    diversificationRatio: divRatio,
    effectiveBets: enb,
  );
}

PortfolioOptPoint solveGmvPortfolio(
  List<double> expectedReturns,
  List<List<double>> cov, {
  double minWeight = 0.0,
  double maxWeight = 1.0,
  List<int>? groupAssignments,
  List<({double min, double max})>? groupBounds,
  double annualRf = 0.03,
  String label = 'Min Variance (GMV)',
}) {
  final n = expectedReturns.length;
  var w = List<double>.filled(n, 1.0 / n);

  double frobSq = 0.0;
  for (int i = 0; i < n; i++) {
    for (int j = 0; j < n; j++) {
      frobSq += cov[i][j] * cov[i][j];
    }
  }
  final step = 0.5 / math.max(1e-4, math.sqrt(frobSq));

  for (int iter = 0; iter < 400; iter++) {
    final grad = List<double>.filled(n, 0.0);
    for (int i = 0; i < n; i++) {
      double g = 0.0;
      for (int j = 0; j < n; j++) {
        g += cov[i][j] * w[j];
      }
      grad[i] = 2.0 * g;
    }
    final next = [for (int i = 0; i < n; i++) w[i] - step * grad[i]];
    w = projectBoundedSimplex(
      next,
      lower: minWeight,
      upper: maxWeight,
      groupAssignments: groupAssignments,
      groupBounds: groupBounds,
    );
  }

  return evaluatePortfolio(label, w, expectedReturns, cov, annualRf: annualRf);
}

PortfolioOptPoint solveTargetReturnPortfolio(
  double targetReturn,
  List<double> expectedReturns,
  List<List<double>> cov, {
  double minWeight = 0.0,
  double maxWeight = 1.0,
  List<int>? groupAssignments,
  List<({double min, double max})>? groupBounds,
  double annualRf = 0.03,
  String label = 'Frontier',
}) {
  final n = expectedReturns.length;
  var w = List<double>.filled(n, 1.0 / n);

  double frobSq = 0.0;
  for (int i = 0; i < n; i++) {
    for (int j = 0; j < n; j++) {
      frobSq += cov[i][j] * cov[i][j];
    }
  }
  const rho = 25.0;
  final muNormSq = expectedReturns.fold<double>(0.0, (s, r) => s + r * r);
  final lipschitz = 2.0 * math.sqrt(frobSq) + rho * muNormSq;
  final step = 0.8 / math.max(1e-3, lipschitz);

  for (int iter = 0; iter < 500; iter++) {
    double curRet = 0.0;
    for (int i = 0; i < n; i++) {
      curRet += expectedReturns[i] * w[i];
    }
    final retErr = curRet - targetReturn;

    final grad = List<double>.filled(n, 0.0);
    for (int i = 0; i < n; i++) {
      double covTerm = 0.0;
      for (int j = 0; j < n; j++) {
        covTerm += cov[i][j] * w[j];
      }
      grad[i] = 2.0 * covTerm + rho * retErr * expectedReturns[i];
    }
    final next = [for (int i = 0; i < n; i++) w[i] - step * grad[i]];
    w = projectBoundedSimplex(
      next,
      lower: minWeight,
      upper: maxWeight,
      groupAssignments: groupAssignments,
      groupBounds: groupBounds,
    );
  }

  return evaluatePortfolio(label, w, expectedReturns, cov, annualRf: annualRf);
}

PortfolioOptPoint solveRiskParityPortfolio(
  List<double> expectedReturns,
  List<List<double>> cov, {
  double minWeight = 0.0,
  double maxWeight = 1.0,
  List<int>? groupAssignments,
  List<({double min, double max})>? groupBounds,
  double annualRf = 0.03,
}) {
  final n = expectedReturns.length;
  var w = List<double>.filled(n, 1.0 / n);

  for (int iter = 0; iter < 200; iter++) {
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
      final ratio = rc > 1e-12 ? targetRc / rc : 1.0;
      next[i] = w[i] * math.pow(ratio.clamp(0.2, 5.0), 0.35);
    }
    w = projectBoundedSimplex(
      next,
      lower: minWeight,
      upper: maxWeight,
      groupAssignments: groupAssignments,
      groupBounds: groupBounds,
    );
  }

  return evaluatePortfolio(
    'Risk Parity (ERC)',
    w,
    expectedReturns,
    cov,
    annualRf: annualRf,
  );
}

EfficientFrontierResult computeEfficientFrontierAnalysis(
  List<FactorFund> funds, {
  double minWeight = 0.0,
  double maxWeight = 1.0,
  List<int>? groupAssignments,
  List<({double min, double max})>? groupBounds,
  Map<String, double>? customExpectedReturns,
  bool robustOptimization = false,
  bool excessReturnFrontier = false,
  double annualRf = 0.03,
  String? startYm,
  String? endYm,
  int? maxMonths,
  int numPoints = 25,
  int seed = 42,
}) {
  final rawStats = computeAssetOptimizationStats(
    funds,
    startYm: startYm,
    endYm: endYm,
    maxMonths: maxMonths,
  );
  final n = rawStats.tickers.length;

  final baseExpectedReturns = [
    for (int i = 0; i < n; i++)
      customExpectedReturns != null &&
              customExpectedReturns.containsKey(rawStats.tickers[i])
          ? customExpectedReturns[rawStats.tickers[i]]!
          : rawStats.expectedReturns[i],
  ];

  // Shrinkage covariance when Robust Optimization is enabled
  final optCov = [
    for (int i = 0; i < n; i++) List<double>.from(rawStats.covMatrix[i]),
  ];
  if (robustOptimization) {
    const shrink = 0.20;
    for (int i = 0; i < n; i++) {
      for (int j = 0; j < n; j++) {
        if (i != j) {
          optCov[i][j] *= (1.0 - shrink);
        }
      }
    }
  }

  final stats = AssetOptimizationStats(
    tickers: rawStats.tickers,
    expectedReturns: baseExpectedReturns,
    volatilities: rawStats.volatilities,
    covMatrix: optCov,
    corrMatrix: rawStats.corrMatrix,
    sampleMonths: rawStats.sampleMonths,
  );

  final gmv = solveGmvPortfolio(
    stats.expectedReturns,
    stats.covMatrix,
    minWeight: minWeight,
    maxWeight: maxWeight,
    groupAssignments: groupAssignments,
    groupBounds: groupBounds,
    annualRf: annualRf,
  );

  // Max achievable return under bounds
  final maxRetWeights = projectBoundedSimplex(
    [for (final r in stats.expectedReturns) r * 100.0],
    lower: minWeight,
    upper: maxWeight,
    groupAssignments: groupAssignments,
    groupBounds: groupBounds,
  );
  final maxRetPt = evaluatePortfolio(
    'Max Return',
    maxRetWeights,
    stats.expectedReturns,
    stats.covMatrix,
    annualRf: annualRf,
  );

  final minR = gmv.expectedReturn;
  final maxR = math.max(minR + 1e-4, maxRetPt.expectedReturn);

  List<PortfolioOptPoint> frontier;
  if (!robustOptimization) {
    frontier = <PortfolioOptPoint>[gmv];
    for (int i = 1; i < numPoints; i++) {
      final targetR = minR + (maxR - minR) * (i / (numPoints - 1));
      frontier.add(solveTargetReturnPortfolio(
        targetR,
        stats.expectedReturns,
        stats.covMatrix,
        minWeight: minWeight,
        maxWeight: maxWeight,
        groupAssignments: groupAssignments,
        groupBounds: groupBounds,
        annualRf: annualRf,
      ));
    }
  } else {
    // Michaud-style Resampled Efficient Frontier (16 deterministic perturbations)
    final rng = math.Random(seed);
    const resamples = 16;
    final avgWeights = List.generate(
      numPoints,
      (_) => List<double>.filled(n, 0.0),
    );
    for (int s = 0; s < resamples; s++) {
      final perturbedMu = [
        for (int i = 0; i < n; i++)
          stats.expectedReturns[i] +
              (rng.nextDouble() - 0.5) * 0.4 * stats.volatilities[i],
      ];
      final sGmv = solveGmvPortfolio(
        perturbedMu,
        stats.covMatrix,
        minWeight: minWeight,
        maxWeight: maxWeight,
        groupAssignments: groupAssignments,
        groupBounds: groupBounds,
        annualRf: annualRf,
      );
      final sMaxW = projectBoundedSimplex(
        [for (final r in perturbedMu) r * 100.0],
        lower: minWeight,
        upper: maxWeight,
        groupAssignments: groupAssignments,
        groupBounds: groupBounds,
      );
      final sMaxPt = evaluatePortfolio(
        'Max',
        sMaxW,
        perturbedMu,
        stats.covMatrix,
        annualRf: annualRf,
      );
      final sMinR = sGmv.expectedReturn;
      final sMaxR = math.max(sMinR + 1e-4, sMaxPt.expectedReturn);
      for (int p = 0; p < numPoints; p++) {
        final wList = p == 0
            ? sGmv.weights
            : solveTargetReturnPortfolio(
                sMinR + (sMaxR - sMinR) * (p / (numPoints - 1)),
                perturbedMu,
                stats.covMatrix,
                minWeight: minWeight,
                maxWeight: maxWeight,
                groupAssignments: groupAssignments,
                groupBounds: groupBounds,
                annualRf: annualRf,
              ).weights;
        for (int i = 0; i < n; i++) {
          avgWeights[p][i] += wList[i] / resamples;
        }
      }
    }
    frontier = [
      for (int p = 0; p < numPoints; p++)
        evaluatePortfolio(
          p == 0 ? 'Min Variance (GMV)' : 'Resampled',
          avgWeights[p],
          stats.expectedReturns,
          stats.covMatrix,
          annualRf: annualRf,
        ),
    ];
  }

  var tangency = frontier.first;
  for (final pt in frontier) {
    if (pt.sharpeRatio > tangency.sharpeRatio) {
      tangency = pt;
    }
  }
  tangency = PortfolioOptPoint(
    label: 'Max Sharpe (Tangency)',
    weights: tangency.weights,
    expectedReturn: tangency.expectedReturn,
    volatility: tangency.volatility,
    sharpeRatio: tangency.sharpeRatio,
    riskContributionsPct: tangency.riskContributionsPct,
  );

  final riskParity = solveRiskParityPortfolio(
    stats.expectedReturns,
    stats.covMatrix,
    minWeight: minWeight,
    maxWeight: maxWeight,
    groupAssignments: groupAssignments,
    groupBounds: groupBounds,
    annualRf: annualRf,
  );

  final eqW = List<double>.filled(n, 1.0 / n);
  final equalWeight = evaluatePortfolio(
    'Equal Weight (1/N)',
    eqW,
    stats.expectedReturns,
    stats.covMatrix,
    annualRf: annualRf,
  );

  PortfolioOptPoint mapDisplay(PortfolioOptPoint pt) {
    if (!excessReturnFrontier) return pt;
    return PortfolioOptPoint(
      label: pt.label,
      weights: pt.weights,
      expectedReturn: pt.expectedReturn - annualRf,
      volatility: pt.volatility,
      sharpeRatio: pt.sharpeRatio,
      riskContributionsPct: pt.riskContributionsPct,
    );
  }

  final displayStats = excessReturnFrontier
      ? AssetOptimizationStats(
          tickers: stats.tickers,
          expectedReturns: [
            for (final r in stats.expectedReturns) r - annualRf,
          ],
          volatilities: stats.volatilities,
          covMatrix: stats.covMatrix,
          corrMatrix: stats.corrMatrix,
          sampleMonths: stats.sampleMonths,
        )
      : stats;

  return EfficientFrontierResult(
    stats: displayStats,
    gmv: mapDisplay(gmv),
    tangency: mapDisplay(tangency),
    riskParity: mapDisplay(riskParity),
    equalWeight: mapDisplay(equalWeight),
    frontier: [for (final p in frontier) mapDisplay(p)],
  );
}

/// Out-of-sample walk-forward validation: optimizes on trailing [lookbackMonths],
/// holds out-of-sample for [rebalanceEveryMonths], and tracks realized wealth.
WalkForwardResult runWalkForwardOptimization(
  List<FactorFund> funds, {
  int lookbackMonths = 36,
  int rebalanceEveryMonths = 3,
  double minWeight = 0.0,
  double maxWeight = 1.0,
  double annualRf = 0.03,
  String? startYm,
  String? endYm,
}) {
  if (funds.length < 2) {
    throw StateError('Walk-forward optimization requires at least 2 assets.');
  }
  final maps = [
    for (final f in funds) {for (final r in f.returns) r.date: r.ret},
  ];
  var commonDates = maps.first.keys
      .where((d) => maps.every((m) => m.containsKey(d)))
      .toList()
    ..sort();
  if (startYm != null && startYm.isNotEmpty) {
    commonDates = commonDates.where((d) => d.compareTo(startYm) >= 0).toList();
  }
  if (endYm != null && endYm.isNotEmpty) {
    commonDates = commonDates.where((d) => d.compareTo(endYm) <= 0).toList();
  }
  if (commonDates.length < lookbackMonths + 6) {
    throw StateError(
      'Need at least ${lookbackMonths + 6} overlapping months for ${lookbackMonths}M walk-forward.',
    );
  }

  final k = funds.length;
  final series = [
    for (int i = 0; i < k; i++) [for (final d in commonDates) maps[i][d]!],
  ];

  var wTan = List<double>.filled(k, 1.0 / k);
  var wGmv = List<double>.filled(k, 1.0 / k);
  var wRp = List<double>.filled(k, 1.0 / k);
  final wEq = List<double>.filled(k, 1.0 / k);

  double vTan = 100.0;
  double vGmv = 100.0;
  double vRp = 100.0;
  double vEq = 100.0;

  final oosDates = <String>[];
  final tanW = <double>[];
  final gmvW = <double>[];
  final rpW = <double>[];
  final eqW = <double>[];
  final tanR = <double>[];
  final gmvR = <double>[];
  final rpR = <double>[];
  final eqR = <double>[];
  int rebalances = 0;

  for (int t = lookbackMonths; t < commonDates.length; t++) {
    if ((t - lookbackMonths) % rebalanceEveryMonths == 0) {
      rebalances++;
      final winStart = t - lookbackMonths;
      final means = List<double>.filled(k, 0.0);
      for (int i = 0; i < k; i++) {
        double s = 0.0;
        for (int m = winStart; m < t; m++) {
          s += series[i][m];
        }
        means[i] = s / lookbackMonths;
      }
      final mu = [
        for (final m in means) math.pow(1.0 + m, 12).toDouble() - 1.0,
      ];
      final cov = List.generate(k, (_) => List<double>.filled(k, 0.0));
      for (int i = 0; i < k; i++) {
        for (int j = i; j < k; j++) {
          double s = 0.0;
          for (int m = winStart; m < t; m++) {
            s += (series[i][m] - means[i]) * (series[j][m] - means[j]);
          }
          final ac = (s / (lookbackMonths - 1)) * 12.0;
          cov[i][j] = ac;
          cov[j][i] = ac;
        }
      }

      final gmvPt = solveGmvPortfolio(
        mu,
        cov,
        minWeight: minWeight,
        maxWeight: maxWeight,
        annualRf: annualRf,
      );
      wGmv = gmvPt.weights;

      // Find max Sharpe along 10-point frontier
      final maxRetW = projectBoundedSimplex(
        [for (final r in mu) r * 100.0],
        lower: minWeight,
        upper: maxWeight,
      );
      final maxRetPt = evaluatePortfolio('Max', maxRetW, mu, cov, annualRf: annualRf);
      final minR = gmvPt.expectedReturn;
      final maxR = math.max(minR + 1e-4, maxRetPt.expectedReturn);
      var bestTan = gmvPt;
      for (int p = 1; p < 10; p++) {
        final cand = solveTargetReturnPortfolio(
          minR + (maxR - minR) * (p / 9.0),
          mu,
          cov,
          minWeight: minWeight,
          maxWeight: maxWeight,
          annualRf: annualRf,
        );
        if (cand.sharpeRatio > bestTan.sharpeRatio) bestTan = cand;
      }
      wTan = bestTan.weights;
      wRp = solveRiskParityPortfolio(
        mu,
        cov,
        minWeight: minWeight,
        maxWeight: maxWeight,
        annualRf: annualRf,
      ).weights;
    }

    double rTan = 0.0;
    double rGmv = 0.0;
    double rRp = 0.0;
    double rEq = 0.0;
    for (int i = 0; i < k; i++) {
      final ri = series[i][t];
      rTan += wTan[i] * ri;
      rGmv += wGmv[i] * ri;
      rRp += wRp[i] * ri;
      rEq += wEq[i] * ri;
    }
    vTan *= (1.0 + rTan);
    vGmv *= (1.0 + rGmv);
    vRp *= (1.0 + rRp);
    vEq *= (1.0 + rEq);

    oosDates.add(commonDates[t]);
    tanW.add(vTan);
    gmvW.add(vGmv);
    rpW.add(vRp);
    eqW.add(vEq);
    tanR.add(rTan);
    gmvR.add(rGmv);
    rpR.add(rRp);
    eqR.add(rEq);
  }

  WalkForwardStrategyStats summarize(
    String label,
    List<double> rets,
    List<double> wealth,
  ) {
    final n = rets.length;
    double comp = 1.0;
    for (final r in rets) {
      comp *= (1.0 + r);
    }
    final cagr = math.pow(math.max(1e-9, comp), 12.0 / n).toDouble() - 1.0;
    final mean = rets.reduce((a, b) => a + b) / n;
    final varM = rets.fold<double>(0.0, (s, r) => s + math.pow(r - mean, 2)) /
        math.max(1, n - 1);
    final vol = math.sqrt(math.max(0.0, varM)) * math.sqrt(12.0);
    final sharpe = vol > 1e-6 ? (cagr - annualRf) / vol : 0.0;
    double peak = 100.0;
    double maxDd = 0.0;
    for (final v in wealth) {
      if (v > peak) peak = v;
      final dd = (v - peak) / peak;
      if (dd < maxDd) maxDd = dd;
    }
    return WalkForwardStrategyStats(
      label: label,
      cagr: cagr,
      annualVolatility: vol,
      sharpeRatio: sharpe,
      maxDrawdown: maxDd,
      finalWealth: wealth.last,
    );
  }

  return WalkForwardResult(
    dates: oosDates,
    tangencyWealth: tanW,
    gmvWealth: gmvW,
    riskParityWealth: rpW,
    equalWeightWealth: eqW,
    tangencyStats: summarize('Max Sharpe (OOS)', tanR, tanW),
    gmvStats: summarize('Min Variance (OOS)', gmvR, gmvW),
    riskParityStats: summarize('Risk Parity (OOS)', rpR, rpW),
    equalWeightStats: summarize('Equal Weight (1/N)', eqR, eqW),
    lookbackMonths: lookbackMonths,
    rebalanceCount: rebalances,
  );
}
