import 'dart:async';
import 'dart:convert';

import '../models/mcp_prompts.dart';
import '../models/tool_schema_registry.dart';
import 'tool_runner.dart';

/// Zero-dependency pure-Dart MCP stdio server (JSON-RPC 2.0 newline framing)
/// exposing all 24 deterministic calculation engine adapters, read-only
/// verification/Market DB/workspace/pipeline utility tools, and opt-in
/// `--allow-writes` staging tools (#231, #284, #317, #318).
class McpStdioServer {
  final HeadlessToolRunner runner;
  final bool allowWrites;
  final String serverName;
  final String serverVersion;

  static const String protocolVersion = '2024-11-05';

  McpStdioServer({
    required this.runner,
    this.allowWrites = false,
    this.serverName = 'financial-calculator',
    this.serverVersion = '1.0.0',
  });

  List<HeadlessToolSpec> get allTools => [
        ...kHeadlessToolSpecs,
        ...kMcpUtilityToolSpecs,
        if (allowWrites) ...kMcpWriteToolSpecs,
      ];

  /// Reads newline-delimited JSON-RPC 2.0 messages from [input] and writes
  /// responses strictly to [output] (never mix diagnostic logs into [output]).
  Future<void> serve({
    required Stream<List<int>> input,
    required void Function(String line) writeLine,
  }) async {
    final lines = input.transform(utf8.decoder).transform(const LineSplitter());
    await for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      final response = await handleLine(line);
      if (response != null) {
        writeLine(jsonEncode(response));
      }
    }
  }

  /// Processes one JSON-RPC line and returns a response map (or `null` for
  /// notifications that carry no `id`).
  Future<Map<String, dynamic>?> handleLine(String rawLine) async {
    Object? decoded;
    try {
      decoded = jsonDecode(rawLine);
    } catch (_) {
      return _errorResponse(null, -32700, 'Parse error: invalid JSON.');
    }
    if (decoded is! Map) {
      return _errorResponse(
        null,
        -32600,
        'Invalid Request: expected JSON object.',
      );
    }
    final req = Map<String, dynamic>.from(decoded);
    final hasId = req.containsKey('id') && req['id'] != null;
    final id = req['id'];
    final method = req['method'];
    if (method is! String || method.isEmpty) {
      return hasId
          ? _errorResponse(id, -32600, 'Invalid Request: missing "method".')
          : null;
    }
    if (!hasId) {
      // JSON-RPC notification (e.g., notifications/initialized): no reply.
      return null;
    }

    final rawParams = req['params'];
    final params = rawParams is Map
        ? Map<String, dynamic>.from(rawParams)
        : const <String, dynamic>{};

    switch (method) {
      case 'initialize':
        return _okResponse(id, {
          'protocolVersion': protocolVersion,
          'capabilities': {
            'tools': {'listChanged': false},
            'resources': {'listChanged': false},
            'prompts': {'listChanged': false},
          },
          'serverInfo': {
            'name': serverName,
            'version': serverVersion,
          },
        });

      case 'ping':
        return _okResponse(id, const <String, dynamic>{});

      case 'tools/list':
        return _okResponse(id, {
          'tools': [for (final t in allTools) t.toMcpToolJson()],
        });

      case 'tools/call':
        return _handleToolCall(id, params);

      case 'resources/list':
        return _okResponse(id, {
          'resources': _listResources(),
        });

      case 'resources/read':
        return _handleResourceRead(id, params);

      case 'prompts/list':
        return _okResponse(id, {
          'prompts': [for (final p in kMcpPromptSpecs) p.toMcpPromptJson()],
        });

      case 'prompts/get':
        return _handlePromptGet(id, params);

      default:
        return _errorResponse(id, -32601, 'Method not found: $method');
    }
  }

  List<Map<String, dynamic>> _listResources() => [
        for (final spec in kHeadlessToolSpecs)
          {
            'uri': 'fc://schemas/${spec.toolId}',
            'name': '${spec.toolId} schema',
            'description': 'JSON Schema for ${spec.toolId}.',
            'mimeType': 'application/json',
          },
        for (final toolId in kToolExampleInputs.keys)
          {
            'uri': 'fc://examples/$toolId',
            'name': '$toolId example inputs',
            'description': 'Canonical example inputs for $toolId.',
            'mimeType': 'application/json',
          },
        {
          'uri': 'fc://journal/recent',
          'name': 'Recent Run Journal entries',
          'description': 'Latest 20 saved/pinned runs from local workspace prefs.',
          'mimeType': 'application/json',
        },
      ];

  Future<Map<String, dynamic>> _handleResourceRead(
    Object? id,
    Map<String, dynamic> params,
  ) async {
    final uri = params['uri'];
    if (uri is! String || uri.trim().isEmpty) {
      return _errorResponse(id, -32602, 'resources/read missing string "uri".');
    }
    final clean = uri.trim();
    if (clean.startsWith('fc://schemas/')) {
      final toolId = clean.substring('fc://schemas/'.length);
      final spec = kHeadlessToolSpecs.where((s) => s.toolId == toolId).firstOrNull;
      if (spec == null) {
        return _errorResponse(id, -32002, 'Unknown schema resource: $clean');
      }
      return _okResponse(id, {
        'contents': [
          {
            'uri': clean,
            'mimeType': 'application/json',
            'text': jsonEncode(spec.toMcpToolJson()),
          },
        ],
      });
    }
    if (clean.startsWith('fc://examples/')) {
      final toolId = clean.substring('fc://examples/'.length);
      final example = kToolExampleInputs[toolId];
      if (example == null) {
        return _errorResponse(id, -32002, 'Unknown example resource: $clean');
      }
      return _okResponse(id, {
        'contents': [
          {
            'uri': clean,
            'mimeType': 'application/json',
            'text': jsonEncode(example),
          },
        ],
      });
    }
    if (clean == 'fc://journal/recent') {
      final journal = await runner.workspaceReader.getRunJournal(limit: 20);
      return _okResponse(id, {
        'contents': [
          {
            'uri': clean,
            'mimeType': 'application/json',
            'text': jsonEncode(journal),
          },
        ],
      });
    }
    return _errorResponse(id, -32002, 'Resource not found: $clean');
  }

  Map<String, dynamic> _handlePromptGet(
    Object? id,
    Map<String, dynamic> params,
  ) {
    final name = params['name'];
    if (name is! String || name.trim().isEmpty) {
      return _errorResponse(id, -32602, 'prompts/get missing string "name".');
    }
    final spec = kMcpPromptSpecs.where((p) => p.name == name).firstOrNull;
    if (spec == null) {
      return _errorResponse(id, -32602, 'Unknown prompt: $name');
    }
    final rawArgs = params['arguments'];
    final args = rawArgs is Map
        ? Map<String, dynamic>.from(rawArgs)
        : const <String, dynamic>{};
    final text = renderMcpPrompt(spec.name, args);
    return _okResponse(id, {
      'description': spec.description,
      'messages': [
        {
          'role': 'user',
          'content': {'type': 'text', 'text': text},
        },
      ],
    });
  }

  Future<Map<String, dynamic>> _handleToolCall(
    Object? id,
    Map<String, dynamic> params,
  ) async {
    final name = params['name'];
    if (name is! String || name.trim().isEmpty) {
      return _errorResponse(id, -32602, 'tools/call missing string "name".');
    }
    final rawArgs = params['arguments'];
    final args = rawArgs is Map
        ? Map<String, dynamic>.from(rawArgs)
        : const <String, dynamic>{};

    try {
      final spec = allTools.where((s) => s.mcpName == name).firstOrNull;
      if (spec == null) {
        if (!allowWrites &&
            kMcpWriteToolSpecs.any((w) => w.mcpName == name)) {
          return _toolError(
            id,
            'Write tool "$name" is disabled by default. Restart MCP server with --allow-writes.',
          );
        }
        return _toolError(id, 'Unknown tool "$name".');
      }

      Map<String, dynamic> payload;
      if (spec.toolId == 'audit_envelope') {
        payload = HeadlessToolRunner.auditPayload(
          envelopeJson: args['envelope'] is Map
              ? Map<String, dynamic>.from(args['envelope'] as Map)
              : null,
          token: args['token'] as String?,
        );
      } else if (spec.toolId == 'diff_runs') {
        final beforeRaw = args['before'];
        final afterRaw = args['after'];
        if (beforeRaw is! Map || afterRaw is! Map) {
          return _toolError(
            id,
            'diff_runs requires object "before" and "after" envelopes.',
          );
        }
        payload = HeadlessToolRunner.diffPayloads(
          beforeJson: Map<String, dynamic>.from(beforeRaw),
          afterJson: Map<String, dynamic>.from(afterRaw),
        );
      } else if (spec.toolId == 'cross_engine_sanity') {
        final rawList = args['envelopes'];
        if (rawList is! List || rawList.length < 2) {
          return _toolError(
            id,
            'cross_engine_sanity requires an "envelopes" list with at least 2 items.',
          );
        }
        final rawTols = args['tolerances'];
        Map<String, double>? tolerances;
        if (rawTols is Map) {
          tolerances = {
            for (final e in rawTols.entries)
              if (e.value is num) e.key.toString(): (e.value as num).toDouble(),
          };
        }
        payload = HeadlessToolRunner.sanityPayloads(
          rawEnvelopes: rawList,
          tolerances: tolerances,
        );
      } else if (spec.toolId == 'render_memo') {
        payload = HeadlessToolRunner.renderMemoPayload(
          envelopeJson: args['envelope'] is Map
              ? Map<String, dynamic>.from(args['envelope'] as Map)
              : null,
          token: args['token'] as String?,
        );
      } else if (spec.toolId == 'encode_token') {
        final rawEnv = args['envelope'];
        if (rawEnv is! Map) {
          return _toolError(id, 'encode_token requires object "envelope".');
        }
        payload = HeadlessToolRunner.encodeTokenPayload(
          envelopeJson: Map<String, dynamic>.from(rawEnv),
          includeOutputs: args['includeOutputs'] == true,
        );
      } else if (spec.toolId == 'decode_token') {
        final token = args['token'];
        if (token is! String || token.trim().isEmpty) {
          return _toolError(id, 'decode_token requires non-empty "token".');
        }
        payload = HeadlessToolRunner.decodeTokenPayload(token: token);
      } else if (spec.toolId == 'list_tickers') {
        payload = await runner.listTickers(
          query: args['query'] as String?,
          limit: (args['limit'] as num?)?.toInt() ?? 100,
        );
      } else if (spec.toolId == 'get_series_provenance') {
        final sym = args['symbol'];
        if (sym is! String || sym.trim().isEmpty) {
          return _toolError(
            id,
            'get_series_provenance requires non-empty "symbol".',
          );
        }
        payload = await runner.getSeriesProvenance(sym);
      } else if (spec.toolId == 'get_fred_series') {
        payload = await runner.getFredSeries(
          seriesId: args['seriesId'] as String?,
          asOfDate: args['asOfDate'] as String?,
          limit: (args['limit'] as num?)?.toInt() ?? 120,
        );
      } else if (spec.toolId == 'get_events') {
        final sym = args['symbol'];
        if (sym is! String || sym.trim().isEmpty) {
          return _toolError(id, 'get_events requires non-empty "symbol".');
        }
        payload = await runner.getEvents(
          symbol: sym,
          startDate: args['startDate'] as String?,
          endDate: args['endDate'] as String?,
          includeMacro: (args['includeMacro'] as bool?) ?? true,
        );
      } else if (spec.toolId == 'list_saved_portfolios') {
        payload = await runner.workspaceReader.listSavedPortfolios();
      } else if (spec.toolId == 'get_due_hypotheses') {
        payload = await runner.workspaceReader.getDueHypotheses();
      } else if (spec.toolId == 'get_run_journal') {
        payload = await runner.workspaceReader.getRunJournal(
          limit: (args['limit'] as num?)?.toInt() ?? 20,
          tool: args['tool'] as String?,
        );
      } else if (spec.toolId == 'run_pipeline') {
        final rawRecipe = args['recipe'];
        if (rawRecipe is! Map) {
          return _toolError(id, 'run_pipeline requires object "recipe".');
        }
        final res = await runner.runPipeline(
          Map<String, dynamic>.from(rawRecipe),
          asOfDateOverride: args['asOfDate'] as String?,
          seedOverride: (args['seed'] as num?)?.toInt(),
          haltOnCriticalOverride: args['haltOnCritical'] as bool?,
        );
        payload = res.toJson();
      } else if (spec.toolId == 'draft_hypothesis') {
        final rawHyp = args['hypothesis'];
        if (rawHyp is! Map) {
          return _toolError(
            id,
            'draft_hypothesis requires object "hypothesis".',
          );
        }
        payload = await runner.workspaceWriter.draftHypothesis(
          hypothesisJson: Map<String, dynamic>.from(rawHyp),
          sourceEnvelopeJson: args['sourceEnvelope'] is Map
              ? Map<String, dynamic>.from(args['sourceEnvelope'] as Map)
              : null,
          sourceToken: args['sourceToken'] as String?,
          overrideAudit: args['overrideAudit'] == true,
          overrideReason: args['overrideReason'] as String?,
        );
      } else if (spec.toolId == 'pin_run') {
        payload = await runner.workspaceWriter.pinRun(
          envelopeJson: args['envelope'] is Map
              ? Map<String, dynamic>.from(args['envelope'] as Map)
              : null,
          token: args['token'] as String?,
          note: (args['note'] as String?) ?? '',
          overrideAudit: args['overrideAudit'] == true,
          overrideReason: args['overrideReason'] as String?,
        );
      } else {
        final result = await runner.run(spec.toolId, inputs: args);
        payload = result.toJson();
      }

      return _okResponse(id, {
        'content': [
          {'type': 'text', 'text': jsonEncode(payload)},
        ],
        'structuredContent': payload,
        'isError': false,
      });
    } catch (e) {
      return _toolError(id, e.toString());
    }
  }

  Map<String, dynamic> _okResponse(Object? id, Map<String, dynamic> result) => {
        'jsonrpc': '2.0',
        'id': id,
        'result': result,
      };

  Map<String, dynamic> _toolError(Object? id, String message) => {
        'jsonrpc': '2.0',
        'id': id,
        'result': {
          'content': [
            {'type': 'text', 'text': message},
          ],
          'isError': true,
        },
      };

  Map<String, dynamic> _errorResponse(
    Object? id,
    int code,
    String message,
  ) =>
      {
        'jsonrpc': '2.0',
        'id': id,
        'error': {'code': code, 'message': message},
      };
}
