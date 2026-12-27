import '../../models/tool_io_envelope.dart';
import '../../models/tool_validation.dart';
import '../../services/engine_result_cache.dart';
import '../../services/numeric_watchdog.dart';
import '../dynamic_withdrawal_engine.dart';

/// Shared bounded LRU cache (max 16 entries) for deterministic dynamic
/// withdrawal simulation runs.
final EngineResultCache<ToolIoEnvelope> dynamicWithdrawalEnvelopeCache =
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

List<double>? _parseDoubleList(Object? raw, String field) {
  if (raw == null) return null;
  if (raw is! List) {
    throw FormatException('inputs.$field must be an array of numbers.');
  }
  return [
    for (final v in raw)
      if (v is num && v.isFinite)
        v.toDouble()
      else
        throw FormatException('inputs.$field must contain finite numbers.'),
  ];
}

Map<String, dynamic> _strategyResultToJson(WithdrawalStrategyResult r) => {
      'strategy': r.strategy.name,
      'initialBalance': r.initialBalance,
      'horizonYears': r.horizonYears,
      'simulations': r.simulations,
      'startAge': r.startAge,
      'mortalityTable': r.mortalityTable.name,
      'fixedHorizonSurvivalRate': r.fixedHorizonSurvivalRate,
      'mortalityWeightedSurvivalRate': r.mortalityWeightedSurvivalRate,
      'meanAnnualSpend': r.meanAnnualSpend,
      'p10AnnualSpend': r.p10AnnualSpend,
      'p50AnnualSpend': r.p50AnnualSpend,
      'p90AnnualSpend': r.p90AnnualSpend,
      'worst5PctAnnualSpend': r.worst5PctAnnualSpend,
      'spendingVolatility': r.spendingVolatility,
      'endingWealthP5': r.endingWealthP5,
      'endingWealthP50': r.endingWealthP50,
      'endingWealthP95': r.endingWealthP95,
    };

Map<String, dynamic> _orderResultToJson(SequenceOrderResult r) => {
      'label': r.label,
      'survived': r.survived,
      'depletionYear': ?r.depletionYear,
      'endingBalance': r.endingBalance,
      'minAnnualSpend': r.minAnnualSpend,
      'totalRealSpend': r.totalRealSpend,
      'yearlyBalances': r.yearlyBalances,
    };

/// Executes [generateWithdrawalReturnPlan], [compareWithdrawalStrategies], and
/// optional [analyzeSequenceOfReturns] from a [ToolIoEnvelope] payload.
/// Rates are expressed in **decimal** form (e.g. `0.04` = 4%).
ToolIoEnvelope runDynamicWithdrawalFromEnvelope(ToolIoEnvelope envelope) {
  if (envelope.tool != 'dynamic_withdrawal') {
    throw FormatException(
      'Expected tool "dynamic_withdrawal", got "${envelope.tool}".',
    );
  }

  final inp = envelope.inputs;
  final seed = envelope.seed ?? (inp['seed'] as num?)?.toInt() ?? 42;
  final cacheKey = ToolIoEnvelope.computeRunId(
    schemaVersion: envelope.schemaVersion,
    engineVersion: envelope.engineVersion,
    tool: 'dynamic_withdrawal',
    seed: seed,
    inputs: inp,
    dataSnapshotId: envelope.dataSnapshotId,
  );

  return dynamicWithdrawalEnvelopeCache.getOrCompute(cacheKey, () {
    final warnings = <ToolWarning>[];
    final initialBalance =
        (inp['initialBalance'] as num?)?.toDouble() ?? 1000000.0;
    final horizonYears = (inp['horizonYears'] as num?)?.toInt() ?? 30;
    final simulations = (inp['simulations'] as num?)?.toInt() ?? 1000;
    final meanRealReturn =
        (inp['meanRealReturn'] as num?)?.toDouble() ?? 0.055;
    final volAnnual = (inp['volAnnual'] as num?)?.toDouble() ?? 0.13;
    final useFatTails = (inp['useFatTails'] as bool?) ?? true;
    final fatTailDf = (inp['fatTailDf'] as num?)?.toDouble() ?? 6.0;
    final startAge = (inp['startAge'] as num?)?.toInt() ?? 65;
    final secondStartAge = (inp['secondStartAge'] as num?)?.toInt();
    final mortalityTable = _parseEnumByName(
      MortalityTable.values,
      inp['mortalityTable'] as String?,
      MortalityTable.unisex,
      'mortalityTable',
      warnings,
    );
    final selectedStrategy = _parseEnumByName(
      DynamicWithdrawalStrategy.values,
      inp['strategy'] as String?,
      DynamicWithdrawalStrategy.guytonKlinger,
      'strategy',
      warnings,
    );
    final compareAll = (inp['compareAllStrategies'] as bool?) ?? true;
    final initialWithdrawalRate =
        (inp['initialWithdrawalRate'] as num?)?.toDouble() ?? 0.04;
    final cfg = WithdrawalStrategyConfig(
      strategy: selectedStrategy,
      initialWithdrawalRate: initialWithdrawalRate,
      guardrailBandFraction:
          (inp['guardrailBandFraction'] as num?)?.toDouble() ?? 0.20,
      guardrailAdjustmentFraction:
          (inp['guardrailAdjustmentFraction'] as num?)?.toDouble() ?? 0.10,
      gkSunsetYears: (inp['gkSunsetYears'] as num?)?.toInt() ?? 15,
      vpwExpectedRealReturn:
          (inp['vpwExpectedRealReturn'] as num?)?.toDouble() ?? 0.045,
      vpwTargetResidualFraction:
          (inp['vpwTargetResidualFraction'] as num?)?.toDouble() ?? 0.0,
      capeIntercept: (inp['capeIntercept'] as num?)?.toDouble() ?? 0.0175,
      capeSlope: (inp['capeSlope'] as num?)?.toDouble() ?? 0.50,
      initialCape: (inp['initialCape'] as num?)?.toDouble() ?? 28.0,
      longRunCape: (inp['longRunCape'] as num?)?.toDouble() ?? 20.0,
      capeMeanReversionSpeed:
          (inp['capeMeanReversionSpeed'] as num?)?.toDouble() ?? 0.12,
      minSpendFloorFraction:
          (inp['minSpendFloorFraction'] as num?)?.toDouble(),
      maxSpendCeilingFraction:
          (inp['maxSpendCeilingFraction'] as num?)?.toDouble(),
    );

    final realReturns = _parseDoubleList(inp['realReturns'], 'realReturns');
    final includeSorr =
        (inp['includeSequenceOfReturns'] as bool?) ?? (realReturns != null);

    late final WithdrawalReturnPlan plan;
    late final WithdrawalStrategyResult primary;
    late final List<WithdrawalStrategyResult> comparison;
    SequenceOfReturnsAnalysis? sorr;
    late final double lifeExp;
    late final double survivalAtHorizon;

    try {
      plan = generateWithdrawalReturnPlan(
        horizonYears: horizonYears,
        simulations: simulations,
        meanRealReturn: meanRealReturn,
        volAnnual: volAnnual,
        useFatTails: useFatTails,
        fatTailDf: fatTailDf,
        seed: seed,
      );
      primary = evaluateWithdrawalStrategyOnPlan(
        plan,
        cfg: cfg,
        initialBalance: initialBalance,
        startAge: startAge,
        mortalityTable: mortalityTable,
        secondStartAge: secondStartAge,
      );
      comparison = compareAll
          ? compareWithdrawalStrategies(
              plan,
              initialBalance: initialBalance,
              initialWithdrawalRate: initialWithdrawalRate,
              startAge: startAge,
              mortalityTable: mortalityTable,
              secondStartAge: secondStartAge,
            )
          : [primary];
      lifeExp = lifeExpectancyYears(
        startAge,
        table: mortalityTable,
        secondStartAge: secondStartAge,
      );
      survivalAtHorizon = survivalProbabilityToAge(
        startAge,
        startAge + horizonYears,
        table: mortalityTable,
        secondStartAge: secondStartAge,
      );
      if (includeSorr) {
        final seq = realReturns ??
            plan.annualRealReturns.sublist(0, plan.horizonYears).toList();
        if (seq.length >= 2) {
          sorr = analyzeSequenceOfReturns(
            initialBalance: initialBalance,
            realReturns: seq,
            cfg: cfg,
          );
        } else {
          warnings.add(
            const ToolWarning(
              code: 'insufficient_observations',
              message:
                  'Sequence-of-returns analysis skipped: need at least 2 annual return observations.',
              field: 'realReturns',
            ),
          );
        }
      }
    } on ToolValidationException catch (e) {
      throw FormatException('${e.field}: ${e.message}');
    }

    final outEnv = ToolIoEnvelope.now(
      tool: 'dynamic_withdrawal',
      seed: seed,
      dataSnapshotId: envelope.dataSnapshotId,
      inputs: inp,
      outputs: {
        'seed': seed,
        'selectedStrategy': _strategyResultToJson(primary),
        'comparison': [
          for (final r in comparison) _strategyResultToJson(r),
        ],
        'mortality': {
          'table': mortalityTable.name,
          'startAge': startAge,
          'secondStartAge': ?secondStartAge,
          'lifeExpectancyYears': lifeExp,
          'survivalToHorizon': survivalAtHorizon,
        },
        if (sorr != null)
          'sequenceOfReturns': {
            'strategy': sorr.strategy.name,
            'initialBalance': sorr.initialBalance,
            'worstVsBestWealthGap': sorr.worstVsBestWealthGap,
            'actual': _orderResultToJson(sorr.actual),
            'reversed': _orderResultToJson(sorr.reversed),
            'worstFirst': _orderResultToJson(sorr.worstFirst),
            'bestFirst': _orderResultToJson(sorr.bestFirst),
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
