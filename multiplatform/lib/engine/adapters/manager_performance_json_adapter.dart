import '../../models/series_provenance.dart';
import '../../models/tool_io_envelope.dart';
import '../../services/engine_result_cache.dart';
import '../../services/numeric_watchdog.dart';
import '../factor_engine.dart';
import '../manager_matching_engine.dart';

/// Shared bounded LRU cache (max 16 entries) for deterministic manager
/// performance and factor-exposure matching runs.
final EngineResultCache<ToolIoEnvelope> managerPerformanceEnvelopeCache =
    EngineResultCache<ToolIoEnvelope>(maxEntries: 16);

List<double>? _parseDoubleList(Object? raw, String field) {
  if (raw == null) return null;
  if (raw is! List) {
    throw FormatException('inputs.$field must be an array of numbers.');
  }
  return [
    for (final v in raw)
      if (v is num && v.isFinite)
        v.toDouble()
      else
        throw FormatException('inputs.$field must contain finite numbers.'),
  ];
}

List<List<double>>? _parseMatrix(Object? raw, String field) {
  if (raw == null) return null;
  if (raw is! List) {
    throw FormatException('inputs.$field must be a 2D array of numbers.');
  }
  final rows = <List<double>>[];
  for (final row in raw) {
    if (row is! List) {
      throw FormatException('inputs.$field rows must be arrays of numbers.');
    }
    rows.add([
      for (final v in row)
        if (v is num && v.isFinite)
          v.toDouble()
        else
          throw FormatException('inputs.$field must contain finite numbers.'),
    ]);
  }
  return rows;
}

/// Executes [analyzeManagerPerformance] (and optional [solveMatchExposures])
/// from a [ToolIoEnvelope] input payload.
ToolIoEnvelope runManagerPerformanceFromEnvelope(
  ToolIoEnvelope envelope, {
  required FactorFund manager,
  required FactorFund benchmark,
}) {
  if (envelope.tool != 'manager_performance') {
    throw FormatException(
      'Expected tool "manager_performance", got "${envelope.tool}".',
    );
  }

  final inp = envelope.inputs;
  final asOfYm =
      normalizeAsOfYm(envelope.asOfDate ?? (inp['asOfDate'] as String?));
  final effManager = trimFactorFundAsOf(manager, asOfYm);
  final effBenchmark = trimFactorFundAsOf(benchmark, asOfYm);
  final allEffFunds = [effManager, effBenchmark];

  final cacheKey = EngineResultCache.fingerprint([
    ToolIoEnvelope.computeRunId(
      schemaVersion: envelope.schemaVersion,
      engineVersion: envelope.engineVersion,
      tool: 'manager_performance',
      inputs: inp,
      dataSnapshotId: envelope.dataSnapshotId,
      asOfDate: asOfYm,
    ),
    for (final f in allEffFunds) ...[
      f.ticker,
      f.provenance?.source,
      f.provenance?.hasAdjustmentFallback,
      for (final p in f.returns) ...[p.date, p.ret],
    ],
  ]);

  return managerPerformanceEnvelopeCache.getOrCompute(cacheKey, () {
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
    if (allEffFunds.any((f) => f.provenance?.hasAdjustmentFallback == true)) {
      warnings.add(
        const ToolWarning(
          code: ToolWarningCodes.adjustmentFallbackDetected,
          message:
              'One or more series contain rows that fell back from missing adj_close to close.',
          field: 'provenance',
        ),
      );
    }

    final annualRf = (inp['annualRf'] as num?)?.toDouble() ?? 0.03;
    final rawRolling = (inp['rollingMonths'] as num?)?.toInt() ?? 36;
    final rollingMonths = rawRolling.clamp(3, 120);
    if (rollingMonths != rawRolling) {
      warnings.add(
        ToolWarning(
          code: 'parameter_clamped',
          message: 'rollingMonths clamped from $rawRolling to $rollingMonths.',
          field: 'rollingMonths',
        ),
      );
    }
    final maxMonths = (inp['maxMonths'] as num?)?.toInt();
    final includeSeries = (inp['includeSeries'] as bool?) ?? false;

    final res = analyzeManagerPerformance(
      effManager,
      effBenchmark,
      annualRf: annualRf,
      rollingMonths: rollingMonths,
      maxMonths: maxMonths,
    );

    if (res.series.length < 3) {
      warnings.add(
        ToolWarning(
          code: 'insufficient_observations',
          message:
              'Manager performance analysis needs at least 3 aligned months (got ${res.series.length}).',
          field: 'tickers',
        ),
      );
    }

    final targetBetas = _parseDoubleList(inp['targetBetas'], 'targetBetas');
    final candidateBetas = _parseMatrix(inp['candidateBetas'], 'candidateBetas');
    final factorWeights =
        _parseDoubleList(inp['factorWeights'], 'factorWeights');
    Map<String, dynamic>? exposureMatch;
    if (targetBetas != null || candidateBetas != null) {
      if (targetBetas == null || candidateBetas == null) {
        throw const FormatException(
          'Provide both targetBetas and candidateBetas for exposure matching.',
        );
      }
      if (targetBetas.isEmpty ||
          candidateBetas.length != targetBetas.length ||
          candidateBetas.first.isEmpty ||
          candidateBetas.any((r) => r.length != candidateBetas.first.length)) {
        throw const FormatException(
          'candidateBetas must be a K x M rectangular matrix matching targetBetas length K.',
        );
      }
      if (factorWeights != null && factorWeights.length != targetBetas.length) {
        throw const FormatException(
          'factorWeights length must match targetBetas length.',
        );
      }
      final matchRes = solveMatchExposures(
        targetBetas,
        candidateBetas,
        factorWeights: factorWeights,
      );
      final rawNames = inp['candidateTickers'];
      final candidateTickers = rawNames is List &&
              rawNames.length == matchRes.weights.length
          ? [for (final n in rawNames) n.toString().trim().toUpperCase()]
          : null;
      exposureMatch = {
        'weights': matchRes.weights,
        'matchedBetas': matchRes.matchedBetas,
        'rmse': matchRes.rmse,
        'candidateTickers': ?candidateTickers,
      };
    }

    final provenance = buildFundsProvenanceSummary(
      allEffFunds,
      asOfDate: asOfYm,
    );

    final outEnv = ToolIoEnvelope.now(
      tool: 'manager_performance',
      dataSnapshotId: envelope.dataSnapshotId,
      asOfDate: asOfYm,
      provenance: provenance,
      inputs: inp,
      outputs: {
        'managerTicker': effManager.ticker,
        'benchmarkTicker': effBenchmark.ticker,
        'months': res.series.length,
        'rollingMonths': rollingMonths,
        'monthlyWinRate': res.monthlyWinRate,
        'trailing': [
          for (final t in res.trailing)
            {
              'label': t.label,
              'months': t.months,
              'fundReturn': t.fundReturn,
              'benchReturn': t.benchReturn,
              'excessReturn': t.excessReturn,
              'trackingError': t.trackingError,
              'informationRatio': t.informationRatio,
              'alpha': t.alpha,
              'beta': t.beta,
              'rSquared': t.rSquared,
            },
        ],
        'annual': [
          for (final a in res.annual)
            {
              'year': a.year,
              'fundReturn': a.fundReturn,
              'benchReturn': a.benchReturn,
              'excessReturn': a.excessReturn,
            },
        ],
        if (res.rolling.isNotEmpty)
          'latestRolling': {
            'date': res.rolling.last.date,
            'excessReturn': res.rolling.last.excessReturn,
            'trackingError': res.rolling.last.trackingError,
            'informationRatio': res.rolling.last.informationRatio,
          },
        if (includeSeries) ...{
          'rolling': [
            for (final r in res.rolling)
              {
                'date': r.date,
                'excessReturn': r.excessReturn,
                'trackingError': r.trackingError,
                'informationRatio': r.informationRatio,
              },
          ],
          'series': [
            for (final s in res.series)
              {
                'date': s.date,
                'monthlyExcess': s.monthlyExcess,
                'fundWealth': s.fundWealth,
                'benchWealth': s.benchWealth,
                'fundDrawdown': s.fundDrawdown,
                'benchDrawdown': s.benchDrawdown,
              },
          ],
        },
        'exposureMatch': ?exposureMatch,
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
