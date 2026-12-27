import '../../models/series_provenance.dart';
import '../../models/tool_io_envelope.dart';
import '../../models/tool_validation.dart';
import '../../services/engine_result_cache.dart';
import '../../services/numeric_watchdog.dart';
import '../dca_engine.dart';
import '../factor_engine.dart';

/// Shared bounded LRU cache (max 16 entries) for deterministic DCA runs (#309).
final EngineResultCache<ToolIoEnvelope> dcaEnvelopeCache =
    EngineResultCache<ToolIoEnvelope>(maxEntries: 16);

/// Executes [runDcaComparison] from a [ToolIoEnvelope] input payload and
/// returns a new [ToolIoEnvelope] populated with deterministic outputs.
///
/// The caller supplies resolved [funds] matching the requested tickers.
ToolIoEnvelope runDcaFromEnvelope(
  ToolIoEnvelope envelope, {
  required List<FactorFund> funds,
}) {
  if (envelope.tool != 'dca') {
    throw FormatException('Expected tool "dca", got "${envelope.tool}".');
  }
  if (funds.isEmpty) {
    throw const FormatException('No resolved funds provided for DCA run.');
  }

  final inp = envelope.inputs;
  final totalCapital = ToolValidation.requirePositive(
    (inp['totalCapital'] as num?) ?? 100000.0,
    field: 'inputs.totalCapital',
    code: ToolErrorCodes.nonPositiveCapital,
  );
  final dcaMonths = (inp['dcaMonths'] as num?)?.toInt() ?? 12;
  if (dcaMonths < 1) {
    throw const ToolValidationException(
      code: ToolErrorCodes.invalidHorizon,
      field: 'inputs.dcaMonths',
      message: 'inputs.dcaMonths must be >= 1.',
    );
  }
  final annualRf = ToolValidation.normalizeRate(
    (inp['annualRf'] as num?) ?? 0.03,
    field: 'inputs.annualRf',
    unit: inp['rateUnit'] as String?,
  );

  final warnings = <ToolWarning>[];
  final rawWeights = inp['weightsPct'];
  final weightsPct = rawWeights is Map
      ? rawWeights.map(
          (k, v) => MapEntry(k.toString().toUpperCase(), (v as num).toDouble()),
        )
      : null;
  if (weightsPct == null) {
    warnings.add(
      const ToolWarning(
        code: ToolWarningCodes.defaultWeightsApplied,
        message: 'weightsPct omitted; used equal weights across resolved funds.',
        field: 'inputs.weightsPct',
      ),
    );
  }

  final asOfYm = normalizeAsOfYm(envelope.asOfDate ?? (inp['asOfDate'] as String?));
  final effFunds = trimFactorFundsAsOf(funds, asOfYm);
  final cacheKey = EngineResultCache.fingerprint([
    ToolIoEnvelope.computeRunId(
      schemaVersion: envelope.schemaVersion,
      engineVersion: envelope.engineVersion,
      tool: 'dca',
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

  return dcaEnvelopeCache.getOrCompute(cacheKey, () {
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
    final res = runDcaComparison(
      funds: effFunds,
      weightsPct: weightsPct,
      totalCapital: totalCapital,
      dcaMonths: dcaMonths,
      annualRf: annualRf,
      cashEarnsRf: (inp['cashEarnsRf'] as bool?) ?? true,
      maxMonths: requestedMaxMonths,
    );

    if (requestedMaxMonths != null && res.dates.length < requestedMaxMonths) {
      warnings.add(
        ToolWarning(
          code: ToolWarningCodes.truncatedLookback,
          message:
              'Requested $requestedMaxMonths months but only ${res.dates.length} aligned months were available.',
          field: 'inputs.maxMonths',
        ),
      );
    }
    if (res.dates.length < dcaMonths) {
      warnings.add(
        ToolWarning(
          code: ToolWarningCodes.shortSample,
          message:
              'Aligned sample (${res.dates.length} months) is shorter than dcaMonths ($dcaMonths).',
          field: 'inputs.dcaMonths',
        ),
      );
    }

    final provenance = buildFundsProvenanceSummary(effFunds, asOfDate: asOfYm);
    final outEnv = ToolIoEnvelope.now(
      tool: 'dca',
      dataSnapshotId: envelope.dataSnapshotId,
      asOfDate: asOfYm,
      provenance: provenance,
      inputs: inp,
      warnings: warnings,
      outputs: {
        'tickers': res.tickers,
        'months': res.dates.length,
        'totalCapital': res.totalCapital,
        'dcaMonths': res.dcaMonths,
        'lumpSumEnd': res.lumpSumEnd,
        'dcaEnd': res.dcaEnd,
        'lsAdvantageDollars': res.lsAdvantageDollars,
        'lsAdvantagePct': res.lsAdvantagePct,
        'lumpSumCagr': res.lumpSumCagr,
        'dcaIrr': res.dcaIrr,
        'lumpSumMaxDd': res.lumpSumMaxDd,
        'dcaMaxDd': res.dcaMaxDd,
        'cashInterestEarned': res.cashInterestEarned,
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
