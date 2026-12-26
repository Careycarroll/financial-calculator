import 'dart:math' as math;

import '../models/tool_validation.dart';

/// Default liquidity tiers providing realistic one-way half-spread and
/// market-impact slippage estimates in basis points (1 bps = 0.01%).
enum LiquidityTier {
  /// Highly liquid broad ETFs / T-bill ETFs (e.g., SPY, VOO, QQQ, SGOV).
  ultraLiquidEtf(
    label: 'Ultra-Liquid ETF',
    defaultHalfSpreadBps: 1.0,
    defaultSlippageBps: 0.5,
  ),

  /// Large-cap stocks and mainstream ETFs.
  largeEtfOrStock(
    label: 'Large ETF / Stock',
    defaultHalfSpreadBps: 3.0,
    defaultSlippageBps: 1.5,
  ),

  /// Mid-cap stocks and moderately liquid sector ETFs.
  midCap(
    label: 'Mid-Cap / Sector ETF',
    defaultHalfSpreadBps: 8.0,
    defaultSlippageBps: 4.0,
  ),

  /// Small-cap stocks, niche/thematic ETFs, or thinly traded securities.
  smallOrNicheEtf(
    label: 'Small / Niche ETF',
    defaultHalfSpreadBps: 20.0,
    defaultSlippageBps: 10.0,
  ),

  /// User-supplied explicit spread and slippage.
  custom(
    label: 'Custom',
    defaultHalfSpreadBps: 0.0,
    defaultSlippageBps: 0.0,
  );

  final String label;
  final double defaultHalfSpreadBps;
  final double defaultSlippageBps;

  const LiquidityTier({
    required this.label,
    required this.defaultHalfSpreadBps,
    required this.defaultSlippageBps,
  });

  double get defaultOneWayBps => defaultHalfSpreadBps + defaultSlippageBps;
}

/// Account tax treatment for evaluating realized gains on a swap.
enum AccountTaxType {
  /// Roth IRA, Traditional IRA, 401(k), HSA — spread & slippage only.
  taxAdvantaged(label: 'Tax-Advantaged'),

  /// Taxable brokerage — adds estimated capital gains tax drag on realized gains.
  taxable(label: 'Taxable');

  final String label;

  const AccountTaxType({required this.label});
}

/// Actionable decision output from a swap-vs-hold friction check.
enum SwapVerdict {
  swap(label: 'Swap'),
  marginal(label: 'Marginal'),
  hold(label: 'Hold');

  final String label;

  const SwapVerdict({required this.label});
}

/// One-way execution cost profile for a single ticker.
class TickerExecutionCost {
  final String ticker;
  final double halfSpreadBps;
  final double slippageBps;
  final double commissionUsd;
  final LiquidityTier tier;

  const TickerExecutionCost({
    required this.ticker,
    required this.halfSpreadBps,
    this.slippageBps = 0.0,
    this.commissionUsd = 0.0,
    this.tier = LiquidityTier.custom,
  });

  factory TickerExecutionCost.fromTier(
    String ticker,
    LiquidityTier tier, {
    double? halfSpreadBps,
    double? slippageBps,
    double commissionUsd = 0.0,
  }) =>
      TickerExecutionCost(
        ticker: ticker.trim().toUpperCase(),
        halfSpreadBps: halfSpreadBps ?? tier.defaultHalfSpreadBps,
        slippageBps: slippageBps ?? tier.defaultSlippageBps,
        commissionUsd: commissionUsd,
        tier: tier,
      );

  /// Combined one-way proportional cost in basis points (half-spread + slippage).
  double get oneWayBps => halfSpreadBps + slippageBps;

  Map<String, dynamic> toJson() => {
        'ticker': ticker,
        'tier': tier.name,
        'halfSpreadBps': halfSpreadBps,
        'slippageBps': slippageBps,
        'oneWayBps': oneWayBps,
        'commissionUsd': commissionUsd,
      };
}

/// Inputs for comparing a proposed `swap` (`fromCost` → `toCost`) against
/// holding the existing position (`fromCost`).
///
/// All percentage/rate fields are in **decimal** form (e.g., `0.02` = 2%).
class SwapEvaluationInput {
  final double notionalUsd;
  final TickerExecutionCost fromCost;
  final TickerExecutionCost toCost;

  /// Expected excess return (decimal) of `to` over `from` over [horizonYears].
  final double expectedGrossEdgeDecimal;
  final double horizonYears;
  final AccountTaxType accountType;

  /// Unrealized gain (positive) or loss (negative) as a decimal fraction of
  /// [notionalUsd] (e.g. `0.25` = 25% of proceeds are taxable gain).
  final double unrealizedGainFraction;
  final bool isLongTermGain;
  final double shortTermTaxRate;
  final double longTermTaxRate;

  /// If `true`, also charges exiting the replacement holding back to cash
  /// at the end of the horizon.
  final bool includeExitRoundTrip;

  /// Minimum net edge (bps) above breakeven required for a clean `swap` verdict
  /// rather than `marginal`.
  final double marginalCushionBps;

  const SwapEvaluationInput({
    required this.notionalUsd,
    required this.fromCost,
    required this.toCost,
    required this.expectedGrossEdgeDecimal,
    this.horizonYears = 1.0,
    this.accountType = AccountTaxType.taxAdvantaged,
    this.unrealizedGainFraction = 0.0,
    this.isLongTermGain = true,
    this.shortTermTaxRate = 0.24,
    this.longTermTaxRate = 0.15,
    this.includeExitRoundTrip = false,
    this.marginalCushionBps = 10.0,
  });
}

/// Gross vs. net-of-friction result for a swap-vs-hold decision.
class SwapEvaluationResult {
  final double notionalUsd;
  final double exitSpreadUsd;
  final double exitSlippageUsd;
  final double entrySpreadUsd;
  final double entrySlippageUsd;
  final double commissionsUsd;
  final double optionalCloseRoundTripUsd;
  final double totalExecutionCostUsd;
  final double totalExecutionCostBps;
  final double estimatedTaxDragUsd;
  final double estimatedTaxDragBps;
  final double potentialTaxLossBenefitUsd;
  final double totalFrictionUsd;
  final double totalFrictionBps;
  final double grossAlphaUsd;
  final double grossAlphaBps;
  final double netAlphaUsd;
  final double netAlphaBps;
  final double breakevenEdgeBps;
  final double annualizedBreakevenEdgeBps;
  final bool exceedsEdge;
  final SwapVerdict verdict;
  final String reason;

  const SwapEvaluationResult({
    required this.notionalUsd,
    required this.exitSpreadUsd,
    required this.exitSlippageUsd,
    required this.entrySpreadUsd,
    required this.entrySlippageUsd,
    required this.commissionsUsd,
    required this.optionalCloseRoundTripUsd,
    required this.totalExecutionCostUsd,
    required this.totalExecutionCostBps,
    required this.estimatedTaxDragUsd,
    required this.estimatedTaxDragBps,
    required this.potentialTaxLossBenefitUsd,
    required this.totalFrictionUsd,
    required this.totalFrictionBps,
    required this.grossAlphaUsd,
    required this.grossAlphaBps,
    required this.netAlphaUsd,
    required this.netAlphaBps,
    required this.breakevenEdgeBps,
    required this.annualizedBreakevenEdgeBps,
    required this.exceedsEdge,
    required this.verdict,
    required this.reason,
  });

  Map<String, dynamic> toJson() => {
        'notionalUsd': notionalUsd,
        'exitSpreadUsd': exitSpreadUsd,
        'exitSlippageUsd': exitSlippageUsd,
        'entrySpreadUsd': entrySpreadUsd,
        'entrySlippageUsd': entrySlippageUsd,
        'commissionsUsd': commissionsUsd,
        'optionalCloseRoundTripUsd': optionalCloseRoundTripUsd,
        'totalExecutionCostUsd': totalExecutionCostUsd,
        'totalExecutionCostBps': totalExecutionCostBps,
        'estimatedTaxDragUsd': estimatedTaxDragUsd,
        'estimatedTaxDragBps': estimatedTaxDragBps,
        'potentialTaxLossBenefitUsd': potentialTaxLossBenefitUsd,
        'totalFrictionUsd': totalFrictionUsd,
        'totalFrictionBps': totalFrictionBps,
        'grossAlphaUsd': grossAlphaUsd,
        'grossAlphaBps': grossAlphaBps,
        'netAlphaUsd': netAlphaUsd,
        'netAlphaBps': netAlphaBps,
        'breakevenEdgeBps': breakevenEdgeBps,
        'annualizedBreakevenEdgeBps': annualizedBreakevenEdgeBps,
        'exceedsEdge': exceedsEdge,
        'verdict': verdict.name,
        'reason': reason,
      };
}

/// Per-ticker breakdown entry produced by [estimateRebalanceFriction].
class RebalanceTickerFriction {
  final String ticker;
  final double tradeNotionalUsd;
  final double oneWayBps;
  final double costUsd;

  const RebalanceTickerFriction({
    required this.ticker,
    required this.tradeNotionalUsd,
    required this.oneWayBps,
    required this.costUsd,
  });
}

/// Aggregate friction summary for a multi-ticker portfolio rebalance.
class RebalanceFrictionSummary {
  final double portfolioValueUsd;

  /// Sum of absolute buy and sell notionals divided by 2 (one-way turnover).
  final double oneWayTurnoverUsd;
  final double oneWayTurnoverFraction;
  final double totalCostUsd;
  final double totalCostBps;
  final List<RebalanceTickerFriction> breakdown;

  const RebalanceFrictionSummary({
    required this.portfolioValueUsd,
    required this.oneWayTurnoverUsd,
    required this.oneWayTurnoverFraction,
    required this.totalCostUsd,
    required this.totalCostBps,
    required this.breakdown,
  });
}

void _validateExecutionCost(TickerExecutionCost cost, String prefix) {
  ToolValidation.requireNonNegative(
    cost.halfSpreadBps,
    field: '$prefix.halfSpreadBps',
    code: ToolErrorCodes.invalidBounds,
  );
  ToolValidation.requireNonNegative(
    cost.slippageBps,
    field: '$prefix.slippageBps',
    code: ToolErrorCodes.invalidBounds,
  );
  ToolValidation.requireNonNegative(
    cost.commissionUsd,
    field: '$prefix.commissionUsd',
    code: ToolErrorCodes.invalidBounds,
  );
}

/// Evaluates whether swapping from one holding to another clears real-world
/// trading friction (half-spreads, slippage, commissions, and optional taxable
/// capital gains drag).
SwapEvaluationResult evaluateSwapVsHold(SwapEvaluationInput input) {
  final notional = ToolValidation.requirePositive(
    input.notionalUsd,
    field: 'notionalUsd',
    code: ToolErrorCodes.nonPositiveCapital,
  );
  final horizonYears = ToolValidation.requirePositive(
    input.horizonYears,
    field: 'horizonYears',
    code: ToolErrorCodes.invalidHorizon,
  );
  _validateExecutionCost(input.fromCost, 'fromCost');
  _validateExecutionCost(input.toCost, 'toCost');

  final shortTermRate = ToolValidation.requireNonNegative(
    input.shortTermTaxRate,
    field: 'shortTermTaxRate',
    code: ToolErrorCodes.invalidBounds,
  );
  final longTermRate = ToolValidation.requireNonNegative(
    input.longTermTaxRate,
    field: 'longTermTaxRate',
    code: ToolErrorCodes.invalidBounds,
  );
  if (shortTermRate > 1.0 || longTermRate > 1.0) {
    throw const ToolValidationException(
      code: ToolErrorCodes.ambiguousUnit,
      field: 'taxRate',
      message: 'Tax rates must be decimals in [0, 1] (e.g. 0.15 for 15%).',
    );
  }
  if (!input.expectedGrossEdgeDecimal.isFinite) {
    throw const ToolValidationException(
      code: ToolErrorCodes.invalidBounds,
      field: 'expectedGrossEdgeDecimal',
      message: 'Expected gross edge must be finite.',
    );
  }
  if (!input.unrealizedGainFraction.isFinite ||
      input.unrealizedGainFraction > 1.0) {
    throw const ToolValidationException(
      code: ToolErrorCodes.invalidBounds,
      field: 'unrealizedGainFraction',
      message: 'Unrealized gain fraction must be finite and <= 1.0.',
    );
  }

  final exitSpreadUsd = notional * (input.fromCost.halfSpreadBps / 10000.0);
  final exitSlippageUsd = notional * (input.fromCost.slippageBps / 10000.0);
  final entrySpreadUsd = notional * (input.toCost.halfSpreadBps / 10000.0);
  final entrySlippageUsd = notional * (input.toCost.slippageBps / 10000.0);
  final commissionsUsd =
      input.fromCost.commissionUsd + input.toCost.commissionUsd;

  final optionalCloseRoundTripUsd = input.includeExitRoundTrip
      ? notional * (input.toCost.oneWayBps / 10000.0) +
          input.toCost.commissionUsd
      : 0.0;

  final totalExecutionCostUsd = exitSpreadUsd +
      exitSlippageUsd +
      entrySpreadUsd +
      entrySlippageUsd +
      commissionsUsd +
      optionalCloseRoundTripUsd;
  final totalExecutionCostBps = (totalExecutionCostUsd / notional) * 10000.0;

  double estimatedTaxDragUsd = 0.0;
  double potentialTaxLossBenefitUsd = 0.0;
  if (input.accountType == AccountTaxType.taxable) {
    final activeRate = input.isLongTermGain ? longTermRate : shortTermRate;
    if (input.unrealizedGainFraction > 0) {
      estimatedTaxDragUsd =
          notional * input.unrealizedGainFraction * activeRate;
    } else if (input.unrealizedGainFraction < 0) {
      potentialTaxLossBenefitUsd =
          notional * (-input.unrealizedGainFraction) * activeRate;
    }
  }
  final estimatedTaxDragBps = (estimatedTaxDragUsd / notional) * 10000.0;

  final totalFrictionUsd = totalExecutionCostUsd + estimatedTaxDragUsd;
  final totalFrictionBps = (totalFrictionUsd / notional) * 10000.0;

  final grossAlphaUsd = notional * input.expectedGrossEdgeDecimal;
  final grossAlphaBps = input.expectedGrossEdgeDecimal * 10000.0;
  final netAlphaUsd = grossAlphaUsd - totalFrictionUsd;
  final netAlphaBps = grossAlphaBps - totalFrictionBps;

  final breakevenEdgeBps = totalFrictionBps;
  final annualizedBreakevenEdgeBps = breakevenEdgeBps / horizonYears;
  final exceedsEdge = totalFrictionBps >= grossAlphaBps;

  final cushion = math.max(0.0, input.marginalCushionBps);
  final SwapVerdict verdict;
  final String reason;
  if (exceedsEdge) {
    verdict = SwapVerdict.hold;
    reason =
        'Friction (${totalFrictionBps.toStringAsFixed(1)} bps) exceeds expected edge (${grossAlphaBps.toStringAsFixed(1)} bps).';
  } else if (netAlphaBps < cushion || netAlphaBps < 0.25 * totalFrictionBps) {
    verdict = SwapVerdict.marginal;
    reason =
        'Net edge (+${netAlphaBps.toStringAsFixed(1)} bps) clears friction (${totalFrictionBps.toStringAsFixed(1)} bps) with a thin safety cushion.';
  } else {
    verdict = SwapVerdict.swap;
    reason =
        'Net edge (+${netAlphaBps.toStringAsFixed(1)} bps) comfortably clears friction (${totalFrictionBps.toStringAsFixed(1)} bps).';
  }

  return SwapEvaluationResult(
    notionalUsd: notional,
    exitSpreadUsd: exitSpreadUsd,
    exitSlippageUsd: exitSlippageUsd,
    entrySpreadUsd: entrySpreadUsd,
    entrySlippageUsd: entrySlippageUsd,
    commissionsUsd: commissionsUsd,
    optionalCloseRoundTripUsd: optionalCloseRoundTripUsd,
    totalExecutionCostUsd: totalExecutionCostUsd,
    totalExecutionCostBps: totalExecutionCostBps,
    estimatedTaxDragUsd: estimatedTaxDragUsd,
    estimatedTaxDragBps: estimatedTaxDragBps,
    potentialTaxLossBenefitUsd: potentialTaxLossBenefitUsd,
    totalFrictionUsd: totalFrictionUsd,
    totalFrictionBps: totalFrictionBps,
    grossAlphaUsd: grossAlphaUsd,
    grossAlphaBps: grossAlphaBps,
    netAlphaUsd: netAlphaUsd,
    netAlphaBps: netAlphaBps,
    breakevenEdgeBps: breakevenEdgeBps,
    annualizedBreakevenEdgeBps: annualizedBreakevenEdgeBps,
    exceedsEdge: exceedsEdge,
    verdict: verdict,
    reason: reason,
  );
}

/// Computes per-ticker and total execution friction for rebalancing from
/// [currentWeights] to [targetWeights] (both in decimals summing near 1.0).
RebalanceFrictionSummary estimateRebalanceFriction({
  required double portfolioValueUsd,
  required Map<String, double> currentWeights,
  required Map<String, double> targetWeights,
  Map<String, TickerExecutionCost> costByTicker = const {},
  LiquidityTier defaultTier = LiquidityTier.largeEtfOrStock,
}) {
  final totalVal = ToolValidation.requirePositive(
    portfolioValueUsd,
    field: 'portfolioValueUsd',
    code: ToolErrorCodes.nonPositiveCapital,
  );

  final tickers = <String>{
    ...currentWeights.keys,
    ...targetWeights.keys,
  }.toList()
    ..sort();

  final breakdown = <RebalanceTickerFriction>[];
  double grossNotional = 0.0;
  double totalCostUsd = 0.0;

  for (final ticker in tickers) {
    final cur = currentWeights[ticker] ?? 0.0;
    final tgt = targetWeights[ticker] ?? 0.0;
    final deltaUsd = (tgt - cur).abs() * totalVal;
    if (deltaUsd <= 0.0) continue;

    final cost = costByTicker[ticker] ??
        TickerExecutionCost.fromTier(ticker, defaultTier);
    _validateExecutionCost(cost, 'costByTicker.$ticker');

    final tickerCostUsd = deltaUsd * (cost.oneWayBps / 10000.0) +
        cost.commissionUsd;
    grossNotional += deltaUsd;
    totalCostUsd += tickerCostUsd;
    breakdown.add(
      RebalanceTickerFriction(
        ticker: ticker,
        tradeNotionalUsd: deltaUsd,
        oneWayBps: cost.oneWayBps,
        costUsd: tickerCostUsd,
      ),
    );
  }

  final oneWayTurnoverUsd = 0.5 * grossNotional;
  return RebalanceFrictionSummary(
    portfolioValueUsd: totalVal,
    oneWayTurnoverUsd: oneWayTurnoverUsd,
    oneWayTurnoverFraction: oneWayTurnoverUsd / totalVal,
    totalCostUsd: totalCostUsd,
    totalCostBps: (totalCostUsd / totalVal) * 10000.0,
    breakdown: breakdown,
  );
}
