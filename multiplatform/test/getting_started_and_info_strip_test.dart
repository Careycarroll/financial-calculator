import 'package:financial_calculator/models/studio_guide_registry.dart';
import 'package:financial_calculator/models/tool_io_envelope.dart';
import 'package:financial_calculator/services/guided_help_service.dart';
import 'package:financial_calculator/services/portfolio_store.dart';
import 'package:financial_calculator/services/run_journal_service.dart';
import 'package:financial_calculator/services/secure_key_store.dart';
import 'package:financial_calculator/widgets/getting_started_card.dart';
import 'package:financial_calculator/widgets/objective_brief_dialog.dart';
import 'package:financial_calculator/widgets/studio_templates.dart';
import 'package:financial_calculator/widgets/tool_json_io_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    SecureKeyStore.instance.setBackendForTesting(MemorySecretBackend());
    await GuidedHelpService.instance.reload();
    await PortfolioStore.instance.reload();
    await RunJournalService.instance.reload();
  });

  tearDown(() {
    SecureKeyStore.instance.setBackendForTesting(null);
    StudioScaffold.clearActiveChrome();
  });

  testWidgets('GettingStartedCard tracks completion and dismisses cleanly',
      (tester) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: GettingStartedCard(
              onOpenAiKeysSettings: () {},
              onOpenMarketDb: () {},
              onOpenPortfolioPicker: () {},
              onOpenObjectiveBrief: () {},
              onOpenStarterStudio: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Getting Started ('), findsOneWidget);
    expect(find.text('1. Configure API Keys (Optional)'), findsOneWidget);
    expect(find.text('4. Set an Investing Objective (External AI)'), findsOneWidget);

    GuidedHelpService.instance.markObjectiveBriefCopied();
    await tester.pumpAndSettle();
    expect(find.textContaining('Getting Started (1/5 complete)'), findsOneWidget);

    await tester.tap(find.text('Dismiss'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Getting Started'), findsNothing);
    expect(GuidedHelpService.instance.dismissed, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ObjectiveBriefDialog switches to Paste AI Plan and routes envelope',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    String? routedStudio;
    ToolIoEnvelope? routedEnv;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ObjectiveBriefDialog(
            onRouteToStudio: (id, {envelope}) {
              routedStudio = id;
              routedEnv = envelope;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Investing Objective & External AI Brief'), findsOneWidget);
    expect(find.text('Copy Master Prompt'), findsOneWidget);

    await tester.tap(find.text('Paste AI Plan / JSON'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField),
      '```json\n{"schemaVersion": 1, "tool": "retirement_fire", "inputs": {"currentAge": 35}}\n```',
    );
    await tester.tap(find.text('Inspect JSON'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Detected: Single Envelope — retirement_fire'), findsOneWidget);
    await tester.tap(find.text('Apply to Studio'));
    await tester.pumpAndSettle();

    expect(routedStudio, isNotNull);
    expect(routedEnv?.tool, 'retirement_fire');
    expect(tester.takeException(), isNull);
  });

  testWidgets('StudioScaffold expandable info strip renders steps and Load Example',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    ToolIoEnvelope? imported;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StudioScaffold(
            title: 'Portfolio Backtest Studio',
            subtitle: 'Historical test',
            guideId: 'portfolio_backtest',
            jsonIoButton: ToolJsonIoButton(
              toolId: 'portfolio_backtest',
              buildExportEnvelope: () => ToolIoEnvelope.now(
                tool: 'portfolio_backtest',
                inputs: const {},
              ),
              onImportEnvelope: (env) => imported = env,
            ),
            sections: const [Text('Studio Body')],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(StudioScaffold.activeToggleInfo.value, isNotNull);
    expect(find.text('Load Example'), findsNothing);

    StudioScaffold.activeToggleInfo.value!.call();
    await tester.pumpAndSettle();

    expect(find.text('Load Example'), findsOneWidget);
    expect(kStudioGuides['portfolio_backtest']!.effectiveQuickSteps.length, 3);
    await tester.tap(find.text('Load Example'));
    await tester.pumpAndSettle();

    expect(imported?.tool, 'portfolio_backtest');
    expect(StudioScaffold.activeInfoExpanded.value, isTrue);

    StudioScaffold.clearActiveChrome();
    expect(StudioScaffold.activeToggleInfo.value, isNull);
    expect(StudioScaffold.activeInfoExpanded.value, isFalse);
    expect(tester.takeException(), isNull);
  });
}
