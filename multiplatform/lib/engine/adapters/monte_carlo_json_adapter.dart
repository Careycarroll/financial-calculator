import '../../models/tool_io_envelope.dart';
import '../../services/engine_result_cache.dart';
import '../../services/numeric_watchdog.dart';
import '../monte_carlo_engine.dart';

/// Shared bounded LRU cache (max 16 entries) for deterministic Monte Carlo
/// envelope runs across studios (What-If Sandbox, Heatmaps, Monte Carlo).
final EngineResultCache<ToolIoEnvelope> monteCarloEnvelopeCache =
    EngineResultCache<ToolIoEnvelope>(maxEntries: 16);

/// Executes [runMonteCarloSimulation] from a [ToolIoEnvelope] input payload
/// and returns a new [ToolIoEnvelope] populated with deterministic outputs.
///
/// Uses [monteCarloEnvelopeCache] keyed by deterministic `runId` so identical
/// seeded runs return instantly without growing RAM unbounded.
ToolIoEnvelope runMonteCarloFromEnvelope(ToolIoEnvelope envelope) {
  if (envelope.tool != 'monte_carlo') {
    throw FormatException(
      'Expected tool "monte_carlo", got "${envelope.tool}".',
    );
  }

  final inp = envelope.inputs;
  final seed = envelope.seed ?? (inp['seed'] as num?)?.toInt() ?? 42;
  final cacheKey = ToolIoEnvelope.computeRunId(
    schemaVersion: envelope.schemaVersion,
    engineVersion: envelope.engineVersion,
    tool: 'monte_carlo',
    inputs: inp,
    dataSnapshotId: envelope.dataSnapshotId,
    seed: seed,
  );

  return monteCarloEnvelopeCache.getOrCompute(cacheKey, () {
    final warnings = <ToolWarning>[];

    final initialBalance = (inp['initialBalance'] as num?)?.toDouble();
    if (initialBalance == null || initialBalance <= 0) {
      throw const FormatException(
        'inputs.initialBalance must be a positive number.',
      );
    }

    final horizonYears = (inp['horizonYears'] as num?)?.toInt() ?? 30;
    final rawSims = (inp['numSimulations'] as num?)?.toInt() ?? 500;
    final numSimulations = rawSims.clamp(1, 50000);
    if (rawSims != numSimulations) {
      warnings.add(
        ToolWarning(
          code: 'simulations_clamped',
          message: 'numSimulations clamped from $rawSims to $numSimulations.',
          field: 'numSimulations',
        ),
      );
    }

    final modelName =
        (inp['model'] as String?) ?? MonteCarloModel.blockBootstrap.name;
    final model = MonteCarloModel.values.firstWhere(
      (m) => m.name == modelName,
      orElse: () {
        warnings.add(
          ToolWarning(
            code: 'unknown_model_fallback',
            message:
                'Unknown model "$modelName"; falling back to blockBootstrap.',
            field: 'model',
          ),
        );
        return MonteCarloModel.blockBootstrap;
      },
    );

    final histReturns = (inp['historicalAnnualReturns'] as List?)
            ?.map((e) => (e as num).toDouble())
            .toList() ??
        const <double>[];

    final res = runMonteCarloSimulation(
      initialBalance: initialBalance,
      horizonYears: horizonYears,
      numSimulations: numSimulations,
      model: model,
      historicalAnnualReturns: histReturns,
      expectedAnnualReturn:
          (inp['expectedAnnualReturn'] as num?)?.toDouble() ?? 0.09,
      annualVolatility: (inp['annualVolatility'] as num?)?.toDouble() ?? 0.15,
      useGlidePath: (inp['useGlidePath'] as bool?) ?? false,
      yearsToRetire: (inp['yearsToRetire'] as num?)?.toInt() ?? 15,
      glidePathYears: (inp['glidePathYears'] as num?)?.toInt() ?? 10,
      endStageReturn: (inp['endStageReturn'] as num?)?.toDouble() ?? 0.055,
      endStageVol: (inp['endStageVol'] as num?)?.toDouble() ?? 0.08,
      useHistoricalInflation: (inp['useHistoricalInflation'] as bool?) ?? false,
      fixedInflationRate:
          (inp['fixedInflationRate'] as num?)?.toDouble() ?? 0.025,
      taxDragRate: (inp['taxDragRate'] as num?)?.toDouble() ?? 0.0,
      liabilityDiscountRate:
          (inp['liabilityDiscountRate'] as num?)?.toDouble() ?? 0.04,
      computeSwrTargets: (inp['computeSwrTargets'] as bool?) ?? true,
      seed: seed,
    );

    final outEnv = ToolIoEnvelope.now(
      tool: 'monte_carlo',
      dataSnapshotId: envelope.dataSnapshotId,
      seed: seed,
      inputs: inp,
      outputs: {
        'successRatePct': res.successRatePct,
        'medianFinalNominal': res.medianFinalNominal,
        'medianFinalReal': res.medianFinalReal,
        'p10FinalReal': res.p10FinalReal,
        'p90FinalReal': res.p90FinalReal,
        'medianCagr': res.medianCagr,
        'medianMaxDrawdown': res.medianMaxDrawdown,
        'finalFundedRatioP50': res.finalFundedRatioP50,
        if (res.medianDepletionYear != null)
          'medianDepletionYear': res.medianDepletionYear,
        'maxSwr90Pct': res.maxSwr90Pct,
        'maxSwr95Pct': res.maxSwr95Pct,
        'numSimulations': res.numSimulations,
        'historicalSampleYears': res.historicalSampleYears,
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
