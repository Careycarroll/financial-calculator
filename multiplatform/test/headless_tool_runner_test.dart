import 'package:financial_calculator/cli/tool_runner.dart';
import 'package:financial_calculator/models/series_provenance.dart';
import 'package:financial_calculator/models/tool_schema_registry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late HeadlessToolRunner runner;

  setUp(() {
    runner = HeadlessToolRunner(
      config: const HeadlessDataConfig(
        factorDataPath: 'assets/data/factor_data.json',
      ),
    );
  });

  tearDown(() async {
    await runner.close();
  });

  group('HeadlessToolRunner (#231)', () {
    test('runs all 7 registered calculation adapters deterministically',
        () async {
      for (final spec in kHeadlessToolSpecs) {
        final inputs = Map<String, dynamic>.from(
          kToolExampleInputs[spec.toolId] ?? const {},
        );
        if (spec.toolId == 'monte_carlo') {
          inputs['numSimulations'] = 100;
          inputs['seed'] = 7;
        }
        final res = await runner.run(spec.toolId, inputs: inputs);
        expect(res.envelope.tool, spec.toolId);
        expect(res.envelope.outputs, isNotNull);
        expect(res.envelope.runId, isNotNull);
        if (spec.requiresSeriesData) {
          expect(res.envelope.dataSnapshotId, startsWith('snap_'));
          expect(res.envelope.provenance, isNotNull);
        }
      }
    });

    test('honors asOfDate cutoff and generates Markdown memo', () async {
      final res = await runner.run(
        'portfolio_backtest',
        inputs: {
          'tickers': ['IJS', 'IWN'],
          'benchmarkTicker': 'MKT',
          'initialBalance': 10000.0,
          'rebalance': 'annual',
        },
        asOfDateOverride: '2018-12',
        includeMemo: true,
      );
      expect(res.envelope.asOfDate, '2018-12');
      expect(res.memoMarkdown, isNotNull);
      expect(res.memoMarkdown, contains('| As-Of Cutoff | `2018-12` |'));
      expect(res.memoMarkdown, contains('## Data Provenance'));

      final later = await runner.run(
        'portfolio_backtest',
        inputs: {
          'tickers': ['IJS', 'IWN'],
          'benchmarkTicker': 'MKT',
          'initialBalance': 10000.0,
          'rebalance': 'annual',
        },
        asOfDateOverride: '2022-12',
      );
      expect(
        later.envelope.outputs!['months'] as int,
        greaterThan(res.envelope.outputs!['months'] as int),
      );
    });

    test('supports inlineSeries and records inline_json provenance', () async {
      final rows = [
        for (var m = 1; m <= 12; m++)
          {'date': '2024-${m.toString().padLeft(2, '0')}', 'ret': 0.01},
      ];
      final res = await runner.run(
        'dca',
        inputs: {
          'tickers': ['SYNTH_A'],
          'totalCapital': 12000.0,
          'dcaMonths': 6,
          'inlineSeries': {'SYNTH_A': rows},
        },
      );
      expect(res.envelope.outputs!['months'], 12);
      final prov = res.envelope.provenance!;
      expect(prov['sources'], contains('inline_json'));
      final series = prov['series'] as Map<String, dynamic>;
      expect(
        (series['SYNTH_A'] as Map)['adjustmentType'],
        PriceAdjustmentType.unknown.name,
      );
    });

    test('gracefully notes missing DB path and falls back to bundled data',
        () async {
      final fallbackRunner = HeadlessToolRunner(
        config: const HeadlessDataConfig(
          dbPath: '/nonexistent/path/market_data.db',
          factorDataPath: 'assets/data/factor_data.json',
        ),
      );
      final res = await fallbackRunner.run(
        'dca',
        inputs: {
          'tickers': ['IJS'],
          'totalCapital': 10000.0,
          'dcaMonths': 6,
        },
      );
      expect(res.envelope.outputs, isNotNull);
      expect(res.loaderNotes.join(' '), contains('not found'));
      await fallbackRunner.close();
    });
  });
}
