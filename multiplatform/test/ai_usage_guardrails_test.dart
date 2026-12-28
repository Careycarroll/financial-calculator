import 'package:financial_calculator/models/ai_tool_models.dart';
import 'package:financial_calculator/services/ai_chat_service.dart';
import 'package:financial_calculator/services/ai_provider_config.dart';
import 'package:financial_calculator/services/ai_usage_tracker.dart';
import 'package:financial_calculator/services/secure_key_store.dart';
import 'package:financial_calculator/widgets/ai_chat_dialog.dart';
import 'package:financial_calculator/widgets/ai_settings_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RateLimitChatService extends AiChatService {
  final AiRateLimitException error;
  _RateLimitChatService(this.error);

  @override
  Future<AiChatResult> sendMessage({
    required AiProvider provider,
    required String model,
    required String baseUrl,
    required String apiKey,
    required List<AiChatMessage> history,
    required String userMessage,
    bool groundWithCalculators = true,
    AiScenarioGrounder? grounder,
    int maxTokens = 900,
    int maxHistoryMessages = 12,
    int maxGroundingChars = 8000,
    List<AiToolDeclaration>? tools,
    AiToolExecutor? toolExecutor,
    int maxToolRounds = 4,
    bool Function()? isCancelled,
    void Function(String status)? onProgress,
    void Function(AiToolCallTrace trace)? onToolTrace,
    void Function({
      AiTokenUsage? usage,
      AiRateLimitSnapshot? rateLimit,
      int estimatedTokens,
    })? onRoundComplete,
  }) async {
    throw error;
  }
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    SecureKeyStore.instance.setBackendForTesting(MemorySecretBackend());
    AiUsageTracker.instance.setClockForTesting(null);
    await AiProviderConfig.instance.reload();
    await AiUsageTracker.instance.reload();
  });

  tearDown(() {
    AiUsageTracker.instance.setClockForTesting(null);
    SecureKeyStore.instance.setBackendForTesting(null);
  });

  test('AiSettings preserves explicit null warning limits and backward defaults', () {
    final legacy = AiSettings.fromJson({'activeProvider': 'gemini'});
    expect(legacy.dailyRequestWarnLimit, AiSettings.defaultDailyRequestWarnLimit);
    expect(legacy.dailyTokenWarnLimit, isNull);
    expect(legacy.maxHistoryMessages, AiSettings.defaultMaxHistoryMessages);
    expect(legacy.maxOutputTokens, AiSettings.defaultMaxOutputTokens);

    final disabled = AiSettings.fromJson({
      'activeProvider': 'gemini',
      'dailyRequestWarnLimit': null,
      'dailyTokenWarnLimit': 5000,
      'maxOutputTokens': 512,
    });
    expect(disabled.dailyRequestWarnLimit, isNull);
    expect(disabled.dailyTokenWarnLimit, 5000);
    expect(disabled.maxOutputTokens, 512);
  });

  test('AiUsageTracker persists aggregates, rolls over by day, and isolates corrupt JSON',
      () async {
    var now = DateTime.utc(2026, 12, 27, 18, 0, 0);
    AiUsageTracker.instance.setClockForTesting(() => now);
    await AiUsageTracker.instance.reload();

    AiUsageTracker.instance.recordSuccess(
      provider: AiProvider.gemini,
      usage: const AiTokenUsage(inputTokens: 100, outputTokens: 50, totalTokens: 150),
    );
    AiUsageTracker.instance.recordRateLimit(
      const AiRateLimitException(
        provider: AiProvider.gemini,
        model: 'gemini-2.5-flash',
        kind: AiLimitKind.perMinuteRateLimit,
        retryAfter: Duration(seconds: 30),
        message: 'Rate limited',
      ),
    );
    // Ollama never reports quota exhaustion.
    AiUsageTracker.instance.recordRateLimit(
      const AiRateLimitException(
        provider: AiProvider.ollama,
        model: 'llama3.2',
        kind: AiLimitKind.dailyQuotaExhausted,
        message: 'Ignored for local',
      ),
    );
    await Future<void>.delayed(Duration.zero);

    final gem = AiUsageTracker.instance.usageFor(AiProvider.gemini);
    expect(gem.requests, 1);
    expect(gem.totalTokens, 150);
    expect(gem.rateLimits, 1);
    expect(
      AiUsageTracker.instance.remainingCooldown(AiProvider.gemini).inSeconds,
      30,
    );
    expect(AiUsageTracker.instance.isQuotaExhaustedToday(AiProvider.ollama), isFalse);

    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(AiUsageTracker.prefsKey) ?? '';
    expect(stored, contains('gemini'));
    expect(stored, isNot(contains('api_key')));

    // Advance clock to next UTC day — counters reset automatically.
    now = DateTime.utc(2026, 12, 28, 0, 1, 0);
    expect(AiUsageTracker.instance.usageFor(AiProvider.gemini).requests, 0);
    expect(
      AiUsageTracker.instance.remainingCooldown(AiProvider.gemini),
      Duration.zero,
    );

    // Corrupt JSON fails gracefully.
    SharedPreferences.setMockInitialValues({
      AiUsageTracker.prefsKey: '{not valid json',
    });
    await AiUsageTracker.instance.reload();
    expect(AiUsageTracker.instance.usageFor(AiProvider.gemini).requests, 0);
  });

  testWidgets(
      'AiChatPanel shows usage pill, soft warning, cooldown disable & override in 360px drawer at 1.35x',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await AiProviderConfig.instance.updateSettings(
      activeProvider: AiProvider.gemini,
      model: 'gemini-2.5-flash',
      dailyRequestWarnLimit: 2,
      updateDailyRequestWarnLimit: true,
    );
    await AiProviderConfig.instance.setApiKey(AiProvider.gemini, 'gem-test-key');

    AiUsageTracker.instance.recordSuccess(
      provider: AiProvider.gemini,
      usage: const AiTokenUsage(inputTokens: 800, outputTokens: 200),
    );
    AiUsageTracker.instance.recordSuccess(
      provider: AiProvider.gemini,
      usage: const AiTokenUsage(inputTokens: 400, outputTokens: 100),
    );

    final rlSvc = _RateLimitChatService(
      const AiRateLimitException(
        provider: AiProvider.gemini,
        model: 'gemini-2.5-flash',
        kind: AiLimitKind.perMinuteRateLimit,
        retryAfter: Duration(seconds: 25),
        message: 'Rate limited by Gemini — retry in 25s.',
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(1.35),
          ),
          child: child!,
        ),
        home: Scaffold(
          body: SizedBox(
            width: 360,
            child: Material(
              child: AiChatPanel(
                compact: true,
                showHeader: true,
                chatService: rlSvc,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Today: 2/2 req'), findsOneWidget);
    expect(find.textContaining('1.5k tok'), findsOneWidget);
    expect(find.textContaining('Reached your 2 req/day soft limit'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Send is still enabled on soft limit, then triggers 429 cooldown banner.
    await tester.enterText(find.byType(TextField), 'Hello Gemini');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pump();

    expect(find.textContaining('Rate limit hit — retry in'), findsOneWidget);
    expect(find.text('Override'), findsOneWidget);
    expect(find.text('Usage Dashboard'), findsOneWidget);

    final sendBtn = tester.widget<IconButton>(
      find.byWidgetPredicate(
        (w) => w is IconButton && (w.tooltip?.startsWith('Retry in') ?? false),
      ),
    );
    expect(sendBtn.onPressed, isNull);

    // Override clears cooldown and re-enables Send.
    await tester.tap(find.text('Override'));
    await tester.pump();
    expect(find.textContaining('Rate limit hit — retry in'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AiSettingsPanel saves guardrail fields and resets today counters',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    AiUsageTracker.instance.recordSuccess(
      provider: AiProvider.gemini,
      usage: const AiTokenUsage(inputTokens: 300, outputTokens: 200),
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AiSettingsPanel(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Usage & Guardrails (Gemini)'), findsOneWidget);
    expect(find.textContaining('Today: 1 req · 500 tok'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Daily Req Warn'),
      '10',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Max Output Tok'),
      '512',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(AiProviderConfig.instance.settings.dailyRequestWarnLimit, 10);
    expect(AiProviderConfig.instance.settings.maxOutputTokens, 512);

    await tester.tap(find.text('Reset Today'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Today: 0 req · 0 tok'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
