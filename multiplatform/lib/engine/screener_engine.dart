import 'dart:math' as math;
import 'capm_engine.dart';
import 'factor_engine.dart';
import 'pca_engine.dart';

enum ScreenerSortField {
  ticker('Ticker'),
  months('Months'),
  cagr('Full CAGR'),
  annualVol('Volatility'),
  sharpe('Sharpe Ratio'),
  sortino('Sortino Ratio'),
  calmar('Calmar Ratio'),
  maxDrawdown('Max DD'),
  beta('Beta'),
  alpha('CAPM Alpha'),
  infoRatio('Info Ratio'),
  upCapture('Up Capture'),
  downCapture('Down Capture'),
  trailing1Y('1Y Return'),
  trailing3Y('3Y Return'),
  trailing5Y('5Y Return'),
  qualityScore('Quality Score');

  final String label;
  const ScreenerSortField(this.label);
}

enum CorrelationRegime {
  all('All Months'),
  down('Down Months (< 0%)'),
  up('Up Months (>= 0%)'),
  stress('Stress (Worst 25%)');

  final String label;
  const CorrelationRegime(this.label);
}

class FundScreenRow {
  final String ticker;
  final String name;
  final int months;
  final double cagr;
  final double annualVol;
  final double sharpe;
  final double sortino;
  final double calmar;
  final double maxDrawdown;
  final double beta;
  final double alpha;
  final double infoRatio;
  final double? upCapture;
  final double? downCapture;
  final double? trailing1Y;
  final double? trailing3Y;
  final double? trailing5Y;
  final double qualityScore;

  const FundScreenRow({
    required this.ticker,
    required this.name,
    required this.months,
    required this.cagr,
    required this.annualVol,
    required this.sharpe,
    required this.sortino,
    required this.calmar,
    required this.maxDrawdown,
    required this.beta,
    required this.alpha,
    required this.infoRatio,
    this.upCapture,
    this.downCapture,
    this.trailing1Y,
    this.trailing3Y,
    this.trailing5Y,
    this.qualityScore = 50.0,
  });

  FundScreenRow copyWith({double? qualityScore}) {
    return FundScreenRow(
      ticker: ticker,
      name: name,
      months: months,
      cagr: cagr,
      annualVol: annualVol,
      sharpe: sharpe,
      sortino: sortino,
      calmar: calmar,
      maxDrawdown: maxDrawdown,
      beta: beta,
      alpha: alpha,
      infoRatio: infoRatio,
      upCapture: upCapture,
      downCapture: downCapture,
      trailing1Y: trailing1Y,
      trailing3Y: trailing3Y,
      trailing5Y: trailing5Y,
      qualityScore: qualityScore ?? this.qualityScore,
    );
  }
}

class CorrelationPairRow {
  final String assetA;
  final String assetB;
  final double correlation;
  final double? fullSampleCorrelation;

  const CorrelationPairRow({
    required this.assetA,
    required this.assetB,
    required this.correlation,
    this.fullSampleCorrelation,
  });
}

class CorrelationBreakdownResult {
  final List<String> tickers;
  final List<List<double>> corrMatrix;
  final List<CorrelationPairRow> lowestPairs;
  final List<CorrelationPairRow> highestPairs;
  final int sampleMonths;
  final int fullSampleMonths;
  final double effectiveBets;
  final double avgPairwiseCorr;
  final List<String> rollingDates;
  final List<double> rollingAvgCorr;
  final List<double> rollingBestPairCorr;
  final List<double> rollingWorstPairCorr;
  final String? bestPairLabel;
  final String? worstPairLabel;

  const CorrelationBreakdownResult({
    required this.tickers,
    required this.corrMatrix,
    required this.lowestPairs,
    required this.highestPairs,
    required this.sampleMonths,
    required this.fullSampleMonths,
    required this.effectiveBets,
    required this.avgPairwiseCorr,
    required this.rollingDates,
    required this.rollingAvgCorr,
    required this.rollingBestPairCorr,
    required this.rollingWorstPairCorr,
    this.bestPairLabel,
    this.worstPairLabel,
  });
}

List<FundScreenRow> screenAndRankFunds({
  required List<FactorFund> funds,
  required FactorFund benchmark,
  double annualRf = 0.03,
  double minSharpe = -10.0,
  double maxDrawdownAbsPct = 100.0,
  double? maxVolPct,
  int minMonths = 12,
  int? maxMonths,
  String searchQuery = '',
  Set<String>? onlyTickers,
  ScreenerSortField sortBy = ScreenerSortField.sharpe,
  bool sortAscending = false,
}) {
  final benchMap = {for (final r in benchmark.returns) r.date: r.ret};
  final query = searchQuery.trim().toUpperCase();
  final rows = <FundScreenRow>[];

  for (final f in funds) {
    if (onlyTickers != null && !onlyTickers.contains(f.ticker)) continue;
    if (query.isNotEmpty &&
        !f.ticker.toUpperCase().contains(query) &&
        !f.name.toUpperCase().contains(query)) {
      continue;
    }

    var pts = List<MonthlyReturnPoint>.from(f.returns)
      ..sort((a, b) => a.date.compareTo(b.date));
    if (maxMonths != null && pts.length > maxMonths) {
      pts = pts.sublist(pts.length - maxMonths);
    }
    if (pts.length < math.max(3, minMonths)) continue;

    final rets = [for (final p in pts) p.ret];
    final n = rets.length;
    double comp = 1.0;
    double peak = 1.0;
    double maxDd = 0.0;
    for (final r in rets) {
      comp *= (1.0 + r);
      if (comp > peak) peak = comp;
      final dd = (comp - peak) / peak;
      if (dd < maxDd) maxDd = dd;
    }
    final cagr = math.pow(math.max(1e-9, comp), 12.0 / n).toDouble() - 1.0;
    final mean = rets.reduce((a, b) => a + b) / n;
    final varM = rets.fold<double>(0.0, (s, r) => s + math.pow(r - mean, 2)) /
        math.max(1, n - 1);
    final vol = math.sqrt(math.max(0.0, varM)) * math.sqrt(12.0);
    final sharpe = vol > 1e-4 ? (cagr - annualRf) / vol : 0.0;
    final calmar = maxDd.abs() > 1e-4 ? cagr / maxDd.abs() : 0.0;

    final mRf = annualRf / 12.0;
    final downVar = rets.fold<double>(0.0, (s, r) {
          final d = math.min(0.0, r - mRf);
          return s + d * d;
        }) /
        n;
    final downDev = math.sqrt(downVar) * math.sqrt(12.0);
    final sortino = downDev > 1e-4 ? (cagr - annualRf) / downDev : 0.0;

    // CAPM beta, alpha, Info Ratio, and Up/Down Capture vs benchmark
    final pairs = [
      for (final p in pts)
        if (benchMap.containsKey(p.date))
          AlignedReturnPair(date: p.date, rFund: p.ret, rBench: benchMap[p.date]!),
    ];
    double beta = 1.0;
    double alpha = 0.0;
    double infoRatio = 0.0;
    double? upCapture;
    double? downCapture;
    if (pairs.length >= 6) {
      try {
        final capm = runCapmRegression(pairs, annualRf: annualRf);
        beta = capm.beta;
        alpha = capm.annualizedAlpha;
      } catch (_) {}

      final active = [for (final p in pairs) p.rFund - p.rBench];
      final meanActive = active.reduce((a, b) => a + b) / active.length;
      final varActive = active.fold<double>(
            0.0,
            (s, a) => s + math.pow(a - meanActive, 2),
          ) /
          math.max(1, active.length - 1);
      final te = math.sqrt(math.max(0.0, varActive)) * math.sqrt(12.0);
      if (te > 1e-4) {
        infoRatio = (meanActive * 12.0) / te;
      }

      final upPairs = pairs.where((p) => p.rBench > 0).toList();
      if (upPairs.length >= 3) {
        double fComp = 1.0;
        double bComp = 1.0;
        for (final p in upPairs) {
          fComp *= (1.0 + p.rFund);
          bComp *= (1.0 + p.rBench);
        }
        final fAnn = math.pow(math.max(1e-9, fComp), 12.0 / upPairs.length).toDouble() - 1.0;
        final bAnn = math.pow(math.max(1e-9, bComp), 12.0 / upPairs.length).toDouble() - 1.0;
        if (bAnn.abs() > 1e-4) upCapture = fAnn / bAnn;
      }

      final downPairs = pairs.where((p) => p.rBench < 0).toList();
      if (downPairs.length >= 3) {
        double fComp = 1.0;
        double bComp = 1.0;
        for (final p in downPairs) {
          fComp *= (1.0 + p.rFund);
          bComp *= (1.0 + p.rBench);
        }
        final fAnn = math.pow(math.max(1e-9, fComp), 12.0 / downPairs.length).toDouble() - 1.0;
        final bAnn = math.pow(math.max(1e-9, bComp), 12.0 / downPairs.length).toDouble() - 1.0;
        if (bAnn.abs() > 1e-4) downCapture = fAnn / bAnn;
      }
    }

    double? trailing(int months) {
      if (n < months) return null;
      double g = 1.0;
      for (int i = n - months; i < n; i++) {
        g *= (1.0 + rets[i]);
      }
      return months <= 12
          ? (g - 1.0)
          : (math.pow(math.max(1e-9, g), 12.0 / months).toDouble() - 1.0);
    }

    if (sharpe < minSharpe) continue;
    if ((maxDd.abs() * 100.0) > maxDrawdownAbsPct) continue;
    if (maxVolPct != null && (vol * 100.0) > maxVolPct) continue;

    rows.add(FundScreenRow(
      ticker: f.ticker,
      name: f.name,
      months: n,
      cagr: cagr,
      annualVol: vol,
      sharpe: sharpe,
      sortino: sortino,
      calmar: calmar,
      maxDrawdown: maxDd,
      beta: beta,
      alpha: alpha,
      infoRatio: infoRatio,
      upCapture: upCapture,
      downCapture: downCapture,
      trailing1Y: trailing(12),
      trailing3Y: trailing(36),
      trailing5Y: trailing(60),
    ));
  }

  // Cross-sectional composite quality percentile (0-100) across Sharpe, Sortino, Calmar, Alpha.
  if (rows.length > 1) {
    List<double> pctRanks(List<double> vals) {
      final idx = List<int>.generate(vals.length, (i) => i)
        ..sort((a, b) => vals[a].compareTo(vals[b]));
      final out = List<double>.filled(vals.length, 50.0);
      for (int r = 0; r < idx.length; r++) {
        out[idx[r]] = (r / (vals.length - 1)) * 100.0;
      }
      return out;
    }

    final rSharpe = pctRanks([for (final r in rows) r.sharpe]);
    final rSortino = pctRanks([for (final r in rows) r.sortino]);
    final rCalmar = pctRanks([for (final r in rows) r.calmar]);
    final rAlpha = pctRanks([for (final r in rows) r.alpha]);
    for (int i = 0; i < rows.length; i++) {
      rows[i] = rows[i].copyWith(
        qualityScore: (rSharpe[i] + rSortino[i] + rCalmar[i] + rAlpha[i]) / 4.0,
      );
    }
  } else if (rows.length == 1) {
    rows[0] = rows[0].copyWith(qualityScore: 100.0);
  }

  int cmpNullable(double? a, double? b) {
    if (a == null && b == null) return 0;
    if (a == null) return 1;
    if (b == null) return -1;
    final cmp = a.compareTo(b);
    return sortAscending ? cmp : -cmp;
  }

  rows.sort((a, b) {
    switch (sortBy) {
      case ScreenerSortField.trailing1Y:
        return cmpNullable(a.trailing1Y, b.trailing1Y);
      case ScreenerSortField.trailing3Y:
        return cmpNullable(a.trailing3Y, b.trailing3Y);
      case ScreenerSortField.trailing5Y:
        return cmpNullable(a.trailing5Y, b.trailing5Y);
      case ScreenerSortField.upCapture:
        return cmpNullable(a.upCapture, b.upCapture);
      case ScreenerSortField.downCapture:
        return cmpNullable(a.downCapture, b.downCapture);
      default:
        break;
    }
    final int cmp;
    switch (sortBy) {
      case ScreenerSortField.ticker:
        cmp = a.ticker.compareTo(b.ticker);
      case ScreenerSortField.months:
        cmp = a.months.compareTo(b.months);
      case ScreenerSortField.cagr:
        cmp = a.cagr.compareTo(b.cagr);
      case ScreenerSortField.annualVol:
        cmp = a.annualVol.compareTo(b.annualVol);
      case ScreenerSortField.sharpe:
        cmp = a.sharpe.compareTo(b.sharpe);
      case ScreenerSortField.sortino:
        cmp = a.sortino.compareTo(b.sortino);
      case ScreenerSortField.calmar:
        cmp = a.calmar.compareTo(b.calmar);
      case ScreenerSortField.maxDrawdown:
        cmp = a.maxDrawdown.compareTo(b.maxDrawdown);
      case ScreenerSortField.beta:
        cmp = a.beta.compareTo(b.beta);
      case ScreenerSortField.alpha:
        cmp = a.alpha.compareTo(b.alpha);
      case ScreenerSortField.infoRatio:
        cmp = a.infoRatio.compareTo(b.infoRatio);
      case ScreenerSortField.qualityScore:
        cmp = a.qualityScore.compareTo(b.qualityScore);
      case ScreenerSortField.trailing1Y:
      case ScreenerSortField.trailing3Y:
      case ScreenerSortField.trailing5Y:
      case ScreenerSortField.upCapture:
      case ScreenerSortField.downCapture:
        cmp = 0;
    }
    return sortAscending ? cmp : -cmp;
  });

  return rows;
}

double _pearsonCorr(List<double> x, List<double> y) {
  final n = x.length;
  if (n < 2) return 0.0;
  final mx = x.reduce((a, b) => a + b) / n;
  final my = y.reduce((a, b) => a + b) / n;
  double num = 0.0;
  double dx2 = 0.0;
  double dy2 = 0.0;
  for (int i = 0; i < n; i++) {
    final dx = x[i] - mx;
    final dy = y[i] - my;
    num += dx * dy;
    dx2 += dx * dx;
    dy2 += dy * dy;
  }
  final denom = math.sqrt(dx2 * dy2);
  if (denom < 1e-12) return 0.0;
  return (num / denom).clamp(-1.0, 1.0);
}

List<List<double>> _corrMatrixFromSeries(List<List<double>> series) {
  final m = series.length;
  final mat = List.generate(m, (_) => List<double>.filled(m, 0.0));
  for (int i = 0; i < m; i++) {
    mat[i][i] = 1.0;
    for (int j = i + 1; j < m; j++) {
      final c = _pearsonCorr(series[i], series[j]);
      mat[i][j] = c;
      mat[j][i] = c;
    }
  }
  return mat;
}

double _effectiveBetsFromCorr(List<List<double>> corr) {
  final n = corr.length;
  if (n <= 1) return n.toDouble();
  final jac = jacobiEigenvalues(corr);
  final pos = [for (final ev in jac.eigenvalues) math.max(0.0, ev)];
  final total = pos.fold<double>(0.0, (a, b) => a + b);
  if (total <= 1e-9) return 1.0;
  double entropy = 0.0;
  for (final ev in pos) {
    final p = ev / total;
    if (p > 1e-12) {
      entropy -= p * math.log(p);
    }
  }
  return math.exp(entropy).clamp(1.0, n.toDouble());
}

List<int> _clusterOrderIndices(List<List<double>> corr) {
  final n = corr.length;
  if (n <= 2) return List<int>.generate(n, (i) => i);
  // Start with the asset that has the highest average correlation to the basket.
  int start = 0;
  double bestAvg = -999.0;
  for (int i = 0; i < n; i++) {
    final avg = corr[i].fold<double>(0.0, (a, b) => a + b) / n;
    if (avg > bestAvg) {
      bestAvg = avg;
      start = i;
    }
  }
  final visited = <int>{start};
  final order = <int>[start];
  while (order.length < n) {
    final last = order.last;
    int next = -1;
    double bestSim = -999.0;
    for (int j = 0; j < n; j++) {
      if (visited.contains(j)) continue;
      if (corr[last][j] > bestSim) {
        bestSim = corr[last][j];
        next = j;
      }
    }
    visited.add(next);
    order.add(next);
  }
  return order;
}

CorrelationBreakdownResult computeCorrelationBreakdown(
  List<FactorFund> funds, {
  FactorFund? benchmark,
  CorrelationRegime regime = CorrelationRegime.all,
  bool clusterOrder = false,
  int rollingWindowMonths = 24,
  int? maxMonths,
}) {
  if (funds.length < 2) {
    throw ArgumentError('Select at least 2 assets for correlation analysis.');
  }

  final maps = [
    for (final f in funds) {for (final r in f.returns) r.date: r.ret},
  ];
  var fullDates = maps.first.keys
      .where((d) => maps.every((m) => m.containsKey(d)))
      .toList()
    ..sort();
  if (maxMonths != null && fullDates.length > maxMonths) {
    fullDates = fullDates.sublist(fullDates.length - maxMonths);
  }
  if (fullDates.length < 6) {
    throw StateError('Need at least 6 overlapping months across assets (found ${fullDates.length}).');
  }
  final rawTickers = <String>[for (final f in funds) f.ticker];
  final rawSeries = <List<double>>[
    for (int i = 0; i < funds.length; i++) [for (final d in fullDates) maps[i][d]!],
  ];
  final m = rawTickers.length;
  final fullLen = fullDates.length;

  // Determine market proxy return per aligned date for regime filtering.
  final benchMap = benchmark != null
      ? {for (final r in benchmark.returns) r.date: r.ret}
      : <String, double>{};
  final mktRets = <double>[
    for (int t = 0; t < fullLen; t++)
      benchMap[fullDates[t]] ??
          (rawSeries.fold<double>(0.0, (s, col) => s + col[t]) / m),
  ];

  List<int> selectedIdx = List<int>.generate(fullLen, (i) => i);
  if (regime == CorrelationRegime.down) {
    final down = [for (int i = 0; i < fullLen; i++) if (mktRets[i] < 0) i];
    if (down.length >= 4) selectedIdx = down;
  } else if (regime == CorrelationRegime.up) {
    final up = [for (int i = 0; i < fullLen; i++) if (mktRets[i] >= 0) i];
    if (up.length >= 4) selectedIdx = up;
  } else if (regime == CorrelationRegime.stress) {
    final sorted = List<int>.generate(fullLen, (i) => i)
      ..sort((a, b) => mktRets[a].compareTo(mktRets[b]));
    final take = math.max(4, (fullLen * 0.25).ceil());
    selectedIdx = sorted.take(take).toList()..sort();
  }

  final fullMatRaw = _corrMatrixFromSeries(rawSeries);
  final regSeries = <List<double>>[
    for (int a = 0; a < m; a++)
      <double>[for (final t in selectedIdx) rawSeries[a][t]],
  ];
  final regMatRaw =
      regime == CorrelationRegime.all ? fullMatRaw : _corrMatrixFromSeries(regSeries);

  final order = clusterOrder ? _clusterOrderIndices(regMatRaw) : List<int>.generate(m, (i) => i);
  final tickers = <String>[for (final idx in order) rawTickers[idx]];
  final corrMatrix = [
    for (final i in order)
      [for (final j in order) regMatRaw[i][j]],
  ];
  final fullSampleOrdered = [
    for (final i in order)
      [for (final j in order) fullMatRaw[i][j]],
  ];

  final pairs = <CorrelationPairRow>[];
  double sumCorr = 0.0;
  for (int i = 0; i < tickers.length; i++) {
    for (int j = i + 1; j < tickers.length; j++) {
      sumCorr += corrMatrix[i][j];
      pairs.add(CorrelationPairRow(
        assetA: tickers[i],
        assetB: tickers[j],
        correlation: corrMatrix[i][j],
        fullSampleCorrelation: regime == CorrelationRegime.all
            ? null
            : fullSampleOrdered[i][j],
      ));
    }
  }
  final avgPairwise = pairs.isNotEmpty ? sumCorr / pairs.length : 0.0;
  final asc = List<CorrelationPairRow>.from(pairs)
    ..sort((a, b) => a.correlation.compareTo(b.correlation));
  final desc = List<CorrelationPairRow>.from(pairs)
    ..sort((a, b) => b.correlation.compareTo(a.correlation));

  final enb = _effectiveBetsFromCorr(corrMatrix);

  // Compute rolling correlation across full aligned window for avg, best, and worst pairs.
  final win = math.min(rollingWindowMonths, math.max(6, fullLen));
  final rollingDates = <String>[];
  final rollingAvg = <double>[];
  final rollingBest = <double>[];
  final rollingWorst = <double>[];

  final bestPair = asc.isNotEmpty ? asc.first : null;
  final worstPair = desc.isNotEmpty ? desc.first : null;
  final bestA = bestPair != null ? tickers.indexOf(bestPair.assetA) : -1;
  final bestB = bestPair != null ? tickers.indexOf(bestPair.assetB) : -1;
  final worstA = worstPair != null ? tickers.indexOf(worstPair.assetA) : -1;
  final worstB = worstPair != null ? tickers.indexOf(worstPair.assetB) : -1;

  if (fullLen >= win && win >= 6) {
    final orderedSeries = <List<double>>[for (final idx in order) rawSeries[idx]];
    for (int end = win; end <= fullLen; end++) {
      final start = end - win;
      rollingDates.add(fullDates[end - 1]);
      double pairSum = 0.0;
      int pairCnt = 0;
      for (int i = 0; i < m; i++) {
        for (int j = i + 1; j < m; j++) {
          pairSum += _pearsonCorr(
            orderedSeries[i].sublist(start, end),
            orderedSeries[j].sublist(start, end),
          );
          pairCnt++;
        }
      }
      rollingAvg.add(pairCnt > 0 ? pairSum / pairCnt : 0.0);
      if (bestA >= 0 && bestB >= 0) {
        rollingBest.add(_pearsonCorr(
          orderedSeries[bestA].sublist(start, end),
          orderedSeries[bestB].sublist(start, end),
        ));
      }
      if (worstA >= 0 && worstB >= 0) {
        rollingWorst.add(_pearsonCorr(
          orderedSeries[worstA].sublist(start, end),
          orderedSeries[worstB].sublist(start, end),
        ));
      }
    }
  }

  return CorrelationBreakdownResult(
    tickers: tickers,
    corrMatrix: corrMatrix,
    lowestPairs: asc.take(6).toList(),
    highestPairs: desc.take(6).toList(),
    sampleMonths: selectedIdx.length,
    fullSampleMonths: fullLen,
    effectiveBets: enb,
    avgPairwiseCorr: avgPairwise,
    rollingDates: rollingDates,
    rollingAvgCorr: rollingAvg,
    rollingBestPairCorr: rollingBest,
    rollingWorstPairCorr: rollingWorst,
    bestPairLabel: bestPair != null ? '${bestPair.assetA}/${bestPair.assetB}' : null,
    worstPairLabel: worstPair != null ? '${worstPair.assetA}/${worstPair.assetB}' : null,
  );
}
