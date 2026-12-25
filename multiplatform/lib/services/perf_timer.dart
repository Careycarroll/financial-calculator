import 'package:flutter/foundation.dart';

import 'diagnostics_log.dart';

/// A single recorded debug timing measurement.
class PerfEntry {
  final String label;
  final int elapsedMs;
  final DateTime timestamp;

  const PerfEntry({
    required this.label,
    required this.elapsedMs,
    required this.timestamp,
  });
}

/// Aggregated statistics for a single timing label.
class PerfStats {
  final String label;
  final int count;
  final int minMs;
  final double avgMs;
  final int maxMs;

  const PerfStats({
    required this.label,
    required this.count,
    required this.minMs,
    required this.avgMs,
    required this.maxMs,
  });
}

/// Zero-overhead debug-only stopwatch helper for profiling studio builds
/// and engine calls. Streams `[PERF]` entries into [DiagnosticsLog] and
/// retains recent samples for aggregated profiling in Dev Inspector.
abstract final class PerfTimer {
  static const int _maxEntries = 200;

  static final ValueNotifier<List<PerfEntry>> entries =
      ValueNotifier<List<PerfEntry>>(const []);

  static void record(String label, int elapsedMs) {
    if (!kDebugMode) return;
    DiagnosticsLog.instance.log(
      'PERF',
      '$label: $elapsedMs ms',
      tag: DiagnosticTag.perf,
    );
    final next = <PerfEntry>[
      PerfEntry(label: label, elapsedMs: elapsedMs, timestamp: DateTime.now()),
      ...entries.value,
    ];
    if (next.length > _maxEntries) {
      next.removeRange(_maxEntries, next.length);
    }
    entries.value = next;
  }

  /// Aggregates [entries] by label, sorted slowest `maxMs` first.
  static List<PerfStats> summary() {
    final grouped = <String, List<int>>{};
    for (final e in entries.value) {
      (grouped[e.label] ??= <int>[]).add(e.elapsedMs);
    }
    final out = <PerfStats>[];
    for (final entry in grouped.entries) {
      final vals = entry.value;
      final minV = vals.reduce((a, b) => a < b ? a : b);
      final maxV = vals.reduce((a, b) => a > b ? a : b);
      final sum = vals.fold<int>(0, (a, b) => a + b);
      out.add(
        PerfStats(
          label: entry.key,
          count: vals.length,
          minMs: minV,
          avgMs: sum / vals.length,
          maxMs: maxV,
        ),
      );
    }
    out.sort((a, b) => b.maxMs.compareTo(a.maxMs));
    return out;
  }

  static void clear() {
    entries.value = const [];
  }

  static T measure<T>(String label, T Function() action) {
    if (!kDebugMode) return action();
    final sw = Stopwatch()..start();
    try {
      return action();
    } finally {
      sw.stop();
      record(label, sw.elapsedMilliseconds);
    }
  }

  static Future<T> measureAsync<T>(
    String label,
    Future<T> Function() action,
  ) async {
    if (!kDebugMode) return action();
    final sw = Stopwatch()..start();
    try {
      return await action();
    } finally {
      sw.stop();
      record(label, sw.elapsedMilliseconds);
    }
  }
}
