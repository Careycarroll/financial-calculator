import 'dart:math' as math;

import '../models/tool_validation.dart';
import 'dynamic_withdrawal_engine.dart';

/// Filing mode for the shared Social Security claiming engine (#300, #239).
enum SocialSecurityFilingMode {
  single('Single'),
  married('Married Couple');

  final String label;

  const SocialSecurityFilingMode(this.label);
}

/// Actuarial profile for one person inside Social Security optimization and
/// personal balance sheet projections (#300, #239).
class SocialSecurityPersonInput {
  final int currentAge;

  /// Monthly Primary Insurance Amount (PIA) at Full Retirement Age in today's dollars.
  final double monthlyPiaAtFra;

  /// Full Retirement Age in whole years (standard 67 for those born 1960+).
  final int fraAge;

  /// Gompertz-Makeham mortality basis reused from `dynamic_withdrawal_engine.dart`.
  final MortalityTable mortalityTable;

  const SocialSecurityPersonInput({
    required this.currentAge,
    required this.monthlyPiaAtFra,
    this.fraAge = 67,
    this.mortalityTable = MortalityTable.unisex,
  });
}

/// Year-by-year projected Social Security cash flow (real today's dollars).
class SocialSecurityYearCashFlow {
  final int primaryAge;
  final int? spouseAge;
  final double primarySurvivalProb;
  final double? spouseSurvivalProb;

  /// Expected mortality-weighted annual household benefit in real dollars.
  final double expectedAnnualBenefit;

  /// Full nominal annual household benefit assuming both spouses alive (or single alive).
  final double fullAliveAnnualBenefit;

  const SocialSecurityYearCashFlow({
    required this.primaryAge,
    this.spouseAge,
    required this.primarySurvivalProb,
    this.spouseSurvivalProb,
    required this.expectedAnnualBenefit,
    required this.fullAliveAnnualBenefit,
  });
}

/// Evaluation of one claiming-age combination (single age or married pair).
class SocialSecurityClaimSchedule {
  final int primaryClaimAge;
  final int? spouseClaimAge;
  final double primaryMonthlyFactor;
  final double? spouseMonthlyFactor;
  final double primaryAnnualAtStart;
  final double? spouseAnnualAtStart;

  /// Spousal top-up added to the lower earner's benefit once both have claimed.
  final double spousalTopUpAnnual;

  /// Survivor annual benefit paid to the surviving spouse.
  final double? survivorAnnualIfPrimaryDies;
  final double? survivorAnnualIfSpouseDies;

  /// Mortality-weighted undiscounted expected lifetime real benefit.
  final double expectedLifetimeReal;

  /// Mortality-weighted PV of expected lifetime real benefit discounted at [realDiscountRate].
  final double expectedPvLifetimeReal;

  /// Undiscounted cumulative benefit assuming survival to `horizonAge`.
  final double fullAliveCumulativeToHorizon;

  /// Age at which cumulative undiscounted benefit (assuming alive) overtakes claiming at 62.
  final int? breakEvenAgeVs62;

  /// Age at which cumulative undiscounted benefit (assuming alive) overtakes claiming at 67.
  final int? breakEvenAgeVs67;

  /// Annual household cash flows from `max(currentAge, 62)` through `maxAge`.
  final List<SocialSecurityYearCashFlow> cashFlows;

  const SocialSecurityClaimSchedule({
    required this.primaryClaimAge,
    this.spouseClaimAge,
    required this.primaryMonthlyFactor,
    this.spouseMonthlyFactor,
    required this.primaryAnnualAtStart,
    this.spouseAnnualAtStart,
    this.spousalTopUpAnnual = 0.0,
    this.survivorAnnualIfPrimaryDies,
    this.survivorAnnualIfSpouseDies,
    required this.expectedLifetimeReal,
    required this.expectedPvLifetimeReal,
    required this.fullAliveCumulativeToHorizon,
    this.breakEvenAgeVs62,
    this.breakEvenAgeVs67,
    required this.cashFlows,
  });

  double get combinedAnnualWhenBothClaimed =>
      primaryAnnualAtStart + (spouseAnnualAtStart ?? 0.0) + spousalTopUpAnnual;

  String get strategyLabel => spouseClaimAge == null
      ? 'Claim at $primaryClaimAge'
      : 'Primary $primaryClaimAge / Spouse $spouseClaimAge';

  Map<String, dynamic> toSummaryJson() => {
        'primaryClaimAge': primaryClaimAge,
        if (spouseClaimAge != null) 'spouseClaimAge': spouseClaimAge,
        'primaryMonthlyFactor': primaryMonthlyFactor,
        if (spouseMonthlyFactor != null)
          'spouseMonthlyFactor': spouseMonthlyFactor,
        'primaryAnnualAtStart': primaryAnnualAtStart,
        if (spouseAnnualAtStart != null)
          'spouseAnnualAtStart': spouseAnnualAtStart,
        'spousalTopUpAnnual': spousalTopUpAnnual,
        'combinedAnnualWhenBothClaimed': combinedAnnualWhenBothClaimed,
        if (survivorAnnualIfPrimaryDies != null)
          'survivorAnnualIfPrimaryDies': survivorAnnualIfPrimaryDies,
        if (survivorAnnualIfSpouseDies != null)
          'survivorAnnualIfSpouseDies': survivorAnnualIfSpouseDies,
        'expectedLifetimeReal': expectedLifetimeReal,
        'expectedPvLifetimeReal': expectedPvLifetimeReal,
        'fullAliveCumulativeToHorizon': fullAliveCumulativeToHorizon,
        if (breakEvenAgeVs62 != null) 'breakEvenAgeVs62': breakEvenAgeVs62,
        if (breakEvenAgeVs67 != null) 'breakEvenAgeVs67': breakEvenAgeVs67,
      };
}

/// Complete comparison across claiming ages 62–70 (9 single or 81 married pairs).
class SocialSecurityComparisonResult {
  final SocialSecurityFilingMode mode;
  final double realDiscountRate;
  final int horizonAge;
  final List<SocialSecurityClaimSchedule> schedules;
  final SocialSecurityClaimSchedule optimalPvSchedule;
  final SocialSecurityClaimSchedule optimalExpectedSchedule;
  final SocialSecurityClaimSchedule age62Baseline;
  final SocialSecurityClaimSchedule age67Baseline;

  const SocialSecurityComparisonResult({
    required this.mode,
    required this.realDiscountRate,
    required this.horizonAge,
    required this.schedules,
    required this.optimalPvSchedule,
    required this.optimalExpectedSchedule,
    required this.age62Baseline,
    required this.age67Baseline,
  });

  /// Returns a map `yearOffset -> expectedAnnualBenefit` starting at [startPrimaryAge]
  /// for direct consumption by `tips_ladder_engine.dart` and balance sheet models.
  Map<int, double> annualBenefitMapFor(
    SocialSecurityClaimSchedule schedule, {
    required int startPrimaryAge,
  }) {
    final map = <int, double>{};
    for (final cf in schedule.cashFlows) {
      if (cf.primaryAge < startPrimaryAge) continue;
      map[cf.primaryAge - startPrimaryAge] = cf.fullAliveAnnualBenefit;
    }
    return map;
  }

  Map<String, dynamic> toJson() => {
        'mode': mode.name,
        'realDiscountRate': realDiscountRate,
        'horizonAge': horizonAge,
        'optimalPv': optimalPvSchedule.toSummaryJson(),
        'optimalExpected': optimalExpectedSchedule.toSummaryJson(),
        'age62Baseline': age62Baseline.toSummaryJson(),
        'age67Baseline': age67Baseline.toSummaryJson(),
        'schedules': [for (final s in schedules) s.toSummaryJson()],
      };
}

/// Computes the exact SSA early-reduction / delayed-retirement factor relative to PIA.
///
/// Rules (standard SSA):
/// - Early claiming (up to 36 months before FRA): `-5/9%` per month.
/// - Early claiming (> 36 months before FRA): additional `-5/12%` per month.
/// - Delayed claiming past FRA (capped at age 70): `+2/3%` per month (`+8%/yr`).
double computeSocialSecurityFactor(int claimAge, {int fraAge = 67}) {
  final clampedClaim = claimAge.clamp(62, 70);
  final clampedFra = fraAge.clamp(65, 67);
  final diffMonths = (clampedClaim - clampedFra) * 12;
  if (diffMonths == 0) return 1.0;
  if (diffMonths > 0) {
    return 1.0 + diffMonths * (2.0 / 300.0);
  }
  final earlyMonths = -diffMonths;
  final first36 = math.min(earlyMonths, 36);
  final extra = math.max(0, earlyMonths - 36);
  final reduction = first36 * (5.0 / 900.0) + extra * (5.0 / 1200.0);
  return math.max(0.0, 1.0 - reduction);
}

/// Computes the spousal benefit early-reduction factor relative to 50% of the
/// higher earner's PIA (`-25/36%` per month for first 36 mo, `-5/12%` thereafter).
double computeSpousalReductionFactor(int spouseClaimAge, {int fraAge = 67}) {
  final clampedClaim = spouseClaimAge.clamp(62, 70);
  final clampedFra = fraAge.clamp(65, 67);
  if (clampedClaim >= clampedFra) return 1.0; // No delayed credits on spousal top-up.
  final earlyMonths = (clampedFra - clampedClaim) * 12;
  final first36 = math.min(earlyMonths, 36);
  final extra = math.max(0, earlyMonths - 36);
  final reduction = first36 * (25.0 / 3600.0) + extra * (5.0 / 1200.0);
  return math.max(0.0, 1.0 - reduction);
}

/// Computes the PV of remaining Social Security benefits for household balance
/// sheet integration (`#239`), reusing the exact claiming & mortality rules here.
double socialSecurityPresentValue({
  required SocialSecurityPersonInput primary,
  required int primaryClaimAge,
  SocialSecurityPersonInput? spouse,
  int? spouseClaimAge,
  double realDiscountRate = 0.02,
  int maxAge = 100,
}) {
  final res = compareSocialSecurityStrategies(
    primary: primary,
    spouse: spouse,
    realDiscountRate: realDiscountRate,
    maxAge: maxAge,
  );
  final targetPrimary = primaryClaimAge.clamp(62, 70);
  final targetSpouse = spouse == null ? null : (spouseClaimAge ?? 67).clamp(62, 70);
  final match = res.schedules.firstWhere(
    (s) => s.primaryClaimAge == targetPrimary && s.spouseClaimAge == targetSpouse,
    orElse: () => res.age67Baseline,
  );
  return match.expectedPvLifetimeReal;
}

/// Evaluates Social Security claiming ages 62–70 for single or married households.
SocialSecurityComparisonResult compareSocialSecurityStrategies({
  required SocialSecurityPersonInput primary,
  SocialSecurityPersonInput? spouse,
  double realDiscountRate = 0.02,
  int horizonAge = 90,
  int maxAge = 100,
}) {
  if (primary.currentAge < 18 || primary.currentAge > 95) {
    throw ToolValidationException(
      code: ToolErrorCodes.invalidBounds,
      field: 'primary.currentAge',
      message: 'primary.currentAge must be in [18, 95], got ${primary.currentAge}.',
    );
  }
  ToolValidation.requireNonNegative(
    primary.monthlyPiaAtFra,
    field: 'primary.monthlyPiaAtFra',
    code: ToolErrorCodes.invalidBounds,
  );
  if (spouse != null) {
    if (spouse.currentAge < 18 || spouse.currentAge > 95) {
      throw ToolValidationException(
        code: ToolErrorCodes.invalidBounds,
        field: 'spouse.currentAge',
        message: 'spouse.currentAge must be in [18, 95], got ${spouse.currentAge}.',
      );
    }
    ToolValidation.requireNonNegative(
      spouse.monthlyPiaAtFra,
      field: 'spouse.monthlyPiaAtFra',
      code: ToolErrorCodes.invalidBounds,
    );
  }
  if (realDiscountRate < -0.05 || realDiscountRate > 0.15) {
    throw ToolValidationException(
      code: ToolErrorCodes.invalidBounds,
      field: 'realDiscountRate',
      message: 'realDiscountRate must be in [-0.05, 0.15], got $realDiscountRate.',
    );
  }

  final effMaxAge = math.max(primary.currentAge + 1, maxAge.clamp(70, 110));
  final effHorizon = horizonAge.clamp(65, effMaxAge);
  final mode = spouse == null
      ? SocialSecurityFilingMode.single
      : SocialSecurityFilingMode.married;

  // Precompute survival probabilities by age offset from today.
  final startOffset = 0;
  final totalYears = effMaxAge - primary.currentAge;
  final survP = List<double>.generate(
    totalYears + 1,
    (t) => survivalProbabilityToAge(
      primary.currentAge,
      math.min(110, primary.currentAge + t),
      table: primary.mortalityTable == MortalityTable.jointLastSurvivor
          ? MortalityTable.unisex
          : primary.mortalityTable,
    ),
  );
  final survS = spouse == null
      ? null
      : List<double>.generate(
          totalYears + 1,
          (t) => survivalProbabilityToAge(
            spouse.currentAge,
            math.min(110, spouse.currentAge + t),
            table: spouse.mortalityTable == MortalityTable.jointLastSurvivor
                ? MortalityTable.unisex
                : spouse.mortalityTable,
          ),
        );

  final schedules = <SocialSecurityClaimSchedule>[];
  final spouseAgeRange = spouse == null ? <int?>[null] : [for (int a = 62; a <= 70; a++) a];

  for (int pClaim = 62; pClaim <= 70; pClaim++) {
    for (final sClaim in spouseAgeRange) {
      schedules.add(
        _evaluateSingleSchedule(
          primary: primary,
          primaryClaimAge: pClaim,
          spouse: spouse,
          spouseClaimAge: sClaim,
          survP: survP,
          survS: survS,
          realDiscountRate: realDiscountRate,
          horizonAge: effHorizon,
          effMaxAge: effMaxAge,
          startOffset: startOffset,
        ),
      );
    }
  }

  SocialSecurityClaimSchedule findBaseline(int age) {
    return schedules.firstWhere(
      (s) =>
          s.primaryClaimAge == age &&
          (spouse == null || s.spouseClaimAge == age),
      orElse: () => schedules.first,
    );
  }

  final base62 = findBaseline(62);
  final base67 = findBaseline(67);

  // Fill exact break-even ages relative to 62 and 67 (undiscounted, assuming alive).
  final enriched = <SocialSecurityClaimSchedule>[];
  for (final s in schedules) {
    enriched.add(
      SocialSecurityClaimSchedule(
        primaryClaimAge: s.primaryClaimAge,
        spouseClaimAge: s.spouseClaimAge,
        primaryMonthlyFactor: s.primaryMonthlyFactor,
        spouseMonthlyFactor: s.spouseMonthlyFactor,
        primaryAnnualAtStart: s.primaryAnnualAtStart,
        spouseAnnualAtStart: s.spouseAnnualAtStart,
        spousalTopUpAnnual: s.spousalTopUpAnnual,
        survivorAnnualIfPrimaryDies: s.survivorAnnualIfPrimaryDies,
        survivorAnnualIfSpouseDies: s.survivorAnnualIfSpouseDies,
        expectedLifetimeReal: s.expectedLifetimeReal,
        expectedPvLifetimeReal: s.expectedPvLifetimeReal,
        fullAliveCumulativeToHorizon: s.fullAliveCumulativeToHorizon,
        breakEvenAgeVs62: s.primaryClaimAge == 62 &&
                (s.spouseClaimAge == null || s.spouseClaimAge == 62)
            ? null
            : _breakEvenAge(s.cashFlows, base62.cashFlows),
        breakEvenAgeVs67: s.primaryClaimAge == 67 &&
                (s.spouseClaimAge == null || s.spouseClaimAge == 67)
            ? null
            : _breakEvenAge(s.cashFlows, base67.cashFlows),
        cashFlows: s.cashFlows,
      ),
    );
  }

  SocialSecurityClaimSchedule bestPv = enriched.first;
  SocialSecurityClaimSchedule bestExp = enriched.first;
  for (final s in enriched.skip(1)) {
    if (s.expectedPvLifetimeReal > bestPv.expectedPvLifetimeReal) bestPv = s;
    if (s.expectedLifetimeReal > bestExp.expectedLifetimeReal) bestExp = s;
  }

  return SocialSecurityComparisonResult(
    mode: mode,
    realDiscountRate: realDiscountRate,
    horizonAge: effHorizon,
    schedules: enriched,
    optimalPvSchedule: bestPv,
    optimalExpectedSchedule: bestExp,
    age62Baseline: enriched.firstWhere(
      (s) => s.primaryClaimAge == 62 && (spouse == null || s.spouseClaimAge == 62),
    ),
    age67Baseline: enriched.firstWhere(
      (s) => s.primaryClaimAge == 67 && (spouse == null || s.spouseClaimAge == 67),
    ),
  );
}

SocialSecurityClaimSchedule _evaluateSingleSchedule({
  required SocialSecurityPersonInput primary,
  required int primaryClaimAge,
  required SocialSecurityPersonInput? spouse,
  required int? spouseClaimAge,
  required List<double> survP,
  required List<double>? survS,
  required double realDiscountRate,
  required int horizonAge,
  required int effMaxAge,
  required int startOffset,
}) {
  final pFactor = computeSocialSecurityFactor(primaryClaimAge, fraAge: primary.fraAge);
  final pAnnual = primary.monthlyPiaAtFra * 12.0 * pFactor;

  double? sFactor;
  double? sAnnual;
  double spousalTopUp = 0.0;
  double? survIfPrimaryDies;
  double? survIfSpouseDies;

  bool primaryIsHigherPia = true;
  if (spouse != null && spouseClaimAge != null) {
    sFactor = computeSocialSecurityFactor(spouseClaimAge, fraAge: spouse.fraAge);
    sAnnual = spouse.monthlyPiaAtFra * 12.0 * sFactor;
    primaryIsHigherPia = primary.monthlyPiaAtFra >= spouse.monthlyPiaAtFra;

    final highPia = primaryIsHigherPia ? primary.monthlyPiaAtFra : spouse.monthlyPiaAtFra;
    final lowPia = primaryIsHigherPia ? spouse.monthlyPiaAtFra : primary.monthlyPiaAtFra;
    final lowClaimAge = primaryIsHigherPia ? spouseClaimAge : primaryClaimAge;
    final lowFra = primaryIsHigherPia ? spouse.fraAge : primary.fraAge;
    final rawExcess = math.max(0.0, 0.5 * highPia - lowPia);
    final spousalFactor = computeSpousalReductionFactor(lowClaimAge, fraAge: lowFra);
    spousalTopUp = rawExcess * 12.0 * spousalFactor;

    // Survivor step-up: surviving spouse keeps max(own benefit, deceased's benefit).
    final maxBenefit = math.max(pAnnual, sAnnual);
    survIfPrimaryDies = maxBenefit;
    survIfSpouseDies = maxBenefit;
  }

  final cashFlows = <SocialSecurityYearCashFlow>[];
  double expLife = 0.0;
  double expPv = 0.0;
  double fullCumHorizon = 0.0;

  for (int t = startOffset; t <= effMaxAge - primary.currentAge; t++) {
    final pAge = primary.currentAge + t;
    final sAge = spouse == null ? null : spouse.currentAge + t;
    final pSurv = survP[t];
    final sSurv = survS?[t];

    final pStarted = pAge >= primaryClaimAge;
    final sStarted = spouse != null && sAge! >= spouseClaimAge!;

    final pOwn = pStarted ? pAnnual : 0.0;
    final sOwn = sStarted ? (sAnnual ?? 0.0) : 0.0;
    final topUp = (spouse != null && pStarted && sStarted) ? spousalTopUp : 0.0;

    final fullAlive = pOwn + sOwn + topUp;
    double expected;
    if (spouse == null || sSurv == null) {
      expected = pSurv * pOwn;
    } else {
      final bothAlive = pSurv * sSurv;
      final onlyPAlive = pSurv * (1.0 - sSurv);
      final onlySAlive = (1.0 - pSurv) * sSurv;
      final pSurvivor = pAge >= 60 ? (survIfSpouseDies ?? pOwn) : 0.0;
      final sSurvivor = sAge! >= 60 ? (survIfPrimaryDies ?? sOwn) : 0.0;
      expected = bothAlive * fullAlive +
          onlyPAlive * math.max(pOwn, pStarted ? pSurvivor : (pAge >= 60 ? (sAnnual ?? 0.0) : 0.0)) +
          onlySAlive * math.max(sOwn, sStarted ? sSurvivor : (sAge >= 60 ? pAnnual : 0.0));
    }

    final discount = math.pow(1.0 + realDiscountRate, t).toDouble();
    expLife += expected;
    expPv += discount > 0 ? expected / discount : expected;
    if (pAge <= horizonAge) {
      fullCumHorizon += fullAlive;
    }

    if (pAge >= 62 || (sAge != null && sAge >= 62)) {
      cashFlows.add(
        SocialSecurityYearCashFlow(
          primaryAge: pAge,
          spouseAge: sAge,
          primarySurvivalProb: pSurv,
          spouseSurvivalProb: sSurv,
          expectedAnnualBenefit: expected,
          fullAliveAnnualBenefit: fullAlive,
        ),
      );
    }
  }

  return SocialSecurityClaimSchedule(
    primaryClaimAge: primaryClaimAge,
    spouseClaimAge: spouseClaimAge,
    primaryMonthlyFactor: pFactor,
    spouseMonthlyFactor: sFactor,
    primaryAnnualAtStart: pAnnual,
    spouseAnnualAtStart: sAnnual,
    spousalTopUpAnnual: spousalTopUp,
    survivorAnnualIfPrimaryDies: survIfPrimaryDies,
    survivorAnnualIfSpouseDies: survIfSpouseDies,
    expectedLifetimeReal: expLife,
    expectedPvLifetimeReal: expPv,
    fullAliveCumulativeToHorizon: fullCumHorizon,
    cashFlows: cashFlows,
  );
}

int? _breakEvenAge(
  List<SocialSecurityYearCashFlow> candidate,
  List<SocialSecurityYearCashFlow> baseline,
) {
  final baseByAge = {for (final c in baseline) c.primaryAge: c.fullAliveAnnualBenefit};
  double candCum = 0.0;
  double baseCum = 0.0;
  bool wasBehind = false;
  for (final c in candidate) {
    candCum += c.fullAliveAnnualBenefit;
    baseCum += baseByAge[c.primaryAge] ?? 0.0;
    if (candCum < baseCum - 1e-6) {
      wasBehind = true;
    } else if (wasBehind && candCum >= baseCum) {
      return c.primaryAge;
    }
  }
  return null;
}
