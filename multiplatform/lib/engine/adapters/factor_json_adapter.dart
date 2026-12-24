import '../../models/tool_io_envelope.dart';
import '../factor_engine.dart';

/// Executes [runMultivariateRegression] from a [ToolIoEnvelope] input payload
/// and returns a new [ToolIoEnvelope] populated with deterministic outputs.
///
/// The caller supplies aligned factor observations [alignedData].
ToolIoEnvelope runFactorRegressionFromEnvelope(
  ToolIoEnvelope envelope, {
  required List<AlignedFactorPoint> alignedData,
  Map<String, FactorDefinition> definitions = const {},
}) {
  if (envelope.tool != 'factor_regression') {
    throw FormatException(
      'Expected tool "factor_regression", got "${envelope.tool}".',
    );
  }

  final inp = envelope.inputs;
  final factorKeys = (inp['factorKeys'] as List?)
          ?.map((e) => e.toString())
          .where((s) => s.isNotEmpty)
          .toList() ??
      const <String>[];
  if (factorKeys.isEmpty) {
    throw const FormatException(
      'inputs.factorKeys must be a non-empty list of factor names.',
    );
  }

  final warnings = <ToolWarning>[];
  final res = runMultivariateRegression(
    alignedData,
    factorKeys,
    definitions: definitions,
  );

  if (res.sampleSize < 24) {
    warnings.add(
      ToolWarning(
        code: ToolWarningCodes.shortSample,
        message:
            'Regression has only ${res.sampleSize} observations (< 24); factor loadings may be unstable.',
      ),
    );
  }

  return ToolIoEnvelope.now(
    tool: 'factor_regression',
    dataSnapshotId: envelope.dataSnapshotId,
    inputs: inp,
    warnings: warnings,
    outputs: {
      'sampleSize': res.sampleSize,
      'degreesOfFreedom': res.degreesOfFreedom,
      'rSquared': res.rSquared,
      'adjRSquared': res.adjRSquared,
      'fStat': res.fStat,
      'residualStdErr': res.residualStdErr,
      'annualizedResidualStdErr': res.annualizedResidualStdErr,
      'durbinWatson': res.durbinWatson,
      'alphaMonthly': res.alpha.monthly,
      'alphaAnnualized': res.alpha.annualized,
      'alphaTStat': res.alpha.tStat,
      'loadings': [
        for (final l in res.loadings)
          {
            'key': l.key,
            'beta': l.beta,
            'stdErr': l.stdError,
            'tStat': l.tStat,
            'pValue': l.pVal,
          },
      ],
    },
  );
}
