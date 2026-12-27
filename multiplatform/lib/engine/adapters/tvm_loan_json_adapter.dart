import '../../models/tool_io_envelope.dart';
import '../../services/engine_result_cache.dart';
import '../../services/numeric_watchdog.dart';
import '../tvm_loan_engine.dart';

/// Shared bounded LRU cache (max 16 entries) for TVM / NPV / Loan runs.
final EngineResultCache<ToolIoEnvelope> tvmLoanEnvelopeCache =
    EngineResultCache<ToolIoEnvelope>(maxEntries: 16);

/// Executes [computeTvm], [computeNpvIrr], and/or [computeLoanAmortization]
/// from a [ToolIoEnvelope] input payload.
ToolIoEnvelope runTvmLoanFromEnvelope(ToolIoEnvelope envelope) {
  if (envelope.tool != 'tvm_loan') {
    throw FormatException(
      'Expected tool "tvm_loan", got "${envelope.tool}".',
    );
  }
  final inp = envelope.inputs;
  final cacheKey = ToolIoEnvelope.computeRunId(
    schemaVersion: envelope.schemaVersion,
    engineVersion: envelope.engineVersion,
    tool: 'tvm_loan',
    inputs: inp,
    dataSnapshotId: envelope.dataSnapshotId,
  );

  return tvmLoanEnvelopeCache.getOrCompute(cacheKey, () {
    final warnings = <ToolWarning>[];
    final mode = (inp['mode'] as String?) ?? 'all';
    final runAll = mode == 'all';
    final runTvm = runAll || mode == 'tvm';
    final runNpv = runAll || mode == 'npvIrr';
    final runLoan = runAll || mode == 'loan';
    if (!runTvm && !runNpv && !runLoan) {
      warnings.add(
        ToolWarning(
          code: 'unknown_mode_fallback',
          message: 'Unknown mode "$mode"; running all calculators.',
          field: 'mode',
        ),
      );
    }
    final effTvm = runTvm || (!runTvm && !runNpv && !runLoan);
    final effNpv = runNpv || (!runTvm && !runNpv && !runLoan);
    final effLoan = runLoan || (!runTvm && !runNpv && !runLoan);

    final outputs = <String, dynamic>{'mode': mode};
    if (effTvm) {
      final tvm = computeTvm(
        futureTarget: (inp['futureTarget'] as num?)?.toDouble() ?? 100000.0,
        annualPayment: (inp['annualPayment'] as num?)?.toDouble() ?? 5000.0,
        discountRatePct: (inp['discountRatePct'] as num?)?.toDouble() ?? 6.0,
        years: ((inp['years'] as num?)?.toInt() ?? 10).clamp(1, 100),
      );
      outputs['tvm'] = {
        'presentValue': tvm.presentValue,
        'futureValue': tvm.futureValue,
        'pvOfLumpSum': tvm.pvOfLumpSum,
        'pvOfAnnuity': tvm.pvOfAnnuity,
      };
    }

    if (effNpv) {
      final rawFlows = inp['cashFlows'];
      final cashFlows = rawFlows is List && rawFlows.isNotEmpty
          ? [for (final v in rawFlows) (v as num).toDouble()]
          : const [-100000.0, 28000.0, 32000.0, 35000.0, 40000.0];
      final npv = computeNpvIrr(
        cashFlows: cashFlows,
        discountRatePct: (inp['discountRatePct'] as num?)?.toDouble() ?? 6.0,
      );
      outputs['npvIrr'] = {
        'npv': npv.npv,
        if (npv.irrPct != null) 'irrPct': npv.irrPct,
        'mirrPct': npv.mirrPct,
        'profitabilityIndex': npv.profitabilityIndex,
        if (npv.paybackYears != null) 'paybackYears': npv.paybackYears,
      };
    }

    if (effLoan) {
      final principal = (inp['principal'] as num?)?.toDouble() ?? 400000.0;
      if (principal <= 0) {
        throw const FormatException('inputs.principal must be positive.');
      }
      final loan = computeLoanAmortization(
        principal: principal,
        annualRatePct: (inp['annualRatePct'] as num?)?.toDouble() ?? 6.5,
        termYears: ((inp['termYears'] as num?)?.toInt() ?? 30).clamp(1, 50),
        extraMonthly: (inp['extraMonthly'] as num?)?.toDouble() ?? 0.0,
        refiRatePct: (inp['refiRatePct'] as num?)?.toDouble() ?? 5.0,
        refiClosingCosts:
            (inp['refiClosingCosts'] as num?)?.toDouble() ?? 4000.0,
      );
      outputs['loan'] = {
        'monthlyPayment': loan.monthlyPayment,
        'totalInterestStandard': loan.totalInterestStandard,
        'totalInterestAccelerated': loan.totalInterestAccelerated,
        'interestSaved': loan.interestSaved,
        'standardMonths': loan.standardMonths,
        'acceleratedMonths': loan.acceleratedMonths,
        'refiMonthlyPayment': loan.refiMonthlyPayment,
        'refiMonthlySavings': loan.refiMonthlySavings,
        if (loan.refiBreakEvenMonths != null)
          'refiBreakEvenMonths': loan.refiBreakEvenMonths,
      };
    }

    final outEnv = ToolIoEnvelope.now(
      tool: 'tvm_loan',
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
