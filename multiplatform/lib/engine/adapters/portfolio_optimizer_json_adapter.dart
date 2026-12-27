import '../../models/series_provenance.dart';
import '../../models/tool_io_envelope.dart';
import '../../services/engine_result_cache.dart';
import '../../services/numeric_watchdog.dart';
import '../factor_engine.dart';
import '../portfolio_optimizer_engine.dart';

/// Shared bounded LRU cache (max 16 entries) for deterministic portfolio
/// optimizer runs (#309).
final EngineResultCache<ToolIoEnvelope> portfolioOptimizerEnvelopeCache =
    EngineResultCache<ToolIoEnvelope>(maxEntries: 16);

/// Executes [runMultiObjectiveOptimization] from a [ToolIoEnvelope] input
/// payload and returns a new [ToolIoEnvelope] populated with deterministic outputs.
ToolIoEnvelope runPortfolioOptimizerFromEnvelope(
  ToolIoEnvelope envelope, {
  required List<FactorFund> funds,
  FactorFund? benchmark,
}) {
  if (envelope.tool != 'portfolio_optimizer') {
    throw FormatException(
      'Expected tool "portfolio_optimizer", got "${envelope.tool}".',
    );
  }
  if (funds.length < 2) {
    throw const FormatException(
      'At least 2 resolved funds are required for portfolio_optimizer.',
    );
  }

  final inp = envelope.inputs;
  final warnings = <ToolWarning>[];

  final goalName =
      (inp['goal'] as String?) ?? OptimizationGoal.values.first.name;
  final goal = OptimizationGoal.values.firstWhere(
    (g) => g.name == goalName,
    orElse: () {
      warnings.add(
        ToolWarning(
          code: 'unknown_goal_fallback',
          message:
              'Unknown goal "$goalName"; falling back to ${OptimizationGoal.values.first.name}.',
          field: 'goal',
        ),
      );
      return OptimizationGoal.values.first;
    },
  );

  final covName =
      (inp['covEstimator'] as String?) ?? CovarianceEstimator.ledoitWolf.name;
  final covEstimator = CovarianceEstimator.values.firstWhere(
    (c) => c.name == covName,
    orElse: () => CovarianceEstimator.ledoitWolf,
  );

  final asOfYm = normalizeAsOfYm(envelope.asOfDate ?? (inp['asOfDate'] as String?));
  final effFunds = trimFactorFundsAsOf(funds, asOfYm);
  final effBenchmark =
      benchmark == null ? null : trimFactorFundAsOf(benchmark, asOfYm);
  final allFunds = [...effFunds, ?effBenchmark];
  final cacheKey = EngineResultCache.fingerprint([
    ToolIoEnvelope.computeRunId(
      schemaVersion: envelope.schemaVersion,
      engineVersion: envelope.engineVersion,
      tool: 'portfolio_optimizer',
      inputs: inp,
      dataSnapshotId: envelope.dataSnapshotId,
      asOfDate: asOfYm,
    ),
    for (final f in allFunds) ...[
      f.ticker,
      f.provenance?.source,
      f.provenance?.hasAdjustmentFallback,
      for (final p in f.returns) ...[p.date, p.ret],
    ],
  ]);

  return portfolioOptimizerEnvelopeCache.getOrCompute(cacheKey, () {
    if (asOfYm != null) {
      warnings.add(
        ToolWarning(
          code: ToolWarningCodes.asOfCutoffApplied,
          message: 'Trimmed input observations to <= $asOfYm.',
          field: 'asOfDate',
        ),
      );
    }
    if (allFunds.any((f) => f.provenance?.hasAdjustmentFallback == true)) {
      warnings.add(
        const ToolWarning(
          code: ToolWarningCodes.adjustmentFallbackDetected,
          message:
              'One or more series contain rows that fell back from missing adj_close to close.',
          field: 'provenance',
        ),
      );
    }

    final res = runMultiObjectiveOptimization(
      funds: effFunds,
      goal: goal,
      benchmark: effBenchmark,
      covEstimator: covEstimator,
      robustOptimization: (inp['robustOptimization'] as bool?) ?? false,
      compareAllMandates: (inp['compareAllMandates'] as bool?) ?? false,
      includeWalkForward: (inp['includeWalkForward'] as bool?) ?? false,
      rf: (inp['rf'] as num?)?.toDouble() ?? 0.03,
      riskAversion: (inp['riskAversion'] as num?)?.toDouble() ?? 3.0,
      targetValue: (inp['targetValue'] as num?)?.toDouble() ?? 0.10,
      transactionCostBps: (inp['transactionCostBps'] as num?)?.toDouble() ?? 10.0,
      maxMonths: (inp['maxMonths'] as num?)?.toInt(),
    );

    final provenance = buildFundsProvenanceSummary(
      allFunds,
      asOfDate: asOfYm,
    );

    final outEnv = ToolIoEnvelope.now(
      tool: 'portfolio_optimizer',
      dataSnapshotId: envelope.dataSnapshotId,
      asOfDate: asOfYm,
      provenance: provenance,
      inputs: inp,
      outputs: {
        'goal': res.goal.name,
        'covEstimator': res.covEstimator.name,
        'benchmarkTicker': res.benchmarkTicker,
        'tickers': res.tickers,
        'sampleMonths': res.sampleMonths,
        'startDate': res.startDate,
        'endDate': res.endDate,
        'shrinkageIntensity': res.shrinkageIntensity,
        'sampleConditionNumber': res.sampleConditionNumber,
        'usedConditionNumber': res.usedConditionNumber,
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
