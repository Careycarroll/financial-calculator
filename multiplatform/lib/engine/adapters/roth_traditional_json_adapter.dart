import '../../models/tool_io_envelope.dart';
import '../../services/engine_result_cache.dart';
import '../../services/numeric_watchdog.dart';
import '../roth_traditional_engine.dart';

/// Shared bounded LRU cache (max 16 entries) for Roth vs. Traditional runs.
final EngineResultCache<ToolIoEnvelope> rothTraditionalEnvelopeCache =
    EngineResultCache<ToolIoEnvelope>(maxEntries: 16);

/// Executes [computeRothVsTraditional] (and optional [estimateMarginalTaxRate])
/// from a [ToolIoEnvelope] input payload. Percentage fields match engine names.
ToolIoEnvelope runRothTraditionalFromEnvelope(ToolIoEnvelope envelope) {
  if (envelope.tool != 'roth_traditional') {
    throw FormatException(
      'Expected tool "roth_traditional", got "${envelope.tool}".',
    );
  }
  final inp = envelope.inputs;
  final cacheKey = ToolIoEnvelope.computeRunId(
    schemaVersion: envelope.schemaVersion,
    engineVersion: envelope.engineVersion,
    tool: 'roth_traditional',
    inputs: inp,
    dataSnapshotId: envelope.dataSnapshotId,
  );

  return rothTraditionalEnvelopeCache.getOrCompute(cacheKey, () {
    final warnings = <ToolWarning>[];
    final yearsToRetirement =
        ((inp['yearsToRetirement'] as num?)?.toInt() ?? 25).clamp(1, 80);
    final annualContribution =
        (inp['annualContribution'] as num?)?.toDouble() ?? 15000.0;
    if (annualContribution < 0) {
      throw const FormatException('inputs.annualContribution must be >= 0.');
    }
    final stateTaxPct = (inp['stateTaxPct'] as num?)?.toDouble() ?? 5.0;
    final grossIncome = (inp['grossIncome'] as num?)?.toDouble();

    TaxEstimateResult? taxEstimate;
    if (grossIncome != null && grossIncome >= 0) {
      final rawStatus =
          (inp['filingStatus'] as String?) ?? FilingStatus.single.name;
      final status = FilingStatus.values.firstWhere(
        (s) => s.name == rawStatus,
        orElse: () {
          warnings.add(
            ToolWarning(
              code: 'unknown_filing_status_fallback',
              message: 'Unknown filingStatus "$rawStatus"; falling back to single.',
              field: 'filingStatus',
            ),
          );
          return FilingStatus.single;
        },
      );
      taxEstimate = estimateMarginalTaxRate(
        grossIncome: grossIncome,
        status: status,
        stateTaxPct: stateTaxPct,
      );
    }

    final currentMarginalTaxPct =
        (inp['currentMarginalTaxPct'] as num?)?.toDouble() ??
            taxEstimate?.totalMarginalPct ??
            29.0;
    final retirementEffectiveTaxPct =
        (inp['retirementEffectiveTaxPct'] as num?)?.toDouble() ?? 18.0;
    final expectedNominalReturnPct =
        (inp['expectedNominalReturnPct'] as num?)?.toDouble() ?? 7.5;
    final inflationPct = (inp['inflationPct'] as num?)?.toDouble() ?? 2.5;
    final sideAccountCapGainsTaxPct =
        (inp['sideAccountCapGainsTaxPct'] as num?)?.toDouble() ?? 15.0;
    final investTaxSavings = (inp['investTaxSavings'] as bool?) ?? true;

    final res = computeRothVsTraditional(
      yearsToRetirement: yearsToRetirement,
      annualContribution: annualContribution,
      currentMarginalTaxPct: currentMarginalTaxPct,
      retirementEffectiveTaxPct: retirementEffectiveTaxPct,
      expectedNominalReturnPct: expectedNominalReturnPct,
      inflationPct: inflationPct,
      sideAccountCapGainsTaxPct: sideAccountCapGainsTaxPct,
      investTaxSavings: investTaxSavings,
    );

    final outEnv = ToolIoEnvelope.now(
      tool: 'roth_traditional',
      dataSnapshotId: envelope.dataSnapshotId,
      inputs: inp,
      outputs: {
        if (taxEstimate != null)
          'taxEstimate': {
            'taxableIncome': taxEstimate.taxableIncome,
            'federalMarginalPct': taxEstimate.federalMarginalPct,
            'federalEffectivePct': taxEstimate.federalEffectivePct,
            'totalMarginalPct': taxEstimate.totalMarginalPct,
          },
        'rothFinalAfterTax': res.rothFinalAfterTax,
        'tradWithSideFinalAfterTax': res.tradWithSideFinalAfterTax,
        'tradOnlyFinalAfterTax': res.tradOnlyFinalAfterTax,
        'annualTaxSavedToday': res.annualTaxSavedToday,
        'breakEvenRetirementTaxPct': res.breakEvenRetirementTaxPct,
        'winner': res.winner,
        'advantageDollars': res.advantageDollars,
        'sensitivityRows': [
          for (final r in res.sensitivityRows)
            {
              'retirementTaxPct': r.retirementTaxPct,
              'rothAfterTax': r.rothAfterTax,
              'tradWithSideAfterTax': r.tradWithSideAfterTax,
              'diffRothMinusTrad': r.diffRothMinusTrad,
              'winner': r.winner,
            },
        ],
      },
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
