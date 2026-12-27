import '../../models/tool_io_envelope.dart';
import '../../services/engine_result_cache.dart';
import '../../services/numeric_watchdog.dart';
import '../retirement_fire_engine.dart';

/// Shared bounded LRU cache (max 16 entries) for deterministic FIRE/drawdown runs.
final EngineResultCache<ToolIoEnvelope> retirementFireEnvelopeCache =
    EngineResultCache<ToolIoEnvelope>(maxEntries: 16);

/// Executes [computeFirePlan], [computeDrawdownEngine], and optional
/// [computeLifetimeTrajectory] from a [ToolIoEnvelope] input payload.
/// Percentage fields match the underlying engine (`*Pct`).
ToolIoEnvelope runRetirementFireFromEnvelope(ToolIoEnvelope envelope) {
  if (envelope.tool != 'retirement_fire') {
    throw FormatException(
      'Expected tool "retirement_fire", got "${envelope.tool}".',
    );
  }
  final inp = envelope.inputs;
  final cacheKey = ToolIoEnvelope.computeRunId(
    schemaVersion: envelope.schemaVersion,
    engineVersion: envelope.engineVersion,
    tool: 'retirement_fire',
    inputs: inp,
    dataSnapshotId: envelope.dataSnapshotId,
  );

  return retirementFireEnvelopeCache.getOrCompute(cacheKey, () {
    final warnings = <ToolWarning>[];
    final currentAge = ((inp['currentAge'] as num?)?.toInt() ?? 35).clamp(18, 95);
    final retirementAge =
        ((inp['retirementAge'] as num?)?.toInt() ?? 60).clamp(currentAge + 1, 100);
    final lifeExpectancy =
        ((inp['lifeExpectancy'] as num?)?.toInt() ?? 90).clamp(retirementAge + 1, 115);
    final annualIncome = (inp['annualIncome'] as num?)?.toDouble() ?? 150000.0;
    final annualExpenses = (inp['annualExpenses'] as num?)?.toDouble() ?? 60000.0;
    final currentSavings = (inp['currentSavings'] as num?)?.toDouble() ?? 200000.0;
    final monthlyContribution =
        (inp['monthlyContribution'] as num?)?.toDouble() ?? 2500.0;
    final expectedNominalReturnPct =
        (inp['expectedNominalReturnPct'] as num?)?.toDouble() ?? 8.0;
    final inflationPct = (inp['inflationPct'] as num?)?.toDouble() ?? 2.5;
    final swrPct = ((inp['swrPct'] as num?)?.toDouble() ?? 4.0).clamp(1.0, 12.0);
    final annualVolPct = (inp['annualVolPct'] as num?)?.toDouble() ?? 14.0;
    final fatTails = (inp['fatTails'] as bool?) ?? false;
    final rawSims = (inp['simulations'] as num?)?.toInt() ?? 800;
    final simulations = rawSims.clamp(50, 10000);
    if (rawSims != simulations) {
      warnings.add(
        ToolWarning(
          code: 'simulations_clamped',
          message: 'simulations clamped from $rawSims to $simulations.',
          field: 'simulations',
        ),
      );
    }
    final horizonYears =
        ((inp['horizonYears'] as num?)?.toInt() ?? (lifeExpectancy - retirementAge))
            .clamp(5, 60);
    final guardrailBandPct =
        (inp['guardrailBandPct'] as num?)?.toDouble() ?? 20.0;
    final socialSecurityAnnual =
        (inp['socialSecurityAnnual'] as num?)?.toDouble() ?? 24000.0;
    final ssStartAge =
        ((inp['ssStartAge'] as num?)?.toInt() ?? 67).clamp(62, 75);
    final ssStartOffset = (ssStartAge - retirementAge).clamp(0, horizonYears);
    final realReturnPct =
        (((1.0 + expectedNominalReturnPct / 100.0) / (1.0 + inflationPct / 100.0)) -
                1.0) *
            100.0;

    final fire = computeFirePlan(
      currentAge: currentAge,
      retirementAge: retirementAge,
      annualIncome: annualIncome,
      annualExpenses: annualExpenses,
      currentSavings: currentSavings,
      monthlyContribution: monthlyContribution,
      expectedNominalReturnPct: expectedNominalReturnPct,
      inflationPct: inflationPct,
      swrPct: swrPct,
      annualVolPct: annualVolPct,
      fatTails: fatTails,
      simulations: simulations,
    );

    final drawdownInitial =
        (inp['drawdownInitialBalance'] as num?)?.toDouble() ?? fire.regularFireTarget;
    final drawdown = computeDrawdownEngine(
      initialBalance: drawdownInitial,
      annualWithdrawal: annualExpenses,
      horizonYears: horizonYears,
      expectedRealReturnPct: realReturnPct,
      guardrailBandPct: guardrailBandPct,
      socialSecurityAnnual: socialSecurityAnnual,
      socialSecurityStartYear: ssStartOffset,
      annualVolPct: annualVolPct,
      fatTails: fatTails,
      simulations: simulations,
    );

    final includeLifetime = (inp['includeLifetime'] as bool?) ?? true;
    final lifetime = includeLifetime
        ? computeLifetimeTrajectory(
            currentAge: currentAge,
            retirementAge: retirementAge,
            lifeExpectancy: lifeExpectancy,
            currentSavings: currentSavings,
            monthlyContribution: monthlyContribution,
            annualExpenses: annualExpenses,
            expectedNominalReturnPct: expectedNominalReturnPct,
            inflationPct: inflationPct,
            socialSecurityAnnual: socialSecurityAnnual,
            ssStartAge: ssStartAge,
            guardrailBandPct: guardrailBandPct,
            annualVolPct: annualVolPct,
            fatTails: fatTails,
            simulations: simulations.clamp(50, 2000),
          )
        : null;

    final outEnv = ToolIoEnvelope.now(
      tool: 'retirement_fire',
      dataSnapshotId: envelope.dataSnapshotId,
      inputs: inp,
      outputs: {
        'savingsRatePct': fire.savingsRatePct,
        'leanFireTarget': fire.leanFireTarget,
        'regularFireTarget': fire.regularFireTarget,
        'fatFireTarget': fire.fatFireTarget,
        'coastFireTarget': fire.coastFireTarget,
        'coastFireReached': fire.coastFireReached,
        'yearsToFi': fire.yearsToFi,
        'fiAge': fire.fiAge,
        'probReachFiByTargetAgePct': fire.probReachFiByTargetAgePct,
        if (fire.crossoverYear != null) 'crossoverYear': fire.crossoverYear,
        'drawdown': {
          'initialBalance': drawdownInitial,
          'baseSurvivalPct': drawdown.baseSurvivalPct,
          'guardrailSurvivalPct': drawdown.guardrailSurvivalPct,
          'solvedMaxSwr95Pct': drawdown.solvedMaxSwr95Pct,
          'solvedMaxSwr90Pct': drawdown.solvedMaxSwr90Pct,
          'baseDepletionYear': drawdown.baseDepletionYear,
          'guardrailDepletionYear': drawdown.guardrailDepletionYear,
          'crashDepletionYear': drawdown.crashDepletionYear,
          'baseEndingWealth': drawdown.baseEndingWealth,
          'guardrailEndingWealth': drawdown.guardrailEndingWealth,
        },
        if (lifetime != null)
          'lifetime': {
            'retirementIndex': lifetime.retirementIndex,
            'peakWealthP50': lifetime.peakWealthP50,
            'peakAge': lifetime.peakAge,
            'endingWealthP50': lifetime.endingWealthP50,
            'endingGuardrailP50': lifetime.endingGuardrailP50,
          },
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
