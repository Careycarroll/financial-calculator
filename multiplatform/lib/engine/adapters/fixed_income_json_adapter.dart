import '../../models/tool_io_envelope.dart';
import '../../services/engine_result_cache.dart';
import '../../services/numeric_watchdog.dart';
import '../fixed_income_engine.dart';

/// Shared bounded LRU cache (max 16 entries) for deterministic fixed income runs.
final EngineResultCache<ToolIoEnvelope> fixedIncomeEnvelopeCache =
    EngineResultCache<ToolIoEnvelope>(maxEntries: 16);

T _parseEnumByName<T extends Enum>(
  List<T> values,
  String? raw,
  T fallback,
  String field,
  List<ToolWarning> warnings,
) {
  if (raw == null || raw.isEmpty) return fallback;
  return values.firstWhere(
    (v) => v.name == raw,
    orElse: () {
      warnings.add(
        ToolWarning(
          code: 'unknown_enum_fallback',
          message: 'Unknown $field "$raw"; falling back to ${fallback.name}.',
          field: field,
        ),
      );
      return fallback;
    },
  );
}

/// Executes [analyzeFixedIncomeBond] (and optional [solveYtmFromPrice]) from a
/// [ToolIoEnvelope] input payload. Rates use decimal form (e.g. `0.045`).
ToolIoEnvelope runFixedIncomeFromEnvelope(ToolIoEnvelope envelope) {
  if (envelope.tool != 'fixed_income') {
    throw FormatException(
      'Expected tool "fixed_income", got "${envelope.tool}".',
    );
  }
  final inp = envelope.inputs;
  final cacheKey = ToolIoEnvelope.computeRunId(
    schemaVersion: envelope.schemaVersion,
    engineVersion: envelope.engineVersion,
    tool: 'fixed_income',
    inputs: inp,
    dataSnapshotId: envelope.dataSnapshotId,
  );

  return fixedIncomeEnvelopeCache.getOrCompute(cacheKey, () {
    final warnings = <ToolWarning>[];
    final faceValue = (inp['faceValue'] as num?)?.toDouble() ?? 1000.0;
    if (faceValue <= 0) {
      throw const FormatException('inputs.faceValue must be positive.');
    }
    final couponRate = (inp['couponRate'] as num?)?.toDouble() ?? 0.045;
    final maturityYears =
        ((inp['maturityYears'] as num?)?.toDouble() ?? 10.0).clamp(0.5, 50.0);
    final frequency = _parseEnumByName(
      CouponFrequency.values,
      inp['frequency'] as String?,
      CouponFrequency.semiAnnual,
      'frequency',
      warnings,
    );
    final curvePreset = _parseEnumByName(
      YieldCurvePreset.values,
      inp['curvePreset'] as String?,
      YieldCurvePreset.normal,
      'curvePreset',
      warnings,
    );
    final taxTreatment = _parseEnumByName(
      BondTaxTreatment.values,
      inp['taxTreatment'] as String?,
      BondTaxTreatment.treasury,
      'taxTreatment',
      warnings,
    );
    final ladderPreset = _parseEnumByName(
      LadderPreset.values,
      inp['ladderPreset'] as String?,
      LadderPreset.single,
      'ladderPreset',
      warnings,
    );

    final targetPrice = (inp['targetPrice'] as num?)?.toDouble();
    final ytm = targetPrice != null && targetPrice > 0
        ? solveYtmFromPrice(
            targetPrice: targetPrice,
            faceValue: faceValue,
            couponRate: couponRate,
            maturityYears: maturityYears,
            frequency: frequency.periodsPerYear,
          )
        : (inp['ytm'] as num?)?.toDouble() ?? 0.048;

    final res = analyzeFixedIncomeBond(
      faceValue: faceValue,
      couponRate: couponRate,
      ytm: ytm,
      maturityYears: maturityYears,
      inflationRate: (inp['inflationRate'] as num?)?.toDouble() ?? 0.025,
      taxTreatment: taxTreatment,
      fedTaxRate: (inp['fedTaxRate'] as num?)?.toDouble() ?? 0.24,
      stateTaxRate: (inp['stateTaxRate'] as num?)?.toDouble() ?? 0.05,
      holdingYears: (inp['holdingYears'] as num?)?.toDouble() ?? 5.0,
      reinvestmentRate: (inp['reinvestmentRate'] as num?)?.toDouble() ?? 0.04,
      exitYield: (inp['exitYield'] as num?)?.toDouble() ?? 0.045,
      ladderPreset: ladderPreset,
      immunizationHorizonYears:
          (inp['immunizationHorizonYears'] as num?)?.toDouble() ?? 7.0,
      frequency: frequency,
      curvePreset: curvePreset,
    );

    final outEnv = ToolIoEnvelope.now(
      tool: 'fixed_income',
      dataSnapshotId: envelope.dataSnapshotId,
      inputs: inp,
      outputs: {
        'price': res.price,
        'ytm': res.ytm,
        'realYtm': res.realYtm,
        'macaulayDuration': res.macaulayDuration,
        'modifiedDuration': res.modifiedDuration,
        'dv01': res.dv01,
        'convexity': res.convexity,
        'totalCoupons': res.totalCoupons,
        'totalNominalProceeds': res.totalNominalProceeds,
        'totalRealProceeds': res.totalRealProceeds,
        if (res.taxSummary != null)
          'taxSummary': {
            'benchmarkTreasuryYield': res.taxSummary!.benchmarkTreasuryYield,
            'creditSpreadBps': res.taxSummary!.creditSpreadBps,
            'effectiveTaxRate': res.taxSummary!.effectiveTaxRate,
            'afterTaxYield': res.taxSummary!.afterTaxYield,
            'corpEquivalentYield': res.taxSummary!.corpEquivalentYield,
          },
        if (res.horizonResult != null)
          'horizonResult': {
            'holdingYears': res.horizonResult!.holdingYears,
            'couponIncome': res.horizonResult!.couponIncome,
            'reinvestmentIncome': res.horizonResult!.reinvestmentIncome,
            'exitPrice': res.horizonResult!.exitPrice,
            'capitalGain': res.horizonResult!.capitalGain,
            'totalDollarReturn': res.horizonResult!.totalDollarReturn,
            'annualizedReturn': res.horizonResult!.annualizedReturn,
          },
        if (res.ladderSummary != null)
          'ladderSummary': {
            'label': res.ladderSummary!.label,
            'weightedYtm': res.ladderSummary!.weightedYtm,
            'weightedModDuration': res.ladderSummary!.weightedModDuration,
            'weightedConvexity': res.ladderSummary!.weightedConvexity,
            'totalDv01': res.ladderSummary!.totalDv01,
            'durationGap': res.ladderSummary!.durationGap,
          },
        'yieldShocks': [
          for (final s in res.yieldShocks)
            {
              'shiftBps': s.shiftBps,
              'exactPrice': s.exactPrice,
              'approxPrice': s.approxPrice,
              'exactChangePct': s.exactChangePct,
              'approxChangePct': s.approxChangePct,
            },
        ],
        'curveScenarios': [
          for (final c in res.curveScenarios)
            {
              'name': c.name,
              'priceChangePct': c.priceChangePct,
              'dollarPnl': c.dollarPnl,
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
