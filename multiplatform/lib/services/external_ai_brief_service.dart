import 'dart:convert';

import '../models/assumption_auditor.dart';
import '../models/investing_objective.dart';
import '../models/tool_io_envelope.dart';
import '../models/tool_schema_registry.dart';

/// Optional non-secret workspace snapshots explicitly opted into by the user.
class ExternalAiWorkspaceBundle {
  final Map<String, dynamic>? selectedPortfolio;
  final List<String> availableTickers;
  final List<Map<String, dynamic>> pinnedRuns;
  final Map<String, dynamic>? balanceSheetSummary;
  final Map<String, dynamic>? retirementPlanSummary;
  final List<Map<String, dynamic>> taxLotsSummary;
  final List<Map<String, dynamic>> hypotheses;

  const ExternalAiWorkspaceBundle({
    this.selectedPortfolio,
    this.availableTickers = const [],
    this.pinnedRuns = const [],
    this.balanceSheetSummary,
    this.retirementPlanSummary,
    this.taxLotsSummary = const [],
    this.hypotheses = const [],
  });
}

/// Kind of JSON payload detected when pasting an external AI response back in.
enum PastedAiPayloadKind {
  envelope,
  pipelineRecipe,
}

/// Parsed paste-back payload ready for audit preview and studio routing.
class ParsedPastedAiPayload {
  final PastedAiPayloadKind kind;
  final Map<String, dynamic> rawJson;
  final ToolIoEnvelope? envelope;
  final AuditReport? audit;
  final String? toolId;
  final String? recipeName;
  final int stepCount;

  const ParsedPastedAiPayload({
    required this.kind,
    required this.rawJson,
    this.envelope,
    this.audit,
    this.toolId,
    this.recipeName,
    this.stepCount = 0,
  });

  bool get safeForAutomation => audit?.safeForAutomation ?? true;
}

/// Compiles a zero-API, privacy-gated Markdown Master Prompt for any external
/// AI chat (Gemini, Claude, ChatGPT, or MCP client). Pure Dart — no Flutter or
/// `dart:io` imports.
String buildExternalAiBrief({
  required InvestingObjective objective,
  required ExternalAiContextOptions options,
  ExternalAiWorkspaceBundle bundle = const ExternalAiWorkspaceBundle(),
}) {
  const pretty = JsonEncoder.withIndent('  ');
  final buf = StringBuffer();

  // 1. Role & Grounding Rules
  buf
    ..writeln('# Financial Intelligence — External AI Planning Brief')
    ..writeln()
    ..writeln('## 1. Role & Grounding Rules')
    ..writeln(
      'You are an analytical investment planning partner working with the **Financial Intelligence** workstation.',
    )
    ..writeln('- **Never invent calculations or historical return numbers.** Every projection, backtest, factor regression, tax estimate, or Monte Carlo statistic must be computed by the workstation\'s deterministic engines.')
    ..writeln('- Design exact, schema-valid inputs for the deterministic tools listed in Section 4 so I can paste your JSON straight back into the app, run it locally, and paste the verified outputs (**Min** or **Memo**) back to you.')
    ..writeln('- When I share verified outputs, cite exact numbers and `runId` values verbatim and call out any `AssumptionAuditor` flags or warnings.')
    ..writeln('- Only propose tickers listed in the Available Tickers section (when provided) or flag any missing ticker so I can sync it first.')
    ..writeln();

  // 2. Investing Objective & Constraints
  buf
    ..writeln('## 2. Investing Objective & Constraints')
    ..writeln('- **Goal Preset:** ${objective.preset.label}')
    ..writeln('- **Time Horizon:** ${objective.horizonYears} years')
    ..writeln(
      '- **Target Goal / Spending:** ${objective.targetGoal.trim().isEmpty ? '(not specified — ask if needed)' : objective.targetGoal.trim()}',
    )
    ..writeln(
      '- **Risk Tolerance / Drawdown Comfort:** ${objective.riskTolerance.trim().isEmpty ? '(not specified)' : objective.riskTolerance.trim()}',
    );
  if (objective.accountMix.trim().isNotEmpty) {
    buf.writeln('- **Account Mix (Taxable / Trad / Roth):** ${objective.accountMix.trim()}');
  }
  if (objective.constraintsAndQuestions.trim().isNotEmpty) {
    buf
      ..writeln()
      ..writeln('### Constraints & Open Questions')
      ..writeln(objective.constraintsAndQuestions.trim());
  }
  buf.writeln();

  // 3. Selected Workspace Context (strict opt-in; never includes unchecked stores or keys)
  buf
    ..writeln('## 3. Selected Workspace Context')
    ..writeln(
      '_Only explicitly checked non-secret workspace items are included below. No API keys or credentials are ever exported._',
    )
    ..writeln();

  var includedAny = false;
  if (options.includePortfolio && bundle.selectedPortfolio != null) {
    includedAny = true;
    buf
      ..writeln('### Selected Saved Portfolio')
      ..writeln('```json')
      ..writeln(pretty.convert(bundle.selectedPortfolio))
      ..writeln('```')
      ..writeln();
  }

  if (options.includeTickers && bundle.availableTickers.isNotEmpty) {
    includedAny = true;
    final cleanTickers = bundle.availableTickers
        .map((t) => t.trim().toUpperCase())
        .where((t) => t.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    buf
      ..writeln('### Available Local Tickers (${cleanTickers.length})')
      ..writeln(cleanTickers.join(', '))
      ..writeln();
  }

  if (options.includePinnedRuns && bundle.pinnedRuns.isNotEmpty) {
    includedAny = true;
    buf
      ..writeln('### Pinned Run Journal Snapshots (${bundle.pinnedRuns.length})')
      ..writeln('```json')
      ..writeln(pretty.convert(bundle.pinnedRuns))
      ..writeln('```')
      ..writeln();
  }

  if (options.includePersonalFinances) {
    final hasAny = bundle.balanceSheetSummary != null ||
        bundle.retirementPlanSummary != null ||
        bundle.taxLotsSummary.isNotEmpty;
    if (hasAny) {
      includedAny = true;
      buf.writeln('### Personal Finances (Opt-In Snapshot)');
      if (bundle.balanceSheetSummary != null) {
        buf
          ..writeln('#### Balance Sheet')
          ..writeln('```json')
          ..writeln(pretty.convert(bundle.balanceSheetSummary))
          ..writeln('```');
      }
      if (bundle.retirementPlanSummary != null) {
        buf
          ..writeln('#### Retirement Plan')
          ..writeln('```json')
          ..writeln(pretty.convert(bundle.retirementPlanSummary))
          ..writeln('```');
      }
      if (bundle.taxLotsSummary.isNotEmpty) {
        buf
          ..writeln('#### Tax Lots (${bundle.taxLotsSummary.length})')
          ..writeln('```json')
          ..writeln(pretty.convert(bundle.taxLotsSummary))
          ..writeln('```');
      }
      buf.writeln();
    }
  }

  if (options.includeHypotheses && bundle.hypotheses.isNotEmpty) {
    includedAny = true;
    buf
      ..writeln('### Open / Due Hypotheses (${bundle.hypotheses.length})')
      ..writeln('```json')
      ..writeln(pretty.convert(bundle.hypotheses))
      ..writeln('```')
      ..writeln();
  }

  if (!includedAny) {
    buf
      ..writeln('_No workspace snapshots selected._')
      ..writeln();
  }

  // 4. Tool Capabilities & JSON Contract
  buf
    ..writeln('## 4. Tool Capabilities & JSON Contract')
    ..writeln('### Unit & Validation Rules')
    ..writeln('- Rates use **decimal form** by default (e.g., `0.07` = 7%). Only pass percent numbers when explicitly setting `"rateUnit": "percent"`.')
    ..writeln('- `priorWeights` sum to `1.0` when provided; `weightsPct` sum to `100`.')
    ..writeln('- Keep `"schemaVersion": 1` on every single-tool `ToolIoEnvelope` or multi-step pipeline recipe.')
    ..writeln();

  if (options.includeToolManifest) {
    final scopedIds = objective.preset.scopedToolIds;
    final scopedSet = scopedIds.toSet();
    final remainingIds = kHeadlessToolSpecs
        .where((s) => !scopedSet.contains(s.toolId))
        .map((s) => s.toolId)
        .toList();

    buf.writeln('### Goal-Scoped Engines (${scopedIds.length} detailed)');
    for (final id in scopedIds) {
      final spec = kHeadlessToolSpecs.where((s) => s.toolId == id).firstOrNull;
      if (spec == null) continue;
      buf
        ..writeln('#### `$id`')
        ..writeln(spec.description);
      final example = kToolExampleInputs[id];
      if (example != null && example.isNotEmpty) {
        buf
          ..writeln('Example `inputs`:')
          ..writeln('```json')
          ..writeln(pretty.convert(example))
          ..writeln('```');
      }
      buf.writeln();
    }

    if (remainingIds.isNotEmpty) {
      buf
        ..writeln('### Other Available Engine `toolId`s (${remainingIds.length})')
        ..writeln(remainingIds.join(', '))
        ..writeln();
    }
  } else {
    buf
      ..writeln('### All Engine `toolId`s (${kHeadlessToolSpecs.length})')
      ..writeln(kHeadlessToolSpecs.map((s) => s.toolId).join(', '))
      ..writeln();
  }

  buf
    ..writeln('### How to Respond (3 Phases)')
    ..writeln('1. **Clarify & Sequence:** Ask up to 3 focused clarifying questions (only if missing info materially changes inputs) and recommend the studio order to run.')
    ..writeln('2. **Runnable JSON:** Emit one copy-ready ```json``` code block containing **either**:')
    ..writeln('   - A single-tool `ToolIoEnvelope`: `{"schemaVersion": 1, "tool": "<toolId>", "inputs": { ... }}`, **or**')
    ..writeln('   - A multi-step DAG pipeline recipe: `{"schemaVersion": 1, "name": "...", "steps": [{"id": "s1", "tool": "<toolId>", "inputs": { ... }}]}`.')
    ..writeln('3. **Next Export Loop:** Tell me which result to export (**Min** JSON or **Memo** Markdown) and paste back so you can interpret the verified numbers.');

  return buf.toString().trimRight();
}

/// Strips optional Markdown ```` ```json ```` / ```` ``` ```` code fences and
/// decodes the JSON payload into either a single [ToolIoEnvelope] or a
/// `schemaVersion: 1` pipeline recipe.
ParsedPastedAiPayload parsePastedAiPayload(String rawInput) {
  var text = rawInput.trim();
  if (text.isEmpty) {
    throw const FormatException('Paste a JSON envelope or pipeline recipe first.');
  }

  // Extract content from first fenced code block if present.
  final fenceMatch = RegExp(
    r'```(?:json)?\s*([\s\S]*?)```',
    caseSensitive: false,
  ).firstMatch(text);
  if (fenceMatch != null) {
    text = (fenceMatch.group(1) ?? '').trim();
  }

  final decoded = jsonDecode(text);
  if (decoded is! Map) {
    throw const FormatException(
      'Expected a JSON object for a ToolIoEnvelope or pipeline recipe.',
    );
  }
  final map = Map<String, dynamic>.from(decoded);

  // Pipeline recipe detection: contains a `steps` list.
  if (map['steps'] is List) {
    final steps = map['steps'] as List;
    if (steps.isEmpty) {
      throw const FormatException('Pipeline recipe "steps" list cannot be empty.');
    }
    return ParsedPastedAiPayload(
      kind: PastedAiPayloadKind.pipelineRecipe,
      rawJson: map,
      recipeName: map['name']?.toString(),
      stepCount: steps.length,
    );
  }

  // Single-tool ToolIoEnvelope detection: requires string `tool`.
  if (map['tool'] is String && (map['tool'] as String).trim().isNotEmpty) {
    final normalized = Map<String, dynamic>.from(map);
    normalized.putIfAbsent('schemaVersion', () => 1);
    normalized.putIfAbsent('inputs', () => <String, dynamic>{});
    final env = ToolIoEnvelope.fromJson(normalized);
    final audit = AssumptionAuditor.audit(env);
    return ParsedPastedAiPayload(
      kind: PastedAiPayloadKind.envelope,
      rawJson: normalized,
      envelope: env,
      audit: audit,
      toolId: env.tool,
      stepCount: 1,
    );
  }

  throw const FormatException(
    'JSON did not match a ToolIoEnvelope (needs "tool") or pipeline recipe (needs "steps").',
  );
}
