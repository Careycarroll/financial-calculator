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
  });
}
