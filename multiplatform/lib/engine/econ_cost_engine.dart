import 'dart:math' as math;

class BreakEvenResult {
  final double cmPerUnit;
  final double cmRatioPct;
  final double breakEvenUnits;
  final double breakEvenRevenue;
  final double operatingIncome;
  final double marginOfSafetyPct;
  final double operatingLeverage;
  final List<String> unitLabels;
  final List<double> revenueCurve;
  final List<double> totalCostCurve;

  const BreakEvenResult({
    required this.cmPerUnit,
    required this.cmRatioPct,
    required this.breakEvenUnits,
    required this.breakEvenRevenue,
    required this.operatingIncome,
    required this.marginOfSafetyPct,
    required this.operatingLeverage,
    required this.unitLabels,
    required this.revenueCurve,
    required this.totalCostCurve,
  });
}

class SupplyDemandResult {
  final double eqQuantity;
  final double eqPrice;
  final double buyerPriceWithTax;
  final double sellerPriceWithTax;
  final double taxQuantity;
  final double consumerSurplus;
  final double producerSurplus;
  final double deadweightLoss;
  final List<String> qLabels;
  final List<double> demandCurve;
  final List<double> supplyCurve;
  final List<double> taxedSupplyCurve;

  const SupplyDemandResult({
    required this.eqQuantity,
    required this.eqPrice,
    required this.buyerPriceWithTax,
    required this.sellerPriceWithTax,
    required this.taxQuantity,
    required this.consumerSurplus,
    required this.producerSurplus,
    required this.deadweightLoss,
    required this.qLabels,
    required this.demandCurve,
    required this.supplyCurve,
    required this.taxedSupplyCurve,
  });
}

class ConsumerTheoryResult {
  final double optimalX;
  final double optimalY;
  final double maxUtility;
  final double priceRatio;
  final List<String> xLabels;
  final List<double> budgetLineY;
  final List<double> indifferenceCurveY;

  const ConsumerTheoryResult({
    required this.optimalX,
    required this.optimalY,
    required this.maxUtility,
    required this.priceRatio,
    required this.xLabels,
    required this.budgetLineY,
    required this.indifferenceCurveY,
  });
}

BreakEvenResult computeBreakEven({
  required double unitPrice,
  required double variableCost,
  required double fixedCosts,
  required double currentUnits,
}) {
  final cmUnit = unitPrice - variableCost;
  final cmRatio = unitPrice > 0 ? (cmUnit / unitPrice) * 100.0 : 0.0;
  final beUnits = cmUnit > 0 ? fixedCosts / cmUnit : 0.0;
  final beRev = beUnits * unitPrice;
  final totalCm = cmUnit * currentUnits;
  final opInc = totalCm - fixedCosts;
  final mos = currentUnits > 0 ? ((currentUnits - beUnits) / currentUnits) * 100.0 : 0.0;
  final dol = opInc.abs() > 1e-6 ? totalCm / opInc : 0.0;

  final maxU = math.max(beUnits * 1.8, currentUnits * 1.4).clamp(100.0, 1e9);
  final labels = <String>[];
  final revCurve = <double>[];
  final costCurve = <double>[];
  for (int i = 0; i <= 10; i++) {
    final u = (maxU / 10.0) * i;
    labels.add(u.toStringAsFixed(0));
    revCurve.add(u * unitPrice);
    costCurve.add(fixedCosts + u * variableCost);
  }

  return BreakEvenResult(
    cmPerUnit: cmUnit,
    cmRatioPct: cmRatio,
    breakEvenUnits: beUnits,
    breakEvenRevenue: beRev,
    operatingIncome: opInc,
    marginOfSafetyPct: mos,
    operatingLeverage: dol,
    unitLabels: labels,
    revenueCurve: revCurve,
    totalCostCurve: costCurve,
  );
}

SupplyDemandResult computeSupplyDemand({
  required double demandIntercept,
  required double demandSlope,
  required double supplyIntercept,
  required double supplySlope,
  required double unitTax,
}) {
  final b = math.max(0.05, demandSlope);
  final d = math.max(0.05, supplySlope);
  final qEq = math.max(0.0, (demandIntercept - supplyIntercept) / (b + d));
  final pEq = demandIntercept - b * qEq;

  final qTax = math.max(0.0, (demandIntercept - (supplyIntercept + unitTax)) / (b + d));
  final pBuyer = demandIntercept - b * qTax;
  final pSeller = supplyIntercept + d * qTax;

  final cs = 0.5 * qTax * math.max(0.0, demandIntercept - pBuyer);
  final ps = 0.5 * qTax * math.max(0.0, pSeller - supplyIntercept);
  final dwl = 0.5 * math.max(0.0, qEq - qTax) * unitTax;

  final maxQ = math.max(20.0, qEq * 1.6);
  final labels = <String>[];
  final dem = <double>[];
  final sup = <double>[];
  final taxSup = <double>[];
  for (int i = 0; i <= 10; i++) {
    final q = (maxQ / 10.0) * i;
    labels.add('Q=${q.toStringAsFixed(0)}');
    dem.add(math.max(0.0, demandIntercept - b * q));
    sup.add(supplyIntercept + d * q);
    taxSup.add(supplyIntercept + unitTax + d * q);
  }

  return SupplyDemandResult(
    eqQuantity: qEq,
    eqPrice: pEq,
    buyerPriceWithTax: pBuyer,
    sellerPriceWithTax: pSeller,
    taxQuantity: qTax,
    consumerSurplus: cs,
    producerSurplus: ps,
    deadweightLoss: dwl,
    qLabels: labels,
    demandCurve: dem,
    supplyCurve: sup,
    taxedSupplyCurve: taxSup,
  );
}

ConsumerTheoryResult computeConsumerChoice({
  required double income,
  required double priceX,
  required double priceY,
  required double alpha,
}) {
  final a = alpha.clamp(0.1, 0.9);
  final px = math.max(0.5, priceX);
  final py = math.max(0.5, priceY);
  final optX = (a * income) / px;
  final optY = ((1.0 - a) * income) / py;
  final uMax = math.pow(optX, a).toDouble() * math.pow(optY, 1.0 - a).toDouble();

  final maxX = income / px;
  final labels = <String>[];
  final budget = <double>[];
  final indiff = <double>[];
  for (int i = 1; i <= 12; i++) {
    final x = (maxX / 12.0) * i;
    labels.add('X=${x.toStringAsFixed(1)}');
    budget.add(math.max(0.0, (income - px * x) / py));
    final yInd = math.pow(uMax / math.pow(math.max(0.1, x), a), 1.0 / (1.0 - a)).toDouble();
    indiff.add(yInd.clamp(0.0, (income / py) * 2.0));
  }

  return ConsumerTheoryResult(
    optimalX: optX,
    optimalY: optY,
    maxUtility: uMax,
    priceRatio: px / py,
    xLabels: labels,
    budgetLineY: budget,
    indifferenceCurveY: indiff,
  );
}
