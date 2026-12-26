import 'package:financial_calculator/engine/factor_engine.dart';
import 'package:financial_calculator/engine/portfolio_backtest_engine.dart';
import 'package:financial_calculator/engine/trading_friction_engine.dart';
import 'package:financial_calculator/models/tool_validation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('LiquidityTier & TickerExecutionCost', () {
    test('presets order cleanly from ultra-liquid to niche', () {
      expect(
        LiquidityTier.ultraLiquidEtf.defaultOneWayBps,
        lessThan(LiquidityTier.largeEtfOrStock.defaultOneWayBps),
      );
      expect(
        LiquidityTier.largeEtfOrStock.defaultOneWayBps,
        lessThan(LiquidityTier.midCap.defaultOneWayBps),
      );
      expect(
        LiquidityTier.midCap.defaultOneWayBps,
        lessThan(LiquidityTier.smallOrNicheEtf.defaultOneWayBps),
      );
    });

    test('fromTier normalizes ticker and allows overriding individual fields',
        () {
      final cost = TickerExecutionCost.fromTier(
        '  voo ',
        LiquidityTier.ultraLiquidEtf,
        slippageBps: 2.0,
      );
      expect(cost.ticker, 'VOO');
      expect(cost.halfSpreadBps, 1.0);
      expect(cost.slippageBps, 2.0);
      expect(cost.oneWayBps, 3.0);
      expect(cost.toJson()['oneWayBps'], 3.0);
    });
  });

  group('evaluateSwapVsHold', () {
    test('tax-advantaged liquid ETF swap clears small edge -> swap', () {
      final res = evaluateSwapVsHold(
        SwapEvaluationInput(
          notionalUsd: 100000,
          fromCost: TickerExecutionCost.fromTier(
            'SPY',
            LiquidityTier.ultraLiquidEtf,
          ),
          toCost: TickerExecutionCost.fromTier(
            'VOO',
            LiquidityTier.ultraLiquidEtf,
          ),
          expectedGrossEdgeDecimal: 0.005, // 50 bps
          horizonYears: 1.0,
        ),
      );

      // 1.5 bps exit + 1.5 bps entry = 3.0 bps = $30 on $100k
      expect(res.totalExecutionCostBps, closeTo(3.0, 1e-6));
      expect(res.totalExecutionCostUsd, closeTo(30.0, 1e-6));
      expect(res.estimatedTaxDragUsd, 0.0);
      expect(res.netAlphaBps, closeTo(47.0, 1e-6));
      expect(res.exceedsEdge, isFalse);
      expect(res.verdict, SwapVerdict.swap);
    });

    test('niche ETF spread exceeding edge flags hold', () {
      final res = evaluateSwapVsHold(
        SwapEvaluationInput(
          notionalUsd: 50000,
          fromCost: TickerExecutionCost.fromTier(
            'NICHE1',
            LiquidityTier.smallOrNicheEtf, // 30 bps one-way
          ),
          toCost: TickerExecutionCost.fromTier(
            'NICHE2',
            LiquidityTier.smallOrNicheEtf, // 30 bps one-way
          ),
          expectedGrossEdgeDecimal: 0.004, // 40 bps < 60 bps friction
        ),
      );

      expect(res.totalFrictionBps, closeTo(60.0, 1e-6));
      expect(res.grossAlphaBps, closeTo(40.0, 1e-6));
      expect(res.netAlphaBps, closeTo(-20.0, 1e-6));
      expect(res.exceedsEdge, isTrue);
      expect(res.verdict, SwapVerdict.hold);
    });

    test('marginal cushion classifies thin net edge as marginal', () {
      final res = evaluateSwapVsHold(
        SwapEvaluationInput(
          notionalUsd: 100000,
          fromCost: TickerExecutionCost.fromTier(
            'VTI',
            LiquidityTier.ultraLiquidEtf,
          ),
          toCost: TickerExecutionCost.fromTier(
            'VOO',
            LiquidityTier.ultraLiquidEtf,
          ),
          expectedGrossEdgeDecimal: 0.0008, // 8 bps gross, 3 bps cost -> 5 bps net
          marginalCushionBps: 10.0,
        ),
      );

      expect(res.exceedsEdge, isFalse);
      expect(res.netAlphaBps, closeTo(5.0, 1e-6));
      expect(res.verdict, SwapVerdict.marginal);
    });

    test('taxable short-term gain turns swap into hold vs long-term/roth', () {
      final base = TickerExecutionCost.fromTier(
        'VTI',
        LiquidityTier.ultraLiquidEtf,
      );

      final shortTerm = evaluateSwapVsHold(
        SwapEvaluationInput(
          notionalUsd: 100000,
          fromCost: base,
          toCost: base,
          expectedGrossEdgeDecimal: 0.03, // 300 bps
          accountType: AccountTaxType.taxable,
          unrealizedGainFraction: 0.20, // $20k gain
          isLongTermGain: false,
          shortTermTaxRate: 0.24, // $4,800 tax = 480 bps
          longTermTaxRate: 0.15,
        ),
      );
      expect(shortTerm.estimatedTaxDragUsd, closeTo(4800.0, 1e-6));
      expect(shortTerm.estimatedTaxDragBps, closeTo(480.0, 1e-6));
      expect(shortTerm.exceedsEdge, isTrue);
      expect(shortTerm.verdict, SwapVerdict.hold);

      final longTerm = evaluateSwapVsHold(
        SwapEvaluationInput(
          notionalUsd: 100000,
          fromCost: base,
          toCost: base,
          expectedGrossEdgeDecimal: 0.03, // 300 bps
          accountType: AccountTaxType.taxable,
          unrealizedGainFraction: 0.20, // $20k gain * 15% = $3,000 = 300 bps
          isLongTermGain: true,
          shortTermTaxRate: 0.24,
          longTermTaxRate: 0.15,
        ),
      );
      expect(longTerm.estimatedTaxDragUsd, closeTo(3000.0, 1e-6));
      expect(longTerm.exceedsEdge, isTrue);
    });

    test('taxable unrealized loss surfaces tax-loss benefit separately', () {
      final base = TickerExecutionCost.fromTier(
        'VTI',
        LiquidityTier.ultraLiquidEtf,
      );
      final res = evaluateSwapVsHold(
        SwapEvaluationInput(
          notionalUsd: 100000,
          fromCost: base,
          toCost: base,
          expectedGrossEdgeDecimal: 0.01,
          accountType: AccountTaxType.taxable,
          unrealizedGainFraction: -0.10, // $10k loss
          isLongTermGain: false,
          shortTermTaxRate: 0.24,
        ),
      );
      expect(res.estimatedTaxDragUsd, 0.0);
      expect(res.potentialTaxLossBenefitUsd, closeTo(2400.0, 1e-6));
    });

    test('includeExitRoundTrip charges closing the replacement ticker', () {
      final from = TickerExecutionCost.fromTier(
        'SPY',
        LiquidityTier.ultraLiquidEtf, // 1.5 bps
      );
      final to = TickerExecutionCost.fromTier(
        'SMALL',
        LiquidityTier.smallOrNicheEtf, // 30 bps
      );
      final res = evaluateSwapVsHold(
        SwapEvaluationInput(
          notionalUsd: 100000,
          fromCost: from,
          toCost: to,
          expectedGrossEdgeDecimal: 0.01,
          horizonYears: 2.0,
          includeExitRoundTrip: true,
        ),
      );
      // 1.5 + 30 + 30 = 61.5 bps
      expect(res.totalExecutionCostBps, closeTo(61.5, 1e-6));
      expect(res.annualizedBreakevenEdgeBps, closeTo(30.75, 1e-6));
    });

    test('validates invalid inputs with ToolValidationException', () {
      const ok = TickerExecutionCost(ticker: 'VOO', halfSpreadBps: 1.0);
      expect(
        () => evaluateSwapVsHold(
          const SwapEvaluationInput(
            notionalUsd: 0,
            fromCost: ok,
            toCost: ok,
            expectedGrossEdgeDecimal: 0.01,
          ),
        ),
        throwsA(isA<ToolValidationException>()),
      );
      expect(
        () => evaluateSwapVsHold(
          const SwapEvaluationInput(
            notionalUsd: 10000,
            fromCost: ok,
            toCost: ok,
            expectedGrossEdgeDecimal: 0.01,
            horizonYears: -1,
          ),
        ),
        throwsA(isA<ToolValidationException>()),
      );
      expect(
        () => evaluateSwapVsHold(
          const SwapEvaluationInput(
            notionalUsd: 10000,
            fromCost: ok,
            toCost: ok,
            expectedGrossEdgeDecimal: 0.01,
            shortTermTaxRate: 24.0, // percent passed instead of decimal
          ),
        ),
        throwsA(isA<ToolValidationException>()),
      );
    });
  });

  group('estimateRebalanceFriction', () {
    test('computes asymmetric per-ticker spread and turnover accurately', () {
      final summary = estimateRebalanceFriction(
        portfolioValueUsd: 100000,
        currentWeights: {'VOO': 0.60, 'NICHE': 0.40},
        targetWeights: {'VOO': 0.50, 'NICHE': 0.50},
        costByTicker: {
          'VOO': TickerExecutionCost.fromTier(
            'VOO',
            LiquidityTier.ultraLiquidEtf, // 1.5 bps
          ),
          'NICHE': TickerExecutionCost.fromTier(
            'NICHE',
            LiquidityTier.smallOrNicheEtf, // 30 bps
          ),
        },
      );

      // Sold $10k VOO ($1.50), bought $10k NICHE ($30.00) -> $31.50 total
      expect(summary.oneWayTurnoverUsd, closeTo(10000.0, 1e-6));
      expect(summary.oneWayTurnoverFraction, closeTo(0.10, 1e-6));
      expect(summary.totalCostUsd, closeTo(31.50, 1e-6));
      expect(summary.totalCostBps, closeTo(3.15, 1e-6));
      expect(summary.breakdown.length, 2);
    });
  });

  group('runPortfolioBacktest perTickerHalfSpreadBps hook', () {
    test('applies per-ticker rebalance spread drag relative to zero cost', () {
      final dates = [
        for (int m = 0; m < 12; m++)
          '2024-${(m + 1).toString().padLeft(2, '0')}',
      ];
      final a = FactorFund(
        ticker: 'A',
        name: 'Asset A',
        returns: [
          for (int i = 0; i < dates.length; i++)
            MonthlyReturnPoint(date: dates[i], ret: i.isEven ? 0.06 : -0.02),
        ],
      );
      final b = FactorFund(
        ticker: 'B',
        name: 'Asset B',
        returns: [
          for (int i = 0; i < dates.length; i++)
            MonthlyReturnPoint(date: dates[i], ret: i.isEven ? -0.02 : 0.06),
        ],
      );

      final zeroCost = runPortfolioBacktest(
        holdings: [a, b],
        weightsPct: {'A': 50.0, 'B': 50.0},
        benchmark: a,
        rebalance: RebalanceFrequency.monthly,
        rebalanceCostBps: 0.0,
      );
      final spreadCost = runPortfolioBacktest(
        holdings: [a, b],
        weightsPct: {'A': 50.0, 'B': 50.0},
        benchmark: a,
        rebalance: RebalanceFrequency.monthly,
        perTickerHalfSpreadBps: {'A': 5.0, 'B': 50.0},
      );

      expect(
        spreadCost.trajectory.last.portfolioValue,
        lessThan(zeroCost.trajectory.last.portfolioValue),
      );
    });
  });
}
