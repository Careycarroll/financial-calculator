import 'dart:math' as math;
import 'dart:typed_data';

import '../models/saved_portfolio.dart';
import '../models/tool_validation.dart';
import 'factor_engine.dart';
import 'portfolio_backtest_engine.dart';

/// Commonly excluded "Magnificent 7" equity tickers (includes both Alphabet
/// share classes `GOOGL` and `GOOG`).
const Set<String> kMag7Tickers = {
  'AAPL',
  'MSFT',
  'NVDA',
  'AMZN',
  'GOOGL',
  'GOOG',
  'META',
  'TSLA',
};

/// Discriminator for synthetic benchmark recipes.
enum SyntheticBenchmarkKind {
  weightedBasket('Weighted Basket'),
  inflationPlusSpread('Inflation + Spread'),
  riskFreePlusSpread('Risk-Free + Spread'),
  compositeBlend('Composite Blend');

  final String label;

  const SyntheticBenchmarkKind(this.label);

  static SyntheticBenchmarkKind fromName(String name) {
    for (final k in values) {
      if (k.name == name) return k;
    }
    throw ToolValidationException(
      code: ToolErrorCodes.ambiguousUnit,
      field: 'spec.kind',
      message: 'Unknown SyntheticBenchmarkKind "$name".',
    );
  }
}

/// Weighting rule for [SyntheticBenchmarkKind.weightedBasket] specs.
enum BasketWeightingScheme {
  custom('Custom Weights'),
  equalWeight('Equal Weight');

  final String label;

  const BasketWeightingScheme(this.label);
}

/// Handling rule when constituent return histories start or end on different dates.
enum MissingHistoryPolicy {
  /// Strict intersection: only months where every included ticker has data.
  commonWindow('Common Window'),

  /// Renormalize across whichever included tickers have data in each month.
  dynamicAvailable('Dynamic Available');

  final String label;

  const MissingHistoryPolicy(this.label);
}

/// Monthly compounding rule for inflation-plus and risk-free-plus hurdle specs.
enum SpreadCompounding {
  /// `(1 + base_t) * (1 + spreadAnnual)^(1/12) - 1`.
  geometric('Geometric'),

  /// `base_t + spreadAnnual / 12`.
  additive('Additive');

  final String label;

  const SpreadCompounding(this.label);
}

/// Monthly inflation rate observation in decimal form (e.g., `0.0025` = +0.25% MoM).
class InflationObservation {
  final String date;
  final double monthlyRate;

  const InflationObservation({
    required this.date,
    required this.monthlyRate,
  });
}

/// Raw index level observation (e.g., FRED `CPIAUCSL`, `CPILFESL`, `PCEPI`)
/// converted to MoM decimal rates by [buildMonthlyInflationFromIndexLevel].
class IndexLevelObservation {
  final String date;
  final double level;

  const IndexLevelObservation({
    required this.date,
    required this.level,
  });
}

/// JSON-serializable recipe defining a reusable synthetic benchmark.
class SyntheticBenchmarkSpec {
  final String id;
  final String name;
  final SyntheticBenchmarkKind kind;

  /// Explicit ticker weights (decimal) for `weightedBasket` (`custom`) or
  /// `compositeBlend`. Tickers may reference `universeFunds` or `childSpecs`.
  final Map<String, double> weights;

  /// Optional ticker universe for `weightedBasket` when using `equalWeight`.
  /// If empty and `weights` is non-empty, keys from `weights` are used.
  final List<String> tickers;

  /// Tickers excluded before renormalization (e.g., [kMag7Tickers]).
  final Set<String> excludedTickers;

  final BasketWeightingScheme weightingScheme;
  final MissingHistoryPolicy missingHistoryPolicy;
  final RebalanceFrequency rebalance;

  /// Round-trip bps per rebalanced dollar (matches `portfolio_backtest_engine`:
  /// `txCost = oneWayTurnover * postTotal * rebalanceCostBps / 10000`).
  final double rebalanceCostBps;

  /// Annualized fee/drag in basis points compounded geometrically per month.
  final double annualFeeBps;

  /// Annualized real or excess spread (decimal) for `inflationPlusSpread` and
  /// `riskFreePlusSpread` (e.g., `0.04` = +4.0%/yr).
  final double spreadAnnual;
  final SpreadCompounding spreadCompounding;

  /// Point-in-time lag in months applied forward to inflation/RF observations.
  final int lagMonths;

  /// Child benchmark specs referenced by ID in `weights` for `compositeBlend`.
  final List<SyntheticBenchmarkSpec> childSpecs;

  const SyntheticBenchmarkSpec({
    required this.id,
    required this.name,
    required this.kind,
    this.weights = const {},
    this.tickers = const [],
    this.excludedTickers = const {},
    this.weightingScheme = BasketWeightingScheme.custom,
    this.missingHistoryPolicy = MissingHistoryPolicy.commonWindow,
    this.rebalance = RebalanceFrequency.quarterly,
    this.rebalanceCostBps = 0.0,
    this.annualFeeBps = 0.0,
    this.spreadAnnual = 0.0,
    this.spreadCompounding = SpreadCompounding.geometric,
    this.lagMonths = 0,
    this.childSpecs = const [],
  });

  /// Preset factory for equal-weight baskets excluding a set of tickers
  /// (defaults to [kMag7Tickers] with quarterly rebalancing).
  factory SyntheticBenchmarkSpec.equalWeightExTickers({
    String id = 'SYNTH_EW_EX_MAG7',
    String name = 'Equal-Weight ex-Mag7 (Quarterly)',
    required List<String> universeTickers,
    Set<String> excludedTickers = kMag7Tickers,
    RebalanceFrequency rebalance = RebalanceFrequency.quarterly,
    MissingHistoryPolicy missingHistoryPolicy = MissingHistoryPolicy.dynamicAvailable,
    double rebalanceCostBps = 0.0,
    double annualFeeBps = 0.0,
  }) {
    return SyntheticBenchmarkSpec(
      id: id,
      name: name,
      kind: SyntheticBenchmarkKind.weightedBasket,
      tickers: universeTickers,
      excludedTickers: excludedTickers,
      weightingScheme: BasketWeightingScheme.equalWeight,
      missingHistoryPolicy: missingHistoryPolicy,
      rebalance: rebalance,
      rebalanceCostBps: rebalanceCostBps,
      annualFeeBps: annualFeeBps,
    );
  }

  /// Preset factory for `CPI + spread` (or any monthly inflation series).
  factory SyntheticBenchmarkSpec.cpiPlusSpread({
    String id = 'SYNTH_CPI_PLUS',
    String? name,
    required double spreadAnnual,
    SpreadCompounding compounding = SpreadCompounding.geometric,
    int lagMonths = 0,
    double annualFeeBps = 0.0,
  }) {
    final pct = (spreadAnnual * 100).toStringAsFixed(1);
    return SyntheticBenchmarkSpec(
      id: id,
      name: name ?? 'CPI + $pct%',
      kind: SyntheticBenchmarkKind.inflationPlusSpread,
      spreadAnnual: spreadAnnual,
      spreadCompounding: compounding,
      lagMonths: lagMonths,
      annualFeeBps: annualFeeBps,
    );
  }

  /// Preset factory for `T-Bill / RF + spread`.
  factory SyntheticBenchmarkSpec.riskFreePlusSpread({
    String id = 'SYNTH_RF_PLUS',
    String? name,
    required double spreadAnnual,
    SpreadCompounding compounding = SpreadCompounding.geometric,
    int lagMonths = 0,
    double annualFeeBps = 0.0,
  }) {
    final pct = (spreadAnnual * 100).toStringAsFixed(1);
    return SyntheticBenchmarkSpec(
      id: id,
      name: name ?? 'Risk-Free + $pct%',
      kind: SyntheticBenchmarkKind.riskFreePlusSpread,
      spreadAnnual: spreadAnnual,
      spreadCompounding: compounding,
      lagMonths: lagMonths,
      annualFeeBps: annualFeeBps,
    );
  }

  /// Converts a [SavedPortfolio] into a reusable [weightedBasket] spec,
  /// merging duplicate ticker rows and optionally excluding tickers.
  factory SyntheticBenchmarkSpec.fromSavedPortfolio(
    SavedPortfolio portfolio, {
    String? id,
    String? name,
    Set<String> excludedTickers = const {},
    RebalanceFrequency rebalance = RebalanceFrequency.quarterly,
    MissingHistoryPolicy missingHistoryPolicy = MissingHistoryPolicy.commonWindow,
    double rebalanceCostBps = 0.0,
    double annualFeeBps = 0.0,
  }) {
    final merged = <String, double>{};
    for (final h in portfolio.holdings) {
      final t = h.ticker.trim().toUpperCase();
      if (t.isEmpty) continue;
      merged[t] = (merged[t] ?? 0.0) + h.weightPct / 100.0;
    }
    return SyntheticBenchmarkSpec(
      id: (id ?? 'SYNTH_${portfolio.id}').trim().toUpperCase(),
      name: name ?? portfolio.name,
      kind: SyntheticBenchmarkKind.weightedBasket,
      weights: merged,
      excludedTickers: excludedTickers,
      weightingScheme: BasketWeightingScheme.custom,
      missingHistoryPolicy: missingHistoryPolicy,
      rebalance: rebalance,
      rebalanceCostBps: rebalanceCostBps,
      annualFeeBps: annualFeeBps,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'kind': kind.name,
        'weights': weights,
        'tickers': tickers,
        'excludedTickers': (excludedTickers.toList()..sort()),
        'weightingScheme': weightingScheme.name,
        'missingHistoryPolicy': missingHistoryPolicy.name,
        'rebalance': rebalance.name,
        'rebalanceCostBps': rebalanceCostBps,
        'annualFeeBps': annualFeeBps,
        'spreadAnnual': spreadAnnual,
        'spreadCompounding': spreadCompounding.name,
        'lagMonths': lagMonths,
        'childSpecs': childSpecs.map((c) => c.toJson()).toList(),
      };

  factory SyntheticBenchmarkSpec.fromJson(Map<String, dynamic> json) {
    final rawWeights = (json['weights'] as Map?) ?? const {};
    final weights = <String, double>{
      for (final e in rawWeights.entries)
        e.key.toString().trim().toUpperCase(): (e.value as num).toDouble(),
    };
    final rawTickers = (json['tickers'] as List?) ?? const [];
    final rawExcluded = (json['excludedTickers'] as List?) ?? const [];
    final rawChildren = (json['childSpecs'] as List?) ?? const [];

    return SyntheticBenchmarkSpec(
      id: (json['id'] as String).trim().toUpperCase(),
      name: (json['name'] as String?) ?? (json['id'] as String),
      kind: SyntheticBenchmarkKind.fromName(json['kind'] as String),
      weights: weights,
      tickers: [for (final t in rawTickers) t.toString().trim().toUpperCase()],
      excludedTickers: {
        for (final t in rawExcluded) t.toString().trim().toUpperCase(),
      },
      weightingScheme: BasketWeightingScheme.values.firstWhere(
        (e) => e.name == json['weightingScheme'],
        orElse: () => BasketWeightingScheme.custom,
      ),
      missingHistoryPolicy: MissingHistoryPolicy.values.firstWhere(
        (e) => e.name == json['missingHistoryPolicy'],
        orElse: () => MissingHistoryPolicy.commonWindow,
      ),
      rebalance: RebalanceFrequency.values.firstWhere(
        (e) => e.name == json['rebalance'],
        orElse: () => RebalanceFrequency.quarterly,
      ),
      rebalanceCostBps: ((json['rebalanceCostBps'] as num?) ?? 0).toDouble(),
      annualFeeBps: ((json['annualFeeBps'] as num?) ?? 0).toDouble(),
      spreadAnnual: ((json['spreadAnnual'] as num?) ?? 0).toDouble(),
      spreadCompounding: SpreadCompounding.values.firstWhere(
        (e) => e.name == json['spreadCompounding'],
        orElse: () => SpreadCompounding.geometric,
      ),
      lagMonths: ((json['lagMonths'] as num?) ?? 0).toInt(),
      childSpecs: [
        for (final c in rawChildren)
          SyntheticBenchmarkSpec.fromJson(c as Map<String, dynamic>),
      ],
    );
  }
}

/// Stage-1 cached, aligned return matrix for sweeping weights, rebalancing
/// rules, fees, and transaction costs without re-sorting dates or rebuilding maps.
class BenchmarkBuildPlan {
  final List<String> tickers;
  final Map<String, int> tickerToIndex;
  final List<String> dates;
  final MissingHistoryPolicy policy;

  /// Flattened `[monthIndex * tickers.length + assetIndex]` matrix.
  /// Missing observations under [MissingHistoryPolicy.dynamicAvailable] are `double.nan`.
  final Float64List returnsMatrix;

  const BenchmarkBuildPlan._({
    required this.tickers,
    required this.tickerToIndex,
    required this.dates,
    required this.policy,
    required this.returnsMatrix,
  });
}

/// Output of [buildSyntheticBenchmark] / [buildBenchmarkFromPlan].
class SyntheticBenchmarkResult {
  /// Drop-in compatible series reusable across Backtest, CAPM, Manager
  /// Matching, Screener, Optimizer, and Factor X-Ray engines.
  final FactorFund fund;
  final SyntheticBenchmarkSpec spec;
  final String startDate;
  final String endDate;
  final int sampleMonths;
  final double totalReturn;
  final double cagr;
  final double annualizedVol;
  final double maxDrawdown;
  final int rebalanceCount;
  final double totalOneWayTurnover;
  final double annualizedTurnover;

  /// Multiplicative drag from rebalance transaction costs (`1 - prod(costScale)`).
  final double totalCostDrag;

  /// Multiplicative drag from annualized benchmark fees (`1 - feeMult^T`).
  final double totalFeeDrag;
  final List<double> monthlyTurnovers;
  final List<int> activeAssetCounts;
  final Map<String, double> finalWeights;
  final List<String> warnings;

  const SyntheticBenchmarkResult({
    required this.fund,
    required this.spec,
    required this.startDate,
    required this.endDate,
    required this.sampleMonths,
    required this.totalReturn,
    required this.cagr,
    required this.annualizedVol,
    required this.maxDrawdown,
    required this.rebalanceCount,
    required this.totalOneWayTurnover,
    required this.annualizedTurnover,
    required this.totalCostDrag,
    required this.totalFeeDrag,
    required this.monthlyTurnovers,
    required this.activeAssetCounts,
    required this.finalWeights,
    this.warnings = const [],
  });
}

// ---------------------------------------------------------------------------
// Public Helpers & Stage-1 Plan Builder
// ---------------------------------------------------------------------------

/// Converts raw index levels (e.g., FRED `CPIAUCSL`, `CPILFESL`, `PCEPI`) into
/// exact monthly decimal inflation rates `level_t / level_{t-1} - 1`.
List<InflationObservation> buildMonthlyInflationFromIndexLevel(
  List<IndexLevelObservation> levels,
) {
  if (levels.length < 2) return const [];
  final sorted = List<IndexLevelObservation>.from(levels)
    ..sort((a, b) => a.date.compareTo(b.date));

  final out = <InflationObservation>[];
  for (int i = 1; i < sorted.length; i++) {
    final prev = sorted[i - 1];
    final curr = sorted[i];
    if (!prev.level.isFinite || !curr.level.isFinite || prev.level <= 0) {
      continue;
    }
    final monthDiff = _monthsBetween(prev.date, curr.date);
    if (monthDiff <= 0) continue;
    final ratio = curr.level / prev.level;
    // Normalize multi-month gaps to an equivalent monthly rate so no jump distorts.
    final monthlyRate = monthDiff == 1
        ? ratio - 1.0
        : math.pow(math.max(1e-9, ratio), 1.0 / monthDiff).toDouble() - 1.0;
    if (monthlyRate.isFinite) {
      out.add(InflationObservation(date: curr.date, monthlyRate: monthlyRate));
    }
  }
  return out;
}

/// Builds a reusable Stage-1 [BenchmarkBuildPlan] aligned on common or union
/// dates across [funds].
BenchmarkBuildPlan prepareBenchmarkBuildPlan({
  required List<FactorFund> funds,
  MissingHistoryPolicy policy = MissingHistoryPolicy.commonWindow,
  String? startDate,
  String? endDate,
}) {
  ToolValidation.validateDateRange(startDate, endDate);
  if (funds.isEmpty) {
    throw const ToolValidationException(
      code: ToolErrorCodes.insufficientAssets,
      field: 'funds',
      message: 'At least one constituent fund is required.',
    );
  }

  final tickers = <String>[];
  final tickerToIndex = <String, int>{};
  final maps = <Map<String, double>>[];

  for (final f in funds) {
    final t = f.ticker.trim().toUpperCase();
    if (t.isEmpty) {
      throw const ToolValidationException(
        code: ToolErrorCodes.insufficientAssets,
        field: 'funds.ticker',
        message: 'Fund ticker must not be empty.',
      );
    }
    if (tickerToIndex.containsKey(t)) {
      throw ToolValidationException(
        code: ToolErrorCodes.invalidBounds,
        field: 'funds.$t',
        message: 'Duplicate fund ticker "$t" in prepareBenchmarkBuildPlan.',
      );
    }
    final m = <String, double>{};
    for (final pt in f.returns) {
      if (startDate != null && pt.date.compareTo(startDate) < 0) continue;
      if (endDate != null && pt.date.compareTo(endDate) > 0) continue;
      if (pt.ret.isFinite) m[pt.date] = pt.ret;
    }
    tickerToIndex[t] = tickers.length;
    tickers.add(t);
    maps.add(m);
  }

  final List<String> dates;
  if (policy == MissingHistoryPolicy.commonWindow) {
    dates = maps.first.keys
        .where((d) => maps.every((m) => m.containsKey(d)))
        .toList()
      ..sort();
  } else {
    final union = <String>{};
    for (final m in maps) {
      union.addAll(m.keys);
    }
    dates = union.toList()..sort();
  }

  if (dates.isEmpty) {
    throw const ToolValidationException(
      code: ToolErrorCodes.insufficientObservations,
      field: 'funds',
      message: 'No usable dates found across constituent return series.',
    );
  }

  final n = tickers.length;
  final mat = Float64List(dates.length * n);
  for (int t = 0; t < dates.length; t++) {
    final d = dates[t];
    final rowOffset = t * n;
    for (int i = 0; i < n; i++) {
      mat[rowOffset + i] = maps[i][d] ?? double.nan;
    }
  }

  return BenchmarkBuildPlan._(
    tickers: tickers,
    tickerToIndex: tickerToIndex,
    dates: dates,
    policy: policy,
    returnsMatrix: mat,
  );
}

// ---------------------------------------------------------------------------
// Stage 2: Fast Evaluation & Unified Builder
// ---------------------------------------------------------------------------

const int _kMaxCompositeDepth = 6;

/// Builds a synthetic benchmark from any [SyntheticBenchmarkSpec] variant.
///
/// Provide [universeFunds] for `weightedBasket` / `compositeBlend`,
/// [inflationSeries] for `inflationPlusSpread`, and [riskFreeSeries] or
/// [factorSeries] for `riskFreePlusSpread`.
SyntheticBenchmarkResult buildSyntheticBenchmark({
  required SyntheticBenchmarkSpec spec,
  List<FactorFund> universeFunds = const [],
  BenchmarkBuildPlan? cachedPlan,
  List<InflationObservation>? inflationSeries,
  List<MonthlyReturnPoint>? riskFreeSeries,
  List<FactorObservation>? factorSeries,
  String? startDate,
  String? endDate,
  bool normalizeWeights = false,
}) {
  return _buildInternal(
    spec: spec,
    universeFunds: universeFunds,
    cachedPlan: cachedPlan,
    inflationSeries: inflationSeries,
    riskFreeSeries: riskFreeSeries,
    factorSeries: factorSeries,
    startDate: startDate,
    endDate: endDate,
    normalizeWeights: normalizeWeights,
    depth: 0,
  );
}

SyntheticBenchmarkResult _buildInternal({
  required SyntheticBenchmarkSpec spec,
  required List<FactorFund> universeFunds,
  BenchmarkBuildPlan? cachedPlan,
  List<InflationObservation>? inflationSeries,
  List<MonthlyReturnPoint>? riskFreeSeries,
  List<FactorObservation>? factorSeries,
  String? startDate,
  String? endDate,
  required bool normalizeWeights,
  required int depth,
}) {
  ToolValidation.validateDateRange(startDate, endDate);
  ToolValidation.requireNonNegative(
    spec.rebalanceCostBps,
    field: 'spec.rebalanceCostBps',
    code: ToolErrorCodes.invalidBounds,
  );
  ToolValidation.requireNonNegative(
    spec.annualFeeBps,
    field: 'spec.annualFeeBps',
    code: ToolErrorCodes.invalidBounds,
  );
  if (spec.annualFeeBps >= 10000.0) {
    throw const ToolValidationException(
      code: ToolErrorCodes.invalidBounds,
      field: 'spec.annualFeeBps',
      message: 'annualFeeBps must be < 10000 (< 100%/yr).',
    );
  }
  if (spec.lagMonths < 0) {
    throw const ToolValidationException(
      code: ToolErrorCodes.invalidBounds,
      field: 'spec.lagMonths',
      message: 'lagMonths must be >= 0.',
    );
  }
  if (depth > _kMaxCompositeDepth) {
    throw const ToolValidationException(
      code: ToolErrorCodes.invalidBounds,
      field: 'spec.childSpecs',
      message: 'Composite benchmark nesting exceeds max depth $_kMaxCompositeDepth.',
    );
  }

  switch (spec.kind) {
    case SyntheticBenchmarkKind.inflationPlusSpread:
      if (inflationSeries == null || inflationSeries.isEmpty) {
        throw const ToolValidationException(
          code: ToolErrorCodes.insufficientObservations,
          field: 'inflationSeries',
          message: 'inflationPlusSpread requires a non-empty inflationSeries.',
        );
      }
      final base = [
        for (final obs in inflationSeries)
          if (obs.monthlyRate.isFinite)
            MonthlyReturnPoint(date: obs.date, ret: obs.monthlyRate),
      ];
      return _buildBasePlusSpread(
        spec: spec,
        baseSeries: base,
        startDate: startDate,
        endDate: endDate,
      );

    case SyntheticBenchmarkKind.riskFreePlusSpread:
      final base = <MonthlyReturnPoint>[];
      if (riskFreeSeries != null && riskFreeSeries.isNotEmpty) {
        for (final pt in riskFreeSeries) {
          if (pt.ret.isFinite) base.add(pt);
        }
      } else if (factorSeries != null && factorSeries.isNotEmpty) {
        for (final f in factorSeries) {
          if (f.rf.isFinite) base.add(MonthlyReturnPoint(date: f.date, ret: f.rf));
        }
      }
      if (base.isEmpty) {
        throw const ToolValidationException(
          code: ToolErrorCodes.insufficientObservations,
          field: 'riskFreeSeries',
          message:
              'riskFreePlusSpread requires a non-empty riskFreeSeries or factorSeries.',
        );
      }
      return _buildBasePlusSpread(
        spec: spec,
        baseSeries: base,
        startDate: startDate,
        endDate: endDate,
      );

    case SyntheticBenchmarkKind.weightedBasket:
      final plan = cachedPlan ??
          _preparePlanForBasketSpec(
            spec: spec,
            universeFunds: universeFunds,
            startDate: startDate,
            endDate: endDate,
          );
      return buildBenchmarkFromPlan(
        plan: plan,
        spec: spec,
        normalizeWeights: normalizeWeights,
      );

    case SyntheticBenchmarkKind.compositeBlend:
      if (spec.weights.isEmpty) {
        throw const ToolValidationException(
          code: ToolErrorCodes.insufficientAssets,
          field: 'spec.weights',
          message: 'compositeBlend requires non-empty weights.',
        );
      }
      final childById = <String, FactorFund>{};
      final warnings = <String>[];
      for (final child in spec.childSpecs) {
        final cid = child.id.trim().toUpperCase();
        if (childById.containsKey(cid)) {
          throw ToolValidationException(
            code: ToolErrorCodes.invalidBounds,
            field: 'spec.childSpecs.$cid',
            message: 'Duplicate child benchmark id "$cid".',
          );
        }
        final built = _buildInternal(
          spec: child,
          universeFunds: universeFunds,
          inflationSeries: inflationSeries,
          riskFreeSeries: riskFreeSeries,
          factorSeries: factorSeries,
          startDate: startDate,
          endDate: endDate,
          normalizeWeights: normalizeWeights,
          depth: depth + 1,
        );
        childById[cid] = built.fund;
        warnings.addAll(built.warnings);
      }
      final combinedFunds = <String, FactorFund>{
        for (final f in universeFunds) f.ticker.trim().toUpperCase(): f,
        ...childById,
      };
      final neededFunds = <FactorFund>[];
      for (final key in spec.weights.keys) {
        final t = key.trim().toUpperCase();
        if (spec.excludedTickers.any((ex) => ex.trim().toUpperCase() == t)) {
          continue;
        }
        final f = combinedFunds[t];
        if (f == null) {
          throw ToolValidationException(
            code: ToolErrorCodes.insufficientAssets,
            field: 'spec.weights.$t',
            message: 'Composite component "$t" not found in childSpecs or universeFunds.',
          );
        }
        neededFunds.add(f);
      }
      final plan = prepareBenchmarkBuildPlan(
        funds: neededFunds,
        policy: spec.missingHistoryPolicy,
        startDate: startDate,
        endDate: endDate,
      );
      return buildBenchmarkFromPlan(
        plan: plan,
        spec: spec,
        normalizeWeights: normalizeWeights,
        extraWarnings: warnings,
      );
  }
}

/// Evaluates a `weightedBasket` or `compositeBlend` [spec] against a cached
/// Stage-1 [BenchmarkBuildPlan] without re-aligning dates or copying return maps.
SyntheticBenchmarkResult buildBenchmarkFromPlan({
  required BenchmarkBuildPlan plan,
  required SyntheticBenchmarkSpec spec,
  bool normalizeWeights = false,
  List<String> extraWarnings = const [],
}) {
  final warnings = List<String>.from(extraWarnings);
  final excludedUpper = {
    for (final e in spec.excludedTickers) e.trim().toUpperCase(),
  };

  // Resolve candidate tickers & base weights.
  final resolved = <String, double>{};
  if (spec.weightingScheme == BasketWeightingScheme.equalWeight) {
    final sourceTickers = spec.tickers.isNotEmpty
        ? [for (final t in spec.tickers) t.trim().toUpperCase()]
        : (spec.weights.isNotEmpty
            ? [for (final t in spec.weights.keys) t.trim().toUpperCase()]
            : plan.tickers);

    final unique = <String>[];
    final seen = <String>{};
    for (final t in sourceTickers) {
      if (t.isNotEmpty && seen.add(t)) unique.add(t);
    }
    for (final ex in excludedUpper) {
      if (!seen.contains(ex)) {
        warnings.add('Excluded ticker "$ex" was not present in the benchmark universe.');
      }
    }
    final kept = [for (final t in unique) if (!excludedUpper.contains(t)) t];
    if (kept.isEmpty) {
      throw const ToolValidationException(
        code: ToolErrorCodes.insufficientAssets,
        field: 'spec.excludedTickers',
        message: 'All constituent tickers were excluded; none remain.',
      );
    }
    final eqW = 1.0 / kept.length;
    for (final t in kept) {
      if (!plan.tickerToIndex.containsKey(t)) {
        throw ToolValidationException(
          code: ToolErrorCodes.insufficientAssets,
          field: 'spec.tickers.$t',
          message: 'Ticker "$t" is not present in the cached BenchmarkBuildPlan.',
        );
      }
      resolved[t] = eqW;
    }
  } else {
    if (spec.weights.isEmpty) {
      throw const ToolValidationException(
        code: ToolErrorCodes.insufficientAssets,
        field: 'spec.weights',
        message: 'Custom weightedBasket requires non-empty weights.',
      );
    }
    final mergedRaw = <String, double>{};
    for (final entry in spec.weights.entries) {
      final t = entry.key.trim().toUpperCase();
      final w = entry.value;
      if (!w.isFinite || w < 0) {
        throw ToolValidationException(
          code: ToolErrorCodes.weightsSumInvalid,
          field: 'spec.weights.$t',
          message: 'Weight for "$t" must be finite and non-negative.',
        );
      }
      mergedRaw[t] = (mergedRaw[t] ?? 0.0) + w;
    }
    for (final ex in excludedUpper) {
      if (!mergedRaw.containsKey(ex)) {
        warnings.add('Excluded ticker "$ex" was not present in the benchmark weights.');
      }
      mergedRaw.remove(ex);
    }
    if (mergedRaw.isEmpty) {
      throw const ToolValidationException(
        code: ToolErrorCodes.insufficientAssets,
        field: 'spec.excludedTickers',
        message: 'All constituent tickers were excluded; none remain.',
      );
    }
    final rawSum = mergedRaw.values.fold<double>(0.0, (a, b) => a + b);
    if (rawSum <= 1e-12) {
      throw const ToolValidationException(
        code: ToolErrorCodes.weightsSumInvalid,
        field: 'spec.weights',
        message: 'Remaining weights sum to 0.',
      );
    }
    // Always renormalize when exclusions removed positive weight; otherwise
    // enforce sum ≈ 1 unless normalizeWeights is enabled.
    final excludedRemovedWeight = excludedUpper.isNotEmpty && (rawSum - 1.0).abs() > 1e-9;
    if (!normalizeWeights && !excludedRemovedWeight) {
      ToolValidation.validateWeightsSum(
        mergedRaw.values.toList(),
        field: 'spec.weights',
      );
    }
    for (final e in mergedRaw.entries) {
      if (!plan.tickerToIndex.containsKey(e.key)) {
        throw ToolValidationException(
          code: ToolErrorCodes.insufficientAssets,
          field: 'spec.weights.${e.key}',
          message: 'Ticker "${e.key}" is not present in the cached BenchmarkBuildPlan.',
        );
      }
      resolved[e.key] = e.value / rawSum;
    }
  }

  final activeCols = resolved.keys.toList();
  final colIdx = [for (final t in activeCols) plan.tickerToIndex[t]!];
  final targetW = [for (final t in activeCols) resolved[t]!];
  final nCols = activeCols.length;
  final nPlanCols = plan.tickers.length;
  final nMonths = plan.dates.length;
  final mat = plan.returnsMatrix;

  final feeMult = spec.annualFeeBps > 0
      ? math.pow(1.0 - spec.annualFeeBps / 10000.0, 1.0 / 12.0).toDouble()
      : 1.0;

  final monthlyReturns = <MonthlyReturnPoint>[];
  final monthlyTurnovers = <double>[];
  final activeAssetCounts = <int>[];
  var rebalanceCount = 0;
  var totalTurnover = 0.0;
  var costFactor = 1.0;
  var feeFactor = 1.0;

  // Fast path: fixed common-window set, monthly rebalance, zero tx cost.
  if (plan.policy == MissingHistoryPolicy.commonWindow &&
      spec.rebalance == RebalanceFrequency.monthly &&
      spec.rebalanceCostBps == 0.0) {
    for (int t = 0; t < nMonths; t++) {
      final rowOff = t * nPlanCols;
      var grossRet = 0.0;
      for (int j = 0; j < nCols; j++) {
        grossRet += targetW[j] * mat[rowOff + colIdx[j]];
      }
      final netRet = (1.0 + grossRet) * feeMult - 1.0;
      if (feeMult < 1.0) feeFactor *= feeMult;
      monthlyReturns.add(MonthlyReturnPoint(date: plan.dates[t], ret: netRet));
      monthlyTurnovers.add(0.0);
      activeAssetCounts.add(nCols);
    }
    return _assembleResult(
      spec: spec,
      returns: monthlyReturns,
      rebalanceCount: nMonths > 1 ? nMonths - 1 : 0,
      totalTurnover: 0.0,
      totalCostDrag: 0.0,
      totalFeeDrag: 1.0 - feeFactor,
      monthlyTurnovers: monthlyTurnovers,
      activeAssetCounts: activeAssetCounts,
      finalWeights: {for (int j = 0; j < nCols; j++) activeCols[j]: targetW[j]},
      warnings: warnings,
    );
  }

  // General sleeve-tracking path (supports all RebalanceFrequency modes,
  // dynamicAvailable entry/exit, rebalanceCostBps, and annualFeeBps).
  var sleeves = List<double>.filled(nCols, 0.0);
  var activeMask = List<bool>.filled(nCols, false);
  var effTargetW = List<double>.filled(nCols, 0.0);
  var currentVal = 1.0;
  var initialized = false;
  var sawPartialMonth = false;

  for (int t = 0; t < nMonths; t++) {
    final rowOff = t * nPlanCols;
    final date = plan.dates[t];

    final availNow = List<bool>.filled(nCols, false);
    var availCount = 0;
    var availWeightSum = 0.0;
    for (int j = 0; j < nCols; j++) {
      final r = mat[rowOff + colIdx[j]];
      if (r.isFinite) {
        availNow[j] = true;
        availCount++;
        availWeightSum += targetW[j];
      }
    }
    if (availCount == 0 || availWeightSum <= 1e-12) {
      continue;
    }
    if (availCount < nCols) sawPartialMonth = true;

    var monthTurnover = 0.0;
    final prevVal = currentVal;

    // Detect membership change under dynamicAvailable (or initial allocation).
    var membershipChanged = !initialized;
    if (initialized) {
      for (int j = 0; j < nCols; j++) {
        if (availNow[j] != activeMask[j]) {
          membershipChanged = true;
          break;
        }
      }
    }

    if (membershipChanged) {
      final newTarget = List<double>.filled(nCols, 0.0);
      for (int j = 0; j < nCols; j++) {
        if (availNow[j]) newTarget[j] = targetW[j] / availWeightSum;
      }

      if (initialized && prevVal > 0) {
        var absDiff = 0.0;
        for (int j = 0; j < nCols; j++) {
          final prevW = sleeves[j] / prevVal;
          absDiff += (prevW - newTarget[j]).abs();
        }
        final tau = 0.5 * absDiff;
        monthTurnover += tau;
        totalTurnover += tau;
        rebalanceCount++;
        if (spec.rebalanceCostBps > 0 && tau > 0) {
          final scale = math.max(0.0, 1.0 - tau * (spec.rebalanceCostBps / 10000.0));
          currentVal *= scale;
          costFactor *= scale;
        }
      }

      for (int j = 0; j < nCols; j++) {
        sleeves[j] = currentVal * newTarget[j];
        activeMask[j] = availNow[j];
        effTargetW[j] = newTarget[j];
      }
      initialized = true;
    }

    // Apply month-t asset returns.
    var postTotal = 0.0;
    for (int j = 0; j < nCols; j++) {
      if (!activeMask[j]) continue;
      final r = mat[rowOff + colIdx[j]];
      sleeves[j] = math.max(0.0, sleeves[j] * (1.0 + r));
      postTotal += sleeves[j];
    }

    // Apply monthly geometric fee drag.
    if (feeMult < 1.0 && postTotal > 0) {
      for (int j = 0; j < nCols; j++) {
        sleeves[j] *= feeMult;
      }
      postTotal *= feeMult;
      feeFactor *= feeMult;
    }

    // Check scheduled or ±5% band rebalance using active sleeve sub-vectors.
    final activeSleeves = <double>[];
    final activeTargets = <double>[];
    for (int j = 0; j < nCols; j++) {
      if (activeMask[j]) {
        activeSleeves.add(sleeves[j]);
        activeTargets.add(effTargetW[j]);
      }
    }
    if (postTotal > 0 &&
        shouldRebalance(
          spec.rebalance,
          monthlyReturns.length,
          date,
          sleeves: activeSleeves,
          targetWeights: activeTargets,
          totalValue: postTotal,
        )) {
      var absDiff = 0.0;
      for (int j = 0; j < nCols; j++) {
        if (!activeMask[j]) continue;
        final targetVal = postTotal * effTargetW[j];
        absDiff += (sleeves[j] - targetVal).abs();
      }
      final tau = 0.5 * absDiff / postTotal;
      monthTurnover += tau;
      totalTurnover += tau;
      rebalanceCount++;
      final scale = spec.rebalanceCostBps > 0 && tau > 0
          ? math.max(0.0, 1.0 - tau * (spec.rebalanceCostBps / 10000.0))
          : 1.0;
      costFactor *= scale;
      postTotal *= scale;
      for (int j = 0; j < nCols; j++) {
        sleeves[j] = activeMask[j] ? postTotal * effTargetW[j] : 0.0;
      }
    }

    final monthRet = prevVal > 0 ? (postTotal / prevVal) - 1.0 : 0.0;
    currentVal = postTotal;
    monthlyReturns.add(MonthlyReturnPoint(date: date, ret: monthRet));
    monthlyTurnovers.add(monthTurnover);
    activeAssetCounts.add(availCount);
  }

  if (monthlyReturns.isEmpty) {
    throw const ToolValidationException(
      code: ToolErrorCodes.insufficientObservations,
      field: 'plan',
      message: 'No return months could be constructed for the specified benchmark.',
    );
  }
  if (sawPartialMonth) {
    warnings.add(
      'Dynamic availability renormalized weights in months where fewer than $nCols tickers had data.',
    );
  }

  final finalWeights = <String, double>{};
  for (int j = 0; j < nCols; j++) {
    finalWeights[activeCols[j]] = currentVal > 0 ? sleeves[j] / currentVal : 0.0;
  }

  return _assembleResult(
    spec: spec,
    returns: monthlyReturns,
    rebalanceCount: rebalanceCount,
    totalTurnover: totalTurnover,
    totalCostDrag: 1.0 - costFactor,
    totalFeeDrag: 1.0 - feeFactor,
    monthlyTurnovers: monthlyTurnovers,
    activeAssetCounts: activeAssetCounts,
    finalWeights: finalWeights,
    warnings: warnings,
  );
}

// ---------------------------------------------------------------------------
// Internal Helpers
// ---------------------------------------------------------------------------

BenchmarkBuildPlan _preparePlanForBasketSpec({
  required SyntheticBenchmarkSpec spec,
  required List<FactorFund> universeFunds,
  String? startDate,
  String? endDate,
}) {
  if (universeFunds.isEmpty) {
    throw const ToolValidationException(
      code: ToolErrorCodes.insufficientAssets,
      field: 'universeFunds',
      message: 'weightedBasket requires non-empty universeFunds or a cachedPlan.',
    );
  }
  final excludedUpper = {
    for (final e in spec.excludedTickers) e.trim().toUpperCase(),
  };
  final byTicker = {
    for (final f in universeFunds) f.ticker.trim().toUpperCase(): f,
  };
  final requested = spec.weightingScheme == BasketWeightingScheme.equalWeight
      ? (spec.tickers.isNotEmpty
          ? [for (final t in spec.tickers) t.trim().toUpperCase()]
          : (spec.weights.isNotEmpty
              ? [for (final t in spec.weights.keys) t.trim().toUpperCase()]
              : byTicker.keys.toList()))
      : [for (final t in spec.weights.keys) t.trim().toUpperCase()];

  final kept = <FactorFund>[];
  final seen = <String>{};
  for (final t in requested) {
    if (excludedUpper.contains(t) || !seen.add(t)) continue;
    final f = byTicker[t];
    if (f == null) {
      throw ToolValidationException(
        code: ToolErrorCodes.insufficientAssets,
        field: 'universeFunds.$t',
        message: 'Ticker "$t" not found in universeFunds.',
      );
    }
    kept.add(f);
  }
  if (kept.isEmpty) {
    throw const ToolValidationException(
      code: ToolErrorCodes.insufficientAssets,
      field: 'spec.excludedTickers',
      message: 'All constituent tickers were excluded; none remain.',
    );
  }

  return prepareBenchmarkBuildPlan(
    funds: kept,
    policy: spec.missingHistoryPolicy,
    startDate: startDate,
    endDate: endDate,
  );
}

SyntheticBenchmarkResult _buildBasePlusSpread({
  required SyntheticBenchmarkSpec spec,
  required List<MonthlyReturnPoint> baseSeries,
  String? startDate,
  String? endDate,
}) {
  if (!spec.spreadAnnual.isFinite) {
    throw const ToolValidationException(
      code: ToolErrorCodes.invalidBounds,
      field: 'spec.spreadAnnual',
      message: 'spreadAnnual must be finite.',
    );
  }
  final sorted = List<MonthlyReturnPoint>.from(baseSeries)
    ..sort((a, b) => a.date.compareTo(b.date));

  final feeMult = spec.annualFeeBps > 0
      ? math.pow(1.0 - spec.annualFeeBps / 10000.0, 1.0 / 12.0).toDouble()
      : 1.0;
  final monthlySpreadGeo =
      math.pow(math.max(1e-9, 1.0 + spec.spreadAnnual), 1.0 / 12.0).toDouble() - 1.0;
  final monthlySpreadAdd = spec.spreadAnnual / 12.0;

  final out = <MonthlyReturnPoint>[];
  var feeFactor = 1.0;
  for (final pt in sorted) {
    final effectiveDate =
        spec.lagMonths > 0 ? _shiftYearMonth(pt.date, spec.lagMonths) : pt.date;
    if (startDate != null && effectiveDate.compareTo(startDate) < 0) continue;
    if (endDate != null && effectiveDate.compareTo(endDate) > 0) continue;

    final grossRet = spec.spreadCompounding == SpreadCompounding.geometric
        ? (1.0 + pt.ret) * (1.0 + monthlySpreadGeo) - 1.0
        : pt.ret + monthlySpreadAdd;
    final netRet = (1.0 + grossRet) * feeMult - 1.0;
    if (feeMult < 1.0) feeFactor *= feeMult;
    out.add(MonthlyReturnPoint(date: effectiveDate, ret: netRet));
  }

  if (out.isEmpty) {
    throw const ToolValidationException(
      code: ToolErrorCodes.insufficientObservations,
      field: 'baseSeries',
      message: 'No observations remain after applying date range and lagMonths.',
    );
  }

  return _assembleResult(
    spec: spec,
    returns: out,
    rebalanceCount: 0,
    totalTurnover: 0.0,
    totalCostDrag: 0.0,
    totalFeeDrag: 1.0 - feeFactor,
    monthlyTurnovers: List<double>.filled(out.length, 0.0),
    activeAssetCounts: List<int>.filled(out.length, 1),
    finalWeights: {spec.id.trim().toUpperCase(): 1.0},
    warnings: const [],
  );
}

SyntheticBenchmarkResult _assembleResult({
  required SyntheticBenchmarkSpec spec,
  required List<MonthlyReturnPoint> returns,
  required int rebalanceCount,
  required double totalTurnover,
  required double totalCostDrag,
  required double totalFeeDrag,
  required List<double> monthlyTurnovers,
  required List<int> activeAssetCounts,
  required Map<String, double> finalWeights,
  required List<String> warnings,
}) {
  final n = returns.length;
  var wealth = 1.0;
  var peak = 1.0;
  var maxDd = 0.0;
  var sumRet = 0.0;
  for (final pt in returns) {
    wealth = math.max(0.0, wealth * (1.0 + pt.ret));
    if (wealth > peak) peak = wealth;
    if (peak > 0) {
      final dd = (wealth - peak) / peak;
      if (dd < maxDd) maxDd = dd;
    }
    sumRet += pt.ret;
  }
  final totalRet = wealth - 1.0;
  final years = n / 12.0;
  final cagr = wealth > 0
      ? math.pow(wealth, 1.0 / years).toDouble() - 1.0
      : -1.0;
  final meanMo = sumRet / n;
  var varSum = 0.0;
  for (final pt in returns) {
    final d = pt.ret - meanMo;
    varSum += d * d;
  }
  final annVol = n > 1
      ? math.sqrt(math.max(0.0, varSum / (n - 1))) * math.sqrt(12.0)
      : 0.0;

  return SyntheticBenchmarkResult(
    fund: FactorFund(
      ticker: spec.id.trim().toUpperCase(),
      name: spec.name,
      returns: returns,
    ),
    spec: spec,
    startDate: returns.first.date,
    endDate: returns.last.date,
    sampleMonths: n,
    totalReturn: totalRet,
    cagr: cagr,
    annualizedVol: annVol,
    maxDrawdown: maxDd,
    rebalanceCount: rebalanceCount,
    totalOneWayTurnover: totalTurnover,
    annualizedTurnover: years > 0 ? totalTurnover / years : 0.0,
    totalCostDrag: totalCostDrag,
    totalFeeDrag: totalFeeDrag,
    monthlyTurnovers: monthlyTurnovers,
    activeAssetCounts: activeAssetCounts,
    finalWeights: finalWeights,
    warnings: warnings,
  );
}

int _monthsBetween(String startDate, String endDate) {
  final s = startDate.split('-');
  final e = endDate.split('-');
  if (s.length < 2 || e.length < 2) return 0;
  final sy = int.tryParse(s[0]);
  final sm = int.tryParse(s[1]);
  final ey = int.tryParse(e[0]);
  final em = int.tryParse(e[1]);
  if (sy == null || sm == null || ey == null || em == null) return 0;
  return (ey - sy) * 12 + (em - sm);
}

String _shiftYearMonth(String date, int monthsForward) {
  final parts = date.split('-');
  if (parts.length < 2) return date;
  final y = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  if (y == null || m == null) return date;
  final total = y * 12 + (m - 1) + monthsForward;
  final ny = total ~/ 12;
  final nm = (total % 12) + 1;
  return '$ny-${nm.toString().padLeft(2, '0')}';
}
