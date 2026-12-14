import 'dart:math' as math;
import 'factor_engine.dart';

class DcaRollingWindowStats {
  final int windowCount;
  final double lumpSumWinRatePct;
  final double medianLsAdvantagePct;
  final double worstDcaAdvantagePct;
  final double bestLsAdvantagePct;

  const DcaRollingWindowStats({
    required this.windowCount,
    required this.lumpSumWinRatePct,
    required this.medianLsAdvantagePct,
    required this.worstDcaAdvantagePct,
    required this.bestLsAdvantagePct,
  });
}

class DcaFundRow {
  final String ticker;
  final double lumpSumEnd;
  final double dcaEnd;
  final double advantageDollars;
  final double advantagePct;
  final double lumpSumCagr;
  final double dcaIrr;
  final double lumpSumMaxDd;
  final double dcaMaxDd;

  const DcaFundRow({
    required this.ticker,
    required this.lumpSumEnd,
    required this.dcaEnd,
    required this.advantageDollars,
    required this.advantagePct,
    required this.lumpSumCagr,
    required this.dcaIrr,
    required this.lumpSumMaxDd,
    required this.dcaMaxDd,
  });
}

class DcaComparisonResult {
  final List<String> tickers;
  final List<String> dates;
  final double totalCapital;
  final int dcaMonths;
  final List<double> lumpSumCurve;
  final List<double> dcaTotalCurve;
  final List<double> dcaInvestedCurve;
  final List<double> lumpSumDdPct;
  final List<double> dcaDdPct;
  final double lumpSumEnd;
  final double dcaEnd;
  final double lsAdvantageDollars;
  final double lsAdvantagePct;
  final double lumpSumCagr;
  final double dcaIrr;
  final double lumpSumMaxDd;
  final double dcaMaxDd;
  final double cashInterestEarned;
  final DcaRollingWindowStats rollingStats;
  final List<DcaFundRow> perFundRows;

  const DcaComparisonResult({
    required this.tickers,
    required this.dates,
    required this.totalCapital,
    required this.dcaMonths,
    required this.lumpSumCurve,
    required this.dcaTotalCurve,
    required this.dcaInvestedCurve,
    required this.lumpSumDdPct,
    required this.dcaDdPct,
    required this.lumpSumEnd,
    required this.dcaEnd,
    required this.lsAdvantageDollars,
    required this.lsAdvantagePct,
    required this.lumpSumCagr,
    required this.dcaIrr,
    required this.lumpSumMaxDd,
    required this.dcaMaxDd,
    required this.cashInterestEarned,
    required this.rollingStats,
    required this.perFundRows,
  });
}

double solveMonthlyIrrAnnualized(List<double> cashFlows, double finalValue) {
  final n = cashFlows.length;
  if (n == 0) return 0.0;
  double rate = 0.006; // ~7.4% annual initial guess
  for (int iter = 0; iter < 40; iter++) {
    double f = finalValue;
    double df = 0.0;
    for (int t = 0; t < n; t++) {
      final exp = n - t;
      final powVal = math.pow(1.0 + rate, exp).toDouble();
      f += cashFlows[t] * powVal;
      df += cashFlows[t] * exp * math.pow(1.0 + rate, exp - 1).toDouble();
    }
    if (df.abs() < 1e-12) break;
    final next = (rate - f / df).clamp(-0.5, 0.5);
    if ((next - rate).abs() < 1e-8) {
      rate = next;
      break;
    }
    rate = next;
  }
  return math.pow(math.max(1e-6, 1.0 + rate), 12.0).toDouble() - 1.0;
}

({
  List<double> lsCurve,
  List<double> dcaTotalCurve,
  List<double> dcaInvestedCurve,
  List<double> lsDdPct,
  List<double> dcaDdPct,
  double lsEnd,
  double dcaEnd,
  double lsCagr,
  double dcaIrr,
  double lsMaxDd,
  double dcaMaxDd,
  double cashInterest,
}) _simulateSingleSeries({
  required List<double> rets,
  required double totalCapital,
  required int dcaMonths,
  required double annualRf,
  required bool cashEarnsRf,
}) {
  final t = rets.length;
  final effDca = math.min(t, math.max(1, dcaMonths));
  final tranche = totalCapital / effDca;
  final mRf = cashEarnsRf ? (math.pow(1.0 + annualRf, 1.0 / 12.0).toDouble() - 1.0) : 0.0;

  double lsVal = totalCapital;
  double lsPeak = totalCapital;
  double lsMaxDd = 0.0;

  double dcaInvested = 0.0;
  double dcaCash = totalCapital;
  double cashInterest = 0.0;
  double dcaPeak = totalCapital;
  double dcaMaxDd = 0.0;

  final lsCurve = <double>[];
  final dcaTotalCurve = <double>[];
  final dcaInvestedCurve = <double>[];
  final lsDdPct = <double>[];
  final dcaDdPct = <double>[];
  final dcaFlows = <double>[];

  for (int i = 0; i < t; i++) {
    // Lump sum
    lsVal *= (1.0 + rets[i]);
    if (lsVal > lsPeak) lsPeak = lsVal;
    final ldd = (lsVal - lsPeak) / lsPeak;
    if (ldd < lsMaxDd) lsMaxDd = ldd;
    lsCurve.add(lsVal);
    lsDdPct.add(ldd * 100.0);

    // DCA tranche at start of month
    double deploy = 0.0;
    if (i < effDca) {
      deploy = math.min(dcaCash, tranche);
      dcaCash -= deploy;
      dcaInvested += deploy;
      dcaFlows.add(-deploy);
    } else {
      dcaFlows.add(0.0);
    }

    dcaInvested *= (1.0 + rets[i]);
    final interest = dcaCash * mRf;
    cashInterest += interest;
    dcaCash += interest;

    final totalDca = dcaInvested + dcaCash;
    if (totalDca > dcaPeak) dcaPeak = totalDca;
    final ddd = (totalDca - dcaPeak) / dcaPeak;
    if (ddd < dcaMaxDd) dcaMaxDd = ddd;

    dcaTotalCurve.add(totalDca);
    dcaInvestedCurve.add(dcaInvested);
    dcaDdPct.add(ddd * 100.0);
  }

  final lsCagr = math.pow(math.max(1e-9, lsVal / totalCapital), 12.0 / t).toDouble() - 1.0;
  final dcaIrr = solveMonthlyIrrAnnualized(dcaFlows, dcaInvested + dcaCash);

  return (
    lsCurve: lsCurve,
    dcaTotalCurve: dcaTotalCurve,
    dcaInvestedCurve: dcaInvestedCurve,
    lsDdPct: lsDdPct,
    dcaDdPct: dcaDdPct,
    lsEnd: lsVal,
    dcaEnd: dcaInvested + dcaCash,
    lsCagr: lsCagr,
    dcaIrr: dcaIrr,
    lsMaxDd: lsMaxDd,
    dcaMaxDd: dcaMaxDd,
    cashInterest: cashInterest,
  );
}

DcaComparisonResult runDcaComparison({
  required List<FactorFund> funds,
  Map<String, double>? weightsPct,
  double totalCapital = 100000.0,
  int dcaMonths = 12,
  double annualRf = 0.03,
  bool cashEarnsRf = true,
  int? maxMonths,
}) {
  if (funds.isEmpty) {
    throw StateError('Select at least 1 ticker for DCA vs. Lump Sum analysis.');
  }

  final maps = [
    for (final f in funds) {for (final r in f.returns) r.date: r.ret},
  ];
  var dates = maps.first.keys.where((d) => maps.every((m) => m.containsKey(d))).toList()..sort();
  if (maxMonths != null && dates.length > maxMonths) {
    dates = dates.sublist(dates.length - maxMonths);
  }
  final t = dates.length;
  if (t < 6) {
    throw StateError('Need at least 6 overlapping months (found $t).');
  }

  final tickers = [for (final f in funds) f.ticker];
  final rawW = [
    for (final f in funds) math.max(0.0, weightsPct?[f.ticker] ?? (100.0 / funds.length)),
  ];
  final sumW = rawW.fold<double>(0.0, (a, b) => a + b);
  final w = sumW > 1e-6
      ? [for (final x in rawW) x / sumW]
      : List<double>.filled(funds.length, 1.0 / funds.length);

  final portRets = List<double>.generate(t, (m) {
    double s = 0.0;
    for (int i = 0; i < funds.length; i++) {
      s += w[i] * maps[i][dates[m]]!;
    }
    return s;
  });

  final portSim = _simulateSingleSeries(
    rets: portRets,
    totalCapital: totalCapital,
    dcaMonths: dcaMonths,
    annualRf: annualRf,
    cashEarnsRf: cashEarnsRf,
  );

  // Rolling start-date win-rate analysis
  final evalHorizon = math.min(t, math.max(dcaMonths + 6, 24));
  final advList = <double>[];
  if (t >= evalHorizon) {
    for (int start = 0; start <= t - evalHorizon; start++) {
      final sub = portRets.sublist(start, start + evalHorizon);
      final sSim = _simulateSingleSeries(
        rets: sub,
        totalCapital: totalCapital,
        dcaMonths: dcaMonths,
        annualRf: annualRf,
        cashEarnsRf: cashEarnsRf,
      );
      advList.add(((sSim.lsEnd - sSim.dcaEnd) / sSim.dcaEnd) * 100.0);
    }
  } else {
    advList.add(((portSim.lsEnd - portSim.dcaEnd) / portSim.dcaEnd) * 100.0);
  }
  final sortedAdv = List<double>.from(advList)..sort();
  final lsWins = advList.where((a) => a > 0).length;
  final rollingStats = DcaRollingWindowStats(
    windowCount: advList.length,
    lumpSumWinRatePct: (lsWins / advList.length) * 100.0,
    medianLsAdvantagePct: sortedAdv[sortedAdv.length ~/ 2],
    worstDcaAdvantagePct: sortedAdv.first,
    bestLsAdvantagePct: sortedAdv.last,
  );

  final perFundRows = <DcaFundRow>[];
  for (int i = 0; i < funds.length; i++) {
    final fRets = [for (final d in dates) maps[i][d]!];
    final fSim = _simulateSingleSeries(
      rets: fRets,
      totalCapital: totalCapital,
      dcaMonths: dcaMonths,
      annualRf: annualRf,
      cashEarnsRf: cashEarnsRf,
    );
    perFundRows.add(DcaFundRow(
      ticker: tickers[i],
      lumpSumEnd: fSim.lsEnd,
      dcaEnd: fSim.dcaEnd,
      advantageDollars: fSim.lsEnd - fSim.dcaEnd,
      advantagePct: ((fSim.lsEnd - fSim.dcaEnd) / fSim.dcaEnd) * 100.0,
      lumpSumCagr: fSim.lsCagr,
      dcaIrr: fSim.dcaIrr,
      lumpSumMaxDd: fSim.lsMaxDd,
      dcaMaxDd: fSim.dcaMaxDd,
    ));
  }

  return DcaComparisonResult(
    tickers: tickers,
    dates: dates,
    totalCapital: totalCapital,
    dcaMonths: dcaMonths,
    lumpSumCurve: portSim.lsCurve,
    dcaTotalCurve: portSim.dcaTotalCurve,
    dcaInvestedCurve: portSim.dcaInvestedCurve,
    lumpSumDdPct: portSim.lsDdPct,
    dcaDdPct: portSim.dcaDdPct,
    lumpSumEnd: portSim.lsEnd,
    dcaEnd: portSim.dcaEnd,
    lsAdvantageDollars: portSim.lsEnd - portSim.dcaEnd,
    lsAdvantagePct: ((portSim.lsEnd - portSim.dcaEnd) / portSim.dcaEnd) * 100.0,
    lumpSumCagr: portSim.lsCagr,
    dcaIrr: portSim.dcaIrr,
    lumpSumMaxDd: portSim.lsMaxDd,
    dcaMaxDd: portSim.dcaMaxDd,
    cashInterestEarned: portSim.cashInterest,
    rollingStats: rollingStats,
    perFundRows: perFundRows,
  );
}
