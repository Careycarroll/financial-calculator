import 'dart:math' as math;
import 'factor_engine.dart';

enum RebalanceFrequency {
  none('No rebalancing'),
  monthly('Rebalance monthly'),
  quarterly('Rebalance quarterly'),
  semiAnnual('Rebalance semi-annually'),
  annual('Rebalance annually'),
  bands5('Rebalance bands (±5%)');

  final String label;
  const RebalanceFrequency(this.label);
}

enum TimePeriodMode {
  yearToYear('Year-to-Year'),
  monthToMonth('Month-to-Month');

  final String label;
  const TimePeriodMode(this.label);
}

enum CashflowMode {
  none('None'),
  contributeFixed('Contribute fixed amount'),
  withdrawFixed('Withdraw fixed amount'),
  withdrawPercent('Withdraw fixed %');

  final String label;
  const CashflowMode(this.label);
}

enum LeverageType {
  none('None'),
  fixedRatio('Fixed Leverage Ratio'),
  fixedDebt('Fixed Debt Amount');

  final String label;
  const LeverageType(this.label);
}

enum RegimeMode {
  none('None'),
  volatility('High / Low Volatility'),
  bullBear('Bull / Bear Market');

  final String label;
  const RegimeMode(this.label);
}

class AnnualIncomeRow {
  final String year;
  final double portfolioIncome;
  final double benchmarkIncome;
  final double endingValue;

  const AnnualIncomeRow({
    required this.year,
    required this.portfolioIncome,
    required this.benchmarkIncome,
    required this.endingValue,
  });
}

class RegimePerformanceRow {
  final String regime;
  final int months;
  final double portfolioAnnReturn;
  final double benchmarkAnnReturn;
  final double portfolioAnnVol;
  final double benchmarkAnnVol;

  const RegimePerformanceRow({
    required this.regime,
    required this.months,
    required this.portfolioAnnReturn,
    required this.benchmarkAnnReturn,
    required this.portfolioAnnVol,
    required this.benchmarkAnnVol,
  });

  double get excessReturn => portfolioAnnReturn - benchmarkAnnReturn;
}

class BacktestPoint {
  final String date;
  final double portfolioValue;
  final double benchmarkValue;
  final double portfolioReturn;
  final double benchmarkReturn;
  final double portfolioDrawdown;
  final double benchmarkDrawdown;

  const BacktestPoint({
    required this.date,
    required this.portfolioValue,
    required this.benchmarkValue,
    required this.portfolioReturn,
    required this.benchmarkReturn,
    required this.portfolioDrawdown,
    required this.benchmarkDrawdown,
  });
}

class BacktestAnnualRow {
  final String year;
  final double portfolioReturn;
  final double benchmarkReturn;

  const BacktestAnnualRow({
    required this.year,
    required this.portfolioReturn,
    required this.benchmarkReturn,
  });

  double get excessReturn => portfolioReturn - benchmarkReturn;
}

class PortfolioSummaryStats {
  final double initialBalance;
  final double finalBalance;
  final double totalContributed;
  final double cagr;
  final double annualVolatility;
  final double sharpeRatio;
  final double sortinoRatio;
  final double maxDrawdown;
  final double var95Monthly;
  final double cvar95Monthly;
  final double calmarRatio;
  final ({String year, double ret}) bestYear;
  final ({String year, double ret}) worstYear;

  const PortfolioSummaryStats({
    required this.initialBalance,
    required this.finalBalance,
    required this.totalContributed,
    required this.cagr,
    required this.annualVolatility,
    required this.sharpeRatio,
    required this.sortinoRatio,
    required this.maxDrawdown,
    this.var95Monthly = 0.0,
    this.cvar95Monthly = 0.0,
    this.calmarRatio = 0.0,
    required this.bestYear,
    required this.worstYear,
  });
}

class CrisisReplayRow {
  final String name;
  final String period;
  final int months;
  final double portfolioReturn;
  final double benchmarkReturn;
  final double portfolioMaxDd;
  final double benchmarkMaxDd;

  const CrisisReplayRow({
    required this.name,
    required this.period,
    required this.months,
    required this.portfolioReturn,
    required this.benchmarkReturn,
    required this.portfolioMaxDd,
    required this.benchmarkMaxDd,
  });

  double get excessReturn => portfolioReturn - benchmarkReturn;
}

class MonteCarloPoint {
  final int year;
  final double p10;
  final double p50;
  final double p90;

  const MonteCarloPoint({
    required this.year,
    required this.p10,
    required this.p50,
    required this.p90,
  });
}

class BacktestTrailingRow {
  final String label;
  final double portfolioCagr;
  final double benchmarkCagr;

  const BacktestTrailingRow({
    required this.label,
    required this.portfolioCagr,
    required this.benchmarkCagr,
  });

  double get excess => portfolioCagr - benchmarkCagr;
}

class HoldingContributionRow {
  final String ticker;
  final double weightPct;
  final double cagr;
  final double volatility;
  final double returnContributionPct;
  final double riskContributionPct;

  const HoldingContributionRow({
    required this.ticker,
    required this.weightPct,
    required this.cagr,
    required this.volatility,
    required this.returnContributionPct,
    required this.riskContributionPct,
  });
}

class RollingCagrPoint {
  final String date;
  final double portfolioCagr;
  final double benchmarkCagr;

  const RollingCagrPoint({
    required this.date,
    required this.portfolioCagr,
    required this.benchmarkCagr,
  });
}

class HistogramBin {
  final String label;
  final int count;
  final double midpointPct;

  const HistogramBin({
    required this.label,
    required this.count,
    required this.midpointPct,
  });
}

class PortfolioBacktestResult {
  final List<BacktestPoint> trajectory;
  final List<BacktestAnnualRow> annualReturns;
  final List<BacktestTrailingRow> trailingReturns;
  final List<RollingCagrPoint> rolling36M;
  final List<HoldingContributionRow> holdingContributions;
  final List<HistogramBin> histogramBins;
  final List<String> holdingTickers;
  final List<List<double>> correlationMatrix;
  final PortfolioSummaryStats portfolioStats;
  final PortfolioSummaryStats benchmarkStats;
  final List<AnnualIncomeRow> incomeRows;
  final List<RegimePerformanceRow> regimeRows;
  final List<CrisisReplayRow> crisisRows;
  final List<MonteCarloPoint> monteCarlo;
  final List<MonthlyReturnPoint> portfolioMonthlySeries;
  final int months;

  const PortfolioBacktestResult({
    required this.trajectory,
    required this.annualReturns,
    required this.trailingReturns,
    required this.rolling36M,
    required this.holdingContributions,
    required this.histogramBins,
    required this.holdingTickers,
    required this.correlationMatrix,
    required this.portfolioStats,
    required this.benchmarkStats,
    this.incomeRows = const [],
    this.regimeRows = const [],
    this.crisisRows = const [],
    this.monteCarlo = const [],
    this.portfolioMonthlySeries = const [],
    required this.months,
  });
}

bool shouldRebalance(
  RebalanceFrequency freq,
  int monthIndex,
  String date, {
  List<double>? sleeves,
  List<double>? targetWeights,
  double totalValue = 0.0,
}) {
  if (monthIndex == 0 || freq == RebalanceFrequency.none) return false;
  if (freq == RebalanceFrequency.monthly) return true;
  if (freq == RebalanceFrequency.bands5) {
    if (sleeves == null || targetWeights == null || totalValue <= 0) {
      return false;
    }
    for (int i = 0; i < sleeves.length; i++) {
      final actualW = sleeves[i] / totalValue;
      if ((actualW - targetWeights[i]).abs() > 0.05) return true;
    }
    return false;
  }
  if (date.length < 7) return false;
  final monthNum = int.tryParse(date.substring(5, 7)) ?? 0;
  switch (freq) {
    case RebalanceFrequency.quarterly:
      return monthNum % 3 == 0;
    case RebalanceFrequency.semiAnnual:
      return monthNum == 6 || monthNum == 12;
    case RebalanceFrequency.annual:
      return monthNum == 12;
    case RebalanceFrequency.none:
    case RebalanceFrequency.monthly:
    case RebalanceFrequency.bands5:
      return false;
  }
}

PortfolioSummaryStats _computeStats({
  required List<double> values,
  required List<double> monthlyReturns,
  required List<String> dates,
  required double initialBalance,
  required double totalContributed,
  required double annualRf,
}) {
  final n = monthlyReturns.length;
  if (n < 2) {
    return PortfolioSummaryStats(
      initialBalance: initialBalance,
      finalBalance: values.isNotEmpty ? values.last : initialBalance,
      totalContributed: totalContributed,
      cagr: 0,
      annualVolatility: 0,
      sharpeRatio: 0,
      sortinoRatio: 0,
      maxDrawdown: 0,
      bestYear: (year: '--', ret: 0),
      worstYear: (year: '--', ret: 0),
    );
  }

  double comp = 1.0;
  for (final r in monthlyReturns) {
    comp *= (1.0 + r);
  }
  final years = n / 12.0;
  final cagr = years > 0 ? math.pow(math.max(1e-9, comp), 1.0 / years).toDouble() - 1.0 : 0.0;

  final mean = monthlyReturns.reduce((a, b) => a + b) / n;
  final variance =
      monthlyReturns.fold<double>(0.0, (s, r) => s + math.pow(r - mean, 2)) /
          (n - 1);
  final annualVol = math.sqrt(math.max(0.0, variance)) * math.sqrt(12.0);
  final sharpe = annualVol > 1e-4 ? (cagr - annualRf) / annualVol : 0.0;

  final monthlyRf = annualRf / 12.0;
  final downVar = monthlyReturns.fold<double>(0.0, (s, r) {
        final d = math.min(0.0, r - monthlyRf);
        return s + d * d;
      }) /
      n;
  final downsideDev = math.sqrt(downVar) * math.sqrt(12.0);
  final sortino = downsideDev > 1e-4 ? (cagr - annualRf) / downsideDev : 0.0;

  double peak = values.first;
  double maxDd = 0.0;
  for (final v in values) {
    if (v > peak) peak = v;
    final dd = peak > 0 ? (v - peak) / peak : 0.0;
    if (dd < maxDd) maxDd = dd;
  }

  final byYear = <String, List<double>>{};
  for (int i = 0; i < n; i++) {
    final yr = dates[i].length >= 4 ? dates[i].substring(0, 4) : dates[i];
    byYear.putIfAbsent(yr, () => []).add(monthlyReturns[i]);
  }

  var best = (year: '--', ret: -double.infinity);
  var worst = (year: '--', ret: double.infinity);
  for (final entry in byYear.entries) {
    double g = 1.0;
    for (final r in entry.value) {
      g *= (1.0 + r);
    }
    final yrRet = g - 1.0;
    if (yrRet > best.ret) best = (year: entry.key, ret: yrRet);
    if (yrRet < worst.ret) worst = (year: entry.key, ret: yrRet);
  }
  if (best.ret == -double.infinity) best = (year: '--', ret: 0.0);
  if (worst.ret == double.infinity) worst = (year: '--', ret: 0.0);

  final sortedRets = List<double>.from(monthlyReturns)..sort();
  final tailCount = math.max(1, (sortedRets.length * 0.05).floor());
  final var95 = sortedRets[tailCount - 1];
  final cvar95 =
      sortedRets.sublist(0, tailCount).reduce((a, b) => a + b) / tailCount;
  final calmar =
      maxDd.abs() > 1e-4 ? cagr / maxDd.abs() : 0.0;

  return PortfolioSummaryStats(
    initialBalance: initialBalance,
    finalBalance: values.last,
    totalContributed: totalContributed,
    cagr: cagr,
    annualVolatility: annualVol,
    sharpeRatio: sharpe,
    sortinoRatio: sortino,
    maxDrawdown: maxDd,
    var95Monthly: var95,
    cvar95Monthly: cvar95,
    calmarRatio: calmar,
    bestYear: best,
    worstYear: worst,
  );
}

PortfolioBacktestResult runPortfolioBacktest({
  required List<FactorFund> holdings,
  required Map<String, double> weightsPct,
  required FactorFund benchmark,
  double initialBalance = 10000.0,
  double monthlyContribution = 0.0,
  CashflowMode cashflowMode = CashflowMode.none,
  double cashflowAmount = 0.0,
  double cashflowPercentAnnual = 4.0,
  RebalanceFrequency rebalance = RebalanceFrequency.annual,
  LeverageType leverageType = LeverageType.none,
  double leverageRatio = 1.5,
  double fixedDebtAmount = 5000.0,
  double borrowRateAnnual = 0.045,
  bool reinvestDividends = true,
  double estimatedYieldAnnual = 0.02,
  double expenseRatioAnnual = 0.0,
  double rebalanceCostBps = 0.0,
  Map<String, double>? perTickerHalfSpreadBps,
  RegimeMode regimeMode = RegimeMode.none,
  double annualRf = 0.03,
  String? startYm,
  String? endYm,
  bool includeYtd = true,
  int? maxMonths,
}) {
  if (holdings.isEmpty) {
    throw StateError('Select at least one holding for backtesting.');
  }

  final activeHoldings = holdings
      .where((h) => (weightsPct[h.ticker] ?? 0.0) > 0.0)
      .toList();
  if (activeHoldings.isEmpty) {
    throw StateError('At least one holding must have a positive weight.');
  }

  final totalW = activeHoldings.fold<double>(
    0.0,
    (s, h) => s + (weightsPct[h.ticker] ?? 0.0),
  );
  final normWeights = [
    for (final h in activeHoldings) (weightsPct[h.ticker] ?? 0.0) / totalW,
  ];

  final maps = [
    for (final h in activeHoldings) {for (final r in h.returns) r.date: r.ret},
  ];
  final benchMap = {for (final r in benchmark.returns) r.date: r.ret};

  var commonDates = maps.first.keys
      .where((d) => benchMap.containsKey(d) && maps.every((m) => m.containsKey(d)))
      .toList()
    ..sort();

  if (startYm != null && startYm.isNotEmpty) {
    commonDates = commonDates.where((d) => d.compareTo(startYm) >= 0).toList();
  }
  if (endYm != null && endYm.isNotEmpty) {
    commonDates = commonDates.where((d) => d.compareTo(endYm) <= 0).toList();
  }
  if (!includeYtd && commonDates.isNotEmpty) {
    final lastDate = commonDates.last;
    if (lastDate.length >= 7) {
      final lastYr = lastDate.substring(0, 4);
      final lastMo = int.tryParse(lastDate.substring(5, 7)) ?? 12;
      if (lastMo < 12) {
        commonDates = commonDates
            .where((d) => d.length < 4 || d.substring(0, 4) != lastYr)
            .toList();
      }
    }
  }
  if (maxMonths != null && commonDates.length > maxMonths) {
    commonDates = commonDates.sublist(commonDates.length - maxMonths);
  }
  if (commonDates.length < 3) {
    throw StateError('Need at least 3 overlapping months across selected dates.');
  }

  // Backward compatibility: if caller passed monthlyContribution > 0 with default CashflowMode.none
  final effectiveCashflowMode =
      (cashflowMode == CashflowMode.none && monthlyContribution > 0)
          ? CashflowMode.contributeFixed
          : cashflowMode;
  final effectiveCashflowAmt =
      (cashflowMode == CashflowMode.none && monthlyContribution > 0)
          ? monthlyContribution
          : cashflowAmount;

  final sleeves = [for (final w in normWeights) initialBalance * w];
  double benchVal = initialBalance;
  double totalContrib = initialBalance;
  double pPeak = initialBalance;
  double bPeak = initialBalance;

  final monthlyYield = estimatedYieldAnnual / 12.0;
  final monthlyBorrow = borrowRateAnnual / 12.0;
  final monthlyExpense = expenseRatioAnnual / 12.0;

  final trajectory = <BacktestPoint>[];
  final pRets = <double>[];
  final bRets = <double>[];
  final pVals = <double>[];
  final bVals = <double>[];
  final byYear = <String, List<({double p, double b})>>{};
  final incomeByYear = <String, ({double pInc, double bInc, double endVal})>{};

  for (int i = 0; i < commonDates.length; i++) {
    final date = commonDates[i];
    final prevTotal = sleeves.fold<double>(0.0, (a, b) => a + b);

    if (i > 0) {
      double cf = 0.0;
      switch (effectiveCashflowMode) {
        case CashflowMode.none:
          cf = 0.0;
        case CashflowMode.contributeFixed:
          cf = effectiveCashflowAmt;
        case CashflowMode.withdrawFixed:
          cf = -effectiveCashflowAmt;
        case CashflowMode.withdrawPercent:
          cf = -(prevTotal * (cashflowPercentAnnual / 100.0) / 12.0);
      }
      if (cf != 0.0 && prevTotal > 0) {
        final actualCf = cf < 0 ? math.max(cf, -prevTotal) : cf;
        for (int j = 0; j < sleeves.length; j++) {
          sleeves[j] = math.max(0.0, sleeves[j] + actualCf * normWeights[j]);
        }
        if (cf > 0) {
          benchVal += actualCf;
          totalContrib += actualCf;
        } else {
          final bCf = math.max(cf, -benchVal);
          benchVal = math.max(0.0, benchVal + bCf);
        }
      }
    }

    final preReturnTotal = sleeves.fold<double>(0.0, (a, b) => a + b);
    final preBench = benchVal;

    // Apply asset returns (with optional leverage & dividend reinvestment)
    double unleveredRetSum = 0.0;
    for (int j = 0; j < sleeves.length; j++) {
      final rawR = maps[j][date]!;
      final sleeveW = preReturnTotal > 0 ? sleeves[j] / preReturnTotal : normWeights[j];
      unleveredRetSum += sleeveW * rawR;
    }

    final divDrag = (reinvestDividends ? 0.0 : monthlyYield) + monthlyExpense;
    if (leverageType == LeverageType.none) {
      for (int j = 0; j < sleeves.length; j++) {
        final r = maps[j][date]! - divDrag;
        sleeves[j] = math.max(0.0, sleeves[j] * (1.0 + r));
      }
    } else if (leverageType == LeverageType.fixedRatio) {
      final L = leverageRatio.clamp(1.0, 3.0);
      final borrowCost = (L - 1.0) * monthlyBorrow;
      for (int j = 0; j < sleeves.length; j++) {
        final r = L * (maps[j][date]! - divDrag) - borrowCost;
        sleeves[j] = math.max(0.0, sleeves[j] * (1.0 + r));
      }
    } else if (leverageType == LeverageType.fixedDebt) {
      final debt = math.max(0.0, fixedDebtAmount);
      final grossCap = preReturnTotal + debt;
      final grossRet = unleveredRetSum - divDrag;
      final netGain = grossCap * grossRet - debt * monthlyBorrow;
      final newTotal = math.max(0.0, preReturnTotal + netGain);
      final scale = preReturnTotal > 0 ? newTotal / preReturnTotal : 0.0;
      for (int j = 0; j < sleeves.length; j++) {
        sleeves[j] *= scale;
      }
    }

    final bRet = benchMap[date]! - (reinvestDividends ? 0.0 : monthlyYield);
    benchVal = math.max(0.0, benchVal * (1.0 + bRet));

    var postTotal = sleeves.fold<double>(0.0, (a, b) => a + b);

    if (shouldRebalance(
      rebalance,
      i,
      date,
      sleeves: sleeves,
      targetWeights: normWeights,
      totalValue: postTotal,
    )) {
      double tradedNotional = 0.0;
      double txCost = 0.0;
      final defaultOneWayBps = 0.5 * rebalanceCostBps;
      for (int j = 0; j < sleeves.length; j++) {
        final targetVal = postTotal * normWeights[j];
        final deltaUsd = (sleeves[j] - targetVal).abs();
        tradedNotional += deltaUsd;
        sleeves[j] = targetVal;
        final tickerBps = perTickerHalfSpreadBps != null
            ? (perTickerHalfSpreadBps[activeHoldings[j].ticker] ??
                defaultOneWayBps)
            : defaultOneWayBps;
        if (tickerBps > 0 && deltaUsd > 0) {
          txCost += deltaUsd * (tickerBps / 10000.0);
        }
      }
      if (txCost > 0 && tradedNotional > 0 && postTotal > 0) {
        final scale = math.max(0.0, (postTotal - txCost) / postTotal);
        for (int j = 0; j < sleeves.length; j++) {
          sleeves[j] *= scale;
        }
        postTotal = math.max(0.0, postTotal - txCost);
      }
    }

    final pRet = preReturnTotal > 0 ? (postTotal - preReturnTotal) / preReturnTotal : 0.0;

    pPeak = math.max(pPeak, postTotal);
    bPeak = math.max(bPeak, benchVal);
    final pDd = pPeak > 0 ? (postTotal - pPeak) / pPeak : 0.0;
    final bDd = bPeak > 0 ? (benchVal - bPeak) / bPeak : 0.0;

    trajectory.add(BacktestPoint(
      date: date,
      portfolioValue: postTotal,
      benchmarkValue: benchVal,
      portfolioReturn: pRet,
      benchmarkReturn: preBench > 0 ? bRet : 0.0,
      portfolioDrawdown: pDd,
      benchmarkDrawdown: bDd,
    ));

    pRets.add(pRet);
    bRets.add(bRet);
    pVals.add(postTotal);
    bVals.add(benchVal);

    final yr = date.length >= 4 ? date.substring(0, 4) : date;
    byYear.putIfAbsent(yr, () => []).add((p: pRet, b: bRet));
    final prevInc = incomeByYear[yr];
    final mPInc = preReturnTotal * monthlyYield;
    final mBInc = preBench * monthlyYield;
    incomeByYear[yr] = (
      pInc: (prevInc?.pInc ?? 0.0) + mPInc,
      bInc: (prevInc?.bInc ?? 0.0) + mBInc,
      endVal: postTotal,
    );
  }

  final years = byYear.keys.toList()..sort();
  final annualRows = <BacktestAnnualRow>[];
  for (final yr in years) {
    double gp = 1.0;
    double gb = 1.0;
    for (final pt in byYear[yr]!) {
      gp *= (1.0 + pt.p);
      gb *= (1.0 + pt.b);
    }
    annualRows.add(BacktestAnnualRow(
      year: yr,
      portfolioReturn: gp - 1.0,
      benchmarkReturn: gb - 1.0,
    ));
  }

  // Trailing Returns (3M, 1Y, 3Y, 5Y, 10Y, Full)
  final trailingDefs = [
    (label: '3 Months', months: 3),
    (label: '1 Year', months: 12),
    (label: '3 Years', months: 36),
    (label: '5 Years', months: 60),
    (label: '10 Years', months: 120),
    (label: 'Full Period', months: commonDates.length),
  ];
  final trailingRows = <BacktestTrailingRow>[];
  for (final td in trailingDefs) {
    if (td.months > commonDates.length) continue;
    final start = commonDates.length - td.months;
    double gp = 1.0;
    double gb = 1.0;
    for (int i = start; i < commonDates.length; i++) {
      gp *= (1.0 + pRets[i]);
      gb *= (1.0 + bRets[i]);
    }
    final yrs = td.months / 12.0;
    final pCagr = td.months < 12
        ? (gp - 1.0)
        : (math.pow(math.max(1e-9, gp), 1.0 / yrs).toDouble() - 1.0);
    final bCagr = td.months < 12
        ? (gb - 1.0)
        : (math.pow(math.max(1e-9, gb), 1.0 / yrs).toDouble() - 1.0);
    trailingRows.add(BacktestTrailingRow(
      label: td.label,
      portfolioCagr: pCagr,
      benchmarkCagr: bCagr,
    ));
  }

  // Rolling 36M CAGR
  final rolling36M = <RollingCagrPoint>[];
  const rollWin = 36;
  if (commonDates.length >= rollWin) {
    for (int i = rollWin - 1; i < commonDates.length; i++) {
      double gp = 1.0;
      double gb = 1.0;
      for (int k = i - rollWin + 1; k <= i; k++) {
        gp *= (1.0 + pRets[k]);
        gb *= (1.0 + bRets[k]);
      }
      rolling36M.add(RollingCagrPoint(
        date: commonDates[i],
        portfolioCagr: math.pow(math.max(1e-9, gp), 1.0 / 3.0).toDouble() - 1.0,
        benchmarkCagr: math.pow(math.max(1e-9, gb), 1.0 / 3.0).toDouble() - 1.0,
      ));
    }
  }

  // Holdings Breakdown, Return/Risk Contributions & Correlation Matrix
  final kAssets = activeHoldings.length;
  final hSeries = [
    for (int i = 0; i < kAssets; i++) [for (final d in commonDates) maps[i][d]!],
  ];
  final hMeans = [
    for (final s in hSeries) s.reduce((a, b) => a + b) / commonDates.length,
  ];
  final cov = List.generate(kAssets, (_) => List<double>.filled(kAssets, 0.0));
  final corr = List.generate(kAssets, (_) => List<double>.filled(kAssets, 0.0));
  final hVols = List<double>.filled(kAssets, 0.0);

  for (int i = 0; i < kAssets; i++) {
    for (int j = i; j < kAssets; j++) {
      double sum = 0.0;
      for (int m = 0; m < commonDates.length; m++) {
        sum += (hSeries[i][m] - hMeans[i]) * (hSeries[j][m] - hMeans[j]);
      }
      final annCov = (sum / math.max(1, commonDates.length - 1)) * 12.0;
      cov[i][j] = annCov;
      cov[j][i] = annCov;
    }
    hVols[i] = math.sqrt(math.max(0.0, cov[i][i]));
  }
  for (int i = 0; i < kAssets; i++) {
    for (int j = 0; j < kAssets; j++) {
      if (i == j) {
        corr[i][j] = 1.0;
      } else {
        final denom = hVols[i] * hVols[j];
        corr[i][j] = denom > 1e-12 ? (cov[i][j] / denom).clamp(-1.0, 1.0) : 0.0;
      }
    }
  }

  double portVar = 0.0;
  final sigmaW = List<double>.filled(kAssets, 0.0);
  for (int i = 0; i < kAssets; i++) {
    double s = 0.0;
    for (int j = 0; j < kAssets; j++) {
      s += cov[i][j] * normWeights[j];
    }
    sigmaW[i] = s;
    portVar += normWeights[i] * s;
  }

  final hCagrs = <double>[];
  double weightedRetSum = 0.0;
  for (int i = 0; i < kAssets; i++) {
    double g = 1.0;
    for (final r in hSeries[i]) {
      g *= (1.0 + r);
    }
    final c = math.pow(math.max(1e-9, g), 12.0 / commonDates.length).toDouble() - 1.0;
    hCagrs.add(c);
    weightedRetSum += normWeights[i] * c;
  }

  final holdingContribs = <HoldingContributionRow>[];
  for (int i = 0; i < kAssets; i++) {
    final rc = portVar > 1e-12
        ? ((normWeights[i] * sigmaW[i]) / portVar) * 100.0
        : (100.0 / kAssets);
    final retC = weightedRetSum.abs() > 1e-6
        ? ((normWeights[i] * hCagrs[i]) / weightedRetSum) * 100.0
        : (normWeights[i] * 100.0);
    holdingContribs.add(HoldingContributionRow(
      ticker: activeHoldings[i].ticker,
      weightPct: normWeights[i] * 100.0,
      cagr: hCagrs[i],
      volatility: hVols[i],
      returnContributionPct: retC,
      riskContributionPct: rc,
    ));
  }

  // Monthly Return Histogram (10 bins from min to max)
  final histBins = <HistogramBin>[];
  if (pRets.isNotEmpty) {
    final pPct = [for (final r in pRets) r * 100.0];
    final minR = pPct.reduce(math.min);
    final maxR = pPct.reduce(math.max);
    final span = math.max(2.0, maxR - minR);
    const binCount = 10;
    final binW = span / binCount;
    final counts = List<int>.filled(binCount, 0);
    for (final v in pPct) {
      final idx = ((v - minR) / binW).floor().clamp(0, binCount - 1);
      counts[idx]++;
    }
    for (int b = 0; b < binCount; b++) {
      final lo = minR + b * binW;
      final hi = lo + binW;
      histBins.add(HistogramBin(
        label: '${lo.toStringAsFixed(1)}%',
        count: counts[b],
        midpointPct: 0.5 * (lo + hi),
      ));
    }
  }

  final incomeRows = <AnnualIncomeRow>[
    for (final yr in years)
      if (incomeByYear[yr] != null)
        AnnualIncomeRow(
          year: yr,
          portfolioIncome: incomeByYear[yr]!.pInc,
          benchmarkIncome: incomeByYear[yr]!.bInc,
          endingValue: incomeByYear[yr]!.endVal,
        ),
  ];

  final regimeRows = _computeRegimeRows(regimeMode, pRets, bRets);

  final portfolioMonthlySeries = [
    for (int i = 0; i < commonDates.length; i++)
      MonthlyReturnPoint(date: commonDates[i], ret: pRets[i]),
  ];

  final crisisRows = _computeCrisisReplay(commonDates, pRets, bRets);
  final pStats = _computeStats(
    values: pVals,
    monthlyReturns: pRets,
    dates: commonDates,
    initialBalance: initialBalance,
    totalContributed: totalContrib,
    annualRf: annualRf,
  );
  final bStats = _computeStats(
    values: bVals,
    monthlyReturns: bRets,
    dates: commonDates,
    initialBalance: initialBalance,
    totalContributed: totalContrib,
    annualRf: annualRf,
  );
  final monteCarlo = _computeMonteCarlo(
    startBalance: pVals.last,
    monthlyReturns: pRets,
    cashflowMode: effectiveCashflowMode,
    cashflowAmount: effectiveCashflowAmt,
    cashflowPercentAnnual: cashflowPercentAnnual,
    years: 10,
  );

  return PortfolioBacktestResult(
    trajectory: trajectory,
    annualReturns: annualRows,
    trailingReturns: trailingRows,
    rolling36M: rolling36M,
    holdingContributions: holdingContribs,
    histogramBins: histBins,
    holdingTickers: [for (final h in activeHoldings) h.ticker],
    correlationMatrix: corr,
    incomeRows: incomeRows,
    regimeRows: regimeRows,
    crisisRows: crisisRows,
    monteCarlo: monteCarlo,
    portfolioMonthlySeries: portfolioMonthlySeries,
    portfolioStats: pStats,
    benchmarkStats: bStats,
    months: commonDates.length,
  );
}

List<CrisisReplayRow> _computeCrisisReplay(
  List<String> dates,
  List<double> pRets,
  List<double> bRets,
) {
  const crises = [
    (name: 'Dot-Com Bust', start: '2000-03', end: '2002-10'),
    (name: 'Global Financial Crisis', start: '2007-10', end: '2009-03'),
    (name: 'COVID-19 Crash', start: '2020-02', end: '2020-04'),
    (name: '2022 Rate Shock', start: '2022-01', end: '2022-10'),
  ];
  final out = <CrisisReplayRow>[];
  for (final c in crises) {
    final idxs = [
      for (int i = 0; i < dates.length; i++)
        if (dates[i].compareTo(c.start) >= 0 && dates[i].compareTo(c.end) <= 0)
          i,
    ];
    if (idxs.length < 2) continue;
    double pComp = 1.0, bComp = 1.0, pPeak = 1.0, bPeak = 1.0, pDd = 0.0, bDd = 0.0;
    for (final i in idxs) {
      pComp *= (1.0 + pRets[i]);
      bComp *= (1.0 + bRets[i]);
      if (pComp > pPeak) pPeak = pComp;
      if (bComp > bPeak) bPeak = bComp;
      pDd = math.min(pDd, (pComp - pPeak) / pPeak);
      bDd = math.min(bDd, (bComp - bPeak) / bPeak);
    }
    out.add(CrisisReplayRow(
      name: c.name,
      period: '${dates[idxs.first]} → ${dates[idxs.last]}',
      months: idxs.length,
      portfolioReturn: pComp - 1.0,
      benchmarkReturn: bComp - 1.0,
      portfolioMaxDd: pDd,
      benchmarkMaxDd: bDd,
    ));
  }
  return out;
}

List<MonteCarloPoint> _computeMonteCarlo({
  required double startBalance,
  required List<double> monthlyReturns,
  required CashflowMode cashflowMode,
  required double cashflowAmount,
  required double cashflowPercentAnnual,
  int years = 10,
  int paths = 200,
  int seed = 1337,
}) {
  if (monthlyReturns.isEmpty || startBalance <= 0) return const [];
  final rng = math.Random(seed);
  final n = monthlyReturns.length;
  final yearlyVals = List.generate(years + 1, (_) => <double>[]);

  for (int p = 0; p < paths; p++) {
    double bal = startBalance;
    yearlyVals[0].add(bal);
    for (int y = 1; y <= years; y++) {
      for (int m = 0; m < 12; m++) {
        switch (cashflowMode) {
          case CashflowMode.none:
            break;
          case CashflowMode.contributeFixed:
            bal += cashflowAmount;
          case CashflowMode.withdrawFixed:
            bal = math.max(0.0, bal - cashflowAmount);
          case CashflowMode.withdrawPercent:
            bal = math.max(0.0, bal * (1.0 - (cashflowPercentAnnual / 100.0) / 12.0));
        }
        final r = monthlyReturns[rng.nextInt(n)];
        bal = math.max(0.0, bal * (1.0 + r));
      }
      yearlyVals[y].add(bal);
    }
  }

  double pct(List<double> sorted, double q) {
    final idx = (q * (sorted.length - 1)).round().clamp(0, sorted.length - 1);
    return sorted[idx];
  }

  return [
    for (int y = 0; y <= years; y++)
      (() {
        final s = yearlyVals[y]..sort();
        return MonteCarloPoint(
          year: y,
          p10: pct(s, 0.10),
          p50: pct(s, 0.50),
          p90: pct(s, 0.90),
        );
      })(),
  ];
}

List<RegimePerformanceRow> _computeRegimeRows(
  RegimeMode mode,
  List<double> pRets,
  List<double> bRets,
) {
  if (mode == RegimeMode.none || pRets.length < 12) return const [];
  final n = pRets.length;
  final highIndices = <int>[];
  final lowIndices = <int>[];

  if (mode == RegimeMode.volatility) {
    // Trailing 12M benchmark volatility vs median
    final vols = <({int idx, double vol})>[];
    for (int i = 0; i < n; i++) {
      final start = math.max(0, i - 11);
      final slice = bRets.sublist(start, i + 1);
      if (slice.length < 3) continue;
      final mean = slice.reduce((a, b) => a + b) / slice.length;
      final v = slice.fold<double>(0.0, (s, r) => s + math.pow(r - mean, 2)) /
          (slice.length - 1);
      vols.add((idx: i, vol: math.sqrt(v) * math.sqrt(12.0)));
    }
    if (vols.length < 4) return const [];
    final sortedVols = [for (final e in vols) e.vol]..sort();
    final medianVol = sortedVols[sortedVols.length ~/ 2];
    for (final e in vols) {
      if (e.vol >= medianVol) {
        highIndices.add(e.idx);
      } else {
        lowIndices.add(e.idx);
      }
    }
  } else {
    // Bull vs Bear: trailing 12M benchmark cumulative return > 0 vs <= 0
    for (int i = 0; i < n; i++) {
      final start = math.max(0, i - 11);
      double comp = 1.0;
      for (int k = start; k <= i; k++) {
        comp *= (1.0 + bRets[k]);
      }
      if (comp - 1.0 > 0) {
        highIndices.add(i);
      } else {
        lowIndices.add(i);
      }
    }
  }

  RegimePerformanceRow buildRow(String label, List<int> idxs) {
    if (idxs.isEmpty) {
      return RegimePerformanceRow(
        regime: label,
        months: 0,
        portfolioAnnReturn: 0,
        benchmarkAnnReturn: 0,
        portfolioAnnVol: 0,
        benchmarkAnnVol: 0,
      );
    }
    final ps = [for (final i in idxs) pRets[i]];
    final bs = [for (final i in idxs) bRets[i]];
    final pMean = ps.reduce((a, b) => a + b) / ps.length;
    final bMean = bs.reduce((a, b) => a + b) / bs.length;
    final pVar = ps.length > 1
        ? ps.fold<double>(0.0, (s, r) => s + math.pow(r - pMean, 2)) / (ps.length - 1)
        : 0.0;
    final bVar = bs.length > 1
        ? bs.fold<double>(0.0, (s, r) => s + math.pow(r - bMean, 2)) / (bs.length - 1)
        : 0.0;
    return RegimePerformanceRow(
      regime: label,
      months: idxs.length,
      portfolioAnnReturn: pMean * 12.0,
      benchmarkAnnReturn: bMean * 12.0,
      portfolioAnnVol: math.sqrt(math.max(0.0, pVar)) * math.sqrt(12.0),
      benchmarkAnnVol: math.sqrt(math.max(0.0, bVar)) * math.sqrt(12.0),
    );
  }

  if (mode == RegimeMode.volatility) {
    return [
      buildRow('Low Volatility', lowIndices),
      buildRow('High Volatility', highIndices),
    ];
  }
  return [
    buildRow('Bull Market (12M > 0)', highIndices),
    buildRow('Bear Market (12M ≤ 0)', lowIndices),
  ];
}
