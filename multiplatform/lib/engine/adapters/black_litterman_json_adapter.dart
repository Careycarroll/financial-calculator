import '../../models/series_provenance.dart';
import '../../models/tool_io_envelope.dart';
import '../../models/tool_validation.dart';
import '../../services/engine_result_cache.dart';
import '../../services/numeric_watchdog.dart';
import '../black_litterman_engine.dart';
import '../factor_engine.dart';

/// Shared bounded LRU cache (max 16 entries) for deterministic Black-Litterman
/// envelope runs (#309).
final EngineResultCache<ToolIoEnvelope> blackLittermanEnvelopeCache =
    EngineResultCache<ToolIoEnvelope>(maxEntries: 16);

/// Executes [runBlackLitterman] from a [ToolIoEnvelope] input payload and
/// returns a new [ToolIoEnvelope] populated with deterministic outputs.
///
/// The caller supplies resolved [funds] matching the requested tickers.
ToolIoEnvelope runBlackLittermanFromEnvelope(
  ToolIoEnvelope envelope, {
  required List<FactorFund> funds,
}) {
  if (envelope.tool != 'black_litterman') {
    throw FormatException(
      'Expected tool "black_litterman", got "${envelope.tool}".',
    );
  }
  if (funds.length < 2) {
    throw const FormatException(
      'At least 2 resolved funds are required for black_litterman.',
    );
  }

  final inp = envelope.inputs;
  final warnings = <ToolWarning>[];
  final rawPrior = inp['priorWeights'];
  final hasValidPrior = rawPrior is List && rawPrior.length == funds.length;
  if (!hasValidPrior) {
    warnings.add(
      const ToolWarning(
        code: ToolWarningCodes.defaultWeightsApplied,
        message: 'Prior weights omitted or mismatched; used equal weights.',
        field: 'inputs.priorWeights',
      ),
    );
  }
  final priorWeights = hasValidPrior
      ? rawPrior.map((e) => (e as num).toDouble()).toList()
      : List<double>.filled(funds.length, 1.0 / funds.length);
  if (hasValidPrior) {
    ToolValidation.validateWeightsSum(
      priorWeights,
      field: 'inputs.priorWeights',
    );
  }
  final minWeight = (inp['minWeight'] as num?)?.toDouble() ?? 0.0;
  final maxWeight = (inp['maxWeight'] as num?)?.toDouble() ?? 1.0;
  if (minWeight > maxWeight) {
    throw const ToolValidationException(
      code: ToolErrorCodes.invalidBounds,
      field: 'inputs.minWeight',
      message: 'minWeight must be <= maxWeight.',
    );
  }
  final annualRf = ToolValidation.normalizeRate(
    (inp['annualRf'] as num?) ?? 0.03,
    field: 'inputs.annualRf',
    unit: inp['rateUnit'] as String?,
  );

  final asOfYm = normalizeAsOfYm(envelope.asOfDate ?? (inp['asOfDate'] as String?));
  final effFunds = trimFactorFundsAsOf(funds, asOfYm);
  final cacheKey = EngineResultCache.fingerprint([
    ToolIoEnvelope.computeRunId(
      schemaVersion: envelope.schemaVersion,
      engineVersion: envelope.engineVersion,
      tool: 'black_litterman',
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
  ]);

  return blackLittermanEnvelopeCache.getOrCompute(cacheKey, () {
    if (asOfYm != null) {
      warnings.add(
        ToolWarning(
          code: ToolWarningCodes.asOfCutoffApplied,
          message: 'Trimmed input observations to <= $asOfYm.',
          field: 'asOfDate',
        ),
      );
    }
    final requestedMaxMonths = (inp['maxMonths'] as num?)?.toInt();
    final res = runBlackLitterman(
      funds: effFunds,
      priorWeights: priorWeights,
      views: const [],
      riskAversion: (inp['riskAversion'] as num?)?.toDouble() ?? 2.5,
      targetBenchmarkReturn: (inp['targetBenchmarkReturn'] as num?)?.toDouble(),
      tau: (inp['tau'] as num?)?.toDouble() ?? 0.05,
      minWeight: minWeight,
      maxWeight: maxWeight,
      annualRf: annualRf,
      rollingLookbackMonths: (inp['rollingLookbackMonths'] as num?)?.toInt() ?? 36,
      maxMonths: requestedMaxMonths,
    );

    if (requestedMaxMonths != null && res.sampleMonths < requestedMaxMonths) {
      warnings.add(
        ToolWarning(
          code: ToolWarningCodes.truncatedLookback,
          message:
              'Requested $requestedMaxMonths months but only ${res.sampleMonths} aligned months were available.',
          field: 'inputs.maxMonths',
        ),
      );
    }
    if (res.sampleMonths < 24) {
      warnings.add(
        ToolWarning(
          code: ToolWarningCodes.shortSample,
          message:
              'Sample has only ${res.sampleMonths} monthly observations (< 24); covariance estimates may be noisy.',
        ),
      );
    }

    final provenance = buildFundsProvenanceSummary(effFunds, asOfDate: asOfYm);
    final outEnv = ToolIoEnvelope.now(
      tool: 'black_litterman',
      dataSnapshotId: envelope.dataSnapshotId,
      asOfDate: asOfYm,
      provenance: provenance,
      inputs: inp,
      warnings: warnings,
      outputs: {
        'sampleMonths': res.sampleMonths,
        'effectiveRiskAversion': res.effectiveRiskAversion,
        'trackingErrorVsPrior': res.trackingErrorVsPrior,
        'informationRatioVsPrior': res.informationRatioVsPrior,
        'assets': [
          for (final a in res.assets)
            {
              'ticker': a.ticker,
              'priorWeight': a.priorWeight,
              'blWeight': a.blWeight,
              'impliedReturn': a.impliedReturn,
              'posteriorReturn': a.posteriorReturn,
              'historicalReturn': a.historicalReturn,
              'volatility': a.volatility,
            },
        ],
      },
    );
    NumericWatchdog.scanOutputs(
      tool: outEnv.tool,
      runId: outEnv.runId,
      outputs: outEnv.outputs,
    );
    return outEnv;
  });
}
