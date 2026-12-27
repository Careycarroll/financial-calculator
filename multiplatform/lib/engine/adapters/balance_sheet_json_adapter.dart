import '../../models/tool_io_envelope.dart';
import '../../services/engine_result_cache.dart';
import '../../services/numeric_watchdog.dart';
import '../balance_sheet_engine.dart';

/// Shared bounded LRU cache (max 16 entries) for personal balance sheet runs.
final EngineResultCache<ToolIoEnvelope> balanceSheetEnvelopeCache =
    EngineResultCache<ToolIoEnvelope>(maxEntries: 16);

/// Executes [evaluateBalanceSheet] from a [ToolIoEnvelope] payload.
ToolIoEnvelope runBalanceSheetFromEnvelope(ToolIoEnvelope envelope) {
  if (envelope.tool != 'balance_sheet') {
    throw FormatException(
      'Expected tool "balance_sheet", got "${envelope.tool}".',
    );
  }
  final inp = envelope.inputs;
  final cacheKey = ToolIoEnvelope.computeRunId(
    schemaVersion: envelope.schemaVersion,
    engineVersion: envelope.engineVersion,
    tool: 'balance_sheet',
    inputs: inp,
    dataSnapshotId: envelope.dataSnapshotId,
  );

  return balanceSheetEnvelopeCache.getOrCompute(cacheKey, () {
    final parsed = inp.isEmpty
        ? BalanceSheetInput.defaults()
        : BalanceSheetInput.fromJson(inp);
    final result = evaluateBalanceSheet(parsed);

    final outEnv = ToolIoEnvelope.now(
      tool: 'balance_sheet',
      dataSnapshotId: envelope.dataSnapshotId,
      inputs: inp,
      outputs: result.toJson(),
    );
    NumericWatchdog.scanOutputs(
      tool: outEnv.tool,
      runId: outEnv.runId,
      outputs: outEnv.outputs,
    );
    return outEnv;
  });
}
