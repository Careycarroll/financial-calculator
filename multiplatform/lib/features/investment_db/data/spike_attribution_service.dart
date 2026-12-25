import 'dart:math' as math;

import 'market_db.dart';

class SpikeNote {
  final String symbol;
  final String date;
  final String tag;
  final String note;
  final String updatedAt;

  const SpikeNote({
    required this.symbol,
    required this.date,
    required this.tag,
    required this.note,
    required this.updatedAt,
  });
}

class SpikeEvent {
  final String symbol;
  final String date;
  final double close;
  final double prevClose;
  final double returnPct;
  final double zScore;
  final double? fwd5dPct;
  final double? fwd20dPct;
  final SpikeNote? note;

  const SpikeEvent({
    required this.symbol,
    required this.date,
    required this.close,
    required this.prevClose,
    required this.returnPct,
    required this.zScore,
    this.fwd5dPct,
    this.fwd20dPct,
    this.note,
  });

  bool get isUp => returnPct >= 0;
}

class SpikeSummary {
  final List<SpikeEvent> events;
  final int upCount;
  final int downCount;
  final double avgAbsMovePct;
  final double? avgFwd5dAfterUp;
  final double? avgFwd5dAfterDown;
  final double? avgFwd20dAfterUp;
  final double? avgFwd20dAfterDown;

  const SpikeSummary({
    required this.events,
    required this.upCount,
    required this.downCount,
    required this.avgAbsMovePct,
    this.avgFwd5dAfterUp,
    this.avgFwd5dAfterDown,
    this.avgFwd20dAfterUp,
    this.avgFwd20dAfterDown,
  });
}

class SpikeAttributionService {
  static const List<String> catalystTags = [
    'Earnings',
    'Macro / Fed',
    'Guidance',
    'Sector / News',
    'Geopolitical',
    'Technical / Flow',
  ];

  /// Detects sharp daily price spikes using a rolling volatility window.
  /// Returns events sorted newest-first, enriched with T+5 / T+20 follow-through
  /// returns and any saved user attribution notes from SQLite.
  static Future<SpikeSummary> detectSpikes({
    required MarketDb db,
    required String symbol,
    double minZScore = 2.5,
    double minAbsReturnPct = 0.0,
    int rollingWindow = 60,
    String? startDate,
    String? endDate,
  }) async {
    final series = await db.getSeries(symbol, 'ticker');
    if (series.length < 10) {
      return const SpikeSummary(
        events: [],
        upCount: 0,
        downCount: 0,
        avgAbsMovePct: 0,
      );
    }

    final notesList = await db.getSpikeNotes(symbol);
    final noteByDate = {for (final n in notesList) n.date: n};

    // Precompute daily returns aligned to index i (for i >= 1).
    final returns = List<double>.filled(series.length, 0.0);
    for (var i = 1; i < series.length; i++) {
      final prev = series[i - 1].value;
      final curr = series[i].value;
      if (prev > 0) {
        returns[i] = (curr - prev) / prev;
      }
    }

    final detected = <SpikeEvent>[];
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

      if (z.abs() < minZScore && retPct.abs() < math.max(minAbsReturnPct, 999)) {
        continue;
      }
      if (retPct.abs() < minAbsReturnPct) continue;

      double? fwd5;
      if (i + 5 < series.length && pt.value > 0) {
        fwd5 = ((series[i + 5].value - pt.value) / pt.value) * 100.0;
      }
      double? fwd20;
      if (i + 20 < series.length && pt.value > 0) {
        fwd20 = ((series[i + 20].value - pt.value) / pt.value) * 100.0;
      }

      detected.add(
        SpikeEvent(
          symbol: symbol,
          date: pt.date,
          close: pt.value,
          prevClose: series[i - 1].value,
          returnPct: retPct,
          zScore: z,
          fwd5dPct: fwd5,
          fwd20dPct: fwd20,
          note: noteByDate[pt.date],
        ),
      );
    }

    detected.sort((a, b) => b.date.compareTo(a.date));

    var upCount = 0;
    var downCount = 0;
    var absSum = 0.0;
    final up5 = <double>[];
    final dn5 = <double>[];
    final up20 = <double>[];
    final dn20 = <double>[];

    for (final e in detected) {
      absSum += e.returnPct.abs();
      if (e.isUp) {
        upCount++;
        if (e.fwd5dPct != null) up5.add(e.fwd5dPct!);
        if (e.fwd20dPct != null) up20.add(e.fwd20dPct!);
      } else {
        downCount++;
        if (e.fwd5dPct != null) dn5.add(e.fwd5dPct!);
        if (e.fwd20dPct != null) dn20.add(e.fwd20dPct!);
      }
    }

    double? avgOf(List<double> xs) =>
        xs.isEmpty ? null : xs.reduce((a, b) => a + b) / xs.length;

    return SpikeSummary(
      events: detected,
      upCount: upCount,
      downCount: downCount,
      avgAbsMovePct: detected.isEmpty ? 0.0 : absSum / detected.length,
      avgFwd5dAfterUp: avgOf(up5),
      avgFwd5dAfterDown: avgOf(dn5),
      avgFwd20dAfterUp: avgOf(up20),
      avgFwd20dAfterDown: avgOf(dn20),
    );
  }
}
