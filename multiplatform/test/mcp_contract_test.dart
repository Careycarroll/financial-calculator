import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:financial_calculator/cli/mcp_server.dart';
import 'package:financial_calculator/cli/tool_runner.dart';
import 'package:financial_calculator/models/assumption_auditor.dart';
import 'package:financial_calculator/models/tool_io_envelope.dart';
import 'package:financial_calculator/models/tool_schema_registry.dart';
import 'package:flutter_test/flutter_test.dart';

bool _matchesJsonType(Object? value, String type) {
  switch (type) {
    case 'number':
      return value is num;
    case 'integer':
      return value is int;
    case 'string':
      return value is String;
    case 'boolean':
      return value is bool;
    case 'array':
      return value is List;
    case 'object':
      return value is Map;
    default:
      return true;
  }
}

void main() {
  test('every kHeadlessToolSpecs inputSchema matches kToolExampleInputs (#314)', () {
    for (final spec in kHeadlessToolSpecs) {
      final example = kToolExampleInputs[spec.toolId];
      expect(
        example,
        isNotNull,
        reason: 'Missing kToolExampleInputs entry for "${spec.toolId}".',
      );
      final schema = spec.inputSchema;
      final requiredKeys =
          (schema['required'] as List?)?.cast<String>() ?? const <String>[];
      for (final req in requiredKeys) {
        expect(
          example!.containsKey(req),
          isTrue,
          reason: '${spec.toolId} example missing required field "$req".',
        );
      }
      final props = (schema['properties'] as Map?) ?? const {};
      for (final entry in example!.entries) {
        final propSchema = props[entry.key];
        if (propSchema is! Map) continue;
        final expectedType = propSchema['type'] as String?;
        if (expectedType != null) {
          expect(
            _matchesJsonType(entry.value, expectedType),
            isTrue,
            reason:
                '${spec.toolId}.${entry.key}=${entry.value} does not match type "$expectedType".',
          );
        }
        final enumVals = propSchema['enum'] as List?;
        if (enumVals != null) {
          expect(
            enumVals.contains(entry.value),
            isTrue,
            reason:
                '${spec.toolId}.${entry.key}=${entry.value} not in enum $enumVals.',
          );
        }
      }
    }
  });

  test('McpStdioServer round-trips initialize, ping, tools/list, all tools & utilities (#314)', () async {
    final runner = HeadlessToolRunner();
    addTearDown(runner.close);
    final server = McpStdioServer(runner: runner);

    final outLines = <String>[];
    final controller = StreamController<List<int>>();
    final done = server.serve(
      input: controller.stream,
      writeLine: outLines.add,
    );

    void send(Object payload) =>
        controller.add(utf8.encode('${jsonEncode(payload)}\n'));

    send({'jsonrpc': '2.0', 'id': 1, 'method': 'initialize', 'params': {}});
    // Notification carries no id — must produce zero output.
    send({'jsonrpc': '2.0', 'method': 'notifications/initialized'});
    send({'jsonrpc': '2.0', 'id': 2, 'method': 'ping'});
    send({'jsonrpc': '2.0', 'id': 3, 'method': 'tools/list'});
    controller.add(utf8.encode('{bad json\n'));
    send({'jsonrpc': '2.0', 'id': 4, 'method': 'tools/call', 'params': {'name': 'does_not_exist'}});
    send({'jsonrpc': '2.0', 'id': 5, 'method': 'unknown/method'});

    var reqId = 10;
    final sampleEnvelopes = <Map<String, dynamic>>[];
    final inlineSeries = {
      'AAA': [
        for (var i = 0; i < 24; i++)
          {
            'date':
                '${2023 + (i ~/ 12)}-${((i % 12) + 1).toString().padLeft(2, '0')}',
            'ret': 0.01 + ((i % 5) - 2) * 0.012,
          },
      ],
      'BBB': [
        for (var i = 0; i < 24; i++)
          {
            'date':
                '${2023 + (i ~/ 12)}-${((i % 12) + 1).toString().padLeft(2, '0')}',
            'ret': 0.005 + ((i % 3) - 1) * 0.008,
          },
      ],
    };
    for (final spec in kHeadlessToolSpecs) {
      final args = Map<String, dynamic>.from(kToolExampleInputs[spec.toolId]!);
      if (spec.toolId == 'monte_carlo') args['numSimulations'] = 100;
      if (spec.requiresSeriesData) {
        args['inlineSeries'] = inlineSeries;
        args['tickers'] = ['AAA', 'BBB'];
        if (spec.toolId == 'capm' || spec.toolId == 'factor_regression') {
          args['ticker'] = 'AAA';
        }
        if (spec.toolId == 'portfolio_backtest' || spec.toolId == 'capm') {
          args['benchmarkTicker'] = 'BBB';
        }
      }
      send({
        'jsonrpc': '2.0',
        'id': reqId++,
        'method': 'tools/call',
        'params': {'name': spec.mcpName, 'arguments': args},
      });
    }

    await controller.close();
    await done;

    final responses = [
      for (final line in outLines) jsonDecode(line) as Map<String, dynamic>,
    ];
    // 1 init + 1 ping + 1 list + 1 parse err + 1 unknown tool + 1 unknown method + 7 calc tools = 13 (notification silent)
    expect(responses.length, 6 + kHeadlessToolSpecs.length);
    expect(responses[0]['result']['protocolVersion'], McpStdioServer.protocolVersion);
    expect(responses[1]['id'], 2);
    final listedTools = (responses[2]['result']['tools'] as List).cast<Map>();
    expect(
      listedTools.length,
      kHeadlessToolSpecs.length + kMcpUtilityToolSpecs.length,
    );
    expect(responses[3]['error']['code'], -32700);
    expect(responses[4]['result']['isError'], isTrue);
    expect(responses[5]['error']['code'], -32601);

    for (var i = 0; i < kHeadlessToolSpecs.length; i++) {
      final r = responses[6 + i];
      final res = r['result'] as Map<String, dynamic>;
      final toolName = kHeadlessToolSpecs[i].mcpName;
      expect(res['isError'], isFalse, reason: '$toolName returned error: ${res['content']}');
      final sc = res['structuredContent'] as Map<String, dynamic>;
      sampleEnvelopes.add(Map<String, dynamic>.from(sc['envelope'] as Map));
    }

    // Exercise utility tools including cross_engine_sanity (#282).
    final auditResp = await server.handleLine(jsonEncode({
      'jsonrpc': '2.0',
      'id': 90,
      'method': 'tools/call',
      'params': {
        'name': 'audit_envelope',
        'arguments': {'envelope': sampleEnvelopes.first},
      },
    }));
    expect(auditResp!['result']['isError'], isFalse);

    final diffResp = await server.handleLine(jsonEncode({
      'jsonrpc': '2.0',
      'id': 91,
      'method': 'tools/call',
      'params': {
        'name': 'diff_runs',
        'arguments': {
          'before': sampleEnvelopes.first,
          'after': sampleEnvelopes.first,
        },
      },
    }));
    expect(diffResp!['result']['structuredContent']['hasChanges'], isFalse);

    final sanityResp = await server.handleLine(jsonEncode({
      'jsonrpc': '2.0',
      'id': 92,
      'method': 'tools/call',
      'params': {
        'name': 'cross_engine_sanity',
        'arguments': {'envelopes': sampleEnvelopes},
      },
    }));
    expect(sanityResp!['result']['isError'], isFalse);
    expect(sanityResp['result']['structuredContent']['passed'], isA<bool>());
  });

  test('asOfDate prevents future inlineSeries look-ahead leakage (#314)', () async {
    final runner = HeadlessToolRunner();
    addTearDown(runner.close);

    final baseSeries = [
      for (var m = 1; m <= 12; m++)
        {'date': '2024-${m.toString().padLeft(2, '0')}', 'ret': 0.01},
    ];
    final withFutureSpike = [
      ...baseSeries,
      {'date': '2025-01', 'ret': 0.80},
      {'date': '2025-02', 'ret': -0.50},
    ];

    final resA = await runner.run(
      'portfolio_backtest',
      inputs: {
        'tickers': ['AAA'],
        'weightsPct': {'AAA': 100.0},
        'benchmarkTicker': 'AAA',
        'initialBalance': 10000.0,
        'asOfDate': '2024-12',
        'inlineSeries': {'AAA': baseSeries},
      },
    );
    final resB = await runner.run(
      'portfolio_backtest',
      inputs: {
        'tickers': ['AAA'],
        'weightsPct': {'AAA': 100.0},
        'benchmarkTicker': 'AAA',
        'initialBalance': 10000.0,
        'asOfDate': '2024-12',
        'inlineSeries': {'AAA': withFutureSpike},
      },
    );

    expect(
      resA.envelope.outputs!['portfolio']['finalBalance'],
      closeTo(resB.envelope.outputs!['portfolio']['finalBalance'] as num, 1e-9),
    );
    expect(resA.envelope.dataSnapshotId, resB.envelope.dataSnapshotId);
  });

  test('AssumptionAuditor sets safeForAutomation=false on critical flags (#314)', () {
    final extreme = ToolIoEnvelope.now(
      tool: 'monte_carlo',
      inputs: const {
        'initialBalance': 100000,
        'expectedAnnualReturn': 0.08,
        'annualVolatility': -0.10,
      },
      outputs: const {'medianEndBalance': 500000},
    );
    final report = AssumptionAuditor.audit(extreme);
    expect(report.hasCritical, isTrue);
    expect(report.safeForAutomation, isFalse);
  });

  test('every *_json_adapter.dart invokes NumericWatchdog.scanOutputs (#314)', () {
    final files = Directory('lib/engine/adapters')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('_json_adapter.dart'))
        .toList();
    expect(files.length, greaterThanOrEqualTo(7));
    for (final f in files) {
      expect(
        f.readAsStringSync().contains('NumericWatchdog.scanOutputs('),
        isTrue,
        reason: '${f.path} missing NumericWatchdog.scanOutputs call',
      );
    }
  });
}
