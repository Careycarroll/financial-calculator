import 'dart:async';
import 'dart:convert';

import 'package:financial_calculator/cli/mcp_server.dart';
import 'package:financial_calculator/cli/tool_runner.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late HeadlessToolRunner runner;
  late McpStdioServer server;

  setUp(() {
    runner = HeadlessToolRunner(
      config: const HeadlessDataConfig(
        factorDataPath: 'assets/data/factor_data.json',
      ),
    );
    server = McpStdioServer(runner: runner);
  });

  tearDown(() async {
    await runner.close();
  });

  group('McpStdioServer (#231)', () {
    test('handles initialize, notification, ping, and tools/list', () async {
      final init = await server.handleLine(
        jsonEncode({'jsonrpc': '2.0', 'id': 1, 'method': 'initialize'}),
      );
      expect(init!['result']['serverInfo']['name'], 'financial-calculator');

      final notif = await server.handleLine(
        jsonEncode({'jsonrpc': '2.0', 'method': 'notifications/initialized'}),
      );
      expect(notif, isNull);

      final ping = await server.handleLine(
        jsonEncode({'jsonrpc': '2.0', 'id': 2, 'method': 'ping'}),
      );
      expect(ping!['result'], isA<Map>());

      final list = await server.handleLine(
        jsonEncode({'jsonrpc': '2.0', 'id': 3, 'method': 'tools/list'}),
      );
      final tools = (list!['result']['tools'] as List)
          .map((t) => (t as Map)['name'])
          .toSet();
      expect(tools, containsAll([
        'calc_monte_carlo',
        'calc_portfolio_backtest',
        'calc_dca',
        'calc_black_litterman',
        'calc_portfolio_optimizer',
        'calc_capm',
        'calc_factor_regression',
        'audit_envelope',
        'diff_runs',
      ]));
    });

    test('executes calc_monte_carlo, audit_envelope, and diff_runs via serve()',
        () async {
      final inputCtrl = StreamController<List<int>>();
      final lines = <String>[];

      final serveFuture = server.serve(
        input: inputCtrl.stream,
        writeLine: lines.add,
      );

      inputCtrl.add(utf8.encode(
        '${jsonEncode({
          'jsonrpc': '2.0',
          'id': 10,
          'method': 'tools/call',
          'params': {
            'name': 'calc_monte_carlo',
            'arguments': {
              'initialBalance': 100000,
              'horizonYears': 10,
              'numSimulations': 100,
              'model': 'parameterized',
              'seed': 42,
            },
          },
        })}\n',
      ));
      inputCtrl.add(utf8.encode(
        '${jsonEncode({
          'jsonrpc': '2.0',
          'id': 11,
          'method': 'tools/call',
          'params': {
            'name': 'calc_monte_carlo',
            'arguments': {
              'initialBalance': 150000,
              'horizonYears': 10,
              'numSimulations': 100,
              'model': 'parameterized',
              'seed': 42,
            },
          },
        })}\n',
      ));
      await inputCtrl.close();
      await serveFuture;

      expect(lines, hasLength(2));
      final r1 = jsonDecode(lines[0]) as Map<String, dynamic>;
      final r2 = jsonDecode(lines[1]) as Map<String, dynamic>;
      expect(r1['result']['isError'], isFalse);
      final env1 =
          r1['result']['structuredContent']['envelope'] as Map<String, dynamic>;
      final env2 =
          r2['result']['structuredContent']['envelope'] as Map<String, dynamic>;

      final auditResp = await server.handleLine(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': 12,
          'method': 'tools/call',
          'params': {
            'name': 'audit_envelope',
            'arguments': {'envelope': env1},
          },
        }),
      );
      expect(auditResp!['result']['isError'], isFalse);
      expect(
        auditResp['result']['structuredContent']['audit']['safeForAutomation'],
        isTrue,
      );

      final diffResp = await server.handleLine(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': 13,
          'method': 'tools/call',
          'params': {
            'name': 'diff_runs',
            'arguments': {'before': env1, 'after': env2},
          },
        }),
      );
      expect(diffResp!['result']['isError'], isFalse);
      expect(diffResp['result']['structuredContent']['hasChanges'], isTrue);
    });

    test('returns structured JSON-RPC and tool errors on invalid inputs',
        () async {
      final parseErr = await server.handleLine('{not-json');
      expect(parseErr!['error']['code'], -32700);

      final methodErr = await server.handleLine(
        jsonEncode({'jsonrpc': '2.0', 'id': 99, 'method': 'nope/method'}),
      );
      expect(methodErr!['error']['code'], -32601);

      final unknownTool = await server.handleLine(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': 100,
          'method': 'tools/call',
          'params': {'name': 'calc_nonexistent', 'arguments': {}},
        }),
      );
      expect(unknownTool!['result']['isError'], isTrue);
    });
  });
}
