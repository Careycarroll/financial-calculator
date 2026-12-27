import '../models/tool_validation.dart';

/// Event/thesis category for a [MarketHypothesis].
enum HypothesisCategory {
  macro(label: 'Macro'),
  industry(label: 'Industry'),
  earnings(label: 'Earnings'),
  policy(label: 'Policy'),
  geopolitical(label: 'Geopolitical'),
  positionThesis(label: 'Position Thesis');

  final String label;

  const HypothesisCategory({required this.label});
}

/// Direction of the testable prediction made by a [MarketHypothesis].
enum HypothesisDirection {
  bullish(label: 'Bullish'),
  bearish(label: 'Bearish'),
  relativeOutperform(label: 'Relative Outperform');

  final String label;

  const HypothesisDirection({required this.label});
}

/// Actual portfolio action taken — kept separate from the thesis direction.
enum HypothesisDecision {
  hold(label: 'Hold'),
  swap(label: 'Swap'),
  watch(label: 'Watch');

  final String label;

  const HypothesisDecision({required this.label});
}

/// Review lifecycle status derived from elapsed horizon and appended reviews.
enum HypothesisStatus {
  pending(label: 'Pending'),
  dueForReview(label: 'Due for Review'),
  reviewed(label: 'Reviewed');

  final String label;

  const HypothesisStatus({required this.label});
}

/// A single structured key/value observation captured at note time.
class HypothesisDataPoint {
  final String label;
  final String value;
  final String? unit;
  final String? source;

  const HypothesisDataPoint({
    required this.label,
    required this.value,
    this.unit,
    this.source,
  });

  Map<String, dynamic> toJson() => {
        'label': label,
        'value': value,
        if (unit != null) 'unit': unit,
        if (source != null) 'source': source,
      };

  factory HypothesisDataPoint.fromJson(Map<String, dynamic> json) =>
      HypothesisDataPoint(
        label: (json['label'] as String?) ?? '',
        value: (json['value'] as String?) ?? '',
        unit: json['unit'] as String?,
        source: json['source'] as String?,
      );
}

/// Attached news headline, SEC filing, or manual article linked to a thesis.
///
/// Users can curate pulled headlines (removing irrelevant items or adding
/// manual links) before locking the immutable [MarketHypothesis].
class HypothesisArticle {
  final String title;
  final String? url;
  final String? source;
  final String? publishedAt;

  /// Optional preserved excerpt or personal takeaway in case the link dies.
  final String? excerpt;

  const HypothesisArticle({
    required this.title,
    this.url,
    this.source,
    this.publishedAt,
    this.excerpt,
  });

  Map<String, dynamic> toJson() => {
        'title': title,
        if (url != null) 'url': url,
        if (source != null) 'source': source,
        if (publishedAt != null) 'publishedAt': publishedAt,
        if (excerpt != null) 'excerpt': excerpt,
      };

  factory HypothesisArticle.fromJson(Map<String, dynamic> json) =>
      HypothesisArticle(
        title: (json['title'] as String?) ?? '',
        url: json['url'] as String?,
        source: json['source'] as String?,
        publishedAt: json['publishedAt'] as String?,
        excerpt: json['excerpt'] as String?,
      );
}

/// Optional market/regime context stamped on the hypothesis `asOfDate`.
class HypothesisMacroContext {
  final double? vix;
  final double? spy1mPct;
  final double? spy3mPct;
  final double? treasury10yPct;

  const HypothesisMacroContext({
    this.vix,
    this.spy1mPct,
    this.spy3mPct,
    this.treasury10yPct,
  });

  Map<String, dynamic> toJson() => {
        if (vix != null) 'vix': vix,
        if (spy1mPct != null) 'spy1mPct': spy1mPct,
        if (spy3mPct != null) 'spy3mPct': spy3mPct,
        if (treasury10yPct != null) 'treasury10yPct': treasury10yPct,
      };

  factory HypothesisMacroContext.fromJson(Map<String, dynamic> json) =>
      HypothesisMacroContext(
        vix: (json['vix'] as num?)?.toDouble(),
        spy1mPct: (json['spy1mPct'] as num?)?.toDouble(),
        spy3mPct: (json['spy3mPct'] as num?)?.toDouble(),
        treasury10yPct: (json['treasury10yPct'] as num?)?.toDouble(),
      );
}

final RegExp _isoDateRe = RegExp(r'^\d{4}-\d{2}-\d{2}$');

void _requireIsoDate(String value, String field) {
  if (!_isoDateRe.hasMatch(value) || DateTime.tryParse(value) == null) {
    throw ToolValidationException(
      code: ToolErrorCodes.invalidBounds,
      field: field,
      message: 'Expected ISO date YYYY-MM-DD, got "$value".',
    );
  }
}

String? _normalizeOptionalTicker(String? value) {
  if (value == null) return null;
  final norm = value.trim().toUpperCase();
  return norm.isEmpty ? null : norm;
}

String? _normalizeOptionalId(String? value) {
  if (value == null) return null;
  final norm = value.trim();
  return norm.isEmpty ? null : norm;
}

/// Immutable thesis snapshot logged before the outcome is known.
///
/// Post-mortem evaluations and notes are stored separately in
/// [HypothesisReview] records linked by [id] to prevent hindsight edits.
class MarketHypothesis {
  static const List<int> standardHorizons = [14, 30, 63, 126, 252];

  final String id;

  /// ISO date (`YYYY-MM-DD`) anchoring the entry price lookup.
  final String asOfDate;
  final HypothesisCategory category;
  final String eventSummary;
  final String reasoning;
  final String invalidationNote;
  final List<HypothesisDataPoint> dataPoints;
  final List<HypothesisArticle> articles;
  final List<String> affectedTickers;
  final HypothesisDirection direction;
  final String benchmarkTicker;

  /// Optional secondary "do-nothing" counterfactual ticker (e.g. `SGOV` cash
  /// hurdle or an incumbent holding) tracked alongside [benchmarkTicker].
  final String? counterfactualTicker;

  /// Horizon length in trading days (commonly 14, 30, 63, 126, or 252).
  final int horizonDays;

  /// Subjective confidence from 1 (low) to 5 (high) for calibration tracking.
  final int confidence;
  final HypothesisDecision decision;

  /// Optional sizing/discipline fields for separating directional hits from
  /// actionably profitable trades.
  final double? positionSizePct;
  final double? expectedExcessDecimal;
  final String? stopRule;
  /// Optional reproducible `ToolIoEnvelope.runId` values attached as evidence.
  final List<String> linkedRunIds;

  /// Optional content-addressed [MarketDataSnapshot] ID pinned as of [asOfDate].
  final String? dataSnapshotId;
  final HypothesisMacroContext? macroContext;
  final String createdAt;

  MarketHypothesis({
    required this.id,
    required this.asOfDate,
    required this.category,
    required this.eventSummary,
    required this.reasoning,
    required this.invalidationNote,
    this.dataPoints = const [],
    this.articles = const [],
    required List<String> affectedTickers,
    required this.direction,
    this.benchmarkTicker = 'SPY',
    String? counterfactualTicker,
    required this.horizonDays,
    required this.confidence,
    required this.decision,
    this.positionSizePct,
    this.expectedExcessDecimal,
    this.stopRule,
    List<String> linkedRunIds = const [],
    String? dataSnapshotId,
    this.macroContext,
    required this.createdAt,
  })  : affectedTickers = List.unmodifiable(
          affectedTickers
              .map((t) => t.trim().toUpperCase())
              .where((t) => t.isNotEmpty),
        ),
        counterfactualTicker = _normalizeOptionalTicker(counterfactualTicker),
        dataSnapshotId = _normalizeOptionalId(dataSnapshotId),
        linkedRunIds = List.unmodifiable(
          linkedRunIds
              .map((r) => r.trim())
              .where((r) => r.isNotEmpty)
              .toSet(),
        ) {
    if (id.trim().isEmpty) {
      throw const ToolValidationException(
        code: ToolErrorCodes.invalidBounds,
        field: 'id',
        message: 'Hypothesis id must not be empty.',
      );
    }
    _requireIsoDate(asOfDate, 'asOfDate');
    if (this.affectedTickers.isEmpty) {
      throw const ToolValidationException(
        code: ToolErrorCodes.insufficientAssets,
        field: 'affectedTickers',
        message: 'Provide at least one affected ticker.',
      );
    }
    if (benchmarkTicker.trim().isEmpty) {
      throw const ToolValidationException(
        code: ToolErrorCodes.invalidBounds,
        field: 'benchmarkTicker',
        message: 'Benchmark ticker must not be empty.',
      );
    }
    if (horizonDays <= 0) {
      throw const ToolValidationException(
        code: ToolErrorCodes.invalidHorizon,
        field: 'horizonDays',
        message: 'Horizon days must be > 0.',
      );
    }
    if (confidence < 1 || confidence > 5) {
      throw const ToolValidationException(
        code: ToolErrorCodes.invalidBounds,
        field: 'confidence',
        message: 'Confidence must be between 1 and 5.',
      );
    }
  }

  /// Approximate calendar due date for [horizonDays] trading days (~252/365).
  DateTime get approximateDueDate {
    final start = DateTime.parse(asOfDate);
    final calDays = (horizonDays * 365.0 / 252.0).ceil();
    return start.add(Duration(days: calDays));
  }

  bool isDueBy(DateTime today) => !today.isBefore(approximateDueDate);

  Map<String, dynamic> toJson() => {
        'id': id,
        'asOfDate': asOfDate,
        'category': category.name,
        'eventSummary': eventSummary,
        'reasoning': reasoning,
        'invalidationNote': invalidationNote,
        'dataPoints': [for (final d in dataPoints) d.toJson()],
        'articles': [for (final a in articles) a.toJson()],
        'affectedTickers': affectedTickers,
        'direction': direction.name,
        'benchmarkTicker': benchmarkTicker.trim().toUpperCase(),
        if (counterfactualTicker != null)
          'counterfactualTicker': counterfactualTicker,
        'horizonDays': horizonDays,
        'confidence': confidence,
        'decision': decision.name,
        if (positionSizePct != null) 'positionSizePct': positionSizePct,
        if (expectedExcessDecimal != null)
          'expectedExcessDecimal': expectedExcessDecimal,
        if (stopRule != null) 'stopRule': stopRule,
        if (linkedRunIds.isNotEmpty) 'linkedRunIds': linkedRunIds,
        if (dataSnapshotId != null) 'dataSnapshotId': dataSnapshotId,
        if (macroContext != null) 'macroContext': macroContext!.toJson(),
        'createdAt': createdAt,
      };

  factory MarketHypothesis.fromJson(Map<String, dynamic> json) {
    final rawData = (json['dataPoints'] as List<dynamic>?) ?? const [];
    final rawArticles = (json['articles'] as List<dynamic>?) ?? const [];
    final rawTickers = (json['affectedTickers'] as List<dynamic>?) ?? const [];
    final rawRunIds = (json['linkedRunIds'] as List<dynamic>?) ?? const [];
    final macroJson = json['macroContext'];
    return MarketHypothesis(
      id: (json['id'] as String?) ?? '',
      asOfDate: (json['asOfDate'] as String?) ?? '',
      category: HypothesisCategory.values.firstWhere(
        (e) => e.name == json['category'],
        orElse: () => HypothesisCategory.positionThesis,
      ),
      eventSummary: (json['eventSummary'] as String?) ?? '',
      reasoning: (json['reasoning'] as String?) ?? '',
      invalidationNote: (json['invalidationNote'] as String?) ?? '',
      dataPoints: [
        for (final entry in rawData)
          if (entry is Map)
            HypothesisDataPoint.fromJson(Map<String, dynamic>.from(entry)),
      ],
      articles: [
        for (final entry in rawArticles)
          if (entry is Map)
            HypothesisArticle.fromJson(Map<String, dynamic>.from(entry)),
      ],
      affectedTickers: [
        for (final t in rawTickers)
          if (t is String) t,
      ],
      direction: HypothesisDirection.values.firstWhere(
        (e) => e.name == json['direction'],
        orElse: () => HypothesisDirection.bullish,
      ),
      benchmarkTicker: (json['benchmarkTicker'] as String?) ?? 'SPY',
      counterfactualTicker: json['counterfactualTicker'] as String?,
      horizonDays: (json['horizonDays'] as num?)?.toInt() ?? 63,
      confidence: (json['confidence'] as num?)?.toInt() ?? 3,
      decision: HypothesisDecision.values.firstWhere(
        (e) => e.name == json['decision'],
        orElse: () => HypothesisDecision.watch,
      ),
      positionSizePct: (json['positionSizePct'] as num?)?.toDouble(),
      expectedExcessDecimal:
          (json['expectedExcessDecimal'] as num?)?.toDouble(),
      stopRule: json['stopRule'] as String?,
      linkedRunIds: [
        for (final r in rawRunIds)
          if (r is String) r,
      ],
      dataSnapshotId: json['dataSnapshotId'] as String?,
      macroContext: macroJson is Map
          ? HypothesisMacroContext.fromJson(
              Map<String, dynamic>.from(macroJson),
            )
          : null,
      createdAt: (json['createdAt'] as String?) ?? '',
    );
  }
}

/// Separate appendable evaluation / post-mortem record attached to a
/// [MarketHypothesis] without mutating the original thesis.
class HypothesisReview {
  final String hypothesisId;
  final String reviewedAt;
  final String entryDate;
  final String exitDate;
  final int tradingDaysElapsed;

  /// Decimal returns (e.g. `0.08` = +8%).
  final double grossReturnDecimal;
  final double benchmarkReturnDecimal;
  final double excessReturnDecimal;
  final double? counterfactualReturnDecimal;
  final double? counterfactualExcessReturnDecimal;
  final double frictionBps;
  final double netExcessReturnDecimal;
  final double maxDrawdownDecimal;
  final bool hit;
  final bool invalidationTriggered;
  final String postMortemNote;

  /// Optional content-addressed [MarketDataSnapshot] ID of the daily series
  /// used to compute this review (trimmed to [exitDate]).
  final String? dataSnapshotId;

  const HypothesisReview({
    required this.hypothesisId,
    required this.reviewedAt,
    required this.entryDate,
    required this.exitDate,
    required this.tradingDaysElapsed,
    required this.grossReturnDecimal,
    required this.benchmarkReturnDecimal,
    required this.excessReturnDecimal,
    this.counterfactualReturnDecimal,
    this.counterfactualExcessReturnDecimal,
    this.frictionBps = 0.0,
    required this.netExcessReturnDecimal,
    required this.maxDrawdownDecimal,
    required this.hit,
    this.invalidationTriggered = false,
    this.postMortemNote = '',
    this.dataSnapshotId,
  });

  Map<String, dynamic> toJson() => {
        'hypothesisId': hypothesisId,
        'reviewedAt': reviewedAt,
        'entryDate': entryDate,
        'exitDate': exitDate,
        'tradingDaysElapsed': tradingDaysElapsed,
        'grossReturnDecimal': grossReturnDecimal,
        'benchmarkReturnDecimal': benchmarkReturnDecimal,
        'excessReturnDecimal': excessReturnDecimal,
        if (counterfactualReturnDecimal != null)
          'counterfactualReturnDecimal': counterfactualReturnDecimal,
        if (counterfactualExcessReturnDecimal != null)
          'counterfactualExcessReturnDecimal': counterfactualExcessReturnDecimal,
        'frictionBps': frictionBps,
        'netExcessReturnDecimal': netExcessReturnDecimal,
        'maxDrawdownDecimal': maxDrawdownDecimal,
        'hit': hit,
        'invalidationTriggered': invalidationTriggered,
        'postMortemNote': postMortemNote,
        if (dataSnapshotId != null) 'dataSnapshotId': dataSnapshotId,
      };

  factory HypothesisReview.fromJson(Map<String, dynamic> json) =>
      HypothesisReview(
        hypothesisId: (json['hypothesisId'] as String?) ?? '',
        reviewedAt: (json['reviewedAt'] as String?) ?? '',
        entryDate: (json['entryDate'] as String?) ?? '',
        exitDate: (json['exitDate'] as String?) ?? '',
        tradingDaysElapsed:
            (json['tradingDaysElapsed'] as num?)?.toInt() ?? 0,
        grossReturnDecimal:
            (json['grossReturnDecimal'] as num?)?.toDouble() ?? 0.0,
        benchmarkReturnDecimal:
            (json['benchmarkReturnDecimal'] as num?)?.toDouble() ?? 0.0,
        excessReturnDecimal:
            (json['excessReturnDecimal'] as num?)?.toDouble() ?? 0.0,
        counterfactualReturnDecimal:
            (json['counterfactualReturnDecimal'] as num?)?.toDouble(),
        counterfactualExcessReturnDecimal:
            (json['counterfactualExcessReturnDecimal'] as num?)?.toDouble(),
        frictionBps: (json['frictionBps'] as num?)?.toDouble() ?? 0.0,
        netExcessReturnDecimal:
            (json['netExcessReturnDecimal'] as num?)?.toDouble() ?? 0.0,
        maxDrawdownDecimal:
            (json['maxDrawdownDecimal'] as num?)?.toDouble() ?? 0.0,
        hit: (json['hit'] as bool?) ?? false,
        invalidationTriggered:
            (json['invalidationTriggered'] as bool?) ?? false,
        postMortemNote: (json['postMortemNote'] as String?) ?? '',
        dataSnapshotId: _normalizeOptionalId(json['dataSnapshotId'] as String?),
      );
}

/// Reviewable draft thesis staged by opt-in MCP `--allow-writes` tooling
/// (#317). Stored separately from immutable [MarketHypothesis] snapshots until
/// explicitly promoted by the user.
class MarketHypothesisDraft {
  final String id;
  final MarketHypothesis hypothesis;
  final String stagedAt;
  final String source;
  final bool overrideUsed;
  final String? overrideReason;
  final List<String> criticalFlags;

  const MarketHypothesisDraft({
    required this.id,
    required this.hypothesis,
    required this.stagedAt,
    this.source = 'mcp',
    this.overrideUsed = false,
    this.overrideReason,
    this.criticalFlags = const [],
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'hypothesis': hypothesis.toJson(),
        'stagedAt': stagedAt,
        'source': source,
        'overrideUsed': overrideUsed,
        if (overrideReason != null) 'overrideReason': overrideReason,
        if (criticalFlags.isNotEmpty) 'criticalFlags': criticalFlags,
      };

  factory MarketHypothesisDraft.fromJson(Map<String, dynamic> json) {
    final hyp = MarketHypothesis.fromJson(
      Map<String, dynamic>.from(json['hypothesis'] as Map),
    );
    return MarketHypothesisDraft(
      id: (json['id'] as String?) ?? hyp.id,
      hypothesis: hyp,
      stagedAt: (json['stagedAt'] as String?) ?? hyp.createdAt,
      source: (json['source'] as String?) ?? 'mcp',
      overrideUsed: (json['overrideUsed'] as bool?) ?? false,
      overrideReason: json['overrideReason'] as String?,
      criticalFlags: [
        if (json['criticalFlags'] is List)
          for (final c in json['criticalFlags'] as List)
            if (c is String) c,
      ],
    );
  }
}
