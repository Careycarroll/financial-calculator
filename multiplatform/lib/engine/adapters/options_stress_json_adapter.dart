import '../../models/tool_io_envelope.dart';
import '../../services/engine_result_cache.dart';
import '../../services/numeric_watchdog.dart';
import '../options_stress_engine.dart';

/// Shared bounded LRU cache (max 16 entries) for options & stress runs.
final EngineResultCache<ToolIoEnvelope> optionsStressEnvelopeCache =
    EngineResultCache<ToolIoEnvelope>(maxEntries: 16);

/// Executes [evaluateOptionStrategy] and optional [computeMarketStress] from a
/// [ToolIoEnvelope] payload. Percentage fields match engine names (`ivPct`,
/// `rfPct`, `equityWeightPct`, `annualRecoveryReturnPct`).
ToolIoEnvelope runOptionsStressFromEnvelope(ToolIoEnvelope envelope) {
  if (envelope.tool != 'options_stress') {
    throw FormatException(
      'Expected tool "options_stress", got "${envelope.tool}".',
    );
  }
  final inp = envelope.inputs;
  final cacheKey = ToolIoEnvelope.computeRunId(
    schemaVersion: envelope.schemaVersion,
    engineVersion: envelope.engineVersion,
    tool: 'options_stress',
    inputs: inp,
    dataSnapshotId: envelope.dataSnapshotId,
  );

  return optionsStressEnvelopeCache.getOrCompute(cacheKey, () {
    final warnings = <ToolWarning>[];
    final spot = (inp['spot'] as num?)?.toDouble() ?? 100.0;
    final strike = (inp['strike'] as num?)?.toDouble() ?? spot;
    if (spot <= 0 || strike <= 0) {
      throw const FormatException('inputs.spot and inputs.strike must be positive.');
    }
    final spreadWidth =
        ((inp['spreadWidth'] as num?)?.toDouble() ?? 5.0).clamp(0.5, spot * 0.8);
    final daysToExpiry =
        ((inp['daysToExpiry'] as num?)?.toDouble() ?? 30.0).clamp(1.0, 1825.0);
    final ivPct = (inp['ivPct'] as num?)?.toDouble() ?? 22.0;
    final rfPct = (inp['rfPct'] as num?)?.toDouble() ?? 4.5;

    final rawStrategy =
        (inp['strategy'] as String?) ?? OptionStrategy.bullCallSpread.name;
    final strategy = OptionStrategy.values.firstWhere(
      (s) => s.name == rawStrategy,
      orElse: () {
        warnings.add(
          ToolWarning(
            code: 'unknown_strategy_fallback',
            message: 'Unknown strategy "$rawStrategy"; falling back to bullCallSpread.',
            field: 'strategy',
          ),
        );
        return OptionStrategy.bullCallSpread;
      },
    );

    final opt = evaluateOptionStrategy(
      strategy: strategy,
      spot: spot,
      strike: strike,
      spreadWidth: spreadWidth,
      daysToExpiry: daysToExpiry,
      ivPct: ivPct,
      rfPct: rfPct,
    );

    final rawScenario =
        (inp['stressScenario'] as String?) ?? StressScenario.gfc2008.name;
    final scenario = StressScenario.values.firstWhere(
      (s) => s.name == rawScenario,
      orElse: () {
        warnings.add(
          ToolWarning(
            code: 'unknown_scenario_fallback',
            message: 'Unknown stressScenario "$rawScenario"; falling back to gfc2008.',
            field: 'stressScenario',
          ),
        );
        return StressScenario.gfc2008;
      },
    );
    final portfolioValue =
        (inp['portfolioValue'] as num?)?.toDouble() ?? 100000.0;
    final equityWeightPct =
        (inp['equityWeightPct'] as num?)?.toDouble() ?? 60.0;
    final annualRecoveryReturnPct =
        (inp['annualRecoveryReturnPct'] as num?)?.toDouble() ?? 8.0;
    final stress = computeMarketStress(
      portfolioValue: portfolioValue,
      equityWeightPct: equityWeightPct,
      scenario: scenario,
      annualRecoveryReturnPct: annualRecoveryReturnPct,
    );

    final outEnv = ToolIoEnvelope.now(
      tool: 'options_stress',
      dataSnapshotId: envelope.dataSnapshotId,
      inputs: inp,
      outputs: {
        'strategy': strategy.name,
        'quote': {
          'callPrice': opt.quote.callPrice,
          'putPrice': opt.quote.putPrice,
          'callDelta': opt.quote.callDelta,
          'putDelta': opt.quote.putDelta,
          'gamma': opt.quote.gamma,
          'vega': opt.quote.vega,
          'callThetaDaily': opt.quote.callThetaDaily,
          'putThetaDaily': opt.quote.putThetaDaily,
          'callRho': opt.quote.callRho,
        },
        'netCost': opt.netCost,
        'capitalRequired': opt.capitalRequired,
        'maxProfit': opt.maxProfit,
        'maxLoss': opt.maxLoss,
        'maxProfitUnlimited': opt.maxProfitUnlimited,
        'maxLossUnlimited': opt.maxLossUnlimited,
        'breakevens': opt.breakevens,
        'probOfProfitPct': opt.probOfProfitPct,
        'stress': {
          'scenario': scenario.name,
          'initialValue': stress.initialValue,
          'portfolioShockPct': stress.portfolioShockPct,
          'stressedValue': stress.stressedValue,
          'dollarLoss': stress.dollarLoss,
          'gainNeededToRecoverPct': stress.gainNeededToRecoverPct,
          'recoveryYears': stress.recoveryYears,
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
