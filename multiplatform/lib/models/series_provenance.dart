/// Describes how a price or return series was adjusted for corporate actions
/// (splits and dividends).
enum PriceAdjustmentType {
  totalReturnAdj('Total Return (Div + Split Adj)', 'TR Adj'),
  splitOnly('Split-Adjusted Only', 'Split Only'),
  priceOnly('Price Only (Unadjusted)', 'Price Only'),
  syntheticUnadjusted('Adjusted Minus Synthetic Yield', 'Synth Unadj'),
  macroLevel('Macro / Factor Series', 'Macro'),
  unknown('Unknown', 'Unknown');

  final String label;
  final String shortLabel;
  const PriceAdjustmentType(this.label, this.shortLabel);

  static PriceAdjustmentType fromNameOrUnknown(String? raw) {
    if (raw == null || raw.trim().isEmpty) return PriceAdjustmentType.unknown;
    final key = raw.trim();
    for (final v in PriceAdjustmentType.values) {
      if (v.name == key) return v;
    }
    return PriceAdjustmentType.unknown;
  }
}

/// Describes whether historical values represent a frozen vintage or live
/// retroactively revised data.
enum DataVintageStatus {
  latestRevised('Latest Revised'),
  frozenSnapshot('Frozen Snapshot'),
  unknown('Unknown');

  final String label;
  const DataVintageStatus(this.label);

  static DataVintageStatus fromNameOrUnknown(String? raw) {
    if (raw == null || raw.trim().isEmpty) return DataVintageStatus.unknown;
    final key = raw.trim();
    for (final v in DataVintageStatus.values) {
      if (v.name == key) return v;
    }
    return DataVintageStatus.unknown;
  }
}

/// Immutable provenance record tracking exact data source, corporate-action
/// adjustment method, date coverage, fallback flags, and optional point-in-time
/// cutoff for a single ticker or macro/factor series.
class SeriesProvenance {
  final String source;
  final PriceAdjustmentType adjustmentType;
  final String? asOfDate;
  final String? firstDate;
  final String? lastDate;
  final String? fetchedAt;
  final int? observationCount;
  final bool hasAdjustmentFallback;
  final DataVintageStatus vintageStatus;
  final String? note;

  const SeriesProvenance({
    required this.source,
    this.adjustmentType = PriceAdjustmentType.unknown,
    this.asOfDate,
    this.firstDate,
    this.lastDate,
    this.fetchedAt,
    this.observationCount,
    this.hasAdjustmentFallback = false,
    this.vintageStatus = DataVintageStatus.latestRevised,
    this.note,
  });

  /// True for legacy DB rows written before per-row `adj_fallback` tracking.
  bool get isLegacyUnverifiedSource => source == 'yfinance';

  SeriesProvenance copyWith({
    String? source,
    PriceAdjustmentType? adjustmentType,
    String? asOfDate,
    bool clearAsOfDate = false,
    String? firstDate,
    String? lastDate,
    String? fetchedAt,
    int? observationCount,
    bool? hasAdjustmentFallback,
    DataVintageStatus? vintageStatus,
    String? note,
  }) {
    return SeriesProvenance(
      source: source ?? this.source,
      adjustmentType: adjustmentType ?? this.adjustmentType,
      asOfDate: clearAsOfDate ? null : (asOfDate ?? this.asOfDate),
      firstDate: firstDate ?? this.firstDate,
      lastDate: lastDate ?? this.lastDate,
      fetchedAt: fetchedAt ?? this.fetchedAt,
      observationCount: observationCount ?? this.observationCount,
      hasAdjustmentFallback:
          hasAdjustmentFallback ?? this.hasAdjustmentFallback,
      vintageStatus: vintageStatus ?? this.vintageStatus,
      note: note ?? this.note,
    );
  }

  /// Compact one-line summary for chips, subtitles, and audit tables.
  String toShortSummary() {
    final parts = <String>[source, adjustmentType.shortLabel];
    if (hasAdjustmentFallback) parts.add('fallback');
    if (asOfDate != null && asOfDate!.isNotEmpty) parts.add('as-of $asOfDate');
    return parts.join(' · ');
  }

  Map<String, dynamic> toJson() => {
        'source': source,
        'adjustmentType': adjustmentType.name,
        if (asOfDate != null && asOfDate!.isNotEmpty) 'asOfDate': asOfDate,
        if (firstDate != null && firstDate!.isNotEmpty) 'firstDate': firstDate,
        if (lastDate != null && lastDate!.isNotEmpty) 'lastDate': lastDate,
        if (fetchedAt != null && fetchedAt!.isNotEmpty) 'fetchedAt': fetchedAt,
        if (observationCount != null) 'observationCount': observationCount,
        if (hasAdjustmentFallback) 'hasAdjustmentFallback': true,
        'vintageStatus': vintageStatus.name,
        if (note != null && note!.isNotEmpty) 'note': note,
      };

  factory SeriesProvenance.fromJson(Map<String, dynamic> json) {
    final rawSource = json['source'];
    final source = (rawSource is String && rawSource.trim().isNotEmpty)
        ? rawSource.trim()
        : 'unknown';
    return SeriesProvenance(
      source: source,
      adjustmentType: PriceAdjustmentType.fromNameOrUnknown(
        json['adjustmentType'] as String?,
      ),
      asOfDate: _nonEmpty(json['asOfDate'] as String?),
      firstDate: _nonEmpty(json['firstDate'] as String?),
      lastDate: _nonEmpty(json['lastDate'] as String?),
      fetchedAt: _nonEmpty(json['fetchedAt'] as String?),
      observationCount: (json['observationCount'] as num?)?.toInt(),
      hasAdjustmentFallback: json['hasAdjustmentFallback'] == true,
      vintageStatus: DataVintageStatus.fromNameOrUnknown(
        json['vintageStatus'] as String?,
      ),
      note: _nonEmpty(json['note'] as String?),
    );
  }

  static String? _nonEmpty(String? v) {
    if (v == null) return null;
    final t = v.trim();
    return t.isEmpty ? null : t;
  }

  /// Builds a canonical aggregate provenance map suitable for embedding in
  /// `ToolIoEnvelope.provenance`, `AssumptionAuditor`, and `RunMemoExporter`.
  static Map<String, dynamic> summarizeMap(
    Map<String, SeriesProvenance> bySeries, {
    String? asOfDate,
    PriceAdjustmentType? effectiveAdjustmentOverride,
    String? note,
  }) {
    final keys = bySeries.keys.toList()..sort();
    final sources = <String>{};
    final adjustments = <String>{};
    var hasFallback = false;
    var hasLegacyUnverified = false;
    final seriesJson = <String, dynamic>{};

    for (final k in keys) {
      final p = bySeries[k]!;
      sources.add(p.source);
      adjustments.add(
        (effectiveAdjustmentOverride ?? p.adjustmentType).name,
      );
      if (p.hasAdjustmentFallback) hasFallback = true;
      if (p.isLegacyUnverifiedSource) hasLegacyUnverified = true;
      seriesJson[k] = effectiveAdjustmentOverride == null
          ? p.toJson()
          : p.copyWith(adjustmentType: effectiveAdjustmentOverride).toJson();
    }

    final sortedSources = sources.toList()..sort();
    final sortedAdjustments = adjustments.toList()..sort();
    final trimmedAsOf = _nonEmpty(asOfDate);

    return {
      'asOfDate': ?trimmedAsOf,
      'sources': sortedSources,
      'adjustmentTypes': sortedAdjustments,
      'hasMixedSources': sortedSources.length > 1,
      'hasMixedAdjustments': sortedAdjustments.length > 1,
      'hasAdjustmentFallback': hasFallback,
      if (hasLegacyUnverified) 'hasLegacyUnverifiedSource': true,
      if (trimmedAsOf != null)
        'vintageStatus': DataVintageStatus.latestRevised.name,
      if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
      'series': seriesJson,
    };
  }
}

/// Normalizes a user/API `asOfDate` string (`YYYY-MM-DD` or `YYYY-MM`) into
/// `YYYY-MM` for monthly return series comparison, or returns `null` if blank.
String? normalizeAsOfYm(String? raw) {
  if (raw == null) return null;
  final s = raw.trim();
  if (s.isEmpty) return null;
  if (RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(s)) return s.substring(0, 7);
  if (RegExp(r'^\d{4}-\d{2}$').hasMatch(s)) return s;
  return s;
}

/// Normalizes a user/API `asOfDate` string (`YYYY-MM-DD` or `YYYY-MM`) into a
/// date prefix usable for lexicographical `<=` filtering of daily bars.
/// A `YYYY-MM` cutoff maps to `YYYY-MM-31` so all trading days inside that
/// month are included while subsequent months are strictly excluded.
String? normalizeAsOfDailyCutoff(String? raw) {
  if (raw == null) return null;
  final s = raw.trim();
  if (s.isEmpty) return null;
  if (RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(s)) return s.substring(0, 10);
  if (RegExp(r'^\d{4}-\d{2}$').hasMatch(s)) return '$s-31';
  return s;
}
