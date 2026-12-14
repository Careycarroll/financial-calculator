import 'dart:math' as math;
import 'factor_engine.dart';
import 'portfolio_backtest_engine.dart';

String formatCompactDollar(double v) {
  final abs = v.abs();
  final sign = v < 0 ? '-' : '';
  if (abs >= 1e9) return '$sign\$${(abs / 1e9).toStringAsFixed(2)}B';
  if (abs >= 1e6) return '$sign\$${(abs / 1e6).toStringAsFixed(1)}M';
  if (abs >= 1e3) return '$sign\$${(abs / 1e3).toStringAsFixed(0)}k';
  return '$sign\$${abs.toStringAsFixed(0)}';
}

const List<double> historicalAnnualInflationRates = [
  0.0584, 0.0430, 0.0327, 0.0618, 0.1105, 0.0914, 0.0574, 0.0650, 0.0763, 0.1125,
  0.1355, 0.1033, 0.0613, 0.0321, 0.0430, 0.0355, 0.0190, 0.0366, 0.0408, 0.0483,
  0.0540, 0.0424, 0.0303, 0.0295, 0.0261, 0.0281, 0.0293, 0.0234, 0.0155, 0.0219,
  0.0338, 0.0283, 0.0159, 0.0227, 0.0268, 0.0339, 0.0323, 0.0285, 0.0384, -0.0036,
  0.0164, 0.0316, 0.0207, 0.0146, 0.0162, 0.0012, 0.0126, 0.0213, 0.0244, 0.0181,
  0.0123, 0.0470, 0.0800, 0.0412, 0.0289, 0.0265,
];

enum MonteCarloModel {
  singleYearBootstrap('Historical Bootstrap'),
  blockBootstrap('3Y Block Bootstrap'),
  parameterized('Parameterized Normal'),
  fatTailStudentT('Fat-Tail (Student-t, df=5)');

  final String label;
  const MonteCarloModel(this.label);
}

enum WithdrawalRule {
  fixed('Fixed (Inflation-Adj)'),
  guytonKlinger('Guyton-Klinger Guardrails');

  final String label;
  const WithdrawalRule(this.label);
}

enum SequenceRiskStress {
  none('None', 0),
  worst1('Worst 1 Year', 1),
  worst3('Worst 3 Years', 3),
  worst5('Worst 5 Years', 5);

  final String label;
  final int worstYearsCount;
  const SequenceRiskStress(this.label, this.worstYearsCount);
}

enum GoalCashflowType {
  contribution('Contribution (+)'),
  withdrawal('Withdrawal (-)');

  final String label;
  const GoalCashflowType(this.label);
}

class FinancialGoal {
  final String name;
  final GoalCashflowType type;
  final double annualAmount;
  final int startYear;
  final int endYear;
  final bool inflationAdjusted;

  const FinancialGoal({
    required this.name,
    required this.type,
    required this.annualAmount,
    required this.startYear,
    required this.endYear,
    this.inflationAdjusted = true,
  });
}

class AlmLiability {
  final String name;
  final double annualAmount;
  final int startYear;
  final int endYear;
  final bool inflationAdjusted;

  const AlmLiability({
    required this.name,
    required this.annualAmount,
    required this.startYear,
    required this.endYear,
    this.inflationAdjusted = true,
  });
}

class MonteCarloYearBand {
  final int year;
  final double p10;
  final double p25;
  final double p50;
  final double p75;
  final double p90;
  final double realP10;
  final double realP25;
  final double realP50;
  final double realP75;
  final double realP90;
  final double contributedNominal;
  final double contributedReal;
  final double fundedRatioP50;

  const MonteCarloYearBand({
    required this.year,
    required this.p10,
    required this.p25,
    required this.p50,
    required this.p75,
    required this.p90,
    required this.realP10,
    required this.realP25,
    required this.realP50,
    required this.realP75,
    required this.realP90,
    this.contributedNominal = 0.0,
    this.contributedReal = 0.0,
    this.fundedRatioP50 = 100.0,
  });
}

class McPercentileSummary {
  final int percentile;
  final double nominalCagr;
  final double realCagr;
  final double endNominal;
  final double endReal;
  final double maxDrawdown;
  final double safeWithdrawalRate;
  final double perpetualWithdrawalRate;

  const McPercentileSummary({
    required this.percentile,
    required this.nominalCagr,
    required this.realCagr,
    required this.endNominal,
    required this.endReal,
    required this.maxDrawdown,
    required this.safeWithdrawalRate,
    required this.perpetualWithdrawalRate,
  });
}

class MonteCarloResult {
  final List<MonteCarloYearBand> yearBands;
  final List<HistogramBin> terminalBins;
  final List<HistogramBin> cagrBins;
  final List<McPercentileSummary> percentileSummaries;
  final List<({int year, double survivalPct})> survivalByYear;
  final List<({int year, double p10, double p25, double p50, double p75, double p90})>
      expectedReturnByHorizon;
  final double successRatePct;
  final double medianFinalNominal;
  final double medianFinalReal;
  final double p10FinalReal;
  final double p90FinalReal;
  final double medianCagr;
  final double medianMaxDrawdown;
  final double finalFundedRatioP50;
  final double? medianDepletionYear;
  final double maxSwr90Pct;
  final double maxSwr95Pct;
  final int numSimulations;
  final int historicalSampleYears;

  const MonteCarloResult({
    required this.yearBands,
    required this.terminalBins,
    this.cagrBins = const [],
    this.percentileSummaries = const [],
    this.survivalByYear = const [],
    this.expectedReturnByHorizon = const [],
    required this.successRatePct,
    required this.medianFinalNominal,
    required this.medianFinalReal,
    required this.p10FinalReal,
    required this.p90FinalReal,
    required this.medianCagr,
    required this.medianMaxDrawdown,
    required this.finalFundedRatioP50,
    this.medianDepletionYear,
    this.maxSwr90Pct = 0.0,
    this.maxSwr95Pct = 0.0,
    required this.numSimulations,
    required this.historicalSampleYears,
  });
}

/// Computes blended annual total returns from active [funds] and [weightsPct].
List<double> computeBlendedAnnualReturns(
  List<FactorFund> funds,
  Map<String, double> weightsPct,
) {
  if (funds.isEmpty) return const [];
  final active = funds.where((f) => (weightsPct[f.ticker] ?? 0.0) > 0.0).toList();
  if (active.isEmpty) return const [];

  final totalW = active.fold<double>(0.0, (s, f) => s + (weightsPct[f.ticker] ?? 0.0));
  final normW = [for (final f in active) (weightsPct[f.ticker] ?? 0.0) / totalW];
  final maps = [
    for (final f in active) {for (final r in f.returns) r.date: r.ret},
  ];
  final commonDates = maps.first.keys
      .where((d) => maps.every((m) => m.containsKey(d)))
      .toList()
    ..sort();
  if (commonDates.length < 12) return const [];

  final byYear = <String, List<double>>{};
  for (final d in commonDates) {
    if (d.length < 4) continue;
    final yr = d.substring(0, 4);
    double mRet = 0.0;
    for (int i = 0; i < active.length; i++) {
      mRet += normW[i] * maps[i][d]!;
    }
    byYear.putIfAbsent(yr, () => []).add(mRet);
  }

  final years = byYear.keys.toList()..sort();
  final annuals = <double>[];
  for (final yr in years) {
    final months = byYear[yr]!;
    if (months.length < 6) continue;
    double comp = 1.0;
    for (final r in months) {
      comp *= (1.0 + r);
    }
    annuals.add(comp - 1.0);
  }
  return annuals;
}

double _percentile(List<double> sorted, double p) {
  if (sorted.isEmpty) return 0.0;
  final idx = ((p / 100.0) * (sorted.length - 1)).round().clamp(0, sorted.length - 1);
  return sorted[idx];
}

double _gaussian(math.Random rng) {
  var u = rng.nextDouble();
  var v = rng.nextDouble();
  if (u < 1e-12) u = 1e-12;
  if (v < 1e-12) v = 1e-12;
  return math.sqrt(-2.0 * math.log(u)) * math.cos(2.0 * math.pi * v);
}

/// Unit-variance Student-t variate (df = 5) for fat-tail crash modeling.
double _studentT5(math.Random rng) {
  const df = 5.0;
  final z = _gaussian(rng);
  double chi2 = 0.0;
  for (int i = 0; i < 5; i++) {
    final g = _gaussian(rng);
    chi2 += g * g;
  }
  final rawT = z / math.sqrt(math.max(1e-8, chi2 / df));
  // Normalize by sqrt(df / (df - 2)) so variance = 1.0
  return rawT / math.sqrt(df / (df - 2.0));
}

List<double> _applySequenceStress(
  List<double> path,
  int worstCount,
  int startYear,
) {
  if (worstCount <= 0 || startYear >= path.length) return path;
  final out = List<double>.from(path);
  final post = out.sublist(startYear);
  if (post.length <= worstCount) {
    post.sort();
    for (int i = 0; i < post.length; i++) {
      out[startYear + i] = post[i];
    }
    return out;
  }
  final indexed = [for (int i = 0; i < post.length; i++) (idx: i, ret: post[i])]
    ..sort((a, b) => a.ret.compareTo(b.ret));
  final worst = [for (int i = 0; i < worstCount; i++) indexed[i].ret];
  final rest = [for (int i = worstCount; i < indexed.length; i++) indexed[i].ret];
  final merged = [...worst, ...rest];
  for (int i = 0; i < merged.length; i++) {
    out[startYear + i] = merged[i];
  }
  return out;
}

/// Runs [numSimulations] forward portfolio paths with optional glide path,
/// sequence-of-returns stress, tax drag, inflation, goals, and ALM liabilities.
MonteCarloResult runMonteCarloSimulation({
  required double initialBalance,
  int horizonYears = 30,
  int numSimulations = 500,
  MonteCarloModel model = MonteCarloModel.blockBootstrap,
  List<double> historicalAnnualReturns = const [],
  double expectedAnnualReturn = 0.09,
  double annualVolatility = 0.15,
  bool useGlidePath = false,
  int yearsToRetire = 15,
  int glidePathYears = 10,
  double endStageReturn = 0.055,
  double endStageVol = 0.08,
  SequenceRiskStress sequenceStress = SequenceRiskStress.none,
  WithdrawalRule withdrawalRule = WithdrawalRule.fixed,
  double gkUpperTriggerPct = 20.0,
  double gkLowerTriggerPct = 20.0,
  double gkAdjustPct = 10.0,
  bool computeSwrTargets = true,
  bool useHistoricalInflation = false,
  double fixedInflationRate = 0.025,
  double taxDragRate = 0.0,
  List<FinancialGoal> goals = const [],
  List<AlmLiability> liabilities = const [],
  double liabilityDiscountRate = 0.04,
  int seed = 42,
}) {
  final rng = math.Random(seed);
  final hasHist = historicalAnnualReturns.length >= 3 &&
      model != MonteCarloModel.parameterized &&
      model != MonteCarloModel.fatTailStudentT;

  final nomByYear = List.generate(horizonYears + 1, (_) => <double>[]);
  final realByYear = List.generate(horizonYears + 1, (_) => <double>[]);
  final contribNomByYear = List.generate(horizonYears + 1, (_) => <double>[]);
  final contribRealByYear = List.generate(horizonYears + 1, (_) => <double>[]);
  final fundedByYear = List.generate(horizonYears + 1, (_) => <double>[]);
  final maxDds = <double>[];
  final cagrs = <double>[];
  final nomCagrs = <double>[];
  final realReturnPaths = <List<double>>[];
  final depletionYears = <int>[];
  int successCount = 0;

  double remainingLiabPv(int fromYear, double cumInfl) {
    if (liabilities.isEmpty) return 0.0;
    double pv = 0.0;
    for (int yr = fromYear; yr <= horizonYears; yr++) {
      final disc = math.pow(1.0 + liabilityDiscountRate, yr - fromYear + 1).toDouble();
      for (final l in liabilities) {
        if (yr >= l.startYear && yr <= l.endYear) {
          final amt = l.inflationAdjusted
              ? l.annualAmount * cumInfl * math.pow(1.0 + fixedInflationRate, yr - fromYear)
              : l.annualAmount;
          pv += amt / disc;
        }
      }
    }
    return pv;
  }

  for (int s = 0; s < numSimulations; s++) {
    // 1. Sample base annual return path
    final rawPath = <double>[];
    if (hasHist) {
      final nH = historicalAnnualReturns.length;
      if (model == MonteCarloModel.blockBootstrap && nH > 3) {
        while (rawPath.length < horizonYears) {
          final start = rng.nextInt(nH - 2);
          for (int b = 0; b < 3 && rawPath.length < horizonYears; b++) {
            rawPath.add(historicalAnnualReturns[start + b]);
          }
        }
      } else {
        for (int y = 0; y < horizonYears; y++) {
          rawPath.add(historicalAnnualReturns[rng.nextInt(nH)]);
        }
      }
    } else if (model == MonteCarloModel.fatTailStudentT) {
      for (int y = 0; y < horizonYears; y++) {
        rawPath.add(expectedAnnualReturn + annualVolatility * _studentT5(rng));
      }
    } else {
      for (int y = 0; y < horizonYears; y++) {
        rawPath.add(expectedAnnualReturn + annualVolatility * _gaussian(rng));
      }
    }

    // Apply glide path blend if multi-stage enabled
    final path = List<double>.generate(horizonYears, (y) {
      if (!useGlidePath) return rawPath[y];
      double endWeight = 0.0;
      if (glidePathYears <= 0) {
        endWeight = y >= yearsToRetire ? 1.0 : 0.0;
      } else if (y >= yearsToRetire) {
        endWeight = 1.0;
      } else if (y >= yearsToRetire - glidePathYears) {
        endWeight = (y - (yearsToRetire - glidePathYears)) / glidePathYears;
      }
      final endRetSample = endStageReturn + endStageVol * _gaussian(rng);
      return (1.0 - endWeight) * rawPath[y] + endWeight * endRetSample;
    });

    final stressedPath = _applySequenceStress(
      path,
      sequenceStress.worstYearsCount,
      useGlidePath ? yearsToRetire.clamp(0, horizonYears) : 0,
    );

    double bal = initialBalance;
    double cumContribNom = initialBalance;
    double cumContribReal = initialBalance;
    double cumInfl = 1.0;
    double peak = initialBalance;
    double maxDd = 0.0;
    final pathRealRets = <double>[];
    int? depletedAtYear;

    // Track Guyton-Klinger dynamic spending multiplier
    double gkMult = 1.0;
    double? initialDrawRate;
    double priorReturn = 0.0;

    nomByYear[0].add(bal);
    realByYear[0].add(bal);
    contribNomByYear[0].add(cumContribNom);
    contribRealByYear[0].add(cumContribReal);
    final initPv = remainingLiabPv(1, 1.0);
    fundedByYear[0].add(initPv > 0 ? (bal / initPv) * 100.0 : 100.0);

    for (int y = 1; y <= horizonYears; y++) {
      final infl = useHistoricalInflation
          ? historicalAnnualInflationRates[
              rng.nextInt(historicalAnnualInflationRates.length)]
          : fixedInflationRate;
      cumInfl *= (1.0 + infl);

      // Evaluate net cashflows for year y
      double netContrib = 0.0;
      double baseDraw = 0.0;
      for (final g in goals) {
        if (y >= g.startYear && y <= g.endYear) {
          final amt = g.inflationAdjusted ? g.annualAmount * cumInfl : g.annualAmount;
          if (g.type == GoalCashflowType.contribution) {
            netContrib += amt;
          } else {
            baseDraw += amt;
          }
        }
      }
      for (final l in liabilities) {
        if (y >= l.startYear && y <= l.endYear) {
          final amt = l.inflationAdjusted ? l.annualAmount * cumInfl : l.annualAmount;
          baseDraw += amt;
        }
      }

      if (withdrawalRule == WithdrawalRule.guytonKlinger && baseDraw > 0 && bal > 0) {
        initialDrawRate ??= baseDraw / bal;
        if (priorReturn < 0) {
          gkMult /= (1.0 + infl); // Skip COLA in down year
        }
        final currentRate = (baseDraw * gkMult) / bal;
        if (currentRate > initialDrawRate * (1.0 + gkUpperTriggerPct / 100.0)) {
          gkMult *= (1.0 - gkAdjustPct / 100.0);
        } else if (currentRate < initialDrawRate * (1.0 - gkLowerTriggerPct / 100.0)) {
          gkMult *= (1.0 + gkAdjustPct / 100.0);
        }
      }

      final netCf = netContrib - baseDraw * gkMult;

      bal = math.max(0.0, bal + netCf);
      cumContribNom += netCf;
      cumContribReal += (cumInfl > 0 ? netCf / cumInfl : netCf);
      if (bal > 0) {
        final grossR = stressedPath[y - 1];
        priorReturn = grossR;
        final netR = grossR > 0 ? grossR * (1.0 - taxDragRate) : grossR;
        bal = math.max(0.0, bal * (1.0 + netR));
        pathRealRets.add(((1.0 + netR) / (1.0 + infl)) - 1.0);
      } else {
        depletedAtYear ??= y;
        priorReturn = 0.0;
        pathRealRets.add(0.0);
      }

      final realBal = cumInfl > 0 ? bal / cumInfl : bal;
      nomByYear[y].add(bal);
      realByYear[y].add(realBal);
      contribNomByYear[y].add(cumContribNom);
      contribRealByYear[y].add(cumContribReal);

      final remPv = remainingLiabPv(y + 1, cumInfl);
      fundedByYear[y].add(remPv > 0 ? (bal / remPv) * 100.0 : 100.0);

      if (realBal > peak) peak = realBal;
      if (peak > 0) {
        maxDd = math.min(maxDd, (realBal - peak) / peak);
      }
    }

    if (bal > 0) {
      successCount++;
    } else if (depletedAtYear != null) {
      depletionYears.add(depletedAtYear);
    }
    maxDds.add(maxDd);
    realReturnPaths.add(pathRealRets);
    final realEnd = realByYear[horizonYears].last;
    final cagr = initialBalance > 0 && realEnd > 0
        ? math.pow(realEnd / initialBalance, 1.0 / horizonYears).toDouble() - 1.0
        : -1.0;
    final nomEnd = nomByYear[horizonYears].last;
    final nCagr = initialBalance > 0 && nomEnd > 0
        ? math.pow(nomEnd / initialBalance, 1.0 / horizonYears).toDouble() - 1.0
        : -1.0;
    cagrs.add(cagr);
    nomCagrs.add(nCagr);
  }

  final bands = <MonteCarloYearBand>[];
  for (int y = 0; y <= horizonYears; y++) {
    final ns = nomByYear[y]..sort();
    final rs = realByYear[y]..sort();
    final cns = contribNomByYear[y]..sort();
    final crs = contribRealByYear[y]..sort();
    final fs = fundedByYear[y]..sort();
    bands.add(MonteCarloYearBand(
      year: y,
      p10: _percentile(ns, 10),
      p25: _percentile(ns, 25),
      p50: _percentile(ns, 50),
      p75: _percentile(ns, 75),
      p90: _percentile(ns, 90),
      realP10: _percentile(rs, 10),
      realP25: _percentile(rs, 25),
      realP50: _percentile(rs, 50),
      realP75: _percentile(rs, 75),
      realP90: _percentile(rs, 90),
      contributedNominal: _percentile(cns, 50),
      contributedReal: _percentile(crs, 50),
      fundedRatioP50: _percentile(fs, 50),
    ));
  }

  final finalReal = List<double>.from(realByYear[horizonYears])..sort();
  final finalNom = List<double>.from(nomByYear[horizonYears])..sort();
  final sortedNomCagrs = List<double>.from(nomCagrs)..sort();
  final sortedDds = List<double>.from(maxDds)..sort();
  final sortedCagrs = List<double>.from(cagrs)..sort();

  // Terminal wealth histogram (10 bins capped at P95 to avoid outlier stretch)
  final histBins = <HistogramBin>[];
  final loW = finalReal.first;
  final hiW = math.max(loW + 1000.0, _percentile(finalReal, 95));
  const binCount = 10;
  final binW = (hiW - loW) / binCount;
  final counts = List<int>.filled(binCount, 0);
  for (final v in finalReal) {
    final idx = ((v - loW) / binW).floor().clamp(0, binCount - 1);
    counts[idx]++;
  }
  for (int b = 0; b < binCount; b++) {
    final lo = loW + b * binW;
    histBins.add(HistogramBin(
      label: formatCompactDollar(lo),
      count: counts[b],
      midpointPct: lo / 1000.0,
    ));
  }

  // Annualized Real Return (CAGR) Histogram
  final validCagrs = sortedCagrs.where((c) => c > -0.99).toList();
  final cagrBins = <HistogramBin>[];
  if (validCagrs.isNotEmpty) {
    final loC = validCagrs.first * 100.0;
    final hiC = math.max(loC + 2.0, validCagrs.last * 100.0);
    final bwC = (hiC - loC) / binCount;
    final cCounts = List<int>.filled(binCount, 0);
    for (final c in validCagrs) {
      final idx = (((c * 100.0) - loC) / bwC).floor().clamp(0, binCount - 1);
      cCounts[idx]++;
    }
    for (int b = 0; b < binCount; b++) {
      final lo = loC + b * bwC;
      cagrBins.add(HistogramBin(
        label: '${lo.toStringAsFixed(1)}%',
        count: cCounts[b],
        midpointPct: lo + 0.5 * bwC,
      ));
    }
  }

  // Safe Withdrawal Rate (SWR) & Perpetual Withdrawal Rate (PWR) per percentile
  double calcSwr(double realR, {required bool perpetual}) {
    if (horizonYears <= 0) return 0.0;
    if (perpetual) return math.max(0.0, realR);
    if (realR.abs() < 1e-5) return 1.0 / horizonYears;
    final factor = math.pow(1.0 + realR, -horizonYears).toDouble();
    return math.max(0.0, realR / math.max(1e-6, 1.0 - factor));
  }

  final percentileSummaries = <McPercentileSummary>[
    for (final p in [10, 25, 50, 75, 90])
      (() {
        final rCagr = _percentile(sortedCagrs, p.toDouble());
        final nCagr = _percentile(sortedNomCagrs, p.toDouble());
        return McPercentileSummary(
          percentile: p,
          nominalCagr: nCagr,
          realCagr: rCagr,
          endNominal: _percentile(finalNom, p.toDouble()),
          endReal: _percentile(finalReal, p.toDouble()),
          maxDrawdown: _percentile(sortedDds, p.toDouble()),
          safeWithdrawalRate: calcSwr(rCagr, perpetual: false),
          perpetualWithdrawalRate: calcSwr(rCagr, perpetual: true),
        );
      })(),
  ];

  // Survival Probabilities by Year
  final survivalByYear = <({int year, double survivalPct})>[
    for (int y = 0; y <= horizonYears; y++)
      if (y > 0 && (y % 5 == 0 || y == horizonYears))
        (
          year: y,
          survivalPct:
              (realByYear[y].where((v) => v > 0).length / numSimulations) * 100.0,
        ),
  ];

  // Expected Annual Return by Horizon (1, 3, 5, 10, 15, 20, 25, 30)
  final expectedReturnByHorizon =
      <({int year, double p10, double p25, double p50, double p75, double p90})>[];
  for (final h in [1, 3, 5, 10, 15, 20, 25, 30]) {
    if (h > horizonYears) continue;
    final hCagrs = <double>[];
    for (final path in realReturnPaths) {
      double comp = 1.0;
      for (int y = 0; y < h; y++) {
        comp *= (1.0 + path[y]);
      }
      hCagrs.add(math.pow(math.max(1e-9, comp), 1.0 / h).toDouble() - 1.0);
    }
    hCagrs.sort();
    expectedReturnByHorizon.add((
      year: h,
      p10: _percentile(hCagrs, 10),
      p25: _percentile(hCagrs, 25),
      p50: _percentile(hCagrs, 50),
      p75: _percentile(hCagrs, 75),
      p90: _percentile(hCagrs, 90),
    ));
  }

  double? medianDepletionYear;
  if (depletionYears.isNotEmpty) {
    depletionYears.sort();
    medianDepletionYear = depletionYears[depletionYears.length ~/ 2].toDouble();
  }

  double solveSwrForTarget(double targetSuccessPct) {
    if (!computeSwrTargets || initialBalance <= 0) return 0.0;
    double lo = 0.005;
    double hi = 0.20;
    for (int iter = 0; iter < 12; iter++) {
      final mid = 0.5 * (lo + hi);
      final testRes = runMonteCarloSimulation(
        initialBalance: initialBalance,
        horizonYears: horizonYears,
        numSimulations: 350,
        model: model,
        historicalAnnualReturns: historicalAnnualReturns,
        expectedAnnualReturn: expectedAnnualReturn,
        annualVolatility: annualVolatility,
        useGlidePath: useGlidePath,
        yearsToRetire: yearsToRetire,
        glidePathYears: glidePathYears,
        endStageReturn: endStageReturn,
        endStageVol: endStageVol,
        sequenceStress: sequenceStress,
        withdrawalRule: withdrawalRule,
        gkUpperTriggerPct: gkUpperTriggerPct,
        gkLowerTriggerPct: gkLowerTriggerPct,
        gkAdjustPct: gkAdjustPct,
        computeSwrTargets: false,
        useHistoricalInflation: useHistoricalInflation,
        fixedInflationRate: fixedInflationRate,
        taxDragRate: taxDragRate,
        goals: [
          FinancialGoal(
            name: 'SWR Test',
            type: GoalCashflowType.withdrawal,
            annualAmount: initialBalance * mid,
            startYear: 1,
            endYear: horizonYears,
          ),
        ],
        seed: seed,
      );
      if (testRes.successRatePct >= targetSuccessPct) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return 0.5 * (lo + hi);
  }

  final swr90 = solveSwrForTarget(90.0);
  final swr95 = solveSwrForTarget(95.0);

  return MonteCarloResult(
    yearBands: bands,
    terminalBins: histBins,
    cagrBins: cagrBins,
    percentileSummaries: percentileSummaries,
    survivalByYear: survivalByYear,
    expectedReturnByHorizon: expectedReturnByHorizon,
    successRatePct: (successCount / numSimulations) * 100.0,
    medianFinalNominal: _percentile(finalNom, 50),
    medianFinalReal: _percentile(finalReal, 50),
    p10FinalReal: _percentile(finalReal, 10),
    p90FinalReal: _percentile(finalReal, 90),
    medianCagr: _percentile(sortedCagrs, 50),
    medianMaxDrawdown: _percentile(sortedDds, 50),
    finalFundedRatioP50: bands.last.fundedRatioP50,
    medianDepletionYear: medianDepletionYear,
    maxSwr90Pct: swr90,
    maxSwr95Pct: swr95,
    numSimulations: numSimulations,
    historicalSampleYears: hasHist ? historicalAnnualReturns.length : 0,
  );
}
