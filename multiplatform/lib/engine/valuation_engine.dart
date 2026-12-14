import 'dart:math' as math;

class DcfValuationResult {
  final double intrinsicValuePerShare;
  final double marginOfSafetyPrice;
  final double upsidePct;
  final double pvStage1;
  final double pvTerminal;
  final double grahamNumber;
  final List<String> years;
  final List<double> projectedFcfPerShare;
  final List<double> discountedFcfPerShare;

  const DcfValuationResult({
    required this.intrinsicValuePerShare,
    required this.marginOfSafetyPrice,
    required this.upsidePct,
    required this.pvStage1,
    required this.pvTerminal,
    required this.grahamNumber,
    required this.years,
    required this.projectedFcfPerShare,
    required this.discountedFcfPerShare,
  });
}

class TenKAnalysisResult {
  final double netMarginPct;
  final double assetTurnover;
  final double equityMultiplier;
  final double dupontRoePct;
  final double roaPct;
  final double currentRatio;
  final double debtToEquity;
  final double altmanZScore;
  final String altmanZone;

  const TenKAnalysisResult({
    required this.netMarginPct,
    required this.assetTurnover,
    required this.equityMultiplier,
    required this.dupontRoePct,
    required this.roaPct,
    required this.currentRatio,
    required this.debtToEquity,
    required this.altmanZScore,
    required this.altmanZone,
  });
}

DcfValuationResult computeDcfValuation({
  required double sharePrice,
  required double fcfPerShare,
  required double stage1GrowthPct,
  required double terminalGrowthPct,
  required double waccPct,
  required double marginOfSafetyPct,
  required double eps,
  required double bookValuePerShare,
  int stage1Years = 10,
}) {
  final g1 = stage1GrowthPct / 100.0;
  final gt = terminalGrowthPct / 100.0;
  final wacc = math.max(gt + 0.01, waccPct / 100.0);

  double pv1 = 0.0;
  double fcf = fcfPerShare;
  final years = <String>[];
  final proj = <double>[];
  final disc = <double>[];

  for (int y = 1; y <= stage1Years; y++) {
    // Taper growth smoothly in second half of stage 1
    final tFrac = y / stage1Years;
    final gEff = g1 * (1.0 - 0.35 * tFrac) + gt * (0.35 * tFrac);
    fcf *= (1.0 + gEff);
    final pv = fcf / math.pow(1.0 + wacc, y);
    pv1 += pv;
    years.add('Yr $y');
    proj.add(fcf);
    disc.add(pv);
  }

  final termVal = (fcf * (1.0 + gt)) / (wacc - gt);
  final pvTerm = termVal / math.pow(1.0 + wacc, stage1Years);
  final intrinsic = pv1 + pvTerm;
  final mosPrice = intrinsic * (1.0 - marginOfSafetyPct / 100.0);
  final upside = sharePrice > 0 ? ((intrinsic / sharePrice) - 1.0) * 100.0 : 0.0;
  final graham = (eps > 0 && bookValuePerShare > 0)
      ? math.sqrt(22.5 * eps * bookValuePerShare)
      : 0.0;

  return DcfValuationResult(
    intrinsicValuePerShare: intrinsic,
    marginOfSafetyPrice: mosPrice,
    upsidePct: upside,
    pvStage1: pv1,
    pvTerminal: pvTerm,
    grahamNumber: graham,
    years: years,
    projectedFcfPerShare: proj,
    discountedFcfPerShare: disc,
  );
}

TenKAnalysisResult computeTenKAnalysis({
  required double revenue,
  required double netIncome,
  required double ebit,
  required double totalAssets,
  required double totalLiabilities,
  required double currentAssets,
  required double currentLiabilities,
  required double retainedEarnings,
  required double marketCap,
}) {
  final equity = math.max(1.0, totalAssets - totalLiabilities);
  final assets = math.max(1.0, totalAssets);
  final rev = math.max(1.0, revenue);
  final liab = math.max(1.0, totalLiabilities);
  final curLiab = math.max(1.0, currentLiabilities);

  final netMargin = netIncome / rev;
  final turnover = rev / assets;
  final eqMult = assets / equity;
  final roe = netMargin * turnover * eqMult;
  final roa = netIncome / assets;
  final curRatio = currentAssets / curLiab;
  final dToE = liab / equity;

  // Altman Z-Score
  final a = (currentAssets - currentLiabilities) / assets;
  final b = retainedEarnings / assets;
  final c = ebit / assets;
  final d = marketCap / liab;
  final e = rev / assets;
  final z = 1.2 * a + 1.4 * b + 3.3 * c + 0.6 * d + 1.0 * e;
  final zone = z > 2.99
      ? 'Safe Zone (> 2.99)'
      : (z >= 1.81 ? 'Grey Zone (1.81–2.99)' : 'Distress Zone (< 1.81)');

  return TenKAnalysisResult(
    netMarginPct: netMargin * 100.0,
    assetTurnover: turnover,
    equityMultiplier: eqMult,
    dupontRoePct: roe * 100.0,
    roaPct: roa * 100.0,
    currentRatio: curRatio,
    debtToEquity: dToE,
    altmanZScore: z,
    altmanZone: zone,
  );
}
