import '../../models/tool_io_envelope.dart';
import '../../services/engine_result_cache.dart';
import '../../services/numeric_watchdog.dart';
import '../tax_loss_harvesting_engine.dart';

/// Shared bounded LRU cache (max 16 entries) for tax-loss harvesting runs.
final EngineResultCache<ToolIoEnvelope> taxLossHarvestingEnvelopeCache =
    EngineResultCache<ToolIoEnvelope>(maxEntries: 16);

/// Executes [analyzeTaxLossHarvesting] from a [ToolIoEnvelope] payload.
ToolIoEnvelope runTaxLossHarvestingFromEnvelope(ToolIoEnvelope envelope) {
  if (envelope.tool != 'tax_loss_harvesting') {
    throw FormatException(
      'Expected tool "tax_loss_harvesting", got "${envelope.tool}".',
    );
  }
  final inp = envelope.inputs;
  final cacheKey = ToolIoEnvelope.computeRunId(
    schemaVersion: envelope.schemaVersion,
    engineVersion: envelope.engineVersion,
    tool: 'tax_loss_harvesting',
    inputs: inp,
    dataSnapshotId: envelope.dataSnapshotId,
  );

  return taxLossHarvestingEnvelopeCache.getOrCompute(cacheKey, () {
    final rawLots = inp['lots'];
    final lots = <TaxLotEntry>[];
    if (rawLots is List) {
      for (final item in rawLots) {
        if (item is Map) {
          lots.add(TaxLotEntry.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }
    final effLots = lots.isEmpty ? defaultSampleTaxLots() : lots;

    final rawPurchases = inp['recentOrPlannedPurchases'];
    final purchases = <WashSaleActivity>[];
    if (rawPurchases is List) {
      for (final item in rawPurchases) {
        if (item is Map) {
          purchases.add(
            WashSaleActivity.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }

    final result = analyzeTaxLossHarvesting(
      lots: effLots,
      harvestDate: (inp['harvestDate'] as String?) ?? '2026-12-27',
      recentOrPlannedPurchases: purchases,
      minLossDollars: (inp['minLossDollars'] as num?)?.toDouble() ?? 500.0,
      minLossPct: (inp['minLossPct'] as num?)?.toDouble() ?? 3.0,
      shortTermTaxPct: (inp['shortTermTaxPct'] as num?)?.toDouble() ?? 32.0,
      longTermTaxPct: (inp['longTermTaxPct'] as num?)?.toDouble() ?? 15.0,
      stateTaxPct: (inp['stateTaxPct'] as num?)?.toDouble() ?? 5.0,
    );

    final outEnv = ToolIoEnvelope.now(
      tool: 'tax_loss_harvesting',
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
