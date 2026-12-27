import 'dart:math' as math;

import 'factor_engine.dart';
import 'portfolio_optimizer_engine.dart';
import 'tactical_engine.dart';
import 'trading_friction_engine.dart';

/// Rolling (fixed-length) vs. expanding (all-history-to-date) training window
/// used during out-of-sample walk-forward validation (#301).
enum WalkForwardWindowMode {
  rolling('Rolling'),
  expanding('Expanding');

  final String label;
  const WalkForwardWindowMode(this.label);
}

enum WalkForwardKind { optimizer, tactical }

/// Walk-forward validation metrics for one optimizer objective+estimator or
/// one tactical timing rule (#301).
class WalkForwardCandidateRow {
  final String id;
  final String label;
  final String estimatorLabel;
  final double inSampleSharpe;
  final double oosSharpe;
  final double sharpeDegradation;
  final double oosCagr;
  final double oosVol;
  final double oosMaxDd;
  final double annualTurnoverPct;
  final double netOosCagr;
  final double netOosSharpe;
  final double netOosMaxDd;
  final double costDragBpsPerYear;
  final int rebalanceCount;
  final List<double> oosGrowth;
  final List<double> netOosGrowth;
  final List<double> grossMonthlyReturns;
  final List<double> netMonthlyReturns;
  final List<Map<String, double>> oosWeights;

  const WalkForwardCandidateRow({
    required this.id,
    required this.label,
    required this.estimatorLabel,
    required this.inSampleSharpe,
    required this.oosSharpe,
    required this.sharpeDegradation,
    required this.oosCagr,
    required this.oosVol,
    required this.oosMaxDd,
    required this.annualTurnoverPct,
    required this.netOosCagr,
    required this.netOosSharpe,
    required this.netOosMaxDd,
    required this.costDragBpsPerYear,
    required this.rebalanceCount,
    required this.oosGrowth,
    required this.netOosGrowth,
    required this.grossMonthlyReturns,
    required this.netMonthlyReturns,
    required this.oosWeights,
  });
}

/// Complete out-of-sample walk-forward validation output (#301).
class WalkForwardValidationResult {
  final WalkForwardKind kind;
  final WalkForwardWindowMode windowMode;
  final int trainMonths;
  final int testMonths;
  final String? asOfDate;
  final LiquidityTier liquidityTier;
  final double oneWayCostBps;
  final String startDate;
  final String endDate;
  final List<String> dates;
  final List<double> benchmarkGrowth;
  final List<WalkForwardCandidateRow> rows;

  const WalkForwardValidationResult({
    required this.kind,
    required this.windowMode,
    required this.trainMonths,
    required this.testMonths,
    this.asOfDate,
    required this.liquidityTier,
    required this.oneWayCostBps,
    required this.startDate,
    required this.endDate,
    required this.dates,
    required this.benchmarkGrowth,
    required this.rows,
  });
}

/// Default optimizer objectives evaluated in walk-forward validation (#301).
const List<OptimizationGoal> kDefaultWalkForwardOptimizerGoals = [
  OptimizationGoal.maxSharpe,
  OptimizationGoal.riskParity,
  OptimizationGoal.hrp,
  OptimizationGoal.minCvar,
];

/// Runs a strict zero-look-ahead rolling or expanding walk-forward validation
/// across [goals] x [estimators] (defaults to Max Sharpe, Risk Parity, HRP,
/// and Min CVaR under both Ledoit-Wolf and Sample covariance), deducting
/// drift-adjusted turnover friction from [trading_friction_engine.dart] (#301).
WalkForwardValidationResult runOptimizerWalkForwardValidation({
  required List<FactorFund> funds,
  FactorFund? benchmark,
  List<OptimizationGoal> goals = kDefaultWalkForwardOptimizerGoals,
  List<CovarianceEstimator> estimators = CovarianceEstimator.values,
  WalkForwardWindowMode windowMode = WalkForwardWindowMode.rolling,
  int trainMonths = 36,
  int testMonths = 3,
  double annualRf = 0.03,
  LiquidityTier liquidityTier = LiquidityTier.largeEtfOrStock,
  double? oneWayCostBpsOverride,
  String? asOfDate,
  double minWeightPct = 0.0,
  double maxWeightPct = 100.0,
}) {
  if (funds.length < 2) {
    throw StateError(
      'Walk-forward optimizer validation requires at least 2 assets.',
    );
  }
  final effTrain = math.max(12, trainMonths);
  final effTest = math.max(1, testMonths);
  final cutoffYm = _normalizeCutoffYm(asOfDate);
  final oneWayBps = oneWayCostBpsOverride ?? liquidityTier.defaultOneWayBps;

  final maps = [
    for (final f in funds)
      {
        for (final r in f.returns)
          if (cutoffYm == null || r.date.compareTo(cutoffYm) <= 0)
            r.date: r.ret,
      },
  ];
  final commonDates = maps.first.keys
      .where((d) => maps.every((m) => m.containsKey(d)))
      .toList()
    ..sort();
  if (commonDates.length < effTrain + 6) {
    throw StateError(
      'Need at least ${effTrain + 6} overlapping months through '
      '${cutoffYm ?? 'latest'} (found ${commonDates.length}).',
    );
  }

  final k = funds.length;
  final tickers = [for (final f in funds) f.ticker];
  final series = <List<double>>[
    for (int i = 0; i < k; i++) [for (final d in commonDates) maps[i][d]!],
  ];

  final benchMap = benchmark != null
      ? {
          for (final r in benchmark.returns)
            if (cutoffYm == null || r.date.compareTo(cutoffYm) <= 0)
              r.date: r.ret,
        }
      : <String, double>{};
  final benchRets = List<double>.generate(commonDates.length, (m) {
    final hit = benchMap[commonDates[m]];
    if (hit != null) return hit;
    double s = 0.0;
    for (int i = 0; i < k; i++) {
      s += series[i][m] / k;
    }
    return s;
  });

  final lower = List<double>.filled(k, (minWeightPct / 100.0).clamp(0.0, 1.0));
  final upper = List<double>.filled(k, (maxWeightPct / 100.0).clamp(0.0, 1.0));

  final oosDates = commonDates.sublist(effTrain);
  final benchGrowth = _compoundFromReturns(benchRets.sublist(effTrain));
  final rows = <WalkForwardCandidateRow>[];

  for (final goal in goals) {
    for (final est in estimators) {
      var curW = List<double>.filled(k, 1.0 / k);
      final grossRets = <double>[];
      final netRets = <double>[];
      final grossGrowth = <double>[];
      final netGrowth = <double>[];
      final oosWeights = <Map<String, double>>[];
      final isSharpes = <double>[];

      double gGross = 10000.0;
      double gNet = 10000.0;
      double totalTurnover = 0.0;
      int rebalances = 0;

      for (int t = effTrain; t < commonDates.length; t++) {
        final shouldRebal = (t - effTrain) % effTest == 0;
        double stepTurnover = 0.0;

        if (shouldRebal) {
          rebalances++;
          final winStart =
              windowMode == WalkForwardWindowMode.rolling ? t - effTrain : 0;
          final mLen = t - winStart;
          final subSeries = <List<double>>[
            for (int i = 0; i < k; i++) series[i].sublist(winStart, t),
          ];
          final subBench = benchRets.sublist(winStart, t);
          final stats = _windowStats(subSeries, mLen);
          final usedCov = est == CovarianceEstimator.ledoitWolf
              ? ledoitWolfShrinkMatrix(stats.cov, stats.vols, mLen).shrunkCov
              : stats.cov;
          final corr = _covToCorr(usedCov, stats.vols);

          final nextW = solveGoalWeightsForWindow(
            goal: goal,
            mu: stats.mu,
            cov: usedCov,
            corr: corr,
            series: subSeries,
            benchRets: subBench,
            rf: annualRf,
            lower: lower,
            upper: upper,
          );

          // In-sample Sharpe of the selected weights strictly inside [winStart..t-1].
          final trainPortRets = List<double>.generate(mLen, (idx) {
            double r = 0.0;
            for (int i = 0; i < k; i++) {
              r += nextW[i] * subSeries[i][idx];
            }
            return r;
          });
          isSharpes.add(_annualizedSharpe(trainPortRets, annualRf));

          for (int i = 0; i < k; i++) {
            stepTurnover += (nextW[i] - curW[i]).abs();
          }
          stepTurnover *= 0.5;
          totalTurnover += stepTurnover;
          curW = List<double>.from(nextW);
        }

        oosWeights.add({
          for (int i = 0; i < k; i++) tickers[i]: curW[i],
        });

        double rGross = 0.0;
        for (int i = 0; i < k; i++) {
          rGross += curW[i] * series[i][t];
        }
        final costDrag = stepTurnover * (oneWayBps / 10000.0);
        final rNet = rGross - costDrag;

        grossRets.add(rGross);
        netRets.add(rNet);
        gGross *= (1.0 + rGross);
        gNet *= (1.0 + rNet);
        grossGrowth.add(gGross);
        netGrowth.add(gNet);

        // Drift weights forward after month t's returns for realistic next-rebalance turnover.
        final denom = 1.0 + rGross;
        if (denom > 1e-6) {
          for (int i = 0; i < k; i++) {
            curW[i] = (curW[i] * (1.0 + series[i][t])) / denom;
          }
        }
      }

      final nOos = grossRets.length;
      final grossStats = _seriesStats(grossRets, annualRf);
      final netStats = _seriesStats(netRets, annualRf);
      final meanIsSharpe = isSharpes.isEmpty
          ? 0.0
          : isSharpes.reduce((a, b) => a + b) / isSharpes.length;
      final annTurnPct = (totalTurnover / nOos) * 12.0 * 100.0;
      final costDragBpsPerYear = (grossStats.cagr - netStats.cagr) * 10000.0;

      rows.add(
        WalkForwardCandidateRow(
          id: '${goal.name}_${est.name}',
          label: _shortGoalLabel(goal),
          estimatorLabel: est == CovarianceEstimator.ledoitWolf
              ? 'Ledoit-Wolf'
              : 'Sample',
          inSampleSharpe: meanIsSharpe,
          oosSharpe: grossStats.sharpe,
          sharpeDegradation: grossStats.sharpe - meanIsSharpe,
          oosCagr: grossStats.cagr,
          oosVol: grossStats.vol,
          oosMaxDd: grossStats.maxDd,
          annualTurnoverPct: annTurnPct,
          netOosCagr: netStats.cagr,
          netOosSharpe: netStats.sharpe,
          netOosMaxDd: netStats.maxDd,
          costDragBpsPerYear: costDragBpsPerYear,
          rebalanceCount: rebalances,
          oosGrowth: grossGrowth,
          netOosGrowth: netGrowth,
          grossMonthlyReturns: grossRets,
          netMonthlyReturns: netRets,
          oosWeights: oosWeights,
        ),
      );
    }
  }

  rows.sort((a, b) => b.netOosSharpe.compareTo(a.netOosSharpe));

  return WalkForwardValidationResult(
    kind: WalkForwardKind.optimizer,
    windowMode: windowMode,
    trainMonths: effTrain,
    testMonths: effTest,
    asOfDate: cutoffYm,
    liquidityTier: liquidityTier,
    oneWayCostBps: oneWayBps,
    startDate: oosDates.first,
    endDate: oosDates.last,
    dates: oosDates,
    benchmarkGrowth: benchGrowth,
    rows: rows,
  );
}

/// Runs a strict zero-look-ahead rolling or expanding walk-forward validation
/// across [models] (defaults to all 6 [TacticalModel] rules) (#301).
///
/// Signals applied to month `t` are computed strictly at month `t - 1` (1-bar
/// execution lag) using sliced series ending at `t - 1` so neither SMA/EMA nor
/// momentum/volatility signals can observe month `t` or later returns.
WalkForwardValidationResult runTacticalWalkForwardValidation({
  required List<FactorFund> riskFunds,
  FactorFund? safeHavenFund,
  FactorFund? benchmark,
  List<TacticalModel> models = TacticalModel.values,
  TacticalMaType maType = TacticalMaType.sma,
  int lookbackMonths = 12,
  int topN = 2,
  double targetVolPct = 10.0,
  WalkForwardWindowMode windowMode = WalkForwardWindowMode.rolling,
  int trainMonths = 36,
  int testMonths = 3,
  double annualRf = 0.03,
  LiquidityTier liquidityTier = LiquidityTier.largeEtfOrStock,
  double? oneWayCostBpsOverride,
  String? asOfDate,
}) {
  if (riskFunds.isEmpty) {
    throw StateError(
      'Walk-forward tactical validation requires at least 1 risk asset.',
    );
  }
  final effLookback = math.max(2, lookbackMonths);
  final effTrain = math.max(effLookback + 6, trainMonths);
  final effTest = math.max(1, testMonths);
  final cutoffYm = _normalizeCutoffYm(asOfDate);
  final oneWayBps = oneWayCostBpsOverride ?? liquidityTier.defaultOneWayBps;

  final maps = [
    for (final f in riskFunds)
      {
        for (final r in f.returns)
          if (cutoffYm == null || r.date.compareTo(cutoffYm) <= 0)
            r.date: r.ret,
      },
  ];
  final dates = maps.first.keys
      .where((d) => maps.every((m) => m.containsKey(d)))
      .toList()
    ..sort();
  if (dates.length < effTrain + 6) {
    throw StateError(
      'Need at least ${effTrain + 6} overlapping months through '
      '${cutoffYm ?? 'latest'} (found ${dates.length}).',
    );
  }

  final tickers = [for (final f in riskFunds) f.ticker];
  final retsMap = <String, List<double>>{
    for (int i = 0; i < riskFunds.length; i++)
      tickers[i]: [for (final d in dates) maps[i][d]!],
  };
  final pricesMap = <String, List<double>>{
    for (final tk in tickers) tk: _buildPrices(retsMap[tk]!),
  };

  final safeKey = safeHavenFund?.ticker ?? 'CASH';
  final safeMap = safeHavenFund != null
      ? {
          for (final r in safeHavenFund.returns)
            if (cutoffYm == null || r.date.compareTo(cutoffYm) <= 0)
              r.date: r.ret,
        }
      : <String, double>{};
  final mRf = math.pow(1.0 + annualRf, 1.0 / 12.0).toDouble() - 1.0;
  final safeRets = [for (final d in dates) safeMap[d] ?? mRf];

  final benchMap = benchmark != null
      ? {
          for (final r in benchmark.returns)
            if (cutoffYm == null || r.date.compareTo(cutoffYm) <= 0)
              r.date: r.ret,
        }
      : <String, double>{};
  final benchRets = List<double>.generate(dates.length, (m) {
    final hit = benchMap[dates[m]];
    if (hit != null) return hit;
    return tickers.fold<double>(0.0, (s, tk) => s + retsMap[tk]![m]) /
        tickers.length;
  });

  final oosDates = dates.sublist(effTrain);
  final benchGrowth = _compoundFromReturns(benchRets.sublist(effTrain));
  final rows = <WalkForwardCandidateRow>[];

  for (final model in models) {
    // Precompute strictly lagged (signal at m-1 -> return at m) series once.
    final laggedRets = <double>[];
    final laggedWeights = <Map<String, double>>[];
    final laggedTurnovers = <double>[];
    Map<String, double> prevW = {
      for (final tk in tickers) tk: 1.0 / tickers.length,
      safeKey: 0.0,
    };

    for (int m = 0; m < dates.length; m++) {
      final Map<String, double> targetW;
      if (m == 0) {
        targetW = Map<String, double>.from(prevW);
      } else {
        targetW = evaluateTacticalSignalAt(
          model: model,
          signalMonthIdx: m - 1,
          riskTickers: tickers,
          retsMap: retsMap,
          pricesMap: pricesMap,
          safeRets: safeRets,
          safeKey: safeKey,
          annualRf: annualRf,
          lookbackMonths: effLookback,
          topN: topN,
          maType: maType,
          targetVol: targetVolPct / 100.0,
        ).weights;
      }

      double turn = 0.0;
      for (final key in {...prevW.keys, ...targetW.keys}) {
        turn += ((targetW[key] ?? 0.0) - (prevW[key] ?? 0.0)).abs();
      }
      turn *= 0.5;
      laggedTurnovers.add(turn);
      laggedWeights.add(Map<String, double>.from(targetW));

      double rMonth = (targetW[safeKey] ?? 0.0) * safeRets[m];
      for (final tk in tickers) {
        rMonth += (targetW[tk] ?? 0.0) * retsMap[tk]![m];
      }
      laggedRets.add(rMonth);

      // Drift held weights forward by realized month m return.
      final nextPrev = <String, double>{};
      final denom = 1.0 + rMonth;
      if (denom > 1e-6) {
        for (final tk in tickers) {
          nextPrev[tk] = ((targetW[tk] ?? 0.0) * (1.0 + retsMap[tk]![m])) / denom;
        }
        nextPrev[safeKey] =
            ((targetW[safeKey] ?? 0.0) * (1.0 + safeRets[m])) / denom;
      } else {
        nextPrev.addAll(targetW);
      }
      prevW = nextPrev;
    }

    // Track fold-level trailing train Sharpe (IS proxy) vs strictly forward OOS.
    final isSharpes = <double>[];
    final grossRets = <double>[];
    final netRets = <double>[];
    final grossGrowth = <double>[];
    final netGrowth = <double>[];
    final oosWeights = <Map<String, double>>[];
    double gGross = 10000.0;
    double gNet = 10000.0;
    double totalTurn = 0.0;
    int rebalances = 0;

    for (int t = effTrain; t < dates.length; t++) {
      if ((t - effTrain) % effTest == 0) {
        rebalances++;
        final winStart =
            windowMode == WalkForwardWindowMode.rolling ? t - effTrain : 0;
        isSharpes.add(
          _annualizedSharpe(laggedRets.sublist(winStart, t), annualRf),
        );
      }
      final rGross = laggedRets[t];
      final turn = laggedTurnovers[t];
      final rNet = rGross - turn * (oneWayBps / 10000.0);
      totalTurn += turn;
      grossRets.add(rGross);
      netRets.add(rNet);
      gGross *= (1.0 + rGross);
      gNet *= (1.0 + rNet);
      grossGrowth.add(gGross);
      netGrowth.add(gNet);
      oosWeights.add(laggedWeights[t]);
    }

    final nOos = grossRets.length;
    final grossStats = _seriesStats(grossRets, annualRf);
    final netStats = _seriesStats(netRets, annualRf);
    final meanIsSharpe = isSharpes.isEmpty
        ? 0.0
        : isSharpes.reduce((a, b) => a + b) / isSharpes.length;
    final annTurnPct = (totalTurn / nOos) * 12.0 * 100.0;
    final costDragBpsPerYear = (grossStats.cagr - netStats.cagr) * 10000.0;

    rows.add(
      WalkForwardCandidateRow(
        id: model.name,
        label: model.label,
        estimatorLabel: 'Lagged t-1',
        inSampleSharpe: meanIsSharpe,
        oosSharpe: grossStats.sharpe,
        sharpeDegradation: grossStats.sharpe - meanIsSharpe,
        oosCagr: grossStats.cagr,
        oosVol: grossStats.vol,
        oosMaxDd: grossStats.maxDd,
        annualTurnoverPct: annTurnPct,
        netOosCagr: netStats.cagr,
        netOosSharpe: netStats.sharpe,
        netOosMaxDd: netStats.maxDd,
        costDragBpsPerYear: costDragBpsPerYear,
        rebalanceCount: rebalances,
        oosGrowth: grossGrowth,
        netOosGrowth: netGrowth,
        grossMonthlyReturns: grossRets,
        netMonthlyReturns: netRets,
        oosWeights: oosWeights,
      ),
    );
  }

  rows.sort((a, b) => b.netOosSharpe.compareTo(a.netOosSharpe));

  return WalkForwardValidationResult(
    kind: WalkForwardKind.tactical,
    windowMode: windowMode,
    trainMonths: effTrain,
    testMonths: effTest,
    asOfDate: cutoffYm,
    liquidityTier: liquidityTier,
    oneWayCostBps: oneWayBps,
    startDate: oosDates.first,
    endDate: oosDates.last,
    dates: oosDates,
    benchmarkGrowth: benchGrowth,
    rows: rows,
  );
}

String? _normalizeCutoffYm(String? raw) {
  if (raw == null) return null;
  final t = raw.trim();
  if (t.isEmpty) return null;
  if (t.length >= 7) return t.substring(0, 7);
  return t;
}

String _shortGoalLabel(OptimizationGoal goal) => switch (goal) {
      OptimizationGoal.maxSharpe => 'Max Sharpe',
      OptimizationGoal.riskParity => 'Risk Parity',
      OptimizationGoal.hrp => 'HRP',
      OptimizationGoal.minCvar => 'Min CVaR',
      OptimizationGoal.minVol => 'Min Variance',
      _ => goal.label,
    };

List<double> _buildPrices(List<double> rets) {
  final out = <double>[];
  double px = 100.0;
  for (final r in rets) {
    px *= (1.0 + r);
    out.add(px);
  }
  return out;
}

({List<double> mu, List<List<double>> cov, List<double> vols}) _windowStats(
  List<List<double>> subSeries,
  int mLen,
) {
  final k = subSeries.length;
  final means = List<double>.filled(k, 0.0);
  for (int i = 0; i < k; i++) {
    double s = 0.0;
    for (int m = 0; m < mLen; m++) {
      s += subSeries[i][m];
    }
    means[i] = s / mLen;
  }
  final mu = [
    for (final mn in means) math.pow(math.max(1e-6, 1.0 + mn), 12).toDouble() - 1.0,
  ];
  final cov = List.generate(k, (_) => List<double>.filled(k, 0.0));
  final vols = List<double>.filled(k, 0.0);
  final denom = math.max(1, mLen - 1);
  for (int i = 0; i < k; i++) {
    for (int j = i; j < k; j++) {
      double s = 0.0;
      for (int m = 0; m < mLen; m++) {
        s += (subSeries[i][m] - means[i]) * (subSeries[j][m] - means[j]);
      }
      final ac = (s / denom) * 12.0;
      cov[i][j] = ac;
      cov[j][i] = ac;
    }
    vols[i] = math.sqrt(math.max(1e-9, cov[i][i]));
  }
  return (mu: mu, cov: cov, vols: vols);
}

List<List<double>> _covToCorr(List<List<double>> cov, List<double> vols) {
  final k = cov.length;
  return List.generate(k, (i) {
    return List<double>.generate(k, (j) {
      if (i == j) return 1.0;
      final d = vols[i] * vols[j];
      return d > 1e-12 ? (cov[i][j] / d).clamp(-1.0, 1.0) : 0.0;
    });
  });
}

List<double> _compoundFromReturns(List<double> rets) {
  final out = <double>[];
  double g = 10000.0;
  for (final r in rets) {
    g *= (1.0 + r);
    out.add(g);
  }
  return out;
}

double _annualizedSharpe(List<double> rets, double annualRf) {
  if (rets.length < 2) return 0.0;
  final stats = _seriesStats(rets, annualRf);
  return stats.sharpe;
}

({double cagr, double vol, double sharpe, double maxDd}) _seriesStats(
  List<double> rets,
  double annualRf,
) {
  final n = rets.length;
  if (n == 0) return (cagr: 0.0, vol: 0.0, sharpe: 0.0, maxDd: 0.0);
  double g = 10000.0;
  double peak = 10000.0;
  double maxDd = 0.0;
  double sum = 0.0;
  for (final r in rets) {
    g *= (1.0 + r);
    if (g > peak) peak = g;
    final dd = (g - peak) / peak;
    if (dd < maxDd) maxDd = dd;
    sum += r;
  }
  final mean = sum / n;
  final varSum =
      rets.fold<double>(0.0, (s, r) => s + math.pow(r - mean, 2));
  final vol = math.sqrt(math.max(1e-12, varSum / math.max(1, n - 1))) *
      math.sqrt(12.0);
  final cagr = math.pow(math.max(1e-9, g / 10000.0), 12.0 / n).toDouble() - 1.0;
  final sharpe = vol > 1e-6 ? (cagr - annualRf) / vol : 0.0;
  return (cagr: cagr, vol: vol, sharpe: sharpe, maxDd: maxDd);
}
