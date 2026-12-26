import 'dart:math' as math;
import 'dart:typed_data';

import '../models/engine_execution_limits.dart';
import '../models/tool_validation.dart';
import 'tail_risk_engine.dart' show normalInverseCdf;

/// Discrete macroeconomic regimes for Markov regime-switching stress testing.
enum MacroRegime {
  disinflation(label: 'Disinflation'),
  zeroRateMeltUp(label: 'Zero-Rate Melt-Up'),
  stagflation(label: 'Stagflation'),
  liquidityCrunch(label: 'Liquidity Crunch');

  final String label;

  const MacroRegime({required this.label});
}

/// Annualized asset-sleeve return/volatility assumptions for a single regime.
class RegimeParameters {
  final MacroRegime regime;
  final double equityMeanAnnual;
  final double bondMeanAnnual;
  final double cashMeanAnnual;
  final double equityVolAnnual;
  final double bondVolAnnual;

  /// Correlation between equity and bond returns inside this regime.
  final double equityBondCorr;

  /// Degrees of freedom for Student-t shocks (> 2.0 for finite variance).
  /// Smaller values produce fatter tails.
  final double fatTailDf;

  const RegimeParameters({
    required this.regime,
    required this.equityMeanAnnual,
    required this.bondMeanAnnual,
    required this.cashMeanAnnual,
    required this.equityVolAnnual,
    required this.bondVolAnnual,
    required this.equityBondCorr,
    this.fatTailDf = 5.0,
  });
}

/// Exact closed-form portfolio return/risk moments inside one [MacroRegime].
class RegimePortfolioMoments {
  final MacroRegime regime;
  final double meanAnnual;
  final double volAnnual;
  final double sharpe;

  const RegimePortfolioMoments({
    required this.regime,
    required this.meanAnnual,
    required this.volAnnual,
    required this.sharpe,
  });
}

/// Per-regime occupancy and realized contribution summary from simulation.
class RegimeRealizedStats {
  final MacroRegime regime;
  final double stationaryShare;
  final double simulatedShare;
  final double expectedDurationMonths;
  final double analyticMeanAnnual;
  final double analyticVolAnnual;

  const RegimeRealizedStats({
    required this.regime,
    required this.stationaryShare,
    required this.simulatedShare,
    required this.expectedDurationMonths,
    required this.analyticMeanAnnual,
    required this.analyticVolAnnual,
  });
}

/// Closed-form single-Gaussian (lognormal) baseline using stationary-weighted
/// moments so regime-switching fat tails & correlation breaks can be compared
/// without running a second Monte Carlo loop.
class GaussianBaselineComparison {
  final double meanAnnual;
  final double volAnnual;
  final double terminalP5;
  final double terminalP50;
  final double terminalP95;
  final double var95TerminalReturn;
  final double probLoss;

  const GaussianBaselineComparison({
    required this.meanAnnual,
    required this.volAnnual,
    required this.terminalP5,
    required this.terminalP50,
    required this.terminalP95,
    required this.var95TerminalReturn,
    required this.probLoss,
  });
}

/// Stage-1 cached, unit-balance, weight-independent shock plan.
///
/// Keyed only by `(horizonMonths, simulations, initialRegime, useFatTails, seed,
/// regimes, transitionMatrix)`. Changing portfolio weights skips the Markov
/// chain, RNG, and Student-t Gamma draws completely; changing `initialBalance`
/// alone uses `O(1)` [scaleRegimeStressResult].
class RegimeShockPlan {
  final int simulations;
  final int horizonMonths;
  final MacroRegime initialRegime;
  final bool useFatTails;
  final int seed;
  final List<RegimeParameters> regimes;
  final List<List<double>> transitionMatrix;
  final List<double> stationaryShares;
  final List<double> expectedDurationsMonths;
  final List<double> simulatedShares;

  /// Flattened `[sim * horizonMonths + t]` monthly asset returns.
  final Float64List equityReturns;
  final Float64List bondReturns;
  final Float64List cashReturns;

  const RegimeShockPlan({
    required this.simulations,
    required this.horizonMonths,
    required this.initialRegime,
    required this.useFatTails,
    required this.seed,
    required this.regimes,
    required this.transitionMatrix,
    required this.stationaryShares,
    required this.expectedDurationsMonths,
    required this.simulatedShares,
    required this.equityReturns,
    required this.bondReturns,
    required this.cashReturns,
  });
}

/// Full output of a Markov regime-switching stress test.
class RegimeStressResult {
  final double initialBalance;
  final double equityWeight;
  final double bondWeight;
  final double cashWeight;
  final int horizonMonths;
  final int simulations;
  final MacroRegime initialRegime;
  final bool useFatTails;
  final double p5;
  final double p10;
  final double p25;
  final double p50;
  final double p75;
  final double p90;
  final double p95;
  final double var95TerminalReturn;
  final double cvar95TerminalReturn;
  final double probLoss;
  final double maxDrawdownP50;
  final double maxDrawdownP95;
  final List<RegimeRealizedStats> regimeStats;
  final GaussianBaselineComparison gaussianBaseline;

  const RegimeStressResult({
    required this.initialBalance,
    required this.equityWeight,
    required this.bondWeight,
    required this.cashWeight,
    required this.horizonMonths,
    required this.simulations,
    required this.initialRegime,
    required this.useFatTails,
    required this.p5,
    required this.p10,
    required this.p25,
    required this.p50,
    required this.p75,
    required this.p90,
    required this.p95,
    required this.var95TerminalReturn,
    required this.cvar95TerminalReturn,
    required this.probLoss,
    required this.maxDrawdownP50,
    required this.maxDrawdownP95,
    required this.regimeStats,
    required this.gaussianBaseline,
  });

  /// Positive when regime-switching produces deeper tail loss than the
  /// stationary-weighted single-Gaussian baseline.
  double get regimeTailPenalty =>
      gaussianBaseline.var95TerminalReturn - var95TerminalReturn;
}

/// Deterministic scripted stress-path output (e.g., 12m crunch -> 24m stagflation).
class ScriptedPhase {
  final MacroRegime regime;
  final int months;
  final double equityShockZ;
  final double bondShockZ;

  const ScriptedPhase({
    required this.regime,
    required this.months,
    this.equityShockZ = 0.0,
    this.bondShockZ = 0.0,
  });
}

class DeterministicStressResult {
  final double initialBalance;
  final double finalBalance;
  final double totalReturn;
  final double maxDrawdown;
  final List<double> monthlyBalances;

  const DeterministicStressResult({
    required this.initialBalance,
    required this.finalBalance,
    required this.totalReturn,
    required this.maxDrawdown,
    required this.monthlyBalances,
  });
}

// ---------------------------------------------------------------------------
// Defaults & validation
// ---------------------------------------------------------------------------

List<RegimeParameters> defaultMacroRegimes() => const [
      RegimeParameters(
        regime: MacroRegime.disinflation,
        equityMeanAnnual: 0.11,
        bondMeanAnnual: 0.055,
        cashMeanAnnual: 0.03,
        equityVolAnnual: 0.13,
        bondVolAnnual: 0.055,
        equityBondCorr: -0.25,
        fatTailDf: 7.0,
      ),
      RegimeParameters(
        regime: MacroRegime.zeroRateMeltUp,
        equityMeanAnnual: 0.16,
        bondMeanAnnual: 0.025,
        cashMeanAnnual: 0.005,
        equityVolAnnual: 0.11,
        bondVolAnnual: 0.045,
        equityBondCorr: -0.10,
        fatTailDf: 8.0,
      ),
      RegimeParameters(
        regime: MacroRegime.stagflation,
        equityMeanAnnual: -0.02,
        bondMeanAnnual: -0.03,
        cashMeanAnnual: 0.055,
        equityVolAnnual: 0.21,
        bondVolAnnual: 0.11,
        equityBondCorr: 0.45,
        fatTailDf: 5.0,
      ),
      RegimeParameters(
        regime: MacroRegime.liquidityCrunch,
        equityMeanAnnual: -0.28,
        bondMeanAnnual: 0.04,
        cashMeanAnnual: 0.035,
        equityVolAnnual: 0.34,
        bondVolAnnual: 0.12,
        equityBondCorr: 0.20,
        fatTailDf: 4.0,
      ),
    ];

/// Default 4×4 monthly row-stochastic Markov transition matrix ordered by
/// [MacroRegime.values]: disinflation, zeroRateMeltUp, stagflation, crunch.
List<List<double>> defaultTransitionMatrix() => const [
      [0.94, 0.03, 0.02, 0.01], // disinflation
      [0.04, 0.93, 0.02, 0.01], // zeroRateMeltUp
      [0.08, 0.02, 0.85, 0.05], // stagflation
      [0.12, 0.03, 0.10, 0.75], // liquidityCrunch
    ];

void _validateTransitionMatrix(List<List<double>> matrix, int expectedSize) {
  if (matrix.length != expectedSize) {
    throw ToolValidationException(
      code: ToolErrorCodes.invalidBounds,
      field: 'transitionMatrix',
      message:
          'Transition matrix must have $expectedSize rows, got ${matrix.length}.',
    );
  }
  for (int i = 0; i < expectedSize; i++) {
    final row = matrix[i];
    if (row.length != expectedSize) {
      throw ToolValidationException(
        code: ToolErrorCodes.invalidBounds,
        field: 'transitionMatrix[$i]',
        message: 'Row $i must have $expectedSize columns, got ${row.length}.',
      );
    }
    double sum = 0.0;
    for (int j = 0; j < expectedSize; j++) {
      final p = row[j];
      if (!p.isFinite || p < 0.0 || p > 1.0) {
        throw ToolValidationException(
          code: ToolErrorCodes.invalidBounds,
          field: 'transitionMatrix[$i][$j]',
          message: 'Transition probability must be in [0, 1], got $p.',
        );
      }
      sum += p;
    }
    if ((sum - 1.0).abs() > 1e-4) {
      throw ToolValidationException(
        code: ToolErrorCodes.invalidBounds,
        field: 'transitionMatrix[$i]',
        message: 'Row $i probabilities must sum to 1.0 (got $sum).',
      );
    }
  }
}

void _validateWeights(double equity, double bond, double cash) {
  ToolValidation.requireNonNegative(
    equity,
    field: 'equityWeight',
    code: ToolErrorCodes.invalidBounds,
  );
  ToolValidation.requireNonNegative(
    bond,
    field: 'bondWeight',
    code: ToolErrorCodes.invalidBounds,
  );
  ToolValidation.requireNonNegative(
    cash,
    field: 'cashWeight',
    code: ToolErrorCodes.invalidBounds,
  );
  final sum = equity + bond + cash;
  if ((sum - 1.0).abs() > 1e-4) {
    throw ToolValidationException(
      code: ToolErrorCodes.weightsSumInvalid,
      field: 'weights',
      message: 'Sleeve weights must sum to 1.0 (got $sum).',
    );
  }
}

// ---------------------------------------------------------------------------
// Analytical Markov & Closed-Form Regime Helpers (O(1) / O(R^2))
// ---------------------------------------------------------------------------

/// Computes the long-run stationary distribution of a row-stochastic Markov
/// matrix using power iteration.
List<double> computeStationaryDistribution(
  List<List<double>> transitionMatrix, {
  int maxIterations = 500,
  double tolerance = 1e-10,
}) {
  final r = transitionMatrix.length;
  _validateTransitionMatrix(transitionMatrix, r);
  var dist = List<double>.filled(r, 1.0 / r);
  var next = List<double>.filled(r, 0.0);

  for (int iter = 0; iter < maxIterations; iter++) {
    for (int j = 0; j < r; j++) {
      next[j] = 0.0;
    }
    for (int i = 0; i < r; i++) {
      final pi = dist[i];
      final row = transitionMatrix[i];
      for (int j = 0; j < r; j++) {
        next[j] += pi * row[j];
      }
    }
    double maxDiff = 0.0;
    double sum = 0.0;
    for (int j = 0; j < r; j++) {
      maxDiff = math.max(maxDiff, (next[j] - dist[j]).abs());
      sum += next[j];
    }
    if (sum > 0) {
      for (int j = 0; j < r; j++) {
        next[j] /= sum;
      }
    }
    final tmp = dist;
    dist = next;
    next = tmp;
    if (maxDiff < tolerance) break;
  }
  return dist;
}

/// Closed-form expected sojourn time `E[D_i] = 1 / (1 - P_ii)` in months.
List<double> expectedRegimeDurationMonths(List<List<double>> transitionMatrix) {
  final r = transitionMatrix.length;
  _validateTransitionMatrix(transitionMatrix, r);
  return [
    for (int i = 0; i < r; i++)
      transitionMatrix[i][i] >= 1.0 - 1e-9
          ? double.infinity
          : 1.0 / (1.0 - transitionMatrix[i][i]),
  ];
}

/// Exact analytical annualized mean, volatility, and Sharpe for a 3-sleeve
/// portfolio inside one [RegimeParameters] state.
RegimePortfolioMoments analyticPortfolioRegimeMoments({
  required double equityWeight,
  required double bondWeight,
  required double cashWeight,
  required RegimeParameters regime,
}) {
  _validateWeights(equityWeight, bondWeight, cashWeight);
  final mean = equityWeight * regime.equityMeanAnnual +
      bondWeight * regime.bondMeanAnnual +
      cashWeight * regime.cashMeanAnnual;
  final varEq = math.pow(equityWeight * regime.equityVolAnnual, 2).toDouble();
  final varBd = math.pow(bondWeight * regime.bondVolAnnual, 2).toDouble();
  final covEqBd = 2.0 *
      equityWeight *
      bondWeight *
      regime.equityVolAnnual *
      regime.bondVolAnnual *
      regime.equityBondCorr;
  final vol = math.sqrt(math.max(0.0, varEq + varBd + covEqBd));
  final sharpe = vol > 1e-12 ? (mean - regime.cashMeanAnnual) / vol : 0.0;
  return RegimePortfolioMoments(
    regime: regime.regime,
    meanAnnual: mean,
    volAnnual: vol,
    sharpe: sharpe,
  );
}

// ---------------------------------------------------------------------------
// Internal RNG helpers
// ---------------------------------------------------------------------------

class _ShockRng {
  final math.Random _rng;
  double? _spare;

  _ShockRng(this._rng);

  double nextNormal() {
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
    final th = 2.0 * math.pi * u2;
    _spare = r * math.sin(th);
    return r * math.cos(th);
  }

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
      final x = nextNormal();
      var v = 1.0 + c * x;
      if (v <= 0.0) continue;
      v = v * v * v;
      final u = _rng.nextDouble();
      if (u < 1.0 - 0.0331 * x * x * x * x) return d * v;
      if (math.log(math.max(u, 1e-15)) <
          0.5 * x * x + d * (1.0 - v + math.log(v))) {
        return d * v;
      }
    }
  }

  /// Unit-variance Student-t multiplier `sqrt((df - 2) / chi2(df))`.
  double nextUnitVarTScale(double df) {
    final chi2 = 2.0 * nextGamma(0.5 * df);
    return math.sqrt((df - 2.0) / math.max(chi2, 1e-12));
  }
}

// ---------------------------------------------------------------------------
// Stage 1: Generate reusable weight-independent Markov shock plan
// ---------------------------------------------------------------------------

/// Generates a reusable, unit-balance Markov [RegimeShockPlan].
///
/// Cache this by `(horizonMonths, simulations, initialRegime, useFatTails, seed,
/// regimes, transitionMatrix)` so tweaking portfolio weights only re-runs Stage 2
/// ([evaluateWeightsOnPlan]) and tweaking `initialBalance` uses `O(1)`
/// [scaleRegimeStressResult].
RegimeShockPlan generateRegimeShockPlan({
  int horizonMonths = 120,
  int simulations = 2500,
  MacroRegime initialRegime = MacroRegime.disinflation,
  bool useFatTails = true,
  int seed = 42,
  List<RegimeParameters>? regimes,
  List<List<double>>? transitionMatrix,
}) {
  if (horizonMonths < 1) {
    throw ToolValidationException(
      code: ToolErrorCodes.invalidHorizon,
      field: 'horizonMonths',
      message: 'horizonMonths must be >= 1, got $horizonMonths.',
    );
  }
  final safeSims = EngineExecutionLimits.defaults.enforceSimulations(
    simulations,
    field: 'simulations',
  );
  final regs = regimes ?? defaultMacroRegimes();
  final rCount = regs.length;
  final trans = transitionMatrix ?? defaultTransitionMatrix();
  _validateTransitionMatrix(trans, rCount);

  for (int i = 0; i < rCount; i++) {
    if (useFatTails && regs[i].fatTailDf <= 2.0) {
      throw ToolValidationException(
        code: ToolErrorCodes.invalidBounds,
        field: 'regimes[$i].fatTailDf',
        message: 'fatTailDf must be > 2.0 for finite variance.',
      );
    }
  }

  final stationary = computeStationaryDistribution(trans);
  final durations = expectedRegimeDurationMonths(trans);

  // Precompute cumulative transition rows and monthly parameters.
  final cdfRows = [
    for (int i = 0; i < rCount; i++)
      () {
        final row = Float64List(rCount);
        double acc = 0.0;
        for (int j = 0; j < rCount; j++) {
          acc += trans[i][j];
          row[j] = acc;
        }
        row[rCount - 1] = 1.0;
        return row;
      }(),
  ];

  final invSqrt12 = 1.0 / math.sqrt(12.0);
  final eqMeanM = Float64List(rCount);
  final bdMeanM = Float64List(rCount);
  final csMeanM = Float64List(rCount);
  final eqVolM = Float64List(rCount);
  final bdVolM = Float64List(rCount);
  final corr = Float64List(rCount);
  final orth = Float64List(rCount);
  final dfs = Float64List(rCount);

  for (int i = 0; i < rCount; i++) {
    final p = regs[i];
    eqMeanM[i] = p.equityMeanAnnual / 12.0;
    bdMeanM[i] = p.bondMeanAnnual / 12.0;
    csMeanM[i] = p.cashMeanAnnual / 12.0;
    eqVolM[i] = p.equityVolAnnual * invSqrt12;
    bdVolM[i] = p.bondVolAnnual * invSqrt12;
    final c = p.equityBondCorr.clamp(-0.9999, 0.9999).toDouble();
    corr[i] = c;
    orth[i] = math.sqrt(math.max(0.0, 1.0 - c * c));
    dfs[i] = p.fatTailDf;
  }

  final totalSteps = safeSims * horizonMonths;
  final eqRets = Float64List(totalSteps);
  final bdRets = Float64List(totalSteps);
  final csRets = Float64List(totalSteps);
  final regimeCounts = Int64List(rCount);

  final startIdx = math.max(
    0,
    regs.indexWhere((r) => r.regime == initialRegime),
  );
  final rng = _ShockRng(math.Random(seed));

  for (int sim = 0; sim < safeSims; sim++) {
    int cur = startIdx;
    final base = sim * horizonMonths;
    for (int t = 0; t < horizonMonths; t++) {
      regimeCounts[cur]++;
      final z1 = rng.nextNormal();
      final z2 = rng.nextNormal();
      final scale = useFatTails ? rng.nextUnitVarTScale(dfs[cur]) : 1.0;

      final eqShock = z1 * scale;
      final bdShock = (corr[cur] * z1 + orth[cur] * z2) * scale;

      final idx = base + t;
      eqRets[idx] = (eqMeanM[cur] + eqVolM[cur] * eqShock).clamp(-0.95, 2.0);
      bdRets[idx] = (bdMeanM[cur] + bdVolM[cur] * bdShock).clamp(-0.95, 2.0);
      csRets[idx] = csMeanM[cur];

      // Step Markov chain for next month.
      final u = rng._rng.nextDouble();
      final rowCdf = cdfRows[cur];
      int next = rCount - 1;
      for (int j = 0; j < rCount; j++) {
        if (u <= rowCdf[j]) {
          next = j;
          break;
        }
      }
      cur = next;
    }
  }

  final simShares = [
    for (int i = 0; i < rCount; i++) regimeCounts[i] / totalSteps,
  ];

  return RegimeShockPlan(
    simulations: safeSims,
    horizonMonths: horizonMonths,
    initialRegime: initialRegime,
    useFatTails: useFatTails,
    seed: seed,
    regimes: regs,
    transitionMatrix: trans,
    stationaryShares: stationary,
    expectedDurationsMonths: durations,
    simulatedShares: simShares,
    equityReturns: eqRets,
    bondReturns: bdRets,
    cashReturns: csRets,
  );
}

// ---------------------------------------------------------------------------
// Stage 2: Fast linear weight evaluation + O(1) balance scaling
// ---------------------------------------------------------------------------

double _percentileSorted(Float64List sorted, double p) {
  final n = sorted.length;
  final pos = p.clamp(0.0, 1.0) * (n - 1);
  final lo = pos.floor();
  final hi = math.min(n - 1, lo + 1);
  final frac = pos - lo;
  return sorted[lo] * (1.0 - frac) + sorted[hi] * frac;
}

/// Evaluates portfolio weights on a precomputed [RegimeShockPlan] without
/// re-running the Markov chain or random number generator.
RegimeStressResult evaluateWeightsOnPlan(
  RegimeShockPlan plan, {
  required double equityWeight,
  required double bondWeight,
  required double cashWeight,
  double initialBalance = 100000.0,
}) {
  final bal = ToolValidation.requirePositive(
    initialBalance,
    field: 'initialBalance',
    code: ToolErrorCodes.nonPositiveCapital,
  );
  _validateWeights(equityWeight, bondWeight, cashWeight);

  final sims = plan.simulations;
  final h = plan.horizonMonths;
  final termRatios = Float64List(sims);
  final maxDds = Float64List(sims);
  int losses = 0;

  for (int sim = 0; sim < sims; sim++) {
    final base = sim * h;
    double wealth = 1.0;
    double peak = 1.0;
    double maxDd = 0.0;
    for (int t = 0; t < h; t++) {
      final idx = base + t;
      final r = equityWeight * plan.equityReturns[idx] +
          bondWeight * plan.bondReturns[idx] +
          cashWeight * plan.cashReturns[idx];
      wealth *= math.max(0.0, 1.0 + r);
      if (wealth > peak) peak = wealth;
      if (peak > 0.0) {
        final dd = (wealth - peak) / peak;
        if (dd < maxDd) maxDd = dd;
      }
    }
    termRatios[sim] = wealth;
    maxDds[sim] = maxDd;
    if (wealth < 1.0) losses++;
  }

  termRatios.sort();
  maxDds.sort();

  final tailCount = math.max(1, (sims * 0.05).floor());
  double tailSum = 0.0;
  for (int i = 0; i < tailCount; i++) {
    tailSum += termRatios[i] - 1.0;
  }
  final cvar95Ret = tailSum / tailCount;
  final var95Ret = termRatios[tailCount - 1] - 1.0;

  // Closed-form stationary-weighted single-Gaussian (lognormal) baseline.
  final regimeStats = <RegimeRealizedStats>[];
  double statMeanAnnual = 0.0;
  double statVarAnnual = 0.0;
  for (int i = 0; i < plan.regimes.length; i++) {
    final reg = plan.regimes[i];
    final moments = analyticPortfolioRegimeMoments(
      equityWeight: equityWeight,
      bondWeight: bondWeight,
      cashWeight: cashWeight,
      regime: reg,
    );
    final w = plan.stationaryShares[i];
    statMeanAnnual += w * moments.meanAnnual;
    statVarAnnual += w * (moments.volAnnual * moments.volAnnual);
    regimeStats.add(
      RegimeRealizedStats(
        regime: reg.regime,
        stationaryShare: w,
        simulatedShare: plan.simulatedShares[i],
        expectedDurationMonths: plan.expectedDurationsMonths[i],
        analyticMeanAnnual: moments.meanAnnual,
        analyticVolAnnual: moments.volAnnual,
      ),
    );
  }
  final statVolAnnual = math.sqrt(math.max(0.0, statVarAnnual));
  final years = h / 12.0;
  final drift = (statMeanAnnual - 0.5 * statVolAnnual * statVolAnnual) * years;
  final disp = statVolAnnual * math.sqrt(years);
  final z5 = normalInverseCdf(0.05);
  final z95 = -z5;
  final baseP5 = bal * math.exp(drift + z5 * disp);
  final baseP50 = bal * math.exp(drift);
  final baseP95 = bal * math.exp(drift + z95 * disp);
  final baseProbLoss = disp > 1e-12
      ? _standardNormalCdfApprox(-drift / disp)
      : (drift < 0 ? 1.0 : 0.0);

  return RegimeStressResult(
    initialBalance: bal,
    equityWeight: equityWeight,
    bondWeight: bondWeight,
    cashWeight: cashWeight,
    horizonMonths: h,
    simulations: sims,
    initialRegime: plan.initialRegime,
    useFatTails: plan.useFatTails,
    p5: bal * _percentileSorted(termRatios, 0.05),
    p10: bal * _percentileSorted(termRatios, 0.10),
    p25: bal * _percentileSorted(termRatios, 0.25),
    p50: bal * _percentileSorted(termRatios, 0.50),
    p75: bal * _percentileSorted(termRatios, 0.75),
    p90: bal * _percentileSorted(termRatios, 0.90),
    p95: bal * _percentileSorted(termRatios, 0.95),
    var95TerminalReturn: var95Ret,
    cvar95TerminalReturn: cvar95Ret,
    probLoss: losses / sims,
    maxDrawdownP50: _percentileSorted(maxDds, 0.50),
    maxDrawdownP95: _percentileSorted(maxDds, 0.05), // worst 5% DD
    regimeStats: regimeStats,
    gaussianBaseline: GaussianBaselineComparison(
      meanAnnual: statMeanAnnual,
      volAnnual: statVolAnnual,
      terminalP5: baseP5,
      terminalP50: baseP50,
      terminalP95: baseP95,
      var95TerminalReturn: math.exp(drift + z5 * disp) - 1.0,
      probLoss: baseProbLoss,
    ),
  );
}

double _standardNormalCdfApprox(double z) {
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

/// `O(1)` exact scalar rescaling when only `initialBalance` changes.
RegimeStressResult scaleRegimeStressResult(
  RegimeStressResult base,
  double newInitialBalance,
) {
  final bal = ToolValidation.requirePositive(
    newInitialBalance,
    field: 'initialBalance',
    code: ToolErrorCodes.nonPositiveCapital,
  );
  final k = bal / base.initialBalance;
  return RegimeStressResult(
    initialBalance: bal,
    equityWeight: base.equityWeight,
    bondWeight: base.bondWeight,
    cashWeight: base.cashWeight,
    horizonMonths: base.horizonMonths,
    simulations: base.simulations,
    initialRegime: base.initialRegime,
    useFatTails: base.useFatTails,
    p5: base.p5 * k,
    p10: base.p10 * k,
    p25: base.p25 * k,
    p50: base.p50 * k,
    p75: base.p75 * k,
    p90: base.p90 * k,
    p95: base.p95 * k,
    var95TerminalReturn: base.var95TerminalReturn,
    cvar95TerminalReturn: base.cvar95TerminalReturn,
    probLoss: base.probLoss,
    maxDrawdownP50: base.maxDrawdownP50,
    maxDrawdownP95: base.maxDrawdownP95,
    regimeStats: base.regimeStats,
    gaussianBaseline: GaussianBaselineComparison(
      meanAnnual: base.gaussianBaseline.meanAnnual,
      volAnnual: base.gaussianBaseline.volAnnual,
      terminalP5: base.gaussianBaseline.terminalP5 * k,
      terminalP50: base.gaussianBaseline.terminalP50 * k,
      terminalP95: base.gaussianBaseline.terminalP95 * k,
      var95TerminalReturn: base.gaussianBaseline.var95TerminalReturn,
      probLoss: base.gaussianBaseline.probLoss,
    ),
  );
}

/// Convenience one-shot wrapper executing Stage 1 + Stage 2 together.
RegimeStressResult runRegimeSwitchingStress({
  double initialBalance = 100000.0,
  required double equityWeight,
  required double bondWeight,
  required double cashWeight,
  int horizonMonths = 120,
  int simulations = 2500,
  MacroRegime initialRegime = MacroRegime.disinflation,
  bool useFatTails = true,
  int seed = 42,
  List<RegimeParameters>? regimes,
  List<List<double>>? transitionMatrix,
}) {
  final plan = generateRegimeShockPlan(
    horizonMonths: horizonMonths,
    simulations: simulations,
    initialRegime: initialRegime,
    useFatTails: useFatTails,
    seed: seed,
    regimes: regimes,
    transitionMatrix: transitionMatrix,
  );
  return evaluateWeightsOnPlan(
    plan,
    equityWeight: equityWeight,
    bondWeight: bondWeight,
    cashWeight: cashWeight,
    initialBalance: initialBalance,
  );
}

/// Runs a zero-randomness scripted sequence of regimes (e.g. for reproducible
/// Investment Committee stress tests).
DeterministicStressResult runDeterministicStressPath({
  required double initialBalance,
  required double equityWeight,
  required double bondWeight,
  required double cashWeight,
  required List<ScriptedPhase> phases,
  List<RegimeParameters>? regimes,
}) {
  final bal = ToolValidation.requirePositive(
    initialBalance,
    field: 'initialBalance',
    code: ToolErrorCodes.nonPositiveCapital,
  );
  _validateWeights(equityWeight, bondWeight, cashWeight);
  final regs = regimes ?? defaultMacroRegimes();
  final byRegime = {for (final r in regs) r.regime: r};
  final invSqrt12 = 1.0 / math.sqrt(12.0);

  double wealth = bal;
  double peak = bal;
  double maxDd = 0.0;
  final balances = <double>[bal];

  for (final phase in phases) {
    final p = byRegime[phase.regime];
    if (p == null) {
      throw ToolValidationException(
        code: ToolErrorCodes.invalidBounds,
        field: 'phases',
        message: 'Missing regime parameters for ${phase.regime.name}.',
      );
    }
    final rMonthly = equityWeight *
            (p.equityMeanAnnual / 12.0 +
                p.equityVolAnnual * invSqrt12 * phase.equityShockZ) +
        bondWeight *
            (p.bondMeanAnnual / 12.0 +
                p.bondVolAnnual * invSqrt12 * phase.bondShockZ) +
        cashWeight * (p.cashMeanAnnual / 12.0);

    for (int m = 0; m < phase.months; m++) {
      wealth *= math.max(0.0, 1.0 + rMonthly);
      balances.add(wealth);
      if (wealth > peak) peak = wealth;
      if (peak > 0.0) {
        final dd = (wealth - peak) / peak;
        if (dd < maxDd) maxDd = dd;
      }
    }
  }

  return DeterministicStressResult(
    initialBalance: bal,
    finalBalance: wealth,
    totalReturn: (wealth - bal) / bal,
    maxDrawdown: maxDd,
    monthlyBalances: balances,
  );
}
