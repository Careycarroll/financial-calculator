import '../../models/tool_io_envelope.dart';
import '../../services/engine_result_cache.dart';
import '../../services/numeric_watchdog.dart';
import '../tax_location_engine.dart';

/// Shared bounded LRU cache (max 16 entries) for asset location optimization.
final EngineResultCache<ToolIoEnvelope> taxLocationEnvelopeCache =
    EngineResultCache<ToolIoEnvelope>(maxEntries: 16);

/// Executes [AssetLocationOptimizer.optimize] from a [ToolIoEnvelope] payload.
ToolIoEnvelope runTaxLocationFromEnvelope(ToolIoEnvelope envelope) {
  if (envelope.tool != 'tax_location') {
    throw FormatException(
      'Expected tool "tax_location", got "${envelope.tool}".',
    );
  }
  final inp = envelope.inputs;
  final cacheKey = ToolIoEnvelope.computeRunId(
    schemaVersion: envelope.schemaVersion,
    engineVersion: envelope.engineVersion,
    tool: 'tax_location',
    inputs: inp,
    dataSnapshotId: envelope.dataSnapshotId,
  );

  return taxLocationEnvelopeCache.getOrCompute(cacheKey, () {
    final buckets = AccountBuckets(
      rothDollars: (inp['rothDollars'] as num?)?.toDouble() ?? 100000.0,
      traditionalDollars:
          (inp['traditionalDollars'] as num?)?.toDouble() ?? 300000.0,
      taxableDollars: (inp['taxableDollars'] as num?)?.toDouble() ?? 200000.0,
    );
    final tax = TaxProfile(
      fedOrdinaryPct: (inp['fedOrdinaryPct'] as num?)?.toDouble() ?? 24.0,
      fedLtcgPct: (inp['fedLtcgPct'] as num?)?.toDouble() ?? 15.0,
      stateTaxPct: (inp['stateTaxPct'] as num?)?.toDouble() ?? 5.0,
      retirementOrdinaryPct:
          (inp['retirementOrdinaryPct'] as num?)?.toDouble() ?? 15.0,
      includeNiit: (inp['includeNiit'] as bool?) ?? false,
    );
    final horizonYears = ((inp['horizonYears'] as num?)?.toInt() ?? 25).clamp(1, 80);

    final rawCandidates = inp['candidates'];
    final candidates = rawCandidates is List && rawCandidates.isNotEmpty
        ? [
            for (var i = 0; i < rawCandidates.length; i++)
              () {
                final m = Map<String, dynamic>.from(rawCandidates[i] as Map);
                return AssetLocationCandidate(
                  id: (m['id'] as String?) ?? 'asset_$i',
                  label: (m['label'] as String?) ?? 'Asset $i',
                  targetDollars: (m['targetDollars'] as num?)?.toDouble() ?? 0.0,
                  expectedReturnPct:
                      (m['expectedReturnPct'] as num?)?.toDouble() ?? 7.0,
                  dividendYieldPct:
                      (m['dividendYieldPct'] as num?)?.toDouble() ?? 2.0,
                  turnoverPct: (m['turnoverPct'] as num?)?.toDouble() ?? 5.0,
                  isQualifiedDividend:
                      (m['isQualifiedDividend'] as bool?) ?? true,
                  isTaxExemptMuni: (m['isTaxExemptMuni'] as bool?) ?? false,
                );
              }(),
          ]
        : AssetLocationReport.defaultCandidates(buckets.total);

    final report = AssetLocationOptimizer.optimize(
      buckets: buckets,
      candidates: candidates,
      tax: tax,
      horizonYears: horizonYears,
    );

    final outEnv = ToolIoEnvelope.now(
      tool: 'tax_location',
      dataSnapshotId: envelope.dataSnapshotId,
      inputs: inp,
      outputs: {
        'horizonYears': report.horizonYears,
        'optimalAfterTaxTotal': report.optimalAfterTaxTotal,
        'naiveAfterTaxTotal': report.naiveAfterTaxTotal,
        'dollarAdvantage': report.dollarAdvantage,
        'bpsPerYearAdvantage': report.bpsPerYearAdvantage,
        'placements': [
          for (final pl in report.placements)
            {
              'id': pl.asset.id,
              'label': pl.asset.label,
              'primaryBucket': pl.primaryBucket,
              'rothDollars': pl.rothDollars,
              'traditionalDollars': pl.traditionalDollars,
              'taxableDollars': pl.taxableDollars,
              'annualDragBps': pl.annualDragBps,
            },
        ],
      },
    );
    NumericWatchdog.scanOutputs(
      tool: outEnv.tool,
      runId: outEnv.runId,
      outputs: outEnv.outputs,
    );
    return outEnv;
  });
}
