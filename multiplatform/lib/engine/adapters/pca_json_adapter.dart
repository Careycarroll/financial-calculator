import '../../models/series_provenance.dart';
import '../../models/tool_io_envelope.dart';
import '../../services/engine_result_cache.dart';
import '../../services/numeric_watchdog.dart';
import '../factor_engine.dart';
import '../pca_engine.dart';

/// Shared bounded LRU cache (max 16 entries) for deterministic PCA runs.
final EngineResultCache<ToolIoEnvelope> pcaEnvelopeCache =
    EngineResultCache<ToolIoEnvelope>(maxEntries: 16);

/// Executes [runPrincipalComponentAnalysis] from a [ToolIoEnvelope] payload.
ToolIoEnvelope runPcaFromEnvelope(
  ToolIoEnvelope envelope, {
  required List<FactorFund> funds,
}) {
  if (envelope.tool != 'pca') {
    throw FormatException('Expected tool "pca", got "${envelope.tool}".');
  }
  if (funds.length < 2) {
    throw const FormatException('PCA requires at least 2 resolved funds.');
  }

  final inp = envelope.inputs;
  final asOfYm =
      normalizeAsOfYm(envelope.asOfDate ?? (inp['asOfDate'] as String?));
  final effFunds = trimFactorFundsAsOf(funds, asOfYm);

  final cacheKey = EngineResultCache.fingerprint([
    ToolIoEnvelope.computeRunId(
      schemaVersion: envelope.schemaVersion,
      engineVersion: envelope.engineVersion,
      tool: 'pca',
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

  return pcaEnvelopeCache.getOrCompute(cacheKey, () {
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

    final rawMode = (inp['mode'] as String?) ?? PcaMatrixMode.correlation.name;
    final mode = PcaMatrixMode.values.firstWhere(
      (m) => m.name == rawMode,
      orElse: () {
        warnings.add(
          ToolWarning(
            code: 'unknown_enum_fallback',
            message: 'Unknown mode "$rawMode"; falling back to correlation.',
            field: 'mode',
          ),
        );
        return PcaMatrixMode.correlation;
      },
    );

    final rawMaxMonths = (inp['maxMonths'] as num?)?.toInt();
    final maxMonths = rawMaxMonths != null && rawMaxMonths >= 6
        ? rawMaxMonths
        : null;
    if (rawMaxMonths != null && rawMaxMonths < 6) {
      warnings.add(
        ToolWarning(
          code: 'parameter_ignored',
          message: 'maxMonths ($rawMaxMonths) < 6 ignored; using full overlap.',
          field: 'maxMonths',
        ),
      );
    }

    final PcaResult res;
    try {
      res = runPrincipalComponentAnalysis(
        effFunds,
        mode: mode,
        maxMonths: maxMonths,
      );
    } on StateError catch (e) {
      throw FormatException(e.message);
    }

    final provenance = buildFundsProvenanceSummary(
      effFunds,
      asOfDate: asOfYm,
    );

    final outEnv = ToolIoEnvelope.now(
      tool: 'pca',
      dataSnapshotId: envelope.dataSnapshotId,
      asOfDate: asOfYm,
      provenance: provenance,
      inputs: inp,
      outputs: {
        'mode': res.mode.name,
        'tickers': res.tickers,
        'sampleMonths': res.sampleMonths,
        'kaiserCount': res.kaiserCount,
        'pc1Pct': res.pc1Pct,
        'pc2Pct': res.pc2Pct,
        'top3Pct': res.top3Pct,
        'eigenvalues': res.eigenvalues,
        'eigenvectors': res.eigenvectors,
        'varianceRatios': res.varianceRatios,
        'cumulativeRatios': res.cumulativeRatios,
        'loadings': res.loadings,
        'corrMatrix': res.corrMatrix,
        'covMatrix': res.covMatrix,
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
