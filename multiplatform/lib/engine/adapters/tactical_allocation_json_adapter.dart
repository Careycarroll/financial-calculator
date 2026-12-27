import '../../models/series_provenance.dart';
import '../../models/tool_io_envelope.dart';
import '../../services/engine_result_cache.dart';
import '../../services/numeric_watchdog.dart';
import '../factor_engine.dart';
import '../tactical_engine.dart';

/// Shared bounded LRU cache (max 16 entries) for deterministic tactical
/// asset allocation backtest runs.
final EngineResultCache<ToolIoEnvelope> tacticalAllocationEnvelopeCache =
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

/// Executes [runTacticalBacktest] from a [ToolIoEnvelope] input payload.
ToolIoEnvelope runTacticalAllocationFromEnvelope(
  ToolIoEnvelope envelope, {
  required List<FactorFund> riskFunds,
  FactorFund? safeHavenFund,
  FactorFund? benchmark,
}) {
  if (envelope.tool != 'tactical_allocation') {
    throw FormatException(
      'Expected tool "tactical_allocation", got "${envelope.tool}".',
    );
  }
  if (riskFunds.isEmpty) {
    throw const FormatException(
      'tactical_allocation requires at least 1 resolved risk fund.',
    );
  }

  final inp = envelope.inputs;
  final asOfYm =
      normalizeAsOfYm(envelope.asOfDate ?? (inp['asOfDate'] as String?));
  final effRiskFunds = trimFactorFundsAsOf(riskFunds, asOfYm);
  final effSafe =
      safeHavenFund != null ? trimFactorFundAsOf(safeHavenFund, asOfYm) : null;
  final effBench =
      benchmark != null ? trimFactorFundAsOf(benchmark, asOfYm) : null;
  final allEffFunds = <FactorFund>[
    ...effRiskFunds,
    ?effSafe,
    ?effBench,
  ];

  final cacheKey = EngineResultCache.fingerprint([
    ToolIoEnvelope.computeRunId(
      schemaVersion: envelope.schemaVersion,
      engineVersion: envelope.engineVersion,
      tool: 'tactical_allocation',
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

  return tacticalAllocationEnvelopeCache.getOrCompute(cacheKey, () {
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

    final model = _parseEnumByName(
      TacticalModel.values,
      inp['model'] as String?,
      TacticalModel.dualMomentum,
      'model',
      warnings,
    );
    final maType = _parseEnumByName(
      TacticalMaType.values,
      inp['maType'] as String?,
      TacticalMaType.sma,
      'maType',
      warnings,
    );

    final rawLookback = (inp['lookbackMonths'] as num?)?.toInt() ?? 12;
    final lookbackMonths = rawLookback.clamp(1, 60);
    if (lookbackMonths != rawLookback) {
      warnings.add(
        ToolWarning(
          code: 'parameter_clamped',
          message: 'lookbackMonths clamped from $rawLookback to $lookbackMonths.',
          field: 'lookbackMonths',
        ),
      );
    }

    final rawTopN = (inp['topN'] as num?)?.toInt() ?? 2;
    final topN = rawTopN.clamp(1, effRiskFunds.length);

    final rawTargetVolPct = (inp['targetVolPct'] as num?)?.toDouble() ?? 10.0;
    final targetVolPct = rawTargetVolPct.clamp(1.0, 100.0);
    if (targetVolPct != rawTargetVolPct) {
      warnings.add(
        ToolWarning(
          code: 'parameter_clamped',
          message: 'targetVolPct clamped from $rawTargetVolPct to $targetVolPct.',
          field: 'targetVolPct',
        ),
      );
    }

    final annualRf = (inp['annualRf'] as num?)?.toDouble() ?? 0.03;
    final txBps = ((inp['transactionCostBps'] as num?)?.toDouble() ?? 10.0)
        .clamp(0.0, 500.0);
    final maxMonths = (inp['maxMonths'] as num?)?.toInt();
    final compareAllModels = (inp['compareAllModels'] as bool?) ?? true;
    final includeSeries = (inp['includeSeries'] as bool?) ?? false;

    final TacticalBacktestResult res;
    try {
      res = runTacticalBacktest(
        riskFunds: effRiskFunds,
        safeHavenFund: effSafe,
        benchmark: effBench,
        model: model,
        maType: maType,
        lookbackMonths: lookbackMonths,
        topN: topN,
        targetVolPct: targetVolPct,
        annualRf: annualRf,
        transactionCostBps: txBps,
        maxMonths: maxMonths,
        compareAllModels: compareAllModels,
      );
    } on StateError catch (e) {
      throw FormatException(e.message);
    }

    final provenance = buildFundsProvenanceSummary(
      allEffFunds,
      asOfDate: asOfYm,
    );

    final outEnv = ToolIoEnvelope.now(
      tool: 'tactical_allocation',
      dataSnapshotId: envelope.dataSnapshotId,
      asOfDate: asOfYm,
      provenance: provenance,
      inputs: inp,
      outputs: {
        'model': res.model.name,
        'maType': maType.name,
        'lookbackMonths': lookbackMonths,
        'tickers': res.tickers,
        'safeHavenLabel': res.safeHavenLabel,
        'months': res.dates.length,
        'tactical': {
          'cagr': res.tacticalCagr,
          'annualVolatility': res.tacticalVol,
          'sharpeRatio': res.tacticalSharpe,
          'sortinoRatio': res.tacticalSortino,
          'maxDrawdown': res.tacticalMaxDd,
          'calmarRatio': res.tacticalCalmar,
        },
        'buyHold': {
          'cagr': res.buyHoldCagr,
          'annualVolatility': res.buyHoldVol,
          'sharpeRatio': res.buyHoldSharpe,
          'maxDrawdown': res.buyHoldMaxDd,
        },
        'defensivePct': res.defensivePct,
        'switchCount': res.switchCount,
        'annualTurnoverPct': res.annualTurnoverPct,
        'latestSignal': {
          'date': res.latestSignal.date,
          'signalName': res.latestSignal.signalName,
          'isDefensive': res.latestSignal.isDefensive,
          'details': res.latestSignal.details,
        },
        'latestWeights': res.latestWeights,
        'recentEvents': [
          for (final e in res.recentEvents)
            {
              'date': e.date,
              'signalName': e.signalName,
              'isDefensive': e.isDefensive,
              'details': e.details,
            },
        ],
        if (res.modelComparison.isNotEmpty)
          'modelComparison': [
            for (final row in res.modelComparison)
              {
                'model': row.model.name,
                'cagr': row.cagr,
                'volatility': row.volatility,
                'sharpe': row.sharpe,
                'maxDrawdown': row.maxDrawdown,
                'defensivePct': row.defensivePct,
                'switches': row.switches,
              },
          ],
        if (includeSeries) ...{
          'dates': res.dates,
          'tacticalGrowth': res.tacticalGrowth,
          'buyHoldGrowth': res.buyHoldGrowth,
          'benchmarkGrowth': res.benchmarkGrowth,
          'tacticalDrawdownPct': res.tacticalDrawdownPct,
          'buyHoldDrawdownPct': res.buyHoldDrawdownPct,
          'riskWeightPctSeries': res.riskWeightPctSeries,
          'safeWeightPctSeries': res.safeWeightPctSeries,
        },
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
