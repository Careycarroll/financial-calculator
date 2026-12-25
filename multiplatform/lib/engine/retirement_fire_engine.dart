import 'dart:math' as math;

double _sampleNormal(math.Random rng) {
  final u1 = math.max(1e-9, rng.nextDouble());
  final u2 = rng.nextDouble();
  return math.sqrt(-2.0 * math.log(u1)) * math.cos(2.0 * math.pi * u2);
}

double _sampleAnnualReturn(
  math.Random rng,
  double arithMean,
  double vol,
  bool fatTails,
) {
  double z = _sampleNormal(rng);
  if (fatTails) {
    // Student-t df=5 scaled to unit variance: sqrt(df/(df-2)) = sqrt(5/3)
    double chi2 = 0.0;
    for (int i = 0; i < 5; i++) {
      final n = _sampleNormal(rng);
      chi2 += n * n;
    }
    final t = z / math.sqrt(math.max(1e-6, chi2 / 5.0));
    z = t / math.sqrt(5.0 / 3.0);
  }
  return (arithMean + vol * z).clamp(-0.65, 0.85);
}

double _percentile(List<double> sorted, double p) {
  if (sorted.isEmpty) return 0.0;
  final idx = (p * (sorted.length - 1)).clamp(0.0, (sorted.length - 1).toDouble());
  final lo = idx.floor();
  final hi = idx.ceil();
  if (lo == hi) return sorted[lo];
  return sorted[lo] + (sorted[hi] - sorted[lo]) * (idx - lo);
}

class FireProjectionResult {
  final double savingsRatePct;
  final double leanFireTarget;
  final double regularFireTarget;
  final double fatFireTarget;
  final double coastFireTarget;
  final bool coastFireReached;
  final double yearsToFi;
  final double fiAge;
  final double probReachFiByTargetAgePct;
  final int? crossoverYear;
  final List<String> ages;
  final List<double> p10Curve;
  final List<double> portfolioCurve; // P50 median
  final List<double> p90Curve;
  final List<double> fireTargetCurve;

  const FireProjectionResult({
    required this.savingsRatePct,
    required this.leanFireTarget,
    required this.regularFireTarget,
    required this.fatFireTarget,
    required this.coastFireTarget,
    required this.coastFireReached,
    required this.yearsToFi,
    required this.fiAge,
    required this.probReachFiByTargetAgePct,
    this.crossoverYear,
    required this.ages,
    required this.p10Curve,
    required this.portfolioCurve,
    required this.p90Curve,
    required this.fireTargetCurve,
  });
}

class WealthProjectionRow {
  final int year;
  final double cashContributed;
  final double nominalBalance;
  final double realBalance;
  final double growthGain;
  final double annualGrowth;

  const WealthProjectionRow({
    required this.year,
    required this.cashContributed,
    required this.nominalBalance,
    required this.realBalance,
    required this.growthGain,
    required this.annualGrowth,
  });
}

class SwrMatrixRow {
  final double swrPct;
  final double surv20YrPct;
  final double surv30YrPct;
  final double surv40YrPct;

  const SwrMatrixRow({
    required this.swrPct,
    required this.surv20YrPct,
    required this.surv30YrPct,
    required this.surv40YrPct,
  });
}

class DrawdownComparisonResult {
  final List<String> years;
  final List<double> p10Path;
  final List<double> basePath; // P50 fixed real
  final List<double> p90Path;
  final List<double> guardrailPath; // P50 guardrail
  final List<double> crashStressPath; // Historical 2000/1966 sequence stress
  final List<double> netDrawdownSeries;
  final List<double> ssBridgeSeries;
  final double baseSurvivalPct;
  final double guardrailSurvivalPct;
  final double solvedMaxSwr95Pct;
  final double solvedMaxSwr90Pct;
  final double avgGuardrailCuts;
  final double avgGuardrailRaises;
  final int baseDepletionYear;
  final int guardrailDepletionYear;
  final int crashDepletionYear;
  final double baseEndingWealth;
  final double guardrailEndingWealth;
  final List<SwrMatrixRow> swrMatrix;

  const DrawdownComparisonResult({
    required this.years,
    required this.p10Path,
    required this.basePath,
    required this.p90Path,
    required this.guardrailPath,
    required this.crashStressPath,
    required this.netDrawdownSeries,
    required this.ssBridgeSeries,
    required this.baseSurvivalPct,
    required this.guardrailSurvivalPct,
    required this.solvedMaxSwr95Pct,
    required this.solvedMaxSwr90Pct,
    required this.avgGuardrailCuts,
    required this.avgGuardrailRaises,
    required this.baseDepletionYear,
    required this.guardrailDepletionYear,
    required this.crashDepletionYear,
    required this.baseEndingWealth,
    required this.guardrailEndingWealth,
    required this.swrMatrix,
  });
}

FireProjectionResult computeFirePlan({
  required int currentAge,
  required int retirementAge,
  required double annualIncome,
  required double annualExpenses,
  required double currentSavings,
  required double monthlyContribution,
  required double expectedNominalReturnPct,
  required double inflationPct,
  required double swrPct,
  double annualVolPct = 14.0,
  bool fatTails = false,
  int simulations = 800,
}) {
  final realReturn =
      ((1.0 + expectedNominalReturnPct / 100.0) / (1.0 + inflationPct / 100.0)) - 1.0;
  final vol = (annualVolPct / 100.0).clamp(0.01, 0.45);
  final swr = math.max(0.01, swrPct / 100.0);
  final regular = annualExpenses / swr;
  final lean = (annualExpenses * 0.80) / swr;
  final fat = (annualExpenses * 1.50) / swr;

  final yrsToRet = math.max(1, retirementAge - currentAge);
  final coast = regular / math.pow(math.max(1e-4, 1.0 + realReturn), yrsToRet);
  final savRate = annualIncome > 0
      ? ((monthlyContribution * 12.0) / annualIncome) * 100.0
      : 0.0;
  final annualSav = monthlyContribution * 12.0;

  const horizon = 45;
  final rng = math.Random(42);
  final byYear = List.generate(horizon + 1, (_) => <double>[]);
  int reachByTarget = 0;

  for (int s = 0; s < simulations; s++) {
    double bal = currentSavings;
    bool hitTarget = bal >= regular;
    for (int y = 0; y <= horizon; y++) {
      byYear[y].add(bal);
      if (y <= yrsToRet && bal >= regular) hitTarget = true;
      if (y == horizon) break;
      final r = _sampleAnnualReturn(rng, realReturn, vol, fatTails);
      bal = math.max(0.0, bal * (1.0 + r) + annualSav);
    }
    if (hitTarget) reachByTarget++;
  }

  final ages = <String>[];
  final p10 = <double>[];
  final p50 = <double>[];
  final p90 = <double>[];
  final target = <double>[];
  double? fiYr;
  int? crossoverYr;

  for (int y = 0; y <= horizon; y++) {
    final sorted = List<double>.from(byYear[y])..sort();
    final med = _percentile(sorted, 0.50);
    ages.add('Age ${currentAge + y}');
    p10.add(_percentile(sorted, 0.10));
    p50.add(med);
    p90.add(_percentile(sorted, 0.90));
    target.add(regular);
    if (fiYr == null && med >= regular) fiYr = y.toDouble();
    if (crossoverYr == null && y > 0 && med * realReturn >= annualSav && annualSav > 0) {
      crossoverYr = y;
    }
  }

  final yearsToFi = fiYr ?? horizon.toDouble();
  return FireProjectionResult(
    savingsRatePct: savRate,
    leanFireTarget: lean,
    regularFireTarget: regular,
    fatFireTarget: fat,
    coastFireTarget: coast,
    coastFireReached: currentSavings >= coast,
    yearsToFi: yearsToFi,
    fiAge: currentAge + yearsToFi,
    probReachFiByTargetAgePct: (reachByTarget / simulations) * 100.0,
    crossoverYear: crossoverYr,
    ages: ages,
    p10Curve: p10,
    portfolioCurve: p50,
    p90Curve: p90,
    fireTargetCurve: target,
  );
}

List<WealthProjectionRow> computeWealthProjections({
  required double initialPrincipal,
  required double monthlyContribution,
  required int years,
  required double nominalReturnPct,
  required double inflationPct,
  required double taxDragPct,
}) {
  final afterTaxReturn = (nominalReturnPct / 100.0) * (1.0 - taxDragPct / 100.0);
  final inf = inflationPct / 100.0;
  final rM = math.pow(1.0 + afterTaxReturn, 1.0 / 12.0).toDouble() - 1.0;

  final rows = <WealthProjectionRow>[];
  double nom = initialPrincipal;
  double contrib = initialPrincipal;

  rows.add(WealthProjectionRow(
    year: 0,
    cashContributed: contrib,
    nominalBalance: nom,
    realBalance: nom,
    growthGain: 0.0,
    annualGrowth: 0.0,
  ));

  for (int y = 1; y <= years; y++) {
    final prevNom = nom;
    final prevContrib = contrib;
    for (int m = 0; m < 12; m++) {
      nom = nom * (1.0 + rM) + monthlyContribution;
      contrib += monthlyContribution;
    }
    final realBal = nom / math.pow(1.0 + inf, y);
    final yrContrib = contrib - prevContrib;
    final yrGrowth = (nom - prevNom) - yrContrib;
    rows.add(WealthProjectionRow(
      year: y,
      cashContributed: contrib,
      nominalBalance: nom,
      realBalance: realBal,
      growthGain: nom - contrib,
      annualGrowth: yrGrowth,
    ));
  }
  return rows;
}

DrawdownComparisonResult computeDrawdownEngine({
  required double initialBalance,
  required double annualWithdrawal,
  required int horizonYears,
  required double expectedRealReturnPct,
  required double guardrailBandPct,
  required double socialSecurityAnnual,
  required int socialSecurityStartYear,
  double annualVolPct = 13.0,
  bool fatTails = false,
  double healthcareShockAnnual = 0.0,
  int healthcareStartYear = 20,
  int simulations = 800,
}) {
  final r = expectedRealReturnPct / 100.0;
  final vol = (annualVolPct / 100.0).clamp(0.01, 0.45);
  final initRate = initialBalance > 0 ? annualWithdrawal / initialBalance : 0.04;

  final rng = math.Random(101);
  final baseByYr = List.generate(horizonYears + 1, (_) => <double>[]);
  final guardByYr = List.generate(horizonYears + 1, (_) => <double>[]);
  int baseSurvive = 0;
  int guardSurvive = 0;
  double totalCuts = 0;
  double totalRaises = 0;

  // Deterministic historical crash path (2000-style 3-year bear + recovery)
  const histBear = [-0.14, -0.18, -0.22, 0.18, 0.08];
  final crash = <double>[];
  final netDrawdownSeries = <double>[];
  final ssBridgeSeries = <double>[];
  double cBal = initialBalance;
  int cDep = -1;

  for (int y = 0; y <= horizonYears; y++) {
    crash.add(cBal);
    final ss = y >= socialSecurityStartYear ? socialSecurityAnnual : 0.0;
    final hc = y >= healthcareStartYear ? healthcareShockAnnual : 0.0;
    final netNeed = math.max(0.0, annualWithdrawal + hc - ss);
    ssBridgeSeries.add(ss);
    netDrawdownSeries.add(netNeed);
    if (y == horizonYears) break;

    final yrR = y < histBear.length ? histBear[y] : r;
    cBal = math.max(0.0, (cBal - netNeed) * (1.0 + yrR));
    if (cBal <= 0 && cDep == -1) cDep = y + 1;
  }

  for (int s = 0; s < simulations; s++) {
    double bBal = initialBalance;
    double gBal = initialBalance;
    double gWd = annualWithdrawal;
    for (int y = 0; y <= horizonYears; y++) {
      baseByYr[y].add(bBal);
      guardByYr[y].add(gBal);
      if (y == horizonYears) break;

      final simR = _sampleAnnualReturn(rng, r, vol, fatTails);
      final ss = (y + 1 >= socialSecurityStartYear) ? socialSecurityAnnual : 0.0;
      final hc = (y + 1 >= healthcareStartYear) ? healthcareShockAnnual : 0.0;
      final netBase = math.max(0.0, annualWithdrawal + hc - ss);
      bBal = math.max(0.0, (bBal - netBase) * (1.0 + simR));

      if (gBal > 0) {
        final curRate = gWd / gBal;
        if (curRate > initRate * (1.0 + guardrailBandPct / 100.0)) {
          gWd *= 0.90;
          totalCuts++;
        } else if (curRate < initRate * (1.0 - guardrailBandPct / 100.0)) {
          gWd *= 1.10;
          totalRaises++;
        }
        final netG = math.max(0.0, gWd + hc - ss);
        gBal = math.max(0.0, (gBal - netG) * (1.0 + simR));
      }
    }
    if (bBal > 0) baseSurvive++;
    if (gBal > 0) guardSurvive++;
  }

  final years = <String>[];
  final p10 = <double>[];
  final p50 = <double>[];
  final p90 = <double>[];
  final gP50 = <double>[];
  int bDep = -1, gDep = -1;

  for (int y = 0; y <= horizonYears; y++) {
    years.add('Yr $y');
    final sb = List<double>.from(baseByYr[y])..sort();
    final sg = List<double>.from(guardByYr[y])..sort();
    final medB = _percentile(sb, 0.50);
    final medG = _percentile(sg, 0.50);
    p10.add(_percentile(sb, 0.10));
    p50.add(medB);
    p90.add(_percentile(sb, 0.90));
    gP50.add(medG);
    if (y > 0 && medB <= 0 && bDep == -1) bDep = y;
    if (y > 0 && medG <= 0 && gDep == -1) gDep = y;
  }

  // SWR sensitivity matrix across 3.0%..6.0% and 20Y/30Y/40Y
  double survivalFor(double swrRatePct, int yrs) {
    final wd = initialBalance * (swrRatePct / 100.0);
    final mRng = math.Random(202);
    int surv = 0;
    const nSims = 250;
    for (int s = 0; s < nSims; s++) {
      double bal = initialBalance;
      for (int y = 0; y < yrs; y++) {
        final ss = (y + 1 >= socialSecurityStartYear) ? socialSecurityAnnual : 0.0;
        final net = math.max(0.0, wd - ss);
        final simR = _sampleAnnualReturn(mRng, r, vol, fatTails);
        bal = math.max(0.0, (bal - net) * (1.0 + simR));
        if (bal <= 0) break;
      }
      if (bal > 0) surv++;
    }
    return (surv / nSims) * 100.0;
  }

  final swrMatrix = <SwrMatrixRow>[
    for (final rate in [3.0, 3.5, 4.0, 4.5, 5.0, 5.5, 6.0])
      SwrMatrixRow(
        swrPct: rate,
        surv20YrPct: survivalFor(rate, 20),
        surv30YrPct: survivalFor(rate, 30),
        surv40YrPct: survivalFor(rate, 40),
      ),
  ];

  double solveMaxSwr(double targetSurv) {
    double best = 2.0;
    for (double rate = 2.5; rate <= 8.0; rate += 0.25) {
      if (survivalFor(rate, horizonYears) >= targetSurv) {
        best = rate;
      } else {
        break;
      }
    }
    return best;
  }

  return DrawdownComparisonResult(
    years: years,
    p10Path: p10,
    basePath: p50,
    p90Path: p90,
    guardrailPath: gP50,
    crashStressPath: crash,
    netDrawdownSeries: netDrawdownSeries,
    ssBridgeSeries: ssBridgeSeries,
    baseSurvivalPct: (baseSurvive / simulations) * 100.0,
    guardrailSurvivalPct: (guardSurvive / simulations) * 100.0,
    solvedMaxSwr95Pct: solveMaxSwr(95.0),
    solvedMaxSwr90Pct: solveMaxSwr(90.0),
    avgGuardrailCuts: totalCuts / simulations,
    avgGuardrailRaises: totalRaises / simulations,
    baseDepletionYear: bDep,
    guardrailDepletionYear: gDep,
    crashDepletionYear: cDep,
    baseEndingWealth: p50.last,
    guardrailEndingWealth: gP50.last,
    swrMatrix: swrMatrix,
  );
}

class LifetimeTrajectoryResult {
  final List<String> ages;
  final List<double> p10Curve;
  final List<double> p50Curve;
  final List<double> p90Curve;
  final List<double> guardrailP50Curve;
  final int retirementIndex;
  final double peakWealthP50;
  final int peakAge;
  final double endingWealthP50;
  final double endingGuardrailP50;

  const LifetimeTrajectoryResult({
    required this.ages,
    required this.p10Curve,
    required this.p50Curve,
    required this.p90Curve,
    required this.guardrailP50Curve,
    required this.retirementIndex,
    required this.peakWealthP50,
    required this.peakAge,
    required this.endingWealthP50,
    required this.endingGuardrailP50,
  });
}

/// Simulates the full lifetime arc: accumulation up to [retirementAge]
/// followed by annual drawdown through [lifeExpectancy] in real dollars.
LifetimeTrajectoryResult computeLifetimeTrajectory({
  required int currentAge,
  required int retirementAge,
  required int lifeExpectancy,
  required double currentSavings,
  required double monthlyContribution,
  required double annualExpenses,
  required double expectedNominalReturnPct,
  required double inflationPct,
  required double socialSecurityAnnual,
  required int ssStartAge,
  required double guardrailBandPct,
  double annualVolPct = 13.0,
  bool fatTails = false,
  double healthcareShockAnnual = 0.0,
  int healthcareStartOffsetYears = 20,
  int simulations = 600,
}) {
  final totalYears = math.max(2, lifeExpectancy - currentAge);
  final retIdx = (retirementAge - currentAge).clamp(1, totalYears - 1);
  final realReturn =
      ((1.0 + expectedNominalReturnPct / 100.0) / (1.0 + inflationPct / 100.0)) -
          1.0;
  final vol = (annualVolPct / 100.0).clamp(0.01, 0.45);
  final annualSav = monthlyContribution * 12.0;

  final rng = math.Random(77);
  final baseByYr = List.generate(totalYears + 1, (_) => <double>[]);
  final guardByYr = List.generate(totalYears + 1, (_) => <double>[]);

  for (int s = 0; s < simulations; s++) {
    double bBal = currentSavings;
    double gBal = currentSavings;
    double gWd = annualExpenses;
    double? initGuardRate;

    for (int y = 0; y <= totalYears; y++) {
      baseByYr[y].add(bBal);
      guardByYr[y].add(gBal);
      if (y == totalYears) break;

      final simR = _sampleAnnualReturn(rng, realReturn, vol, fatTails);
      final ageNext = currentAge + y + 1;

      if (y < retIdx) {
        bBal = math.max(0.0, bBal * (1.0 + simR) + annualSav);
        gBal = bBal;
      } else {
        initGuardRate ??= gBal > 0 ? annualExpenses / gBal : 0.04;
        final ss = ageNext >= ssStartAge ? socialSecurityAnnual : 0.0;
        final yrsInRet = y + 1 - retIdx;
        final hc =
            yrsInRet >= healthcareStartOffsetYears ? healthcareShockAnnual : 0.0;

        final netBase = math.max(0.0, annualExpenses + hc - ss);
        bBal = math.max(0.0, (bBal - netBase) * (1.0 + simR));

        if (gBal > 0) {
          final curRate = gWd / gBal;
          if (curRate > initGuardRate * (1.0 + guardrailBandPct / 100.0)) {
            gWd *= 0.90;
          } else if (curRate < initGuardRate * (1.0 - guardrailBandPct / 100.0)) {
            gWd *= 1.10;
          }
          final netG = math.max(0.0, gWd + hc - ss);
          gBal = math.max(0.0, (gBal - netG) * (1.0 + simR));
        }
      }
    }
  }

  final ages = <String>[];
  final p10 = <double>[];
  final p50 = <double>[];
  final p90 = <double>[];
  final gP50 = <double>[];
  double peakVal = -1;
  int peakAge = currentAge;

  for (int y = 0; y <= totalYears; y++) {
    final sb = List<double>.from(baseByYr[y])..sort();
    final sg = List<double>.from(guardByYr[y])..sort();
    final med = _percentile(sb, 0.50);
    ages.add('Age ${currentAge + y}');
    p10.add(_percentile(sb, 0.10));
    p50.add(med);
    p90.add(_percentile(sb, 0.90));
    gP50.add(_percentile(sg, 0.50));
    if (med > peakVal) {
      peakVal = med;
      peakAge = currentAge + y;
    }
  }

  return LifetimeTrajectoryResult(
    ages: ages,
    p10Curve: p10,
    p50Curve: p50,
    p90Curve: p90,
    guardrailP50Curve: gP50,
    retirementIndex: retIdx,
    peakWealthP50: peakVal,
    peakAge: peakAge,
    endingWealthP50: p50.last,
    endingGuardrailP50: gP50.last,
  );
}
