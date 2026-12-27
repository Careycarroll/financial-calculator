import '../../models/tool_io_envelope.dart';
import '../../services/engine_result_cache.dart';
import '../../services/numeric_watchdog.dart';
import '../tips_ladder_engine.dart';

/// Shared bounded LRU cache (max 16 entries) for TIPS ladder builder runs.
final EngineResultCache<ToolIoEnvelope> tipsLadderEnvelopeCache =
    EngineResultCache<ToolIoEnvelope>(maxEntries: 16);

/// Executes [buildTipsLadder] from a [ToolIoEnvelope] payload.
ToolIoEnvelope runTipsLadderFromEnvelope(ToolIoEnvelope envelope) {
  if (envelope.tool != 'tips_ladder') {
    throw FormatException(
      'Expected tool "tips_ladder", got "${envelope.tool}".',
    );
  }
  final inp = envelope.inputs;
  final cacheKey = ToolIoEnvelope.computeRunId(
    schemaVersion: envelope.schemaVersion,
    engineVersion: envelope.engineVersion,
    tool: 'tips_ladder',
    inputs: inp,
    dataSnapshotId: envelope.dataSnapshotId,
  );

  return tipsLadderEnvelopeCache.getOrCompute(cacheKey, () {
    final rawOffsets = inp['annualOffsetByYear'];
    final offsetMap = <int, double>{};
    if (rawOffsets is Map) {
      rawOffsets.forEach((k, v) {
        final yr = int.tryParse(k.toString());
        final val = (v as num?)?.toDouble();
        if (yr != null && val != null && val.isFinite) offsetMap[yr] = val;
      });
    }

    final rawYields = inp['realYieldPctByYear'];
    final yieldMap = <int, double>{};
    if (rawYields is Map) {
      rawYields.forEach((k, v) {
        final yr = int.tryParse(k.toString());
        final val = (v as num?)?.toDouble();
        if (yr != null && val != null && val.isFinite) yieldMap[yr] = val;
      });
    }

    final result = buildTipsLadder(
      targetAnnualRealSpend:
          ((inp['targetAnnualRealSpend'] as num?)?.toDouble() ?? 60000.0)
              .clamp(0.0, 5000000.0),
      ladderYears: ((inp['ladderYears'] as num?)?.toInt() ?? 15).clamp(1, 40),
      startYear: (inp['startYear'] as num?)?.toInt() ?? 2026,
      startYearOffset: ((inp['startYearOffset'] as num?)?.toInt() ?? 1).clamp(1, 40),
      annualOffsetByYear: offsetMap,
      flatRealYieldPct:
          ((inp['flatRealYieldPct'] as num?)?.toDouble() ?? 2.0).clamp(-2.0, 10.0),
      realYieldPctByYear: yieldMap,
      couponRatePct:
          ((inp['couponRatePct'] as num?)?.toDouble() ?? 1.25).clamp(0.0, 8.0),
      expenseRatioBps:
          ((inp['expenseRatioBps'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 200.0),
      portfolioBalance: (inp['portfolioBalance'] as num?)?.toDouble(),
    );

    final outEnv = ToolIoEnvelope.now(
      tool: 'tips_ladder',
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
