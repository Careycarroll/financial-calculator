import '../../models/series_provenance.dart';
import '../../models/tool_io_envelope.dart';
import '../../models/tool_validation.dart';
import '../../services/engine_result_cache.dart';
import '../../services/numeric_watchdog.dart';
import '../factor_engine.dart';
import '../portfolio_backtest_engine.dart';
import '../synthetic_benchmark_engine.dart';

/// Shared bounded LRU cache (max 16 entries) for deterministic synthetic
/// benchmark construction runs.
final EngineResultCache<ToolIoEnvelope> syntheticBenchmarkEnvelopeCache =
    EngineResultCache<ToolIoEnvelope>(maxEntries: 16);

T _parseEnumByName<T extends Enum>(
  List<T> values,
  String? raw,
  T fallback,
  String field,
  List<ToolWarning> warnings,
) {
  if (raw == null || raw.isEmpty) return fallback;
  return values.firstWhere(
    (v) => v.name == raw,
    orElse: () {
      warnings.add(
        ToolWarning(
          code: 'unknown_enum_fallback',
          message: 'Unknown $field "$raw"; falling back to ${fallback.name}.',
          field: field,
        ),
      );
      return fallback;
    },
  );
}

List<InflationObservation>? _parseInflationSeries(
  Map<String, dynamic> inp,
  String? asOfYm,
) {
  final rawInf = inp['inflationSeries'];
  if (rawInf is List && rawInf.isNotEmpty) {
    final out = <InflationObservation>[];
    for (final item in rawInf) {
      if (item is Map &&
          item['date'] != null &&
          item['monthlyRate'] is num &&
          (item['monthlyRate'] as num).isFinite) {
        final d = item['date'].toString();
        if (asOfYm != null && d.compareTo(asOfYm) > 0) continue;
        out.add(
          InflationObservation(
            date: d,
            monthlyRate: (item['monthlyRate'] as num).toDouble(),
          ),
        );
      }
    }
    if (out.isNotEmpty) return out;
  }

  final rawLevels = inp['indexLevels'];
  if (rawLevels is List && rawLevels.isNotEmpty) {
    final levels = <IndexLevelObservation>[];
    for (final item in rawLevels) {
      if (item is Map &&
          item['date'] != null &&
          item['level'] is num &&
          (item['level'] as num).isFinite) {
        final d = item['date'].toString();
        if (asOfYm != null && d.compareTo(asOfYm) > 0) continue;
        levels.add(
          IndexLevelObservation(
            date: d,
            level: (item['level'] as num).toDouble(),
          ),
        );
      }
    }
    final built = buildMonthlyInflationFromIndexLevel(levels);
    if (built.isNotEmpty) return built;
  }
  return null;
}

List<MonthlyReturnPoint>? _parseRiskFreeSeries(
  Object? raw,
  String? asOfYm,
) {
  if (raw is! List || raw.isEmpty) return null;
  final out = <MonthlyReturnPoint>[];
  for (final item in raw) {
    if (item is Map &&
        item['date'] != null &&
        item['ret'] is num &&
        (item['ret'] as num).isFinite) {
      final d = item['date'].toString();
      if (asOfYm != null && d.compareTo(asOfYm) > 0) continue;
      out.add(MonthlyReturnPoint(date: d, ret: (item['ret'] as num).toDouble()));
    }
  }
  return out.isNotEmpty ? out : null;
}

SyntheticBenchmarkSpec _parseSpec(
  Map<String, dynamic> inp,
  List<FactorFund> universeFunds,
  List<ToolWarning> warnings,
) {
  final rawSpec = inp['spec'];
  if (rawSpec is Map) {
    try {
      return SyntheticBenchmarkSpec.fromJson(Map<String, dynamic>.from(rawSpec));
    } catch (e) {
      throw FormatException('Invalid inputs.spec: $e');
    }
  }

  final kind = _parseEnumByName(
    SyntheticBenchmarkKind.values,
    inp['kind'] as String?,
    SyntheticBenchmarkKind.weightedBasket,
    'kind',
    warnings,
  );
  final weightingScheme = _parseEnumByName(
    BasketWeightingScheme.values,
    inp['weightingScheme'] as String?,
    (inp['weights'] is Map || inp['weightsPct'] is Map)
        ? BasketWeightingScheme.custom
        : BasketWeightingScheme.equalWeight,
    'weightingScheme',
    warnings,
  );
  final missingPolicy = _parseEnumByName(
    MissingHistoryPolicy.values,
    inp['missingHistoryPolicy'] as String?,
    MissingHistoryPolicy.commonWindow,
    'missingHistoryPolicy',
    warnings,
  );
  final rebalance = _parseEnumByName(
    RebalanceFrequency.values,
    inp['rebalance'] as String?,
    RebalanceFrequency.quarterly,
    'rebalance',
    warnings,
  );
  final spreadCompounding = _parseEnumByName(
    SpreadCompounding.values,
    inp['spreadCompounding'] as String?,
    SpreadCompounding.geometric,
    'spreadCompounding',
    warnings,
  );

  final weights = <String, double>{};
  final rawWeightsPct = inp['weightsPct'];
  final rawWeights = inp['weights'];
  if (rawWeightsPct is Map) {
    for (final e in rawWeightsPct.entries) {
      if (e.value is num && (e.value as num).isFinite) {
        weights[e.key.toString().trim().toUpperCase()] =
            (e.value as num).toDouble() / 100.0;
      }
    }
  } else if (rawWeights is Map) {
    for (final e in rawWeights.entries) {
      if (e.value is num && (e.value as num).isFinite) {
        weights[e.key.toString().trim().toUpperCase()] =
            (e.value as num).toDouble();
      }
    }
  }

  final rawTickers = inp['tickers'];
  final tickers = rawTickers is List && rawTickers.isNotEmpty
      ? [for (final t in rawTickers) t.toString().trim().toUpperCase()]
      : [for (final f in universeFunds) f.ticker.trim().toUpperCase()];

  final excluded = <String>{
    if (inp['excludeMag7'] == true) ...kMag7Tickers,
    if (inp['excludedTickers'] is List)
      for (final t in inp['excludedTickers'] as List)
        t.toString().trim().toUpperCase(),
  };

  final rawChildren = inp['childSpecs'];
  final childSpecs = <SyntheticBenchmarkSpec>[];
  if (rawChildren is List) {
    for (final c in rawChildren) {
      if (c is Map) {
        try {
          childSpecs.add(
            SyntheticBenchmarkSpec.fromJson(Map<String, dynamic>.from(c)),
          );
        } catch (e) {
          throw FormatException('Invalid childSpec: $e');
        }
      }
    }
  }

  final id = ((inp['id'] as String?) ?? 'SYNTH_BENCH').trim().toUpperCase();
  final name = (inp['name'] as String?) ?? 'Synthetic Benchmark ($id)';
  return SyntheticBenchmarkSpec(
    id: id,
    name: name,
    kind: kind,
    weights: weights,
    tickers: tickers,
    excludedTickers: excluded,
    weightingScheme: weightingScheme,
    missingHistoryPolicy: missingPolicy,
    rebalance: rebalance,
    rebalanceCostBps: (inp['rebalanceCostBps'] as num?)?.toDouble() ?? 0.0,
    annualFeeBps: (inp['annualFeeBps'] as num?)?.toDouble() ?? 0.0,
    spreadAnnual: (inp['spreadAnnual'] as num?)?.toDouble() ?? 0.04,
    spreadCompounding: spreadCompounding,
    lagMonths: (inp['lagMonths'] as num?)?.toInt() ?? 0,
    childSpecs: childSpecs,
  );
}

/// Executes [buildSyntheticBenchmark] from a [ToolIoEnvelope] input payload.
/// Accepts `weightedBasket`, `inflationPlusSpread`, `riskFreePlusSpread`, and
/// `compositeBlend` specs. Metrics are nested under `metrics` to prevent
/// false-positive `CrossEngineSanity` collisions against unrelated runs.
ToolIoEnvelope runSyntheticBenchmarkFromEnvelope(
  ToolIoEnvelope envelope, {
  List<FactorFund> universeFunds = const [],
  List<FactorObservation>? factorSeries,
}) {
  if (envelope.tool != 'synthetic_benchmark') {
    throw FormatException(
      'Expected tool "synthetic_benchmark", got "${envelope.tool}".',
    );
  }

  final inp = envelope.inputs;
  final asOfYm =
      normalizeAsOfYm(envelope.asOfDate ?? (inp['asOfDate'] as String?));
  final effFunds = trimFactorFundsAsOf(universeFunds, asOfYm);
  final effFactors = factorSeries != null
      ? trimFactorSeriesAsOf(factorSeries, asOfYm)
      : null;

  final cacheKey = EngineResultCache.fingerprint([
    ToolIoEnvelope.computeRunId(
      schemaVersion: envelope.schemaVersion,
      engineVersion: envelope.engineVersion,
      tool: 'synthetic_benchmark',
      inputs: inp,
      dataSnapshotId: envelope.dataSnapshotId,
      asOfDate: asOfYm,
    ),
    for (final f in effFunds) ...[
      f.ticker,
      f.provenance?.source,
      f.provenance?.hasAdjustmentFallback,
      for (final p in f.returns) ...[p.date, p.ret],
    ],
    if (effFactors != null)
      for (final o in effFactors) ...[o.date, o.rf],
  ]);

  return syntheticBenchmarkEnvelopeCache.getOrCompute(cacheKey, () {
    final warnings = <ToolWarning>[];
    if (asOfYm != null) {
      warnings.add(
        ToolWarning(
          code: ToolWarningCodes.asOfCutoffApplied,
          message: 'Trimmed input observations to <= $asOfYm.',
          field: 'asOfDate',
        ),
      );
    }
    if (effFunds.any((f) => f.provenance?.hasAdjustmentFallback == true)) {
      warnings.add(
        const ToolWarning(
          code: ToolWarningCodes.adjustmentFallbackDetected,
          message:
              'One or more series contain rows that fell back from missing adj_close to close.',
          field: 'provenance',
        ),
      );
    }

    final spec = _parseSpec(inp, effFunds, warnings);
    var inflationSeries = _parseInflationSeries(inp, asOfYm);
    final riskFreeSeries = _parseRiskFreeSeries(inp['riskFreeSeries'], asOfYm);

    // Optional scalar inflation fallback when no CPI/index series is supplied.
    if (spec.kind == SyntheticBenchmarkKind.inflationPlusSpread &&
        inflationSeries == null) {
      final defaultAnnInf =
          (inp['defaultAnnualInflation'] as num?)?.toDouble();
      final fallbackDates = effFactors != null && effFactors.isNotEmpty
          ? [for (final o in effFactors) o.date]
          : (effFunds.isNotEmpty
              ? [for (final p in effFunds.first.returns) p.date]
              : const <String>[]);
      if (defaultAnnInf != null && fallbackDates.isNotEmpty) {
        final monthlyInf = defaultAnnInf / 12.0;
        inflationSeries = [
          for (final d in fallbackDates)
            InflationObservation(date: d, monthlyRate: monthlyInf),
        ];
        warnings.add(
          ToolWarning(
            code: 'synthetic_inflation_fallback',
            message:
                'No inflationSeries supplied; applied flat defaultAnnualInflation=$defaultAnnInf across ${fallbackDates.length} dates.',
            field: 'inflationSeries',
          ),
        );
      }
    }

    final startDate = inp['startDate'] as String?;
    final endDate = inp['endDate'] as String? ?? asOfYm;
    final normalizeWeights = (inp['normalizeWeights'] as bool?) ?? true;
    final includeSeries = (inp['includeSeries'] as bool?) ?? false;

    late final SyntheticBenchmarkResult res;
    try {
      res = buildSyntheticBenchmark(
        spec: spec,
        universeFunds: effFunds,
        inflationSeries: inflationSeries,
        riskFreeSeries: riskFreeSeries,
        factorSeries: effFactors,
        startDate: startDate,
        endDate: endDate,
        normalizeWeights: normalizeWeights,
      );
    } on ToolValidationException catch (e) {
      throw FormatException('${e.field}: ${e.message}');
    }

    for (final msg in res.warnings) {
      warnings.add(
        ToolWarning(
          code: 'benchmark_engine_warning',
          message: msg,
          field: 'spec',
        ),
      );
    }

    final provenance = buildFundsProvenanceSummary(
      effFunds,
      factorSeries: effFactors,
      asOfDate: asOfYm,
    );

    final outEnv = ToolIoEnvelope.now(
      tool: 'synthetic_benchmark',
      dataSnapshotId: envelope.dataSnapshotId,
      asOfDate: asOfYm,
      provenance: provenance,
      inputs: inp,
      outputs: {
        'id': res.fund.ticker,
        'name': res.fund.name,
        'kind': res.spec.kind.name,
        'startDate': res.startDate,
        'endDate': res.endDate,
        'sampleMonths': res.sampleMonths,
        'metrics': {
          'totalReturn': res.totalReturn,
          'cagr': res.cagr,
          'annualizedVol': res.annualizedVol,
          'maxDrawdown': res.maxDrawdown,
        },
        'rebalanceCount': res.rebalanceCount,
        'totalOneWayTurnover': res.totalOneWayTurnover,
        'annualizedTurnover': res.annualizedTurnover,
        'totalCostDrag': res.totalCostDrag,
        'totalFeeDrag': res.totalFeeDrag,
        'finalWeights': res.finalWeights,
        if (includeSeries)
          'series': [
            for (var i = 0; i < res.fund.returns.length; i++)
              {
                'date': res.fund.returns[i].date,
                'ret': res.fund.returns[i].ret,
                'turnover': res.monthlyTurnovers[i],
                'activeAssetCount': res.activeAssetCounts[i],
              },
          ],
      },
      warnings: warnings,
    );
    NumericWatchdog.scanOutputs(
      tool: outEnv.tool,
      runId: outEnv.runId,
      outputs: outEnv.outputs,
    );
    return outEnv;
  });
}
