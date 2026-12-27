import '../../models/series_provenance.dart';
import '../../models/tool_io_envelope.dart';
import '../../services/numeric_watchdog.dart';
import '../capm_engine.dart';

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
}
