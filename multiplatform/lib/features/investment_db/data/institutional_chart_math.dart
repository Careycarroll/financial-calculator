import 'dart:math' as math;

import '../../../services/diagnostics_log.dart';
import 'market_db.dart';

/// Verified Federal Reserve scheduled FOMC statement dates (2022–2026).
/// Second day of each 2-day meeting (2:00 p.m. ET release).
/// Source: federalreserve.gov / FOMC calendars.
const Map<String, String> kFomcStatementDates = {
  // 2022
  '2022-01-26': 'FOMC Statement',
  '2022-03-16': 'FOMC + SEP',
  '2022-05-04': 'FOMC Statement',
  '2022-06-15': 'FOMC + SEP',
  '2022-07-27': 'FOMC Statement',
  '2022-09-21': 'FOMC + SEP',
  '2022-11-02': 'FOMC Statement',
  '2022-12-14': 'FOMC + SEP',
  // 2023
  '2023-02-01': 'FOMC Statement',
  '2023-03-22': 'FOMC + SEP',
  '2023-05-03': 'FOMC Statement',
  '2023-06-14': 'FOMC + SEP',
  '2023-07-26': 'FOMC Statement',
  '2023-09-20': 'FOMC + SEP',
  '2023-11-01': 'FOMC Statement',
  '2023-12-13': 'FOMC + SEP',
  // 2024
  '2024-01-31': 'FOMC Statement',
  '2024-03-20': 'FOMC + SEP',
  '2024-05-01': 'FOMC Statement',
  '2024-06-12': 'FOMC + SEP',
  '2024-07-31': 'FOMC Statement',
  '2024-09-18': 'FOMC + SEP',
  '2024-11-07': 'FOMC Statement',
  '2024-12-18': 'FOMC + SEP',
  // 2025
  '2025-01-29': 'FOMC Statement',
  '2025-03-19': 'FOMC + SEP',
  '2025-05-07': 'FOMC Statement',
  '2025-06-18': 'FOMC + SEP',
  '2025-07-30': 'FOMC Statement',
  '2025-09-17': 'FOMC + SEP',
  '2025-10-29': 'FOMC Statement',
  '2025-12-10': 'FOMC + SEP',
  // 2026
  '2026-01-28': 'FOMC Statement',
  '2026-03-18': 'FOMC + SEP',
  '2026-04-29': 'FOMC Statement',
  '2026-06-17': 'FOMC + SEP',
  '2026-07-29': 'FOMC Statement',
  '2026-09-16': 'FOMC + SEP',
  '2026-10-28': 'FOMC Statement',
  '2026-12-09': 'FOMC + SEP',
};

/// Upper/middle/lower Bollinger Band series (same length as input, null before warmup).
class BollingerBands {
  final List<double?> upper;
  final List<double?> middle;
  final List<double?> lower;

  const BollingerBands({
    required this.upper,
    required this.middle,
    required this.lower,
  });
}

/// Result of dragging the two-point measurement ruler between two bars.
class RulerMeasurement {
  final int startIndex;
  final int endIndex;
  final String startDate;
  final String endDate;
  final double startPrice;
  final double endPrice;
  final double dollarChange;
  final double returnPct;
  final int tradingDays;
  final int calendarDays;
  final double? annualizedCagrPct;
  final double maxDrawdownPct;

  const RulerMeasurement({
    required this.startIndex,
    required this.endIndex,
    required this.startDate,
    required this.endDate,
    required this.startPrice,
    required this.endPrice,
    required this.dollarChange,
    required this.returnPct,
    required this.tradingDays,
    required this.calendarDays,
    required this.annualizedCagrPct,
    required this.maxDrawdownPct,
  });
}

/// Date-aligned rebased series pair for benchmark comparison.
class RebasedComparison {
  final String baseDate;
  final double tickerBase;
  final double benchBase;
  final List<double?> benchValues;
  final List<double> tickerValues;

  const RebasedComparison({
    required this.baseDate,
    required this.tickerBase,
    required this.benchBase,
    required this.tickerValues,
    required this.benchValues,
  });
}

/// Simple Moving Average over [values] with sliding-window O(n) accumulation.
List<double?> computeSma(List<double> values, int period) {
  final out = List<double?>.filled(values.length, null);
  if (period <= 0 || values.length < period) return out;
  double sum = 0.0;
  for (int i = 0; i < values.length; i++) {
    sum += values[i];
    if (i >= period) sum -= values[i - period];
    if (i >= period - 1) out[i] = sum / period;
  }
  return out;
}

/// Exponential Moving Average seeded with the first [period] SMA.
List<double?> computeEma(List<double> values, int period) {
  final out = List<double?>.filled(values.length, null);
  if (period <= 0 || values.length < period) return out;
  double seed = 0.0;
  for (int i = 0; i < period; i++) {
    seed += values[i];
  }
  double ema = seed / period;
  out[period - 1] = ema;
  final k = 2.0 / (period + 1.0);
  for (int i = period; i < values.length; i++) {
    ema = (values[i] - ema) * k + ema;
    out[i] = ema;
  }
  return out;
}

/// Population-stdev Bollinger Bands (default 20-day, ±2σ).
BollingerBands computeBollingerBands(
  List<double> values, {
  int period = 20,
  double numStd = 2.0,
}) {
  final n = values.length;
  final mid = List<double?>.filled(n, null);
  final upper = List<double?>.filled(n, null);
  final lower = List<double?>.filled(n, null);
  if (period <= 1 || n < period) {
    return BollingerBands(upper: upper, middle: mid, lower: lower);
  }
  for (int i = period - 1; i < n; i++) {
    double sum = 0.0;
    for (int j = i - period + 1; j <= i; j++) {
      sum += values[j];
    }
    final mean = sum / period;
    double sq = 0.0;
    for (int j = i - period + 1; j <= i; j++) {
      final d = values[j] - mean;
      sq += d * d;
    }
    final sd = math.sqrt(sq / period);
    mid[i] = mean;
    upper[i] = mean + numStd * sd;
    lower[i] = mean - numStd * sd;
  }
  return BollingerBands(upper: upper, middle: mid, lower: lower);
}

/// Underwater drawdown (%) at each bar relative to running high-water mark.
List<double> computeUnderwaterDrawdown(List<OhlcvPoint> points) {
  if (points.isEmpty) return const [];
  final out = List<double>.filled(points.length, 0.0);
  double peak = points.first.value;
  for (int i = 0; i < points.length; i++) {
    final v = points[i].value;
    if (v > peak) peak = v;
    if (peak > 0) {
      out[i] = ((v / peak) - 1.0) * 100.0;
    }
  }
  return out;
}

/// Computes `Ticker / Benchmark` rebased to 100 at the first overlapping date.
List<SeriesPoint> computeRelativeStrengthRatio(
  List<OhlcvPoint> tickerPts,
  List<SeriesPoint> benchPts,
) {
  if (tickerPts.isEmpty || benchPts.isEmpty) return const [];
  final benchByDate = {for (final b in benchPts) b.date: b.value};
  final out = <SeriesPoint>[];
  double? baseRatio;
  for (final t in tickerPts) {
    final bv = benchByDate[t.date];
    if (bv == null || bv <= 0 || t.value <= 0) continue;
    final ratio = t.value / bv;
    baseRatio ??= ratio;
    if (baseRatio > 0) {
      out.add(SeriesPoint(date: t.date, value: (ratio / baseRatio) * 100.0));
    }
  }
  return out;
}

/// Rebases [tickerPts] and date-aligned [benchPts] to `0%` change (when
/// [asPercent] is true) or `100` index at the first overlapping date.
RebasedComparison? alignAndRebase(
  List<OhlcvPoint> tickerPts,
  List<SeriesPoint> benchPts, {
  required bool asPercent,
}) {
  if (tickerPts.isEmpty || benchPts.isEmpty) return null;
  final benchByDate = {for (final b in benchPts) b.date: b.value};
  int? baseIdx;
  for (int i = 0; i < tickerPts.length; i++) {
    final bv = benchByDate[tickerPts[i].date];
    if (bv != null && bv > 0 && tickerPts[i].value > 0) {
      baseIdx = i;
      break;
    }
  }
  if (baseIdx == null) return null;
  final baseDate = tickerPts[baseIdx].date;
  final tickerBase = tickerPts[baseIdx].value;
  final benchBase = benchByDate[baseDate]!;

  double rebase(double v, double b) =>
      asPercent ? ((v / b) - 1.0) * 100.0 : (v / b) * 100.0;

  double? lastBenchVal;
  final tOut = <double>[];
  final bOut = <double?>[];
  for (final t in tickerPts) {
    tOut.add(rebase(t.value, tickerBase));
    final raw = benchByDate[t.date];
    if (raw != null && raw > 0) {
      lastBenchVal = rebase(raw, benchBase);
    }
    bOut.add(lastBenchVal);
  }
  return RebasedComparison(
    baseDate: baseDate,
    tickerBase: tickerBase,
    benchBase: benchBase,
    tickerValues: tOut,
    benchValues: bOut,
  );
}

/// Measures return, dollar change, duration, CAGR, and max drawdown across
/// `[idxA, idxB]` (automatically ordered if dragged right-to-left).
RulerMeasurement? measureRulerWindow(
  List<OhlcvPoint> points,
  int idxA,
  int idxB,
) {
  if (points.isEmpty) return null;
  final i0 = math.min(idxA, idxB).clamp(0, points.length - 1);
  final i1 = math.max(idxA, idxB).clamp(0, points.length - 1);
  final start = points[i0];
  final end = points[i1];
  final dollar = end.value - start.value;
  final retPct = start.value > 0 ? ((end.value / start.value) - 1.0) * 100.0 : 0.0;
  final tradingDays = i1 - i0;

  int calDays = 0;
  try {
    final d0 = DateTime.parse(start.date);
    final d1 = DateTime.parse(end.date);
    calDays = d1.difference(d0).inDays;
  } catch (e) {
    DiagnosticsLog.reportRecoverable(
      'ChartMath',
      'Invalid ruler date range (${start.date}..${end.date})',
      e,
      isError: false,
    );
  }

  double? cagrPct;
  if (calDays >= 1 && start.value > 0 && end.value > 0) {
    final years = calDays / 365.25;
    if (years > 0) {
      final raw = (math.pow(end.value / start.value, 1.0 / years) - 1.0) * 100.0;
      if (raw.isFinite) cagrPct = raw;
    }
  }

  double peak = start.value;
  double maxDd = 0.0;
  for (int i = i0; i <= i1; i++) {
    final v = points[i].value;
    if (v > peak) peak = v;
    if (peak > 0) {
      final dd = ((v / peak) - 1.0) * 100.0;
      if (dd < maxDd) maxDd = dd;
    }
  }

  return RulerMeasurement(
    startIndex: i0,
    endIndex: i1,
    startDate: start.date,
    endDate: end.date,
    startPrice: start.value,
    endPrice: end.value,
    dollarChange: dollar,
    returnPct: retPct,
    tradingDays: tradingDays,
    calendarDays: calDays,
    annualizedCagrPct: cagrPct,
    maxDrawdownPct: maxDd,
  );
}

/// Maps a value to linear or log10 display space.
double scaleYValue(double v, {required bool logScale}) {
  if (!logScale) return v;
  return math.log(math.max(v, 1e-9)) / math.ln10;
}

/// Generates clean Y-axis tick values for either linear or log10 price scales.
List<double> generateYAxisTicks(
  double minVal,
  double maxVal, {
  required bool logScale,
  int targetCount = 5,
}) {
  if (!minVal.isFinite || !maxVal.isFinite || maxVal <= minVal) {
    return [minVal];
  }
  if (logScale && minVal > 0 && maxVal > 0) {
    final lMin = math.log(minVal) / math.ln10;
    final lMax = math.log(maxVal) / math.ln10;
    final out = <double>[];
    final count = math.max(2, targetCount);
    for (int i = 0; i < count; i++) {
      final lv = lMin + (lMax - lMin) * (i / (count - 1));
      out.add(math.pow(10.0, lv).toDouble());
    }
    return out;
  }
  final out = <double>[];
  final count = math.max(2, targetCount);
  for (int i = 0; i < count; i++) {
    out.add(minVal + (maxVal - minVal) * (i / (count - 1)));
  }
  return out;
}
