import 'dart:math' as math;

import 'institutional_chart_math.dart';
import 'market_db.dart';
import 'spike_attribution_service.dart';

/// Event categories unified across the expanded market chart overlay and
/// the [SpikeAttributionScreen] chronological timeline (#241).
enum TimelineEventKind {
  spikeUp('Spike Up', '▲'),
  spikeDown('Spike Down', '▼'),
  volBurst('Vol Burst', 'VOL'),
  drawdownTrough('Drawdown', 'DD'),
  earningsFiling('Earnings 8-K', 'E'),
  secFiling('SEC Filing', 'SEC'),
  fomc('FOMC', 'FED'),
  macroRelease('Macro Release', 'MAC'),
  userNote('Note', 'N'),
  thesis('Thesis', 'T');

  final String label;
  final String shortBadge;
  const TimelineEventKind(this.label, this.shortBadge);

  bool get isPriceMove =>
      this == spikeUp ||
      this == spikeDown ||
      this == volBurst ||
      this == drawdownTrough;

  bool get isCatalyst => !isPriceMove;

  static TimelineEventKind fromNameOrFallback(
    String? raw, {
    TimelineEventKind fallback = TimelineEventKind.secFiling,
  }) {
    if (raw == null) return fallback;
    for (final k in TimelineEventKind.values) {
      if (k.name == raw) return k;
    }
    return fallback;
  }
}

/// Cached external event row stored in SQLite `market_events`.
class StoredMarketEvent {
  final String symbol;
  final String date;
  final TimelineEventKind kind;
  final String title;
  final String detail;
  final String? url;
  final String source;
  final String fetchedAt;

  const StoredMarketEvent({
    required this.symbol,
    required this.date,
    required this.kind,
    required this.title,
    this.detail = '',
    this.url,
    required this.source,
    required this.fetchedAt,
  });
}

/// Unified timeline entry pairing price dislocations with proximate catalysts.
class TimelineEvent {
  final String symbol;
  final String date;
  final TimelineEventKind kind;
  final String title;
  final String detail;
  final double? magnitude;
  final double? zScore;
  final double? fwd5dPct;
  final double? fwd20dPct;
  final String source;
  final String? url;
  final List<TimelineEvent> matchedCatalysts;

  const TimelineEvent({
    required this.symbol,
    required this.date,
    required this.kind,
    required this.title,
    this.detail = '',
    this.magnitude,
    this.zScore,
    this.fwd5dPct,
    this.fwd20dPct,
    required this.source,
    this.url,
    this.matchedCatalysts = const [],
  });

  TimelineEvent copyWithMatched(List<TimelineEvent> catalysts) => TimelineEvent(
        symbol: symbol,
        date: date,
        kind: kind,
        title: title,
        detail: detail,
        magnitude: magnitude,
        zScore: zScore,
        fwd5dPct: fwd5dPct,
        fwd20dPct: fwd20dPct,
        source: source,
        url: url,
        matchedCatalysts: catalysts,
      );
}

/// Pure-Dart event detection and proximate-catalyst attribution engine (#241).
abstract final class EventAttributionService {
  static const String macroSymbol = '__MACRO__';
  static final RegExp _item202Re = RegExp(r'\b2\.02\b');

  /// Classifies an SEC EDGAR filing title as [TimelineEventKind.earningsFiling]
  /// when it reports `8-K` Item `2.02` (Results of Operations), else `secFiling`.
  static TimelineEventKind classifySecFilingKind(String title) {
    final upper = title.toUpperCase();
    if (upper.contains('8-K') && _item202Re.hasMatch(upper)) {
      return TimelineEventKind.earningsFiling;
    }
    return TimelineEventKind.secFiling;
  }

  /// Detects daily z-score spikes directly from an in-memory [SeriesPoint]
  /// list using the same rolling window math as [SpikeAttributionService].
  static List<TimelineEvent> detectSpikesFromSeries({
    required String symbol,
    required List<SeriesPoint> series,
    double minZScore = 2.5,
    int rollingWindow = 60,
    String? startDate,
    String? endDate,
  }) {
    if (series.length < 10) return const [];
    final returns = List<double>.filled(series.length, 0.0);
    for (var i = 1; i < series.length; i++) {
      final prev = series[i - 1].value;
      final curr = series[i].value;
      if (prev > 0) returns[i] = (curr - prev) / prev;
    }

    final out = <TimelineEvent>[];
    for (var i = 2; i < series.length; i++) {
      final pt = series[i];
      if (startDate != null && pt.date.compareTo(startDate) < 0) continue;
      if (endDate != null && pt.date.compareTo(endDate) > 0) continue;

      final winStart = math.max(1, i - rollingWindow);
      final winLen = i - winStart;
      if (winLen < 10) continue;

      var sum = 0.0;
      for (var j = winStart; j < i; j++) {
        sum += returns[j];
      }
      final mean = sum / winLen;
      var sq = 0.0;
      for (var j = winStart; j < i; j++) {
        final d = returns[j] - mean;
        sq += d * d;
      }
      final std = math.sqrt(sq / math.max(1, winLen - 1));
      if (std <= 1e-9) continue;

      final r = returns[i];
      final retPct = r * 100.0;
      final z = (r - mean) / std;
      if (z.abs() < minZScore) continue;

      double? fwd5;
      if (i + 5 < series.length && pt.value > 0) {
        fwd5 = ((series[i + 5].value - pt.value) / pt.value) * 100.0;
      }
      double? fwd20;
      if (i + 20 < series.length && pt.value > 0) {
        fwd20 = ((series[i + 20].value - pt.value) / pt.value) * 100.0;
      }

      final sign = retPct >= 0 ? '+' : '';
      out.add(
        TimelineEvent(
          symbol: symbol,
          date: pt.date,
          kind: retPct >= 0
              ? TimelineEventKind.spikeUp
              : TimelineEventKind.spikeDown,
          title:
              '$sign${retPct.toStringAsFixed(2)}% spike (${z >= 0 ? '+' : ''}${z.toStringAsFixed(1)}σ)',
          detail:
              'Close ${pt.value.toStringAsFixed(2)} vs prev ${series[i - 1].value.toStringAsFixed(2)}',
          magnitude: retPct,
          zScore: z,
          fwd5dPct: fwd5,
          fwd20dPct: fwd20,
          source: 'price_zscore',
        ),
      );
    }
    return out;
  }

  /// Detects volatility burst onsets where annualized [volWindow]-day realized
  /// volatility exceeds the [percentile] quantile of its trailing
  /// [lookbackWindow] bars, coalescing runs separated by < [minCooldownBars].
  static List<TimelineEvent> detectVolatilityBursts({
    required String symbol,
    required List<SeriesPoint> series,
    int volWindow = 20,
    int lookbackWindow = 252,
    double percentile = 0.90,
    int minCooldownBars = 15,
    String? startDate,
    String? endDate,
  }) {
    if (series.length < volWindow + 30) return const [];
    final returns = List<double>.filled(series.length, 0.0);
    for (var i = 1; i < series.length; i++) {
      final prev = series[i - 1].value;
      if (prev > 0) returns[i] = (series[i].value - prev) / prev;
    }

    final vols = List<double?>.filled(series.length, null);
    for (var i = volWindow; i < series.length; i++) {
      final start = i - volWindow + 1;
      var sum = 0.0;
      for (var j = start; j <= i; j++) {
        sum += returns[j];
      }
      final mean = sum / volWindow;
      var sq = 0.0;
      for (var j = start; j <= i; j++) {
        final d = returns[j] - mean;
        sq += d * d;
      }
      final dailyStd = math.sqrt(sq / math.max(1, volWindow - 1));
      vols[i] = dailyStd * math.sqrt(252.0) * 100.0;
    }

    final out = <TimelineEvent>[];
    var lastBurstIdx = -minCooldownBars - 1;
    var inBurst = false;
    for (var i = volWindow + 20; i < series.length; i++) {
      final v = vols[i];
      if (v == null || v <= 0) continue;
      final pt = series[i];
      final histStart = math.max(volWindow, i - lookbackWindow);
      final hist = <double>[];
      for (var j = histStart; j < i; j++) {
        final hj = vols[j];
        if (hj != null && hj > 0) hist.add(hj);
      }
      if (hist.length < 20) continue;
      hist.sort();
      final qIdx = ((hist.length - 1) * percentile.clamp(0.5, 0.99)).round();
      final exitIdx = ((hist.length - 1) * 0.75).round();
      final threshold = hist[qIdx];
      final exitThreshold = hist[exitIdx];
      if (inBurst) {
        if (v <= exitThreshold) {
          inBurst = false;
        }
        continue;
      }
      if (v <= threshold) continue;
      if (i - lastBurstIdx < minCooldownBars) continue;
      inBurst = true;
      lastBurstIdx = i;
      if (startDate != null && pt.date.compareTo(startDate) < 0) continue;
      if (endDate != null && pt.date.compareTo(endDate) > 0) continue;
      double? fwd5;
      if (i + 5 < series.length && pt.value > 0) {
        fwd5 = ((series[i + 5].value - pt.value) / pt.value) * 100.0;
      }
      double? fwd20;
      if (i + 20 < series.length && pt.value > 0) {
        fwd20 = ((series[i + 20].value - pt.value) / pt.value) * 100.0;
      }

      out.add(
        TimelineEvent(
          symbol: symbol,
          date: pt.date,
          kind: TimelineEventKind.volBurst,
          title: 'Vol burst (${v.toStringAsFixed(1)}% ann.)',
          detail:
              '${volWindow}D realized vol crossed trailing P${(percentile * 100).round()} (${threshold.toStringAsFixed(1)}%)',
          magnitude: v,
          fwd5dPct: fwd5,
          fwd20dPct: fwd20,
          source: 'realized_vol',
        ),
      );
    }
    return out;
  }

  /// Detects local drawdown troughs of at least [minDrawdownPct]% separated by
  /// at least [minCooldownBars] trading days (or a new peak reset).
  static List<TimelineEvent> detectDrawdownTroughs({
    required String symbol,
    required List<SeriesPoint> series,
    double minDrawdownPct = 8.0,
    int minCooldownBars = 20,
    String? startDate,
    String? endDate,
  }) {
    if (series.length < 5) return const [];
    final out = <TimelineEvent>[];
    var peakVal = series.first.value;
    var peakDate = series.first.date;
    var troughVal = series.first.value;
    var troughDate = series.first.date;
    var troughIdx = 0;
    var worstDdPct = 0.0;
    var emittedForPeak = false;
    var lastEmitIdx = -minCooldownBars - 1;

    void flushTrough() {
      if (emittedForPeak) return;
      if (worstDdPct.abs() < minDrawdownPct) return;
      if (troughIdx - lastEmitIdx < minCooldownBars) return;
      if (startDate != null && troughDate.compareTo(startDate) < 0) return;
      if (endDate != null && troughDate.compareTo(endDate) > 0) return;
      double? fwd5;
      if (troughIdx + 5 < series.length && troughVal > 0) {
        fwd5 = ((series[troughIdx + 5].value - troughVal) / troughVal) * 100.0;
      }
      double? fwd20;
      if (troughIdx + 20 < series.length && troughVal > 0) {
        fwd20 = ((series[troughIdx + 20].value - troughVal) / troughVal) * 100.0;
      }
      out.add(
        TimelineEvent(
          symbol: symbol,
          date: troughDate,
          kind: TimelineEventKind.drawdownTrough,
          title: 'Drawdown trough (${worstDdPct.toStringAsFixed(1)}%)',
          detail: 'From $peakDate peak (${peakVal.toStringAsFixed(2)}) to ${troughVal.toStringAsFixed(2)}',
          magnitude: worstDdPct,
          fwd5dPct: fwd5,
          fwd20dPct: fwd20,
          source: 'drawdown',
        ),
      );
      emittedForPeak = true;
      lastEmitIdx = troughIdx;
    }

    for (var i = 1; i < series.length; i++) {
      final p = series[i];
      if (p.value <= 0) continue;
      if (p.value >= peakVal) {
        flushTrough();
        peakVal = p.value;
        peakDate = p.date;
        troughVal = p.value;
        troughDate = p.date;
        troughIdx = i;
        worstDdPct = 0.0;
        emittedForPeak = false;
      } else {
        final ddPct = ((p.value - peakVal) / peakVal) * 100.0;
        if (ddPct < worstDdPct) {
          worstDdPct = ddPct;
          troughVal = p.value;
          troughDate = p.date;
          troughIdx = i;
          emittedForPeak = false;
        }
      }
    }
    flushTrough();
    return out;
  }

  /// Emits verified scheduled Federal Reserve FOMC statement events.
  static List<TimelineEvent> buildFomcEvents({
    String? startDate,
    String? endDate,
  }) {
    final out = <TimelineEvent>[];
    for (final e in kFomcStatementDates.entries) {
      if (startDate != null && e.key.compareTo(startDate) < 0) continue;
      if (endDate != null && e.key.compareTo(endDate) > 0) continue;
      out.add(
        TimelineEvent(
          symbol: macroSymbol,
          date: e.key,
          kind: TimelineEventKind.fomc,
          title: e.value,
          detail: 'Scheduled Federal Reserve policy release (${e.key})',
          source: 'federalreserve.gov',
        ),
      );
    }
    return out;
  }

  /// Merges detected price moves and catalysts, attaches proximate catalysts
  /// within [matchWindowCalendarDays] (default 3 days ≈ ±2 trading days over
  /// weekends), and returns events sorted newest-first.
  static List<TimelineEvent> buildTimelineAndMatch({
    required String symbol,
    required List<SeriesPoint> series,
    List<StoredMarketEvent> storedEvents = const [],
    List<SpikeNote> spikeNotes = const [],
    List<TimelineEvent> thesisEvents = const [],
    double minSpikeZ = 2.5,
    double minDrawdownPct = 8.0,
    bool includeFomc = true,
    int matchWindowCalendarDays = 3,
    String? startDate,
    String? endDate,
  }) {
    final moves = <TimelineEvent>[
      ...detectSpikesFromSeries(
        symbol: symbol,
        series: series,
        minZScore: minSpikeZ,
        startDate: startDate,
        endDate: endDate,
      ),
      ...detectVolatilityBursts(
        symbol: symbol,
        series: series,
        startDate: startDate,
        endDate: endDate,
      ),
      ...detectDrawdownTroughs(
        symbol: symbol,
        series: series,
        minDrawdownPct: minDrawdownPct,
        startDate: startDate,
        endDate: endDate,
      ),
    ];

    final catalysts = <TimelineEvent>[
      if (includeFomc) ...buildFomcEvents(startDate: startDate, endDate: endDate),
      for (final se in storedEvents)
        if ((startDate == null || se.date.compareTo(startDate) >= 0) &&
            (endDate == null || se.date.compareTo(endDate) <= 0))
          TimelineEvent(
            symbol: se.symbol,
            date: se.date,
            kind: se.kind,
            title: se.title,
            detail: se.detail,
            source: se.source,
            url: se.url,
          ),
      for (final n in spikeNotes)
        if ((startDate == null || n.date.compareTo(startDate) >= 0) &&
            (endDate == null || n.date.compareTo(endDate) <= 0))
          TimelineEvent(
            symbol: n.symbol,
            date: n.date,
            kind: TimelineEventKind.userNote,
            title: n.tag,
            detail: n.note,
            source: 'spike_note',
          ),
      for (final t in thesisEvents)
        if ((startDate == null || t.date.compareTo(startDate) >= 0) &&
            (endDate == null || t.date.compareTo(endDate) <= 0))
          t,
    ];

    // Pre-parse catalyst epoch days once for O(M*C) fast matching.
    final catDays = [for (final c in catalysts) _epochDay(c.date)];
    final matchedMoves = <TimelineEvent>[];
    for (final m in moves) {
      final md = _epochDay(m.date);
      if (md == null) {
        matchedMoves.add(m);
        continue;
      }
      final nearby = <TimelineEvent>[];
      for (var i = 0; i < catalysts.length; i++) {
        final cd = catDays[i];
        if (cd == null) continue;
        if ((md - cd).abs() <= matchWindowCalendarDays) {
          nearby.add(catalysts[i]);
        }
      }
      matchedMoves.add(nearby.isEmpty ? m : m.copyWithMatched(nearby));
    }

    final combined = <TimelineEvent>[...matchedMoves, ...catalysts];
    combined.sort((a, b) {
      final cmp = b.date.compareTo(a.date);
      if (cmp != 0) return cmp;
      return a.kind.index.compareTo(b.kind.index);
    });
    return combined;
  }

  static int? _epochDay(String iso) {
    if (iso.length < 10) return null;
    final y = int.tryParse(iso.substring(0, 4));
    final m = int.tryParse(iso.substring(5, 7));
    final d = int.tryParse(iso.substring(8, 10));
    if (y == null || m == null || d == null) return null;
    return DateTime.utc(y, m, d).millisecondsSinceEpoch ~/ 86400000;
  }
}
