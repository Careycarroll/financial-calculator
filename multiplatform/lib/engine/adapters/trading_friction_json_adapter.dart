import '../../models/tool_io_envelope.dart';
import '../../models/tool_validation.dart';
import '../../services/engine_result_cache.dart';
import '../../services/numeric_watchdog.dart';
import '../trading_friction_engine.dart';

/// Shared bounded LRU cache (max 16 entries) for deterministic trading
/// friction evaluations.
final EngineResultCache<ToolIoEnvelope> tradingFrictionEnvelopeCache =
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

Map<String, double> _parseWeightMap(
  Object? raw,
  Map<String, double> fallback,
  String field,
) {
  if (raw == null) return fallback;
  if (raw is! Map) {
    throw FormatException('inputs.$field must be an object mapping ticker -> weight.');
  }
  final out = <String, double>{};
  for (final entry in raw.entries) {
    final val = entry.value;
    if (val is! num || !val.isFinite) {
      throw FormatException(
        'inputs.$field.${entry.key} must be a finite number.',
      );
    }
    final sym = entry.key.toString().trim().toUpperCase();
    if (sym.isNotEmpty) out[sym] = val.toDouble();
  }
  return out;
}

/// Executes [evaluateSwapVsHold] and/or [estimateRebalanceFriction] from a
/// [ToolIoEnvelope] payload. Rates use decimal form (e.g. `0.015` = 1.5%).
ToolIoEnvelope runTradingFrictionFromEnvelope(ToolIoEnvelope envelope) {
  if (envelope.tool != 'trading_friction') {
    throw FormatException(
      'Expected tool "trading_friction", got "${envelope.tool}".',
    );
  }

  final inp = envelope.inputs;
  final cacheKey = ToolIoEnvelope.computeRunId(
    schemaVersion: envelope.schemaVersion,
    engineVersion: envelope.engineVersion,
    tool: 'trading_friction',
    inputs: inp,
    dataSnapshotId: envelope.dataSnapshotId,
  );

  return tradingFrictionEnvelopeCache.getOrCompute(cacheKey, () {
    final warnings = <ToolWarning>[];
    final rawMode = (inp['mode'] as String?) ?? 'both';
    final mode = switch (rawMode) {
      'both' || 'swap' || 'rebalance' => rawMode,
      _ => () {
          warnings.add(
            ToolWarning(
              code: 'unknown_enum_fallback',
              message: 'Unknown mode "$rawMode"; falling back to both.',
              field: 'mode',
            ),
          );
          return 'both';
        }(),
    };

    final outputs = <String, dynamic>{'mode': mode};

    try {
      if (mode == 'both' || mode == 'swap') {
        final fromTier = _parseEnumByName(
          LiquidityTier.values,
          inp['fromTier'] as String?,
          LiquidityTier.ultraLiquidEtf,
          'fromTier',
          warnings,
        );
        final toTier = _parseEnumByName(
          LiquidityTier.values,
          inp['toTier'] as String?,
          LiquidityTier.largeEtfOrStock,
          'toTier',
          warnings,
        );
        final accountType = _parseEnumByName(
          AccountTaxType.values,
          inp['accountType'] as String?,
          AccountTaxType.taxAdvantaged,
          'accountType',
          warnings,
        );

        final fromCost = TickerExecutionCost.fromTier(
          (inp['fromTicker'] as String?) ?? 'VTI',
          fromTier,
          halfSpreadBps: (inp['fromHalfSpreadBps'] as num?)?.toDouble(),
          slippageBps: (inp['fromSlippageBps'] as num?)?.toDouble(),
          commissionUsd: (inp['fromCommissionUsd'] as num?)?.toDouble() ?? 0.0,
        );
        final toCost = TickerExecutionCost.fromTier(
          (inp['toTicker'] as String?) ?? 'AVUV',
          toTier,
          halfSpreadBps: (inp['toHalfSpreadBps'] as num?)?.toDouble(),
          slippageBps: (inp['toSlippageBps'] as num?)?.toDouble(),
          commissionUsd: (inp['toCommissionUsd'] as num?)?.toDouble() ?? 0.0,
        );

        final swapRes = evaluateSwapVsHold(
          SwapEvaluationInput(
            notionalUsd: (inp['notionalUsd'] as num?)?.toDouble() ?? 100000.0,
            fromCost: fromCost,
            toCost: toCost,
            expectedGrossEdgeDecimal:
                (inp['expectedGrossEdgeDecimal'] as num?)?.toDouble() ?? 0.015,
            horizonYears: (inp['horizonYears'] as num?)?.toDouble() ?? 1.0,
            accountType: accountType,
            unrealizedGainFraction:
                (inp['unrealizedGainFraction'] as num?)?.toDouble() ?? 0.0,
            isLongTermGain: (inp['isLongTermGain'] as bool?) ?? true,
            shortTermTaxRate:
                (inp['shortTermTaxRate'] as num?)?.toDouble() ?? 0.24,
            longTermTaxRate:
                (inp['longTermTaxRate'] as num?)?.toDouble() ?? 0.15,
            includeExitRoundTrip:
                (inp['includeExitRoundTrip'] as bool?) ?? false,
            marginalCushionBps:
                (inp['marginalCushionBps'] as num?)?.toDouble() ?? 10.0,
          ),
        );
        outputs['swap'] = {
          'fromCost': fromCost.toJson(),
          'toCost': toCost.toJson(),
          ...swapRes.toJson(),
        };
      }

      if (mode == 'both' || mode == 'rebalance') {
        final defaultTier = _parseEnumByName(
          LiquidityTier.values,
          inp['defaultTier'] as String?,
          LiquidityTier.largeEtfOrStock,
          'defaultTier',
          warnings,
        );
        final currentWeights = _parseWeightMap(
          inp['currentWeights'],
          const {'VTI': 0.65, 'BND': 0.35},
          'currentWeights',
        );
        final targetWeights = _parseWeightMap(
          inp['targetWeights'],
          const {'VTI': 0.60, 'BND': 0.40},
          'targetWeights',
        );

        final costByTicker = <String, TickerExecutionCost>{};
        final rawCosts = inp['costByTicker'];
        if (rawCosts is Map) {
          for (final entry in rawCosts.entries) {
            final sym = entry.key.toString().trim().toUpperCase();
            final cfg = entry.value;
            if (sym.isEmpty || cfg is! Map) continue;
            final tier = _parseEnumByName(
              LiquidityTier.values,
              cfg['tier'] as String?,
              defaultTier,
              'costByTicker.$sym.tier',
              warnings,
            );
            costByTicker[sym] = TickerExecutionCost.fromTier(
              sym,
              tier,
              halfSpreadBps: (cfg['halfSpreadBps'] as num?)?.toDouble(),
              slippageBps: (cfg['slippageBps'] as num?)?.toDouble(),
              commissionUsd: (cfg['commissionUsd'] as num?)?.toDouble() ?? 0.0,
            );
          }
        }

        final rebalRes = estimateRebalanceFriction(
          portfolioValueUsd:
              (inp['portfolioValueUsd'] as num?)?.toDouble() ?? 100000.0,
          currentWeights: currentWeights,
          targetWeights: targetWeights,
          costByTicker: costByTicker,
          defaultTier: defaultTier,
        );
        outputs['rebalance'] = {
          'portfolioValueUsd': rebalRes.portfolioValueUsd,
          'oneWayTurnoverUsd': rebalRes.oneWayTurnoverUsd,
          'oneWayTurnoverFraction': rebalRes.oneWayTurnoverFraction,
          'totalCostUsd': rebalRes.totalCostUsd,
          'totalCostBps': rebalRes.totalCostBps,
          'breakdown': [
            for (final b in rebalRes.breakdown)
              {
                'ticker': b.ticker,
                'tradeNotionalUsd': b.tradeNotionalUsd,
                'oneWayBps': b.oneWayBps,
                'costUsd': b.costUsd,
              },
          ],
        };
      }
    } on ToolValidationException catch (e) {
      throw FormatException('${e.field}: ${e.message}');
    }

    final outEnv = ToolIoEnvelope.now(
      tool: 'trading_friction',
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
