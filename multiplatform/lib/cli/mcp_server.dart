import 'dart:async';
import 'dart:convert';

import '../models/tool_schema_registry.dart';
import 'tool_runner.dart';

/// Zero-dependency pure-Dart MCP stdio server (JSON-RPC 2.0 newline framing)
/// exposing the 7 deterministic calculation engines plus `audit_envelope` and
/// `diff_runs` utilities (#231).
class McpStdioServer {
  final HeadlessToolRunner runner;
  final String serverName;
  final String serverVersion;

  static const String protocolVersion = '2024-11-05';

  McpStdioServer({
    required this.runner,
    this.serverName = 'financial-calculator',
    this.serverVersion = '1.0.0',
  });

  List<HeadlessToolSpec> get allTools => [
        ...kHeadlessToolSpecs,
        ...kMcpUtilityToolSpecs,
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

      default:
        return _errorResponse(id, -32601, 'Method not found: $method');
    }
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
