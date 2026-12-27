import 'package:financial_calculator/cli/scenario_compiler.dart';
import 'package:financial_calculator/engine/pipeline_dag_engine.dart';
import 'package:financial_calculator/models/tool_schema_registry.dart';
import 'package:financial_calculator/widgets/scenario_compiler_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('compileNaturalLanguageScenario (#230)', () {
    test('compiles macro shock prompt into valid pipeline_runner DAG recipe', () {
      final res = compileNaturalLanguageScenario(
        '60/40 if rates jump 200bps and tech drops 35%',
      );
      expect(res.matched, isTrue);
      expect(res.toolId, equals('pipeline_studio'));
      expect(res.pipelineRecipe, isNotNull);
      final v = PipelineDagEngine.validateRecipe(res.pipelineRecipe!);
      expect(v.isValid, isTrue, reason: v.error);
      expect(res.inferredAssumptions, isNotEmpty);
      expect(res.safeForAutomation, isTrue);
    });

    test('compiles retirement prompt with only valid schema keys', () {
      final res = compileNaturalLanguageScenario(
        'retire at 58 with \$80k spend and 3.5% inflation',
      );
      expect(res.matched, isTrue);
      expect(res.toolId, equals('retirement_fire'));
      final inp = res.envelope!.inputs;
      expect(inp['retirementAge'], equals(58));
      expect(inp['annualExpenses'], equals(80000.0));
      expect(inp['inflationPct'], equals(3.5));
      for (final k in inp.keys) {
        expect(kToolExampleInputs['retirement_fire']!.containsKey(k), isTrue,
            reason: 'Unexpected hallucinated key "$k".');
      }
      expect(res.safeForAutomation, isTrue);
    });

    test('compiles TLH, Monte Carlo, and bond shock prompts', () {
      final tlh = compileNaturalLanguageScenario('tax-loss harvest NVDA vs SMH');
      expect(tlh.matched, isTrue);
      expect(tlh.toolId, equals('tax_loss_harvesting'));
      expect((tlh.envelope!.inputs['lots'] as List).first['ticker'], equals('NVDA'));

      final mc = compileNaturalLanguageScenario('\$250k for 20 years at 7% return and 15% vol');
      expect(mc.matched, isTrue);
      expect(mc.toolId, equals('monte_carlo'));
      expect(mc.envelope!.inputs['initialBalance'], equals(250000.0));
      expect(mc.envelope!.inputs['horizonYears'], equals(20));

      final fi = compileNaturalLanguageScenario('10 year bond 4.5% coupon rates jump 100bps');
      expect(fi.matched, isTrue);
      expect(fi.toolId, equals('fixed_income'));
      expect(fi.envelope!.inputs['maturityYears'], equals(10.0));
      expect(fi.envelope!.inputs['ytm'], closeTo(0.058, 1e-6));
    });

    test('falls back cleanly with AI prompt on ambiguous requests', () {
      final res = compileNaturalLanguageScenario('tell me a joke about markets');
      expect(res.matched, isFalse);
      expect(res.clarificationQuestion, isNotNull);
      expect(res.aiPromptFallback, contains('tell me a joke about markets'));
    });

    testWidgets('ScenarioCompilerDialog compiles prompt cleanly at 1.35x', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      String? opened;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.35)),
            child: Scaffold(
              body: ScenarioCompilerDialog(
                onOpenStudio: (id) => opened = id,
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('retire at 58 with \$80k spend and 3.5% inflation'));
      await tester.pumpAndSettle();
      expect(find.text('AUDIT PASS'), findsOneWidget);
      expect(find.text('Open Studio'), findsOneWidget);
      await tester.tap(find.text('Open Studio'));
      await tester.pumpAndSettle();
      expect(opened, equals('retirement-fire'));
      expect(tester.takeException(), isNull);
    });
  });
}
