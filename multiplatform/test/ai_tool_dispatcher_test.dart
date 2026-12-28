import 'dart:convert';

import 'package:financial_calculator/engine/factor_engine.dart';
import 'package:financial_calculator/models/ai_tool_models.dart';
import 'package:financial_calculator/models/tool_schema_registry.dart';
import 'package:financial_calculator/services/ai_tool_dispatcher.dart';
import 'package:financial_calculator/services/pipeline_execution_service.dart';
import 'package:financial_calculator/services/portfolio_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late AiToolDispatcher dispatcher;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    final fakeDataset = FactorDataset(
      definitions: const {},
      models: const [],
      factorSeries: [
        for (int i = 0; i < 24; i++)
          FactorObservation(
            date: '${2023 + (i ~/ 12)}-${((i % 12) + 1).toString().padLeft(2, '0')}',
            mktRf: 0.008,
            smb: 0.001,
            hml: 0.002,
            rmw: 0.001,
            cma: 0.0,
            mom: 0.001,
            rf: 0.003,
          ),
      ],
      preloadedFunds: const [],
    );

    dispatcher = AiToolDispatcher(
      executionService: PipelineExecutionService(
        datasetOverride: fakeDataset,
        externalFundResolver: (symbol, {asOfDate}) async {
          if (symbol.toUpperCase() == 'CUSTOMDB') {
            return FactorFund(
              ticker: 'CUSTOMDB',
              name: 'Custom DB Ticker',
              returns: [
                for (int i = 0; i < 24; i++)
                  MonthlyReturnPoint(
                    date: '${2023 + (i ~/ 12)}-${((i % 12) + 1).toString().padLeft(2, '0')}',
                    ret: i.isEven ? 0.02 : -0.005,
                  ),
              ],
            );
          }
          return null;
        },
      ),
    );
  });

  test('executes get_tool_schema, run_calculator, and run_pipeline', () async {
    final schemaRes = await dispatcher.execute(
      const AiToolCall(
        id: 's1',
        name: 'get_tool_schema',
        arguments: {'tool': 'retirement_fire'},
      ),
    );
    expect(schemaRes.isError, isFalse);
    expect(schemaRes.contentJson, contains('exampleInputs'));

    final calcRes = await dispatcher.execute(
      AiToolCall(
        id: 'c1',
        name: 'run_calculator',
        arguments: {
          'tool': 'retirement_fire',
          'inputs': kToolExampleInputs['retirement_fire']!,
        },
      ),
    );
    expect(calcRes.isError, isFalse);
    expect(calcRes.trace.runId, isNotNull);
    expect(calcRes.trace.studioToolId, isNotNull);

    final pipeRes = await dispatcher.execute(
      AiToolCall(
        id: 'p1',
        name: 'run_pipeline',
        arguments: {
          'recipe': {
            'schemaVersion': 1,
            'name': 'Test Two-Step',
            'steps': [
              {
                'id': 'fire_step',
                'tool': 'retirement_fire',
                'inputs': kToolExampleInputs['retirement_fire']!,
              },
              {
                'id': 'tvm_step',
                'tool': 'tvm_loan',
                'dependsOn': ['fire_step'],
                'inputs': kToolExampleInputs['tvm_loan']!,
              },
            ],
          },
        },
      ),
    );
    expect(pipeRes.isError, isFalse);
    expect(pipeRes.trace.studioToolId, 'pipeline-studio');
    final decoded = jsonDecode(pipeRes.contentJson) as Map<String, dynamic>;
    expect(decoded['executionOrder'], equals(['fire_step', 'tvm_step']));

    // Explicit low cap wraps oversized pipeline payloads cleanly with truncation metadata.
    final clippedRes = await dispatcher.execute(
      AiToolCall(
        id: 'p2',
        name: 'run_pipeline',
        arguments: {
          'recipe': {
            'schemaVersion': 1,
            'name': 'Test Clipped',
            'steps': [
              {
                'id': 'fire_step',
                'tool': 'retirement_fire',
                'inputs': kToolExampleInputs['retirement_fire']!,
              },
              {
                'id': 'tvm_step',
                'tool': 'tvm_loan',
                'dependsOn': ['fire_step'],
                'inputs': kToolExampleInputs['tvm_loan']!,
              },
            ],
          },
        },
      ),
      maxResultChars: 500,
    );
    final clipped = jsonDecode(clippedRes.contentJson) as Map<String, dynamic>;
    expect(clipped['truncated'], isTrue);
    expect(clipped['preview'].toString(), contains('fire_step'));
  });

  test('PipelineExecutionService resolves tickers via externalFundResolver',
      () async {
    final capmRes = await dispatcher.execute(
      const AiToolCall(
        id: 'db1',
        name: 'run_calculator',
        arguments: {
          'tool': 'capm',
          'inputs': {'ticker': 'CUSTOMDB', 'benchmarkTicker': 'MKT'},
        },
      ),
    );
    expect(capmRes.isError, isFalse);
    expect(capmRes.contentJson, contains('beta'));
  });

  test('handles list_saved_portfolios, invalid args, and unknown tools cleanly',
      () async {
    await PortfolioStore.instance.reload();
    final portRes = await dispatcher.execute(
      const AiToolCall(
        id: 'pf1',
        name: 'list_saved_portfolios',
        arguments: {},
      ),
    );
    expect(portRes.isError, isFalse);
    expect(portRes.contentJson, contains('portfolios'));

    final badArgs = await dispatcher.execute(
      const AiToolCall(
        id: 'bad1',
        name: 'run_calculator',
        arguments: {},
        rawArgumentsError: 'Unexpected end of input',
      ),
    );
    expect(badArgs.isError, isTrue);
    expect(badArgs.contentJson, contains('Invalid JSON arguments'));

    final unknown = await dispatcher.execute(
      const AiToolCall(
        id: 'u1',
        name: 'does_not_exist',
        arguments: {},
      ),
    );
    expect(unknown.isError, isTrue);
    expect(unknown.contentJson, contains('Unknown tool'));
  });
}
