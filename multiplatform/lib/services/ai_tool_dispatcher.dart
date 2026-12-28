import 'dart:convert';

import '../models/ai_tool_models.dart';
import '../models/assumption_auditor.dart';
import '../models/cross_engine_sanity.dart';
import '../models/run_diff.dart';
import '../models/run_memo_exporter.dart';
import '../models/tool_io_envelope.dart';
import '../models/tool_schema_registry.dart';
import '../navigation/deep_link.dart';
import 'factor_dataset_loader.dart';
import 'hypothesis_store.dart';
import 'market_db_loader_stub.dart'
    if (dart.library.io) 'market_db_loader_io.dart'
    as market_db;
import 'pipeline_execution_service.dart';
import 'portfolio_store.dart';
import 'run_journal_service.dart';

/// Read-only in-app tool dispatcher for BYOK native function calling.
///
/// Mirrors `McpStdioServer` without importing `dart:io` directly so Web builds
/// stay clean (Market DB helpers degrade gracefully via conditional stub).
class AiToolDispatcher {
  AiToolDispatcher({
    PipelineExecutionService? executionService,
  }) : _exec = executionService ??
            PipelineExecutionService(
              externalFundResolver: market_db.loadMarketDbTicker,
            );

  final PipelineExecutionService _exec;

  static const int _maxPreviewChars = 1600;

  Future<AiToolResult> execute(
    AiToolCall call, {
    int maxResultChars = 4000,
  }) async {
    final sw = Stopwatch()..start();
    final summarized = _summarizeArgs(call.arguments);

    if (call.rawArgumentsError != null) {
      sw.stop();
      final errJson = jsonEncode({
        'error': 'Invalid JSON arguments: ${call.rawArgumentsError}',
        'hint': 'Pass a valid JSON object matching the tool parameter schema.',
      });
      return AiToolResult(
        callId: call.id,
        name: call.name,
        contentJson: errJson,
        isError: true,
        trace: AiToolCallTrace(
          tool: call.name,
          summarizedArgs: summarized,
          auditStatus: 'ERROR',
          durationMs: sw.elapsedMilliseconds,
          outputPreview: errJson,
          isError: true,
        ),
      );
    }

    try {
      final res = await _dispatch(call.name, call.arguments);
      sw.stop();
      var fullJson = jsonEncode(res.payload);
      final cap = maxResultChars < 400 ? 400 : maxResultChars;
      if (fullJson.length > cap) {
        final omitted = fullJson.length - cap;
        fullJson = jsonEncode({
          'truncated': true,
          'omittedChars': omitted,
          if (res.runId != null) 'runId': res.runId,
          if (res.auditStatus != null) 'auditStatus': res.auditStatus,
          'preview': fullJson.substring(0, cap),
        });
      }
      final preview = fullJson.length > _maxPreviewChars
          ? '${fullJson.substring(0, _maxPreviewChars)}…'
          : fullJson;
      return AiToolResult(
        callId: call.id,
        name: call.name,
        contentJson: fullJson,
        isError: false,
        trace: AiToolCallTrace(
          tool: call.name,
          summarizedArgs: summarized,
          runId: res.runId,
          auditStatus: res.auditStatus,
          durationMs: sw.elapsedMilliseconds,
          studioToolId: res.studioToolId,
          outputPreview: preview,
          isError: false,
        ),
      );
    } catch (e) {
      sw.stop();
      final errJson = jsonEncode({'error': e.toString(), 'tool': call.name});
      return AiToolResult(
        callId: call.id,
        name: call.name,
        contentJson: errJson,
        isError: true,
        trace: AiToolCallTrace(
          tool: call.name,
          summarizedArgs: summarized,
          auditStatus: 'ERROR',
          durationMs: sw.elapsedMilliseconds,
          outputPreview: errJson,
          isError: true,
        ),
      );
    }
  }

  Future<
      ({
        Map<String, dynamic> payload,
        String? runId,
        String? auditStatus,
        String? studioToolId,
      })> _dispatch(String name, Map<String, dynamic> args) async {
    switch (name) {
      case 'list_saved_portfolios':
        await PortfolioStore.instance.ensureLoaded();
        final list = PortfolioStore.instance.portfolios;
        return (
          payload: {
            'count': list.length,
            'portfolios': [for (final p in list) p.toJson()],
          },
          runId: null,
          auditStatus: 'OK',
          studioToolId: null,
        );

      case 'list_tickers':
        final query = (args['query'] as String?)?.trim().toUpperCase() ?? '';
        final limit = ((args['limit'] as num?)?.toInt() ?? 50).clamp(1, 200);
        final dbTickers = await market_db.listMarketDbTickers();
        final bundled = <String>[];
        try {
          final ds = await loadFactorDatasetFromAssets();
          bundled.addAll(ds.preloadedFunds.map((f) => f.ticker.toUpperCase()));
        } catch (_) {
          // Asset bundle unavailable in pure unit test environments.
        }
        final combined = <String>{...dbTickers, ...bundled}
            .where((t) => query.isEmpty || t.contains(query))
            .toList()
          ..sort();
        final sliced = combined.length > limit
            ? combined.sublist(0, limit)
            : combined;
        return (
          payload: {
            'totalMatching': combined.length,
            'marketDbCount': dbTickers.length,
            'bundledCount': bundled.length,
            'tickers': sliced,
          },
          runId: null,
          auditStatus: 'OK',
          studioToolId: null,
        );

      case 'get_series_provenance':
        final sym = (args['symbol'] as String?)?.trim() ?? '';
        if (sym.isEmpty) {
          throw const FormatException('get_series_provenance requires "symbol".');
        }
        final prov = await market_db.loadMarketDbSeriesProvenance(sym);
        return (
          payload: prov ?? {'available': false, 'symbol': sym.toUpperCase()},
          runId: null,
          auditStatus: prov == null ? 'EMPTY' : 'OK',
          studioToolId: null,
        );

      case 'get_fred_series':
        final payload = await market_db.loadMarketDbFredSeries(
          seriesId: args['seriesId'] as String?,
          asOfDate: args['asOfDate'] as String?,
          limit: (args['limit'] as num?)?.toInt() ?? 60,
        );
        return (
          payload: payload,
          runId: null,
          auditStatus: payload['available'] == true ? 'OK' : 'EMPTY',
          studioToolId: null,
        );

      case 'get_events':
        final sym = (args['symbol'] as String?)?.trim() ?? '';
        if (sym.isEmpty) {
          throw const FormatException('get_events requires "symbol".');
        }
        final events = await market_db.loadMarketDbEvents(
          sym,
          startDate: args['startDate'] as String?,
          endDate: args['endDate'] as String?,
          includeMacro: (args['includeMacro'] as bool?) ?? true,
        );
        return (
          payload: {'symbol': sym.toUpperCase(), 'count': events.length, 'events': events},
          runId: null,
          auditStatus: 'OK',
          studioToolId: null,
        );

      case 'get_run_journal':
        await RunJournalService.instance.ensureLoaded();
        final limit = ((args['limit'] as num?)?.toInt() ?? 15).clamp(1, 50);
        final toolFilter = (args['tool'] as String?)?.trim();
        final entries = RunJournalService.instance.entries
            .where((e) =>
                toolFilter == null ||
                toolFilter.isEmpty ||
                e.envelope.tool == toolFilter)
            .take(limit)
            .toList();
        return (
          payload: {
            'count': entries.length,
            'entries': [
              for (final e in entries)
                {
                  'runId': e.runId,
                  'tool': e.envelope.tool,
                  'pinned': e.pinned,
                  'note': e.note,
                  'savedAt': e.savedAt,
                  'asOfDate': e.envelope.asOfDate,
                },
            ],
          },
          runId: null,
          auditStatus: 'OK',
          studioToolId: 'hypothesis-journal',
        );

      case 'get_due_hypotheses':
        await HypothesisStore.instance.ensureLoaded();
        final due = HypothesisStore.instance.dueForReview();
        return (
          payload: {
            'count': due.length,
            'hypotheses': [for (final h in due) h.toJson()],
          },
          runId: null,
          auditStatus: 'OK',
          studioToolId: 'hypothesis-journal',
        );

      case 'get_tool_schema':
        final rawTool = (args['tool'] as String?)?.trim() ?? '';
        final toolId = rawTool.startsWith('calc_')
            ? rawTool.substring(5)
            : rawTool;
        final spec =
            kHeadlessToolSpecs.where((s) => s.toolId == toolId).firstOrNull;
        if (spec == null) {
          throw FormatException(
            'Unknown tool "$rawTool". Valid toolIds: ${compactEngineCatalogLine()}.',
          );
        }
        return (
          payload: {
            'toolId': spec.toolId,
            'mcpName': spec.mcpName,
            'description': spec.description,
            'requiresSeriesData': spec.requiresSeriesData,
            'inputSchema': sanitizeSchemaForGemini(spec.inputSchema),
            if (kToolExampleInputs[spec.toolId] != null)
              'exampleInputs': kToolExampleInputs[spec.toolId],
          },
          runId: null,
          auditStatus: 'OK',
          studioToolId: studioToolIdForEnvelopeTool(spec.toolId),
        );

      case 'run_calculator':
        final rawTool = (args['tool'] as String?)?.trim() ?? '';
        final toolId = rawTool.startsWith('calc_')
            ? rawTool.substring(5)
            : rawTool;
        final rawInputs = args['inputs'];
        final inputs = rawInputs is Map
            ? Map<String, dynamic>.from(rawInputs)
            : <String, dynamic>{};
        return _executeSingleEngine(
          toolId: toolId,
          inputs: inputs,
          asOfDate: args['asOfDate'] as String?,
          seed: (args['seed'] as num?)?.toInt(),
        );

      case 'run_pipeline':
        final rawRecipe = args['recipe'];
        if (rawRecipe is! Map) {
          throw const FormatException('run_pipeline requires object "recipe".');
        }
        final run = await _exec.execute(
          Map<String, dynamic>.from(rawRecipe),
          asOfDateOverride: args['asOfDate'] as String?,
          seedOverride: (args['seed'] as num?)?.toInt(),
          haltOnCriticalOverride: args['haltOnCritical'] as bool?,
        );
        final firstRunId = run.stepRunIds.values.firstOrNull;
        final auditStatus = run.halted ? 'CRITICAL' : 'PASS';
        final compactSteps = <String, dynamic>{};
        for (final entry in run.steps.entries) {
          final s = entry.value;
          final audit = s.audit;
          compactSteps[entry.key] = {
            'tool': s.tool,
            if (s.runId != null) 'runId': s.runId,
            'auditStatus': audit == null
                ? 'OK'
                : (audit.safeForAutomation ? 'PASS' : 'CRITICAL'),
            if (s.envelope?.outputs != null) 'outputs': s.envelope!.outputs,
            if (s.envelope?.warnings.isNotEmpty ?? false)
              'warnings': [for (final w in s.envelope!.warnings) w.code],
            if (audit != null && audit.flags.isNotEmpty)
              'auditFlags': [for (final f in audit.flags) f.code],
          };
        }
        return (
          payload: {
            if (run.name != null) 'name': run.name,
            'halted': run.halted,
            if (run.haltedAtStep != null) 'haltedAtStep': run.haltedAtStep,
            if (run.haltedReason != null) 'haltedReason': run.haltedReason,
            'executionOrder': run.executionOrder,
            'stepRunIds': run.stepRunIds,
            'steps': compactSteps,
          },
          runId: firstRunId,
          auditStatus: auditStatus,
          studioToolId: 'pipeline-studio',
        );

      case 'audit_envelope':
        final env = _decodeEnvelopeOrToken(args);
        final report = AssumptionAuditor.audit(env);
        return (
          payload: report.toJson(),
          runId: env.runId,
          auditStatus: report.safeForAutomation ? 'PASS' : 'CRITICAL',
          studioToolId: studioToolIdForEnvelopeTool(env.tool),
        );

      case 'diff_runs':
        final b = args['before'];
        final a = args['after'];
        if (b is! Map || a is! Map) {
          throw const FormatException(
            'diff_runs requires object "before" and "after" envelopes.',
          );
        }
        final beforeEnv = ToolIoEnvelope.fromJson(Map<String, dynamic>.from(b));
        final afterEnv = ToolIoEnvelope.fromJson(Map<String, dynamic>.from(a));
        final diff = RunDiff.compare(beforeEnv, afterEnv);
        return (
          payload: {
            'tool': diff.tool,
            'beforeRunId': diff.beforeRunId,
            'afterRunId': diff.afterRunId,
            'hasChanges': diff.hasChanges,
            'inputChanges': [
              for (final d in diff.inputChanges)
                {
                  'key': d.key,
                  'before': d.before,
                  'after': d.after,
                  if (d.numericDelta != null) 'delta': d.numericDelta,
                },
            ],
            'outputChanges': [
              for (final d in diff.outputChanges)
                {
                  'key': d.key,
                  'before': d.before,
                  'after': d.after,
                  if (d.numericDelta != null) 'delta': d.numericDelta,
                },
            ],
            'warningsAdded': diff.warningsAdded,
            'warningsRemoved': diff.warningsRemoved,
          },
          runId: diff.afterRunId,
          auditStatus: 'OK',
          studioToolId: studioToolIdForEnvelopeTool(diff.tool),
        );

      case 'cross_engine_sanity':
        final rawList = args['envelopes'];
        if (rawList is! List || rawList.length < 2) {
          throw const FormatException(
            'cross_engine_sanity requires "envelopes" with at least 2 items.',
          );
        }
        final envs = <ToolIoEnvelope>[
          for (final item in rawList)
            if (item is String)
              ToolIoEnvelope.decodeCompactToken(item)
            else if (item is Map)
              ToolIoEnvelope.fromJson(Map<String, dynamic>.from(item))
            else
              throw const FormatException(
                'Each envelope item must be a JSON object or compact token.',
              ),
        ];
        final rawTols = args['tolerances'];
        Map<String, double>? tolerances;
        if (rawTols is Map) {
          tolerances = {
            for (final e in rawTols.entries)
              if (e.value is num) e.key.toString(): (e.value as num).toDouble(),
          };
        }
        final report = CrossEngineSanity.compare(envs, tolerances: tolerances);
        return (
          payload: report.toJson(),
          runId: envs.first.runId,
          auditStatus: report.discrepancies.isEmpty ? 'PASS' : 'WARN',
          studioToolId: null,
        );

      case 'render_memo':
        final env = _decodeEnvelopeOrToken(args);
        final audit = AssumptionAuditor.audit(env);
        final md = RunMemoExporter.toMarkdown(env, auditReport: audit);
        return (
          payload: {'runId': env.runId, 'memoMarkdown': md},
          runId: env.runId,
          auditStatus: audit.safeForAutomation ? 'PASS' : 'CRITICAL',
          studioToolId: studioToolIdForEnvelopeTool(env.tool),
        );

      case 'encode_token':
        final rawEnv = args['envelope'];
        if (rawEnv is! Map) {
          throw const FormatException('encode_token requires object "envelope".');
        }
        final env = ToolIoEnvelope.fromJson(Map<String, dynamic>.from(rawEnv));
        final token = env.encodeCompactToken(
          includeOutputs: args['includeOutputs'] == true,
        );
        return (
          payload: {'token': token, 'runId': env.runId},
          runId: env.runId,
          auditStatus: 'OK',
          studioToolId: studioToolIdForEnvelopeTool(env.tool),
        );

      case 'decode_token':
        final token = (args['token'] as String?)?.trim() ?? '';
        if (token.isEmpty) {
          throw const FormatException('decode_token requires "token".');
        }
        final env = ToolIoEnvelope.decodeCompactToken(token);
        return (
          payload: env.toJson(),
          runId: env.runId,
          auditStatus: 'OK',
          studioToolId: studioToolIdForEnvelopeTool(env.tool),
        );

      default:
        // Direct calc_<toolId> or bare <toolId> invocation.
        final candidateId =
            name.startsWith('calc_') ? name.substring(5) : name;
        final spec = kHeadlessToolSpecs
            .where((s) => s.toolId == candidateId || s.mcpName == name)
            .firstOrNull;
        if (spec != null) {
          return _executeSingleEngine(
            toolId: spec.toolId,
            inputs: Map<String, dynamic>.from(args),
            asOfDate: args['asOfDate'] as String?,
            seed: (args['seed'] as num?)?.toInt(),
          );
        }
        throw FormatException('Unknown tool "$name".');
    }
  }

  Future<
      ({
        Map<String, dynamic> payload,
        String? runId,
        String? auditStatus,
        String? studioToolId,
      })> _executeSingleEngine({
    required String toolId,
    required Map<String, dynamic> inputs,
    String? asOfDate,
    int? seed,
  }) async {
    final spec = kHeadlessToolSpecs.where((s) => s.toolId == toolId).firstOrNull;
    if (spec == null) {
      throw FormatException(
        'Unknown calculator tool "$toolId". Valid toolIds: ${compactEngineCatalogLine()}.',
      );
    }
    final recipe = <String, dynamic>{
      'schemaVersion': 1,
      'name': 'AI $toolId',
      'haltOnCritical': false,
      'steps': [
        {
          'id': 'step_1',
          'tool': toolId,
          'inputs': inputs,
        },
      ],
    };
    final run = await _exec.execute(
      recipe,
      asOfDateOverride: asOfDate,
      seedOverride: seed,
      haltOnCriticalOverride: false,
    );
    final step = run.steps['step_1'];
    final audit = step?.audit;
    final auditStatus = audit == null
        ? 'OK'
        : (audit.safeForAutomation ? 'PASS' : 'CRITICAL');
    return (
      payload: {
        'tool': toolId,
        'runId': step?.runId,
        'auditStatus': auditStatus,
        if (step?.envelope != null) 'outputs': step!.envelope!.outputs,
        if (step?.envelope?.warnings.isNotEmpty ?? false)
          'warnings': [for (final w in step!.envelope!.warnings) w.toJson()],
        if (audit != null && audit.flags.isNotEmpty)
          'auditFlags': [for (final f in audit.flags) f.toJson()],
        if (step?.envelope?.dataSnapshotId != null)
          'dataSnapshotId': step!.envelope!.dataSnapshotId,
      },
      runId: step?.runId,
      auditStatus: auditStatus,
      studioToolId: studioToolIdForEnvelopeTool(toolId),
    );
  }

  ToolIoEnvelope _decodeEnvelopeOrToken(Map<String, dynamic> args) {
    final token = args['token'] as String?;
    if (token != null && token.trim().isNotEmpty) {
      return ToolIoEnvelope.decodeCompactToken(token.trim());
    }
    final rawEnv = args['envelope'];
    if (rawEnv is Map) {
      return ToolIoEnvelope.fromJson(Map<String, dynamic>.from(rawEnv));
    }
    throw const FormatException(
      'Provide either object "envelope" or compact "token".',
    );
  }

  String _summarizeArgs(Map<String, dynamic> args) {
    if (args.isEmpty) return '';
    if (args['tool'] is String) return args['tool'].toString();
    if (args['symbol'] is String) return args['symbol'].toString();
    if (args['seriesId'] is String) return args['seriesId'].toString();
    if (args['recipe'] is Map) {
      final name = (args['recipe'] as Map)['name'];
      final steps = (args['recipe'] as Map)['steps'];
      final stepCount = steps is List ? steps.length : 0;
      return name != null ? '$name ($stepCount steps)' : '$stepCount steps';
    }
    final keys = args.keys.take(3).join(', ');
    return keys;
  }
}
