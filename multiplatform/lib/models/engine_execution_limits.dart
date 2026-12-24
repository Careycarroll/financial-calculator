import 'tool_validation.dart';

/// Defensive execution caps so automated or AI-generated inputs cannot hang
/// pure calculation engines with unbounded iterations, paths, or asset counts.
class EngineExecutionLimits {
  final int maxIterations;
  final int maxSimulations;
  final int maxAssets;
  final Duration timeout;

  const EngineExecutionLimits({
    this.maxIterations = 10000,
    this.maxSimulations = 50000,
    this.maxAssets = 200,
    this.timeout = const Duration(seconds: 15),
  });

  static const EngineExecutionLimits defaults = EngineExecutionLimits();

  /// Rejects simulation counts outside `[1, maxSimulations]`.
  int enforceSimulations(int requested, {String field = 'inputs.simulations'}) {
    if (requested < 1 || requested > maxSimulations) {
      throw ToolValidationException(
        code: ToolErrorCodes.invalidBounds,
        field: field,
        message:
            'Requested $requested simulations; allowed range is 1..$maxSimulations.',
      );
    }
    return requested;
  }

  /// Rejects iteration counts outside `[1, maxIterations]`.
  int enforceIterations(int requested, {String field = 'inputs.maxIterations'}) {
    if (requested < 1 || requested > maxIterations) {
      throw ToolValidationException(
        code: ToolErrorCodes.invalidBounds,
        field: field,
        message:
            'Requested $requested iterations; allowed range is 1..$maxIterations.',
      );
    }
    return requested;
  }

  /// Rejects asset counts outside `[1, maxAssets]`.
  int enforceAssets(int requested, {String field = 'inputs.tickers'}) {
    if (requested < 1 || requested > maxAssets) {
      throw ToolValidationException(
        code: ToolErrorCodes.invalidBounds,
        field: field,
        message:
            'Requested $requested assets; allowed range is 1..$maxAssets.',
      );
    }
    return requested;
  }
}
