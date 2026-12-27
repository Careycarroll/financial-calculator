import 'dart:math' as math;
import 'factor_engine.dart';

enum TacticalModel {
  dualMomentum('Dual Momentum (GEM)'),
  movingAverage('Moving Average Timing (SMA / EMA)'),
  momentumRotation('Momentum Rotation (Top-N)'),
  adaptiveAllocation('Adaptive Asset Allocation'),
  targetVolatility('Target Volatility Budgeting'),
  marketValuation('Market Valuation Tilt');

  final String label;
  const TacticalModel(this.label);
}

enum TacticalMaType {
  sma('SMA'),
  ema('EMA');

  final String label;
  const TacticalMaType(this.label);
}

class TacticalSignalEvent {
  final String date;
  final String signalName;
  final bool isDefensive;
  final String details;

  const TacticalSignalEvent({
    required this.date,
    required this.signalName,
    required this.isDefensive,
    required this.details,
  });
}

class TacticalModelComparisonRow {
  final TacticalModel model;
  final double cagr;
  final double volatility;
  final double sharpe;
  final double maxDrawdown;
  final double defensivePct;
  final int switches;

  const TacticalModelComparisonRow({
    required this.model,
    required this.cagr,
    required this.volatility,
    required this.sharpe,
    required this.maxDrawdown,
    required this.defensivePct,
    required this.switches,
  });
}

class TacticalBacktestResult {
  final TacticalModel model;
  final List<String> tickers;
  final String safeHavenLabel;
  final List<String> dates;
  final List<double> tacticalGrowth;
  final List<double> buyHoldGrowth;
  final List<double> benchmarkGrowth;
  final List<double> tacticalDrawdownPct;
  final List<double> buyHoldDrawdownPct;
  final List<double> riskWeightPctSeries;
  final List<double> safeWeightPctSeries;
  final double tacticalCagr;
  final double tacticalVol;
  final double tacticalSharpe;
  final double tacticalSortino;
  final double tacticalMaxDd;
  final double tacticalCalmar;
  final double buyHoldCagr;
  final double buyHoldVol;
  final double buyHoldSharpe;
  final double buyHoldMaxDd;
  final double defensivePct;
  final int switchCount;
  final double annualTurnoverPct;
  final TacticalSignalEvent latestSignal;
  final Map<String, double> latestWeights;
  final List<TacticalSignalEvent> recentEvents;
  final List<TacticalModelComparisonRow> modelComparison;

  const TacticalBacktestResult({
    required this.model,
    required this.tickers,
    required this.safeHavenLabel,
    required this.dates,
    required this.tacticalGrowth,
    required this.buyHoldGrowth,
    required this.benchmarkGrowth,
    required this.tacticalDrawdownPct,
    required this.buyHoldDrawdownPct,
    required this.riskWeightPctSeries,
    required this.safeWeightPctSeries,
    required this.tacticalCagr,
    required this.tacticalVol,
    required this.tacticalSharpe,
    required this.tacticalSortino,
    required this.tacticalMaxDd,
    required this.tacticalCalmar,
    required this.buyHoldCagr,
    required this.buyHoldVol,
    required this.buyHoldSharpe,
    required this.buyHoldMaxDd,
    required this.defensivePct,
    required this.switchCount,
    required this.annualTurnoverPct,
    required this.latestSignal,
    required this.latestWeights,
    required this.recentEvents,
    required this.modelComparison,
  });
}

List<double> _buildPrices(List<double> rets) {
  final prices = <double>[];
  double p = 100.0;
  for (final r in rets) {
    p *= (1.0 + r);
    prices.add(p);
  }
  return prices;
}

List<double> _calcSma(List<double> prices, int lookback) {
  final out = List<double>.filled(prices.length, 0.0);
  for (int i = 0; i < prices.length; i++) {
    final start = math.max(0, i - lookback + 1);
    double s = 0.0;
    for (int j = start; j <= i; j++) {
      s += prices[j];
    }
    out[i] = s / (i - start + 1);
  }
  return out;
}

List<double> _calcEma(List<double> prices, int lookback) {
  final out = List<double>.filled(prices.length, 0.0);
  if (prices.isEmpty) return out;
  final k = 2.0 / (lookback + 1);
  out[0] = prices[0];
  for (int i = 1; i < prices.length; i++) {
    out[i] = prices[i] * k + out[i - 1] * (1.0 - k);
  }
  return out;
}

double _trailingRet(List<double> prices, int idx, int lookback) {
  final prevIdx = idx - lookback;
  if (prevIdx < 0 || prices[prevIdx] <= 0) return 0.0;
  return (prices[idx] / prices[prevIdx]) - 1.0;
}

double _trailingVol(List<double> rets, int idx, int lookback) {
  final start = math.max(0, idx - lookback + 1);
  final len = idx - start + 1;
  if (len < 3) return 0.15;
  double sum = 0.0;
  for (int i = start; i <= idx; i++) {
    sum += rets[i];
  }
  final mean = sum / len;
  double v = 0.0;
  for (int i = start; i <= idx; i++) {
    v += math.pow(rets[i] - mean, 2);
  }
  return math.sqrt(math.max(0.0, v / (len - 1))) * math.sqrt(12.0);
}

({
  Map<String, double> weights,
  String signalName,
  bool isDefensive,
  String details,
}) _evalSignal({
  required TacticalModel model,
  required int monthIdx,
  required List<String> riskTickers,
  required Map<String, List<double>> retsMap,
  required Map<String, List<double>> pricesMap,
  required Map<String, List<double>> smaMap,
  required Map<String, List<double>> emaMap,
  required List<double> safeRets,
  required List<double> safePrices,
  required String safeKey,
  required double annualRf,
  required int lookbackMonths,
  required int topN,
  required TacticalMaType maType,
  required double targetVol,
}) {
  final w = <String, double>{for (final t in riskTickers) t: 0.0, safeKey: 0.0};
  if (monthIdx < lookbackMonths) {
    final eq = 1.0 / riskTickers.length;
    for (final t in riskTickers) {
      w[t] = eq;
    }
    return (
      weights: w,
      signalName: 'INITIALIZING',
      isDefensive: false,
      details: 'Warming up $lookbackMonths-month lookback window (equal weight).',
    );
  }

  final cashRet = math.pow(1.0 + annualRf, lookbackMonths / 12.0).toDouble() - 1.0;

  switch (model) {
    case TacticalModel.dualMomentum:
      final ranked = [
        for (final t in riskTickers)
          (ticker: t, ret: _trailingRet(pricesMap[t]!, monthIdx, lookbackMonths)),
      ]..sort((a, b) => b.ret.compareTo(a.ret));
      final winner = ranked.first;
      if (winner.ret > cashRet && winner.ret > 0) {
        w[winner.ticker] = 1.0;
        return (
          weights: w,
          signalName: 'BULL: ${winner.ticker}',
          isDefensive: false,
          details:
              '${winner.ticker} (+${(winner.ret * 100).toStringAsFixed(1)}%) beat cash (+${(cashRet * 100).toStringAsFixed(1)}%).',
        );
      } else {
        w[safeKey] = 1.0;
        return (
          weights: w,
          signalName: 'DEFENSE: $safeKey',
          isDefensive: true,
          details:
              'Leader ${winner.ticker} (+${(winner.ret * 100).toStringAsFixed(1)}%) trailed hurdle. Rotated 100% to $safeKey.',
        );
      }

    case TacticalModel.movingAverage:
      final baseW = 1.0 / riskTickers.length;
      double riskSum = 0.0;
      int bullCnt = 0;
      for (final t in riskTickers) {
        final px = pricesMap[t]![monthIdx];
        final ma = (maType == TacticalMaType.ema ? emaMap[t]! : smaMap[t]!)[monthIdx];
        if (px > ma) {
          w[t] = baseW;
          riskSum += baseW;
          bullCnt++;
        }
      }
      final safeW = math.max(0.0, 1.0 - riskSum);
      w[safeKey] = safeW;
      final def = safeW > 0.5;
      return (
        weights: w,
        signalName: def ? 'TREND DEFENSE' : 'TREND BULL',
        isDefensive: def,
        details: '$bullCnt/${riskTickers.length} above ${lookbackMonths}M ${maType.label}.',
      );

    case TacticalModel.momentumRotation:
      final ranked = [
        for (final t in riskTickers)
          (ticker: t, ret: _trailingRet(pricesMap[t]!, monthIdx, lookbackMonths)),
      ]..sort((a, b) => b.ret.compareTo(a.ret));
      final effTop = math.min(topN, riskTickers.length);
      final qual = ranked.where((e) => e.ret > cashRet && e.ret > 0).take(effTop).toList();
      if (qual.isNotEmpty) {
        final per = 1.0 / effTop;
        for (final q in qual) {
          w[q.ticker] = per;
        }
        final rem = math.max(0.0, 1.0 - qual.length * per);
        w[safeKey] = rem;
        return (
          weights: w,
          signalName: 'TOP ${qual.length} MOMENTUM',
          isDefensive: rem > 0.4,
          details: 'Holding ${qual.map((q) => q.ticker).join(', ')}.',
        );
      }
      w[safeKey] = 1.0;
      return (
        weights: w,
        signalName: 'FULL DEFENSE',
        isDefensive: true,
        details: 'No assets beat cash hurdle — 100% $safeKey.',
      );

    case TacticalModel.adaptiveAllocation:
      final ranked = [
        for (final t in riskTickers)
          (ticker: t, ret: _trailingRet(pricesMap[t]!, monthIdx, lookbackMonths)),
      ]..sort((a, b) => b.ret.compareTo(a.ret));
      final effTop = math.min(topN, riskTickers.length);
      final sel = ranked.take(effTop).toList();
      double sumInv = 0.0;
      final invs = <({String ticker, double inv})>[];
      for (final s in sel) {
        final v = math.max(0.04, _trailingVol(retsMap[s.ticker]!, monthIdx, lookbackMonths));
        final iv = 1.0 / v;
        sumInv += iv;
        invs.add((ticker: s.ticker, inv: iv));
      }
      for (final item in invs) {
        w[item.ticker] = sumInv > 0 ? item.inv / sumInv : 1.0 / effTop;
      }
      return (
        weights: w,
        signalName: 'ADAPTIVE RISK PARITY',
        isDefensive: false,
        details: 'Top $effTop momentum weighted by inverse volatility.',
      );

    case TacticalModel.targetVolatility:
      final primary = riskTickers.first;
      final tVol = _trailingVol(retsMap[primary]!, monthIdx, lookbackMonths);
      final rw = (tVol > 0 ? targetVol / tVol : 1.0).clamp(0.10, 1.0);
      final sw = 1.0 - rw;
      w[primary] = rw;
      w[safeKey] = sw;
      final def = sw > 0.4;
      return (
        weights: w,
        signalName: def ? 'VOL DEFENSE' : 'VOL INVESTED',
        isDefensive: def,
        details: 'Realized ${(tVol * 100).toStringAsFixed(1)}% vs ${(targetVol * 100).toStringAsFixed(1)}% target.',
      );

    case TacticalModel.marketValuation:
      final primary = riskTickers.first;
      final lb = math.min(monthIdx, 36);
      final ret3Y = _trailingRet(pricesMap[primary]!, monthIdx, lb);
      double eqW = 0.60;
      String sig = 'VALUATION NEUTRAL (60%)';
      if (ret3Y < -0.10) {
        eqW = 0.85;
        sig = 'VALUE DISCOUNT (85%)';
      } else if (ret3Y > 0.60) {
        eqW = 0.35;
        sig = 'EUPHORIA TRIM (35%)';
      }
      w[primary] = eqW;
      w[safeKey] = 1.0 - eqW;
      return (
        weights: w,
        signalName: sig,
        isDefensive: eqW < 0.5,
        details: '3Y cumulative return ${(ret3Y * 100).toStringAsFixed(1)}% -> ${(eqW * 100).toStringAsFixed(0)}% $primary.',
      );
  }
}

/// Pure helper exposing tactical signal evaluation strictly at [signalMonthIdx]
/// so [walk_forward_engine.dart] can lag signals by 1 month (`t - 1`) for
/// zero-look-ahead out-of-sample validation (#301).
({
  Map<String, double> weights,
  String signalName,
  bool isDefensive,
  String details,
}) evaluateTacticalSignalAt({
  required TacticalModel model,
  required int signalMonthIdx,
  required List<String> riskTickers,
  required Map<String, List<double>> retsMap,
  required Map<String, List<double>> pricesMap,
  required List<double> safeRets,
  required String safeKey,
  required double annualRf,
  required int lookbackMonths,
  required int topN,
  required TacticalMaType maType,
  required double targetVol,
}) {
  // Slice strictly through signalMonthIdx so future prices cannot leak into EMA/SMA.
  final end = signalMonthIdx + 1;
  final slicedPrices = <String, List<double>>{
    for (final k in riskTickers) k: pricesMap[k]!.sublist(0, end),
  };
  final slicedRets = <String, List<double>>{
    for (final k in riskTickers) k: retsMap[k]!.sublist(0, end),
  };
  final smaMap = <String, List<double>>{
    for (final k in riskTickers) k: _calcSma(slicedPrices[k]!, lookbackMonths),
  };
  final emaMap = <String, List<double>>{
    for (final k in riskTickers) k: _calcEma(slicedPrices[k]!, lookbackMonths),
  };
  final slicedSafeRets = safeRets.sublist(0, end);
  final slicedSafePrices = _buildPrices(slicedSafeRets);

  return _evalSignal(
    model: model,
    monthIdx: signalMonthIdx,
    riskTickers: riskTickers,
    retsMap: slicedRets,
    pricesMap: slicedPrices,
    smaMap: smaMap,
    emaMap: emaMap,
    safeRets: slicedSafeRets,
    safePrices: slicedSafePrices,
    safeKey: safeKey,
    annualRf: annualRf,
    lookbackMonths: lookbackMonths,
    topN: topN,
    maType: maType,
    targetVol: targetVol,
  );
}

TacticalBacktestResult runTacticalBacktest({
  required List<FactorFund> riskFunds,
  FactorFund? safeHavenFund,
  FactorFund? benchmark,
  TacticalModel model = TacticalModel.dualMomentum,
  TacticalMaType maType = TacticalMaType.sma,
  int lookbackMonths = 12,
  int topN = 2,
  double targetVolPct = 10.0,
  double annualRf = 0.03,
  double transactionCostBps = 10.0,
  int? maxMonths,
  bool compareAllModels = true,
}) {
  if (riskFunds.isEmpty) {
    throw StateError('Select at least 1 risk asset for tactical allocation.');
  }

  final maps = [
    for (final f in riskFunds) {for (final r in f.returns) r.date: r.ret},
  ];
  var dates = maps.first.keys.where((d) => maps.every((m) => m.containsKey(d))).toList()..sort();
  if (maxMonths != null && dates.length > maxMonths) {
    dates = dates.sublist(dates.length - maxMonths);
  }
  final t = dates.length;
  if (t < 12) {
    throw StateError('Need at least 12 overlapping months (found $t).');
  }

  final tickers = [for (final f in riskFunds) f.ticker];
  final retsMap = <String, List<double>>{
    for (int i = 0; i < riskFunds.length; i++)
      tickers[i]: [for (final d in dates) maps[i][d]!],
  };
  final pricesMap = <String, List<double>>{
    for (final k in tickers) k: _buildPrices(retsMap[k]!),
  };
  final smaMap = <String, List<double>>{
    for (final k in tickers) k: _calcSma(pricesMap[k]!, lookbackMonths),
  };
  final emaMap = <String, List<double>>{
    for (final k in tickers) k: _calcEma(pricesMap[k]!, lookbackMonths),
  };

  final safeKey = safeHavenFund?.ticker ?? 'CASH';
  final safeMap = safeHavenFund != null
      ? {for (final r in safeHavenFund.returns) r.date: r.ret}
      : <String, double>{};
  final mRf = math.pow(1.0 + annualRf, 1.0 / 12.0).toDouble() - 1.0;
  final safeRets = [for (final d in dates) safeMap[d] ?? mRf];
  final safePrices = _buildPrices(safeRets);

  final benchMap = benchmark != null
      ? {for (final r in benchmark.returns) r.date: r.ret}
      : <String, double>{};
  final benchRets = [
    for (int m = 0; m < t; m++)
      benchMap[dates[m]] ?? (tickers.fold<double>(0.0, (s, k) => s + retsMap[k]![m]) / tickers.length),
  ];

  ({
    List<double> growth,
    List<double> ddPct,
    List<double> riskWSeries,
    List<double> safeWSeries,
    double cagr,
    double vol,
    double sharpe,
    double sortino,
    double maxDd,
    double defPct,
    int switches,
    double turnoverAnn,
    TacticalSignalEvent latest,
    Map<String, double> latestWeights,
    List<TacticalSignalEvent> events,
  }) simulate(TacticalModel mTarget) {
    final growth = <double>[];
    final ddPct = <double>[];
    final riskWSeries = <double>[];
    final safeWSeries = <double>[];
    final portRets = <double>[];
    final events = <TacticalSignalEvent>[];

    double g = 10000.0;
    double peak = 10000.0;
    double maxDd = 0.0;
    int defMonths = 0;
    int switches = 0;
    double totalTurn = 0.0;

    Map<String, double> prevW = {for (final k in tickers) k: 1.0 / tickers.length, safeKey: 0.0};
    String prevSig = '';
    TacticalSignalEvent latestEv = TacticalSignalEvent(
      date: dates.first,
      signalName: 'INIT',
      isDefensive: false,
      details: '',
    );

    for (int i = 0; i < t; i++) {
      final sig = _evalSignal(
        model: mTarget,
        monthIdx: i,
        riskTickers: tickers,
        retsMap: retsMap,
        pricesMap: pricesMap,
        smaMap: smaMap,
        emaMap: emaMap,
        safeRets: safeRets,
        safePrices: safePrices,
        safeKey: safeKey,
        annualRf: annualRf,
        lookbackMonths: lookbackMonths,
        topN: topN,
        maType: maType,
        targetVol: targetVolPct / 100.0,
      );

      double turn = 0.0;
      for (final key in {...prevW.keys, ...sig.weights.keys}) {
        turn += ((sig.weights[key] ?? 0.0) - (prevW[key] ?? 0.0)).abs();
      }
      turn *= 0.5;
      totalTurn += turn;

      double rMonth = (sig.weights[safeKey] ?? 0.0) * safeRets[i];
      for (final tk in tickers) {
        rMonth += (sig.weights[tk] ?? 0.0) * retsMap[tk]![i];
      }
      rMonth -= turn * (transactionCostBps / 10000.0);

      portRets.add(rMonth);
      g *= (1.0 + rMonth);
      if (g > peak) peak = g;
      final dd = (g - peak) / peak;
      if (dd < maxDd) maxDd = dd;
      growth.add(g);
      ddPct.add(dd * 100.0);

      final safeW = sig.weights[safeKey] ?? 0.0;
      safeWSeries.add(safeW * 100.0);
      riskWSeries.add((1.0 - safeW) * 100.0);

      if (sig.isDefensive) defMonths++;
      final ev = TacticalSignalEvent(
        date: dates[i],
        signalName: sig.signalName,
        isDefensive: sig.isDefensive,
        details: sig.details,
      );
      if (sig.signalName != prevSig) {
        if (prevSig.isNotEmpty) switches++;
        events.add(ev);
        prevSig = sig.signalName;
      }
      latestEv = ev;
      prevW = sig.weights;
    }

    final cagr = math.pow(math.max(1e-9, g / 10000.0), 12.0 / t).toDouble() - 1.0;
    final mean = portRets.reduce((a, b) => a + b) / t;
    final v = portRets.fold<double>(0.0, (s, r) => s + math.pow(r - mean, 2)) / math.max(1, t - 1);
    final vol = math.sqrt(math.max(1e-12, v)) * math.sqrt(12.0);
    final sharpe = (cagr - annualRf) / vol;
    final dv = portRets.fold<double>(0.0, (s, r) {
          final d = math.min(0.0, r - mRf);
          return s + d * d;
        }) /
        t;
    final downDev = math.sqrt(math.max(1e-10, dv)) * math.sqrt(12.0);
    final sortino = (cagr - annualRf) / downDev;

    return (
      growth: growth,
      ddPct: ddPct,
      riskWSeries: riskWSeries,
      safeWSeries: safeWSeries,
      cagr: cagr,
      vol: vol,
      sharpe: sharpe,
      sortino: sortino,
      maxDd: maxDd,
      defPct: (defMonths / t) * 100.0,
      switches: switches,
      turnoverAnn: (totalTurn / (t / 12.0)) * 100.0,
      latest: latestEv,
      latestWeights: prevW,
      events: events.reversed.take(12).toList(),
    );
  }

  final active = simulate(model);

  // Equal-weight Buy & Hold baseline + Benchmark growth
  final bhGrowth = <double>[];
  final bhDdPct = <double>[];
  final mktGrowth = <double>[];
  final bhRets = <double>[];
  double bg = 10000.0, bPeak = 10000.0, bhMaxDd = 0.0, mg = 10000.0;
  for (int i = 0; i < t; i++) {
    final r = tickers.fold<double>(0.0, (s, k) => s + retsMap[k]![i]) / tickers.length;
    bhRets.add(r);
    bg *= (1.0 + r);
    mg *= (1.0 + benchRets[i]);
    if (bg > bPeak) bPeak = bg;
    final dd = (bg - bPeak) / bPeak;
    if (dd < bhMaxDd) bhMaxDd = dd;
    bhGrowth.add(bg);
    bhDdPct.add(dd * 100.0);
    mktGrowth.add(mg);
  }
  final bhCagr = math.pow(math.max(1e-9, bg / 10000.0), 12.0 / t).toDouble() - 1.0;
  final bhMean = bhRets.reduce((a, b) => a + b) / t;
  final bhVar = bhRets.fold<double>(0.0, (s, r) => s + math.pow(r - bhMean, 2)) / math.max(1, t - 1);
  final bhVol = math.sqrt(math.max(1e-12, bhVar)) * math.sqrt(12.0);
  final bhSharpe = (bhCagr - annualRf) / bhVol;

  final compRows = <TacticalModelComparisonRow>[];
  if (compareAllModels) {
    for (final m in TacticalModel.values) {
      final sim = m == model ? active : simulate(m);
      compRows.add(TacticalModelComparisonRow(
        model: m,
        cagr: sim.cagr,
        volatility: sim.vol,
        sharpe: sim.sharpe,
        maxDrawdown: sim.maxDd,
        defensivePct: sim.defPct,
        switches: sim.switches,
      ));
    }
  }

  return TacticalBacktestResult(
    model: model,
    tickers: tickers,
    safeHavenLabel: safeKey,
    dates: dates,
    tacticalGrowth: active.growth,
    buyHoldGrowth: bhGrowth,
    benchmarkGrowth: mktGrowth,
    tacticalDrawdownPct: active.ddPct,
    buyHoldDrawdownPct: bhDdPct,
    riskWeightPctSeries: active.riskWSeries,
    safeWeightPctSeries: active.safeWSeries,
    tacticalCagr: active.cagr,
    tacticalVol: active.vol,
    tacticalSharpe: active.sharpe,
    tacticalSortino: active.sortino,
    tacticalMaxDd: active.maxDd,
    tacticalCalmar: active.maxDd.abs() > 1e-4 ? active.cagr / active.maxDd.abs() : 0.0,
    buyHoldCagr: bhCagr,
    buyHoldVol: bhVol,
    buyHoldSharpe: bhSharpe,
    buyHoldMaxDd: bhMaxDd,
    defensivePct: active.defPct,
    switchCount: active.switches,
    annualTurnoverPct: active.turnoverAnn,
    latestSignal: active.latest,
    latestWeights: active.latestWeights,
    recentEvents: active.events,
    modelComparison: compRows,
  );
}
