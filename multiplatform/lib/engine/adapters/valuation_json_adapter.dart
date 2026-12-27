import '../../models/tool_io_envelope.dart';
import '../../services/engine_result_cache.dart';
import '../../services/numeric_watchdog.dart';
import '../valuation_engine.dart';

/// Shared bounded LRU cache (max 16 entries) for DCF & 10-K valuation runs.
final EngineResultCache<ToolIoEnvelope> valuationEnvelopeCache =
    EngineResultCache<ToolIoEnvelope>(maxEntries: 16);

/// Executes [computeDcfValuation] and/or [computeTenKAnalysis] from a
/// [ToolIoEnvelope] input payload.
ToolIoEnvelope runValuationFromEnvelope(ToolIoEnvelope envelope) {
  if (envelope.tool != 'valuation') {
    throw FormatException(
      'Expected tool "valuation", got "${envelope.tool}".',
    );
  }
  final inp = envelope.inputs;
  final cacheKey = ToolIoEnvelope.computeRunId(
    schemaVersion: envelope.schemaVersion,
    engineVersion: envelope.engineVersion,
    tool: 'valuation',
    inputs: inp,
    dataSnapshotId: envelope.dataSnapshotId,
  );

  return valuationEnvelopeCache.getOrCompute(cacheKey, () {
    final warnings = <ToolWarning>[];
    final mode = (inp['mode'] as String?) ?? 'both';
    final runDcf = mode == 'both' || mode == 'dcf';
    final runTenK = mode == 'both' || mode == 'tenK';
    if (!runDcf && !runTenK) {
      warnings.add(
        ToolWarning(
          code: 'unknown_mode_fallback',
          message: 'Unknown mode "$mode"; running both dcf and tenK.',
          field: 'mode',
        ),
      );
    }
    final effDcf = runDcf || (!runDcf && !runTenK);
    final effTenK = runTenK || (!runDcf && !runTenK);

    final outputs = <String, dynamic>{'mode': mode};
    if (effDcf) {
      final sharePrice = (inp['sharePrice'] as num?)?.toDouble() ?? 150.0;
      if (sharePrice <= 0) {
        throw const FormatException('inputs.sharePrice must be positive.');
      }
      final dcf = computeDcfValuation(
        sharePrice: sharePrice,
        fcfPerShare: (inp['fcfPerShare'] as num?)?.toDouble() ?? 7.5,
        stage1GrowthPct: (inp['stage1GrowthPct'] as num?)?.toDouble() ?? 10.0,
        terminalGrowthPct:
            (inp['terminalGrowthPct'] as num?)?.toDouble() ?? 2.5,
        waccPct: (inp['waccPct'] as num?)?.toDouble() ?? 9.0,
        marginOfSafetyPct:
            (inp['marginOfSafetyPct'] as num?)?.toDouble() ?? 25.0,
        eps: (inp['eps'] as num?)?.toDouble() ?? 8.0,
        bookValuePerShare:
            (inp['bookValuePerShare'] as num?)?.toDouble() ?? 35.0,
        stage1Years: ((inp['stage1Years'] as num?)?.toInt() ?? 10).clamp(1, 30),
      );
      outputs['dcf'] = {
        'intrinsicValuePerShare': dcf.intrinsicValuePerShare,
        'marginOfSafetyPrice': dcf.marginOfSafetyPrice,
        'upsidePct': dcf.upsidePct,
        'pvStage1': dcf.pvStage1,
        'pvTerminal': dcf.pvTerminal,
        'grahamNumber': dcf.grahamNumber,
      };
    }

    if (effTenK) {
      final tenK = computeTenKAnalysis(
        revenue: (inp['revenue'] as num?)?.toDouble() ?? 1000.0,
        netIncome: (inp['netIncome'] as num?)?.toDouble() ?? 180.0,
        ebit: (inp['ebit'] as num?)?.toDouble() ?? 240.0,
        totalAssets: (inp['totalAssets'] as num?)?.toDouble() ?? 1200.0,
        totalLiabilities:
            (inp['totalLiabilities'] as num?)?.toDouble() ?? 500.0,
        currentAssets: (inp['currentAssets'] as num?)?.toDouble() ?? 450.0,
        currentLiabilities:
            (inp['currentLiabilities'] as num?)?.toDouble() ?? 200.0,
        retainedEarnings:
            (inp['retainedEarnings'] as num?)?.toDouble() ?? 400.0,
        marketCap: (inp['marketCap'] as num?)?.toDouble() ?? 2500.0,
      );
      outputs['tenK'] = {
        'netMarginPct': tenK.netMarginPct,
        'assetTurnover': tenK.assetTurnover,
        'equityMultiplier': tenK.equityMultiplier,
        'dupontRoePct': tenK.dupontRoePct,
        'roaPct': tenK.roaPct,
        'currentRatio': tenK.currentRatio,
        'debtToEquity': tenK.debtToEquity,
        'altmanZScore': tenK.altmanZScore,
        'altmanZone': tenK.altmanZone,
      };
    }

    final outEnv = ToolIoEnvelope.now(
      tool: 'valuation',
      dataSnapshotId: envelope.dataSnapshotId,
      inputs: inp,
      outputs: outputs,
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
