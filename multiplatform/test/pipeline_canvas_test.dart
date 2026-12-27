import 'dart:convert';
import 'dart:io';

import 'package:financial_calculator/cli/pipeline_runner.dart';
import 'package:financial_calculator/engine/factor_engine.dart';
import 'package:financial_calculator/screens/pipeline_canvas_screen.dart';
import 'package:financial_calculator/services/factor_dataset_loader.dart';
import 'package:financial_calculator/services/pipeline_execution_service.dart';
import 'package:financial_calculator/services/pipeline_recipe_store.dart';
import 'package:financial_calculator/services/workspace_backup_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late FactorDataset dataset;
  late PipelineExecutionService execService;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final raw = await File('assets/data/factor_data.json').readAsString();
    dataset = FactorDataset.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    execService = PipelineExecutionService(datasetOverride: dataset);
    await loadFactorDatasetFromAssets();
  });

  group('PipelineDagEngine & starters (#244)', () {
    test('all starter templates validate and execute end-to-end cleanly',
        () async {
      final starters = defaultStarterPipelineRecipes();
      expect(starters.length, equals(3));

      for (final tpl in starters) {
        final v = PipelineDagEngine.validateRecipe(tpl.recipe);
        expect(v.isValid, isTrue, reason: '${tpl.id}: ${v.error}');

        final res = await execService.execute(tpl.recipe);
        expect(res.halted, isFalse, reason: '${tpl.id}: ${res.haltedReason}');
        expect(res.steps.length, equals((tpl.recipe['steps'] as List).length));
        expect(res.memoMarkdown, contains('# Pipeline Report:'));

        // Round-trip recipe token through PipelineRunner.decodeRecipeToken.
        final decoded = PipelineRunner.decodeRecipeToken(res.replayToken);
        expect(decoded['schemaVersion'], equals(1));
        expect(
          (decoded['steps'] as List).length,
          equals((tpl.recipe['steps'] as List).length),
        );
      }

      // Check concrete $ref bindings resolved properly.
      final factorRes = await execService.execute(starters[0].recipe);
      expect(
        factorRes.steps['monte_carlo']!.envelope!.inputs['noteFromFactor'],
        equals(factorRes.stepRunIds['factor_reg']),
      );

      final retRes = await execService.execute(starters[2].recipe);
      final ssOptimalAge = (retRes.steps['ss']!.envelope!.outputs!['optimalPv']
          as Map)['primaryClaimAge'];
      final bsSs = retRes.steps['balance_sheet']!.envelope!
          .inputs['socialSecurity'] as Map;
      expect(bsSs['primaryClaimAge'], equals(ssOptimalAge));
    });

    test('validateRecipe surfaces cycles, self-refs, and dangling step refs',
        () {
      final cycle = PipelineDagEngine.validateRecipe({
        'schemaVersion': 1,
        'steps': [
          {
            'id': 'a',
            'tool': 'fixed_income',
            'inputs': {},
            'dependsOn': ['b'],
          },
          {
            'id': 'b',
            'tool': 'valuation',
            'inputs': {},
            'dependsOn': ['a'],
          },
        ],
      });
      expect(cycle.isValid, isFalse);
      expect(cycle.error, contains('Cycle detected'));

      final selfRef = PipelineDagEngine.validateRecipe({
        'schemaVersion': 1,
        'steps': [
          {
            'id': 's',
            'tool': 'fixed_income',
            'inputs': {
              'x': {r'$ref': 'steps.s.runId'},
            },
          },
        ],
      });
      expect(selfRef.isValid, isFalse);
      expect(selfRef.error, contains('references itself'));

      final dangling = PipelineDagEngine.validateRecipe({
        'schemaVersion': 1,
        'steps': [
          {
            'id': 'only',
            'tool': 'fixed_income',
            'inputs': {
              'x': {r'$ref': 'steps.missing.runId'},
            },
          },
        ],
      });
      expect(dangling.isValid, isFalse);
      expect(dangling.error, contains('unknown step "missing"'));
    });

    test('WorkspaceBackupService exports and restores fc_pipeline_recipes_v1',
        () async {
      SharedPreferences.setMockInitialValues({
        'api_key_fred': 'SECRET_KEY',
        PipelineRecipeStore.prefsKey: jsonEncode([
          defaultStarterPipelineRecipes().first.toJson(),
        ]),
      });
      final prefs = await SharedPreferences.getInstance();
      final backupJson = await WorkspaceBackupService.exportBackupJson(
        prefs: prefs,
      );
      expect(backupJson, isNot(contains('SECRET_KEY')));

      final parsed = WorkspaceBackupService.parseAndPreview(backupJson);
      expect(parsed.preview.pipelineRecipeCount, equals(1));

      await prefs.remove(PipelineRecipeStore.prefsKey);
      await WorkspaceBackupService.restoreBackup(
        parsed,
        mode: BackupRestoreMode.merge,
        prefs: prefs,
        reloadLiveStores: false,
      );
      expect(prefs.getString('api_key_fred'), equals('SECRET_KEY'));
      final restored = jsonDecode(prefs.getString(PipelineRecipeStore.prefsKey)!)
          as List;
      expect(restored.length, equals(1));
    });
  });

  group('PipelineCanvasScreen widget (#244)', () {
    testWidgets('renders cleanly at 1.35x text scale and runs starter DAG',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(1440, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.35)),
            child: Scaffold(
              body: PipelineCanvasScreen(executionService: execService),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Saved Recipes & Starters'), findsOneWidget);
      expect(find.text('factor_reg'), findsOneWidget);
      expect(find.text('VALID'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Run Pipeline'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      expect(find.text('DONE'), findsOneWidget);
      expect(
        find.text('Execution Audit & Combined RunMemoExporter Markdown'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  });
}
