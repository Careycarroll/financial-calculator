import '../../models/series_provenance.dart';
import '../../models/tool_io_envelope.dart';
import '../../services/engine_result_cache.dart';
import '../../services/numeric_watchdog.dart';
import '../capm_engine.dart';

/// Shared bounded LRU cache (max 16 entries) for deterministic CAPM runs (#309).
final EngineResultCache<ToolIoEnvelope> capmEnvelopeCache =
    EngineResultCache<ToolIoEnvelope>(maxEntries: 16);

/// Executes [runCapmRegression] from a [ToolIoEnvelope] input payload and
/// returns a new [ToolIoEnvelope] populated with deterministic outputs.
///
/// The caller supplies aligned monthly return [pairs] (fund vs. benchmark).
ToolIoEnvelope runCapmFromEnvelope(
  ToolIoEnvelope envelope, {
  required List<AlignedReturnPair> pairs,
}) {
  if (envelope.tool != 'capm') {
    throw FormatException('Expected tool "capm", got "${envelope.tool}".');
  }
  final warnings = <ToolWarning>[];
  final inp = envelope.inputs;
  final asOfYm =
      normalizeAsOfYm(envelope.asOfDate ?? (inp['asOfDate'] as String?));
  final effPairs = asOfYm == null
      ? pairs
      : pairs
          .where((p) => p.date.compareTo(asOfYm) <= 0)
          .toList(growable: false);
  final cacheKey = EngineResultCache.fingerprint([
    ToolIoEnvelope.computeRunId(
      schemaVersion: envelope.schemaVersion,
      engineVersion: envelope.engineVersion,
      tool: 'capm',
      inputs: inp,
      dataSnapshotId: envelope.dataSnapshotId,
      asOfDate: asOfYm,
    ),
    for (final p in effPairs) ...[p.date, p.rFund, p.rBench],
  ]);

  return capmEnvelopeCache.getOrCompute(cacheKey, () {
    if (asOfYm != null) {
      warnings.add(
        ToolWarning(
          code: ToolWarningCodes.asOfCutoffApplied,
          message: 'Trimmed aligned return pairs to <= $asOfYm.',
          field: 'asOfDate',
        ),
      );
    }
    if (effPairs.length < 3) {
      warnings.add(
        ToolWarning(
          code: 'insufficient_observations',
          message: 'CAPM regression needs at least 3 aligned pairs (got ${effPairs.length}).',
          field: 'pairs',
        ),
      );
    }

    final annualRf = (inp['annualRf'] as num?)?.toDouble() ?? 0.0;
    final stats = runCapmRegression(effPairs, annualRf: annualRf);

    final outEnv = ToolIoEnvelope.now(
      tool: 'capm',
      dataSnapshotId: envelope.dataSnapshotId,
      asOfDate: asOfYm,
      inputs: inp,
      outputs: {
        'n': stats.n,
        'beta': stats.beta,
        'monthlyAlpha': stats.monthlyAlpha,
        'annualizedAlpha': stats.annualizedAlpha,
        'rSquared': stats.rSquared,
        'correlation': stats.correlation,
        'stdError': stats.stdError,
        'trackingError': stats.trackingError,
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
