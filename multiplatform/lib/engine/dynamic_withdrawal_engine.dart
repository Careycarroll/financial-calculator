import 'dart:math' as math;
import 'dart:typed_data';

import '../models/engine_execution_limits.dart';
import '../models/tool_validation.dart';

/// Actuarial mortality basis for longevity-weighted retirement survival metrics.
enum MortalityTable {
  male(label: 'Male (SSA-style)'),
  female(label: 'Female (SSA-style)'),
  unisex(label: 'Unisex (SSA-style)'),
  jointLastSurvivor(label: 'Joint Last-Survivor');

  final String label;

  const MortalityTable({required this.label});
}

/// Dynamic withdrawal rule evaluated across return paths.
enum DynamicWithdrawalStrategy {
  fixedReal(label: 'Fixed Real (Constant Spend)'),
  guytonKlinger(label: 'Guyton-Klinger Guardrails'),
  vpw(label: 'Variable Percentage Withdrawal (VPW)'),
  capeBased(label: 'CAPE-Based Dynamic');

  final String label;

  const DynamicWithdrawalStrategy({required this.label});
}

/// Configuration parameters for any [DynamicWithdrawalStrategy].
///
/// Rates and weights are expressed in **decimal** form (e.g., `0.04` = 4%).
class WithdrawalStrategyConfig {
  final DynamicWithdrawalStrategy strategy;

  /// Initial withdrawal rate for `fixedReal` and `guytonKlinger`.
  final double initialWithdrawalRate;

  /// Guyton-Klinger fractional band around `initialWithdrawalRate` (e.g., `0.20` = ±20%).
  final double guardrailBandFraction;

  /// Guyton-Klinger cut / raise magnitude when a guardrail triggers (e.g., `0.10` = 10%).
  final double guardrailAdjustmentFraction;

  /// Years before horizon end during which GK capital-preservation cuts stop.
  final int gkSunsetYears;

  /// Expected real discount rate used by VPW's PMT annuity formula.
  final double vpwExpectedRealReturn;

  /// Target residual portfolio fraction at horizon end for VPW (`0.0` = exhaust).
  final double vpwTargetResidualFraction;

  /// CAPE-based rule parameters: `rate = capeIntercept + capeSlope / cape`.
  final double capeIntercept;
  final double capeSlope;
  final double initialCape;
  final double longRunCape;
  final double capeMeanReversionSpeed;

  /// Optional spending floor/ceiling as fractions of initial year-1 spend.
  final double? minSpendFloorFraction;
  final double? maxSpendCeilingFraction;

  const WithdrawalStrategyConfig({
    this.strategy = DynamicWithdrawalStrategy.fixedReal,
    this.initialWithdrawalRate = 0.04,
    this.guardrailBandFraction = 0.20,
    this.guardrailAdjustmentFraction = 0.10,
    this.gkSunsetYears = 15,
    this.vpwExpectedRealReturn = 0.045,
    this.vpwTargetResidualFraction = 0.0,
    this.capeIntercept = 0.0175,
    this.capeSlope = 0.50,
    this.initialCape = 28.0,
    this.longRunCape = 20.0,
    this.capeMeanReversionSpeed = 0.12,
    this.minSpendFloorFraction,
    this.maxSpendCeilingFraction,
  });
}

/// Stage-1 cached, unit-balance, strategy-independent annual real return plan.
///
/// Keyed only by `(horizonYears, simulations, meanRealReturn, volAnnual,
/// useFatTails, fatTailDf, seed)`. Comparing all 4 withdrawal strategies reuses
/// this exact plan without re-running the RNG; changing `initialBalance` uses
/// `O(1)` [scaleWithdrawalResult].
class WithdrawalReturnPlan {
  final int horizonYears;
  final int simulations;
  final double meanRealReturn;
  final double volAnnual;
  final bool useFatTails;
  final double fatTailDf;
  final int seed;

  /// Flattened `[sim * horizonYears + year]` annual real returns.
  final Float64List annualRealReturns;

  const WithdrawalReturnPlan({
    required this.horizonYears,
    required this.simulations,
    required this.meanRealReturn,
    required this.volAnnual,
    required this.useFatTails,
    required this.fatTailDf,
    required this.seed,
    required this.annualRealReturns,
  });
}

/// Outcome metrics for a single withdrawal strategy on a [WithdrawalReturnPlan].
class WithdrawalStrategyResult {
  final DynamicWithdrawalStrategy strategy;
  final double initialBalance;
  final int horizonYears;
  final int simulations;
  final int startAge;
  final MortalityTable mortalityTable;

  /// % of paths with positive ending wealth at `horizonYears`.
  final double fixedHorizonSurvivalRate;

  /// Probability that the portfolio outlives the retiree(s), weighted by the
  /// mortality curve (`sum P(die in year t) * P(portfolio alive at t)`).
  final double mortalityWeightedSurvivalRate;
  final double meanAnnualSpend;
  final double p10AnnualSpend;
  final double p50AnnualSpend;
  final double p90AnnualSpend;
  final double worst5PctAnnualSpend;
  final double spendingVolatility;
  final double endingWealthP5;
  final double endingWealthP50;
  final double endingWealthP95;

  const WithdrawalStrategyResult({
    required this.strategy,
    required this.initialBalance,
    required this.horizonYears,
    required this.simulations,
    required this.startAge,
    required this.mortalityTable,
    required this.fixedHorizonSurvivalRate,
    required this.mortalityWeightedSurvivalRate,
    required this.meanAnnualSpend,
    required this.p10AnnualSpend,
    required this.p50AnnualSpend,
    required this.p90AnnualSpend,
    required this.worst5PctAnnualSpend,
    required this.spendingVolatility,
    required this.endingWealthP5,
    required this.endingWealthP50,
    required this.endingWealthP95,
  });
}

/// Single ordering outcome inside a Sequence-of-Returns Risk (SoRR) analysis.
class SequenceOrderResult {
  final String label;
  final bool survived;
  final int? depletionYear;
  final double endingBalance;
  final double minAnnualSpend;
  final double totalRealSpend;
  final List<double> yearlyBalances;

  const SequenceOrderResult({
    required this.label,
    required this.survived,
    required this.depletionYear,
    required this.endingBalance,
    required this.minAnnualSpend,
    required this.totalRealSpend,
    required this.yearlyBalances,
  });
}

/// Side-by-side comparison of identical returns ordered actual, reversed,
/// worst-first, and best-first.
class SequenceOfReturnsAnalysis {
  final DynamicWithdrawalStrategy strategy;
  final double initialBalance;
  final SequenceOrderResult actual;
  final SequenceOrderResult reversed;
  final SequenceOrderResult worstFirst;
  final SequenceOrderResult bestFirst;

  const SequenceOfReturnsAnalysis({
    required this.strategy,
    required this.initialBalance,
    required this.actual,
    required this.reversed,
    required this.worstFirst,
    required this.bestFirst,
  });

  double get worstVsBestWealthGap =>
      bestFirst.endingBalance - worstFirst.endingBalance;
}

// ---------------------------------------------------------------------------
// Gompertz-Makeham mortality model calibrated to SSA-style US period tables
// ---------------------------------------------------------------------------

/// Annual one-year mortality probability `q_x` for age [age].
///
/// Uses compact Gompertz-Makeham parameters calibrated to modern US period
/// life tables (ages 50–110): female longevity exceeds male by ~3.5–4 years.
double annualMortalityRate(int age, MortalityTable table) {
  if (age >= 115) return 1.0;
  final x = age.toDouble();
  final (double alpha, double beta, double makeham) = switch (table) {
    MortalityTable.male => (0.000115, 0.089, 0.0007),
    MortalityTable.female => (0.000072, 0.090, 0.00045),
    MortalityTable.unisex ||
    MortalityTable.jointLastSurvivor =>
      (0.000091, 0.0895, 0.00057),
  };
  final mu = makeham + alpha * math.exp(beta * (x - 10.0));
  return (1.0 - math.exp(-mu)).clamp(0.0, 1.0).toDouble();
}

double _singleLifeSurvival(int startAge, int targetAge, MortalityTable table) {
  if (targetAge <= startAge) return 1.0;
  double surv = 1.0;
  for (int age = startAge; age < targetAge; age++) {
    surv *= 1.0 - annualMortalityRate(age, table);
    if (surv <= 1e-12) return 0.0;
  }
  return surv;
}

/// Probability of surviving from [startAge] to [targetAge].
///
/// For [MortalityTable.jointLastSurvivor], computes `1 - (1 - S1) * (1 - S2)`
/// using [secondStartAge] (defaults to [startAge]) with male/female basis.
double survivalProbabilityToAge(
  int startAge,
  int targetAge, {
  MortalityTable table = MortalityTable.unisex,
  int? secondStartAge,
}) {
  if (startAge < 0 || startAge > 110) {
    throw ToolValidationException(
      code: ToolErrorCodes.invalidBounds,
      field: 'startAge',
      message: 'startAge must be in [0, 110], got $startAge.',
    );
  }
  if (targetAge <= startAge) return 1.0;
  if (table != MortalityTable.jointLastSurvivor) {
    return _singleLifeSurvival(startAge, targetAge, table);
  }
  final s1 = _singleLifeSurvival(startAge, targetAge, MortalityTable.male);
  final s2Start = secondStartAge ?? startAge;
  final s2Target = s2Start + (targetAge - startAge);
  final s2 = _singleLifeSurvival(s2Start, s2Target, MortalityTable.female);
  return 1.0 - (1.0 - s1) * (1.0 - s2);
}

/// Closed-form expected remaining lifetime in years from [startAge].
double lifeExpectancyYears(
  int startAge, {
  MortalityTable table = MortalityTable.unisex,
  int? secondStartAge,
}) {
  double sum = 0.0;
  for (int age = startAge + 1; age <= 115; age++) {
    final s = survivalProbabilityToAge(
      startAge,
      age,
      table: table,
      secondStartAge: secondStartAge,
    );
    sum += s;
    if (s <= 1e-9) break;
  }
  return sum;
}

// ---------------------------------------------------------------------------
// Internal RNG helpers
// ---------------------------------------------------------------------------

class _ReturnRng {
  final math.Random _rng;
  double? _spare;

  _ReturnRng(this._rng);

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

  double nextUnitVarT(double df) {
    final z = nextNormal();
    final chi2 = 2.0 * nextGamma(0.5 * df);
    return z * math.sqrt((df - 2.0) / math.max(chi2, 1e-12));
  }
}

void _validateConfig(WithdrawalStrategyConfig cfg) {
  ToolValidation.requirePositive(
    cfg.initialWithdrawalRate,
    field: 'initialWithdrawalRate',
    code: ToolErrorCodes.invalidBounds,
  );
  if (cfg.guardrailBandFraction < 0.0 || cfg.guardrailBandFraction >= 1.0) {
    throw ToolValidationException(
      code: ToolErrorCodes.invalidBounds,
      field: 'guardrailBandFraction',
      message: 'guardrailBandFraction must be in [0, 1).',
    );
  }
  if (cfg.guardrailAdjustmentFraction < 0.0 ||
      cfg.guardrailAdjustmentFraction >= 1.0) {
    throw ToolValidationException(
      code: ToolErrorCodes.invalidBounds,
      field: 'guardrailAdjustmentFraction',
      message: 'guardrailAdjustmentFraction must be in [0, 1).',
    );
  }
  if (cfg.strategy == DynamicWithdrawalStrategy.capeBased) {
    ToolValidation.requirePositive(
      cfg.initialCape,
      field: 'initialCape',
      code: ToolErrorCodes.invalidBounds,
    );
    ToolValidation.requirePositive(
      cfg.longRunCape,
      field: 'longRunCape',
      code: ToolErrorCodes.invalidBounds,
    );
  }
}

/// Exact VPW payment rate using the present-value annuity factor with optional
/// target residual wealth fraction `fv`.
double computeVpwRate({
  required int remainingYears,
  required double expectedRealReturn,
  double targetResidualFraction = 0.0,
}) {
  final n = math.max(1, remainingYears);
  final r = expectedRealReturn;
  final residual = targetResidualFraction.clamp(0.0, 0.99).toDouble();
  if (r.abs() < 1e-8) {
    return (1.0 - residual) / n;
  }
  final disc = math.pow(1.0 + r, n).toDouble();
  // Payment at start of year (annuity-due): PMT = (1 - FV/(1+r)^n) * r / ((1+r)*(1 - (1+r)^-n))
  final denom = (1.0 + r) * (1.0 - 1.0 / disc);
  final pvNeeded = 1.0 - residual / disc;
  return (pvNeeded * r / denom).clamp(0.0, 1.0).toDouble();
}

double _percentileSorted(Float64List sorted, double p) {
  final n = sorted.length;
  final pos = p.clamp(0.0, 1.0) * (n - 1);
  final lo = pos.floor();
  final hi = math.min(n - 1, lo + 1);
  final frac = pos - lo;
  return sorted[lo] * (1.0 - frac) + sorted[hi] * frac;
}

/// Generates a reusable unit-balance [WithdrawalReturnPlan].
WithdrawalReturnPlan generateWithdrawalReturnPlan({
  int horizonYears = 30,
  int simulations = 2500,
  double meanRealReturn = 0.055,
  double volAnnual = 0.13,
  bool useFatTails = true,
  double fatTailDf = 6.0,
  int seed = 42,
}) {
  if (horizonYears < 1) {
    throw ToolValidationException(
      code: ToolErrorCodes.invalidHorizon,
      field: 'horizonYears',
      message: 'horizonYears must be >= 1, got $horizonYears.',
    );
  }
  final safeSims = EngineExecutionLimits.defaults.enforceSimulations(
    simulations,
    field: 'simulations',
  );
  if (useFatTails && fatTailDf <= 2.0) {
    throw ToolValidationException(
      code: ToolErrorCodes.invalidBounds,
      field: 'fatTailDf',
      message: 'fatTailDf must be > 2.0, got $fatTailDf.',
    );
  }
  final rng = _ReturnRng(math.Random(seed));
  final rets = Float64List(safeSims * horizonYears);
  for (int i = 0; i < rets.length; i++) {
    final shock = useFatTails ? rng.nextUnitVarT(fatTailDf) : rng.nextNormal();
    rets[i] = (meanRealReturn + volAnnual * shock).clamp(-0.90, 2.0);
  }
  return WithdrawalReturnPlan(
    horizonYears: horizonYears,
    simulations: safeSims,
    meanRealReturn: meanRealReturn,
    volAnnual: volAnnual,
    useFatTails: useFatTails,
    fatTailDf: fatTailDf,
    seed: seed,
    annualRealReturns: rets,
  );
}

/// Runs one unit-balance withdrawal path across [returns] and records
/// per-year spend and balances into optional output lists.
(bool survived, int? depYear, double endRatio, double spendSum, double minSpend, double spendVarSum)
    _simulateSingleUnitPath({
  required List<double> returns,
  required int startOffset,
  required int horizonYears,
  required WithdrawalStrategyConfig cfg,
  List<double>? yearlyBalancesOut,
  double balanceScale = 1.0,
}) {
  double bal = 1.0;
  final baseDraw = cfg.initialWithdrawalRate;
  double curDraw = baseDraw;
  double cape = cfg.initialCape;
  double spendSum = 0.0;
  double spendSqSum = 0.0;
  double minSpend = double.infinity;
  int? depYear;

  final floorAmt = cfg.minSpendFloorFraction != null
      ? baseDraw * cfg.minSpendFloorFraction!
      : 0.0;
  final ceilAmt = cfg.maxSpendCeilingFraction != null
      ? baseDraw * cfg.maxSpendCeilingFraction!
      : double.infinity;

  yearlyBalancesOut?.add(bal * balanceScale);

  for (int y = 0; y < horizonYears; y++) {
    final ret = returns[startOffset + y];
    final remaining = horizonYears - y;
    double draw;

    if (bal <= 0.0) {
      draw = 0.0;
    } else {
      switch (cfg.strategy) {
        case DynamicWithdrawalStrategy.fixedReal:
          draw = baseDraw;
        case DynamicWithdrawalStrategy.guytonKlinger:
          if (y > 0) {
            final curRate = curDraw / bal;
            final upper = baseDraw * (1.0 + cfg.guardrailBandFraction);
            final lower = baseDraw * (1.0 - cfg.guardrailBandFraction);
            final prevRet = returns[startOffset + y - 1];
            // Capital preservation rule (stops inside final sunset window).
            if (curRate > upper && remaining > cfg.gkSunsetYears) {
              curDraw *= 1.0 - cfg.guardrailAdjustmentFraction;
            } else if (curRate < lower) {
              curDraw *= 1.0 + cfg.guardrailAdjustmentFraction;
            } else if (prevRet < 0.0 && curRate > baseDraw) {
              // Inflation-skip proxy in real terms: modest real freeze cut.
              curDraw *= 0.975;
            }
          }
          draw = curDraw;
        case DynamicWithdrawalStrategy.vpw:
          final vpwRate = computeVpwRate(
            remainingYears: remaining,
            expectedRealReturn: cfg.vpwExpectedRealReturn,
            targetResidualFraction: cfg.vpwTargetResidualFraction,
          );
          draw = bal * vpwRate;
        case DynamicWithdrawalStrategy.capeBased:
          if (y > 0) {
            cape += cfg.capeMeanReversionSpeed * (cfg.longRunCape - cape);
            cape = cape.clamp(8.0, 60.0).toDouble();
          }
          final rate = (cfg.capeIntercept + cfg.capeSlope / cape)
              .clamp(0.01, 0.25)
              .toDouble();
          draw = bal * rate;
      }
      final isFinalVpwPayout =
          cfg.strategy == DynamicWithdrawalStrategy.vpw &&
          y == horizonYears - 1 &&
          cfg.vpwTargetResidualFraction <= 0.0;
      draw = draw.clamp(floorAmt, ceilAmt).toDouble();
      if (draw > bal) {
        draw = bal;
        if (!isFinalVpwPayout) depYear ??= y + 1;
      } else if (isFinalVpwPayout && draw >= bal * 0.999999) {
        draw = bal;
      }
    }

    bal = (bal - draw) * (1.0 + ret);
    if (bal <= 0.0) {
      bal = 0.0;
      final isIntentionalEnd =
          cfg.strategy == DynamicWithdrawalStrategy.vpw &&
          y == horizonYears - 1 &&
          cfg.vpwTargetResidualFraction <= 0.0;
      if (!isIntentionalEnd) depYear ??= y + 1;
    }

    spendSum += draw;
    spendSqSum += draw * draw;
    if (draw < minSpend) minSpend = draw;
    yearlyBalancesOut?.add(bal * balanceScale);
  }

  final meanSpend = spendSum / horizonYears;
  final spendVarSum = math.max(0.0, (spendSqSum / horizonYears) - meanSpend * meanSpend);
  return (
    depYear == null,
    depYear,
    bal,
    spendSum,
    minSpend.isFinite ? minSpend : 0.0,
    spendVarSum,
  );
}

/// Evaluates [cfg] on a precomputed [WithdrawalReturnPlan] without re-running
/// the random number generator.
WithdrawalStrategyResult evaluateWithdrawalStrategyOnPlan(
  WithdrawalReturnPlan plan, {
  required WithdrawalStrategyConfig cfg,
  double initialBalance = 1000000.0,
  int startAge = 65,
  MortalityTable mortalityTable = MortalityTable.unisex,
  int? secondStartAge,
}) {
  final bal = ToolValidation.requirePositive(
    initialBalance,
    field: 'initialBalance',
    code: ToolErrorCodes.nonPositiveCapital,
  );
  _validateConfig(cfg);

  final sims = plan.simulations;
  final h = plan.horizonYears;
  final endRatios = Float64List(sims);
  final avgSpends = Float64List(sims);
  double totalSpendVol = 0.0;
  int fixedSurvive = 0;

  // Precompute annual mortality probabilities for longevity weighting.
  final deathProb = Float64List(h + 1);
  double prevSurv = 1.0;
  for (int y = 1; y <= h; y++) {
    final s = survivalProbabilityToAge(
      startAge,
      startAge + y,
      table: mortalityTable,
      secondStartAge: secondStartAge,
    );
    deathProb[y - 1] = math.max(0.0, prevSurv - s);
    prevSurv = s;
  }
  // Surviving past horizon contributes remaining survival mass.
  deathProb[h] = prevSurv;

  double mortWeightedSurv = 0.0;

  for (int sim = 0; sim < sims; sim++) {
    final (survived, depYear, endRatio, spendSum, _, spendVar) =
        _simulateSingleUnitPath(
      returns: plan.annualRealReturns,
      startOffset: sim * h,
      horizonYears: h,
      cfg: cfg,
    );
    if (survived) fixedSurvive++;
    endRatios[sim] = endRatio;
    avgSpends[sim] = spendSum / h;
    totalSpendVol += math.sqrt(spendVar);

    // Probability portfolio stays alive until death for this path.
    double aliveProb = 0.0;
    final maxAliveYear = depYear != null ? depYear - 1 : h;
    for (int y = 0; y < maxAliveYear; y++) {
      aliveProb += deathProb[y];
    }
    if (depYear == null) {
      aliveProb += deathProb[h];
    }
    mortWeightedSurv += aliveProb;
  }

  endRatios.sort();
  avgSpends.sort();
  final tailCount = math.max(1, (sims * 0.05).floor());
  double worstSpendSum = 0.0;
  double spendTotal = 0.0;
  for (int i = 0; i < sims; i++) {
    spendTotal += avgSpends[i];
    if (i < tailCount) worstSpendSum += avgSpends[i];
  }

  return WithdrawalStrategyResult(
    strategy: cfg.strategy,
    initialBalance: bal,
    horizonYears: h,
    simulations: sims,
    startAge: startAge,
    mortalityTable: mortalityTable,
    fixedHorizonSurvivalRate: fixedSurvive / sims,
    mortalityWeightedSurvivalRate: (mortWeightedSurv / sims).clamp(0.0, 1.0).toDouble(),
    meanAnnualSpend: bal * (spendTotal / sims),
    p10AnnualSpend: bal * _percentileSorted(avgSpends, 0.10),
    p50AnnualSpend: bal * _percentileSorted(avgSpends, 0.50),
    p90AnnualSpend: bal * _percentileSorted(avgSpends, 0.90),
    worst5PctAnnualSpend: bal * (worstSpendSum / tailCount),
    spendingVolatility: bal * (totalSpendVol / sims),
    endingWealthP5: bal * _percentileSorted(endRatios, 0.05),
    endingWealthP50: bal * _percentileSorted(endRatios, 0.50),
    endingWealthP95: bal * _percentileSorted(endRatios, 0.95),
  );
}

/// Evaluates all 4 dynamic withdrawal strategies on the exact same cached plan.
List<WithdrawalStrategyResult> compareWithdrawalStrategies(
  WithdrawalReturnPlan plan, {
  double initialBalance = 1000000.0,
  double initialWithdrawalRate = 0.04,
  int startAge = 65,
  MortalityTable mortalityTable = MortalityTable.unisex,
  int? secondStartAge,
}) =>
    [
      for (final strat in DynamicWithdrawalStrategy.values)
        evaluateWithdrawalStrategyOnPlan(
          plan,
          cfg: WithdrawalStrategyConfig(
            strategy: strat,
            initialWithdrawalRate: initialWithdrawalRate,
          ),
          initialBalance: initialBalance,
          startAge: startAge,
          mortalityTable: mortalityTable,
          secondStartAge: secondStartAge,
        ),
    ];

/// `O(1)` exact scalar rescaling when only `initialBalance` changes.
WithdrawalStrategyResult scaleWithdrawalResult(
  WithdrawalStrategyResult base,
  double newInitialBalance,
) {
  final bal = ToolValidation.requirePositive(
    newInitialBalance,
    field: 'initialBalance',
    code: ToolErrorCodes.nonPositiveCapital,
  );
  final k = bal / base.initialBalance;
  return WithdrawalStrategyResult(
    strategy: base.strategy,
    initialBalance: bal,
    horizonYears: base.horizonYears,
    simulations: base.simulations,
    startAge: base.startAge,
    mortalityTable: base.mortalityTable,
    fixedHorizonSurvivalRate: base.fixedHorizonSurvivalRate,
    mortalityWeightedSurvivalRate: base.mortalityWeightedSurvivalRate,
    meanAnnualSpend: base.meanAnnualSpend * k,
    p10AnnualSpend: base.p10AnnualSpend * k,
    p50AnnualSpend: base.p50AnnualSpend * k,
    p90AnnualSpend: base.p90AnnualSpend * k,
    worst5PctAnnualSpend: base.worst5PctAnnualSpend * k,
    spendingVolatility: base.spendingVolatility * k,
    endingWealthP5: base.endingWealthP5 * k,
    endingWealthP50: base.endingWealthP50 * k,
    endingWealthP95: base.endingWealthP95 * k,
  );
}

/// Deterministic Sequence-of-Returns Risk (SoRR) comparison running identical
/// annual real returns in 4 orders: actual, reversed, worst-first, best-first.
SequenceOfReturnsAnalysis analyzeSequenceOfReturns({
  required double initialBalance,
  required List<double> realReturns,
  required WithdrawalStrategyConfig cfg,
}) {
  final bal = ToolValidation.requirePositive(
    initialBalance,
    field: 'initialBalance',
    code: ToolErrorCodes.nonPositiveCapital,
  );
  _validateConfig(cfg);
  if (realReturns.length < 2) {
    throw ToolValidationException(
      code: ToolErrorCodes.insufficientObservations,
      field: 'realReturns',
      message: 'Need at least 2 annual return observations.',
    );
  }

  SequenceOrderResult runOrder(String label, List<double> seq) {
    final balances = <double>[];
    final (survived, depYear, endRatio, spendSum, minSpend, _) =
        _simulateSingleUnitPath(
      returns: seq,
      startOffset: 0,
      horizonYears: seq.length,
      cfg: cfg,
      yearlyBalancesOut: balances,
      balanceScale: bal,
    );
    return SequenceOrderResult(
      label: label,
      survived: survived,
      depletionYear: depYear,
      endingBalance: endRatio * bal,
      minAnnualSpend: minSpend * bal,
      totalRealSpend: spendSum * bal,
      yearlyBalances: balances,
    );
  }

  final reversed = realReturns.reversed.toList(growable: false);
  final worstFirst = [...realReturns]..sort();
  final bestFirst = worstFirst.reversed.toList(growable: false);

  return SequenceOfReturnsAnalysis(
    strategy: cfg.strategy,
    initialBalance: bal,
    actual: runOrder('Actual', realReturns),
    reversed: runOrder('Reversed', reversed),
    worstFirst: runOrder('Worst-First', worstFirst),
    bestFirst: runOrder('Best-First', bestFirst),
  );
}
