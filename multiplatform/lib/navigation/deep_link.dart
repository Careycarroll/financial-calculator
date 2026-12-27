import '../models/tool_io_envelope.dart';

/// Default custom URL scheme prefix emitted by headless CLI/MCP runs (#292).
const String kDefaultOpenUrlBase = 'fincalc://open';

/// Maps CLI/adapter `ToolIoEnvelope.tool` identifiers to Flutter `StudioTool.id`
/// route slugs.
const Map<String, String> kEnvelopeToolToStudioId = {
  'monte_carlo': 'monte-carlo',
  'dca': 'dca-comparator',
  'portfolio_backtest': 'portfolio-backtest',
  'black_litterman': 'black-litterman',
  'portfolio_optimizer': 'portfolio-optimizer',
  'capm': 'capm-sml',
  'factor_regression': 'factor-lab',
  'fixed_income': 'fixed-income',
  'options_stress': 'options-stress',
  'retirement_fire': 'retirement-fire',
  'roth_traditional': 'roth-traditional',
  'tax_location': 'retirement-fire',
  'tax_phase2': 'retirement-fire',
  'tvm_loan': 'tvm-loans',
  'valuation': 'valuation-10k',
  'pca': 'pca-eigen',
  'tactical_allocation': 'tactical-allocation',
  'manager_performance': 'manager-perf',
  'trading_friction': 'portfolio-backtest',
  'dynamic_withdrawal': 'retirement-fire',
  'regime_switching': 'monte-carlo',
  'tail_risk': 'monte-carlo',
  'synthetic_benchmark': 'portfolio-backtest',
  'factor_xray': 'factor-xray',
  'social_security': 'retirement-income',
  'tips_ladder': 'retirement-income',
  'balance_sheet': 'personal-balance-sheet',
  'fx_decomposition': 'portfolio-backtest',
  'tax_loss_harvesting': 'tax-loss-harvesting',
  'pipeline_studio': 'pipeline-studio',
  'run_pipeline': 'pipeline-studio',
  'portfolio_drift': 'portfolio-drift-alerts',
};

/// Resolves the Flutter `StudioTool.id` for an envelope/CLI tool name.
String studioToolIdForEnvelopeTool(String tool) {
  final clean = tool.trim();
  return kEnvelopeToolToStudioId[clean] ?? clean.replaceAll('_', '-');
}

/// Parsed deep link target for both Web hash routing and `fincalc://` URLs.
class DeepLinkTarget {
  final String? toolId;
  final String? runToken;
  final ToolIoEnvelope? envelope;
  final String? error;

  const DeepLinkTarget({
    this.toolId,
    this.runToken,
    this.envelope,
    this.error,
  });

  bool get isEmpty =>
      (toolId == null || toolId!.isEmpty) &&
      (runToken == null || runToken!.isEmpty) &&
      envelope == null &&
      error == null;
}

/// Parses Web hash routes (`#/portfolio-backtest?run=z1:...`), query strings
/// (`?tool=monte-carlo&run=j1:...`), and macOS custom URLs
/// (`fincalc://open?tool=monte-carlo&run=z1:...`).
DeepLinkTarget parseDeepLinkUri(Uri uri) {
  String? toolId;
  String? runToken;

  // 1. Query parameters on outer URI.
  if (uri.queryParameters.isNotEmpty) {
    toolId = _cleanNonEmpty(uri.queryParameters['tool']);
    runToken = _cleanNonEmpty(uri.queryParameters['run']);
  }

  // 2. Fragment / hash route (Web `#/portfolio-backtest?run=...`).
  if (uri.fragment.isNotEmpty) {
    final frag = uri.fragment.startsWith('/') ? uri.fragment : '/${uri.fragment}';
    final fragUri = Uri.tryParse('http://local$frag');
    if (fragUri != null) {
      final segs =
          fragUri.pathSegments.where((s) => s.trim().isNotEmpty).toList();
      if (segs.isNotEmpty && toolId == null) {
        toolId = _cleanNonEmpty(segs.first);
      }
      toolId ??= _cleanNonEmpty(fragUri.queryParameters['tool']);
      runToken ??= _cleanNonEmpty(fragUri.queryParameters['run']);
    }
  }

  // 3. Custom scheme host (`fincalc://<tool-id>` when host != `open`).
  if (toolId == null &&
      uri.scheme.toLowerCase() == 'fincalc' &&
      uri.host.isNotEmpty &&
      uri.host.toLowerCase() != 'open') {
    toolId = _cleanNonEmpty(uri.host);
  }

  // 4. Fallback path segment (`fincalc://open/<tool-id>`).
  if (toolId == null && uri.scheme.toLowerCase() == 'fincalc') {
    final segs = uri.pathSegments.where((s) => s.trim().isNotEmpty).toList();
    if (segs.isNotEmpty) {
      toolId = _cleanNonEmpty(segs.first);
    }
  }

  ToolIoEnvelope? envelope;
  String? error;
  if (runToken != null) {
    try {
      envelope = ToolIoEnvelope.decodeCompactToken(runToken);
      toolId ??= studioToolIdForEnvelopeTool(envelope.tool);
    } catch (e) {
      error = 'Could not decode run token from link: $e';
    }
  }

  if (toolId != null) {
    toolId = studioToolIdForEnvelopeTool(toolId);
  }

  return DeepLinkTarget(
    toolId: toolId,
    runToken: runToken,
    envelope: envelope,
    error: error,
  );
}

/// Builds a shareable `openUrl` linking straight back into the Flutter UI.
///
/// Uses `fincalc://open?tool=<id>&run=<token>` by default, or Web hash routing
/// (`<base>/#/<id>?run=<token>`) when [baseUrl] is an `http`/`https` URL.
String buildOpenUrl({
  required String tool,
  required String runToken,
  String? baseUrl,
}) {
  final studioId = studioToolIdForEnvelopeTool(tool);
  final rawBase = (baseUrl != null && baseUrl.trim().isNotEmpty)
      ? baseUrl.trim()
      : kDefaultOpenUrlBase;
  final trimmed = rawBase.endsWith('/')
      ? rawBase.substring(0, rawBase.length - 1)
      : rawBase;
  final encodedToken = Uri.encodeQueryComponent(runToken);
  final encodedTool = Uri.encodeQueryComponent(studioId);

  if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
    return '$trimmed/#/$encodedTool?run=$encodedToken';
  }
  final sep = trimmed.contains('?') ? '&' : '?';
  return '$trimmed${sep}tool=$encodedTool&run=$encodedToken';
}

String? _cleanNonEmpty(String? v) {
  if (v == null) return null;
  final t = v.trim();
  return t.isEmpty ? null : t;
}
