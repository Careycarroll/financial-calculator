import 'dart:math' as math;

import 'market_db.dart';

class BacktestResult {
  final List<String> dates;
  final List<double> portfolioValues;
  final List<double> benchmarkValues;
  final double initialCapital;
  final double totalContributed;
  final double finalValue;
  final double totalReturnPct;
  final double cagrPct;
  final double maxDrawdownPct;
  final double annVolPct;
  final double sharpe;
  final double sortino;
  final double calmar;
  final int maxDrawdownDurationDays;
  final double? beta;
  final double? alphaPct;
  final double costDragUsd;

  const BacktestResult({
    required this.dates,
    required this.portfolioValues,
    required this.benchmarkValues,
    required this.initialCapital,
    required this.totalContributed,
    required this.finalValue,
    required this.totalReturnPct,
    required this.cagrPct,
    required this.maxDrawdownPct,
    required this.annVolPct,
    required this.sharpe,
    this.sortino = 0.0,
    this.calmar = 0.0,
    this.maxDrawdownDurationDays = 0,
    this.beta,
    this.alphaPct,
    this.costDragUsd = 0.0,
  });
}

class BacktestEngine {
  /// Runs a local portfolio backtest using aligned daily closes from SQLite.
  /// [strategy]: 'hold' | 'rebal_annual' | 'dca_monthly'
  static Future<BacktestResult?> run({
    required MarketDb db,
    required Map<String, double> weights, // symbol -> weight (sums to ~1.0)
    required String strategy,
    String? startDate,
    String? endDate,
    double initialCapital = 10000.0,
    double monthlyContribution = 500.0,
    String benchmarkSymbol = 'SPY',
    double slippageBps = 5.0,
  }) async {
    final totalW = weights.values.fold(0.0, (a, b) => a + b);
    if (weights.isEmpty || totalW <= 0) return null;
    final normW = {for (final e in weights.entries) e.key: e.value / totalW};

    final seriesMap = <String, Map<String, double>>{};
    for (final sym in {...normW.keys, benchmarkSymbol}) {
      final pts = await db.getSeries(sym, 'ticker');
      final m = <String, double>{};
      for (final p in pts) {
        if (startDate != null && p.date.compareTo(startDate) < 0) continue;
        if (endDate != null && p.date.compareTo(endDate) > 0) continue;
        m[p.date] = p.value;
      }
      if (m.isNotEmpty) seriesMap[sym] = m;
    }

    final activeSyms = normW.keys.where((s) => seriesMap.containsKey(s)).toList();
    if (activeSyms.isEmpty) return null;

    // Intersect dates across active holdings
    Set<String> common = seriesMap[activeSyms.first]!.keys.toSet();
    for (int i = 1; i < activeSyms.length; i++) {
      common = common.intersection(seriesMap[activeSyms[i]]!.keys.toSet());
    }
    final dates = common.toList()..sort();
    if (dates.length < 5) return null;

    // Normalize weights across only available symbols
    final availWTotal = activeSyms.fold(0.0, (a, s) => a + (normW[s] ?? 0));
    final w = {for (final s in activeSyms) s: (normW[s] ?? 0) / availWTotal};

    final shares = <String, double>{};
    double contributed = initialCapital;
    final firstDate = dates.first;
    for (final s in activeSyms) {
      final px = seriesMap[s]![firstDate]!;
      shares[s] = px > 0 ? (initialCapital * w[s]!) / px : 0.0;
    }

    final benchMap = seriesMap[benchmarkSymbol];
    double? benchShares;
    if (benchMap != null && benchMap[firstDate] != null && benchMap[firstDate]! > 0) {
      benchShares = initialCapital / benchMap[firstDate]!;
    }
    double lastBenchVal = initialCapital;
    double costDragUsd = 0.0;
    final costRate = slippageBps / 10000.0;

    final portVals = <double>[];
    final benchVals = <double>[];
    String lastYear = firstDate.substring(0, 4);
    String lastMonth = firstDate.substring(0, 7);

    for (int i = 0; i < dates.length; i++) {
      final d = dates[i];
      final yr = d.substring(0, 4);
      final mo = d.substring(0, 7);

      double val = 0.0;
      for (final s in activeSyms) {
        val += shares[s]! * seriesMap[s]![d]!;
      }

      if (i > 0 && strategy == 'rebal_annual' && yr != lastYear) {
        lastYear = yr;
        double turnover = 0.0;
        for (final s in activeSyms) {
          final px = seriesMap[s]![d]!;
          final curVal = shares[s]! * px;
          final tgtVal = val * w[s]!;
          turnover += (tgtVal - curVal).abs();
        }
        final tradeCost = (turnover * 0.5) * costRate;
        costDragUsd += tradeCost;
        val = math.max(0.0, val - tradeCost);
        for (final s in activeSyms) {
          final px = seriesMap[s]![d]!;
          shares[s] = px > 0 ? (val * w[s]!) / px : 0.0;
        }
      } else if (i > 0 && strategy == 'dca_monthly' && mo != lastMonth) {
        lastMonth = mo;
        final tradeCost = monthlyContribution * costRate;
        costDragUsd += tradeCost;
        final netContrib = math.max(0.0, monthlyContribution - tradeCost);
        contributed += monthlyContribution;
        for (final s in activeSyms) {
          final px = seriesMap[s]![d]!;
          if (px > 0) {
            shares[s] = shares[s]! + (netContrib * w[s]!) / px;
          }
        }
        val += netContrib;
        if (benchShares != null && benchMap?[d] != null && benchMap![d]! > 0) {
          benchShares += monthlyContribution / benchMap[d]!;
        }
      }

      portVals.add(val);
      if (benchShares != null && benchMap?[d] != null) {
        lastBenchVal = benchShares * benchMap![d]!;
      }
      benchVals.add(lastBenchVal);
    }

    final finalVal = portVals.last;
    final totalRetPct = contributed > 0 ? ((finalVal / contributed) - 1.0) * 100.0 : 0.0;
    final years = math.max(1.0 / 252.0, dates.length / 252.0);
    final cagrPct = (finalVal > 0 && contributed > 0)
        ? (math.pow(finalVal / contributed, 1.0 / years).toDouble() - 1.0) * 100.0
        : 0.0;

    double peak = portVals.first;
    double maxDd = 0.0;
    int curDdDays = 0;
    int maxDdDays = 0;
    for (final v in portVals) {
      if (v >= peak) {
        peak = v;
        curDdDays = 0;
      } else {
        curDdDays++;
        if (curDdDays > maxDdDays) maxDdDays = curDdDays;
        if (peak > 0) {
          final dd = ((v / peak) - 1.0) * 100.0;
          if (dd < maxDd) maxDd = dd;
        }
      }
    }

    final rets = <double>[];
    final benchRets = <double>[];
    for (int i = 1; i < portVals.length; i++) {
      final p = portVals[i - 1];
      final b = benchVals[i - 1];
      if (p > 0) {
        rets.add((portVals[i] / p) - 1.0);
        benchRets.add(b > 0 ? (benchVals[i] / b) - 1.0 : 0.0);
      }
    }
    double annVol = 0.0;
    double sharpe = 0.0;
    double sortino = 0.0;
    double? beta;
    double? alphaPct;
    const rfDaily = 0.04 / 252.0;

    if (rets.length >= 10) {
      final mean = rets.reduce((a, b) => a + b) / rets.length;
      double sumSq = 0.0;
      double downSq = 0.0;
      for (final r in rets) {
        final d = r - mean;
        sumSq += d * d;
        final dn = r - rfDaily;
        if (dn < 0) downSq += dn * dn;
      }
      final sd = math.sqrt(sumSq / (rets.length - 1));
      final downSd = math.sqrt(downSq / rets.length);
      annVol = sd * math.sqrt(252) * 100.0;
      if (sd > 0) {
        sharpe = ((mean - rfDaily) / sd) * math.sqrt(252);
      }
      if (downSd > 0) {
        sortino = ((mean - rfDaily) / downSd) * math.sqrt(252);
      }

      if (benchRets.length == rets.length) {
        final bMean = benchRets.reduce((a, b) => a + b) / benchRets.length;
        double cov = 0.0;
        double bVar = 0.0;
        for (int i = 0; i < rets.length; i++) {
          final db = benchRets[i] - bMean;
          cov += (rets[i] - mean) * db;
          bVar += db * db;
        }
        if (bVar > 1e-12) {
          beta = cov / bVar;
          alphaPct = ((mean - rfDaily) - beta * (bMean - rfDaily)) * 252 * 100.0;
        }
      }
    }

    final calmar = maxDd < 0 ? cagrPct / maxDd.abs() : 0.0;

    return BacktestResult(
      dates: dates,
      portfolioValues: portVals,
      benchmarkValues: benchVals,
      initialCapital: initialCapital,
      totalContributed: contributed,
      finalValue: finalVal,
      totalReturnPct: totalRetPct,
      cagrPct: cagrPct,
      maxDrawdownPct: maxDd,
      annVolPct: annVol,
      sharpe: sharpe,
      sortino: sortino,
      calmar: calmar,
      maxDrawdownDurationDays: maxDdDays,
      beta: beta,
      alphaPct: alphaPct,
      costDragUsd: costDragUsd,
    );
  }
}
