import 'tool_schema_registry.dart';

/// Tool execution mode for BYOK AI chat (#319 + function calling).
enum AiToolMode {
  /// Pure chat — no local calculators or tool schemas sent.
  off,

  /// Single-shot `#230` regex pre-grounding (1 request per turn).
  fastRegex230,

  /// Native multi-round tool/function calling across all 29 engines,
  /// `run_pipeline`, verification helpers, and read-only DB/workspace tools.
  nativeTools,
}

extension AiToolModeMeta on AiToolMode {
  String get label => switch (this) {
        AiToolMode.off => 'Off',
        AiToolMode.fastRegex230 => 'Fast',
        AiToolMode.nativeTools => 'Tools',
      };

  String get description => switch (this) {
        AiToolMode.off => 'Chat only (0 local tool calls)',
        AiToolMode.fastRegex230 =>
          'Single-shot deterministic grounding (saves quota)',
        AiToolMode.nativeTools => 'Full tool calling (29 engines + pipelines)',
      };
}

/// Normalized provider-agnostic tool declaration sent to Gemini / OpenAI /
/// Anthropic / Ollama / OpenAI-compatible endpoints.
class AiToolDeclaration {
  final String name;
  final String description;
  final Map<String, dynamic> parameters;

  const AiToolDeclaration({
    required this.name,
    required this.description,
    required this.parameters,
  });
}

/// Normalized tool invocation parsed from a model response.
class AiToolCall {
  final String id;
  final String name;
  final Map<String, dynamic> arguments;
  final String? rawArgumentsError;

  const AiToolCall({
    required this.id,
    required this.name,
    required this.arguments,
    this.rawArgumentsError,
  });
}

/// Trace record displayed as a collapsible chip in `AiChatPanel`.
class AiToolCallTrace {
  final String tool;
  final String summarizedArgs;
  final String? runId;
  final String? auditStatus;
  final int durationMs;
  final String? studioToolId;
  final String outputPreview;
  final bool isError;

  const AiToolCallTrace({
    required this.tool,
    required this.summarizedArgs,
    this.runId,
    this.auditStatus,
    this.durationMs = 0,
    this.studioToolId,
    required this.outputPreview,
    this.isError = false,
  });
}

/// Result returned by an [AiToolExecutor] back into the multi-round loop.
class AiToolResult {
  final String callId;
  final String name;
  final String contentJson;
  final bool isError;
  final AiToolCallTrace trace;

  const AiToolResult({
    required this.callId,
    required this.name,
    required this.contentJson,
    this.isError = false,
    required this.trace,
  });
}

/// Recursively strips JSON Schema keywords rejected by Gemini `v1beta`
/// `functionDeclarations` (`additionalProperties`, `$schema`, `default`,
/// `minItems`, `maxItems`, etc.) and normalizes empty objects/arrays.
Map<String, dynamic> sanitizeSchemaForGemini(Map<String, dynamic> schema) {
  const droppedKeys = <String>{
    'additionalProperties',
    '\$schema',
    'default',
    'minItems',
    'maxItems',
    'minimum',
    'maximum',
    'examples',
    'title',
  };

  Object? cleanNode(Object? node) {
    if (node is Map) {
      final out = <String, dynamic>{};
      for (final entry in node.entries) {
        final key = entry.key.toString();
        if (droppedKeys.contains(key)) continue;
        final val = entry.value;
        if (key == 'properties' && val is Map) {
          final props = <String, dynamic>{};
          for (final pe in val.entries) {
            final cleanedProp = cleanNode(pe.value);
            if (cleanedProp is Map<String, dynamic>) {
              // Ensure untyped property descriptions still declare a type for Gemini.
              if (!cleanedProp.containsKey('type') &&
                  !cleanedProp.containsKey('anyOf') &&
                  !cleanedProp.containsKey('properties')) {
                cleanedProp['type'] = 'string';
              }
              props[pe.key.toString()] = cleanedProp;
            }
          }
          out['properties'] = props;
        } else if (key == 'items') {
          final cleanedItems = cleanNode(val);
          if (cleanedItems is Map<String, dynamic>) {
            if (!cleanedItems.containsKey('type') &&
                !cleanedItems.containsKey('properties')) {
              cleanedItems['type'] = 'string';
            }
            out['items'] = cleanedItems;
          } else {
            out['items'] = <String, dynamic>{'type': 'string'};
          }
        } else if (key == 'required' && val is List) {
          out['required'] = [for (final r in val) r.toString()];
        } else if (key == 'enum' && val is List) {
          out['enum'] = [for (final e in val) e.toString()];
        } else if (key == 'oneOf' || key == 'anyOf') {
          // Collapse simple union keywords safely when possible.
          if (val is List && val.isNotEmpty) {
            final first = cleanNode(val.first);
            if (first is Map<String, dynamic>) {
              for (final fe in first.entries) {
                out.putIfAbsent(fe.key, () => fe.value);
              }
            }
          }
        } else {
          out[key] = cleanNode(val);
        }
      }
      // Gemini rejects `type: 'object'` with missing `properties` on nested
      // non-empty parameter declarations unless properties map is present or omitted cleanly.
      if (out['type'] == 'object' &&
          out['properties'] is Map &&
          (out['properties'] as Map).isEmpty) {
        out.remove('properties');
      }
      return out;
    }
    if (node is List) {
      return [for (final item in node) cleanNode(item)];
    }
    return node;
  }

  final cleaned = cleanNode(schema);
  if (cleaned is Map<String, dynamic>) {
    cleaned.putIfAbsent('type', () => 'object');
    return cleaned;
  }
  return <String, dynamic>{'type': 'object'};
}

/// Core declarations always exposed in `nativeTools` mode (~8 compact tools).
List<AiToolDeclaration> coreAiToolDeclarations() => const [
      AiToolDeclaration(
        name: 'list_saved_portfolios',
        description: 'List saved user portfolios and their holdings/benchmarks.',
        parameters: {'type': 'object', 'properties': {}},
      ),
      AiToolDeclaration(
        name: 'list_tickers',
        description:
            'List tickers available in the local Market DB and bundled factor dataset.',
        parameters: {
          'type': 'object',
          'properties': {
            'query': {'type': 'string', 'description': 'Optional symbol filter.'},
            'limit': {'type': 'integer', 'description': 'Max rows (default 50).'},
          },
        },
      ),
      AiToolDeclaration(
        name: 'get_fred_series',
        description:
            'List downloaded FRED macro series or fetch recent observations for a seriesId.',
        parameters: {
          'type': 'object',
          'properties': {
            'seriesId': {'type': 'string', 'description': 'e.g. DGS10, VIXCLS, FEDFUNDS.'},
            'asOfDate': {'type': 'string', 'description': 'Optional YYYY-MM-DD cutoff.'},
            'limit': {'type': 'integer', 'description': 'Max observations (default 60).'},
          },
        },
      ),
      AiToolDeclaration(
        name: 'get_run_journal',
        description: 'Read recent saved/pinned calculation runs from Run Journal.',
        parameters: {
          'type': 'object',
          'properties': {
            'limit': {'type': 'integer', 'description': 'Max entries (default 15).'},
            'tool': {'type': 'string', 'description': 'Optional toolId filter.'},
          },
        },
      ),
      AiToolDeclaration(
        name: 'get_due_hypotheses',
        description: 'Read unreviewed investment hypotheses currently due for review.',
        parameters: {'type': 'object', 'properties': {}},
      ),
      AiToolDeclaration(
        name: 'get_tool_schema',
        description:
            'Look up the JSON input schema and canonical example inputs for any of the 29 calculator toolIds.',
        parameters: {
          'type': 'object',
          'required': ['tool'],
          'properties': {
            'tool': {'type': 'string', 'description': 'Calculator toolId (e.g. factor_xray).'},
          },
        },
      ),
      AiToolDeclaration(
        name: 'run_calculator',
        description:
            'Execute any of the 29 pure-Dart calculation engines by toolId with validated JSON inputs. Call get_tool_schema first if unsure about keys.',
        parameters: {
          'type': 'object',
          'required': ['tool', 'inputs'],
          'properties': {
            'tool': {'type': 'string', 'description': 'Exact toolId from the 29-engine catalog.'},
            'inputs': {'type': 'object', 'description': 'Engine input map.'},
            'asOfDate': {'type': 'string', 'description': 'Optional YYYY-MM or YYYY-MM-DD cutoff.'},
            'seed': {'type': 'integer', 'description': 'Optional deterministic PRNG seed.'},
          },
        },
      ),
      AiToolDeclaration(
        name: 'run_pipeline',
        description:
            'Execute a multi-step DAG recipe chaining calculation engines with \$ref bindings, AssumptionAuditor gating, and replay token.',
        parameters: {
          'type': 'object',
          'required': ['recipe'],
          'properties': {
            'recipe': {
              'type': 'object',
              'required': ['steps'],
              'properties': {
                'schemaVersion': {'type': 'integer'},
                'name': {'type': 'string'},
                'asOfDate': {'type': 'string'},
                'seed': {'type': 'integer'},
                'haltOnCritical': {'type': 'boolean'},
                'steps': {
                  'type': 'array',
                  'items': {
                    'type': 'object',
                    'properties': {
                      'id': {'type': 'string'},
                      'tool': {'type': 'string'},
                      'dependsOn': {
                        'type': 'array',
                        'items': {'type': 'string'},
                      },
                      'inputs': {'type': 'object'},
                    },
                  },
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

const Map<String, List<String>> _engineKeywords = {
  'retirement_fire': ['retire', 'fire', 'coast', 'nest egg', 'savings', '401k', 'spend'],
  'monte_carlo': ['monte carlo', 'simulation', 'percentile', 'probability', 'success rate', 'alm', 'goal'],
  'dynamic_withdrawal': ['withdrawal', 'guardrail', 'swr', 'sequence', 'mortality', 'vp'],
  'social_security': ['social security', 'ss ', 'claiming', 'spousal', 'survivor', 'pia'],
  'tips_ladder': ['tips', 'ladder', 'real yield', 'inflation floor', 'rung'],
  'balance_sheet': ['balance sheet', 'net worth', 'iso', 'amt', 'ltv', 'equity grant', 'liquid'],
  'tax_loss_harvesting': ['tax-loss', 'tax loss', 'harvest', 'tlh', 'wash sale', 'lot'],
  'tax_location': ['asset location', 'tax location', 'roth', 'taxable', 'deferred'],
  'tax_phase2': ['rmd', 'qcd', 'roth conversion', 'irmaa', 'bracket'],
  'roth_traditional': ['roth', 'traditional', 'backdoor', 'conversion'],
  'portfolio_backtest': ['backtest', 'rebalance', 'drawdown', 'cagr', 'sharpe', 'portfolio'],
  'portfolio_optimizer': ['optimize', 'optimizer', 'min variance', 'max sharpe', 'risk parity', 'weights'],
  'black_litterman': ['black-litterman', 'black litterman', 'views', 'equilibrium'],
  'tactical_allocation': ['tactical', 'momentum', 'dual momentum', 'regime', 'trend'],
  'factor_regression': ['factor', 'fama', 'french', 'smb', 'hml', 'rmw', 'cma', 'alpha'],
  'factor_xray': ['xray', 'x-ray', 'overlap', 'etf overlap', 'exposure'],
  'capm': ['capm', 'beta', 'treynor', 'jensen', 'sml'],
  'pca': ['pca', 'principal component', 'eigen', 'scree'],
  'tail_risk': ['tail', 'var', 'cvar', 'cornish', 'copula', 'kurtosis', 'skew', 'bootstrap'],
  'regime_switching': ['markov', 'regime switching', 'stress test', 'crisis', 'shock'],
  'manager_performance': ['manager', 'brinson', 'attribution', 'information ratio', 'tracking error'],
  'synthetic_benchmark': ['synthetic', 'benchmark', 'mag 7', 'mag-7', 'ex-'],
  'fixed_income': ['bond', 'duration', 'convexity', 'ytm', 'yield', 'treasury', 'coupon'],
  'options_stress': ['option', 'black-scholes', 'delta', 'gamma', 'vega', 'theta', 'put', 'call'],
  'fx_decomposition': ['fx', 'currency', 'hedge', 'eur', 'gbp', 'jpy', 'cad', 'dexus'],
  'trading_friction': ['friction', 'slippage', 'spread', 'impact', 'turnover', 'commission'],
  'tvm_loan': ['loan', 'mortgage', 'amortiz', 'tvm', 'pmt', 'pv', 'fv', 'irr', 'npv'],
  'valuation': ['valuation', 'dcf', 'dupont', 'altman', 'graham', 'intrinsic'],
  'dca': ['dca', 'dollar cost', 'lump sum'],
};

const List<String> _verificationToolIds = [
  'audit_envelope',
  'diff_runs',
  'cross_engine_sanity',
  'render_memo',
  'encode_token',
  'decode_token',
];

const List<String> _extraReadToolIds = [
  'get_series_provenance',
  'get_events',
];

/// Selects core tools plus up to [maxDynamicEngines] keyword-matched
/// `kHeadlessToolSpecs` (and verification/DB helpers when relevant) so tool
/// payloads stay compact (~8–13 tools) for free-tier and local models.
List<AiToolDeclaration> selectToolsForPrompt(
  String prompt, {
  int maxDynamicEngines = 5,
}) {
  final lower = prompt.toLowerCase();
  final out = <AiToolDeclaration>[...coreAiToolDeclarations()];
  final seen = <String>{for (final d in out) d.name};

  final scored = <({String toolId, int score})>[];
  for (final entry in _engineKeywords.entries) {
    int score = 0;
    for (final kw in entry.value) {
      if (lower.contains(kw)) score++;
    }
    if (lower.contains(entry.key.replaceAll('_', ' ')) ||
        lower.contains(entry.key)) {
      score += 3;
    }
    if (score > 0) scored.add((toolId: entry.key, score: score));
  }
  scored.sort((a, b) => b.score.compareTo(a.score));

  for (final item in scored.take(maxDynamicEngines)) {
    final spec =
        kHeadlessToolSpecs.where((s) => s.toolId == item.toolId).firstOrNull;
    if (spec == null || seen.contains(spec.mcpName)) continue;
    seen.add(spec.mcpName);
    out.add(
      AiToolDeclaration(
        name: spec.mcpName,
        description: spec.description,
        parameters: spec.inputSchema,
      ),
    );
  }

  // Conditionally include verification helpers when prompt mentions them.
  if (lower.contains('audit') ||
      lower.contains('diff') ||
      lower.contains('sanity') ||
      lower.contains('memo') ||
      lower.contains('token') ||
      lower.contains('z1:') ||
      lower.contains('compare')) {
    for (final id in _verificationToolIds) {
      final spec =
          kMcpUtilityToolSpecs.where((s) => s.toolId == id).firstOrNull;
      if (spec == null || seen.contains(spec.mcpName)) continue;
      seen.add(spec.mcpName);
      out.add(
        AiToolDeclaration(
          name: spec.mcpName,
          description: spec.description,
          parameters: spec.inputSchema,
        ),
      );
    }
  }

  if (lower.contains('provenance') ||
      lower.contains('8-k') ||
      lower.contains('filing') ||
      lower.contains('event') ||
      lower.contains('earnings') ||
      lower.contains('catalyst')) {
    for (final id in _extraReadToolIds) {
      final spec =
          kMcpUtilityToolSpecs.where((s) => s.toolId == id).firstOrNull;
      if (spec == null || seen.contains(spec.mcpName)) continue;
      seen.add(spec.mcpName);
      out.add(
        AiToolDeclaration(
          name: spec.mcpName,
          description: spec.description,
          parameters: spec.inputSchema,
        ),
      );
    }
  }

  return out;
}

/// Compact 1-line index of all 29 pure-Dart engine toolIds for system prompts.
String compactEngineCatalogLine() =>
    kHeadlessToolSpecs.map((s) => s.toolId).join(', ');
