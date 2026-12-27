import 'dart:convert';

import 'package:financial_calculator/cli/mcp_server.dart';
import 'package:financial_calculator/cli/pipeline_runner.dart';
import 'package:financial_calculator/cli/tool_runner.dart';
import 'package:financial_calculator/models/tool_schema_registry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late HeadlessToolRunner runner;
  late PipelineRunner pipeline;

  setUp(() {
    runner = HeadlessToolRunner();
    pipeline = PipelineRunner(runner: runner);
  });

  tearDown(() async {
    await runner.close();
  });

  group('PipelineRunner (#318)', () {
    test('executes multi-step DAG with \$ref bindings, asOfDate, and seed',
        () async {
      final recipe = <String, dynamic>{
        'schemaVersion': 1,
        'name': 'Factor + CAPM + MC + Sanity',
        'asOfDate': '2024-12',
        'seed': 77,
        'haltOnCritical': true,
        'steps': [
          {
            'id': 'sanity',
            'tool': 'cross_engine_sanity',
            'inputs': {
              'envelopes': [
                {r'$ref': 'steps.capm_step.envelope'},
                {r'$ref': 'steps.ff_step.envelope'},
              ],
            },
          },
          {
            'id': 'ff_step',
            'tool': 'factor_regression',
            'inputs': {
              'tickers': ['IJS'],
              'model': 'ff5',
              'rollingMonths': 36,
              'factorKeys': ['mkt_rf', 'smb', 'hml', 'rmw', 'cma'],
            },
          },
          {
            'id': 'capm_step',
            'tool': 'capm',
            'inputs': {
              'tickers': ['IJS'],
              'benchmarkTicker': 'MKT',
              'annualRf': 0.03,
            },
          },
          {
            'id': 'mc_step',
            'tool': 'monte_carlo',
            'inputs': {
              'initialBalance': 100000,
              'horizonYears': 10,
              'numSimulations': 300,
              'model': 'parameterized',
              'expectedAnnualReturn': 0.08,
              'annualVolatility': 0.15,
              'fixedInflationRate': 0.025,
            },
            'bindings': {
              'noteFromCapm': {r'$ref': 'steps.capm_step.runId'},
            },
          },
        ],
      };

      final res = await pipeline.execute(recipe);
      expect(res.halted, isFalse);
      // Even though `sanity` was listed first, DAG order runs dependencies first.
      expect(
        res.executionOrder.indexOf('ff_step'),
        lessThan(res.executionOrder.indexOf('sanity')),
      );
      expect(
        res.executionOrder.indexOf('capm_step'),
        lessThan(res.executionOrder.indexOf('sanity')),
      );
      expect(res.stepRunIds.keys, containsAll(['ff_step', 'capm_step', 'mc_step']));
      expect(res.steps['ff_step']!.envelope!.asOfDate, equals('2024-12'));
      expect(res.steps['capm_step']!.envelope!.asOfDate, equals('2024-12'));
      expect(res.steps['mc_step']!.envelope!.seed, equals(77));
      expect(
        res.steps['mc_step']!.envelope!.inputs['noteFromCapm'],
        equals(res.stepRunIds['capm_step']),
      );
      expect(res.memoMarkdown, contains('# Pipeline Report: Factor + CAPM + MC + Sanity'));
      expect(res.memoMarkdown, contains('## Pipeline Replay Token'));
      expect(res.replayToken, isNotEmpty);

      final decoded = PipelineRunner.decodeRecipeToken(res.replayToken);
      expect(decoded['schemaVersion'], equals(1));
      expect((decoded['steps'] as List).length, equals(4));

      // Determinism check: re-running with the same seed and asOfDate matches runIds.
      final res2 = await pipeline.execute(decoded);
      expect(res2.stepRunIds, equals(res.stepRunIds));
    });

    test('halts subsequent steps on critical AssumptionAuditor flag', () async {
      final recipe = <String, dynamic>{
        'schemaVersion': 1,
        'haltOnCritical': true,
        'steps': [
          {
            'id': 'bad_step',
            'tool': 'fixed_income',
            'inputs': {
              ...kToolExampleInputs['fixed_income']!,
              'volatility': -0.25,
            },
          },
          {
            'id': 'never_runs',
            'tool': 'valuation',
            'inputs': kToolExampleInputs['valuation']!,
            'dependsOn': ['bad_step'],
          },
        ],
      };

      final res = await pipeline.execute(recipe);
      expect(res.halted, isTrue);
      expect(res.haltedAtStep, equals('bad_step'));
      expect(res.haltedReason, contains('audit_extreme_volatility'));
      expect(res.executionOrder, equals(['bad_step']));
      expect(res.steps.containsKey('never_runs'), isFalse);
      expect(res.memoMarkdown, contains('HALTED at `bad_step`'));
    });

    test('rejects cycles, self-references, and invalid bindings', () async {
      final cycleRecipe = <String, dynamic>{
        'schemaVersion': 1,
        'steps': [
          {
            'id': 'a',
            'tool': 'fixed_income',
            'inputs': kToolExampleInputs['fixed_income']!,
            'dependsOn': ['b'],
          },
          {
            'id': 'b',
            'tool': 'valuation',
            'inputs': kToolExampleInputs['valuation']!,
            'dependsOn': ['a'],
          },
        ],
      };
      expect(
        () => pipeline.execute(cycleRecipe),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('Cycle detected'),
          ),
        ),
      );

      final selfRefRecipe = <String, dynamic>{
        'schemaVersion': 1,
        'steps': [
          {
            'id': 'self',
            'tool': 'fixed_income',
            'inputs': {
              ...kToolExampleInputs['fixed_income']!,
              'x': {r'$ref': 'steps.self.runId'},
            },
          },
        ],
      };
      expect(
        () => pipeline.execute(selfRefRecipe),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('references itself'),
          ),
        ),
      );

      final unknownRefRecipe = <String, dynamic>{
        'schemaVersion': 1,
        'steps': [
          {
            'id': 'only',
            'tool': 'fixed_income',
            'inputs': {
              ...kToolExampleInputs['fixed_income']!,
              'x': {r'$ref': 'steps.ghost.outputs.price'},
            },
          },
        ],
      };
      expect(
        () => pipeline.execute(unknownRefRecipe),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('unknown step "ghost"'),
          ),
        ),
      );

      final missingFieldRecipe = <String, dynamic>{
        'schemaVersion': 1,
        'steps': [
          {
            'id': 's1',
            'tool': 'fixed_income',
            'inputs': kToolExampleInputs['fixed_income']!,
          },
          {
            'id': 's2',
            'tool': 'valuation',
            'inputs': {
              ...kToolExampleInputs['valuation']!,
              'bad': {r'$ref': 'steps.s1.outputs.doesNotExist'},
            },
          },
        ],
      };
      expect(
        () => pipeline.execute(missingFieldRecipe),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('missing key "doesNotExist"'),
          ),
        ),
      );
    });

    test('is exposed via MCP tools/list and tools/call', () async {
      final server = McpStdioServer(runner: runner);
      final listResp = await server.handleLine(
        jsonEncode({'jsonrpc': '2.0', 'id': 1, 'method': 'tools/list'}),
      );
      final toolNames = [
        for (final t in (listResp!['result']['tools'] as List)) t['name'],
      ];
      expect(toolNames, contains('run_pipeline'));

      final callResp = await server.handleLine(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': 2,
          'method': 'tools/call',
          'params': {
            'name': 'run_pipeline',
            'arguments': {
              'recipe': {
                'schemaVersion': 1,
                'steps': [
                  {
                    'id': 'fi',
                    'tool': 'fixed_income',
                    'inputs': kToolExampleInputs['fixed_income']!,
                  },
                ],
              },
            },
          },
        }),
      );
      final result = callResp!['result'] as Map<String, dynamic>;
      expect(result['isError'], isFalse);
      final structured = result['structuredContent'] as Map<String, dynamic>;
      expect(structured['halted'], isFalse);
      expect((structured['stepRunIds'] as Map).containsKey('fi'), isTrue);
    });
  });
}
