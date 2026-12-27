import '../../models/tool_io_envelope.dart';
import '../../services/engine_result_cache.dart';
import '../../services/numeric_watchdog.dart';
import '../dynamic_withdrawal_engine.dart';
import '../social_security_engine.dart';

/// Shared bounded LRU cache (max 16 entries) for Social Security claiming runs.
final EngineResultCache<ToolIoEnvelope> socialSecurityEnvelopeCache =
    EngineResultCache<ToolIoEnvelope>(maxEntries: 16);

MortalityTable _parseMortality(String? raw) => switch (raw) {
      'male' => MortalityTable.male,
      'female' => MortalityTable.female,
      _ => MortalityTable.unisex,
    };

/// Executes [compareSocialSecurityStrategies] from a [ToolIoEnvelope] payload.
ToolIoEnvelope runSocialSecurityFromEnvelope(ToolIoEnvelope envelope) {
  if (envelope.tool != 'social_security') {
    throw FormatException(
      'Expected tool "social_security", got "${envelope.tool}".',
    );
  }
  final inp = envelope.inputs;
  final cacheKey = ToolIoEnvelope.computeRunId(
    schemaVersion: envelope.schemaVersion,
    engineVersion: envelope.engineVersion,
    tool: 'social_security',
    inputs: inp,
    dataSnapshotId: envelope.dataSnapshotId,
  );

  return socialSecurityEnvelopeCache.getOrCompute(cacheKey, () {
    final mode = (inp['mode'] as String?) ?? 'single';
    final primary = SocialSecurityPersonInput(
      currentAge: ((inp['primaryCurrentAge'] as num?)?.toInt() ?? 60).clamp(18, 95),
      monthlyPiaAtFra:
          ((inp['primaryMonthlyPia'] as num?)?.toDouble() ?? 3000.0).clamp(0.0, 20000.0),
      fraAge: ((inp['primaryFraAge'] as num?)?.toInt() ?? 67).clamp(65, 67),
      mortalityTable: _parseMortality(inp['primaryMortality'] as String?),
    );
    final spouse = mode == 'married'
        ? SocialSecurityPersonInput(
            currentAge:
                ((inp['spouseCurrentAge'] as num?)?.toInt() ?? 58).clamp(18, 95),
            monthlyPiaAtFra:
                ((inp['spouseMonthlyPia'] as num?)?.toDouble() ?? 1800.0)
                    .clamp(0.0, 20000.0),
            fraAge: ((inp['spouseFraAge'] as num?)?.toInt() ?? 67).clamp(65, 67),
            mortalityTable: _parseMortality(inp['spouseMortality'] as String?),
          )
        : null;

    final result = compareSocialSecurityStrategies(
      primary: primary,
      spouse: spouse,
      realDiscountRate:
          ((inp['realDiscountRatePct'] as num?)?.toDouble() ?? 2.0) / 100.0,
      horizonAge: ((inp['horizonAge'] as num?)?.toInt() ?? 90).clamp(65, 110),
      maxAge: ((inp['maxAge'] as num?)?.toInt() ?? 100).clamp(70, 110),
    );

    final outEnv = ToolIoEnvelope.now(
      tool: 'social_security',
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
