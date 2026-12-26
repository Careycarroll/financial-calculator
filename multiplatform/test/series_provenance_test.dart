import 'package:financial_calculator/engine/adapters/portfolio_backtest_json_adapter.dart';
import 'package:financial_calculator/engine/csv_ticker_parser.dart';
import 'package:financial_calculator/engine/factor_engine.dart';
import 'package:financial_calculator/models/assumption_auditor.dart';
import 'package:financial_calculator/models/market_data_snapshot.dart';
import 'package:financial_calculator/models/run_memo_exporter.dart';
import 'package:financial_calculator/models/series_provenance.dart';
import 'package:financial_calculator/models/tool_io_envelope.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SeriesProvenance & normalization', () {
    test('round-trips JSON and normalizes asOfDate cutoffs', () {
      const prov = SeriesProvenance(
        source: 'yahoo_chart_v8',
        adjustmentType: PriceAdjustmentType.totalReturnAdj,
        asOfDate: '2024-06',
        firstDate: '2020-01',
        lastDate: '2024-06',
        fetchedAt: '2026-12-26T00:00:00Z',
        observationCount: 54,
        hasAdjustmentFallback: true,
        vintageStatus: DataVintageStatus.latestRevised,
        note: '1 row fallback',
      );
      final decoded = SeriesProvenance.fromJson(prov.toJson());
      expect(decoded.source, 'yahoo_chart_v8');
      expect(decoded.adjustmentType, PriceAdjustmentType.totalReturnAdj);
      expect(decoded.asOfDate, '2024-06');
      expect(decoded.hasAdjustmentFallback, isTrue);
      expect(decoded.vintageStatus, DataVintageStatus.latestRevised);
      expect(decoded.toShortSummary(), contains('fallback'));

      expect(normalizeAsOfYm('2024-06-15'), '2024-06');
      expect(normalizeAsOfYm('2024-06'), '2024-06');
      expect(normalizeAsOfYm('  '), isNull);
      expect(normalizeAsOfDailyCutoff('2024-06'), '2024-06-31');
      expect(normalizeAsOfDailyCutoff('2024-06-15'), '2024-06-15');
    });

    test('MarketDataSnapshot preserves hash parity when provenance omitted', () {
      final series = <String, List<({String date, double value})>>{
        'SPY': const [
          (date: '2024-01', value: 100.0),
          (date: '2024-02', value: 103.0),
          (date: '2024-03', value: 105.0),
        ],
      };
      final withoutProv = MarketDataSnapshot.freeze(
        asOfDate: '2024-02',
        series: series,
      );
      final withProv = MarketDataSnapshot.freeze(
        asOfDate: '2024-02',
        series: series,
        provenance: const {
          'SPY': SeriesProvenance(
            source: 'yahoo_chart_v8',
            adjustmentType: PriceAdjustmentType.totalReturnAdj,
          ),
        },
      );
      expect(withProv.snapshotId, withoutProv.snapshotId);
      expect(withoutProv.toJson().containsKey('provenance'), isFalse);
      final parsed = MarketDataSnapshot.fromJson(withProv.toJson());
      expect(parsed.provenance!['SPY']!.source, 'yahoo_chart_v8');
      expect(parsed.provenance!['SPY']!.observationCount, 2);
      expect(
        parsed.provenance!['SPY']!.vintageStatus,
        DataVintageStatus.frozenSnapshot,
      );
    });
  });

  group('CSV provenance & point-in-time trimming', () {
    test('detects missing Adj Close and explicit fallback rows', () {
      const closeOnlyCsv =
          'Date,Close\n2024-01-02,100\n2024-02-01,105\n2024-03-01,110';
      final closeFund = parseCsvToFactorFund(
        closeOnlyCsv,
        filename: 'FOO.csv',
      );
      expect(closeFund.provenance!.source, 'local_csv');
      expect(closeFund.provenance!.adjustmentType, PriceAdjustmentType.priceOnly);
      expect(closeFund.provenance!.hasAdjustmentFallback, isFalse);

      const fallbackCsv =
          'Date,Close,Adj Close\n2024-01-02,100,98\n2024-02-01,105,\n2024-03-01,110,108';
      final fbFund = parseCsvToFactorFund(
        fallbackCsv,
        filename: 'BAR.csv',
      );
      expect(fbFund.provenance!.adjustmentType, PriceAdjustmentType.totalReturnAdj);
      expect(fbFund.provenance!.hasAdjustmentFallback, isTrue);

      final mapped = parseMappedTableToFactorFund(
        'Date,Value\n2024-01-02,100\n2024-02-01,102\n2024-03-01,105',
        dateColIndex: 0,
        valueColIndex: 1,
        valueKind: CsvValueKind.price,
        adjustmentType: PriceAdjustmentType.splitOnly,
      );
      expect(mapped.provenance!.adjustmentType, PriceAdjustmentType.splitOnly);
    });

    test('trimFactorFundsAsOf excludes future observations strictly', () {
      const fund = FactorFund(
        ticker: 'VTI',
        name: 'VTI',
        returns: [
          MonthlyReturnPoint(date: '2024-01', ret: 0.01),
          MonthlyReturnPoint(date: '2024-02', ret: 0.02),
          MonthlyReturnPoint(date: '2024-03', ret: 0.03),
        ],
        provenance: SeriesProvenance(
          source: 'yahoo_chart_v8',
          adjustmentType: PriceAdjustmentType.totalReturnAdj,
        ),
      );
      final trimmed = trimFactorFundAsOf(fund, '2024-02-14');
      expect(trimmed.returns.map((r) => r.date), ['2024-01', '2024-02']);
      expect(trimmed.provenance!.asOfDate, '2024-02');
      expect(trimmed.provenance!.lastDate, '2024-02');
      expect(trimmed.provenance!.observationCount, 2);

      // Post-cutoff empty state is handled cleanly.
      final empty = trimFactorFundAsOf(fund, '2020-01');
      expect(empty.returns, isEmpty);
      expect(empty.provenance!.observationCount, 0);
    });
  });

  group('Adapter provenance, audits, and RunMemoExporter', () {
    test('backtest adapter trims asOfDate, flags synthetic unadjusted, and emits memo table', () {
      final dates = [
        for (var m = 1; m <= 12; m++) '2024-${m.toString().padLeft(2, '0')}',
      ];
      final h = FactorFund(
        ticker: 'VTI',
        name: 'VTI',
        returns: [for (final d in dates) MonthlyReturnPoint(date: d, ret: 0.01)],
        provenance: const SeriesProvenance(
          source: 'yahoo_chart_v8',
          adjustmentType: PriceAdjustmentType.totalReturnAdj,
          hasAdjustmentFallback: true,
        ),
      );
      final b = FactorFund(
        ticker: 'SPY',
        name: 'SPY',
        returns: [for (final d in dates) MonthlyReturnPoint(date: d, ret: 0.008)],
        provenance: const SeriesProvenance(
          source: 'local_csv',
          adjustmentType: PriceAdjustmentType.priceOnly,
        ),
      );

      final input = ToolIoEnvelope.now(
        tool: 'portfolio_backtest',
        asOfDate: '2024-06',
        inputs: {
          'initialBalance': 10000.0,
          'reinvestDividends': false,
        },
      );

      final out = runPortfolioBacktestFromEnvelope(
        input,
        holdings: [h],
        benchmark: b,
      );
      expect(out.asOfDate, '2024-06');
      expect(out.outputs!['months'], 6);
      final warnCodes = out.warnings.map((w) => w.code).toSet();
      expect(warnCodes, contains(ToolWarningCodes.asOfCutoffApplied));
      expect(warnCodes, contains(ToolWarningCodes.syntheticUnadjustedMode));
      expect(warnCodes, contains(ToolWarningCodes.adjustmentFallbackDetected));

      final report = AssumptionAuditor.audit(out);
      final flagCodes = report.flags.map((f) => f.code).toSet();
      expect(flagCodes, contains(AuditFlagCodes.mixedDataSources));
      expect(flagCodes, contains(AuditFlagCodes.unadjustedFallback));
      expect(flagCodes, contains(AuditFlagCodes.revisedVintageLimitation));

      final memo = RunMemoExporter.toMarkdown(out, auditReport: report);
      expect(memo, contains('| As-Of Cutoff | `2024-06` |'));
      expect(memo, contains('## Data Provenance'));
      expect(memo, contains('`VTI`'));
      expect(memo, contains('`yahoo_chart_v8`'));
      expect(memo, contains('syntheticUnadjusted'));
    });

    test('ToolIoEnvelope runId is unchanged when asOfDate is null', () {
      final base = ToolIoEnvelope.computeRunId(
        tool: 'portfolio_backtest',
        inputs: {'initialBalance': 10000.0},
      );
      final withNull = ToolIoEnvelope.computeRunId(
        tool: 'portfolio_backtest',
        inputs: {'initialBalance': 10000.0},
        asOfDate: null,
      );
      final withCutoff = ToolIoEnvelope.computeRunId(
        tool: 'portfolio_backtest',
        inputs: {'initialBalance': 10000.0},
        asOfDate: '2024-06',
      );
      expect(withNull, base);
      expect(withCutoff, isNot(base));
    });
  });
}
