import '../../models/tool_io_envelope.dart';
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
  if (pairs.length < 3) {
    warnings.add(
      ToolWarning(
        code: 'insufficient_observations',
        message: 'CAPM regression needs at least 3 aligned pairs (got ${pairs.length}).',
        field: 'pairs',
      ),
    );
  }

  final inp = envelope.inputs;
  final annualRf = (inp['annualRf'] as num?)?.toDouble() ?? 0.0;
  final stats = runCapmRegression(pairs, annualRf: annualRf);

  return ToolIoEnvelope.now(
    tool: 'capm',
    dataSnapshotId: envelope.dataSnapshotId,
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
}
