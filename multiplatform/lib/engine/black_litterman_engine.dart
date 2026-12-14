import 'dart:math' as math;
import 'factor_engine.dart';
import 'optimization_engine.dart';

enum BlViewType {
  absolute('Absolute View'),
  relative('Relative View (A > B)');

  final String label;
  const BlViewType(this.label);
}

class BlInvestorView {
  final BlViewType type;
  final String assetA;
  final String? assetB;
  final double expectedReturnPct;
  final double confidencePct;

  const BlInvestorView({
    required this.type,
    required this.assetA,
    this.assetB,
    required this.expectedReturnPct,
    this.confidencePct = 60.0,
  });
}

class BlAssetRow {
  final String ticker;
  final double priorWeight;
  final double blWeight;
  final double impliedReturn;
  final double posteriorReturn;
  final double historicalReturn;
  final double volatility;

  const BlAssetRow({
    required this.ticker,
    required this.priorWeight,
    required this.blWeight,
    required this.impliedReturn,
    required this.posteriorReturn,
    required this.historicalReturn,
    required this.volatility,
  });

  double get weightDelta => blWeight - priorWeight;
  double get returnDelta => posteriorReturn - impliedReturn;
}

class BlRollingWeightPoint {
  final String date;
  final List<double> weights;

  const BlRollingWeightPoint({
    required this.date,
    required this.weights,
  });
}

class BlFactorView {
  final String factorKey;
  final String factorSymbol;
  final double expectedPremiumPct;
  final double confidencePct;

  const BlFactorView({
    required this.factorKey,
    required this.factorSymbol,
    required this.expectedPremiumPct,
    this.confidencePct = 60.0,
  });
}

class BlSweepPoint {
  final String label;
  final double confidencePct;
  final List<double> weights;
  final double expectedReturn;
  final double volatility;
  final double sharpeRatio;

  const BlSweepPoint({
    required this.label,
    required this.confidencePct,
    required this.weights,
    required this.expectedReturn,
    required this.volatility,
    required this.sharpeRatio,
  });
}

class BlScenarioRow {
  final String scenario;
  final double expectedReturn;
  final double volatility;
  final double sharpeRatio;
  final double trackingError;
  final List<double> weights;

  const BlScenarioRow({
    required this.scenario,
    required this.expectedReturn,
    required this.volatility,
    required this.sharpeRatio,
    required this.trackingError,
    required this.weights,
  });
}

class BlackLittermanResult {
  final List<BlAssetRow> assets;
  final PortfolioOptPoint priorPortfolio;
  final PortfolioOptPoint posteriorPortfolio;
  final List<BlRollingWeightPoint> rollingWeights;
  final double trackingErrorVsPrior;
  final double informationRatioVsPrior;
  final double effectiveRiskAversion;
  final int sampleMonths;

  const BlackLittermanResult({
    required this.assets,
    required this.priorPortfolio,
    required this.posteriorPortfolio,
    required this.rollingWeights,
    this.trackingErrorVsPrior = 0.0,
    this.informationRatioVsPrior = 0.0,
    this.effectiveRiskAversion = 2.5,
    required this.sampleMonths,
  });
}

/// Derives implied risk aversion δ = (μ_target - Rf) / σ_p² from a target
/// benchmark return and prior portfolio covariance.
double deriveRiskAversion(
  List<double> priorWeights,
  List<List<double>> cov, {
  required double targetReturnAnnual,
  double annualRf = 0.03,
}) {
  final n = priorWeights.length;
  double variance = 0.0;
  for (int i = 0; i < n; i++) {
    for (int j = 0; j < n; j++) {
      variance += priorWeights[i] * cov[i][j] * priorWeights[j];
    }
  }
  if (variance <= 1e-8) return 2.5;
  return ((targetReturnAnnual - annualRf) / variance).clamp(0.5, 10.0);
}

/// Solves Black-Litterman posterior returns and covariance from equilibrium prior
/// and investor views, then optimizes posterior weights under box constraints.
BlackLittermanResult runBlackLitterman({
  required List<FactorFund> funds,
  required List<double> priorWeights,
  required List<BlInvestorView> views,
  List<BlFactorView> factorViews = const [],
  List<FactorObservation> factorSeries = const [],
  double riskAversion = 2.5,
  double? targetBenchmarkReturn,
  double tau = 0.05,
  double minWeight = 0.0,
  double maxWeight = 1.0,
  double annualRf = 0.03,
  int rollingLookbackMonths = 36,
  int? maxMonths,
}) {
  final stats = computeAssetOptimizationStats(funds, maxMonths: maxMonths);
  final n = stats.tickers.length;
  final sumPrior = priorWeights.fold<double>(0.0, (a, b) => a + b);
  final wPrior = sumPrior > 0
      ? [for (final w in priorWeights) w / sumPrior]
      : List<double>.filled(n, 1.0 / n);

  final effectiveDelta = targetBenchmarkReturn != null
      ? deriveRiskAversion(
          wPrior,
          stats.covMatrix,
          targetReturnAnnual: targetBenchmarkReturn,
          annualRf: annualRf,
        )
      : riskAversion;

  // Convert factor views into asset-space P rows if factorSeries provided
  final extraViews = _translateFactorViews(
    funds: funds,
    factorViews: factorViews,
    factorSeries: factorSeries,
    annualRf: annualRf,
  );

  final solved = _solvePosterior(
    tickers: stats.tickers,
    cov: stats.covMatrix,
    wPrior: wPrior,
    views: views,
    extraAssetViews: extraViews,
    riskAversion: effectiveDelta,
    tau: tau,
    minWeight: minWeight,
    maxWeight: maxWeight,
    annualRf: annualRf,
  );

  final priorPort = evaluatePortfolio(
    'Equilibrium Prior',
    wPrior,
    solved.muBl,
    solved.covBl,
    annualRf: annualRf,
  );

  // Tracking Error & Information Ratio vs. Equilibrium Prior
  double teVar = 0.0;
  for (int i = 0; i < n; i++) {
    final di = solved.optPoint.weights[i] - wPrior[i];
    for (int j = 0; j < n; j++) {
      final dj = solved.optPoint.weights[j] - wPrior[j];
      teVar += di * solved.covBl[i][j] * dj;
    }
  }
  final te = math.sqrt(math.max(0.0, teVar));
  final activeRet =
      solved.optPoint.expectedReturn - priorPort.expectedReturn;
  final ir = te > 1e-6 ? activeRet / te : 0.0;

  // Rolling Black-Litterman allocation drift
  final rollingWeights = _computeRollingBlWeights(
    funds: funds,
    wPrior: wPrior,
    views: views,
    extraAssetViews: extraViews,
    riskAversion: effectiveDelta,
    tau: tau,
    minWeight: minWeight,
    maxWeight: maxWeight,
    annualRf: annualRf,
    lookbackMonths: rollingLookbackMonths,
  );

  return BlackLittermanResult(
    assets: [
      for (int i = 0; i < n; i++)
        BlAssetRow(
          ticker: stats.tickers[i],
          priorWeight: wPrior[i],
          blWeight: solved.optPoint.weights[i],
          impliedReturn: solved.pi[i],
          posteriorReturn: solved.muBl[i],
          historicalReturn: stats.expectedReturns[i],
          volatility: stats.volatilities[i],
        ),
    ],
    priorPortfolio: priorPort,
    posteriorPortfolio: solved.optPoint,
    rollingWeights: rollingWeights,
    trackingErrorVsPrior: te,
    informationRatioVsPrior: ir,
    effectiveRiskAversion: effectiveDelta,
    sampleMonths: stats.sampleMonths,
  );
}

List<({List<double> pRow, double qExcess, double conf})> _translateFactorViews({
  required List<FactorFund> funds,
  required List<BlFactorView> factorViews,
  required List<FactorObservation> factorSeries,
  required double annualRf,
}) {
  if (factorViews.isEmpty || factorSeries.isEmpty) return const [];
  final n = funds.length;
  final betasByFactor = <String, List<double>>{};
  for (final fv in factorViews) {
    if (betasByFactor.containsKey(fv.factorKey)) continue;
    final betas = List<double>.filled(n, 0.0);
    for (int i = 0; i < n; i++) {
      try {
        final aligned = alignFundWithFactors(funds[i].returns, factorSeries);
        final reg = runMultivariateRegression(
          aligned,
          const ['mkt_rf', 'smb', 'hml', 'rmw', 'cma', 'mom'],
        );
        final match = reg.loadings.where((l) => l.key == fv.factorKey).firstOrNull;
        betas[i] = match?.beta ?? 0.0;
      } catch (_) {}
    }
    betasByFactor[fv.factorKey] = betas;
  }

  final out = <({List<double> pRow, double qExcess, double conf})>[];
  for (final fv in factorViews) {
    final betas = betasByFactor[fv.factorKey];
    if (betas == null) continue;
    final norm = betas.fold<double>(0.0, (s, b) => s + b.abs());
    if (norm < 1e-4) continue;
    final pRow = [for (final b in betas) b / norm];
    out.add((
      pRow: pRow,
      qExcess: (fv.expectedPremiumPct / 100.0),
      conf: (fv.confidencePct / 100.0).clamp(0.05, 0.99),
    ));
  }
  return out;
}

/// Sweeps view confidence from 10% to 95% to visualize weight sensitivity.
List<BlSweepPoint> runBlConfidenceSweep({
  required List<FactorFund> funds,
  required List<double> priorWeights,
  required List<BlInvestorView> views,
  List<BlFactorView> factorViews = const [],
  List<FactorObservation> factorSeries = const [],
  double riskAversion = 2.5,
  double? targetBenchmarkReturn,
  double tau = 0.05,
  double minWeight = 0.0,
  double maxWeight = 1.0,
  double annualRf = 0.03,
  int? maxMonths,
}) {
  const confLevels = [10.0, 18.0, 26.0, 35.0, 44.0, 52.0, 60.0, 69.0, 77.0, 86.0, 95.0];
  final out = <BlSweepPoint>[];
  for (final c in confLevels) {
    final sweptViews = [
      for (final v in views)
        BlInvestorView(
          type: v.type,
          assetA: v.assetA,
          assetB: v.assetB,
          expectedReturnPct: v.expectedReturnPct,
          confidencePct: c,
        ),
    ];
    final sweptFactor = [
      for (final fv in factorViews)
        BlFactorView(
          factorKey: fv.factorKey,
          factorSymbol: fv.factorSymbol,
          expectedPremiumPct: fv.expectedPremiumPct,
          confidencePct: c,
        ),
    ];
    final res = runBlackLitterman(
      funds: funds,
      priorWeights: priorWeights,
      views: sweptViews,
      factorViews: sweptFactor,
      factorSeries: factorSeries,
      riskAversion: riskAversion,
      targetBenchmarkReturn: targetBenchmarkReturn,
      tau: tau,
      minWeight: minWeight,
      maxWeight: maxWeight,
      annualRf: annualRf,
      rollingLookbackMonths: 9999, // skip rolling inside sweep
      maxMonths: maxMonths,
    );
    out.add(BlSweepPoint(
      label: '${c.toInt()}%',
      confidencePct: c,
      weights: res.posteriorPortfolio.weights,
      expectedReturn: res.posteriorPortfolio.expectedReturn,
      volatility: res.posteriorPortfolio.volatility,
      sharpeRatio: res.posteriorPortfolio.sharpeRatio,
    ));
  }
  return out;
}

enum BlAutoViewBasis {
  sharpe('Sharpe Ratio'),
  momentum12m('12M Momentum'),
  cagr('Full CAGR');

  final String label;
  const BlAutoViewBasis(this.label);
}

/// Auto-generates data-driven investor views using configurable [empiricalWeight]
/// (0.0 = pure equilibrium prior, 1.0 = pure empirical return) and [basis].
List<BlInvestorView> generateAutoBlViews(
  List<FactorFund> funds, {
  List<double>? impliedReturns,
  double empiricalWeight = 0.65,
  BlAutoViewBasis basis = BlAutoViewBasis.sharpe,
  int? maxMonths,
}) {
  if (funds.length < 2) return const [];
  final stats = computeAssetOptimizationStats(funds, maxMonths: maxMonths);
  final empW = empiricalWeight.clamp(0.0, 1.0);

  // Compute trailing 12M return for each fund if needed
  final trailing12m = <String, double>{};
  for (final f in funds) {
    final rets = f.returns;
    if (rets.isEmpty) {
      trailing12m[f.ticker] = 0.0;
    } else {
      final slice = rets.length > 12 ? rets.sublist(rets.length - 12) : rets;
      double comp = 1.0;
      for (final r in slice) {
        comp *= (1.0 + r.ret);
      }
      trailing12m[f.ticker] = (comp - 1.0) * 100.0;
    }
  }

  final ranked = [
    for (int i = 0; i < stats.tickers.length; i++)
      (() {
        final ticker = stats.tickers[i];
        final histPct = basis == BlAutoViewBasis.momentum12m
            ? (trailing12m[ticker] ?? stats.expectedReturns[i] * 100.0)
            : stats.expectedReturns[i] * 100.0;
        final piPct = (impliedReturns != null && i < impliedReturns.length)
            ? impliedReturns[i] * 100.0
            : histPct;
        final blendedPct = empW * histPct + (1.0 - empW) * piPct;
        final score = switch (basis) {
          BlAutoViewBasis.sharpe => stats.volatilities[i] > 1e-6
              ? (blendedPct / 100.0) / stats.volatilities[i]
              : 0.0,
          BlAutoViewBasis.momentum12m => trailing12m[ticker] ?? 0.0,
          BlAutoViewBasis.cagr => stats.expectedReturns[i] * 100.0,
        };
        return (
          ticker: ticker,
          retPct: blendedPct,
          score: score,
        );
      })(),
  ]..sort((a, b) => b.score.compareTo(a.score));

  final top = ranked.first;
  final bottom = ranked.last;
  return [
    BlInvestorView(
      type: BlViewType.absolute,
      assetA: top.ticker,
      expectedReturnPct: double.parse(top.retPct.clamp(-20.0, 55.0).toStringAsFixed(1)),
      confidencePct: 65.0,
    ),
    if (ranked.length >= 2)
      BlInvestorView(
        type: BlViewType.relative,
        assetA: top.ticker,
        assetB: bottom.ticker,
        expectedReturnPct: double.parse(
          ((top.retPct - bottom.retPct) * 0.5).clamp(1.0, 20.0).toStringAsFixed(1),
        ),
        confidencePct: 50.0,
      ),
  ];
}

class BlAutoComparisonRow {
  final BlAutoViewBasis basis;
  final List<BlInvestorView> views;
  final double expectedReturn;
  final double volatility;
  final double sharpeRatio;
  final double trackingError;
  final List<double> weights;

  const BlAutoComparisonRow({
    required this.basis,
    required this.views,
    required this.expectedReturn,
    required this.volatility,
    required this.sharpeRatio,
    required this.trackingError,
    required this.weights,
  });
}

/// Evaluates all auto-view bases (Sharpe, 12M Momentum, Full CAGR) side by side.
List<BlAutoComparisonRow> runBlAutoComparison({
  required List<FactorFund> funds,
  required List<double> priorWeights,
  List<double>? impliedReturns,
  double empiricalWeight = 0.65,
  double riskAversion = 2.5,
  double? targetBenchmarkReturn,
  double tau = 0.05,
  double minWeight = 0.0,
  double maxWeight = 1.0,
  double annualRf = 0.03,
  int? maxMonths,
}) {
  final out = <BlAutoComparisonRow>[];
  for (final basis in BlAutoViewBasis.values) {
    final views = generateAutoBlViews(
      funds,
      impliedReturns: impliedReturns,
      empiricalWeight: empiricalWeight,
      basis: basis,
      maxMonths: maxMonths,
    );
    final res = runBlackLitterman(
      funds: funds,
      priorWeights: priorWeights,
      views: views,
      riskAversion: riskAversion,
      targetBenchmarkReturn: targetBenchmarkReturn,
      tau: tau,
      minWeight: minWeight,
      maxWeight: maxWeight,
      annualRf: annualRf,
      rollingLookbackMonths: 9999,
      maxMonths: maxMonths,
    );
    out.add(BlAutoComparisonRow(
      basis: basis,
      views: views,
      expectedReturn: res.posteriorPortfolio.expectedReturn,
      volatility: res.posteriorPortfolio.volatility,
      sharpeRatio: res.posteriorPortfolio.sharpeRatio,
      trackingError: res.trackingErrorVsPrior,
      weights: res.posteriorPortfolio.weights,
    ));
  }
  return out;
}

/// Sweeps expected return assumptions (-10% to +15% shock) at 11 steps.
List<BlSweepPoint> runBlReturnSweep({
  required List<FactorFund> funds,
  required List<double> priorWeights,
  required List<BlInvestorView> views,
  List<BlFactorView> factorViews = const [],
  List<FactorObservation> factorSeries = const [],
  double riskAversion = 2.5,
  double? targetBenchmarkReturn,
  double tau = 0.05,
  double minWeight = 0.0,
  double maxWeight = 1.0,
  double annualRf = 0.03,
  int? maxMonths,
}) {
  const shocks = [-10.0, -7.5, -5.0, -2.5, 0.0, 2.5, 5.0, 7.5, 10.0, 12.5, 15.0];
  final out = <BlSweepPoint>[];
  for (final s in shocks) {
    final sweptViews = [
      for (final v in views)
        BlInvestorView(
          type: v.type,
          assetA: v.assetA,
          assetB: v.assetB,
          expectedReturnPct: v.expectedReturnPct + s,
          confidencePct: v.confidencePct,
        ),
    ];
    final res = runBlackLitterman(
      funds: funds,
      priorWeights: priorWeights,
      views: sweptViews,
      factorViews: factorViews,
      factorSeries: factorSeries,
      riskAversion: riskAversion,
      targetBenchmarkReturn: targetBenchmarkReturn,
      tau: tau,
      minWeight: minWeight,
      maxWeight: maxWeight,
      annualRf: annualRf,
      rollingLookbackMonths: 9999,
      maxMonths: maxMonths,
    );
    out.add(BlSweepPoint(
      label: '${s >= 0 ? '+' : ''}${s.toInt()}%',
      confidencePct: s,
      weights: res.posteriorPortfolio.weights,
      expectedReturn: res.posteriorPortfolio.expectedReturn,
      volatility: res.posteriorPortfolio.volatility,
      sharpeRatio: res.posteriorPortfolio.sharpeRatio,
    ));
  }
  return out;
}
List<BlScenarioRow> runBlScenarioMatrix({
  required List<FactorFund> funds,
  required List<double> priorWeights,
  required List<BlInvestorView> views,
  List<BlFactorView> factorViews = const [],
  List<FactorObservation> factorSeries = const [],
  double riskAversion = 2.5,
  double? targetBenchmarkReturn,
  double tau = 0.05,
  double minWeight = 0.0,
  double maxWeight = 1.0,
  double annualRf = 0.03,
  int? maxMonths,
}) {
  const scenarios = [
    (name: 'Bear (-6% Shock)', deltaPct: -6.0),
    (name: 'Base (Current Views)', deltaPct: 0.0),
    (name: 'Bull (+6% Shock)', deltaPct: 6.0),
  ];
  final out = <BlScenarioRow>[];
  for (final sc in scenarios) {
    final sViews = [
      for (final v in views)
        BlInvestorView(
          type: v.type,
          assetA: v.assetA,
          assetB: v.assetB,
          expectedReturnPct: v.expectedReturnPct + sc.deltaPct,
          confidencePct: v.confidencePct,
        ),
    ];
    final sFactor = [
      for (final fv in factorViews)
        BlFactorView(
          factorKey: fv.factorKey,
          factorSymbol: fv.factorSymbol,
          expectedPremiumPct: fv.expectedPremiumPct + sc.deltaPct * 0.5,
          confidencePct: fv.confidencePct,
        ),
    ];
    final res = runBlackLitterman(
      funds: funds,
      priorWeights: priorWeights,
      views: sViews,
      factorViews: sFactor,
      factorSeries: factorSeries,
      riskAversion: riskAversion,
      targetBenchmarkReturn: targetBenchmarkReturn,
      tau: tau,
      minWeight: minWeight,
      maxWeight: maxWeight,
      annualRf: annualRf,
      rollingLookbackMonths: 9999,
      maxMonths: maxMonths,
    );
    out.add(BlScenarioRow(
      scenario: sc.name,
      expectedReturn: res.posteriorPortfolio.expectedReturn,
      volatility: res.posteriorPortfolio.volatility,
      sharpeRatio: res.posteriorPortfolio.sharpeRatio,
      trackingError: res.trackingErrorVsPrior,
      weights: res.posteriorPortfolio.weights,
    ));
  }
  return out;
}

({
  List<double> pi,
  List<double> muBl,
  List<List<double>> covBl,
  PortfolioOptPoint optPoint,
}) _solvePosterior({
  required List<String> tickers,
  required List<List<double>> cov,
  required List<double> wPrior,
  required List<BlInvestorView> views,
  List<({List<double> pRow, double qExcess, double conf})> extraAssetViews = const [],
  required double riskAversion,
  required double tau,
  required double minWeight,
  required double maxWeight,
  required double annualRf,
}) {
  final n = tickers.length;
  final tickerIdx = {for (int i = 0; i < n; i++) tickers[i]: i};

  // Implied equilibrium excess returns: Pi = delta * Sigma * w_mkt
  final pi = List<double>.filled(n, 0.0);
  for (int i = 0; i < n; i++) {
    double s = 0.0;
    for (int j = 0; j < n; j++) {
      s += cov[i][j] * wPrior[j];
    }
    pi[i] = riskAversion * s;
  }

  // Filter valid views against active tickers
  final validP = <List<double>>[];
  final validQ = <double>[];
  final validConf = <double>[];

  for (final v in views) {
    final idxA = tickerIdx[v.assetA];
    if (idxA == null) continue;
    final row = List<double>.filled(n, 0.0);
    if (v.type == BlViewType.absolute) {
      row[idxA] = 1.0;
      validQ.add((v.expectedReturnPct / 100.0) - annualRf);
    } else {
      final idxB = v.assetB != null ? tickerIdx[v.assetB!] : null;
      if (idxB == null || idxB == idxA) continue;
      row[idxA] = 1.0;
      row[idxB] = -1.0;
      validQ.add(v.expectedReturnPct / 100.0);
    }
    validP.add(row);
    validConf.add((v.confidencePct / 100.0).clamp(0.05, 0.99));
  }
  for (final ev in extraAssetViews) {
    if (ev.pRow.length == n) {
      validP.add(ev.pRow);
      validQ.add(ev.qExcess);
      validConf.add(ev.conf);
    }
  }

  List<double> muBl;
  List<List<double>> covBl;

  if (validP.isEmpty) {
    muBl = [for (final p in pi) p + annualRf];
    covBl = [for (final r in cov) List<double>.from(r)];
  } else {
    final k = validP.length;
    final tauCov = [
      for (int i = 0; i < n; i++)
        [for (int j = 0; j < n; j++) cov[i][j] * tau + (i == j ? 1e-8 : 0.0)],
    ];
    final tauCovInv = invertMatrix(tauCov);

    // Omega diagonal: (1 - conf) / conf * (p^T * tauCov * p)
    final omegaInvDiag = List<double>.filled(k, 0.0);
    for (int m = 0; m < k; m++) {
      double pTauCovP = 0.0;
      for (int i = 0; i < n; i++) {
        for (int j = 0; j < n; j++) {
          pTauCovP += validP[m][i] * tauCov[i][j] * validP[m][j];
        }
      }
      final conf = validConf[m];
      final omegaVal = math.max(1e-6, ((1.0 - conf) / conf) * pTauCovP);
      omegaInvDiag[m] = 1.0 / omegaVal;
    }

    // Precision matrix M = (tau*Sigma)^-1 + P^T * Omega^-1 * P
    final mMat = [
      for (int i = 0; i < n; i++)
        [
          for (int j = 0; j < n; j++)
            tauCovInv[i][j] +
                [
                  for (int m = 0; m < k; m++)
                    validP[m][i] * omegaInvDiag[m] * validP[m][j],
                ].fold<double>(0.0, (a, b) => a + b),
        ],
    ];
    final mInv = invertMatrix(mMat);

    // RHS = (tau*Sigma)^-1 * Pi + P^T * Omega^-1 * Q
    final rhs = List<double>.filled(n, 0.0);
    for (int i = 0; i < n; i++) {
      double t1 = 0.0;
      for (int j = 0; j < n; j++) {
        t1 += tauCovInv[i][j] * pi[j];
      }
      double t2 = 0.0;
      for (int m = 0; m < k; m++) {
        t2 += validP[m][i] * omegaInvDiag[m] * validQ[m];
      }
      rhs[i] = t1 + t2;
    }

    final muExcessBl = List<double>.filled(n, 0.0);
    for (int i = 0; i < n; i++) {
      double s = 0.0;
      for (int j = 0; j < n; j++) {
        s += mInv[i][j] * rhs[j];
      }
      muExcessBl[i] = s;
    }

    muBl = [for (final e in muExcessBl) e + annualRf];
    covBl = [
      for (int i = 0; i < n; i++)
        [for (int j = 0; j < n; j++) cov[i][j] + mInv[i][j]],
    ];
  }

  // Find Max Sharpe portfolio on posterior (muBl, covBl)
  final gmv = solveGmvPortfolio(
    muBl,
    covBl,
    minWeight: minWeight,
    maxWeight: maxWeight,
    annualRf: annualRf,
  );
  final maxRetW = projectBoundedSimplex(
    [for (final r in muBl) r * 100.0],
    lower: minWeight,
    upper: maxWeight,
  );
  final maxRetPt = evaluatePortfolio('Max', maxRetW, muBl, covBl, annualRf: annualRf);
  final minR = gmv.expectedReturn;
  final maxR = math.max(minR + 1e-4, maxRetPt.expectedReturn);

  var best = gmv;
  for (int p = 1; p < 32; p++) {
    final cand = solveTargetReturnPortfolio(
      minR + (maxR - minR) * (p / 31.0),
      muBl,
      covBl,
      minWeight: minWeight,
      maxWeight: maxWeight,
      annualRf: annualRf,
      label: 'Black-Litterman Optimal',
    );
    if (cand.sharpeRatio > best.sharpeRatio) {
      best = cand;
    }
  }

  return (
    pi: [for (final p in pi) p + annualRf],
    muBl: muBl,
    covBl: covBl,
    optPoint: PortfolioOptPoint(
      label: 'Black-Litterman Optimal',
      weights: best.weights,
      expectedReturn: best.expectedReturn,
      volatility: best.volatility,
      sharpeRatio: best.sharpeRatio,
      riskContributionsPct: best.riskContributionsPct,
      diversificationRatio: best.diversificationRatio,
      effectiveBets: best.effectiveBets,
    ),
  );
}

List<BlRollingWeightPoint> _computeRollingBlWeights({
  required List<FactorFund> funds,
  required List<double> wPrior,
  required List<BlInvestorView> views,
  List<({List<double> pRow, double qExcess, double conf})> extraAssetViews = const [],
  required double riskAversion,
  required double tau,
  required double minWeight,
  required double maxWeight,
  required double annualRf,
  required int lookbackMonths,
}) {
  final maps = [
    for (final f in funds) {for (final r in f.returns) r.date: r.ret},
  ];
  final commonDates = maps.first.keys
      .where((d) => maps.every((m) => m.containsKey(d)))
      .toList()
    ..sort();
  if (commonDates.length < lookbackMonths + 3) return const [];

  final k = funds.length;
  final tickers = [for (final f in funds) f.ticker];
  final series = [
    for (int i = 0; i < k; i++) [for (final d in commonDates) maps[i][d]!],
  ];

  final out = <BlRollingWeightPoint>[];
  for (int t = lookbackMonths; t <= commonDates.length; t += 3) {
    final start = t - lookbackMonths;
    final means = List<double>.filled(k, 0.0);
    for (int i = 0; i < k; i++) {
      double s = 0.0;
      for (int m = start; m < t; m++) {
        s += series[i][m];
      }
      means[i] = s / lookbackMonths;
    }
    final cov = List.generate(k, (_) => List<double>.filled(k, 0.0));
    for (int i = 0; i < k; i++) {
      for (int j = i; j < k; j++) {
        double s = 0.0;
        for (int m = start; m < t; m++) {
          s += (series[i][m] - means[i]) * (series[j][m] - means[j]);
        }
        final ac = (s / (lookbackMonths - 1)) * 12.0;
        cov[i][j] = ac;
        cov[j][i] = ac;
      }
    }
    try {
      final solved = _solvePosterior(
        tickers: tickers,
        cov: cov,
        wPrior: wPrior,
        views: views,
        extraAssetViews: extraAssetViews,
        riskAversion: riskAversion,
        tau: tau,
        minWeight: minWeight,
        maxWeight: maxWeight,
        annualRf: annualRf,
      );
      out.add(BlRollingWeightPoint(
        date: commonDates[t - 1],
        weights: solved.optPoint.weights,
      ));
    } catch (_) {}
  }
  return out;
}
