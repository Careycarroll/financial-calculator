import 'dart:convert';

/// Metadata descriptor for one MCP prompt template (#315).
class McpPromptSpec {
  final String name;
  final String description;
  final List<Map<String, dynamic>> arguments;

  const McpPromptSpec({
    required this.name,
    required this.description,
    this.arguments = const [],
  });

  Map<String, dynamic> toMcpPromptJson() => {
        'name': name,
        'description': description,
        'arguments': arguments,
      };
}

/// Canonical pure-Dart MCP prompt definitions shared by `McpStdioServer` and
/// Flutter's `HypothesisContextService`.
const List<McpPromptSpec> kMcpPromptSpecs = [
  McpPromptSpec(
    name: 'thesis_to_envelope',
    description:
        'Convert an investment thesis or catalyst discussion into a valid hypothesis_journal ToolIoEnvelope JSON payload.',
    arguments: [
      {
        'name': 'asOfDate',
        'description': 'Optional anchor date (YYYY-MM-DD); defaults to today.',
        'required': false,
      },
    ],
  ),
  McpPromptSpec(
    name: 'ic_portfolio_review',
    description:
        'Structured Investment Committee review prompt requesting deterministic tool calls, provenance checks, and AssumptionAuditor flags.',
    arguments: [
      {
        'name': 'tickers',
        'description': 'Comma-separated tickers under review (e.g., VTI,VXUS,BND).',
        'required': false,
      },
      {
        'name': 'benchmarkTicker',
        'description': 'Optional benchmark ticker (default SPY / MKT).',
        'required': false,
      },
      {
        'name': 'asOfDate',
        'description': 'Optional point-in-time cutoff (YYYY-MM or YYYY-MM-DD).',
        'required': false,
      },
    ],
  ),
  McpPromptSpec(
    name: 'post_mortem_review',
    description:
        'Post-mortem evaluation template comparing a due hypothesis prediction against realized benchmark-relative outcomes.',
    arguments: [
      {
        'name': 'hypothesisId',
        'description': 'Optional hypothesis ID to reference.',
        'required': false,
      },
    ],
  ),
];

/// Pure-Dart prompt asking an AI assistant to emit a valid
/// `hypothesis_journal` `ToolIoEnvelope` JSON payload.
String buildAiThesisPrompt({String? asOfDate}) {
  final now = DateTime.now();
  final dateStr = (asOfDate != null && asOfDate.trim().isNotEmpty)
      ? asOfDate.trim()
      : '${now.year.toString().padLeft(4, '0')}-'
          '${now.month.toString().padLeft(2, '0')}-'
          '${now.day.toString().padLeft(2, '0')}';
  final template = {
    'schemaVersion': 1,
    'tool': 'hypothesis_journal',
    'engineVersion': '1.0.0',
    'timestamp': now.toUtc().toIso8601String(),
    'inputs': {
      'hypotheses': [
        {
          'id': 'hyp_${dateStr.replaceAll('-', '')}_short_slug',
          'asOfDate': dateStr,
          'category':
              'macro | industry | earnings | policy | geopolitical | positionThesis',
          'eventSummary': '1-2 sentence event or catalyst summary',
          'reasoning': 'Why this affects the ticker(s) vs benchmark',
          'invalidationNote':
              'Specific measurable condition that proves this wrong',
          'dataPoints': [
            {
              'label': 'Metric name',
              'value': 'Value',
              'unit': '%',
              'source': 'Source',
            },
          ],
          'articles': [
            {
              'title': 'Headline',
              'url': 'https://...',
              'source': 'Source',
              'excerpt': 'Key quote',
            },
          ],
          'affectedTickers': ['SMH'],
          'direction': 'bullish | bearish | relativeOutperform',
          'benchmarkTicker': 'SPY',
          'counterfactualTicker': 'SGOV',
          'horizonDays': 63,
          'confidence': 3,
          'decision': 'hold | swap | watch',
          'positionSizePct': 5.0,
          'expectedExcessDecimal': 0.03,
          'stopRule': 'Exit if relative drawdown exceeds -10%',
          'createdAt': now.toUtc().toIso8601String(),
        },
      ],
      'reviews': [],
    },
  };
  return '''Convert the investment thesis/decision from our discussion into valid JSON matching the Financial Calculator Hypothesis Journal schema below.
Return ONLY a single ```json code block.
Rules:
- Use exact enum names shown for category, direction, and decision.
- horizonDays should be one of: 14, 30, 63, 126, 252.
- confidence must be an integer 1-5.
- expectedExcessDecimal must be a decimal (e.g. 0.03 for +3%).
- counterfactualTicker is optional (e.g. "SGOV" cash hurdle or an incumbent holding).
- Omit unknown optional fields or keep concise.

Schema & example:
```json
${const JsonEncoder.withIndent('  ').convert(template)}
```''';
}

/// Renders one registered MCP prompt by [name] with optional [args].
String renderMcpPrompt(String name, Map<String, dynamic> args) {
  switch (name) {
    case 'thesis_to_envelope':
      return buildAiThesisPrompt(asOfDate: args['asOfDate'] as String?);

    case 'ic_portfolio_review':
      final tickers = (args['tickers'] as String?)?.trim();
      final bench = (args['benchmarkTicker'] as String?)?.trim();
      final asOf = (args['asOfDate'] as String?)?.trim();
      return '''Conduct a disciplined Investment Committee portfolio review using read-only Financial Calculator MCP tools.

Scope:
- Tickers: ${tickers != null && tickers.isNotEmpty ? tickers : 'Check list_saved_portfolios / list_tickers'}
- Benchmark: ${bench != null && bench.isNotEmpty ? bench : 'SPY (or MKT fallback)'}
- As-Of Cutoff: ${asOf != null && asOf.isNotEmpty ? asOf : 'Live (note vintage limitations!)'}

Required workflow:
1. Inspect series coverage and fallbacks with `get_series_provenance` (and `get_events` / `get_fred_series` for macro context).
2. Run `calc_portfolio_backtest`, `calc_portfolio_optimizer`, and `calc_factor_regression` using deterministic `asOfDate` and `decimal` rates.
3. Run `cross_engine_sanity` across overlapping outputs and `audit_envelope` on each run.
4. Present a BLUF memo summarizing risk/return, factor tilts, drawdown, critical audit flags, and explicit invalidation criteria.''';

    case 'post_mortem_review':
      final id = (args['hypothesisId'] as String?)?.trim();
      return '''Evaluate ${id != null && id.isNotEmpty ? 'hypothesis "$id"' : 'all due hypotheses'} using read-only Financial Calculator MCP tools.

Workflow:
1. Retrieve pending/due theses with `get_due_hypotheses` and relevant catalysts with `get_events`.
2. Measure realized benchmark-relative performance up to the thesis horizon without look-ahead leakage.
3. Draft a concise post-mortem: (a) Thesis vs. Realized Outcome, (b) Whether the catalyst played out for the right reason or luck, (c) Lessons for confidence calibration, and (d) Suggested follow-up action.''';

    default:
      throw FormatException('Unknown prompt "$name".');
  }
}
