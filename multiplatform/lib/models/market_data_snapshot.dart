import 'dart:convert';

import 'tool_io_envelope.dart';

/// Immutable, content-addressed snapshot of market price / macro observations
/// pinned to a specific [asOfDate] so re-running an input envelope later
/// reproduces the exact same result.
class MarketDataSnapshot {
  final String snapshotId;
  final String asOfDate;
  final Map<String, List<({String date, double value})>> series;

  const MarketDataSnapshot({
    required this.snapshotId,
    required this.asOfDate,
    required this.series,
  });

  /// Builds a frozen snapshot by trimming any observations after [asOfDate]
  /// and computing a deterministic content-hashed [snapshotId].
  factory MarketDataSnapshot.freeze({
    required String asOfDate,
    required Map<String, List<({String date, double value})>> series,
  }) {
    final trimmed = <String, List<({String date, double value})>>{};
    final sortedKeys = series.keys.toList()..sort();
    for (final k in sortedKeys) {
      final pts = series[k]!
          .where((p) => p.date.compareTo(asOfDate) <= 0)
          .toList()
        ..sort((a, b) => a.date.compareTo(b.date));
      trimmed[k] = pts;
    }
    final id = computeSnapshotId(asOfDate: asOfDate, series: trimmed);
    return MarketDataSnapshot(
      snapshotId: id,
      asOfDate: asOfDate,
      series: trimmed,
    );
  }

  /// Deterministic 64-bit FNV-1a hex hash of the snapshot contents.
  static String computeSnapshotId({
    required String asOfDate,
    required Map<String, List<({String date, double value})>> series,
  }) {
    final sortedKeys = series.keys.toList()..sort();
    final payload = ToolIoEnvelope.canonicalJsonEncode({
      'asOfDate': asOfDate,
      'series': {
        for (final key in sortedKeys)
          key: [
            for (final p in series[key]!) {'d': p.date, 'v': p.value},
          ],
      },
    });
    var hash = BigInt.parse('cbf29ce484222325', radix: 16);
    final prime = BigInt.parse('100000001b3', radix: 16);
    final mask = (BigInt.one << 64) - BigInt.one;
    for (final byte in utf8.encode(payload)) {
      hash = ((hash ^ BigInt.from(byte)) * prime) & mask;
    }
    return 'snap_${hash.toRadixString(16).padLeft(16, '0')}';
  }

  Map<String, dynamic> toJson() => {
        'snapshotId': snapshotId,
        'asOfDate': asOfDate,
        'series': {
          for (final entry in series.entries)
            entry.key: [
              for (final p in entry.value)
                {'date': p.date, 'value': p.value},
            ],
        },
      };

  factory MarketDataSnapshot.fromJson(Map<String, dynamic> json) {
    final asOfDate = json['asOfDate'] as String?;
    final rawSeries = json['series'];
    if (asOfDate == null || asOfDate.isEmpty || rawSeries is! Map) {
      throw const FormatException(
        'MarketDataSnapshot requires non-empty "asOfDate" and object "series".',
      );
    }
    final parsed = <String, List<({String date, double value})>>{};
    for (final entry in rawSeries.entries) {
      final list = entry.value;
      if (list is! List) continue;
      parsed[entry.key.toString()] = [
        for (final item in list)
          if (item is Map)
            (
              date: item['date'].toString(),
              value: (item['value'] as num).toDouble(),
            ),
      ];
    }
    final id = (json['snapshotId'] as String?) ??
        computeSnapshotId(asOfDate: asOfDate, series: parsed);
    return MarketDataSnapshot(
      snapshotId: id,
      asOfDate: asOfDate,
      series: parsed,
    );
  }
}
