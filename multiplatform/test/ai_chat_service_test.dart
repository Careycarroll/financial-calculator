import 'dart:convert';

import 'package:financial_calculator/services/ai_chat_service.dart';
import 'package:financial_calculator/services/ai_provider_config.dart';
import 'package:financial_calculator/services/secure_key_store.dart';
import 'package:financial_calculator/services/workspace_backup_service.dart';
import 'package:financial_calculator/widgets/ai_chat_dialog.dart';
import 'package:financial_calculator/widgets/ai_settings_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late MemorySecretBackend mockKeychain;

  setUp(() {
    mockKeychain = MemorySecretBackend();
    SecureKeyStore.instance.setBackendForTesting(mockKeychain);
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() {
    SecureKeyStore.instance.setBackendForTesting(null);
  });

  group('AiChatService wire formats & security (#319)', () {
    test('Gemini uses x-goog-api-key header (never ?key= query param)', () async {
      http.Request? captured;
      final svc = AiChatService(
        client: MockClient((req) async {
          captured = req;
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {'text': 'Gemini reply OK'},
                    ],
                  },
                },
              ],
            }),
            200,
          );
        }),
      );

      final res = await svc.sendMessage(
        provider: AiProvider.gemini,
        model: 'gemini-2.5-flash',
        baseUrl: AiProvider.gemini.defaultBaseUrl,
        apiKey: 'AIza_SECRET_123',
        history: const [],
        userMessage: 'Hello',
        groundWithCalculators: false,
      );

      expect(res.reply, equals('Gemini reply OK'));
      expect(captured!.url.toString(), isNot(contains('AIza_SECRET_123')));
      expect(captured!.url.queryParameters.containsKey('key'), isFalse);
      expect(captured!.headers['x-goog-api-key'], equals('AIza_SECRET_123'));
    });

    test('OpenAI, Anthropic, and Ollama request/response adapters work cleanly',
        () async {
      final seenUrls = <String>[];
      final seenAuth = <String, String?>{};
      final svc = AiChatService(
        client: MockClient((req) async {
          seenUrls.add(req.url.toString());
          if (req.url.path.contains('/v1/chat/completions')) {
            seenAuth['openai'] = req.headers['Authorization'];
            return http.Response(
              jsonEncode({
                'choices': [
                  {
                    'message': {'content': 'OpenAI OK'},
                  },
                ],
              }),
              200,
            );
          }
          if (req.url.path.contains('/v1/messages')) {
            seenAuth['anthropic'] = req.headers['x-api-key'];
            return http.Response(
              jsonEncode({
                'content': [
                  {'type': 'text', 'text': 'Claude OK'},
                ],
              }),
              200,
            );
          }
          if (req.url.path.contains('/api/chat')) {
            seenAuth['ollama'] = req.headers['Authorization'];
            return http.Response(
              jsonEncode({
                'message': {'content': 'Ollama OK'},
              }),
              200,
            );
          }
          return http.Response('unexpected', 500);
        }),
      );

      final oai = await svc.sendMessage(
        provider: AiProvider.openAi,
        model: 'gpt-4o-mini',
        baseUrl: AiProvider.openAi.defaultBaseUrl,
        apiKey: 'sk-test-oai',
        history: const [],
        userMessage: 'Hi',
        groundWithCalculators: false,
      );
      expect(oai.reply, equals('OpenAI OK'));
      expect(seenAuth['openai'], equals('Bearer sk-test-oai'));

      final ant = await svc.sendMessage(
        provider: AiProvider.anthropic,
        model: 'claude-3-5-sonnet-latest',
        baseUrl: AiProvider.anthropic.defaultBaseUrl,
        apiKey: 'sk-ant-test',
        history: const [],
        userMessage: 'Hi',
        groundWithCalculators: false,
      );
      expect(ant.reply, equals('Claude OK'));
      expect(seenAuth['anthropic'], equals('sk-ant-test'));

      final oll = await svc.sendMessage(
        provider: AiProvider.ollama,
        model: 'llama3.2',
        baseUrl: AiProvider.ollama.defaultBaseUrl,
        apiKey: '',
        history: const [],
        userMessage: 'Hi',
        groundWithCalculators: false,
      );
      expect(oll.reply, equals('Ollama OK'));
      expect(seenAuth['ollama'], isNull);
    });

    test('injects grounded calculator output into system prompt', () async {
      String? sentBody;
      final svc = AiChatService(
        client: MockClient((req) async {
          sentBody = req.body;
          return http.Response(
            jsonEncode({
              'message': {'content': 'Verified summary'},
            }),
            200,
          );
        }),
      );

      final res = await svc.sendMessage(
        provider: AiProvider.ollama,
        model: 'llama3.2',
        baseUrl: AiProvider.ollama.defaultBaseUrl,
        apiKey: '',
        history: const [],
        userMessage: 'retire at 58 with \$80k spend and 3.5% inflation',
        groundWithCalculators: true,
        grounder: (scenario) async => GroundedToolRun(
          toolId: scenario.toolId!,
          label: scenario.label,
          runId: 'run_abc12345',
          safeForAutomation: true,
          outputJson: '{"yearsToFi":12}',
        ),
      );

      expect(res.toolRun?.runId, equals('run_abc12345'));
      expect(sentBody, contains('run_abc12345'));
      expect(sentBody, contains('yearsToFi'));
    });

    test('scrubs API key from HTTP error responses', () async {
      final svc = AiChatService(
        client: MockClient(
          (_) async => http.Response('Invalid key sk-super-secret', 500),
        ),
      );
      await expectLater(
        svc.sendMessage(
          provider: AiProvider.openAi,
          model: 'gpt-4o-mini',
          baseUrl: AiProvider.openAi.defaultBaseUrl,
          apiKey: 'sk-super-secret',
          history: const [],
          userMessage: 'Hi',
          groundWithCalculators: false,
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            allOf(contains('[REDACTED]'), isNot(contains('sk-super-secret'))),
          ),
        ),
      );
    });

    test('WorkspaceBackupService syncs non-secret fc_ai_settings_v1 and excludes api_key_ai_*',
        () async {
      await AiProviderConfig.instance.reload();
      await AiProviderConfig.instance.updateSettings(
        activeProvider: AiProvider.anthropic,
        model: 'claude-3-5-sonnet-latest',
      );
      await AiProviderConfig.instance
          .setApiKey(AiProvider.anthropic, 'sk-ant-keychain-secret');

      final prefs = await SharedPreferences.getInstance();
      final backupJson = await WorkspaceBackupService.exportBackupJson(
        prefs: prefs,
      );
      expect(backupJson, contains('anthropic'));
      expect(backupJson, isNot(contains('sk-ant-keychain-secret')));
      expect(backupJson, isNot(contains('api_key_ai_anthropic')));

      final parsed = WorkspaceBackupService.parseAndPreview(backupJson);
      expect(parsed.preview.hasAiSettings, isTrue);

      await prefs.remove(AiProviderConfig.prefsKey);
      await WorkspaceBackupService.restoreBackup(
        parsed,
        mode: BackupRestoreMode.merge,
        prefs: prefs,
        reloadLiveStores: true,
      );
      expect(AiProviderConfig.instance.activeProvider, equals(AiProvider.anthropic));
    });

    test('listModels supports all 5 providers with filtering and key redaction',
        () async {
      final svc = AiChatService(
        client: MockClient((req) async {
          if (req.url.path.endsWith('/v1beta/models')) {
            expect(req.url.queryParameters.containsKey('key'), isFalse);
            expect(req.headers['x-goog-api-key'], equals('gem-key'));
            return http.Response(
              jsonEncode({
                'models': [
                  {
                    'name': 'models/gemini-2.5-pro',
                    'supportedGenerationMethods': ['generateContent'],
                  },
                  {
                    'name': 'models/text-embedding-004',
                    'supportedGenerationMethods': ['embedContent'],
                  },
                  {
                    'name': 'models/gemini-2.5-flash',
                    'supportedGenerationMethods': ['generateContent'],
                  },
                ],
              }),
              200,
            );
          }
          if (req.url.host == 'api.openai.com' &&
              req.url.path.endsWith('/v1/models')) {
            expect(req.headers['Authorization'], equals('Bearer oai-key'));
            return http.Response(
              jsonEncode({
                'data': [
                  {'id': 'gpt-4o-mini'},
                  {'id': 'text-embedding-3-small'},
                  {'id': 'whisper-1'},
                  {'id': 'tts-1'},
                  {'id': 'gpt-4.1'},
                ],
              }),
              200,
            );
          }
          if (req.url.host == 'custom.local' &&
              req.url.path.endsWith('/v1/models')) {
            expect(req.headers.containsKey('Authorization'), isFalse);
            return http.Response(
              jsonEncode({
                'data': [
                  {'id': 'my-custom-embed'},
                  {'id': 'my-local-llm'},
                ],
              }),
              200,
            );
          }
          if (req.url.host == 'api.anthropic.com' &&
              req.url.path.endsWith('/v1/models')) {
            expect(req.headers['x-api-key'], equals('ant-key'));
            expect(req.headers['anthropic-version'], equals('2023-06-01'));
            return http.Response(
              jsonEncode({
                'data': [
                  {'id': 'claude-sonnet-4-20250514'},
                  {'id': 'claude-3-5-haiku-latest'},
                ],
              }),
              200,
            );
          }
          if (req.url.path.endsWith('/api/tags')) {
            expect(req.headers.containsKey('Authorization'), isFalse);
            return http.Response(
              jsonEncode({
                'models': [
                  {'name': 'qwen2.5:7b'},
                  {'name': 'llama3.2:latest'},
                ],
              }),
              200,
            );
          }
          return http.Response('err sk-leak-me', 500);
        }),
      );

      final gem = await svc.listModels(
        provider: AiProvider.gemini,
        baseUrl: AiProvider.gemini.defaultBaseUrl,
        apiKey: 'gem-key',
      );
      expect(gem, equals(['gemini-2.5-flash', 'gemini-2.5-pro']));

      final oai = await svc.listModels(
        provider: AiProvider.openAi,
        baseUrl: AiProvider.openAi.defaultBaseUrl,
        apiKey: 'oai-key',
      );
      expect(oai, equals(['gpt-4.1', 'gpt-4o-mini']));

      final custom = await svc.listModels(
        provider: AiProvider.openAiCompatible,
        baseUrl: 'http://custom.local',
        apiKey: '',
      );
      expect(custom, equals(['my-custom-embed', 'my-local-llm']));

      final ant = await svc.listModels(
        provider: AiProvider.anthropic,
        baseUrl: AiProvider.anthropic.defaultBaseUrl,
        apiKey: 'ant-key',
      );
      expect(
        ant,
        equals(['claude-3-5-haiku-latest', 'claude-sonnet-4-20250514']),
      );

      final oll = await svc.listModels(
        provider: AiProvider.ollama,
        baseUrl: AiProvider.ollama.defaultBaseUrl,
        apiKey: '',
      );
      expect(oll, equals(['llama3.2:latest', 'qwen2.5:7b']));

      final errSvc = AiChatService(
        client: MockClient((_) async => http.Response('bad sk-leak-me', 500)),
      );
      await expectLater(
        errSvc.listModels(
          provider: AiProvider.openAi,
          baseUrl: AiProvider.openAi.defaultBaseUrl,
          apiKey: 'sk-leak-me',
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            allOf(contains('[REDACTED]'), isNot(contains('sk-leak-me'))),
          ),
        ),
      );
    });
  });

  group('AI dialogs widget smoke tests (#319)', () {
    testWidgets('AiSettingsDialog and AiChatDialog render cleanly at 1.35x',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(1.35)),
            child: Scaffold(body: AiSettingsDialog()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('AI Assistant Settings (BYOK)'), findsOneWidget);
      expect(find.text('Test Connection'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(1.35)),
            child: Scaffold(body: AiChatDialog()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Ask AI Assistant (BYOK)'), findsOneWidget);
      expect(find.text('Copy AI Prompt'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Fetch Models populates dropdown and updates Model Name field',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await AiProviderConfig.instance.reload();
      await AiProviderConfig.instance.updateSettings(
        activeProvider: AiProvider.gemini,
        model: 'custom-unlisted-model',
      );
      await AiProviderConfig.instance.setApiKey(AiProvider.gemini, 'gem-test');

      final mockSvc = AiChatService(
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'models': [
                {
                  'name': 'models/gemini-2.5-flash',
                  'supportedGenerationMethods': ['generateContent'],
                },
                {
                  'name': 'models/gemini-2.5-pro',
                  'supportedGenerationMethods': ['generateContent'],
                },
              ],
            }),
            200,
          ),
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.35)),
            child: Scaffold(body: AiSettingsDialog(chatService: mockSvc)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Fetch Models'));
      await tester.pumpAndSettle();

      expect(find.text('Available Models (2)'), findsOneWidget);
      expect(
        find.textContaining('Current model not listed by provider'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('models_gemini_2')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('gemini-2.5-pro').last);
      await tester.pumpAndSettle();

      expect(find.text('gemini-2.5-pro'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });

  group('AiChatService usage & rate-limit guardrails', () {
    test('extracts token usage and rate-limit headers across all 4 chat providers',
        () async {
      final svc = AiChatService(
        client: MockClient((req) async {
          if (req.url.host.contains('googleapis')) {
            return http.Response(
              jsonEncode({
                'candidates': [
                  {
                    'content': {
                      'parts': [
                        {'text': 'G ok'},
                      ],
                    },
                  },
                ],
                'usageMetadata': {
                  'promptTokenCount': 120,
                  'candidatesTokenCount': 45,
                  'totalTokenCount': 165,
                },
              }),
              200,
            );
          }
          if (req.url.host == 'api.openai.com') {
            return http.Response(
              jsonEncode({
                'choices': [
                  {
                    'message': {'content': 'O ok'},
                  },
                ],
                'usage': {
                  'prompt_tokens': 80,
                  'completion_tokens': 20,
                  'total_tokens': 100,
                },
              }),
              200,
              headers: {
                'x-ratelimit-remaining-requests': '14',
                'x-ratelimit-remaining-tokens': '18000',
              },
            );
          }
          if (req.url.host == 'api.anthropic.com') {
            return http.Response(
              jsonEncode({
                'content': [
                  {'type': 'text', 'text': 'A ok'},
                ],
                'usage': {'input_tokens': 55, 'output_tokens': 15},
              }),
              200,
              headers: {
                'anthropic-ratelimit-requests-remaining': '9',
                'anthropic-ratelimit-requests-reset': '2026-12-27T22:00:00Z',
              },
            );
          }
          return http.Response(
            jsonEncode({
              'message': {'content': 'L ok'},
              'prompt_eval_count': 40,
              'eval_count': 10,
            }),
            200,
          );
        }),
      );

      final gem = await svc.sendMessage(
        provider: AiProvider.gemini,
        model: 'gemini-2.5-flash',
        baseUrl: AiProvider.gemini.defaultBaseUrl,
        apiKey: 'gk',
        history: const [],
        userMessage: 'hi',
        groundWithCalculators: false,
      );
      expect(gem.usage?.inputTokens, 120);
      expect(gem.usage?.outputTokens, 45);
      expect(gem.usage?.effectiveTotal, 165);

      final oai = await svc.sendMessage(
        provider: AiProvider.openAi,
        model: 'gpt-4o-mini',
        baseUrl: AiProvider.openAi.defaultBaseUrl,
        apiKey: 'ok',
        history: const [],
        userMessage: 'hi',
        groundWithCalculators: false,
      );
      expect(oai.usage?.effectiveTotal, 100);
      expect(oai.rateLimit?.remainingRequests, 14);
      expect(oai.rateLimit?.remainingTokens, 18000);

      final ant = await svc.sendMessage(
        provider: AiProvider.anthropic,
        model: 'claude-3-5-sonnet-latest',
        baseUrl: AiProvider.anthropic.defaultBaseUrl,
        apiKey: 'ak',
        history: const [],
        userMessage: 'hi',
        groundWithCalculators: false,
      );
      expect(ant.usage?.effectiveTotal, 70);
      expect(ant.rateLimit?.remainingRequests, 9);
      expect(ant.rateLimit?.resetAt, DateTime.utc(2026, 12, 27, 22));

      final oll = await svc.sendMessage(
        provider: AiProvider.ollama,
        model: 'llama3.2',
        baseUrl: AiProvider.ollama.defaultBaseUrl,
        apiKey: '',
        history: const [],
        userMessage: 'hi',
        groundWithCalculators: false,
      );
      expect(oll.usage?.effectiveTotal, 50);
    });

    test('parses Gemini 429 RetryInfo and QuotaFailure daily vs per-minute',
        () async {
      final dailySvc = AiChatService(
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'error': {
                'code': 429,
                'status': 'RESOURCE_EXHAUSTED',
                'message': 'Quota exceeded for key AIza_SECRET_99',
                'details': [
                  {
                    '@type': 'type.googleapis.com/google.rpc.QuotaFailure',
                    'violations': [
                      {
                        'quotaMetric':
                            'generativelanguage.googleapis.com/generate_content_free_tier_requests',
                        'quotaId':
                            'GenerateRequestsPerDayPerProjectPerModel-FreeTier',
                      },
                    ],
                  },
                  {
                    '@type': 'type.googleapis.com/google.rpc.RetryInfo',
                    'retryDelay': '38.5s',
                  },
                ],
              },
            }),
            429,
          ),
        ),
      );

      await expectLater(
        dailySvc.sendMessage(
          provider: AiProvider.gemini,
          model: 'gemini-2.5-flash',
          baseUrl: AiProvider.gemini.defaultBaseUrl,
          apiKey: 'AIza_SECRET_99',
          history: const [],
          userMessage: 'hi',
          groundWithCalculators: false,
        ),
        throwsA(
          isA<AiRateLimitException>()
              .having((e) => e.kind, 'kind', AiLimitKind.dailyQuotaExhausted)
              .having((e) => e.isQuotaOrBillingExhausted, 'exhausted', isTrue)
              .having(
                (e) => e.quotaId,
                'quotaId',
                'GenerateRequestsPerDayPerProjectPerModel-FreeTier',
              )
              .having((e) => e.retryAfter?.inMilliseconds, 'retryAfter', 38500)
              .having(
                (e) => e.message,
                'message',
                allOf(
                  contains('[REDACTED]'),
                  isNot(contains('AIza_SECRET_99')),
                ),
              ),
        ),
      );

      final rpmSvc = AiChatService(
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'error': {
                'code': 429,
                'status': 'RESOURCE_EXHAUSTED',
                'message': 'Per minute limit exceeded',
                'details': [
                  {
                    '@type': 'type.googleapis.com/google.rpc.RetryInfo',
                    'retryDelay': '12s',
                  },
                ],
              },
            }),
            429,
          ),
        ),
      );
      await expectLater(
        rpmSvc.sendMessage(
          provider: AiProvider.gemini,
          model: 'gemini-2.5-flash',
          baseUrl: AiProvider.gemini.defaultBaseUrl,
          apiKey: 'gem-key',
          history: const [],
          userMessage: 'hi',
          groundWithCalculators: false,
        ),
        throwsA(
          isA<AiRateLimitException>()
              .having((e) => e.kind, 'kind', AiLimitKind.perMinuteRateLimit)
              .having((e) => e.retryAfter?.inSeconds, 'retryAfter', 12),
        ),
      );
    });

    test('parseAiRetryDelay handles seconds, protobuf durations, HTTP-date, and clamps',
        () {
      final now = DateTime.utc(2026, 12, 27, 21, 0, 0);
      expect(AiChatService.parseAiRetryDelay('25'), const Duration(seconds: 25));
      expect(
        AiChatService.parseAiRetryDelay('10.2s'),
        const Duration(milliseconds: 10200),
      );
      expect(
        AiChatService.parseAiRetryDelay(
          'Sun, 27 Dec 2026 21:00:45 GMT',
          nowUtc: now,
        ),
        const Duration(seconds: 45),
      );
      expect(
        AiChatService.parseAiRetryDelay('99999'),
        const Duration(minutes: 5),
      );
    });

    test('trims old history messages and truncates oversized grounding JSON',
        () async {
      String? capturedBody;
      final svc = AiChatService(
        client: MockClient((req) async {
          capturedBody = req.body;
          return http.Response(
            jsonEncode({
              'message': {'content': 'Budgeted reply'},
            }),
            200,
          );
        }),
      );

      final history = [
        for (int i = 0; i < 6; i++)
          AiChatMessage(role: i.isEven ? 'user' : 'assistant', content: 'msg_$i'),
      ];
      final bigJson = '{"pad":"${'x' * 1200}"}';

      final res = await svc.sendMessage(
        provider: AiProvider.ollama,
        model: 'llama3.2',
        baseUrl: AiProvider.ollama.defaultBaseUrl,
        apiKey: '',
        history: history,
        userMessage: 'retire at 58 with \$80k spend and 3.5% inflation',
        groundWithCalculators: true,
        maxHistoryMessages: 2,
        maxGroundingChars: 500,
        grounder: (s) async => GroundedToolRun(
          toolId: s.toolId!,
          label: s.label,
          runId: 'run_budget',
          safeForAutomation: true,
          outputJson: bigJson,
        ),
      );

      expect(res.historyTrimmedCount, 4);
      expect(res.groundingTruncated, isTrue);
      expect(capturedBody, isNot(contains('msg_0')));
      expect(capturedBody, contains('msg_5'));
      expect(capturedBody, contains('truncated'));
    });
  });
}
