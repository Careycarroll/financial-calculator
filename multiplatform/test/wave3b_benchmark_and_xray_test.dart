import 'package:financial_calculator/engine/factor_xray_engine.dart';
import 'package:financial_calculator/engine/synthetic_benchmark_engine.dart';
import 'package:financial_calculator/screens/factor_xray_screen.dart';
import 'package:financial_calculator/services/factor_dataset_loader.dart';
import 'package:financial_calculator/services/synthetic_benchmark_store.dart';
import 'package:financial_calculator/theme/app_theme.dart';
import 'package:financial_calculator/widgets/factor_xray_cards.dart';
import 'package:financial_calculator/widgets/synthetic_benchmark_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadFactorDatasetFromAssets();
  });

  group('SyntheticBenchmarkStore (#280)', () {
    test('persists CRUD, round-trips JSON, and isolates corrupt entries', () async {
      SharedPreferences.setMockInitialValues({});
      final store = SyntheticBenchmarkStore.forTest();
      await store.ensureLoaded();
      expect(store.specs.length, greaterThanOrEqualTo(2));

      final custom = SyntheticBenchmarkSpec.riskFreePlusSpread(
        id: 'SYNTH_TEST_RF5',
        name: 'RF + 5%',
        spreadAnnual: 0.05,
      );
      await store.saveSpec(custom);
      expect(store.specs.any((s) => s.id == 'SYNTH_TEST_RF5'), isTrue);

      final exported = store.exportJson();
      final reloaded = SyntheticBenchmarkStore.forTest();
      await reloaded.reload();
      expect(reloaded.specs.any((s) => s.id == 'SYNTH_TEST_RF5'), isTrue);

      await reloaded.deleteSpec('SYNTH_TEST_RF5');
      expect(reloaded.specs.any((s) => s.id == 'SYNTH_TEST_RF5'), isFalse);

      final importedCount = await reloaded.importJson(exported);
      expect(importedCount, greaterThanOrEqualTo(1));
      expect(reloaded.specs.any((s) => s.id == 'SYNTH_TEST_RF5'), isTrue);

      // Fault-isolation check with mixed valid/corrupt array.
      SharedPreferences.setMockInitialValues({
        'fc_synthetic_benchmarks_v1':
            '[{"id":"OK","name":"OK","kind":"riskFreePlusSpread","spreadAnnual":0.02},"bad",{"id":"BAD_KIND","kind":"nope"}]',
      });
      final faultStore = SyntheticBenchmarkStore.forTest();
      await faultStore.reload();
      expect(faultStore.specs.length, 1);
      expect(faultStore.specs.first.id, 'OK');
      expect(faultStore.skippedCorruptCount, 2);
    });

    testWidgets('SyntheticBenchmarkDialog saves spec with Mag-7 exclusion',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final store = SyntheticBenchmarkStore.forTest();
      String? picked;

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  picked = await showSyntheticBenchmarkDialog(
                    context: ctx,
                    availableTickers: const ['SPY', 'AAPL', 'AGG', 'VTI'],
                    store: store,
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'ID (e.g. SYNTH_60_40)'),
        'EX_MAG7_TEST',
      );
      await tester.tap(find.text('Exclude Mag-7'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save & Use'));
      await tester.pumpAndSettle();

      expect(picked, 'SYNTH_EX_MAG7_TEST');
      final saved = store.specs.firstWhere((s) => s.id == 'SYNTH_EX_MAG7_TEST');
      expect(saved.excludedTickers, containsAll(kMag7Tickers));
      expect(tester.takeException(), isNull);
    });
  });

  group('Factor X-Ray & ETF Overlap (#278)', () {
    test('parseCustomHoldingsInput parses CSV and JSON and rejects empty input',
        () {
      final csv = parseCustomHoldingsInput(
        'TICKER,WEIGHT,SECTOR,NAME\nAAPL,7.5,Tech,Apple\nMSFT,6.0,Tech,Microsoft',
        fundTicker: 'MYETF',
      );
      expect(csv.fundTicker, 'MYETF');
      expect(csv.holdings.length, 2);
      expect(csv.holdings.first.weight, closeTo(0.075, 1e-9));

      final json = parseCustomHoldingsInput(
        '[{"ticker":"NVDA","weight":0.08,"sector":"Tech"}]',
        fundTicker: 'JSONETF',
      );
      expect(json.holdings.single.ticker, 'NVDA');
      expect(json.holdings.single.weight, closeTo(0.08, 1e-9));

      expect(
        () => parseCustomHoldingsInput('   ', fundTicker: 'EMPTY'),
        throwsFormatException,
      );
    });

    testWidgets(
      'EtfOverlapSummaryCard surfaces partialDisclosure on sample ETFs and redundantFundPair on full overlap',
      (tester) async {
        final samplePlan = prepareHoldingsOverlapPlan(
          fundTickers: const ['VOO', 'SPY'],
          profiles: kSampleEtfHoldingsProfiles,
        );
        final sampleRes = evaluateHoldingsOverlap(
          samplePlan,
          const {'VOO': 0.5, 'SPY': 0.5},
        );
        expect(
          sampleRes.flags.any((f) => f.code == OverlapFlagCode.partialDisclosure),
          isTrue,
        );

        final fullProfiles = {
          'ETF_A': const FundHoldingsProfile(
            fundTicker: 'ETF_A',
            source: 'Custom Test',
            holdings: [
              FundConstituent(ticker: 'AAPL', weight: 0.5),
              FundConstituent(ticker: 'MSFT', weight: 0.5),
            ],
          ),
          'ETF_B': const FundHoldingsProfile(
            fundTicker: 'ETF_B',
            source: 'Custom Test',
            holdings: [
              FundConstituent(ticker: 'AAPL', weight: 0.45),
              FundConstituent(ticker: 'MSFT', weight: 0.55),
            ],
          ),
        };
        final fullPlan = prepareHoldingsOverlapPlan(
          fundTickers: const ['ETF_A', 'ETF_B'],
          profiles: fullProfiles,
        );
        final fullRes = evaluateHoldingsOverlap(
          fullPlan,
          const {'ETF_A': 0.5, 'ETF_B': 0.5},
        );
        expect(
          fullRes.flags.any((f) => f.code == OverlapFlagCode.redundantFundPair),
          isTrue,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(1100, 900),
                textScaler: TextScaler.linear(1.35),
              ),
              child: Scaffold(
                body: SingleChildScrollView(
                  child: Column(
                    children: [
                      EtfOverlapSummaryCard(
                        overlap: sampleRes,
                        flags: sampleRes.flags,
                      ),
                      EtfOverlapSummaryCard(
                        overlap: fullRes,
                        flags: fullRes.flags,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('VOO / SPY'), findsOneWidget);
        expect(find.text('ETF_A / ETF_B'), findsOneWidget);
        expect(find.textContaining('partialDisclosure'), findsWidgets);
        expect(find.textContaining('redundantFundPair'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('FactorXrayScreen mounts cleanly at 1.35x text scale',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: const MediaQuery(
            data: MediaQueryData(
              size: Size(1280, 900),
              textScaler: TextScaler.linear(1.35),
            ),
            child: Scaffold(body: FactorXrayScreen()),
          ),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.byType(EtfOverlapSummaryCard), findsOneWidget);
      expect(find.byType(LookThroughHoldingsCard), findsOneWidget);
      expect(find.text('Paste Custom Holdings'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
