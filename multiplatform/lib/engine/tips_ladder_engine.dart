import 'dart:math' as math;

import '../models/tool_validation.dart';

/// Individual annual maturity rung in a real-dollar TIPS bond ladder (#300).
class TipsLadderRung {
  final int yearOffset;
  final int maturityYear;
  final double grossTargetReal;
  final double incomeOffsetReal;
  final double netGapReal;
  final double realYieldDecimal;
  final double couponRateDecimal;

  /// Real principal (par) required to mature in this year after accounting for
  /// coupons paid by longer-dated rungs.
  final double parNeeded;

  /// Real coupon income received in this year from all longer-dated rungs still active.
  final double couponIncomeInYear;

  /// Real market price to purchase this rung today (PV of par + future coupons).
  final double estimatedRealCost;

  /// Macaulay/modified duration estimate for this maturity rung in years.
  final double modifiedDurationYears;

  const TipsLadderRung({
    required this.yearOffset,
    required this.maturityYear,
    required this.grossTargetReal,
    required this.incomeOffsetReal,
    required this.netGapReal,
    required this.realYieldDecimal,
    required this.couponRateDecimal,
    required this.parNeeded,
    required this.couponIncomeInYear,
    required this.estimatedRealCost,
    required this.modifiedDurationYears,
  });

  Map<String, dynamic> toJson() => {
        'yearOffset': yearOffset,
        'maturityYear': maturityYear,
        'grossTargetReal': grossTargetReal,
        'incomeOffsetReal': incomeOffsetReal,
        'netGapReal': netGapReal,
        'realYieldPct': realYieldDecimal * 100.0,
        'couponRatePct': couponRateDecimal * 100.0,
        'parNeeded': parNeeded,
        'couponIncomeInYear': couponIncomeInYear,
        'estimatedRealCost': estimatedRealCost,
        'modifiedDurationYears': modifiedDurationYears,
      };
}

/// Complete cash-flow-matched TIPS ladder output (#300).
class TipsLadderResult {
  final List<TipsLadderRung> rungs;
  final double totalParNeeded;
  final double totalRealCost;
  final double totalGrossTargetReal;
  final double totalIncomeOffsetReal;
  final double totalNetGapReal;
  final double weightedAvgRealYieldDecimal;
  final double portfolioDurationYears;
  final double? portfolioBalance;
  final double? remainingPortfolioAfterLadder;
  final double? fundingRatio;

  const TipsLadderResult({
    required this.rungs,
    required this.totalParNeeded,
    required this.totalRealCost,
    required this.totalGrossTargetReal,
    required this.totalIncomeOffsetReal,
    required this.totalNetGapReal,
    required this.weightedAvgRealYieldDecimal,
    required this.portfolioDurationYears,
    this.portfolioBalance,
    this.remainingPortfolioAfterLadder,
    this.fundingRatio,
  });

  double get averageAnnualNetFloor =>
      rungs.isEmpty ? 0.0 : totalNetGapReal / rungs.length;

  Map<String, dynamic> toJson() => {
        'totalParNeeded': totalParNeeded,
        'totalRealCost': totalRealCost,
        'totalGrossTargetReal': totalGrossTargetReal,
        'totalIncomeOffsetReal': totalIncomeOffsetReal,
        'totalNetGapReal': totalNetGapReal,
        'averageAnnualNetFloor': averageAnnualNetFloor,
        'weightedAvgRealYieldPct': weightedAvgRealYieldDecimal * 100.0,
        'portfolioDurationYears': portfolioDurationYears,
        if (portfolioBalance != null) 'portfolioBalance': portfolioBalance,
        if (remainingPortfolioAfterLadder != null)
          'remainingPortfolioAfterLadder': remainingPortfolioAfterLadder,
        if (fundingRatio != null) 'fundingRatio': fundingRatio,
        'rungs': [for (final r in rungs) r.toJson()],
      };
}

/// Builds a cash-flow-matched real-dollar TIPS ladder using backward induction
/// so real coupons from longer-dated bonds reduce the par required in earlier
/// years.
///
/// All yields/coupons are passed in **percentage** points (e.g., `2.0` = 2.0%)
/// to match studio inputs and other scalar engines.
TipsLadderResult buildTipsLadder({
  required double targetAnnualRealSpend,
  required int ladderYears,
  int startYear = 2026,
  int startYearOffset = 1,
  Map<int, double> annualOffsetByYear = const {},
  double flatRealYieldPct = 2.0,
  Map<int, double> realYieldPctByYear = const {},
  double couponRatePct = 1.25,
  double expenseRatioBps = 0.0,
  double? portfolioBalance,
}) {
  ToolValidation.requireNonNegative(
    targetAnnualRealSpend,
    field: 'targetAnnualRealSpend',
    code: ToolErrorCodes.invalidBounds,
  );
  if (ladderYears < 1 || ladderYears > 40) {
    throw ToolValidationException(
      code: ToolErrorCodes.invalidBounds,
      field: 'ladderYears',
      message: 'ladderYears must be in [1, 40], got $ladderYears.',
    );
  }
  if (flatRealYieldPct < -2.0 || flatRealYieldPct > 10.0) {
    throw ToolValidationException(
      code: ToolErrorCodes.invalidBounds,
      field: 'flatRealYieldPct',
      message: 'flatRealYieldPct must be in [-2.0, 10.0], got $flatRealYieldPct.',
    );
  }
  if (couponRatePct < 0.0 || couponRatePct > 8.0) {
    throw ToolValidationException(
      code: ToolErrorCodes.invalidBounds,
      field: 'couponRatePct',
      message: 'couponRatePct must be in [0.0, 8.0], got $couponRatePct.',
    );
  }

  final feeDec = expenseRatioBps.clamp(0.0, 200.0) / 10000.0;
  final c = couponRatePct / 100.0;

  final yields = List<double>.generate(ladderYears, (i) {
    final yrOffset = startYearOffset + i;
    final yPct = realYieldPctByYear[yrOffset] ?? flatRealYieldPct;
    return math.max(-0.02, (yPct / 100.0) - feeDec);
  });

  final offsets = List<double>.generate(
    ladderYears,
    (i) => math.max(0.0, annualOffsetByYear[startYearOffset + i] ?? 0.0),
  );
  final netGaps = List<double>.generate(
    ladderYears,
    (i) => math.max(0.0, targetAnnualRealSpend - offsets[i]),
  );

  // Backward induction: maturity `i` receives coupon `c * par[j]` from all `j > i`.
  final pars = List<double>.filled(ladderYears, 0.0);
  final couponsReceived = List<double>.filled(ladderYears, 0.0);

  for (int i = ladderYears - 1; i >= 0; i--) {
    double cpnFromLonger = 0.0;
    for (int j = i + 1; j < ladderYears; j++) {
      cpnFromLonger += c * pars[j];
    }
    couponsReceived[i] = cpnFromLonger;
    final residual = math.max(0.0, netGaps[i] - cpnFromLonger);
    // Rung maturing in year `i` also pays its own final coupon `c * par`.
    pars[i] = residual / (1.0 + c);
  }

  final rungs = <TipsLadderRung>[];
  double totalPar = 0.0;
  double totalCost = 0.0;
  double totalGross = 0.0;
  double totalOff = 0.0;
  double totalNet = 0.0;
  double weightedYieldNum = 0.0;
  double weightedDurNum = 0.0;

  for (int i = 0; i < ladderYears; i++) {
    final t = startYearOffset + i;
    final y = yields[i];
    final par = pars[i];

    // Price and modified duration of an annual-pay real bond with coupon `c`.
    double price = 0.0;
    double macDurNum = 0.0;
    if (par > 0) {
      for (int k = 1; k <= t; k++) {
        final cf = (k == t) ? par * (1.0 + c) : par * c;
        final pv = cf / math.pow(1.0 + y, k).toDouble();
        price += pv;
        macDurNum += k * pv;
      }
    }
    final modDur = price > 0 ? (macDurNum / price) / (1.0 + y) : 0.0;

    totalPar += par;
    totalCost += price;
    totalGross += targetAnnualRealSpend;
    totalOff += offsets[i];
    totalNet += netGaps[i];
    weightedYieldNum += price * y;
    weightedDurNum += price * modDur;

    rungs.add(
      TipsLadderRung(
        yearOffset: t,
        maturityYear: startYear + t,
        grossTargetReal: targetAnnualRealSpend,
        incomeOffsetReal: offsets[i],
        netGapReal: netGaps[i],
        realYieldDecimal: y,
        couponRateDecimal: c,
        parNeeded: par,
        couponIncomeInYear: couponsReceived[i],
        estimatedRealCost: price,
        modifiedDurationYears: modDur,
      ),
    );
  }

  final wYield = totalCost > 0 ? weightedYieldNum / totalCost : (flatRealYieldPct / 100.0);
  final portDur = totalCost > 0 ? weightedDurNum / totalCost : 0.0;
  final remaining = portfolioBalance == null ? null : portfolioBalance - totalCost;
  final ratio = (portfolioBalance != null && totalCost > 0)
      ? portfolioBalance / totalCost
      : null;

  return TipsLadderResult(
    rungs: rungs,
    totalParNeeded: totalPar,
    totalRealCost: totalCost,
    totalGrossTargetReal: totalGross,
    totalIncomeOffsetReal: totalOff,
    totalNetGapReal: totalNet,
    weightedAvgRealYieldDecimal: wYield,
    portfolioDurationYears: portDur,
    portfolioBalance: portfolioBalance,
    remainingPortfolioAfterLadder: remaining,
    fundingRatio: ratio,
  );
}
