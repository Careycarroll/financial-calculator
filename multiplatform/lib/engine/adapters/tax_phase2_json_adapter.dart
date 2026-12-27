import '../../models/tool_io_envelope.dart';
import '../../services/engine_result_cache.dart';
import '../../services/numeric_watchdog.dart';
import '../tax_phase2_engine.dart';

/// Shared bounded LRU cache (max 16 entries) for Roth conversion & TLH runs.
final EngineResultCache<ToolIoEnvelope> taxPhase2EnvelopeCache =
    EngineResultCache<ToolIoEnvelope>(maxEntries: 16);

/// Executes [RothConversionPlanner.simulate] and/or
/// [TaxLossHarvestingSimulator.simulate] from a [ToolIoEnvelope] payload.
ToolIoEnvelope runTaxPhase2FromEnvelope(ToolIoEnvelope envelope) {
  if (envelope.tool != 'tax_phase2') {
    throw FormatException(
      'Expected tool "tax_phase2", got "${envelope.tool}".',
    );
  }
  final inp = envelope.inputs;
  final cacheKey = ToolIoEnvelope.computeRunId(
    schemaVersion: envelope.schemaVersion,
    engineVersion: envelope.engineVersion,
    tool: 'tax_phase2',
    inputs: inp,
    dataSnapshotId: envelope.dataSnapshotId,
  );

  return taxPhase2EnvelopeCache.getOrCompute(cacheKey, () {
    final warnings = <ToolWarning>[];
    final mode = (inp['mode'] as String?) ?? 'both';
    final runRoth = mode == 'both' || mode == 'rothConversion';
    final runTlh = mode == 'both' || mode == 'tlh';
    if (!runRoth && !runTlh) {
      warnings.add(
        ToolWarning(
          code: 'unknown_mode_fallback',
          message: 'Unknown mode "$mode"; running both rothConversion and tlh.',
          field: 'mode',
        ),
      );
    }
    final effRoth = runRoth || (!runRoth && !runTlh);
    final effTlh = runTlh || (!runRoth && !runTlh);

    final outputs = <String, dynamic>{'mode': mode};
    final stateTaxPct = (inp['stateTaxPct'] as num?)?.toDouble() ?? 5.0;

    if (effRoth) {
      final roth = RothConversionPlanner.simulate(
        startingTraditional:
            (inp['startingTraditional'] as num?)?.toDouble() ?? 600000.0,
        startingRoth: (inp['startingRoth'] as num?)?.toDouble() ?? 100000.0,
        annualConversionDollars:
            (inp['annualConversionDollars'] as num?)?.toDouble() ?? 50000.0,
        gapYears: ((inp['gapYears'] as num?)?.toInt() ?? 6).clamp(0, 40),
        expectedReturnPct:
            (inp['expectedReturnPct'] as num?)?.toDouble() ?? 6.5,
        conversionFedRatePct:
            (inp['conversionFedRatePct'] as num?)?.toDouble() ?? 12.0,
        futureRmdFedRatePct:
            (inp['futureRmdFedRatePct'] as num?)?.toDouble() ?? 24.0,
        stateTaxPct: stateTaxPct,
      );
      outputs['rothConversion'] = {
        'totalConverted': roth.totalConverted,
        'totalTaxWithLadder': roth.totalTaxWithLadder,
        'totalTaxWithoutLadder': roth.totalTaxWithoutLadder,
        'lifetimeTaxSaved': roth.lifetimeTaxSaved,
        'endingSpendableWithLadder': roth.endingSpendableWithLadder,
        'endingSpendableWithoutLadder': roth.endingSpendableWithoutLadder,
        'schedule': [
          for (final r in roth.schedule)
            {
              'year': r.year,
              'startTraditional': r.startTraditional,
              'converted': r.converted,
              'taxPaid': r.taxPaid,
              'endTraditional': r.endTraditional,
              'endRoth': r.endRoth,
            },
        ],
      };
    }

    if (effTlh) {
      final tlh = TaxLossHarvestingSimulator.simulate(
        taxableBalance: (inp['taxableBalance'] as num?)?.toDouble() ?? 250000.0,
        expectedReturnPct:
            (inp['expectedReturnPct'] as num?)?.toDouble() ?? 6.5,
        annualHarvestPct: (inp['annualHarvestPct'] as num?)?.toDouble() ?? 2.0,
        annualRealizedGains:
            (inp['annualRealizedGains'] as num?)?.toDouble() ?? 5000.0,
        fedOrdinaryPct: (inp['fedOrdinaryPct'] as num?)?.toDouble() ?? 24.0,
        fedLtcgPct: (inp['fedLtcgPct'] as num?)?.toDouble() ?? 15.0,
        stateTaxPct: stateTaxPct,
        horizonYears: ((inp['horizonYears'] as num?)?.toInt() ?? 15).clamp(0, 60),
      );
      outputs['tlh'] = {
        'totalLossesHarvested': tlh.totalLossesHarvested,
        'totalTaxSaved': tlh.totalTaxSaved,
        'endingCarryforward': tlh.endingCarryforward,
        'annualizedAlphaBps': tlh.annualizedAlphaBps,
        'washSaleNote': tlh.washSaleNote,
      };
    }

    final outEnv = ToolIoEnvelope.now(
      tool: 'tax_phase2',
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
