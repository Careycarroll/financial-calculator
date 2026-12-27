import 'dart:convert';

/// Pure-Dart registry of canonical example `inputs` payloads and MCP/CLI
/// JSON Schema descriptors shared between `ToolJsonIoDialog`, the headless CLI,
/// and the stdio MCP server (#231).
const Map<String, Map<String, dynamic>> kToolExampleInputs = {
  'monte_carlo': {
    'initialBalance': 100000,
    'horizonYears': 30,
    'numSimulations': 5000,
    'model': 'parameterized',
    'expectedAnnualReturn': 0.09,
    'annualVolatility': 0.15,
    'fixedInflationRate': 0.025,
    'useGlidePath': false,
    'useHistoricalInflation': false,
  },
  'dca': {
    'totalCapital': 100000,
    'dcaMonths': 12,
    'annualRf': 0.03,
    'cashEarnsRf': true,
  },
  'portfolio_backtest': {
    'initialBalance': 10000,
    'rebalance': 'annual',
    'reinvestDividends': true,
    'expenseRatioAnnual': 0.0,
    'rebalanceCostBps': 0.0,
    'includeYtd': true,
  },
  'black_litterman': {
    'riskAversion': 2.5,
    'tau': 0.05,
    'minWeight': 0.0,
    'maxWeight': 1.0,
  },
  'portfolio_optimizer': {
    'goal': 'maxSharpe',
    'covEstimator': 'ledoitWolf',
    'riskAversion': 3.0,
    'targetValue': 0.10,
  },
  'capm': {
    'benchmarkTicker': 'MKT',
    'annualRf': 0.03,
  },
  'factor_regression': {
    'model': 'ff5',
    'rollingMonths': 36,
    'factorKeys': ['mkt_rf', 'smb', 'hml', 'rmw', 'cma'],
  },
  'fixed_income': {
    'faceValue': 1000,
    'couponRate': 0.045,
    'ytm': 0.048,
    'maturityYears': 10,
    'inflationRate': 0.025,
    'frequency': 'semiAnnual',
    'curvePreset': 'normal',
    'taxTreatment': 'treasury',
    'fedTaxRate': 0.24,
    'stateTaxRate': 0.05,
    'holdingYears': 5,
    'reinvestmentRate': 0.04,
    'exitYield': 0.045,
    'ladderPreset': 'single',
  },
  'options_stress': {
    'strategy': 'bullCallSpread',
    'spot': 100,
    'strike': 100,
    'spreadWidth': 5,
    'daysToExpiry': 30,
    'ivPct': 22.0,
    'rfPct': 4.5,
    'stressScenario': 'gfc2008',
    'portfolioValue': 100000,
    'equityWeightPct': 60.0,
    'annualRecoveryReturnPct': 8.0,
  },
  'retirement_fire': {
    'currentAge': 35,
    'retirementAge': 60,
    'lifeExpectancy': 90,
    'annualIncome': 150000,
    'annualExpenses': 60000,
    'currentSavings': 200000,
    'monthlyContribution': 2500,
    'expectedNominalReturnPct': 8.0,
    'inflationPct': 2.5,
    'swrPct': 4.0,
    'annualVolPct': 14.0,
    'simulations': 400,
    'guardrailBandPct': 20.0,
    'socialSecurityAnnual': 24000,
    'ssStartAge': 67,
  },
  'roth_traditional': {
    'yearsToRetirement': 25,
    'annualContribution': 15000,
    'grossIncome': 140000,
    'filingStatus': 'single',
    'stateTaxPct': 5.0,
    'retirementEffectiveTaxPct': 18.0,
    'expectedNominalReturnPct': 7.5,
    'inflationPct': 2.5,
    'sideAccountCapGainsTaxPct': 15.0,
    'investTaxSavings': true,
  },
  'tax_location': {
    'rothDollars': 100000,
    'traditionalDollars': 300000,
    'taxableDollars': 200000,
    'fedOrdinaryPct': 24.0,
    'fedLtcgPct': 15.0,
    'stateTaxPct': 5.0,
    'retirementOrdinaryPct': 15.0,
    'includeNiit': false,
    'horizonYears': 25,
  },
  'tax_phase2': {
    'mode': 'both',
    'startingTraditional': 600000,
    'startingRoth': 100000,
    'annualConversionDollars': 50000,
    'gapYears': 6,
    'expectedReturnPct': 6.5,
    'conversionFedRatePct': 12.0,
    'futureRmdFedRatePct': 24.0,
    'stateTaxPct': 5.0,
    'taxableBalance': 250000,
    'annualHarvestPct': 2.0,
    'annualRealizedGains': 5000,
    'fedOrdinaryPct': 24.0,
    'fedLtcgPct': 15.0,
    'horizonYears': 15,
  },
  'tvm_loan': {
    'mode': 'all',
    'futureTarget': 100000,
    'annualPayment': 5000,
    'discountRatePct': 6.0,
    'years': 10,
    'cashFlows': [-100000, 28000, 32000, 35000, 40000],
    'principal': 400000,
    'annualRatePct': 6.5,
    'termYears': 30,
    'extraMonthly': 250,
    'refiRatePct': 5.0,
    'refiClosingCosts': 4000,
  },
  'valuation': {
    'mode': 'both',
    'sharePrice': 150,
    'fcfPerShare': 7.5,
    'stage1GrowthPct': 10.0,
    'terminalGrowthPct': 2.5,
    'waccPct': 9.0,
    'marginOfSafetyPct': 25.0,
    'eps': 8.0,
    'bookValuePerShare': 35.0,
    'stage1Years': 10,
    'revenue': 1000,
    'netIncome': 180,
    'ebit': 240,
    'totalAssets': 1200,
    'totalLiabilities': 500,
    'currentAssets': 450,
    'currentLiabilities': 200,
    'retainedEarnings': 400,
    'marketCap': 2500,
  },
  'pca': {
    'tickers': ['IJS', 'IWN', 'VTV', 'VUG'],
  },
  'tactical_allocation': {
    'tickers': ['IWM', 'VTV', 'VUG'],
  },
  'asset_analytics': {
    'tickers': ['VTI', 'BND'],
  },
  'asset_correlation': {
    'tickers': ['VTI', 'VXUS', 'BND', 'GLD'],
  },
  'fund_screener': {
    'tickers': ['VTI', 'VOO', 'QQQ', 'BND'],
  },
  'manager_performance': {
    'tickers': ['VTV', 'MKT'],
  },
  'trading_friction': {
    'mode': 'both',
    'notionalUsd': 100000,
    'fromTicker': 'VTI',
    'fromTier': 'ultraLiquidEtf',
    'toTicker': 'AVUV',
    'toTier': 'largeEtfOrStock',
    'expectedGrossEdgeDecimal': 0.015,
    'horizonYears': 1.0,
    'accountType': 'taxAdvantaged',
    'portfolioValueUsd': 100000,
    'currentWeights': {'VTI': 0.65, 'BND': 0.35},
    'targetWeights': {'VTI': 0.60, 'BND': 0.40},
    'defaultTier': 'largeEtfOrStock',
  },
  'dynamic_withdrawal': {
    'initialBalance': 1000000,
    'horizonYears': 30,
    'simulations': 500,
    'meanRealReturn': 0.055,
    'volAnnual': 0.13,
    'useFatTails': true,
    'fatTailDf': 6.0,
    'strategy': 'guytonKlinger',
    'initialWithdrawalRate': 0.04,
    'startAge': 65,
    'mortalityTable': 'unisex',
    'compareAllStrategies': true,
    'includeSequenceOfReturns': false,
    'seed': 42,
  },
  'regime_switching': {
    'initialBalance': 100000,
    'equityWeight': 0.60,
    'bondWeight': 0.30,
    'cashWeight': 0.10,
    'horizonMonths': 120,
    'simulations': 500,
    'initialRegime': 'disinflation',
    'useFatTails': true,
    'seed': 42,
  },
  'tail_risk': {
    'tickers': ['IJS', 'IWN', 'VTV'],
    'confidence': 0.95,
    'bootstrapIterations': 500,
    'includeCopula': true,
    'copulaType': 'studentT',
    'degreesOfFreedom': 4.0,
    'copulaSimulations': 1000,
    'seed': 42,
  },
  'synthetic_benchmark': {
    'id': 'SYNTH_EW_BASKET',
    'name': 'Equal-Weight Value Basket',
    'kind': 'weightedBasket',
    'tickers': ['IJS', 'IWN', 'VTV'],
    'weightingScheme': 'equalWeight',
    'missingHistoryPolicy': 'commonWindow',
    'rebalance': 'quarterly',
    'rebalanceCostBps': 5.0,
    'annualFeeBps': 10.0,
  },
  'factor_xray': {
    'tickers': ['IJS', 'IWN', 'VTV'],
    'includeInvestmentFactor': true,
  },
  'social_security': {
    'mode': 'married',
    'primaryCurrentAge': 60,
    'primaryMonthlyPia': 3200.0,
    'primaryFraAge': 67,
    'primaryMortality': 'male',
    'spouseCurrentAge': 58,
    'spouseMonthlyPia': 1800.0,
    'spouseFraAge': 67,
    'spouseMortality': 'female',
    'realDiscountRatePct': 2.0,
    'horizonAge': 90,
    'maxAge': 100,
  },
  'tips_ladder': {
    'targetAnnualRealSpend': 60000.0,
    'ladderYears': 15,
    'startYear': 2026,
    'startYearOffset': 1,
    'flatRealYieldPct': 2.0,
    'couponRatePct': 1.25,
    'expenseRatioBps': 0.0,
    'portfolioBalance': 900000.0,
  },
  'balance_sheet': {
    'liquidAccounts': [
      {'name': 'Taxable Brokerage', 'accountType': 'taxable', 'balance': 180000.0},
      {'name': '401(k)', 'accountType': 'traditional', 'balance': 240000.0},
    ],
    'realEstate': [
      {'name': 'Primary Residence', 'marketValue': 550000.0, 'annualNetRent': 0.0},
    ],
    'mortgages': [
      {'name': 'Primary Mortgage', 'principalBalance': 380000.0, 'annualRatePct': 4.75, 'remainingMonths': 312},
    ],
    'rsuGrants': [
      {'label': 'RSUs', 'unvestedShares': 400.0, 'sharePrice': 120.0, 'yearsRemaining': 3, 'ordinaryTaxPct': 32.0},
    ],
    'isoGrants': [],
    'pensions': [],
    'humanCapital': {
      'currentAge': 40,
      'retirementAge': 65,
      'annualAfterTaxIncome': 140000.0,
      'realEarningsGrowthPct': 1.0,
      'realDiscountRatePct': 4.0,
      'savingsRatePct': 20.0,
    },
    'socialSecurity': {
      'mode': 'married',
      'primaryAge': 40,
      'primaryMonthlyPia': 3200.0,
      'primaryClaimAge': 67,
      'primaryMortality': 'male',
      'spouseAge': 38,
      'spouseMonthlyPia': 1800.0,
      'spouseClaimAge': 67,
      'spouseMortality': 'female',
      'realDiscountRatePct': 2.0,
    },
  },
  'fx_decomposition': {
    'fredPairId': 'DEXUSEU',
    'returnsAreUsd': true,
    'hedgeRatio': 1.0,
    'domesticRatePct': 4.5,
    'foreignRatePct': 2.5,
    'periodsPerYear': 12,
  },
  'tax_loss_harvesting': {
    'harvestDate': '2026-12-27',
    'minLossDollars': 500.0,
    'minLossPct': 3.0,
    'shortTermTaxPct': 32.0,
    'longTermTaxPct': 15.0,
    'stateTaxPct': 5.0,
  },
  'efficient_frontier': {
    'tickers': ['VTI', 'VXUS', 'BND', 'VNQ'],
  },
  'hypothesis_journal': {
    'hypotheses': [
      {
        'id': 'hyp_example_ai_capex',
        'asOfDate': '2026-01-15',
        'category': 'industry',
        'eventSummary': 'Hyperscaler AI capex guidance raised YoY',
        'reasoning': 'Backlog expansion supports semiconductor outperformance.',
        'invalidationNote': 'Capex guidance cut > 10% YoY.',
        'dataPoints': [
          {'label': 'Cloud Capex YoY', 'value': '+32', 'unit': '%'},
        ],
        'affectedTickers': ['SMH', 'NVDA'],
        'direction': 'relativeOutperform',
        'benchmarkTicker': 'SPY',
        'horizonDays': 63,
        'confidence': 4,
        'decision': 'swap',
        'createdAt': '2026-01-15T14:00:00Z',
      },
    ],
    'reviews': [],
  },
};

/// Metadata and JSON Schema descriptor for one headless calculation or utility tool.
class HeadlessToolSpec {
  final String toolId;
  final String mcpName;
  final String description;
  final bool requiresSeriesData;
  final Map<String, dynamic> inputSchema;

  const HeadlessToolSpec({
    required this.toolId,
    required this.mcpName,
    required this.description,
    required this.requiresSeriesData,
    required this.inputSchema,
  });

  Map<String, dynamic> toMcpToolJson() => {
        'name': mcpName,
        'description': description,
        'inputSchema': inputSchema,
      };
}

const Map<String, dynamic> _inlineSeriesSchema = {
  'type': 'object',
  'description':
      'Optional map of TICKER -> [{date: "YYYY-MM", ret: 0.01}, ...] monthly return rows.',
  'additionalProperties': {
    'type': 'array',
    'items': {
      'type': 'object',
      'required': ['date', 'ret'],
      'properties': {
        'date': {'type': 'string'},
        'ret': {'type': 'number'},
      },
    },
  },
};

/// Canonical tool definitions exposed by the headless CLI and stdio MCP server.
const List<HeadlessToolSpec> kHeadlessToolSpecs = [
  HeadlessToolSpec(
    toolId: 'monte_carlo',
    mcpName: 'calc_monte_carlo',
    description:
        'Run deterministic Monte Carlo wealth simulation (parameterized or block bootstrap) with AssumptionAuditor flags and provenance.',
    requiresSeriesData: false,
    inputSchema: {
      'type': 'object',
      'required': ['initialBalance'],
      'properties': {
        'initialBalance': {'type': 'number', 'minimum': 0.01},
        'horizonYears': {'type': 'integer', 'default': 30},
        'numSimulations': {'type': 'integer', 'default': 500},
        'model': {
          'type': 'string',
          'enum': ['parameterized', 'blockBootstrap'],
          'default': 'parameterized',
        },
        'expectedAnnualReturn': {'type': 'number', 'default': 0.09},
        'annualVolatility': {'type': 'number', 'default': 0.15},
        'fixedInflationRate': {'type': 'number', 'default': 0.025},
        'useGlidePath': {'type': 'boolean', 'default': false},
        'useHistoricalInflation': {'type': 'boolean', 'default': false},
        'historicalAnnualReturns': {
          'type': 'array',
          'items': {'type': 'number'},
        },
        'seed': {'type': 'integer', 'default': 42},
        'computeSwrTargets': {'type': 'boolean', 'default': true},
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'dca',
    mcpName: 'calc_dca',
    description:
        'Compare dollar-cost averaging vs. lump-sum investing over historical monthly returns with optional point-in-time asOfDate cutoff.',
    requiresSeriesData: true,
    inputSchema: {
      'type': 'object',
      'properties': {
        'tickers': {
          'type': 'array',
          'items': {'type': 'string'},
        },
        'weightsPct': {
          'type': 'object',
          'additionalProperties': {'type': 'number'},
        },
        'totalCapital': {'type': 'number', 'default': 100000},
        'dcaMonths': {'type': 'integer', 'default': 12},
        'annualRf': {'type': 'number', 'default': 0.03},
        'cashEarnsRf': {'type': 'boolean', 'default': true},
        'maxMonths': {'type': 'integer'},
        'asOfDate': {'type': 'string', 'description': 'YYYY-MM or YYYY-MM-DD'},
        'inlineSeries': _inlineSeriesSchema,
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'portfolio_backtest',
    mcpName: 'calc_portfolio_backtest',
    description:
        'Backtest a rebalanced portfolio vs. benchmark with fee/spread drag, provenance, and strict point-in-time asOfDate cutoff.',
    requiresSeriesData: true,
    inputSchema: {
      'type': 'object',
      'properties': {
        'tickers': {
          'type': 'array',
          'items': {'type': 'string'},
        },
        'benchmarkTicker': {'type': 'string', 'default': 'MKT'},
        'weightsPct': {
          'type': 'object',
          'additionalProperties': {'type': 'number'},
        },
        'initialBalance': {'type': 'number', 'default': 10000},
        'monthlyContribution': {'type': 'number', 'default': 0},
        'rebalance': {
          'type': 'string',
          'enum': ['none', 'monthly', 'quarterly', 'semiAnnual', 'annual', 'bands5'],
          'default': 'annual',
        },
        'reinvestDividends': {'type': 'boolean', 'default': true},
        'expenseRatioAnnual': {'type': 'number', 'default': 0.0},
        'rebalanceCostBps': {'type': 'number', 'default': 0.0},
        'annualRf': {'type': 'number', 'default': 0.03},
        'startYm': {'type': 'string'},
        'endYm': {'type': 'string'},
        'maxMonths': {'type': 'integer'},
        'asOfDate': {'type': 'string', 'description': 'YYYY-MM or YYYY-MM-DD'},
        'inlineSeries': _inlineSeriesSchema,
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'black_litterman',
    mcpName: 'calc_black_litterman',
    description:
        'Run Black-Litterman posterior return and weight optimization across resolved monthly fund series.',
    requiresSeriesData: true,
    inputSchema: {
      'type': 'object',
      'properties': {
        'tickers': {
          'type': 'array',
          'items': {'type': 'string'},
        },
        'priorWeights': {
          'type': 'array',
          'items': {'type': 'number'},
        },
        'riskAversion': {'type': 'number', 'default': 2.5},
        'tau': {'type': 'number', 'default': 0.05},
        'minWeight': {'type': 'number', 'default': 0.0},
        'maxWeight': {'type': 'number', 'default': 1.0},
        'annualRf': {'type': 'number', 'default': 0.03},
        'maxMonths': {'type': 'integer'},
        'asOfDate': {'type': 'string'},
        'inlineSeries': _inlineSeriesSchema,
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'portfolio_optimizer',
    mcpName: 'calc_portfolio_optimizer',
    description:
        'Run multi-objective portfolio optimization (Ledoit-Wolf or sample covariance) across at least 2 tickers.',
    requiresSeriesData: true,
    inputSchema: {
      'type': 'object',
      'properties': {
        'tickers': {
          'type': 'array',
          'items': {'type': 'string'},
        },
        'benchmarkTicker': {'type': 'string'},
        'goal': {'type': 'string', 'default': 'maxSharpe'},
        'covEstimator': {'type': 'string', 'default': 'ledoitWolf'},
        'rf': {'type': 'number', 'default': 0.03},
        'riskAversion': {'type': 'number', 'default': 3.0},
        'targetValue': {'type': 'number', 'default': 0.10},
        'transactionCostBps': {'type': 'number', 'default': 10.0},
        'maxMonths': {'type': 'integer'},
        'asOfDate': {'type': 'string'},
        'inlineSeries': _inlineSeriesSchema,
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'capm',
    mcpName: 'calc_capm',
    description:
        'Run single-factor CAPM regression (beta, alpha, R2, tracking error) for a focus ticker against a benchmark.',
    requiresSeriesData: true,
    inputSchema: {
      'type': 'object',
      'properties': {
        'ticker': {'type': 'string'},
        'benchmarkTicker': {'type': 'string', 'default': 'MKT'},
        'annualRf': {'type': 'number', 'default': 0.03},
        'maxMonths': {'type': 'integer'},
        'asOfDate': {'type': 'string'},
        'inlineSeries': _inlineSeriesSchema,
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'factor_regression',
    mcpName: 'calc_factor_regression',
    description:
        'Run multivariate Fama-French OLS regression on a ticker against bundled factor observations.',
    requiresSeriesData: true,
    inputSchema: {
      'type': 'object',
      'properties': {
        'ticker': {'type': 'string'},
        'factorKeys': {
          'type': 'array',
          'items': {'type': 'string'},
          'default': ['mkt_rf', 'smb', 'hml', 'rmw', 'cma'],
        },
        'maxMonths': {'type': 'integer'},
        'asOfDate': {'type': 'string'},
        'inlineSeries': _inlineSeriesSchema,
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'fixed_income',
    mcpName: 'calc_fixed_income',
    description:
        'Price a bond (or solve YTM from targetPrice), duration, DV01, convexity, yield shocks, KRD curve scenarios, tax-equivalent yield, horizon attribution, and ladder/barbell summary (decimal rates).',
    requiresSeriesData: false,
    inputSchema: {
      'type': 'object',
      'properties': {
        'faceValue': {'type': 'number', 'default': 1000},
        'couponRate': {'type': 'number', 'default': 0.045},
        'ytm': {'type': 'number', 'default': 0.048},
        'targetPrice': {'type': 'number'},
        'maturityYears': {'type': 'number', 'default': 10},
        'inflationRate': {'type': 'number', 'default': 0.025},
        'frequency': {
          'type': 'string',
          'enum': ['annual', 'semiAnnual', 'quarterly'],
          'default': 'semiAnnual',
        },
        'curvePreset': {
          'type': 'string',
          'enum': ['normal', 'inverted', 'flat', 'steep'],
          'default': 'normal',
        },
        'taxTreatment': {
          'type': 'string',
          'enum': ['treasury', 'corporate', 'muniInState'],
          'default': 'treasury',
        },
        'fedTaxRate': {'type': 'number', 'default': 0.24},
        'stateTaxRate': {'type': 'number', 'default': 0.05},
        'holdingYears': {'type': 'number', 'default': 5},
        'reinvestmentRate': {'type': 'number', 'default': 0.04},
        'exitYield': {'type': 'number', 'default': 0.045},
        'ladderPreset': {
          'type': 'string',
          'enum': ['single', 'ladder1_5_10', 'barbell2_30'],
          'default': 'single',
        },
        'immunizationHorizonYears': {'type': 'number', 'default': 7},
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'options_stress',
    mcpName: 'calc_options_stress',
    description:
        'Compute Black-Scholes Greeks, multi-leg option payoff/breakevens/PoP, and historical portfolio market-stress recovery metrics (percentage inputs).',
    requiresSeriesData: false,
    inputSchema: {
      'type': 'object',
      'properties': {
        'strategy': {
          'type': 'string',
          'enum': [
            'longCall',
            'longPut',
            'coveredCall',
            'protectivePut',
            'collar',
            'bullCallSpread',
            'bearPutSpread',
            'bullPutSpread',
            'longStraddle',
            'longStrangle',
            'ironCondor',
            'longButterfly',
          ],
          'default': 'bullCallSpread',
        },
        'spot': {'type': 'number', 'default': 100},
        'strike': {'type': 'number', 'default': 100},
        'spreadWidth': {'type': 'number', 'default': 5},
        'daysToExpiry': {'type': 'number', 'default': 30},
        'ivPct': {'type': 'number', 'default': 22.0},
        'rfPct': {'type': 'number', 'default': 4.5},
        'stressScenario': {
          'type': 'string',
          'enum': ['gfc2008', 'dotCom2000', 'covid2020', 'rates2022', 'crash1987'],
          'default': 'gfc2008',
        },
        'portfolioValue': {'type': 'number', 'default': 100000},
        'equityWeightPct': {'type': 'number', 'default': 60.0},
        'annualRecoveryReturnPct': {'type': 'number', 'default': 8.0},
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'retirement_fire',
    mcpName: 'calc_retirement_fire',
    description:
        'Run deterministic seeded FIRE accumulation, guardrail drawdown/SWR survival solver, and lifetime trajectory simulation (percentage inputs).',
    requiresSeriesData: false,
    inputSchema: {
      'type': 'object',
      'properties': {
        'currentAge': {'type': 'integer', 'default': 35},
        'retirementAge': {'type': 'integer', 'default': 60},
        'lifeExpectancy': {'type': 'integer', 'default': 90},
        'annualIncome': {'type': 'number', 'default': 150000},
        'annualExpenses': {'type': 'number', 'default': 60000},
        'currentSavings': {'type': 'number', 'default': 200000},
        'monthlyContribution': {'type': 'number', 'default': 2500},
        'expectedNominalReturnPct': {'type': 'number', 'default': 8.0},
        'inflationPct': {'type': 'number', 'default': 2.5},
        'swrPct': {'type': 'number', 'default': 4.0},
        'annualVolPct': {'type': 'number', 'default': 14.0},
        'fatTails': {'type': 'boolean', 'default': false},
        'simulations': {'type': 'integer', 'default': 800},
        'horizonYears': {'type': 'integer'},
        'drawdownInitialBalance': {'type': 'number'},
        'guardrailBandPct': {'type': 'number', 'default': 20.0},
        'socialSecurityAnnual': {'type': 'number', 'default': 24000},
        'ssStartAge': {'type': 'integer', 'default': 67},
        'includeLifetime': {'type': 'boolean', 'default': true},
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'roth_traditional',
    mcpName: 'calc_roth_traditional',
    description:
        'Compare real after-tax wealth for Roth vs. Traditional (+ invested tax savings) with optional 2025/2026 marginal tax bracket estimation (percentage inputs).',
    requiresSeriesData: false,
    inputSchema: {
      'type': 'object',
      'properties': {
        'yearsToRetirement': {'type': 'integer', 'default': 25},
        'annualContribution': {'type': 'number', 'default': 15000},
        'grossIncome': {'type': 'number'},
        'filingStatus': {
          'type': 'string',
          'enum': ['single', 'marriedJoint', 'headOfHousehold'],
          'default': 'single',
        },
        'currentMarginalTaxPct': {'type': 'number'},
        'stateTaxPct': {'type': 'number', 'default': 5.0},
        'retirementEffectiveTaxPct': {'type': 'number', 'default': 18.0},
        'expectedNominalReturnPct': {'type': 'number', 'default': 7.5},
        'inflationPct': {'type': 'number', 'default': 2.5},
        'sideAccountCapGainsTaxPct': {'type': 'number', 'default': 15.0},
        'investTaxSavings': {'type': 'boolean', 'default': true},
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'tax_location',
    mcpName: 'calc_tax_location',
    description:
        'Optimize asset placement across Roth, Traditional, and Taxable accounts vs. pro-rata baseline (percentage inputs).',
    requiresSeriesData: false,
    inputSchema: {
      'type': 'object',
      'properties': {
        'rothDollars': {'type': 'number', 'default': 100000},
        'traditionalDollars': {'type': 'number', 'default': 300000},
        'taxableDollars': {'type': 'number', 'default': 200000},
        'fedOrdinaryPct': {'type': 'number', 'default': 24.0},
        'fedLtcgPct': {'type': 'number', 'default': 15.0},
        'stateTaxPct': {'type': 'number', 'default': 5.0},
        'retirementOrdinaryPct': {'type': 'number', 'default': 15.0},
        'includeNiit': {'type': 'boolean', 'default': false},
        'horizonYears': {'type': 'integer', 'default': 25},
        'candidates': {'type': 'array', 'items': {'type': 'object'}},
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'tax_phase2',
    mcpName: 'calc_tax_phase2',
    description:
        'Simulate multi-year Roth conversion ladders and/or Tax-Loss Harvesting with IRS \$3k ordinary-income cap and carryforward (percentage inputs).',
    requiresSeriesData: false,
    inputSchema: {
      'type': 'object',
      'properties': {
        'mode': {
          'type': 'string',
          'enum': ['both', 'rothConversion', 'tlh'],
          'default': 'both',
        },
        'startingTraditional': {'type': 'number', 'default': 600000},
        'startingRoth': {'type': 'number', 'default': 100000},
        'annualConversionDollars': {'type': 'number', 'default': 50000},
        'gapYears': {'type': 'integer', 'default': 6},
        'expectedReturnPct': {'type': 'number', 'default': 6.5},
        'conversionFedRatePct': {'type': 'number', 'default': 12.0},
        'futureRmdFedRatePct': {'type': 'number', 'default': 24.0},
        'stateTaxPct': {'type': 'number', 'default': 5.0},
        'taxableBalance': {'type': 'number', 'default': 250000},
        'annualHarvestPct': {'type': 'number', 'default': 2.0},
        'annualRealizedGains': {'type': 'number', 'default': 5000},
        'fedOrdinaryPct': {'type': 'number', 'default': 24.0},
        'fedLtcgPct': {'type': 'number', 'default': 15.0},
        'horizonYears': {'type': 'integer', 'default': 15},
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'tvm_loan',
    mcpName: 'calc_tvm_loan',
    description:
        'Compute Time Value of Money (PV), NPV/IRR/MIRR/payback, and loan amortization/refi break-even (percentage inputs).',
    requiresSeriesData: false,
    inputSchema: {
      'type': 'object',
      'properties': {
        'mode': {
          'type': 'string',
          'enum': ['all', 'tvm', 'npvIrr', 'loan'],
          'default': 'all',
        },
        'futureTarget': {'type': 'number', 'default': 100000},
        'annualPayment': {'type': 'number', 'default': 5000},
        'discountRatePct': {'type': 'number', 'default': 6.0},
        'years': {'type': 'integer', 'default': 10},
        'cashFlows': {'type': 'array', 'items': {'type': 'number'}},
        'principal': {'type': 'number', 'default': 400000},
        'annualRatePct': {'type': 'number', 'default': 6.5},
        'termYears': {'type': 'integer', 'default': 30},
        'extraMonthly': {'type': 'number', 'default': 0},
        'refiRatePct': {'type': 'number', 'default': 5.0},
        'refiClosingCosts': {'type': 'number', 'default': 4000},
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'valuation',
    mcpName: 'calc_valuation',
    description:
        'Run two-stage DCF + Graham intrinsic valuation and/or 10-K DuPont ROE + Altman Z-Score analysis (percentage inputs).',
    requiresSeriesData: false,
    inputSchema: {
      'type': 'object',
      'properties': {
        'mode': {
          'type': 'string',
          'enum': ['both', 'dcf', 'tenK'],
          'default': 'both',
        },
        'sharePrice': {'type': 'number', 'default': 150},
        'fcfPerShare': {'type': 'number', 'default': 7.5},
        'stage1GrowthPct': {'type': 'number', 'default': 10.0},
        'terminalGrowthPct': {'type': 'number', 'default': 2.5},
        'waccPct': {'type': 'number', 'default': 9.0},
        'marginOfSafetyPct': {'type': 'number', 'default': 25.0},
        'eps': {'type': 'number', 'default': 8.0},
        'bookValuePerShare': {'type': 'number', 'default': 35.0},
        'stage1Years': {'type': 'integer', 'default': 10},
        'revenue': {'type': 'number', 'default': 1000},
        'netIncome': {'type': 'number', 'default': 180},
        'ebit': {'type': 'number', 'default': 240},
        'totalAssets': {'type': 'number', 'default': 1200},
        'totalLiabilities': {'type': 'number', 'default': 500},
        'currentAssets': {'type': 'number', 'default': 450},
        'currentLiabilities': {'type': 'number', 'default': 200},
        'retainedEarnings': {'type': 'number', 'default': 400},
        'marketCap': {'type': 'number', 'default': 2500},
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'pca',
    mcpName: 'calc_pca',
    description:
        'Run Jacobi Principal Component Analysis on overlapping monthly returns across 2+ tickers (correlation or covariance matrix).',
    requiresSeriesData: true,
    inputSchema: {
      'type': 'object',
      'properties': {
        'tickers': {
          'type': 'array',
          'items': {'type': 'string'},
        },
        'mode': {
          'type': 'string',
          'enum': ['correlation', 'covariance'],
          'default': 'correlation',
        },
        'maxMonths': {'type': 'integer'},
        'asOfDate': {'type': 'string', 'description': 'YYYY-MM or YYYY-MM-DD'},
        'inlineSeries': _inlineSeriesSchema,
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'tactical_allocation',
    mcpName: 'calc_tactical_allocation',
    description:
        'Backtest tactical asset allocation rules (Dual Momentum, Moving Average, Rotation, AAA, Target Vol, Valuation) vs. equal-weight buy-and-hold.',
    requiresSeriesData: true,
    inputSchema: {
      'type': 'object',
      'properties': {
        'tickers': {
          'type': 'array',
          'items': {'type': 'string'},
        },
        'safeHavenTicker': {
          'type': 'string',
          'description':
              'Optional defensive fund ticker (defaults to synthetic cash earning annualRf).',
        },
        'benchmarkTicker': {'type': 'string'},
        'model': {
          'type': 'string',
          'enum': [
            'dualMomentum',
            'movingAverage',
            'momentumRotation',
            'adaptiveAllocation',
            'targetVolatility',
            'marketValuation',
          ],
          'default': 'dualMomentum',
        },
        'maType': {
          'type': 'string',
          'enum': ['sma', 'ema'],
          'default': 'sma',
        },
        'lookbackMonths': {'type': 'integer', 'default': 12},
        'topN': {'type': 'integer', 'default': 2},
        'targetVolPct': {'type': 'number', 'default': 10.0},
        'annualRf': {'type': 'number', 'default': 0.03},
        'transactionCostBps': {'type': 'number', 'default': 10.0},
        'maxMonths': {'type': 'integer'},
        'compareAllModels': {'type': 'boolean', 'default': true},
        'includeSeries': {'type': 'boolean', 'default': false},
        'asOfDate': {'type': 'string', 'description': 'YYYY-MM or YYYY-MM-DD'},
        'inlineSeries': _inlineSeriesSchema,
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'manager_performance',
    mcpName: 'calc_manager_performance',
    description:
        'Evaluate active manager vs. benchmark (trailing/annual excess return, tracking error, IR, alpha/beta, win rate) with optional factor-exposure simplex matching.',
    requiresSeriesData: true,
    inputSchema: {
      'type': 'object',
      'properties': {
        'tickers': {
          'type': 'array',
          'items': {'type': 'string'},
        },
        'ticker': {'type': 'string'},
        'benchmarkTicker': {'type': 'string'},
        'annualRf': {'type': 'number', 'default': 0.03},
        'rollingMonths': {'type': 'integer', 'default': 36},
        'maxMonths': {'type': 'integer'},
        'includeSeries': {'type': 'boolean', 'default': false},
        'targetBetas': {
          'type': 'array',
          'items': {'type': 'number'},
        },
        'candidateBetas': {
          'type': 'array',
          'items': {
            'type': 'array',
            'items': {'type': 'number'},
          },
        },
        'factorWeights': {
          'type': 'array',
          'items': {'type': 'number'},
        },
        'candidateTickers': {
          'type': 'array',
          'items': {'type': 'string'},
        },
        'asOfDate': {'type': 'string', 'description': 'YYYY-MM or YYYY-MM-DD'},
        'inlineSeries': _inlineSeriesSchema,
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'trading_friction',
    mcpName: 'calc_trading_friction',
    description:
        'Estimate swap-vs-hold execution & taxable drag and/or multi-ticker rebalance friction (half-spreads, slippage, commissions; decimal rates and weights).',
    requiresSeriesData: false,
    inputSchema: {
      'type': 'object',
      'properties': {
        'mode': {
          'type': 'string',
          'enum': ['both', 'swap', 'rebalance'],
          'default': 'both',
        },
        'notionalUsd': {'type': 'number', 'default': 100000},
        'fromTicker': {'type': 'string', 'default': 'VTI'},
        'fromTier': {
          'type': 'string',
          'enum': [
            'ultraLiquidEtf',
            'largeEtfOrStock',
            'midCap',
            'smallOrNicheEtf',
            'custom',
          ],
          'default': 'ultraLiquidEtf',
        },
        'fromHalfSpreadBps': {'type': 'number'},
        'fromSlippageBps': {'type': 'number'},
        'fromCommissionUsd': {'type': 'number', 'default': 0.0},
        'toTicker': {'type': 'string', 'default': 'AVUV'},
        'toTier': {
          'type': 'string',
          'enum': [
            'ultraLiquidEtf',
            'largeEtfOrStock',
            'midCap',
            'smallOrNicheEtf',
            'custom',
          ],
          'default': 'largeEtfOrStock',
        },
        'toHalfSpreadBps': {'type': 'number'},
        'toSlippageBps': {'type': 'number'},
        'toCommissionUsd': {'type': 'number', 'default': 0.0},
        'expectedGrossEdgeDecimal': {'type': 'number', 'default': 0.015},
        'horizonYears': {'type': 'number', 'default': 1.0},
        'accountType': {
          'type': 'string',
          'enum': ['taxAdvantaged', 'taxable'],
          'default': 'taxAdvantaged',
        },
        'unrealizedGainFraction': {'type': 'number', 'default': 0.0},
        'isLongTermGain': {'type': 'boolean', 'default': true},
        'shortTermTaxRate': {'type': 'number', 'default': 0.24},
        'longTermTaxRate': {'type': 'number', 'default': 0.15},
        'includeExitRoundTrip': {'type': 'boolean', 'default': false},
        'marginalCushionBps': {'type': 'number', 'default': 10.0},
        'portfolioValueUsd': {'type': 'number', 'default': 100000},
        'currentWeights': {
          'type': 'object',
          'additionalProperties': {'type': 'number'},
        },
        'targetWeights': {
          'type': 'object',
          'additionalProperties': {'type': 'number'},
        },
        'defaultTier': {
          'type': 'string',
          'enum': [
            'ultraLiquidEtf',
            'largeEtfOrStock',
            'midCap',
            'smallOrNicheEtf',
            'custom',
          ],
          'default': 'largeEtfOrStock',
        },
        'costByTicker': {
          'type': 'object',
          'additionalProperties': {'type': 'object'},
        },
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'dynamic_withdrawal',
    mcpName: 'calc_dynamic_withdrawal',
    description:
        'Evaluate Fixed Real, Guyton-Klinger guardrails, VPW, and CAPE-based dynamic retirement withdrawals with Gompertz-Makeham mortality-weighted survival and optional sequence-of-returns analysis (decimal rates).',
    requiresSeriesData: false,
    inputSchema: {
      'type': 'object',
      'properties': {
        'initialBalance': {'type': 'number', 'default': 1000000},
        'horizonYears': {'type': 'integer', 'default': 30},
        'simulations': {'type': 'integer', 'default': 1000},
        'meanRealReturn': {'type': 'number', 'default': 0.055},
        'volAnnual': {'type': 'number', 'default': 0.13},
        'useFatTails': {'type': 'boolean', 'default': true},
        'fatTailDf': {'type': 'number', 'default': 6.0},
        'strategy': {
          'type': 'string',
          'enum': ['fixedReal', 'guytonKlinger', 'vpw', 'capeBased'],
          'default': 'guytonKlinger',
        },
        'initialWithdrawalRate': {'type': 'number', 'default': 0.04},
        'guardrailBandFraction': {'type': 'number', 'default': 0.20},
        'guardrailAdjustmentFraction': {'type': 'number', 'default': 0.10},
        'gkSunsetYears': {'type': 'integer', 'default': 15},
        'vpwExpectedRealReturn': {'type': 'number', 'default': 0.045},
        'vpwTargetResidualFraction': {'type': 'number', 'default': 0.0},
        'capeIntercept': {'type': 'number', 'default': 0.0175},
        'capeSlope': {'type': 'number', 'default': 0.50},
        'initialCape': {'type': 'number', 'default': 28.0},
        'longRunCape': {'type': 'number', 'default': 20.0},
        'capeMeanReversionSpeed': {'type': 'number', 'default': 0.12},
        'minSpendFloorFraction': {'type': 'number'},
        'maxSpendCeilingFraction': {'type': 'number'},
        'startAge': {'type': 'integer', 'default': 65},
        'secondStartAge': {'type': 'integer'},
        'mortalityTable': {
          'type': 'string',
          'enum': ['male', 'female', 'unisex', 'jointLastSurvivor'],
          'default': 'unisex',
        },
        'compareAllStrategies': {'type': 'boolean', 'default': true},
        'includeSequenceOfReturns': {'type': 'boolean', 'default': false},
        'realReturns': {
          'type': 'array',
          'items': {'type': 'number'},
        },
        'seed': {'type': 'integer', 'default': 42},
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'regime_switching',
    mcpName: 'calc_regime_switching',
    description:
        'Run a 4-state Markov regime-switching portfolio stress test with Student-t fat tails, stationary distribution/durations, Gaussian baseline comparison, and optional deterministic scripted stress path (decimal weights/rates).',
    requiresSeriesData: false,
    inputSchema: {
      'type': 'object',
      'properties': {
        'initialBalance': {'type': 'number', 'default': 100000},
        'equityWeight': {'type': 'number', 'default': 0.60},
        'bondWeight': {'type': 'number', 'default': 0.30},
        'cashWeight': {'type': 'number', 'default': 0.10},
        'horizonMonths': {'type': 'integer', 'default': 120},
        'simulations': {'type': 'integer', 'default': 1000},
        'initialRegime': {
          'type': 'string',
          'enum': [
            'disinflation',
            'zeroRateMeltUp',
            'stagflation',
            'liquidityCrunch',
          ],
          'default': 'disinflation',
        },
        'useFatTails': {'type': 'boolean', 'default': true},
        'regimes': {'type': 'array', 'items': {'type': 'object'}},
        'transitionMatrix': {
          'type': 'array',
          'items': {
            'type': 'array',
            'items': {'type': 'number'},
          },
        },
        'scriptedPhases': {'type': 'array', 'items': {'type': 'object'}},
        'includeScriptedSeries': {'type': 'boolean', 'default': false},
        'seed': {'type': 'integer', 'default': 42},
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'tail_risk',
    mcpName: 'calc_tail_risk',
    description:
        'Compute distribution moments, Gaussian/Cornish-Fisher/historical VaR & CVaR, IID vs. circular block bootstrap, and optional multivariate Gaussian/Student-t copula crash co-exceedance across resolved monthly series.',
    requiresSeriesData: true,
    inputSchema: {
      'type': 'object',
      'properties': {
        'tickers': {
          'type': 'array',
          'items': {'type': 'string'},
        },
        'weightsPct': {
          'type': 'object',
          'additionalProperties': {'type': 'number'},
        },
        'weights': {
          'type': 'object',
          'additionalProperties': {'type': 'number'},
        },
        'confidence': {'type': 'number', 'default': 0.95},
        'bootstrapIterations': {'type': 'integer', 'default': 1000},
        'blockLength': {'type': 'integer'},
        'horizonLength': {'type': 'integer'},
        'includeCopula': {'type': 'boolean', 'default': true},
        'copulaType': {
          'type': 'string',
          'enum': ['gaussian', 'studentT'],
          'default': 'studentT',
        },
        'degreesOfFreedom': {'type': 'number', 'default': 4.0},
        'copulaSimulations': {'type': 'integer', 'default': 2000},
        'maxMonths': {'type': 'integer'},
        'seed': {'type': 'integer', 'default': 42},
        'asOfDate': {'type': 'string', 'description': 'YYYY-MM or YYYY-MM-DD'},
        'inlineSeries': _inlineSeriesSchema,
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'synthetic_benchmark',
    mcpName: 'calc_synthetic_benchmark',
    description:
        'Build a reusable synthetic benchmark (weighted basket with optional Mag-7 exclusion, CPI/inflation + spread, risk-free + spread, or composite blend) with turnover, cost drag, and fee drag.',
    requiresSeriesData: true,
    inputSchema: {
      'type': 'object',
      'properties': {
        'id': {'type': 'string', 'default': 'SYNTH_BENCH'},
        'name': {'type': 'string'},
        'kind': {
          'type': 'string',
          'enum': [
            'weightedBasket',
            'inflationPlusSpread',
            'riskFreePlusSpread',
            'compositeBlend',
          ],
          'default': 'weightedBasket',
        },
        'spec': {'type': 'object'},
        'tickers': {
          'type': 'array',
          'items': {'type': 'string'},
        },
        'weights': {
          'type': 'object',
          'additionalProperties': {'type': 'number'},
        },
        'weightsPct': {
          'type': 'object',
          'additionalProperties': {'type': 'number'},
        },
        'excludedTickers': {
          'type': 'array',
          'items': {'type': 'string'},
        },
        'excludeMag7': {'type': 'boolean', 'default': false},
        'weightingScheme': {
          'type': 'string',
          'enum': ['custom', 'equalWeight'],
          'default': 'equalWeight',
        },
        'missingHistoryPolicy': {
          'type': 'string',
          'enum': ['commonWindow', 'dynamicAvailable'],
          'default': 'commonWindow',
        },
        'rebalance': {
          'type': 'string',
          'enum': ['none', 'monthly', 'quarterly', 'semiAnnual', 'annual', 'bands5'],
          'default': 'quarterly',
        },
        'rebalanceCostBps': {'type': 'number', 'default': 0.0},
        'annualFeeBps': {'type': 'number', 'default': 0.0},
        'spreadAnnual': {'type': 'number', 'default': 0.04},
        'spreadCompounding': {
          'type': 'string',
          'enum': ['geometric', 'additive'],
          'default': 'geometric',
        },
        'lagMonths': {'type': 'integer', 'default': 0},
        'defaultAnnualInflation': {'type': 'number'},
        'inflationSeries': {'type': 'array', 'items': {'type': 'object'}},
        'indexLevels': {'type': 'array', 'items': {'type': 'object'}},
        'riskFreeSeries': {'type': 'array', 'items': {'type': 'object'}},
        'childSpecs': {'type': 'array', 'items': {'type': 'object'}},
        'normalizeWeights': {'type': 'boolean', 'default': true},
        'includeSeries': {'type': 'boolean', 'default': false},
        'startDate': {'type': 'string'},
        'endDate': {'type': 'string'},
        'asOfDate': {'type': 'string', 'description': 'YYYY-MM or YYYY-MM-DD'},
        'inlineSeries': _inlineSeriesSchema,
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'factor_xray',
    mcpName: 'calc_factor_xray',
    description:
        'Run portfolio multi-factor OLS X-ray (Fama-French + optional duration/credit proxies) plus optional look-through ETF holdings overlap, duplicate exposure flags, effective holdings (1/HHI), and benchmark active comparison.',
    requiresSeriesData: true,
    inputSchema: {
      'type': 'object',
      'properties': {
        'tickers': {
          'type': 'array',
          'items': {'type': 'string'},
        },
        'weightsPct': {
          'type': 'object',
          'additionalProperties': {'type': 'number'},
        },
        'weights': {
          'type': 'object',
          'additionalProperties': {'type': 'number'},
        },
        'benchmarkWeightsPct': {
          'type': 'object',
          'additionalProperties': {'type': 'number'},
        },
        'benchmarkWeights': {
          'type': 'object',
          'additionalProperties': {'type': 'number'},
        },
        'normalizeWeights': {'type': 'boolean', 'default': true},
        'includeInvestmentFactor': {'type': 'boolean', 'default': true},
        'holdings': {'type': 'object'},
        'tickerAliases': {
          'type': 'object',
          'additionalProperties': {'type': 'string'},
        },
        'fundCharacteristics': {'type': 'object'},
        'durationCreditSeries': {'type': 'array', 'items': {'type': 'object'}},
        'yieldSpreadSeries': {'type': 'array', 'items': {'type': 'object'}},
        'treasuryDurationYears': {'type': 'number', 'default': 7.5},
        'treasuryConvexity': {'type': 'number', 'default': 65.0},
        'spreadDurationYears': {'type': 'number', 'default': 4.0},
        'useHighYieldSpread': {'type': 'boolean', 'default': true},
        'duplicateHoldingThreshold': {'type': 'number', 'default': 0.05},
        'concentrationThreshold': {'type': 'number', 'default': 0.10},
        'maxMonths': {'type': 'integer'},
        'startDate': {'type': 'string'},
        'endDate': {'type': 'string'},
        'asOfDate': {'type': 'string', 'description': 'YYYY-MM or YYYY-MM-DD'},
        'inlineSeries': _inlineSeriesSchema,
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'social_security',
    mcpName: 'calc_social_security',
    description:
        'Compare Social Security claiming ages 62–70 for single or married households with spousal/survivor coordination and Gompertz-Makeham mortality weighting (percentage discount rate).',
    requiresSeriesData: false,
    inputSchema: {
      'type': 'object',
      'properties': {
        'mode': {
          'type': 'string',
          'enum': ['single', 'married'],
          'default': 'single',
        },
        'primaryCurrentAge': {'type': 'integer', 'default': 60},
        'primaryMonthlyPia': {'type': 'number', 'default': 3000.0},
        'primaryFraAge': {'type': 'integer', 'default': 67},
        'primaryMortality': {
          'type': 'string',
          'enum': ['male', 'female', 'unisex'],
          'default': 'unisex',
        },
        'spouseCurrentAge': {'type': 'integer', 'default': 58},
        'spouseMonthlyPia': {'type': 'number', 'default': 1800.0},
        'spouseFraAge': {'type': 'integer', 'default': 67},
        'spouseMortality': {
          'type': 'string',
          'enum': ['male', 'female', 'unisex'],
          'default': 'female',
        },
        'realDiscountRatePct': {'type': 'number', 'default': 2.0},
        'horizonAge': {'type': 'integer', 'default': 90},
        'maxAge': {'type': 'integer', 'default': 100},
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'tips_ladder',
    mcpName: 'calc_tips_ladder',
    description:
        'Build a cash-flow-matched real-dollar TIPS bond ladder using backward induction to cover a target spending floor net of income offsets (percentage yield/coupon inputs).',
    requiresSeriesData: false,
    inputSchema: {
      'type': 'object',
      'properties': {
        'targetAnnualRealSpend': {'type': 'number', 'default': 60000.0},
        'ladderYears': {'type': 'integer', 'default': 15},
        'startYear': {'type': 'integer', 'default': 2026},
        'startYearOffset': {'type': 'integer', 'default': 1},
        'annualOffsetByYear': {'type': 'object'},
        'flatRealYieldPct': {'type': 'number', 'default': 2.0},
        'realYieldPctByYear': {'type': 'object'},
        'couponRatePct': {'type': 'number', 'default': 1.25},
        'expenseRatioBps': {'type': 'number', 'default': 0.0},
        'portfolioBalance': {'type': 'number'},
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'balance_sheet',
    mcpName: 'calc_balance_sheet',
    description:
        'Evaluate holistic household balance sheet combining liquid assets, real estate/mortgages, RSUs, ISOs (simplified AMT), pensions, shared Social Security claiming PV, and discounted human capital.',
    requiresSeriesData: false,
    inputSchema: {
      'type': 'object',
      'properties': {
        'liquidAccounts': {'type': 'array', 'items': {'type': 'object'}},
        'realEstate': {'type': 'array', 'items': {'type': 'object'}},
        'mortgages': {'type': 'array', 'items': {'type': 'object'}},
        'otherDebts': {'type': 'array', 'items': {'type': 'object'}},
        'rsuGrants': {'type': 'array', 'items': {'type': 'object'}},
        'isoGrants': {'type': 'array', 'items': {'type': 'object'}},
        'pensions': {'type': 'array', 'items': {'type': 'object'}},
        'humanCapital': {'type': 'object'},
        'socialSecurity': {'type': 'object'},
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'fx_decomposition',
    mcpName: 'calc_fx_decomposition',
    description:
        'Decompose USD returns into exact local-currency return + FX return + cross-term using FRED quote conventions (DEXUSEU, DEXUSUK, DEXJPUS, DEXCAUS) with hedged vs unhedged carry comparison.',
    requiresSeriesData: false,
    inputSchema: {
      'type': 'object',
      'properties': {
        'fredPairId': {'type': 'string', 'default': 'DEXUSEU'},
        'convention': {
          'type': 'string',
          'enum': ['usdPerForeign', 'foreignPerUsd'],
        },
        'returnsAreUsd': {'type': 'boolean', 'default': true},
        'hedgeRatio': {'type': 'number', 'default': 1.0},
        'domesticRatePct': {'type': 'number', 'default': 4.5},
        'foreignRatePct': {'type': 'number', 'default': 2.5},
        'periodsPerYear': {'type': 'integer', 'default': 12},
        'assetReturns': {'type': 'array', 'items': {'type': 'object'}},
        'fxReturns': {'type': 'array', 'items': {'type': 'object'}},
        'fxSpotCsv': {'type': 'string'},
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'tax_loss_harvesting',
    mcpName: 'calc_tax_loss_harvesting',
    description:
        'Identify harvestable taxable lots, flag ±30-day wash-sale conflicts across accounts and substantially-identical ETF groups, and rank substitutes net of bid/ask friction.',
    requiresSeriesData: false,
    inputSchema: {
      'type': 'object',
      'properties': {
        'harvestDate': {'type': 'string', 'default': '2026-12-27'},
        'minLossDollars': {'type': 'number', 'default': 500.0},
        'minLossPct': {'type': 'number', 'default': 3.0},
        'shortTermTaxPct': {'type': 'number', 'default': 32.0},
        'longTermTaxPct': {'type': 'number', 'default': 15.0},
        'stateTaxPct': {'type': 'number', 'default': 5.0},
        'lots': {'type': 'array', 'items': {'type': 'object'}},
        'recentOrPlannedPurchases': {'type': 'array', 'items': {'type': 'object'}},
      },
    },
  ),
];

/// Internal / library-only `*_engine.dart` modules intentionally without a
/// standalone MCP adapter (`29` adapters + `5` internal = `34` engines):
/// - `econ_cost_engine.dart`: classroom microeconomics (`econ_cost_screen.dart`).
/// - `hypothesis_evaluation_engine.dart`: internal daily-series evaluator
///   (due-review access already exposed via `get_due_hypotheses`).
/// - `optimization_engine.dart`: shared math library imported by
///   `black_litterman_engine.dart`, `portfolio_optimizer_engine.dart`, and
///   `efficient_frontier_screen.dart` (revisit walk-forward in P3 `#301`).
/// - `screener_engine.dart`: UI-only universe ranking & correlation helper.
/// - `timeseries_engine.dart`: UI-only lightweight summary helper (tail/risk
///   diagnostics are exposed by `tail_risk`).

/// Utility MCP tool specs (non-engine verification helpers).
const List<HeadlessToolSpec> kMcpUtilityToolSpecs = [
  HeadlessToolSpec(
    toolId: 'audit_envelope',
    mcpName: 'audit_envelope',
    description:
        'Audit a ToolIoEnvelope JSON object or compact z1:/j1: token with AssumptionAuditor.',
    requiresSeriesData: false,
    inputSchema: {
      'type': 'object',
      'properties': {
        'envelope': {'type': 'object'},
        'token': {'type': 'string'},
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'diff_runs',
    mcpName: 'diff_runs',
    description:
        'Compare two ToolIoEnvelope runs of the same tool using RunDiff.compare.',
    requiresSeriesData: false,
    inputSchema: {
      'type': 'object',
      'required': ['before', 'after'],
      'properties': {
        'before': {'type': 'object'},
        'after': {'type': 'object'},
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'cross_engine_sanity',
    mcpName: 'cross_engine_sanity',
    description:
        'Cross-check overlapping output metrics across two or more ToolIoEnvelope runs (or compact tokens) using CrossEngineSanity.compare.',
    requiresSeriesData: false,
    inputSchema: {
      'type': 'object',
      'required': ['envelopes'],
      'properties': {
        'envelopes': {
          'type': 'array',
          'minItems': 2,
          'items': {
            'description': 'ToolIoEnvelope JSON object or z1:/j1: compact token.',
          },
        },
        'tolerances': {
          'type': 'object',
          'additionalProperties': {'type': 'number'},
        },
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'render_memo',
    mcpName: 'render_memo',
    description:
        'Render a Markdown IC memo with AssumptionAuditor flags and data provenance for a ToolIoEnvelope JSON object or compact token.',
    requiresSeriesData: false,
    inputSchema: {
      'type': 'object',
      'properties': {
        'envelope': {'type': 'object'},
        'token': {'type': 'string'},
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'encode_token',
    mcpName: 'encode_token',
    description:
        'Encode a ToolIoEnvelope JSON object into a compact z1:/j1: replay token.',
    requiresSeriesData: false,
    inputSchema: {
      'type': 'object',
      'required': ['envelope'],
      'properties': {
        'envelope': {'type': 'object'},
        'includeOutputs': {'type': 'boolean', 'default': false},
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'decode_token',
    mcpName: 'decode_token',
    description:
        'Decode a compact z1:/j1: replay token back into a ToolIoEnvelope JSON object.',
    requiresSeriesData: false,
    inputSchema: {
      'type': 'object',
      'required': ['token'],
      'properties': {
        'token': {'type': 'string'},
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'list_tickers',
    mcpName: 'list_tickers',
    description:
        'List available tickers across the read-only Market DB (with date spans), bundled factor dataset, and CSV folder.',
    requiresSeriesData: false,
    inputSchema: {
      'type': 'object',
      'properties': {
        'query': {'type': 'string'},
        'limit': {'type': 'integer', 'default': 100},
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'get_series_provenance',
    mcpName: 'get_series_provenance',
    description:
        'Return Market DB source, adj_fallback count, date range, observation count, and updated_at metadata for a symbol.',
    requiresSeriesData: false,
    inputSchema: {
      'type': 'object',
      'required': ['symbol'],
      'properties': {
        'symbol': {'type': 'string'},
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'get_fred_series',
    mcpName: 'get_fred_series',
    description:
        'List downloaded FRED macro series or return observations for a specific seriesId (read-only).',
    requiresSeriesData: false,
    inputSchema: {
      'type': 'object',
      'properties': {
        'seriesId': {'type': 'string'},
        'asOfDate': {'type': 'string'},
        'limit': {'type': 'integer', 'default': 120},
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'get_events',
    mcpName: 'get_events',
    description:
        'Read cached earnings 8-K, SEC filing, and macro/FOMC attribution events from Market DB for a symbol.',
    requiresSeriesData: false,
    inputSchema: {
      'type': 'object',
      'required': ['symbol'],
      'properties': {
        'symbol': {'type': 'string'},
        'startDate': {'type': 'string'},
        'endDate': {'type': 'string'},
        'includeMacro': {'type': 'boolean', 'default': true},
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'list_saved_portfolios',
    mcpName: 'list_saved_portfolios',
    description:
        'Read-only listing of saved portfolios from local workspace prefs (FC_PREFS_JSON or macOS plist).',
    requiresSeriesData: false,
    inputSchema: {
      'type': 'object',
      'properties': {},
    },
  ),
  HeadlessToolSpec(
    toolId: 'get_due_hypotheses',
    mcpName: 'get_due_hypotheses',
    description:
        'Read-only listing of unreviewed market hypotheses currently due for post-mortem review.',
    requiresSeriesData: false,
    inputSchema: {
      'type': 'object',
      'properties': {},
    },
  ),
  HeadlessToolSpec(
    toolId: 'get_run_journal',
    mcpName: 'get_run_journal',
    description:
        'Read-only listing of recent saved/pinned Run Journal entries (transparently decoding z1: tokens).',
    requiresSeriesData: false,
    inputSchema: {
      'type': 'object',
      'properties': {
        'limit': {'type': 'integer', 'default': 20},
        'tool': {'type': 'string'},
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'run_pipeline',
    mcpName: 'run_pipeline',
    description:
        'Execute a versioned declarative JSON recipe DAG chaining deterministic calculation engines and verification helpers with \$ref output bindings, asOfDate/seed propagation, AssumptionAuditor gating, combined memo Markdown, and compact replay token (#318).',
    requiresSeriesData: false,
    inputSchema: {
      'type': 'object',
      'required': ['recipe'],
      'properties': {
        'recipe': {
          'type': 'object',
          'required': ['steps'],
          'properties': {
            'schemaVersion': {'type': 'integer', 'default': 1},
            'name': {'type': 'string'},
            'asOfDate': {'type': 'string'},
            'seed': {'type': 'integer'},
            'haltOnCritical': {'type': 'boolean', 'default': true},
            'steps': {
              'type': 'array',
              'minItems': 1,
              'items': {'type': 'object'},
            },
          },
        },
        'asOfDate': {'type': 'string'},
        'seed': {'type': 'integer'},
        'haltOnCritical': {'type': 'boolean'},
      },
    },
  ),
];

/// Opt-in MCP write tools exposed only when started with `--allow-writes`
/// (#317). Omitted from `tools/list` and rejected by `tools/call` by default.
const List<HeadlessToolSpec> kMcpWriteToolSpecs = [
  HeadlessToolSpec(
    toolId: 'draft_hypothesis',
    mcpName: 'draft_hypothesis',
    description:
        'Stage a reviewable market hypothesis draft without overwriting immutable logged entries. Requires --allow-writes; rejects critical AssumptionAuditor flags unless overrideAudit=true with non-empty overrideReason.',
    requiresSeriesData: false,
    inputSchema: {
      'type': 'object',
      'required': ['hypothesis'],
      'properties': {
        'hypothesis': {
          'type': 'object',
          'required': ['asOfDate', 'affectedTickers'],
        },
        'sourceEnvelope': {'type': 'object'},
        'sourceToken': {'type': 'string'},
        'overrideAudit': {'type': 'boolean', 'default': false},
        'overrideReason': {'type': 'string'},
      },
    },
  ),
  HeadlessToolSpec(
    toolId: 'pin_run',
    mcpName: 'pin_run',
    description:
        'Pin a ToolIoEnvelope (or z1:/j1: compact token) with optional thesis note into fc_run_journal_entries_v2 (--prefs-file) or sidecar mcp_inbox.json. Requires --allow-writes; rejects critical AssumptionAuditor flags unless overrideAudit=true with non-empty overrideReason.',
    requiresSeriesData: false,
    inputSchema: {
      'type': 'object',
      'properties': {
        'envelope': {'type': 'object'},
        'token': {'type': 'string'},
        'note': {'type': 'string'},
        'overrideAudit': {'type': 'boolean', 'default': false},
        'overrideReason': {'type': 'string'},
      },
    },
  ),
];

/// Builds a self-contained AI prompt bundling a tool's live envelope state,
/// canonical example inputs, unit conventions, and active audit flags (#316).
String buildToolAiPrompt({
  required String toolId,
  required Map<String, dynamic> currentEnvelopeJson,
  Map<String, dynamic>? exampleInputs,
  List<String> activeAuditFlags = const [],
}) {
  const pretty = JsonEncoder.withIndent('  ');
  final spec = kHeadlessToolSpecs.where((s) => s.toolId == toolId).firstOrNull;
  final buf = StringBuffer()
    ..writeln('Update or analyze the "$toolId" ToolIoEnvelope below.')
    ..writeln();
  if (spec != null) {
    buf
      ..writeln('Tool Description: ${spec.description}')
      ..writeln();
  }
  buf
    ..writeln('Unit & Validation Rules:')
    ..writeln('- Rates use decimal form by default (e.g., 0.07 = 7%). Only pass percent numbers when explicitly setting "rateUnit": "percent".')
    ..writeln('- Portfolio weights (priorWeights) must sum to 1.0 unless omitted; weightsPct sums to 100.')
    ..writeln('- Keep "schemaVersion": 1 and "tool": "$toolId".')
    ..writeln();
  if (activeAuditFlags.isNotEmpty) {
    buf.writeln('Active AssumptionAuditor Flags:');
    for (final f in activeAuditFlags) {
      buf.writeln('- $f');
    }
    buf.writeln();
  }
  final resolvedExample = exampleInputs ?? kToolExampleInputs[toolId];
  if (resolvedExample != null && resolvedExample.isNotEmpty) {
    buf
      ..writeln('Example inputs for "$toolId":')
      ..writeln('```json')
      ..writeln(pretty.convert(resolvedExample))
      ..writeln('```')
      ..writeln();
  }
  buf
    ..writeln('Current live ToolIoEnvelope:')
    ..writeln('```json')
    ..writeln(pretty.convert(currentEnvelopeJson))
    ..writeln('```')
    ..writeln()
    ..writeln('Return a valid updated ToolIoEnvelope JSON code block matching tool "$toolId".');
  return buf.toString();
}
