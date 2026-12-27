import '../../models/tool_io_envelope.dart';
import '../../services/engine_result_cache.dart';
import '../../services/numeric_watchdog.dart';
import '../fx_decomposition_engine.dart';

/// Shared bounded LRU cache (max 16 entries) for FX decomposition runs.
final EngineResultCache<ToolIoEnvelope> fxDecompositionEnvelopeCache =
    EngineResultCache<ToolIoEnvelope>(maxEntries: 16);

/// Executes [decomposeFxReturns] from a [ToolIoEnvelope] payload.
ToolIoEnvelope runFxDecompositionFromEnvelope(ToolIoEnvelope envelope) {
  if (envelope.tool != 'fx_decomposition') {
    throw FormatException(
      'Expected tool "fx_decomposition", got "${envelope.tool}".',
    );
  }
  final inp = envelope.inputs;
  final cacheKey = ToolIoEnvelope.computeRunId(
    schemaVersion: envelope.schemaVersion,
    engineVersion: envelope.engineVersion,
    tool: 'fx_decomposition',
    inputs: inp,
    dataSnapshotId: envelope.dataSnapshotId,
  );

  return fxDecompositionEnvelopeCache.getOrCompute(cacheKey, () {
    final pairId = ((inp['fredPairId'] as String?) ?? 'DEXUSEU').toUpperCase();
    final preset = findFxPreset(pairId);
    final convention = switch (inp['convention'] as String?) {
      'foreignPerUsd' => FxQuoteConvention.foreignPerUsd,
      'usdPerForeign' => FxQuoteConvention.usdPerForeign,
      _ => preset?.convention ?? FxQuoteConvention.usdPerForeign,
    };

    final rawAsset = inp['assetReturns'];
    final assetReturns = <({String date, double ret})>[];
    if (rawAsset is List && rawAsset.isNotEmpty) {
      for (final item in rawAsset) {
        if (item is Map && item['date'] is String && item['ret'] is num) {
          assetReturns.add((
            date: item['date'] as String,
            ret: (item['ret'] as num).toDouble(),
          ));
        }
      }
    } else {
      assetReturns.addAll(const [
        (date: '2024-01', ret: 0.02),
        (date: '2024-02', ret: 0.03),
        (date: '2024-03', ret: -0.01),
        (date: '2024-04', ret: 0.015),
      ]);
    }

    final rawFx = inp['fxReturns'];
    final fxReturns = <({String date, double fxReturn})>[];
    if (rawFx is List && rawFx.isNotEmpty) {
      for (final item in rawFx) {
        if (item is Map && item['date'] is String && item['fxReturn'] is num) {
          fxReturns.add((
            date: item['date'] as String,
            fxReturn: (item['fxReturn'] as num).toDouble(),
          ));
        }
      }
    } else if (inp['fxSpotCsv'] is String) {
      final spot = parseFxSpotCsv(inp['fxSpotCsv'] as String);
      fxReturns.addAll(fxReturnsFromSpotSeries(spot, convention: convention));
    } else {
      fxReturns.addAll(const [
        (date: '2024-01', fxReturn: -0.015),
        (date: '2024-02', fxReturn: 0.005),
        (date: '2024-03', fxReturn: -0.008),
        (date: '2024-04', fxReturn: 0.012),
      ]);
    }

    final result = decomposeFxReturns(
      assetReturns: assetReturns,
      fxReturns: fxReturns,
      fredPairId: pairId,
      convention: convention,
      returnsAreUsd: (inp['returnsAreUsd'] as bool?) ?? true,
      hedgeRatio: ((inp['hedgeRatio'] as num?)?.toDouble() ?? 1.0).clamp(0.0, 1.0),
      domesticRatePct: (inp['domesticRatePct'] as num?)?.toDouble() ?? 4.5,
      foreignRatePct: (inp['foreignRatePct'] as num?)?.toDouble() ?? 2.5,
      periodsPerYear: ((inp['periodsPerYear'] as num?)?.toInt() ?? 12).clamp(1, 252),
    );

    final outEnv = ToolIoEnvelope.now(
      tool: 'fx_decomposition',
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
