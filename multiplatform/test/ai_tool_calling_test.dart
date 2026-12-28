import 'dart:convert';

import 'package:financial_calculator/models/ai_tool_models.dart';
import 'package:financial_calculator/services/ai_chat_service.dart';
import 'package:financial_calculator/services/ai_provider_config.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  AiToolResult okResult(AiToolCall call, Map<String, dynamic> body) {
    final json = jsonEncode(body);
    return AiToolResult(
      callId: call.id,
      name: call.name,
      contentJson: json,
      trace: AiToolCallTrace(
        tool: call.name,
        summarizedArgs: call.arguments.keys.join(', '),
        runId: 'run_123456',
        auditStatus: 'PASS',
        durationMs: 5,
        outputPreview: json,
      ),
    );
  }

  test('sanitizeSchemaForGemini strips unsupported keywords recursively', () {
    final raw = {
      '\$schema': 'https://json-schema.org/draft/2020-12/schema',
      'type': 'object',
      'additionalProperties': false,
      'properties': {
        'recipe': {
          'type': 'object',
          'additionalProperties': false,
          'properties': {
            'steps': {
              'type': 'array',
              'minItems': 1,
              'items': {
                'description': 'Step descriptor',
                'default': 'noop',
              },
            },
            'emptyObj': {
              'type': 'object',
              'properties': <String, dynamic>{},
            },
          },
        },
      },
    };
    final cleaned = sanitizeSchemaForGemini(raw);
    expect(cleaned.containsKey('\$schema'), isFalse);
    expect(cleaned.containsKey('additionalProperties'), isFalse);
    final recipe = (cleaned['properties'] as Map)['recipe'] as Map;
    expect(recipe.containsKey('additionalProperties'), isFalse);
    final steps = (recipe['properties'] as Map)['steps'] as Map;
    expect(steps.containsKey('minItems'), isFalse);
    final items = steps['items'] as Map;
    expect(items['type'], 'string');
    expect(items.containsKey('default'), isFalse);
    final emptyObj = (recipe['properties'] as Map)['emptyObj'] as Map;
    expect(emptyObj.containsKey('properties'), isFalse);
  });

  test('selectToolsForPrompt returns compact progressive toolset', () {
    final fireTools = selectToolsForPrompt('Run retirement FIRE and monte carlo');
    final names = fireTools.map((t) => t.name).toSet();
    expect(names, containsAll(['run_calculator', 'run_pipeline', 'get_tool_schema']));
    expect(names.any((n) => n.contains('retirement_fire')), isTrue);
    expect(names.any((n) => n.contains('monte_carlo')), isTrue);
    expect(fireTools.length, lessThan(20));
  });

  test('Gemini multi-round preserves thoughtSignature and sanitizes tools',
      () async {
    int callCount = 0;
    Map<String, dynamic>? round2Body;
    final svc = AiChatService(
      client: MockClient((req) async {
        callCount++;
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        if (callCount == 1) {
          final decls = ((body['tools'] as List).first as Map)['functionDeclarations'] as List;
          expect(decls, isNotEmpty);
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'role': 'model',
                    'parts': [
                      {
                        'functionCall': {
                          'name': 'run_pipeline',
                          'args': {'recipe': {'steps': []}},
                        },
                        'thoughtSignature': 'sig_abc_xyz',
                      },
                    ],
                  },
                },
              ],
              'usageMetadata': {
                'promptTokenCount': 100,
                'candidatesTokenCount': 20,
                'totalTokenCount': 120,
              },
            }),
            200,
          );
        }
        round2Body = body;
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'role': 'model',
                  'parts': [
                    {'text': 'Pipeline completed cleanly.'},
                  ],
                },
              },
            ],
            'usageMetadata': {
              'promptTokenCount': 150,
              'candidatesTokenCount': 25,
              'totalTokenCount': 175,
            },
          }),
          200,
        );
      }),
    );

    final roundUsages = <int>[];
    final res = await svc.sendMessage(
      provider: AiProvider.gemini,
      model: 'gemini-3.5-flash-lite',
      baseUrl: AiProvider.gemini.defaultBaseUrl,
      apiKey: 'gem-secret',
      history: const [],
      userMessage: 'Run a pipeline',
      tools: coreAiToolDeclarations(),
      toolExecutor: (call, {int maxResultChars = 4000}) async =>
          okResult(call, {'status': 'ok', 'runId': 'run_123456'}),
      onRoundComplete: ({usage, rateLimit, estimatedTokens = 0}) {
        roundUsages.add(usage?.effectiveTotal ?? 0);
      },
    );

    expect(callCount, 2);
    expect(res.reply, 'Pipeline completed cleanly.');
    expect(res.toolCalls.length, 1);
    expect(res.roundsUsed, 2);
    expect(res.usage?.effectiveTotal, 295);
    expect(roundUsages, equals([120, 175]));

    final contents = round2Body!['contents'] as List;
    final modelTurn = contents[1] as Map;
    final part = (modelTurn['parts'] as List).first as Map;
    expect(part['thoughtSignature'], 'sig_abc_xyz');
    final fnRespTurn = contents[2] as Map;
    expect(
      (((fnRespTurn['parts'] as List).first as Map)['functionResponse']
          as Map)['name'],
      'run_pipeline',
    );
  });

  test('OpenAI handles malformed tool arguments JSON cleanly for self-correction',
      () async {
    int round = 0;
    String? sawError;
    final svc = AiChatService(
      client: MockClient((req) async {
        round++;
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        if (round == 1) {
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {
                    'role': 'assistant',
                    'content': null,
                    'tool_calls': [
                      {
                        'id': 'call_bad',
                        'type': 'function',
                        'function': {
                          'name': 'run_calculator',
                          'arguments': '{bad json',
                        },
                      },
                    ],
                  },
                },
              ],
            }),
            200,
          );
        }
        final msgs = body['messages'] as List;
        final toolMsg = msgs.firstWhere((m) => (m as Map)['role'] == 'tool') as Map;
        expect(toolMsg['tool_call_id'], 'call_bad');
        expect(toolMsg['content'].toString(), contains('bad_json'));
        return http.Response(
          jsonEncode({
            'choices': [
              {
                'message': {'role': 'assistant', 'content': 'Fixed and done.'},
              },
            ],
          }),
          200,
        );
      }),
    );

    final res = await svc.sendMessage(
      provider: AiProvider.openAi,
      model: 'gpt-4o-mini',
      baseUrl: AiProvider.openAi.defaultBaseUrl,
      apiKey: 'sk-oai',
      history: const [],
      userMessage: 'Run calc',
      tools: coreAiToolDeclarations(),
      toolExecutor: (call, {int maxResultChars = 4000}) async {
        sawError = call.rawArgumentsError;
        return AiToolResult(
          callId: call.id,
          name: call.name,
          contentJson: jsonEncode({'error': 'bad_json'}),
          isError: true,
          trace: AiToolCallTrace(
            tool: call.name,
            summarizedArgs: '',
            auditStatus: 'ERROR',
            outputPreview: 'bad_json',
            isError: true,
          ),
        );
      },
    );

    expect(sawError, isNotNull);
    expect(res.reply, 'Fixed and done.');
  });

  test('Anthropic preserves assistant text blocks and sends tool_result',
      () async {
    int round = 0;
    Map<String, dynamic>? round2;
    final svc = AiChatService(
      client: MockClient((req) async {
        round++;
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        if (round == 1) {
          return http.Response(
            jsonEncode({
              'content': [
                {'type': 'text', 'text': 'Checking portfolios first.'},
                {
                  'type': 'tool_use',
                  'id': 'toolu_1',
                  'name': 'list_saved_portfolios',
                  'input': <String, dynamic>{},
                },
              ],
            }),
            200,
          );
        }
        round2 = body;
        return http.Response(
          jsonEncode({
            'content': [
              {'type': 'text', 'text': 'Found 2 portfolios.'},
            ],
          }),
          200,
        );
      }),
    );

    final res = await svc.sendMessage(
      provider: AiProvider.anthropic,
      model: 'claude-3-5-sonnet-latest',
      baseUrl: AiProvider.anthropic.defaultBaseUrl,
      apiKey: 'sk-ant',
      history: const [],
      userMessage: 'List portfolios',
      tools: coreAiToolDeclarations(),
      toolExecutor: (call, {int maxResultChars = 4000}) async =>
          okResult(call, {'count': 2}),
    );

    expect(res.reply, 'Found 2 portfolios.');
    final msgs = round2!['messages'] as List;
    final assistantBlocks = (msgs[1] as Map)['content'] as List;
    expect(assistantBlocks.length, 2);
    final toolResBlocks = (msgs[2] as Map)['content'] as List;
    expect((toolResBlocks.first as Map)['type'], 'tool_result');
    expect((toolResBlocks.first as Map)['tool_use_id'], 'toolu_1');
  });

  test('Ollama supports Map args and retries once without tools on HTTP 400',
      () async {
    int round = 0;
    final svc = AiChatService(
      client: MockClient((req) async {
        round++;
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        if (round == 1) {
          expect(body.containsKey('tools'), isTrue);
          return http.Response('{"error":"model does not support tools"}', 400);
        }
        expect(body.containsKey('tools'), isFalse);
        return http.Response(
          jsonEncode({
            'message': {'content': 'Fallback OK'},
          }),
          200,
        );
      }),
    );

    final fallback = await svc.sendMessage(
      provider: AiProvider.ollama,
      model: 'llama3.2',
      baseUrl: AiProvider.ollama.defaultBaseUrl,
      apiKey: '',
      history: const [],
      userMessage: 'hi',
      tools: coreAiToolDeclarations(),
      toolExecutor: (call, {int maxResultChars = 4000}) async =>
          okResult(call, {'ok': true}),
    );

    expect(round, 2);
    expect(fallback.reply, 'Fallback OK');
    expect(fallback.note, contains('does not support native tools'));

    // Now test normal Ollama Map tool arguments.
    int toolRound = 0;
    final mapSvc = AiChatService(
      client: MockClient((req) async {
        toolRound++;
        if (toolRound == 1) {
          return http.Response(
            jsonEncode({
              'message': {
                'role': 'assistant',
                'tool_calls': [
                  {
                    'function': {
                      'name': 'list_tickers',
                      'arguments': {'query': 'SPY'},
                    },
                  },
                ],
              },
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'message': {'content': 'SPY is available.'},
          }),
          200,
        );
      }),
    );

    final mapRes = await mapSvc.sendMessage(
      provider: AiProvider.ollama,
      model: 'qwen2.5:7b',
      baseUrl: AiProvider.ollama.defaultBaseUrl,
      apiKey: '',
      history: const [],
      userMessage: 'Check SPY',
      tools: coreAiToolDeclarations(),
      toolExecutor: (call, {int maxResultChars = 4000}) async {
        expect(call.arguments['query'], 'SPY');
        return okResult(call, {'tickers': ['SPY']});
      },
    );
    expect(mapRes.reply, 'SPY is available.');
    expect(mapRes.toolCalls.length, 1);
  });

  test('respects maxToolRounds, cancellation, and mid-loop 429 usage capture',
      () async {
    int round = 0;
    final loopSvc = AiChatService(
      client: MockClient((_) async {
        round++;
        return http.Response(
          jsonEncode({
            'choices': [
              {
                'message': {
                  'role': 'assistant',
                  'tool_calls': [
                    {
                      'id': 'c_$round',
                      'type': 'function',
                      'function': {
                        'name': 'list_tickers',
                        'arguments': '{}',
                      },
                    },
                  ],
                },
              },
            ],
            'usage': {'total_tokens': 50},
          }),
          200,
        );
      }),
    );

    final capped = await loopSvc.sendMessage(
      provider: AiProvider.openAi,
      model: 'gpt-4o-mini',
      baseUrl: AiProvider.openAi.defaultBaseUrl,
      apiKey: 'sk-1',
      history: const [],
      userMessage: 'loop forever',
      maxToolRounds: 2,
      tools: coreAiToolDeclarations(),
      toolExecutor: (call, {int maxResultChars = 4000}) async =>
          okResult(call, {'tickers': []}),
    );
    expect(capped.roundsUsed, 2);
    expect(capped.note, contains('max tool rounds'));

    // Mid-loop 429 preserves round-1 usage and partial tool trace.
    int rlRound = 0;
    final traces = <AiToolCallTrace>[];
    final recordedRounds = <int>[];
    final rlSvc = AiChatService(
      client: MockClient((_) async {
        rlRound++;
        if (rlRound == 1) {
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {
                    'role': 'assistant',
                    'tool_calls': [
                      {
                        'id': 't1',
                        'type': 'function',
                        'function': {
                          'name': 'list_tickers',
                          'arguments': '{}',
                        },
                      },
                    ],
                  },
                },
              ],
              'usage': {'total_tokens': 77},
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({'error': {'message': 'Rate limit sk-hidden'}}),
          429,
        );
      }),
    );

    await expectLater(
      rlSvc.sendMessage(
        provider: AiProvider.openAi,
        model: 'gpt-4o-mini',
        baseUrl: AiProvider.openAi.defaultBaseUrl,
        apiKey: 'sk-hidden',
        history: const [],
        userMessage: 'Check',
        tools: coreAiToolDeclarations(),
        toolExecutor: (call, {int maxResultChars = 4000}) async =>
            okResult(call, {'tickers': ['VOO']}),
        onToolTrace: traces.add,
        onRoundComplete: ({usage, rateLimit, estimatedTokens = 0}) {
          recordedRounds.add(usage?.effectiveTotal ?? 0);
        },
      ),
      throwsA(
        isA<AiRateLimitException>().having(
          (e) => e.message,
          'message',
          allOf(contains('[REDACTED]'), isNot(contains('sk-hidden'))),
        ),
      ),
    );
    expect(recordedRounds, equals([77]));
    expect(traces.length, 1);

    // Cancellation stops before executing HTTP call.
    await expectLater(
      loopSvc.sendMessage(
        provider: AiProvider.openAi,
        model: 'gpt-4o-mini',
        baseUrl: AiProvider.openAi.defaultBaseUrl,
        apiKey: 'sk-1',
        history: const [],
        userMessage: 'cancel',
        isCancelled: () => true,
        tools: coreAiToolDeclarations(),
        toolExecutor: (call, {int maxResultChars = 4000}) async =>
            okResult(call, {}),
      ),
      throwsA(isA<StateError>().having((e) => e.message, 'msg', 'Cancelled.')),
    );
  });
}
