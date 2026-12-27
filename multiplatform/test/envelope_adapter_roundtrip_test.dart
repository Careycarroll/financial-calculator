import 'package:financial_calculator/engine/adapters/balance_sheet_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/black_litterman_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/capm_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/dca_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/dynamic_withdrawal_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/factor_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/factor_xray_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/fixed_income_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/fx_decomposition_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/manager_performance_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/monte_carlo_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/options_stress_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/pca_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/portfolio_backtest_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/portfolio_optimizer_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/regime_switching_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/retirement_fire_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/roth_traditional_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/social_security_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/synthetic_benchmark_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/tactical_allocation_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/tail_risk_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/tax_location_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/tax_loss_harvesting_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/tax_phase2_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/tips_ladder_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/trading_friction_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/tvm_loan_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/valuation_json_adapter.dart';
import 'package:financial_calculator/engine/capm_engine.dart';
import 'package:financial_calculator/engine/factor_engine.dart';
import 'package:financial_calculator/models/tool_io_envelope.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 2 round-trip parity tests: every deterministic engine adapter must
/// produce identical outputs before and after compact-token serialization.
void main() {
  List<String> buildMonths(int count) {
    final out = <String>[];
    var y = 2018;
    var m = 1;
    for (var i = 0; i < count; i++) {
      out.add('$y-${m.toString().padLeft(2, '0')}');
      m++;
      if (m > 12) {
        m = 1;
        y++;
      }
    }
    return out;
  }

  final dates = buildMonths(36);

  FactorFund makeFund(String ticker, List<double> pattern) {
    final returns = <MonthlyReturnPoint>[
      for (var i = 0; i < dates.length; i++)
        MonthlyReturnPoint(date: dates[i], ret: pattern[i % pattern.length]),
    ];
    return FactorFund(
      ticker: ticker,
      name: '$ticker Test Fund',
      returns: returns,
    );
  }

  final eqA = makeFund('VTI', const [0.02, -0.015, 0.03, 0.01, -0.005, 0.025]);
  final eqB = makeFund('VXUS', const [0.012, -0.02, 0.022, 0.008, -0.01, 0.018]);
  final bond = makeFund('BND', const [0.003, 0.005, -0.002, 0.004, 0.006, -0.001]);

  ToolIoEnvelope roundTrip(ToolIoEnvelope env) =>
      ToolIoEnvelope.decodeCompactToken(env.encodeCompactToken());

  test('monte_carlo parameterized round-trip preserves outputs & runId', () {
    final input = ToolIoEnvelope.now(
      tool: 'monte_carlo',
      seed: 123,
      inputs: {
        'initialBalance': 100000.0,
        'horizonYears': 15,
        'numSimulations': 200,
        'model': 'parameterized',
        'expectedAnnualReturn': 0.08,
        'annualVolatility': 0.14,
        'fixedInflationRate': 0.025,
        'useGlidePath': false,
        'useHistoricalInflation': false,
      },
    );

    final direct = runMonteCarloFromEnvelope(input);
    final replayed = runMonteCarloFromEnvelope(roundTrip(input));

    expect(replayed.runId, direct.runId);
    expect(replayed.outputs, direct.outputs);
  });

  test('monte_carlo blockBootstrap preserves historicalAnnualReturns', () {
    final hist = const [0.12, -0.18, 0.21, 0.07, -0.04, 0.15, 0.09, 0.03];
    final input = ToolIoEnvelope.now(
      tool: 'monte_carlo',
      seed: 77,
      inputs: {
        'initialBalance': 50000.0,
        'horizonYears': 10,
        'numSimulations': 150,
        'model': 'blockBootstrap',
        'fixedInflationRate': 0.025,
        'historicalAnnualReturns': hist,
      },
    );

    final decoded = roundTrip(input);
    expect(decoded.inputs['historicalAnnualReturns'], hist);

    final direct = runMonteCarloFromEnvelope(input);
    final replayed = runMonteCarloFromEnvelope(decoded);
    expect(replayed.runId, direct.runId);
    expect(
      replayed.outputs!['medianFinalReal'],
      direct.outputs!['medianFinalReal'],
    );
  });

  test('dca adapter round-trip preserves outputs & runId', () {
    final input = ToolIoEnvelope.now(
      tool: 'dca',
      inputs: {
        'totalCapital': 100000.0,
        'dcaMonths': 12,
        'annualRf': 0.03,
        'cashEarnsRf': true,
      },
    );

    final direct = runDcaFromEnvelope(input, funds: [eqA, bond]);
    final replayed = runDcaFromEnvelope(roundTrip(input), funds: [eqA, bond]);

    expect(replayed.runId, direct.runId);
    expect(replayed.outputs, direct.outputs);
  });

  test('portfolio_backtest adapter round-trip preserves outputs & runId', () {
    final input = ToolIoEnvelope.now(
      tool: 'portfolio_backtest',
      inputs: {
        'initialBalance': 25000.0,
        'rebalance': 'annual',
        'reinvestDividends': true,
        'expenseRatioAnnual': 0.001,
        'rebalanceCostBps': 5.0,
        'includeYtd': true,
      },
    );

    final direct = runPortfolioBacktestFromEnvelope(
      input,
      holdings: [eqA, bond],
      benchmark: eqB,
    );
    final replayed = runPortfolioBacktestFromEnvelope(
      roundTrip(input),
      holdings: [eqA, bond],
      benchmark: eqB,
    );

    expect(replayed.runId, direct.runId);
    expect(replayed.outputs, direct.outputs);
  });

  test('portfolio_backtest adapter forwards perTickerHalfSpreadBps', () {
    final zeroCost = runPortfolioBacktestFromEnvelope(
      ToolIoEnvelope.now(
        tool: 'portfolio_backtest',
        inputs: {
          'initialBalance': 25000.0,
          'rebalance': 'monthly',
          'rebalanceCostBps': 0.0,
        },
      ),
      holdings: [eqA, bond],
      benchmark: eqB,
    );
    final withSpreadsInput = ToolIoEnvelope.now(
      tool: 'portfolio_backtest',
      inputs: {
        'initialBalance': 25000.0,
        'rebalance': 'monthly',
        'rebalanceCostBps': 0.0,
        'perTickerHalfSpreadBps': {eqA.ticker: 10.0, bond.ticker: 40.0},
      },
    );
    final direct = runPortfolioBacktestFromEnvelope(
      withSpreadsInput,
      holdings: [eqA, bond],
      benchmark: eqB,
    );
    final replayed = runPortfolioBacktestFromEnvelope(
      roundTrip(withSpreadsInput),
      holdings: [eqA, bond],
      benchmark: eqB,
    );

    expect(replayed.runId, direct.runId);
    expect(replayed.outputs, direct.outputs);
    final zeroFinal = (zeroCost.outputs!['portfolio'] as Map)['finalBalance'] as double;
    final spreadFinal = (direct.outputs!['portfolio'] as Map)['finalBalance'] as double;
    expect(spreadFinal, lessThan(zeroFinal));
  });

  test('black_litterman adapter round-trip preserves outputs & runId', () {
    final input = ToolIoEnvelope.now(
      tool: 'black_litterman',
      inputs: {
        'riskAversion': 2.5,
        'tau': 0.05,
        'minWeight': 0.0,
        'maxWeight': 1.0,
        'priorWeights': [0.5, 0.3, 0.2],
      },
    );

    final direct = runBlackLittermanFromEnvelope(
      input,
      funds: [eqA, eqB, bond],
    );
    final replayed = runBlackLittermanFromEnvelope(
      roundTrip(input),
      funds: [eqA, eqB, bond],
    );

    expect(replayed.runId, direct.runId);
    expect(replayed.outputs, direct.outputs);
  });

  test('portfolio_optimizer adapter round-trip preserves outputs & runId', () {
    final input = ToolIoEnvelope.now(
      tool: 'portfolio_optimizer',
      inputs: {
        'goal': 'maxSharpe',
        'covEstimator': 'ledoitWolf',
        'riskAversion': 3.0,
        'targetValue': 0.10,
      },
    );

    final direct = runPortfolioOptimizerFromEnvelope(
      input,
      funds: [eqA, eqB, bond],
      benchmark: eqA,
    );
    final replayed = runPortfolioOptimizerFromEnvelope(
      roundTrip(input),
      funds: [eqA, eqB, bond],
      benchmark: eqA,
    );

    expect(replayed.runId, direct.runId);
    expect(replayed.outputs, direct.outputs);
  });

  test('capm adapter round-trip preserves outputs & runId', () {
    final pairs = [
      for (var i = 0; i < dates.length; i++)
        AlignedReturnPair(
          date: dates[i],
          rFund: eqA.returns[i].ret,
          rBench: eqB.returns[i].ret,
        ),
    ];
    final input = ToolIoEnvelope.now(
      tool: 'capm',
      inputs: {'annualRf': 0.03},
    );

    final direct = runCapmFromEnvelope(input, pairs: pairs);
    final replayed = runCapmFromEnvelope(roundTrip(input), pairs: pairs);

    expect(replayed.runId, direct.runId);
    expect(replayed.outputs, direct.outputs);
  });

  test('factor_regression adapter round-trip preserves outputs & runId', () {
    final aligned = [
      for (var i = 0; i < dates.length; i++)
        AlignedFactorPoint(
          date: dates[i],
          fundReturn: eqA.returns[i].ret,
          rf: 0.002,
          fundExcess: eqA.returns[i].ret - 0.002,
          factors: FactorObservation(
            date: dates[i],
            mktRf: ((i * 5) % 11 - 5) * 0.006,
            smb: ((i * 7) % 13 - 6) * 0.003,
            hml: ((i * 3) % 7 - 3) * 0.004,
            rmw: 0.001,
            cma: -0.001,
            mom: 0.002,
            rf: 0.002,
          ),
        ),
    ];
    final input = ToolIoEnvelope.now(
      tool: 'factor_regression',
      inputs: {
        'model': 'ff3',
        'factorKeys': ['mkt_rf', 'smb', 'hml'],
      },
    );

    final direct = runFactorRegressionFromEnvelope(input, alignedData: aligned);
    final replayed = runFactorRegressionFromEnvelope(
      roundTrip(input),
      alignedData: aligned,
    );

    expect(replayed.runId, direct.runId);
    expect(replayed.outputs, direct.outputs);
  });

  test('asOfDate survives compact-token round-trip with identical trimmed outputs', () {
    final input = ToolIoEnvelope.now(
      tool: 'portfolio_backtest',
      asOfDate: '2019-12',
      inputs: {
        'initialBalance': 10000.0,
        'rebalance': 'annual',
      },
    );

    final decoded = roundTrip(input);
    expect(decoded.asOfDate, '2019-12');
    final direct = runPortfolioBacktestFromEnvelope(
      input,
      holdings: [eqA, bond],
      benchmark: eqB,
    );
    final replayed = runPortfolioBacktestFromEnvelope(
      decoded,
      holdings: [eqA, bond],
      benchmark: eqB,
    );

    expect(replayed.runId, direct.runId);
    expect(replayed.asOfDate, '2019-12');
    expect(replayed.outputs!['months'], 24);
    expect(replayed.outputs, direct.outputs);
  });

  test('Wave 4A scalar adapters round-trip compact tokens with identical runId & outputs', () {
    final cases = <(String, Map<String, dynamic>, ToolIoEnvelope Function(ToolIoEnvelope))>[
      ('fixed_income', {'faceValue': 1000.0, 'couponRate': 0.045, 'ytm': 0.048, 'ladderPreset': 'ladder1_5_10'}, runFixedIncomeFromEnvelope),
      ('options_stress', {'strategy': 'ironCondor', 'spot': 100.0, 'strike': 100.0, 'spreadWidth': 5.0, 'daysToExpiry': 45.0, 'ivPct': 24.0}, runOptionsStressFromEnvelope),
      ('retirement_fire', {'currentAge': 35, 'retirementAge': 60, 'simulations': 200, 'swrPct': 4.0}, runRetirementFireFromEnvelope),
      ('roth_traditional', {'yearsToRetirement': 25, 'annualContribution': 15000.0, 'grossIncome': 140000.0, 'filingStatus': 'marriedJoint'}, runRothTraditionalFromEnvelope),
      ('tax_location', {'rothDollars': 100000.0, 'traditionalDollars': 300000.0, 'taxableDollars': 200000.0, 'includeNiit': true}, runTaxLocationFromEnvelope),
      ('tax_phase2', {'mode': 'both', 'startingTraditional': 500000.0, 'gapYears': 5, 'horizonYears': 10}, runTaxPhase2FromEnvelope),
      ('social_security', {'mode': 'married', 'primaryCurrentAge': 60, 'primaryMonthlyPia': 3200.0, 'spouseCurrentAge': 58, 'spouseMonthlyPia': 1800.0}, runSocialSecurityFromEnvelope),
      ('tips_ladder', {'targetAnnualRealSpend': 60000.0, 'ladderYears': 12, 'flatRealYieldPct': 2.0, 'couponRatePct': 1.25}, runTipsLadderFromEnvelope),
      ('balance_sheet', {'liquidAccounts': [{'name': 'Cash', 'balance': 50000.0}]}, runBalanceSheetFromEnvelope),
      ('fx_decomposition', {'fredPairId': 'DEXJPUS', 'hedgeRatio': 0.5}, runFxDecompositionFromEnvelope),
      ('tax_loss_harvesting', {'harvestDate': '2026-12-27', 'minLossDollars': 100.0}, runTaxLossHarvestingFromEnvelope),
      ('tvm_loan', {'mode': 'all', 'cashFlows': [-100000.0, 30000.0, 40000.0, 50000.0], 'principal': 350000.0}, runTvmLoanFromEnvelope),
      ('valuation', {'mode': 'both', 'sharePrice': 150.0, 'fcfPerShare': 7.5, 'revenue': 1000.0}, runValuationFromEnvelope),
    ];

    for (final (toolId, inputs, runFn) in cases) {
      final env = ToolIoEnvelope.now(tool: toolId, inputs: inputs);
      final direct = runFn(env);
      final replayed = runFn(roundTrip(env));
      expect(replayed.runId, direct.runId, reason: '$toolId runId mismatch');
      expect(replayed.outputs, direct.outputs, reason: '$toolId outputs mismatch');
    }
  });

  test('Wave 4B adapters round-trip compact tokens with identical runId & outputs', () {
    final pcaInput = ToolIoEnvelope.now(
      tool: 'pca',
      inputs: {'mode': 'covariance', 'maxMonths': 24},
    );
    final pcaDirect = runPcaFromEnvelope(pcaInput, funds: [eqA, eqB, bond]);
    final pcaReplay = runPcaFromEnvelope(
      roundTrip(pcaInput),
      funds: [eqA, eqB, bond],
    );
    expect(pcaReplay.runId, pcaDirect.runId);
    expect(pcaReplay.outputs, pcaDirect.outputs);
    expect(pcaDirect.outputs!['sampleMonths'], 24);

    final tacInput = ToolIoEnvelope.now(
      tool: 'tactical_allocation',
      inputs: {
        'model': 'movingAverage',
        'maType': 'ema',
        'lookbackMonths': 6,
        'compareAllModels': true,
        'includeSeries': true,
      },
    );
    final tacDirect = runTacticalAllocationFromEnvelope(
      tacInput,
      riskFunds: [eqA, eqB],
      safeHavenFund: bond,
      benchmark: eqA,
    );
    final tacReplay = runTacticalAllocationFromEnvelope(
      roundTrip(tacInput),
      riskFunds: [eqA, eqB],
      safeHavenFund: bond,
      benchmark: eqA,
    );
    expect(tacReplay.runId, tacDirect.runId);
    expect(tacReplay.outputs, tacDirect.outputs);

    final mgrInput = ToolIoEnvelope.now(
      tool: 'manager_performance',
      inputs: {
        'annualRf': 0.03,
        'rollingMonths': 12,
        'includeSeries': true,
        'targetBetas': [1.0, 0.2],
        'candidateBetas': [
          [1.0, 0.8, 0.0],
          [0.0, 0.5, 0.1],
        ],
        'candidateTickers': ['VTI', 'AVUV', 'BND'],
      },
    );
    final mgrDirect = runManagerPerformanceFromEnvelope(
      mgrInput,
      manager: eqA,
      benchmark: eqB,
    );
    final mgrReplay = runManagerPerformanceFromEnvelope(
      roundTrip(mgrInput),
      manager: eqA,
      benchmark: eqB,
    );
    expect(mgrReplay.runId, mgrDirect.runId);
    expect(mgrReplay.outputs, mgrDirect.outputs);
    expect(mgrDirect.outputs!['exposureMatch'], isNotNull);

    final fricInput = ToolIoEnvelope.now(
      tool: 'trading_friction',
      inputs: {
        'mode': 'both',
        'notionalUsd': 100000.0,
        'accountType': 'taxable',
        'unrealizedGainFraction': 0.2,
        'expectedGrossEdgeDecimal': 0.04,
        'portfolioValueUsd': 100000.0,
        'currentWeights': {'VTI': 0.65, 'BND': 0.35},
        'targetWeights': {'VTI': 0.60, 'BND': 0.40},
        'costByTicker': {
          'VTI': {'tier': 'ultraLiquidEtf'},
        },
      },
    );
    final fricDirect = runTradingFrictionFromEnvelope(fricInput);
    final fricReplay = runTradingFrictionFromEnvelope(roundTrip(fricInput));
    expect(fricReplay.runId, fricDirect.runId);
    expect(fricReplay.outputs, fricDirect.outputs);
  });

  test('Wave 4C adapters round-trip compact tokens with identical runId & outputs', () {
    final dwInput = ToolIoEnvelope.now(
      tool: 'dynamic_withdrawal',
      seed: 99,
      inputs: {
        'initialBalance': 1000000.0,
        'horizonYears': 20,
        'simulations': 150,
        'strategy': 'guytonKlinger',
        'mortalityTable': 'jointLastSurvivor',
        'secondStartAge': 63,
        'compareAllStrategies': true,
        'includeSequenceOfReturns': true,
      },
    );
    final dwDirect = runDynamicWithdrawalFromEnvelope(dwInput);
    final dwReplay = runDynamicWithdrawalFromEnvelope(roundTrip(dwInput));
    expect(dwReplay.runId, dwDirect.runId);
    expect(dwReplay.outputs, dwDirect.outputs);
    expect(dwDirect.outputs!['sequenceOfReturns'], isNotNull);

    final rsInput = ToolIoEnvelope.now(
      tool: 'regime_switching',
      seed: 55,
      inputs: {
        'initialBalance': 250000.0,
        'equityWeight': 0.60,
        'bondWeight': 0.30,
        'cashWeight': 0.10,
        'horizonMonths': 60,
        'simulations': 150,
        'scriptedPhases': [
          {'regime': 'liquidityCrunch', 'months': 6, 'equityShockZ': -1.0},
          {'regime': 'stagflation', 'months': 12},
        ],
        'includeScriptedSeries': true,
      },
    );
    final rsDirect = runRegimeSwitchingFromEnvelope(rsInput);
    final rsReplay = runRegimeSwitchingFromEnvelope(roundTrip(rsInput));
    expect(rsReplay.runId, rsDirect.runId);
    expect(rsReplay.outputs, rsDirect.outputs);
    expect(rsDirect.outputs!['deterministicStress'], isNotNull);

    final trInput = ToolIoEnvelope.now(
      tool: 'tail_risk',
      seed: 31,
      inputs: {
        'weightsPct': {'VTI': 60.0, 'BND': 40.0},
        'bootstrapIterations': 200,
        'includeCopula': true,
        'copulaType': 'gaussian',
        'copulaSimulations': 300,
      },
    );
    final trDirect = runTailRiskFromEnvelope(trInput, funds: [eqA, bond]);
    final trReplay = runTailRiskFromEnvelope(
      roundTrip(trInput),
      funds: [eqA, bond],
    );
    expect(trReplay.runId, trDirect.runId);
    expect(trReplay.outputs, trDirect.outputs);
    // Gaussian copula infinity df must be omitted cleanly.
    expect(
      (trDirect.outputs!['copula'] as Map).containsKey('degreesOfFreedom'),
      isFalse,
    );

    final ffSeries = [
      for (var i = 0; i < dates.length; i++)
        FactorObservation(
          date: dates[i],
          mktRf: ((i * 5) % 11 - 5) * 0.006,
          smb: ((i * 7) % 13 - 6) * 0.003,
          hml: ((i * 3) % 7 - 3) * 0.004,
          rmw: ((i * 2) % 5 - 2) * 0.002,
          cma: ((i * 4) % 9 - 4) * 0.002,
          mom: ((i * 3) % 11 - 5) * 0.003,
          rf: 0.002,
        ),
    ];

    final sbBasketInput = ToolIoEnvelope.now(
      tool: 'synthetic_benchmark',
      inputs: {
        'id': 'SYNTH_EX',
        'kind': 'weightedBasket',
        'weightingScheme': 'equalWeight',
        'excludeMag7': true,
        'rebalance': 'quarterly',
        'rebalanceCostBps': 5.0,
        'annualFeeBps': 10.0,
        'includeSeries': true,
      },
    );
    final sbDirect = runSyntheticBenchmarkFromEnvelope(
      sbBasketInput,
      universeFunds: [eqA, eqB, bond],
      factorSeries: ffSeries,
    );
    final sbReplay = runSyntheticBenchmarkFromEnvelope(
      roundTrip(sbBasketInput),
      universeFunds: [eqA, eqB, bond],
      factorSeries: ffSeries,
    );
    expect(sbReplay.runId, sbDirect.runId);
    expect(sbReplay.outputs, sbDirect.outputs);

    final sbCpiFallback = runSyntheticBenchmarkFromEnvelope(
      ToolIoEnvelope.now(
        tool: 'synthetic_benchmark',
        inputs: {
          'id': 'CPI_PLUS_4',
          'kind': 'inflationPlusSpread',
          'spreadAnnual': 0.04,
          'defaultAnnualInflation': 0.025,
        },
      ),
      factorSeries: ffSeries,
    );
    expect(
      sbCpiFallback.warnings.any((w) => w.code == 'synthetic_inflation_fallback'),
      isTrue,
    );

    final fxInput = ToolIoEnvelope.now(
      tool: 'factor_xray',
      inputs: {
        'weightsPct': {'VTI': 60.0, 'VXUS': 40.0},
        'benchmarkWeightsPct': {'VTI': 100.0},
        'holdings': {
          'VTI': {
            'source': 'Sample / Illustrative Holdings',
            'holdings': [
              {'ticker': 'AAPL', 'name': 'Apple', 'weight': 0.25, 'sector': 'Tech'},
              {'ticker': 'MSFT', 'name': 'Microsoft', 'weight': 0.20, 'sector': 'Tech'},
            ],
          },
          'VXUS': {
            'source': 'Sample / Illustrative Holdings',
            'holdings': [
              {'ticker': 'AAPL', 'name': 'Apple', 'weight': 0.15, 'sector': 'Tech'},
              {'ticker': 'NESN', 'name': 'Nestle', 'weight': 0.20, 'sector': 'Staples'},
            ],
          },
        },
      },
    );
    final fxDirect = runFactorXrayFromEnvelope(
      fxInput,
      funds: [eqA, eqB],
      factorSeries: ffSeries,
    );
    final fxReplay = runFactorXrayFromEnvelope(
      roundTrip(fxInput),
      funds: [eqA, eqB],
      factorSeries: ffSeries,
    );
    expect(fxReplay.runId, fxDirect.runId);
    expect(fxReplay.outputs, fxDirect.outputs);
    expect(
      fxDirect.warnings.any((w) => w.code == 'partialDisclosure'),
      isTrue,
    );
    expect(fxDirect.outputs!['benchmarkComparison'], isNotNull);
  });
}
