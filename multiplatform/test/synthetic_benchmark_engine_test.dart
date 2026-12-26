import 'dart:math' as math;

import 'package:financial_calculator/engine/factor_engine.dart';
import 'package:financial_calculator/engine/manager_matching_engine.dart';
import 'package:financial_calculator/engine/portfolio_backtest_engine.dart';
import 'package:financial_calculator/engine/synthetic_benchmark_engine.dart';
import 'package:financial_calculator/models/saved_portfolio.dart';
import 'package:financial_calculator/models/tool_validation.dart';
import 'package:flutter_test/flutter_test.dart';

FactorFund _seriesFund(String ticker, List<double> rets, {int startYear = 2023}) {
  return FactorFund(
    ticker: ticker,
    name: ticker,
    returns: [
      for (int i = 0; i < rets.length; i++)
        MonthlyReturnPoint(
          date:
              '${startYear + (i ~/ 12)}-${((i % 12) + 1).toString().padLeft(2, '0')}',
          ret: rets[i],
        ),
    ],
  );
}

void main() {
  group('weightedBasket & rebalancing', () {
    test('equalWeightExTickers excludes Mag7, warns on absent tickers, and rebalances quarterly', () {
      final funds = [
        _seriesFund('AAPL', [0.10, 0.10, 0.10, 0.10]),
        _seriesFund('MSFT', [0.10, 0.10, 0.10, 0.10]),
        // Included pair: JPM grows fast while XOM stays flat so drift forces turnover at Mar (index 2).
        _seriesFund('JPM', [0.20, 0.00, 0.00, 0.10]),
        _seriesFund('XOM', [0.00, 0.00, 0.00, 0.00]),
      ];

      final spec = SyntheticBenchmarkSpec.equalWeightExTickers(
        universeTickers: ['AAPL', 'MSFT', 'JPM', 'XOM'],
        excludedTickers: kMag7Tickers,
        rebalance: RebalanceFrequency.quarterly,
      );
      final res = buildSyntheticBenchmark(spec: spec, universeFunds: funds);

      // JPM/XOM start 0.5/0.5.
      // M0 (2023-01): JPM -> 0.6, XOM -> 0.5, total 1.1 (+10%)
      // M1 (2023-02): unchanged (0%)
      // M2 (2023-03, quarterly): rebalances 0.6/1.1 vs 0.5 => one-way turnover = (0.6/1.1 - 0.5)
      // M3 (2023-04): JPM +10% => 0.55*1.1 + 0.55 = 1.155 (+5%)
      expect(res.sampleMonths, 4);
      expect(res.fund.returns[0].ret, closeTo(0.10, 1e-12));
      expect(res.fund.returns[1].ret, closeTo(0.00, 1e-12));
      expect(res.fund.returns[2].ret, closeTo(0.00, 1e-12));
      expect(res.fund.returns[3].ret, closeTo(0.05, 1e-12));
      expect(res.rebalanceCount, 1);
      final expectedTau = (0.6 / 1.1) - 0.5;
      expect(res.totalOneWayTurnover, closeTo(expectedTau, 1e-12));
      expect(res.finalWeights.keys.toSet(), {'JPM', 'XOM'});
      // Final drifted weight after +10% on JPM in M3: 0.55 / 1.05
      expect(res.finalWeights['JPM'], closeTo(0.55 / 1.05, 1e-12));
      // NVDA/AMZN/etc. were not in the universe so warnings are emitted.
      expect(res.warnings, isNotEmpty);
    });

    test('supports all RebalanceFrequency modes and exact rebalanceCostBps / annualFeeBps math', () {
      final funds = [
        _seriesFund('A', List<double>.generate(24, (i) => i.isEven ? 0.12 : -0.04)),
        _seriesFund('B', List<double>.filled(24, 0.005)),
      ];
      final plan = prepareBenchmarkBuildPlan(funds: funds);

      for (final freq in RebalanceFrequency.values) {
        final spec = SyntheticBenchmarkSpec(
          id: 'TEST_${freq.name.toUpperCase()}',
          name: freq.label,
          kind: SyntheticBenchmarkKind.weightedBasket,
          weights: const {'A': 0.5, 'B': 0.5},
          rebalance: freq,
        );
        final res = buildBenchmarkFromPlan(plan: plan, spec: spec);
        expect(res.sampleMonths, 24);
        if (freq == RebalanceFrequency.none) {
          expect(res.rebalanceCount, 0);
          expect(res.totalOneWayTurnover, 0.0);
        } else if (freq == RebalanceFrequency.monthly) {
          expect(res.rebalanceCount, 23);
        } else if (freq == RebalanceFrequency.quarterly) {
          // 24 months (2023-2024) has 8 quarter-ends: idx 2,5,8,11,14,17,20,23
          expect(res.rebalanceCount, 8);
        } else if (freq == RebalanceFrequency.semiAnnual) {
          expect(res.rebalanceCount, 4);
        } else if (freq == RebalanceFrequency.annual) {
          expect(res.rebalanceCount, 2);
        }
      }

      // Cost & fee drag check: 100 bps round-trip (= 1% per one-way turnover dollar)
      // and 120 bps annual fee over 12 months.
      final oneYearPlan = prepareBenchmarkBuildPlan(
        funds: [
          _seriesFund('A', List<double>.filled(12, 0.10)),
          _seriesFund('B', List<double>.filled(12, 0.00)),
        ],
      );
      final noCost = buildBenchmarkFromPlan(
        plan: oneYearPlan,
        spec: const SyntheticBenchmarkSpec(
          id: 'NOCOST',
          name: 'No Cost',
          kind: SyntheticBenchmarkKind.weightedBasket,
          weights: {'A': 0.5, 'B': 0.5},
          rebalance: RebalanceFrequency.annual,
        ),
      );
      final withCostAndFee = buildBenchmarkFromPlan(
        plan: oneYearPlan,
        spec: const SyntheticBenchmarkSpec(
          id: 'WITHCOST',
          name: 'With Cost',
          kind: SyntheticBenchmarkKind.weightedBasket,
          weights: {'A': 0.5, 'B': 0.5},
          rebalance: RebalanceFrequency.annual,
          rebalanceCostBps: 100.0,
          annualFeeBps: 120.0,
        ),
      );
      expect(withCostAndFee.totalFeeDrag, closeTo(0.012, 1e-12));
      expect(
        withCostAndFee.totalCostDrag,
        closeTo(noCost.totalOneWayTurnover * 0.01, 1e-12),
      );
      expect(
        1.0 + withCostAndFee.totalReturn,
        closeTo(
          (1.0 + noCost.totalReturn) *
              (1.0 - withCostAndFee.totalFeeDrag) *
              (1.0 - withCostAndFee.totalCostDrag),
          1e-10,
        ),
      );
    });

    test('dynamicAvailable preserves early history when a constituent launches later', () {
      final oldFund = _seriesFund('OLD', [0.02, 0.02, 0.02, 0.02], startYear: 2023);
      final lateFund = FactorFund(
        ticker: 'LATE',
        name: 'Late IPO',
        returns: const [
          MonthlyReturnPoint(date: '2023-03', ret: 0.10),
          MonthlyReturnPoint(date: '2023-04', ret: 0.10),
        ],
      );

      final commonRes = buildSyntheticBenchmark(
        spec: const SyntheticBenchmarkSpec(
          id: 'COMMON',
          name: 'Common',
          kind: SyntheticBenchmarkKind.weightedBasket,
          tickers: ['OLD', 'LATE'],
          weightingScheme: BasketWeightingScheme.equalWeight,
          missingHistoryPolicy: MissingHistoryPolicy.commonWindow,
          rebalance: RebalanceFrequency.monthly,
        ),
        universeFunds: [oldFund, lateFund],
      );
      expect(commonRes.sampleMonths, 2);

      final dynRes = buildSyntheticBenchmark(
        spec: const SyntheticBenchmarkSpec(
          id: 'DYN',
          name: 'Dynamic',
          kind: SyntheticBenchmarkKind.weightedBasket,
          tickers: ['OLD', 'LATE'],
          weightingScheme: BasketWeightingScheme.equalWeight,
          missingHistoryPolicy: MissingHistoryPolicy.dynamicAvailable,
          rebalance: RebalanceFrequency.monthly,
        ),
        universeFunds: [oldFund, lateFund],
      );
      expect(dynRes.sampleMonths, 4);
      expect(dynRes.activeAssetCounts, [1, 1, 2, 2]);
      expect(dynRes.fund.returns[0].ret, closeTo(0.02, 1e-12));
      expect(dynRes.fund.returns[2].ret, closeTo(0.06, 1e-12));
      expect(dynRes.warnings, isNotEmpty);
    });

    test('monthly zero-cost fast path matches sleeve simulation identically', () {
      final funds = [
        _seriesFund('A', [0.03, -0.02, 0.05, 0.01]),
        _seriesFund('B', [0.01, 0.02, -0.01, 0.005]),
      ];
      final plan = prepareBenchmarkBuildPlan(funds: funds);
      final fast = buildBenchmarkFromPlan(
        plan: plan,
        spec: const SyntheticBenchmarkSpec(
          id: 'FAST',
          name: 'Fast Monthly',
          kind: SyntheticBenchmarkKind.weightedBasket,
          weights: {'A': 0.6, 'B': 0.4},
          rebalance: RebalanceFrequency.monthly,
          rebalanceCostBps: 0.0,
        ),
      );
      for (int i = 0; i < 4; i++) {
        final expected = 0.6 * funds[0].returns[i].ret + 0.4 * funds[1].returns[i].ret;
        expect(fast.fund.returns[i].ret, closeTo(expected, 1e-12));
      }
    });
  });

  group('Inflation, Risk-Free, and Composite benchmarks', () {
    test('builds CPI + 4% from index levels with geometric/additive rules and lag rollover', () {
      final levels = const [
        IndexLevelObservation(date: '2024-11', level: 100.0),
        IndexLevelObservation(date: '2024-12', level: 100.5), // +0.5%
        IndexLevelObservation(date: '2025-01', level: 101.0025), // +0.5%
      ];
      final mom = buildMonthlyInflationFromIndexLevel(levels);
      expect(mom, hasLength(2));
      expect(mom[0].monthlyRate, closeTo(0.005, 1e-12));
      expect(mom[1].monthlyRate, closeTo(0.005, 1e-12));

      final geo = buildSyntheticBenchmark(
        spec: SyntheticBenchmarkSpec.cpiPlusSpread(
          spreadAnnual: 0.04,
          compounding: SpreadCompounding.geometric,
          lagMonths: 1, // 2024-12 rolls over to 2025-01!
        ),
        inflationSeries: mom,
      );
      expect(geo.startDate, '2025-01');
      expect(geo.endDate, '2025-02');
      final expectedGeo = 1.005 * math.pow(1.04, 1.0 / 12.0).toDouble() - 1.0;
      expect(geo.fund.returns[0].ret, closeTo(expectedGeo, 1e-12));

      final add = buildSyntheticBenchmark(
        spec: SyntheticBenchmarkSpec.cpiPlusSpread(
          spreadAnnual: 0.04,
          compounding: SpreadCompounding.additive,
        ),
        inflationSeries: mom,
      );
      expect(add.fund.returns[0].ret, closeTo(0.005 + 0.04 / 12.0, 1e-12));
    });

    test('builds Risk-Free + spread directly from FactorObservation.rf', () {
      final factors = [
        for (int i = 0; i < 12; i++)
          FactorObservation(
            date: '2024-${(i + 1).toString().padLeft(2, '0')}',
            mktRf: 0.01,
            smb: 0.0,
            hml: 0.0,
            rmw: 0.0,
            cma: 0.0,
            mom: 0.0,
            rf: 0.004,
          ),
      ];
      final res = buildSyntheticBenchmark(
        spec: SyntheticBenchmarkSpec.riskFreePlusSpread(spreadAnnual: 0.03),
        factorSeries: factors,
      );
      final expected = 1.004 * math.pow(1.03, 1.0 / 12.0).toDouble() - 1.0;
      expect(res.sampleMonths, 12);
      expect(res.fund.returns.first.ret, closeTo(expected, 1e-12));
    });

    test('evaluates compositeBlend of ex-Mag7 + CPI+4% and guards max nesting depth', () {
      final eq = _seriesFund('JPM', List<double>.filled(12, 0.01), startYear: 2024);
      final inflation = [
        for (int i = 0; i < 12; i++)
          InflationObservation(
            date: '2024-${(i + 1).toString().padLeft(2, '0')}',
            monthlyRate: 0.002,
          ),
      ];
      final compSpec = SyntheticBenchmarkSpec(
        id: 'BLEND_70_30',
        name: '70% ex-Mag7 / 30% CPI+4%',
        kind: SyntheticBenchmarkKind.compositeBlend,
        weights: const {'EX_M7': 0.70, 'CPI4': 0.30},
        rebalance: RebalanceFrequency.monthly,
        childSpecs: [
          SyntheticBenchmarkSpec.equalWeightExTickers(
            id: 'EX_M7',
            universeTickers: const ['AAPL', 'JPM'],
            rebalance: RebalanceFrequency.monthly,
          ),
          SyntheticBenchmarkSpec.cpiPlusSpread(
            id: 'CPI4',
            spreadAnnual: 0.04,
            compounding: SpreadCompounding.additive,
          ),
        ],
      );
      final res = buildSyntheticBenchmark(
        spec: compSpec,
        universeFunds: [_seriesFund('AAPL', List<double>.filled(12, 0.05), startYear: 2024), eq],
        inflationSeries: inflation,
      );
      final expected = 0.70 * 0.01 + 0.30 * (0.002 + 0.04 / 12.0);
      expect(res.sampleMonths, 12);
      expect(res.fund.returns.first.ret, closeTo(expected, 1e-12));

      // Depth guard (> 6 nested composites).
      SyntheticBenchmarkSpec deep = const SyntheticBenchmarkSpec(
        id: 'LEAF',
        name: 'Leaf',
        kind: SyntheticBenchmarkKind.weightedBasket,
        weights: {'JPM': 1.0},
      );
      for (int d = 0; d < 7; d++) {
        deep = SyntheticBenchmarkSpec(
          id: 'D$d',
          name: 'Depth $d',
          kind: SyntheticBenchmarkKind.compositeBlend,
          weights: {deep.id: 1.0},
          childSpecs: [deep],
        );
      }
      expect(
        () => buildSyntheticBenchmark(spec: deep, universeFunds: [eq]),
        throwsA(isA<ToolValidationException>()),
      );
    });
  });

  group('Serialization, SavedPortfolio & engine interoperability', () {
    test('round-trips toJson/fromJson for all spec kinds and merges SavedPortfolio duplicates', () {
      final portfolio = SavedPortfolio(
        id: 'core',
        name: 'Core Mix',
        holdings: const [
          PortfolioHolding(ticker: 'vti', weightPct: 40),
          PortfolioHolding(ticker: 'VTI', weightPct: 20),
          PortfolioHolding(ticker: 'BND', weightPct: 40),
        ],
        updatedAt: DateTime.utc(2026, 12, 26),
      );
      final spec = SyntheticBenchmarkSpec.fromSavedPortfolio(
        portfolio,
        excludedTickers: {'TSLA'},
      );
      final decoded = SyntheticBenchmarkSpec.fromJson(spec.toJson());
      expect(decoded.id, spec.id);
      expect(decoded.kind, SyntheticBenchmarkKind.weightedBasket);
      expect(decoded.weights['VTI'], closeTo(0.60, 1e-12));
      expect(decoded.weights['BND'], closeTo(0.40, 1e-12));
      expect(decoded.excludedTickers, {'TSLA'});

      final cpi = SyntheticBenchmarkSpec.cpiPlusSpread(spreadAnnual: 0.04, lagMonths: 2);
      final cpiDecoded = SyntheticBenchmarkSpec.fromJson(cpi.toJson());
      expect(cpiDecoded.kind, SyntheticBenchmarkKind.inflationPlusSpread);
      expect(cpiDecoded.spreadAnnual, closeTo(0.04, 1e-12));
      expect(cpiDecoded.lagMonths, 2);
    });

    test('built FactorFund drops cleanly into analyzeManagerPerformance', () {
      final bench = buildSyntheticBenchmark(
        spec: SyntheticBenchmarkSpec.equalWeightExTickers(
          universeTickers: const ['A', 'B'],
          excludedTickers: const {},
          rebalance: RebalanceFrequency.quarterly,
        ),
        universeFunds: [
          _seriesFund('A', [for (int i = 0; i < 24; i++) i.isEven ? 0.03 : -0.01]),
          _seriesFund('B', [for (int i = 0; i < 24; i++) i.isEven ? 0.01 : 0.005]),
        ],
      );
      final manager = _seriesFund('MGR', [for (int i = 0; i < 24; i++) i.isEven ? 0.035 : -0.005]);
      final analysis = analyzeManagerPerformance(manager, bench.fund);
      expect(analysis.series, hasLength(24));
      expect(analysis.trailing, isNotEmpty);
    });
  });

  group('Validation guards', () {
    test('rejects excluding all assets, bad weights sum, missing CPI, negative bps/lag, inverted dates', () {
      final f = _seriesFund('AAPL', [0.01, 0.02]);

      expect(
        () => buildSyntheticBenchmark(
          spec: SyntheticBenchmarkSpec.equalWeightExTickers(
            universeTickers: const ['AAPL'],
            excludedTickers: kMag7Tickers,
          ),
          universeFunds: [f],
        ),
        throwsA(isA<ToolValidationException>().having(
          (e) => e.code,
          'code',
          ToolErrorCodes.insufficientAssets,
        )),
      );
      expect(
        () => buildSyntheticBenchmark(
          spec: const SyntheticBenchmarkSpec(
            id: 'BADSUM',
            name: 'Bad Sum',
            kind: SyntheticBenchmarkKind.weightedBasket,
            weights: {'AAPL': 0.5},
          ),
          universeFunds: [f],
        ),
        throwsA(isA<ToolValidationException>().having(
          (e) => e.code,
          'code',
          ToolErrorCodes.weightsSumInvalid,
        )),
      );
      expect(
        () => buildSyntheticBenchmark(
          spec: SyntheticBenchmarkSpec.cpiPlusSpread(spreadAnnual: 0.04),
        ),
        throwsA(isA<ToolValidationException>().having(
          (e) => e.code,
          'code',
          ToolErrorCodes.insufficientObservations,
        )),
      );
      expect(
        () => buildSyntheticBenchmark(
          spec: SyntheticBenchmarkSpec.cpiPlusSpread(spreadAnnual: 0.04, lagMonths: -1),
          inflationSeries: const [InflationObservation(date: '2024-01', monthlyRate: 0.002)],
        ),
        throwsA(isA<ToolValidationException>()),
      );
      expect(
        () => buildSyntheticBenchmark(
          spec: const SyntheticBenchmarkSpec(
            id: 'NEGCOST',
            name: 'Neg Cost',
            kind: SyntheticBenchmarkKind.weightedBasket,
            weights: {'AAPL': 1.0},
            rebalanceCostBps: -5.0,
          ),
          universeFunds: [f],
        ),
        throwsA(isA<ToolValidationException>()),
      );
      expect(
        () => prepareBenchmarkBuildPlan(
          funds: [f],
          startDate: '2025-01',
          endDate: '2024-01',
        ),
        throwsA(isA<ToolValidationException>().having(
          (e) => e.code,
          'code',
          ToolErrorCodes.invertedDateRange,
        )),
      );
    });
  });
}
