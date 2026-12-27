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
  'pca': {
    'tickers': ['VTI', 'VXUS', 'BND', 'GLD'],
  },
  'tactical_allocation': {
    'tickers': ['SPY', 'EFA', 'IEF', 'SHY'],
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
    'tickers': ['VTI', 'SPY'],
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
];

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
