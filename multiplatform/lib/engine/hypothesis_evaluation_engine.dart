import 'dart:math' as math;

import '../models/market_hypothesis.dart';

/// Daily adjusted close observation used to score a [MarketHypothesis] from
/// its exact `asOfDate` over trading-day horizons.
class DailyPricePoint {
  /// ISO date string (`YYYY-MM-DD`).
  final String date;
  final double adjClose;

  const DailyPricePoint({
    required this.date,
    required this.adjClose,
  });
}

/// Aggregated hit-rate & excess-return bucket for calibration reporting.
class CalibrationBucket {
  final String key;
  final int count;
  final int hits;
  final double hitRate;
  final double avgGrossExcessDecimal;
  final double avgNetExcessDecimal;

  const CalibrationBucket({
    required this.key,
    required this.count,
    required this.hits,
    required this.hitRate,
    required this.avgGrossExcessDecimal,
    required this.avgNetExcessDecimal,
  });
}

/// Calibration and base-rate summary grouped across key thesis dimensions.
class CalibrationSummary {
  final int totalReviewed;
  final int totalHits;
  final double overallHitRate;
  final double avgGrossExcessDecimal;
  final double avgNetExcessDecimal;
  final List<CalibrationBucket> byConfidence;
  final List<CalibrationBucket> byCategory;
  final List<CalibrationBucket> byHorizonDays;
  final List<CalibrationBucket> byDecision;

  const CalibrationSummary({
    required this.totalReviewed,
    required this.totalHits,
    required this.overallHitRate,
    required this.avgGrossExcessDecimal,
    required this.avgNetExcessDecimal,
    required this.byConfidence,
    required this.byCategory,
    required this.byHorizonDays,
    required this.byDecision,
  });
}

/// Binary searches a date-sorted [series] for the first index whose `date` is
/// `>= targetDate`. Returns `-1` if no such point exists.
int _findStartIndexOnOrAfter(List<DailyPricePoint> series, String targetDate) {
  int lo = 0;
  int hi = series.length - 1;
  int found = -1;
  while (lo <= hi) {
    final mid = (lo + hi) >> 1;
    final cmp = series[mid].date.compareTo(targetDate);
    if (cmp >= 0) {
      found = mid;
      hi = mid - 1;
    } else {
      lo = mid + 1;
    }
  }
  return found;
}

/// Evaluates [hypothesis] against daily price series starting on
/// [MarketHypothesis.asOfDate] (or the next available trading day) for exactly
/// [MarketHypothesis.horizonDays] trading days.
///
/// Returns `null` if any required ticker or benchmark lacks sufficient forward
/// trading days to close the horizon window.
///
/// For multiple `affectedTickers`, returns an equal-weight buy-and-hold basket
/// return and path-dependent max drawdown over the aligned date window.
HypothesisReview? evaluateHypothesisOnDailySeries({
  required MarketHypothesis hypothesis,
  required Map<String, List<DailyPricePoint>> priceSeriesByTicker,
  double frictionBps = 0.0,
  String? reviewedAt,
  String postMortemNote = '',
  bool invalidationTriggered = false,
}) {
  final benchTicker = hypothesis.benchmarkTicker.trim().toUpperCase();
  final benchSeries = priceSeriesByTicker[benchTicker];
  if (benchSeries == null || benchSeries.isEmpty) return null;

  final benchStart = _findStartIndexOnOrAfter(benchSeries, hypothesis.asOfDate);
  if (benchStart < 0) return null;
  final benchEnd = benchStart + hypothesis.horizonDays;
  if (benchEnd >= benchSeries.length) return null;

  final benchEntryPrice = benchSeries[benchStart].adjClose;
  final benchExitPrice = benchSeries[benchEnd].adjClose;
  if (benchEntryPrice <= 0) return null;
  final benchReturn = (benchExitPrice - benchEntryPrice) / benchEntryPrice;

  final entryDate = benchSeries[benchStart].date;
  final exitDate = benchSeries[benchEnd].date;

  // Locate aligned start indices for every affected ticker.
  final tickerSeries = <List<DailyPricePoint>>[];
  final startIndices = <int>[];
  for (final ticker in hypothesis.affectedTickers) {
    final series = priceSeriesByTicker[ticker];
    if (series == null || series.isEmpty) return null;
    final startIdx = _findStartIndexOnOrAfter(series, entryDate);
    if (startIdx < 0 || startIdx + hypothesis.horizonDays >= series.length) {
      return null;
    }
    if (series[startIdx].adjClose <= 0) return null;
    tickerSeries.add(series);
    startIndices.add(startIdx);
  }

  // Single pass over the horizon window for equal-weight basket equity & max DD.
  final n = tickerSeries.length;
  double peak = 1.0;
  double maxDd = 0.0;
  double finalBasket = 1.0;

  for (int step = 0; step <= hypothesis.horizonDays; step++) {
    double basketValue = 0.0;
    for (int t = 0; t < n; t++) {
      final sIdx = startIndices[t];
      final entryP = tickerSeries[t][sIdx].adjClose;
      final curP = tickerSeries[t][sIdx + step].adjClose;
      basketValue += curP / entryP;
    }
    basketValue /= n;
    if (basketValue > peak) peak = basketValue;
    if (peak > 0) {
      final dd = (basketValue - peak) / peak;
      if (dd < maxDd) maxDd = dd;
    }
    if (step == hypothesis.horizonDays) {
      finalBasket = basketValue;
    }
  }

  final grossReturn = finalBasket - 1.0;
  final excessReturn = grossReturn - benchReturn;
  final frictionDecimal = math.max(0.0, frictionBps) / 10000.0;
  final netExcessReturn = switch (hypothesis.direction) {
    HypothesisDirection.bearish => -grossReturn - frictionDecimal,
    HypothesisDirection.bullish ||
    HypothesisDirection.relativeOutperform =>
      excessReturn - frictionDecimal,
  };

  final bool hit = switch (hypothesis.direction) {
    HypothesisDirection.bullish => grossReturn > 0.0,
    HypothesisDirection.bearish => grossReturn < 0.0,
    HypothesisDirection.relativeOutperform => excessReturn > 0.0,
  };

  return HypothesisReview(
    hypothesisId: hypothesis.id,
    reviewedAt: reviewedAt ?? DateTime.now().toIso8601String(),
    entryDate: entryDate,
    exitDate: exitDate,
    tradingDaysElapsed: hypothesis.horizonDays,
    grossReturnDecimal: grossReturn,
    benchmarkReturnDecimal: benchReturn,
    excessReturnDecimal: excessReturn,
    frictionBps: math.max(0.0, frictionBps),
    netExcessReturnDecimal: netExcessReturn,
    maxDrawdownDecimal: maxDd,
    hit: hit,
    invalidationTriggered: invalidationTriggered,
    postMortemNote: postMortemNote,
  );
}

List<CalibrationBucket> _groupCalibration(
  List<(MarketHypothesis, HypothesisReview)> pairs,
  String Function(MarketHypothesis) keyOf,
) {
  final counts = <String, int>{};
  final hits = <String, int>{};
  final grossSum = <String, double>{};
  final netSum = <String, double>{};

  for (final (h, r) in pairs) {
    final k = keyOf(h);
    counts[k] = (counts[k] ?? 0) + 1;
    if (r.hit) hits[k] = (hits[k] ?? 0) + 1;
    grossSum[k] = (grossSum[k] ?? 0.0) + r.excessReturnDecimal;
    netSum[k] = (netSum[k] ?? 0.0) + r.netExcessReturnDecimal;
  }

  final keys = counts.keys.toList()..sort();
  return [
    for (final k in keys)
      CalibrationBucket(
        key: k,
        count: counts[k]!,
        hits: hits[k] ?? 0,
        hitRate: (hits[k] ?? 0) / counts[k]!,
        avgGrossExcessDecimal: grossSum[k]! / counts[k]!,
        avgNetExcessDecimal: netSum[k]! / counts[k]!,
      ),
  ];
}

/// Computes hit rate and average gross/net excess returns grouped by
/// confidence (1–5), category, horizonDays, and decision.
CalibrationSummary computeCalibrationSummary({
  required List<MarketHypothesis> hypotheses,
  required List<HypothesisReview> reviews,
}) {
  final hypById = {for (final h in hypotheses) h.id: h};
  final latestByHyp = <String, HypothesisReview>{};
  for (final r in reviews) {
    if (hypById.containsKey(r.hypothesisId)) {
      latestByHyp[r.hypothesisId] = r;
    }
  }

  final pairs = <(MarketHypothesis, HypothesisReview)>[
    for (final e in latestByHyp.entries) (hypById[e.key]!, e.value),
  ];

  if (pairs.isEmpty) {
    return const CalibrationSummary(
      totalReviewed: 0,
      totalHits: 0,
      overallHitRate: 0.0,
      avgGrossExcessDecimal: 0.0,
      avgNetExcessDecimal: 0.0,
      byConfidence: [],
      byCategory: [],
      byHorizonDays: [],
      byDecision: [],
    );
  }

  final totalHits = pairs.where((p) => p.$2.hit).length;
  final totalGross =
      pairs.fold<double>(0.0, (acc, p) => acc + p.$2.excessReturnDecimal);
  final totalNet =
      pairs.fold<double>(0.0, (acc, p) => acc + p.$2.netExcessReturnDecimal);

  return CalibrationSummary(
    totalReviewed: pairs.length,
    totalHits: totalHits,
    overallHitRate: totalHits / pairs.length,
    avgGrossExcessDecimal: totalGross / pairs.length,
    avgNetExcessDecimal: totalNet / pairs.length,
    byConfidence: _groupCalibration(pairs, (h) => '${h.confidence}'),
    byCategory: _groupCalibration(pairs, (h) => h.category.name),
    byHorizonDays: _groupCalibration(pairs, (h) => '${h.horizonDays}'),
    byDecision: _groupCalibration(pairs, (h) => h.decision.name),
  );
}
