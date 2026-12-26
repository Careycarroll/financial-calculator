import 'package:financial_calculator/engine/adapters/monte_carlo_json_adapter.dart';
import 'package:financial_calculator/models/tool_io_envelope.dart';
import 'package:financial_calculator/screens/asset_correlation_screen.dart';
import 'package:financial_calculator/screens/dca_comparator_screen.dart';
import 'package:financial_calculator/screens/fixed_income_screen.dart';
import 'package:financial_calculator/screens/monte_carlo_screen.dart';
import 'package:financial_calculator/screens/retirement_guided_screen.dart';
import 'package:financial_calculator/screens/roth_traditional_screen.dart';
import 'package:financial_calculator/screens/valuation_screen.dart';
import 'package:financial_calculator/services/factor_dataset_loader.dart';
import 'package:financial_calculator/services/workspace_context.dart';
import 'package:financial_calculator/widgets/export_menu_button.dart';
import 'package:financial_calculator/widgets/studio_templates.dart';
import 'package:financial_calculator/widgets/tool_json_io_dialog.dart';
import 'package:financial_calculator/widgets/workspace_assumptions_bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Phase 3 edge-case & resilience stress tests for #264:
/// unmount safety, 1.35x text scaling, empty workspace, and malformed tokens.
void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadFactorDatasetFromAssets();
  });

  group('Unmount safety', () {
    testWidgets('StudioScaffold clears activeActionsTrigger on dispose',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StudioScaffold(
              title: 'Dispose Test',
              subtitle: 'Checks trigger cleanup',
              sidebar: const Text('Sidebar'),
              jsonIoButton: ToolJsonIoButton(
                toolId: 'monte_carlo',
                buildExportEnvelope: () => ToolIoEnvelope.now(
                  tool: 'monte_carlo',
                  inputs: const {'initialBalance': 10000},
                ),
                onImportEnvelope: (_) {},
              ),
              sections: const [Text('Body')],
            ),
          ),
        ),
      );
      await tester.pump();
      expect(StudioScaffold.activeActionsTrigger.value, isNotNull);

      // Unmount the studio completely and drain post-frame callbacks.
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      await tester.pump();
      expect(StudioScaffold.activeActionsTrigger.value, isNull);
    });
  });

  group('Extreme text scaling (1.35x)', () {
    final scaledStudios = <String, Widget Function()>{
      'MonteCarloScreen': () => const MonteCarloScreen(),
      'RetirementGuidedScreen': () => const RetirementGuidedScreen(),
      'RothTraditionalScreen': () => const RothTraditionalScreen(),
      'DcaComparatorScreen': () => const DcaComparatorScreen(),
    };

    for (final entry in scaledStudios.entries) {
      testWidgets('${entry.key} renders at 1.35x text scale without throwing',
          (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(1280, 900),
                textScaler: TextScaler.linear(1.35),
              ),
              child: Scaffold(body: entry.value()),
            ),
          ),
        );
        for (var i = 0; i < 15; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          if (find.byType(StudioScaffold).evaluate().isNotEmpty) break;
        }
        expect(find.byType(StudioScaffold), findsOneWidget);
      });
    }
  });

  group('Empty workspace resilience', () {
    late List<String> savedTickers;
    late String savedFocus;

    setUp(() {
      savedTickers = WorkspaceContext.instance.activeTickers;
      savedFocus = WorkspaceContext.instance.focusTicker;
      // WorkspaceContext ignores empty lists, so use an unresolvable symbol
      // to exercise the empty resolved-funds path across ticker studios.
      WorkspaceContext.instance.setActiveTickers(
        const ['__MISSING_TICKER__'],
        focus: '__MISSING_TICKER__',
      );
    });

    tearDown(() {
      WorkspaceContext.instance.setActiveTickers(
        savedTickers,
        focus: savedFocus,
      );
    });

    testWidgets('DcaComparatorScreen disables Export when workspace is empty',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: DcaComparatorScreen())),
      );
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (find.byType(StudioScaffold).evaluate().isNotEmpty) break;
      }

      final scaffold =
          tester.widget<StudioScaffold>(find.byType(StudioScaffold));
      expect(scaffold.exportButton, isA<ExportMenuButton>());
      expect((scaffold.exportButton! as ExportMenuButton).buildPayload, isNull);
    });

    testWidgets(
        'AssetCorrelationScreen disables Export when workspace is empty',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: AssetCorrelationScreen())),
      );
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (find.byType(StudioScaffold).evaluate().isNotEmpty) break;
      }

      final scaffold =
          tester.widget<StudioScaffold>(find.byType(StudioScaffold));
      expect(scaffold.exportButton, isA<ExportMenuButton>());
      expect((scaffold.exportButton! as ExportMenuButton).buildPayload, isNull);
    });
  });

  group('Malformed & partial envelopes', () {
    test('decodeCompactToken throws FormatException on garbage input', () {
      expect(
        () => ToolIoEnvelope.decodeCompactToken('not-a-valid-token'),
        throwsA(isA<FormatException>()),
      );
    });

    test('monte_carlo adapter warns on unknown model instead of crashing', () {
      final env = ToolIoEnvelope.now(
        tool: 'monte_carlo',
        seed: 7,
        inputs: {
          'initialBalance': 50000,
          'horizonYears': 5,
          'numSimulations': 50,
          'model': 'totallyUnknownModel',
        },
      );
      final out = runMonteCarloFromEnvelope(env);
      expect(out.warnings, isNotEmpty);
      expect(out.outputs, isNotNull);
    });

    final partialImportStudios = <String, Widget Function()>{
      'FixedIncomeScreen': () => const FixedIncomeScreen(),
      'ValuationScreen': () => const ValuationScreen(),
      'DcaComparatorScreen': () => const DcaComparatorScreen(),
    };

    for (final entry in partialImportStudios.entries) {
      testWidgets('${entry.key} ignores empty inputs map without crashing',
          (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(home: Scaffold(body: entry.value())),
        );
        for (var i = 0; i < 15; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          if (find.byType(StudioScaffold).evaluate().isNotEmpty) break;
        }

        final scaffold =
            tester.widget<StudioScaffold>(find.byType(StudioScaffold));
        final ioBtn = scaffold.jsonIoButton! as ToolJsonIoButton;
        ioBtn.onImportEnvelope(
          ToolIoEnvelope.now(tool: ioBtn.toolId, inputs: const {}),
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.byType(StudioScaffold), findsOneWidget);
      });
    }

    testWidgets(
        'WorkspaceAssumptionsBar renders PIT cutoff cleanly at 1.35x text scale',
        (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final ws = WorkspaceContext.instance;
      ws.setAsOfDate('2022-12');
      addTearDown(() => ws.setAsOfDate(null));

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.35)),
            child: Scaffold(
              body: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: WorkspaceAssumptionsBar(onOpenToolId: (_) {}),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('PIT: 2022-12'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
