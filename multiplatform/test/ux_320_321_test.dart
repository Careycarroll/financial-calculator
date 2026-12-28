import 'package:financial_calculator/cli/scenario_compiler.dart';
import 'package:financial_calculator/models/ai_tool_models.dart';
import 'package:financial_calculator/services/ai_chat_service.dart';
import 'package:financial_calculator/services/ai_provider_config.dart';
import 'package:financial_calculator/services/secure_key_store.dart';
import 'package:financial_calculator/widgets/ai_chat_dialog.dart';
import 'package:financial_calculator/widgets/fred_key_panel.dart';
import 'package:financial_calculator/widgets/settings_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAiChatService extends AiChatService {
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
    return AiChatResult(
      reply: 'Echo (${history.length} prior): $userMessage',
      provider: provider,
      model: model,
      compiledScenario: compileNaturalLanguageScenario(userMessage),
    );
  }
}

void main() {
  late MemorySecretBackend backend;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    backend = MemorySecretBackend();
    SecureKeyStore.instance.setBackendForTesting(backend);
  });

  tearDown(() {
    SecureKeyStore.instance.setBackendForTesting(null);
  });

  testWidgets('FredKeyPanel saves, reads, clears via SecureKeyStore at 1.35x',
      (tester) async {
    tester.view.physicalSize = const Size(480, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(1.35),
          ),
          child: child!,
        ),
        home: const Scaffold(
          body: Padding(
            padding: EdgeInsets.all(16),
            child: FredKeyPanel(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No FRED key stored yet.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'fred_demo_secret_123');
    await tester.tap(find.text('Save Key'));
    await tester.pumpAndSettle();

    expect(
      await SecureKeyStore.instance.read(SecureKeyStore.fredApiKey),
      'fred_demo_secret_123',
    );
    expect(find.text('Secured in OS Keychain / Keystore.'), findsOneWidget);
    expect(find.text('Saved FRED key to OS Keychain / Keystore.'), findsOneWidget);

    await tester.tap(find.text('Clear Key'));
    await tester.pumpAndSettle();

    expect(await SecureKeyStore.instance.read(SecureKeyStore.fredApiKey), isEmpty);
    expect(find.text('No FRED key stored yet.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('FredKeyPanel disables input on Web-disabled backend',
      (tester) async {
    SecureKeyStore.instance
        .setBackendForTesting(const UnsupportedWebSecretBackend());

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: FredKeyPanel(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.enabled, isFalse);
    expect(
      find.text('API keys are disabled on Web for security.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('AppSettingsDialog AI & Keys tab embeds inline FRED key editor',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppSettingsDialog(
            initialCategory: SettingsCategory.aiKeys,
            onOpenToolId: (_) {},
            onOpenDiagnostics: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('AI Assistant (BYOK)'), findsOneWidget);
    expect(find.text('FRED Market Data API Key'), findsOneWidget);
    expect(find.byType(FredKeyPanel), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(FredKeyPanel),
        matching: find.widgetWithText(TextField, 'FRED API Key'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(FredKeyPanel),
        matching: find.text('Save Key'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(FredKeyPanel),
        matching: find.text('Clear Key'),
      ),
      findsOneWidget,
    );
    expect(find.text('Open Market DB Setup'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'AiChatPanel fits 360px drawer at 1.35x and preserves messages across visibility toggle',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await AiProviderConfig.instance.updateSettings(
      activeProvider: AiProvider.ollama,
      model: AiProvider.ollama.defaultModel,
    );

    bool visible = true;
    String? openedStudio;
    bool closedCalled = false;
    String? prompt = 'retire at 58 with \$80k spend and 3.5% inflation';
    late StateSetter outerSetState;

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(1.35),
          ),
          child: child!,
        ),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              outerSetState = setState;
              return Row(
                children: [
                  const Expanded(child: SizedBox()),
                  Visibility(
                    visible: visible,
                    maintainState: true,
                    child: SizedBox(
                      width: 360,
                      child: Material(
                        child: AiChatPanel(
                          compact: true,
                          showHeader: true,
                          initialPrompt: prompt,
                          chatService: _FakeAiChatService(),
                          onClose: () => closedCalled = true,
                          onOpenStudio: (id) => openedStudio = id,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ask AI'), findsOneWidget);
    expect(find.textContaining('LOCAL ONLY'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Send the pre-filled prompt.
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Echo (0 prior): retire at 58'),
      findsOneWidget,
    );

    // Hide and re-show the drawer with maintainState: true.
    outerSetState(() {
      visible = false;
    });
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Echo (0 prior): retire at 58'),
      findsNothing,
    );

    outerSetState(() {
      visible = true;
      prompt = 'tax-loss harvest NVDA vs SMH';
    });
    await tester.pumpAndSettle();

    // Previous transcript preserved and new initialPrompt applied.
    expect(
      find.textContaining('Echo (0 prior): retire at 58'),
      findsOneWidget,
    );
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller?.text, 'tax-loss harvest NVDA vs SMH');

    // Open in Studio keeps drawer open (closeOnOpenStudio defaults to false).
    final openBtn = find.text('Open in Studio');
    if (openBtn.evaluate().isNotEmpty) {
      await tester.tap(openBtn.first);
      await tester.pumpAndSettle();
      expect(openedStudio, isNotNull);
      expect(closedCalled, isFalse);
    }

    expect(tester.takeException(), isNull);
  });
}
