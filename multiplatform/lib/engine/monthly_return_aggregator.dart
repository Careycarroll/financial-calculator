import 'factor_engine.dart';

/// Output of [aggregateDailyToMonthlyReturns], carrying both the monthly
/// return series and partial-month guard metadata for provenance & warnings.
class MonthlyAggregationResult {
  final List<MonthlyReturnPoint> returns;
  final String? droppedPartialMonth;
  final String? partialTrailingMonth;
  final bool usedPartialTrailingMonth;

  const MonthlyAggregationResult({
    required this.returns,
    this.droppedPartialMonth,
    this.partialTrailingMonth,
    this.usedPartialTrailingMonth = false,
  });

  /// Human-readable provenance note describing any partial-month handling.
  String? get provenanceNote {
    if (droppedPartialMonth != null) {
      return 'Dropped incomplete trailing month $droppedPartialMonth.';
    }
    if (usedPartialTrailingMonth && partialTrailingMonth != null) {
      return 'Includes incomplete trailing month $partialTrailingMonth (opt-in).';
    }
    return null;
  }
}

final RegExp _isoDailyRegex = RegExp(r'^(\d{4})-(\d{2})-(\d{2})');

/// Last Monday–Friday calendar day of `(year, month)`.
int _lastWeekdayOfMonth(int year, int month) {
  var d = DateTime.utc(year, month + 1, 0);
  while (d.weekday == DateTime.saturday || d.weekday == DateTime.sunday) {
    d = d.subtract(const Duration(days: 1));
  }
  return d.day;
}

/// Detects whether the trailing month `(year, month)` ending at [lastBarDay]
/// is incomplete relative to an explicit daily [asOfDate], [referenceNowUtc],
/// or a stale gap of 4+ calendar days before month-end.
bool _isTrailingMonthPartial({
  required int year,
  required int month,
  required int lastBarDay,
  String? asOfDate,
  DateTime? referenceNowUtc,
}) {
  final lastCalDay = DateTime.utc(year, month + 1, 0).day;
  final lastWeekday = _lastWeekdayOfMonth(year, month);

  final trimmedAsOf = asOfDate?.trim();
  if (trimmedAsOf != null && trimmedAsOf.isNotEmpty) {
    final m = _isoDailyRegex.firstMatch(trimmedAsOf);
    if (m != null) {
      final cutYear = int.parse(m.group(1)!);
      final cutMonth = int.parse(m.group(2)!);
      final cutDay = int.parse(m.group(3)!);
      if (cutYear == year && cutMonth == month && cutDay < lastWeekday) {
        return true;
      }
    }
  }

  final now = (referenceNowUtc ?? DateTime.now()).toUtc();
  if (year > now.year || (year == now.year && month > now.month)) {
    return true;
  }
  if (year == now.year && month == now.month && now.day < lastWeekday) {
    return true;
  }

  // Normal US equity month-end holidays/weekends leave at most 3 calendar
  // days before calendar month-end (e.g. Good Friday Mar 28 vs Mar 31 = 3).
  if (lastCalDay - lastBarDay >= 4) {
    return true;
  }
  return false;
}

/// Converts daily `(date, value)` bars into month-end simple returns (`YYYY-MM`).
///
/// Sorts input bars ascending by date, drops non-positive/malformed rows, and
/// by default excludes an incomplete trailing month so partial-month returns
/// are never mixed against full-month factor/macro series.
MonthlyAggregationResult aggregateDailyToMonthlyReturns(
  Iterable<({String date, double value})> bars, {
  String? asOfDate,
  bool includePartialTrailingMonth = false,
  DateTime? referenceNowUtc,
}) {
  final sorted = <({String date, double value})>[
    for (final b in bars)
      if (b.date.length >= 10 &&
          _isoDailyRegex.hasMatch(b.date) &&
          b.value.isFinite &&
          b.value > 0)
        (date: b.date.substring(0, 10), value: b.value),
  ]..sort((a, b) => a.date.compareTo(b.date));

  final monthClose = <String, ({int day, double value})>{};
  for (final bar in sorted) {
    final ym = bar.date.substring(0, 7);
    final day = int.tryParse(bar.date.substring(8, 10));
    if (day == null || day < 1 || day > 31) continue;
    monthClose[ym] = (day: day, value: bar.value);
  }

  final months = monthClose.keys.toList()..sort();
  if (months.isEmpty) {
    return const MonthlyAggregationResult(returns: []);
  }

  String? droppedPartialMonth;
  String? partialTrailingMonth;
  bool usedPartial = false;

  final trailingYm = months.last;
  final trailingYear = int.parse(trailingYm.substring(0, 4));
  final trailingMonth = int.parse(trailingYm.substring(5, 7));
  final trailingDay = monthClose[trailingYm]!.day;

  if (_isTrailingMonthPartial(
    year: trailingYear,
    month: trailingMonth,
    lastBarDay: trailingDay,
    asOfDate: asOfDate,
    referenceNowUtc: referenceNowUtc,
  )) {
    partialTrailingMonth = trailingYm;
    if (includePartialTrailingMonth) {
      usedPartial = true;
    } else {
      months.removeLast();
      droppedPartialMonth = trailingYm;
    }
  }

  if (months.length < 2) {
    return MonthlyAggregationResult(
      returns: const [],
      droppedPartialMonth: droppedPartialMonth,
      partialTrailingMonth: partialTrailingMonth,
      usedPartialTrailingMonth: usedPartial,
    );
  }

  final returns = <MonthlyReturnPoint>[];
  for (var i = 1; i < months.length; i++) {
    final prev = monthClose[months[i - 1]]!.value;
    final cur = monthClose[months[i]]!.value;
    if (prev > 0) {
      returns.add(MonthlyReturnPoint(date: months[i], ret: (cur / prev) - 1.0));
    }
  }

  return MonthlyAggregationResult(
    returns: returns,
    droppedPartialMonth: droppedPartialMonth,
    partialTrailingMonth: partialTrailingMonth,
    usedPartialTrailingMonth: usedPartial,
  );
}

/// Builds a consistent provenance note shared by UI and headless Market DB loaders.
String? buildMarketDbProvenanceNote({
  required String source,
  required int adjFallbackCount,
  required MonthlyAggregationResult aggregation,
}) {
  final parts = <String>[];
  if (source == 'yfinance') {
    parts.add(
      'Legacy DB rows written before adj_fallback tracking; re-sync to verify.',
    );
  } else if (adjFallbackCount > 0) {
    parts.add(
      '$adjFallbackCount daily row(s) fell back from missing adj_close to close.',
    );
  }
  final aggNote = aggregation.provenanceNote;
  if (aggNote != null) parts.add(aggNote);
  return parts.isEmpty ? null : parts.join(' ');
}
