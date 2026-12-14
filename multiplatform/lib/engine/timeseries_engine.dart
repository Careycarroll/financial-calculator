import 'dart:math' as math;
import 'factor_engine.dart';

class TailRiskAssetRow {
  final String ticker;
  final double cagr;
  final double annualVol;
  final double skewness;
  final double excessKurtosis;
  final double var95Monthly;
  final double cvar95Monthly;
  final double omegaRatio;
  final double ulcerIndex;
  final double winRatePct;
  final double bestMonth;
  final double worstMonth;

  const TailRiskAssetRow({
    required this.ticker,
    required this.cagr,
    required this.annualVol,
    required this.skewness,
    required this.excessKurtosis,
    required this.var95Monthly,
    required this.cvar95Monthly,
    required this.omegaRatio,
    required this.ulcerIndex,
    required this.winRatePct,
    required this.bestMonth,
    required this.worstMonth,
  });
}

class TimeSeriesRollingSeries {
  final String ticker;
  final List<double> rollingReturnPct;
  final List<double> rollingVolPct;
  final List<double> rollingSharpe;

  const TimeSeriesRollingSeries({
    required this.ticker,
    required this.rollingReturnPct,
    required this.rollingVolPct,
    required this.rollingSharpe,
  });
}

class TimeSeriesWorkbenchResult {
  final List<String> tickers;
  final List<String> dates;
  final List<String> rollingDates;
  final int rollingWindowMonths;
  final List<TimeSeriesRollingSeries> rollingSeries;
  final List<TailRiskAssetRow> tailRiskRows;
  final String focusTicker;
  final List<double> focusMonthlyReturnsPct;

  const TimeSeriesWorkbenchResult({
    required this.tickers,
    required this.dates,
    required this.rollingDates,
    required this.rollingWindowMonths,
    required this.rollingSeries,
    required this.tailRiskRows,
    required this.focusTicker,
    required this.focusMonthlyReturnsPct,
  });
}

TimeSeriesWorkbenchResult computeTimeSeriesWorkbench({
  required List<FactorFund> funds,
  required String focusTicker,
  int rollingWindowMonths = 24,
  double annualRf = 0.03,
  int? maxMonths,
}) {
  if (funds.isEmpty) {
    throw StateError('Select at least 1 ticker for Time-Series & Tail-Risk analysis.');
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
  final effWin = math.min(t, math.max(6, rollingWindowMonths));
  final rollingDates = <String>[
    for (int end = effWin; end <= t; end++) dates[end - 1],
  ];
  final mRf = math.pow(1.0 + annualRf, 1.0 / 12.0).toDouble() - 1.0;

  final rollingList = <TimeSeriesRollingSeries>[];
  final tailRows = <TailRiskAssetRow>[];

  for (int i = 0; i < funds.length; i++) {
    final rets = [for (final d in dates) maps[i][d]!];

    // Rolling Return, Vol, Sharpe
    final rRet = <double>[];
    final rVol = <double>[];
    final rSharpe = <double>[];
    for (int end = effWin; end <= t; end++) {
      final sub = rets.sublist(end - effWin, end);
      double g = 1.0;
      for (final x in sub) {
        g *= (1.0 + x);
      }
      final annR = math.pow(math.max(1e-9, g), 12.0 / effWin).toDouble() - 1.0;
      final mean = sub.reduce((a, b) => a + b) / effWin;
      final v = sub.fold<double>(0.0, (s, x) => s + math.pow(x - mean, 2)) / math.max(1, effWin - 1);
      final annV = math.sqrt(math.max(1e-12, v)) * math.sqrt(12.0);
      rRet.add(annR * 100.0);
      rVol.add(annV * 100.0);
      rSharpe.add((annR - annualRf) / annV);
    }
    rollingList.add(TimeSeriesRollingSeries(
      ticker: tickers[i],
      rollingReturnPct: rRet,
      rollingVolPct: rVol,
      rollingSharpe: rSharpe,
    ));

    // Tail-risk & higher moments
    double comp = 1.0, peak = 1.0, ulcerSq = 0.0;
    double gains = 0.0, losses = 0.0;
    int posCnt = 0;
    for (final x in rets) {
      comp *= (1.0 + x);
      if (comp > peak) peak = comp;
      final ddPct = ((comp - peak) / peak) * 100.0;
      ulcerSq += ddPct * ddPct;
      if (x > 0) posCnt++;
      if (x > mRf) {
        gains += x - mRf;
      } else {
        losses += mRf - x;
      }
    }
    final cagr = math.pow(math.max(1e-9, comp), 12.0 / t).toDouble() - 1.0;
    final mean = rets.reduce((a, b) => a + b) / t;
    final variance = rets.fold<double>(0.0, (s, x) => s + math.pow(x - mean, 2)) / math.max(1, t - 1);
    final stdM = math.sqrt(math.max(1e-12, variance));
    final annVol = stdM * math.sqrt(12.0);

    double m3 = 0.0, m4 = 0.0;
    for (final x in rets) {
      final z = (x - mean) / stdM;
      m3 += z * z * z;
      m4 += z * z * z * z;
    }
    final skew = m3 / t;
    final kurt = (m4 / t) - 3.0;

    final sorted = List<double>.from(rets)..sort();
    final tailCnt = math.max(1, (t * 0.05).ceil());
    final var95 = sorted[math.min(t - 1, tailCnt - 1)];
    final cvar95 = sorted.take(tailCnt).reduce((a, b) => a + b) / tailCnt;

    tailRows.add(TailRiskAssetRow(
      ticker: tickers[i],
      cagr: cagr,
      annualVol: annVol,
      skewness: skew,
      excessKurtosis: kurt,
      var95Monthly: var95,
      cvar95Monthly: cvar95,
      omegaRatio: gains / math.max(1e-6, losses),
      ulcerIndex: math.sqrt(ulcerSq / t),
      winRatePct: (posCnt / t) * 100.0,
      bestMonth: sorted.last,
      worstMonth: sorted.first,
    ));
  }

  final focusIdx = tickers.contains(focusTicker) ? tickers.indexOf(focusTicker) : 0;
  final focusRetsPct = [for (final d in dates) maps[focusIdx][d]! * 100.0];

  return TimeSeriesWorkbenchResult(
    tickers: tickers,
    dates: dates,
    rollingDates: rollingDates,
    rollingWindowMonths: effWin,
    rollingSeries: rollingList,
    tailRiskRows: tailRows,
    focusTicker: tickers[focusIdx],
    focusMonthlyReturnsPct: focusRetsPct,
  );
}
