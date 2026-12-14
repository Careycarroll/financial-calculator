import 'dart:math' as math;

const List<double> keyRateTenors = [0.5, 1, 2, 3, 5, 7, 10, 20, 30];

enum BondTaxTreatment {
  treasury('US Treasury (State-Exempt)'),
  corporate('Corporate (Fed + State)'),
  muniInState('In-State Muni (Fed + State Free)');

  final String label;
  const BondTaxTreatment(this.label);
}

enum LadderPreset {
  single('Single Bond'),
  ladder1_5_10('1-5-10Y Treasury Ladder'),
  barbell2_30('2Y-30Y Barbell');

  final String label;
  const LadderPreset(this.label);
}

class TaxEquivalentSummary {
  final double benchmarkTreasuryYield;
  final double creditSpreadBps;
  final double effectiveTaxRate;
  final double afterTaxYield;
  final double corpEquivalentYield;

  const TaxEquivalentSummary({
    required this.benchmarkTreasuryYield,
    required this.creditSpreadBps,
    required this.effectiveTaxRate,
    required this.afterTaxYield,
    required this.corpEquivalentYield,
  });
}

class HorizonAttributionResult {
  final double holdingYears;
  final double couponIncome;
  final double reinvestmentIncome;
  final double exitPrice;
  final double capitalGain;
  final double totalDollarReturn;
  final double annualizedReturn;

  const HorizonAttributionResult({
    required this.holdingYears,
    required this.couponIncome,
    required this.reinvestmentIncome,
    required this.exitPrice,
    required this.capitalGain,
    required this.totalDollarReturn,
    required this.annualizedReturn,
  });
}

class LadderPortfolioSummary {
  final String label;
  final double weightedYtm;
  final double weightedModDuration;
  final double weightedConvexity;
  final double totalDv01;
  final double immunizationTargetYears;

  const LadderPortfolioSummary({
    required this.label,
    required this.weightedYtm,
    required this.weightedModDuration,
    required this.weightedConvexity,
    required this.totalDv01,
    required this.immunizationTargetYears,
  });

  double get durationGap => weightedModDuration - immunizationTargetYears;
}

enum CouponFrequency {
  annual('Annual', 1),
  semiAnnual('Semi-Annual', 2),
  quarterly('Quarterly', 4);

  final String label;
  final int periodsPerYear;
  const CouponFrequency(this.label, this.periodsPerYear);
}

enum YieldCurvePreset {
  normal('Normal (Upward)'),
  inverted('Inverted'),
  flat('Flat (4.25%)'),
  steep('Steep');

  final String label;
  const YieldCurvePreset(this.label);
}

class BondCashFlow {
  final int period;
  final double timeYears;
  final double coupon;
  final double principal;
  final double totalCashFlow;
  final double presentValue;

  const BondCashFlow({
    required this.period,
    required this.timeYears,
    required this.coupon,
    required this.principal,
    required this.totalCashFlow,
    required this.presentValue,
  });
}

class YieldShockRow {
  final int shiftBps;
  final double exactPrice;
  final double approxPrice;
  final double exactChangePct;
  final double approxChangePct;

  const YieldShockRow({
    required this.shiftBps,
    required this.exactPrice,
    required this.approxPrice,
    required this.exactChangePct,
    required this.approxChangePct,
  });
}

class CurvePoint {
  final int tenor;
  final double parYield;
  final double spotRate;
  final double forwardRate1Y;
  final double discountFactor;

  const CurvePoint({
    required this.tenor,
    required this.parYield,
    required this.spotRate,
    required this.forwardRate1Y,
    required this.discountFactor,
  });
}

class KeyRateDurationPoint {
  final double tenor;
  final double krd;
  final double dv01;

  const KeyRateDurationPoint({
    required this.tenor,
    required this.krd,
    required this.dv01,
  });
}

class CurveScenarioRow {
  final String name;
  final double priceChangePct;
  final double dollarPnl;

  const CurveScenarioRow({
    required this.name,
    required this.priceChangePct,
    required this.dollarPnl,
  });
}

class FixedIncomeResult {
  final double price;
  final double ytm;
  final double macaulayDuration;
  final double modifiedDuration;
  final double dv01;
  final double convexity;
  final double inflationRate;
  final double realYtm;
  final double totalCoupons;
  final double totalNominalProceeds;
  final double totalRealProceeds;
  final List<BondCashFlow> cashFlows;
  final List<YieldShockRow> yieldShocks;
  final List<CurvePoint> curvePoints;
  final List<KeyRateDurationPoint> krdProfile;
  final List<CurveScenarioRow> curveScenarios;
  final TaxEquivalentSummary? taxSummary;
  final HorizonAttributionResult? horizonResult;
  final LadderPortfolioSummary? ladderSummary;

  const FixedIncomeResult({
    required this.price,
    required this.ytm,
    required this.macaulayDuration,
    required this.modifiedDuration,
    required this.dv01,
    required this.convexity,
    this.inflationRate = 0.025,
    this.realYtm = 0.0,
    this.totalCoupons = 0.0,
    this.totalNominalProceeds = 0.0,
    this.totalRealProceeds = 0.0,
    required this.cashFlows,
    required this.yieldShocks,
    required this.curvePoints,
    required this.krdProfile,
    required this.curveScenarios,
    this.taxSummary,
    this.horizonResult,
    this.ladderSummary,
  });
}

double calculateBondPrice({
  required double faceValue,
  required double couponRate,
  required double ytm,
  required double maturityYears,
  int frequency = 2,
}) {
  final m = math.max(1, frequency);
  final n = math.max(1, (maturityYears * m).round());
  final coupon = (faceValue * couponRate) / m;
  final r = ytm / m;
  double pv = 0.0;
  for (int i = 1; i <= n; i++) {
    final cf = i == n ? coupon + faceValue : coupon;
    pv += cf / math.pow(1.0 + r, i);
  }
  return pv;
}

double solveYtmFromPrice({
  required double targetPrice,
  required double faceValue,
  required double couponRate,
  required double maturityYears,
  int frequency = 2,
}) {
  double lo = -0.02;
  double hi = 0.40;
  for (int iter = 0; iter < 60; iter++) {
    final mid = 0.5 * (lo + hi);
    final p = calculateBondPrice(
      faceValue: faceValue,
      couponRate: couponRate,
      ytm: mid,
      maturityYears: maturityYears,
      frequency: frequency,
    );
    if (p > targetPrice) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  return 0.5 * (lo + hi);
}

List<({double tenor, double parYield})> presetParCurve(YieldCurvePreset preset) {
  switch (preset) {
    case YieldCurvePreset.normal:
      return const [
        (tenor: 0.5, parYield: 0.039),
        (tenor: 1.0, parYield: 0.040),
        (tenor: 2.0, parYield: 0.0415),
        (tenor: 3.0, parYield: 0.0422),
        (tenor: 5.0, parYield: 0.0435),
        (tenor: 7.0, parYield: 0.0448),
        (tenor: 10.0, parYield: 0.0462),
        (tenor: 20.0, parYield: 0.0485),
        (tenor: 30.0, parYield: 0.0495),
      ];
    case YieldCurvePreset.inverted:
      return const [
        (tenor: 0.5, parYield: 0.0525),
        (tenor: 1.0, parYield: 0.0505),
        (tenor: 2.0, parYield: 0.0465),
        (tenor: 3.0, parYield: 0.0440),
        (tenor: 5.0, parYield: 0.0415),
        (tenor: 7.0, parYield: 0.0408),
        (tenor: 10.0, parYield: 0.0402),
        (tenor: 20.0, parYield: 0.0412),
        (tenor: 30.0, parYield: 0.0415),
      ];
    case YieldCurvePreset.flat:
      return const [
        (tenor: 0.5, parYield: 0.0425),
        (tenor: 1.0, parYield: 0.0425),
        (tenor: 2.0, parYield: 0.0425),
        (tenor: 5.0, parYield: 0.0425),
        (tenor: 10.0, parYield: 0.0425),
        (tenor: 20.0, parYield: 0.0425),
        (tenor: 30.0, parYield: 0.0425),
      ];
    case YieldCurvePreset.steep:
      return const [
        (tenor: 0.5, parYield: 0.0260),
        (tenor: 1.0, parYield: 0.0290),
        (tenor: 2.0, parYield: 0.0335),
        (tenor: 5.0, parYield: 0.0410),
        (tenor: 10.0, parYield: 0.0485),
        (tenor: 20.0, parYield: 0.0535),
        (tenor: 30.0, parYield: 0.0560),
      ];
  }
}

double interpolateParYield(
  List<({double tenor, double parYield})> curve,
  double targetTenor,
) {
  if (curve.isEmpty) return 0.04;
  if (targetTenor <= curve.first.tenor) return curve.first.parYield;
  if (targetTenor >= curve.last.tenor) return curve.last.parYield;
  for (int i = 0; i < curve.length - 1; i++) {
    final a = curve[i];
    final b = curve[i + 1];
    if (targetTenor >= a.tenor && targetTenor <= b.tenor) {
      final frac = (targetTenor - a.tenor) / (b.tenor - a.tenor);
      return a.parYield + frac * (b.parYield - a.parYield);
    }
  }
  return curve.last.parYield;
}

List<CurvePoint> buildTermStructure(
  List<({double tenor, double parYield})> parCurve, {
  int frequency = 2,
  int maxTenor = 30,
}) {
  final m = math.max(1, frequency);
  final step = 1.0 / m;
  final minTenor = 0.5;
  final totalSteps = ((maxTenor - minTenor) / step).round();
  final spotMap = <String, double>{};
  final rawSpots = <({int tenor, double parYield, double spotRate, double df})>[];

  for (int s = 0; s <= totalSteps; s++) {
    final tenor = minTenor + s * step;
    final parY = interpolateParYield(parCurve, tenor);
    final n = (tenor * m).round();
    const par = 100.0;
    final c = (par * parY) / m;

    double spot;
    if (n <= 1) {
      spot = parY;
    } else {
      double pvCoupons = 0.0;
      for (int i = 1; i < n; i++) {
        final pastT = (i / m).toStringAsFixed(4);
        final pastSpot = spotMap[pastT] ?? parY;
        pvCoupons += c * math.pow(1.0 + pastSpot / m, -i);
      }
      final denom = par - pvCoupons;
      if (denom > 1e-6) {
        final periodic = math.pow((par + c) / denom, 1.0 / n) - 1.0;
        spot = periodic * m;
      } else {
        spot = parY;
      }
    }
    spotMap[tenor.toStringAsFixed(4)] = spot;

    if ((tenor - tenor.round()).abs() < 1e-4) {
      final intT = tenor.round();
      final df = math.pow(1.0 + spot / m, -intT * m).toDouble();
      rawSpots.add((tenor: intT, parYield: parY, spotRate: spot, df: df));
    }
  }

  final out = <CurvePoint>[];
  for (int i = 0; i < rawSpots.length; i++) {
    final cur = rawSpots[i];
    double fwd = cur.spotRate;
    if (i > 0) {
      final prev = rawSpots[i - 1];
      final dt = cur.tenor - prev.tenor;
      final ratio = math.pow(1.0 + cur.spotRate, cur.tenor) /
          math.pow(1.0 + prev.spotRate, prev.tenor);
      fwd = math.pow(math.max(1e-4, ratio), 1.0 / dt).toDouble() - 1.0;
    }
    out.add(CurvePoint(
      tenor: cur.tenor,
      parYield: cur.parYield,
      spotRate: cur.spotRate,
      forwardRate1Y: fwd,
      discountFactor: cur.df,
    ));
  }
  return out;
}

double _triangularWeight(double t, int keyIdx, List<double> tenors) {
  final k = tenors[keyIdx];
  if (keyIdx == 0 && t <= k) return 1.0;
  if (keyIdx == tenors.length - 1 && t >= k) return 1.0;
  if (t == k) return 1.0;
  if (keyIdx > 0 && t > tenors[keyIdx - 1] && t < k) {
    return (t - tenors[keyIdx - 1]) / (k - tenors[keyIdx - 1]);
  }
  if (keyIdx < tenors.length - 1 && t > k && t < tenors[keyIdx + 1]) {
    return (tenors[keyIdx + 1] - t) / (tenors[keyIdx + 1] - k);
  }
  return 0.0;
}

/// Evaluates full Fixed Income pricing, duration, convexity, yield shocks,
/// spot/forward term structure, and Key Rate Durations.
FixedIncomeResult analyzeFixedIncomeBond({
  double faceValue = 1000.0,
  double couponRate = 0.045,
  double ytm = 0.048,
  double maturityYears = 10.0,
  double inflationRate = 0.025,
  BondTaxTreatment taxTreatment = BondTaxTreatment.treasury,
  double fedTaxRate = 0.24,
  double stateTaxRate = 0.05,
  double holdingYears = 5.0,
  double reinvestmentRate = 0.04,
  double exitYield = 0.045,
  LadderPreset ladderPreset = LadderPreset.single,
  double immunizationHorizonYears = 7.0,
  CouponFrequency frequency = CouponFrequency.semiAnnual,
  YieldCurvePreset curvePreset = YieldCurvePreset.normal,
}) {
  final m = frequency.periodsPerYear;
  final n = math.max(1, (maturityYears * m).round());
  final coupon = (faceValue * couponRate) / m;
  final r = ytm / m;

  final cashFlows = <BondCashFlow>[];
  double price = 0.0;
  double weightedTimePv = 0.0;
  double convSum = 0.0;
  double totalCoupons = 0.0;
  double totalNominal = 0.0;
  double totalReal = 0.0;

  for (int i = 1; i <= n; i++) {
    final t = i / m;
    final pmtPrincipal = i == n ? faceValue : 0.0;
    final total = coupon + pmtPrincipal;
    final pv = total / math.pow(1.0 + r, i);
    price += pv;
    weightedTimePv += t * pv;
    convSum += pv * i * (i + 1);
    totalCoupons += coupon;
    totalNominal += total;
    totalReal += total / math.pow(1.0 + inflationRate, t);
    cashFlows.add(BondCashFlow(
      period: i,
      timeYears: t,
      coupon: coupon,
      principal: pmtPrincipal,
      totalCashFlow: total,
      presentValue: pv,
    ));
  }

  final macDur = price > 0 ? weightedTimePv / price : 0.0;
  final modDur = macDur / (1.0 + r);
  final dv01 = price * modDur * 0.0001;
  final convexity = price > 0
      ? convSum / (price * m * m * math.pow(1.0 + r, 2))
      : 0.0;

  // Yield shock table (-200 to +200 bps)
  const shocks = [-200, -100, -50, 0, 50, 100, 200];
  final yieldShocks = <YieldShockRow>[];
  for (final bps in shocks) {
    final dy = bps / 10000.0;
    final exactP = calculateBondPrice(
      faceValue: faceValue,
      couponRate: couponRate,
      ytm: ytm + dy,
      maturityYears: maturityYears,
      frequency: m,
    );
    final approxPct = (-modDur * dy) + (0.5 * convexity * dy * dy);
    final approxP = price * (1.0 + approxPct);
    yieldShocks.add(YieldShockRow(
      shiftBps: bps,
      exactPrice: exactP,
      approxPrice: approxP,
      exactChangePct: price > 0 ? (exactP - price) / price : 0.0,
      approxChangePct: approxPct,
    ));
  }

  final parCurve = presetParCurve(curvePreset);
  final curvePoints = buildTermStructure(parCurve, frequency: m, maxTenor: 30);

  // Key Rate Durations (1bp shift at each key tenor via triangular weights)
  const eps = 0.0001;
  final krdProfile = <KeyRateDurationPoint>[];
  for (int kIdx = 0; kIdx < keyRateTenors.length; kIdx++) {
    double pUp = 0.0;
    double pDn = 0.0;
    for (final cf in cashFlows) {
      final w = _triangularWeight(cf.timeYears, kIdx, keyRateTenors);
      final rUp = (ytm + eps * w) / m;
      final rDn = (ytm - eps * w) / m;
      pUp += cf.totalCashFlow / math.pow(1.0 + rUp, cf.period);
      pDn += cf.totalCashFlow / math.pow(1.0 + rDn, cf.period);
    }
    final krd = price > 0 ? (pDn - pUp) / (2.0 * price * eps) : 0.0;
    krdProfile.add(KeyRateDurationPoint(
      tenor: keyRateTenors[kIdx],
      krd: krd,
      dv01: price * krd * 0.0001,
    ));
  }

  // Non-parallel curve scenario shocks (in bps at each key tenor)
  final scenariosDef = <String, List<double>>{
    'Parallel +100 bps': [for (final _ in keyRateTenors) 100.0],
    'Parallel -100 bps': [for (final _ in keyRateTenors) -100.0],
    'Bull Steepener (2Y -75, 10Y -25)': [-75, -75, -75, -60, -45, -35, -25, -15, -10],
    'Bear Flattener (2Y +75, 10Y +20)': [75, 75, 75, 60, 45, 30, 20, 10, 5],
  };
  final curveScenarios = <CurveScenarioRow>[];
  for (final e in scenariosDef.entries) {
    double pct = 0.0;
    for (int i = 0; i < krdProfile.length; i++) {
      pct += -krdProfile[i].krd * (e.value[i] / 10000.0);
    }
    curveScenarios.add(CurveScenarioRow(
      name: e.key,
      priceChangePct: pct,
      dollarPnl: price * pct,
    ));
  }

  final realYtm = ((1.0 + ytm) / math.max(1e-4, 1.0 + inflationRate)) - 1.0;

  // Credit Spread & Tax-Equivalent Yield
  final benchYield = interpolateParYield(parCurve, maturityYears);
  final spreadBps = (ytm - benchYield) * 10000.0;
  final effTax = switch (taxTreatment) {
    BondTaxTreatment.corporate => (fedTaxRate + stateTaxRate).clamp(0.0, 0.65),
    BondTaxTreatment.treasury => fedTaxRate.clamp(0.0, 0.55),
    BondTaxTreatment.muniInState => 0.0,
  };
  final afterTaxY = ytm * (1.0 - effTax);
  final fullTax = (fedTaxRate + stateTaxRate).clamp(0.0, 0.65);
  final corpEqY = fullTax < 0.99 ? afterTaxY / (1.0 - fullTax) : afterTaxY;
  final taxSummary = TaxEquivalentSummary(
    benchmarkTreasuryYield: benchYield,
    creditSpreadBps: spreadBps,
    effectiveTaxRate: effTax,
    afterTaxYield: afterTaxY,
    corpEquivalentYield: corpEqY,
  );

  // Horizon Total Return & Reinvestment Attribution
  final effHold = holdingYears.clamp(0.5, maturityYears);
  final holdPeriods = math.max(1, (effHold * m).round());
  double fvCoupons = 0.0;
  double rawCoupons = 0.0;
  final rReinv = reinvestmentRate / m;
  for (int i = 1; i <= holdPeriods; i++) {
    rawCoupons += coupon;
    fvCoupons += coupon * math.pow(1.0 + rReinv, holdPeriods - i);
  }
  final reinvIncome = fvCoupons - rawCoupons;
  final remYears = math.max(0.0, maturityYears - effHold);
  final exitP = remYears <= 1e-4
      ? faceValue
      : calculateBondPrice(
          faceValue: faceValue,
          couponRate: couponRate,
          ytm: exitYield,
          maturityYears: remYears,
          frequency: m,
        );
  final capGain = exitP - price;
  final totDollarRet = fvCoupons + capGain;
  final annHorizonRet = price > 0 && (price + totDollarRet) > 0
      ? math.pow((price + totDollarRet) / price, 1.0 / effHold).toDouble() - 1.0
      : 0.0;
  final horizonResult = HorizonAttributionResult(
    holdingYears: effHold,
    couponIncome: rawCoupons,
    reinvestmentIncome: reinvIncome,
    exitPrice: exitP,
    capitalGain: capGain,
    totalDollarReturn: totDollarRet,
    annualizedReturn: annHorizonRet,
  );

  // Ladder / Barbell Portfolio Summary
  LadderPortfolioSummary? ladderSummary;
  if (ladderPreset != LadderPreset.single) {
    final legs = ladderPreset == LadderPreset.ladder1_5_10
        ? [
            (mat: 1.0, w: 1.0 / 3.0),
            (mat: 5.0, w: 1.0 / 3.0),
            (mat: 10.0, w: 1.0 / 3.0),
          ]
        : [
            (mat: 2.0, w: 0.5),
            (mat: 30.0, w: 0.5),
          ];
    double wYtm = 0.0, wDur = 0.0, wConv = 0.0, totDv01 = 0.0;
    for (final leg in legs) {
      final legY = interpolateParYield(parCurve, leg.mat);
      final legRes = analyzeFixedIncomeBond(
        faceValue: faceValue * leg.w,
        couponRate: legY,
        ytm: legY,
        maturityYears: leg.mat,
        inflationRate: inflationRate,
        frequency: frequency,
        curvePreset: curvePreset,
      );
      wYtm += leg.w * legY;
      wDur += leg.w * legRes.modifiedDuration;
      wConv += leg.w * legRes.convexity;
      totDv01 += legRes.dv01;
    }
    ladderSummary = LadderPortfolioSummary(
      label: ladderPreset.label,
      weightedYtm: wYtm,
      weightedModDuration: wDur,
      weightedConvexity: wConv,
      totalDv01: totDv01,
      immunizationTargetYears: immunizationHorizonYears,
    );
  }

  return FixedIncomeResult(
    price: price,
    ytm: ytm,
    macaulayDuration: macDur,
    modifiedDuration: modDur,
    dv01: dv01,
    convexity: convexity,
    inflationRate: inflationRate,
    realYtm: realYtm,
    totalCoupons: totalCoupons,
    totalNominalProceeds: totalNominal,
    totalRealProceeds: totalReal,
    cashFlows: cashFlows,
    yieldShocks: yieldShocks,
    curvePoints: curvePoints,
    krdProfile: krdProfile,
    curveScenarios: curveScenarios,
    taxSummary: taxSummary,
    horizonResult: horizonResult,
    ladderSummary: ladderSummary,
  );
}
