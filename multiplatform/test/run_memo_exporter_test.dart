import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:financial_calculator/models/market_hypothesis.dart';
import 'package:financial_calculator/models/run_memo_exporter.dart';
import 'package:financial_calculator/models/run_pdf_exporter.dart';
import 'package:financial_calculator/models/tool_io_envelope.dart';

void main() {
  group('RunMemoExporter', () {
    test('exports Markdown memo with metadata, tables, audit, and token', () {
      final env = ToolIoEnvelope.now(
        tool: 'monte_carlo',
        seed: 42,
        dataSnapshotId: 'snap_2026',
        inputs: {
          'horizonYears': 30,
          'expectedReturn': 0.07,
        },
        outputs: {
          'medianEndingBalance': 842500.0,
        },
      );

      final md = RunMemoExporter.toMarkdown(
        env,
        title: 'Retirement Baseline Memo',
        thesis: 'Test 7% nominal baseline with pinned snapshot.',
      );

      expect(md, contains('# Retirement Baseline Memo'));
      expect(md, contains('> Test 7% nominal baseline with pinned snapshot.'));
      expect(md, contains('`monte_carlo`'));
      expect(md, contains('`snap_2026`'));
      expect(md, contains('PASS (no critical flags)'));
      expect(md, contains('`horizonYears`'));
      expect(md, contains('`medianEndingBalance`'));
      expect(md, contains('## Replay Token'));
      expect(md, contains('z1:'));
    });

    test('surfaces critical audit flags in memo and share payload', () {
      final env = ToolIoEnvelope.now(
        tool: 'portfolio_optimizer',
        inputs: {
          'correlationMatrix': [
            [1.0, 2.0],
            [2.0, 1.0],
          ],
        },
      );

      final md = RunMemoExporter.toMarkdown(env, includeToken: false);
      expect(md, contains('BLOCKED (critical flags)'));
      expect(md, contains('**[CRITICAL]**'));
      expect(md, isNot(contains('## Replay Token')));

      final payload = RunMemoExporter.toSharePayload(env, thesis: 'Bad matrix');
      expect(payload['safeForAutomation'], isFalse);
      expect(payload['thesis'], 'Bad matrix');
      expect((payload['replayToken'] as String).startsWith('z1:'), isTrue);
    });

    test('exports complete Investment Committee Markdown memo and handles missing local runs', () {
      final linkedRun = ToolIoEnvelope.now(
        tool: 'monte_carlo',
        seed: 42,
        dataSnapshotId: 'snap_2026',
        inputs: const {'horizonYears': 20},
        outputs: const {'medianEndBalance': 420000.0},
        warnings: const [
          ToolWarning(
            code: ToolWarningCodes.shortSample,
            message: 'Sample under 24 months',
          ),
        ],
      );
      final hyp = MarketHypothesis(
        id: 'hyp_ic_1',
        asOfDate: '2026-01-15',
        category: HypothesisCategory.industry,
        eventSummary: 'AI Capex | Hyperscaler Beat',
        reasoning: 'Demand backlog remains above consensus.',
        invalidationNote: 'Cloud capex cut > 10% YoY.',
        dataPoints: const [
          HypothesisDataPoint(
            label: 'Cloud Capex YoY',
            value: '+32',
            unit: '%',
            source: '10-Q',
          ),
        ],
        articles: const [
          HypothesisArticle(
            title: 'SEC 8-K Filing',
            url: 'https://www.sec.gov/example',
            source: 'SEC',
            publishedAt: '2026-01-14',
            excerpt: 'FY guidance raised 8%.',
          ),
        ],
        affectedTickers: const ['SMH', 'NVDA'],
        direction: HypothesisDirection.relativeOutperform,
        benchmarkTicker: 'SPY',
        counterfactualTicker: 'SGOV',
        horizonDays: 63,
        confidence: 4,
        decision: HypothesisDecision.swap,
        positionSizePct: 5.0,
        expectedExcessDecimal: 0.04,
        stopRule: 'Exit at -10% relative drawdown',
        linkedRunIds: [linkedRun.runId!, 'run_deleted_locally'],
        dataSnapshotId: 'snap_hyp_20260115',
        macroContext: const HypothesisMacroContext(
          vix: 16.4,
          spy1mPct: 0.021,
          spy3mPct: 0.068,
          treasury10yPct: 0.0425,
        ),
        createdAt: '2026-01-15T14:00:00Z',
      );
      final review = const HypothesisReview(
        hypothesisId: 'hyp_ic_1',
        reviewedAt: '2026-04-20T12:00:00Z',
        entryDate: '2026-01-15',
        exitDate: '2026-04-17',
        tradingDaysElapsed: 63,
        grossReturnDecimal: 0.14,
        benchmarkReturnDecimal: 0.05,
        excessReturnDecimal: 0.09,
        counterfactualReturnDecimal: 0.012,
        counterfactualExcessReturnDecimal: 0.128,
        frictionBps: 18.0,
        netExcessReturnDecimal: 0.0882,
        maxDrawdownDecimal: -0.065,
        hit: true,
        invalidationTriggered: false,
        postMortemNote: 'Thesis played out ahead of schedule.',
        dataSnapshotId: 'snap_rev_20260417',
      );

      final md = RunMemoExporter.toInvestmentCommitteeMarkdown(
        hypothesis: hyp,
        statusLabel: 'Reviewed · Hit',
        reviews: [review],
        linkedRunEnvelopes: [linkedRun],
        linkedRunNotes: {linkedRun.runId!: 'Base MC check'},
        estimatedFrictionBps: 18.0,
      );

      expect(md, contains('# Investment Committee Memo: AI Capex | Hyperscaler Beat'));
      expect(md, contains('## Thesis Snapshot'));
      expect(md, contains('## Thesis & Invalidation'));
      expect(md, contains('## Sizing, Exit Rules & Friction'));
      expect(md, contains('18.0 bps'));
      expect(md, contains('## Macro Context (As-Of Snapshot)'));
      expect(md, contains('16.40'));
      expect(md, contains('## Quantitative Observations'));
      expect(md, contains('## Evidence: News & SEC Filings'));
      expect(md, contains('[SEC 8-K Filing](https://www.sec.gov/example)'));
      expect(md, contains('FY guidance raised 8%.'));
      expect(md, contains('## Linked Model Runs'));
      expect(md, contains('Base MC check'));
      expect(md, contains('run_deleted_locally'));
      expect(md, contains('not found in local Run Journal'));
      expect(md, contains('## Post-Mortem Reviews'));
      expect(md, contains('| Counterfactual | `SGOV` |'));
      expect(md, contains('| Data Snapshot | `snap_hyp_20260115` |'));
      expect(md, contains('| Data Snapshot | `snap_rev_20260417` |'));
      expect(md, contains('Counterfactual Return (SGOV)'));
      expect(md, contains('12.80%'));
      expect(md, contains('8.82%'));
      expect(md, contains('Thesis played out ahead of schedule.'));
    });

    test('RunPdfExporter renders valid multi-page PDF with bundled Roboto fonts', () async {
      final fonts = RunPdfFonts.fromBytes(
        regular: File('assets/fonts/Roboto-Regular.ttf').readAsBytesSync(),
        bold: File('assets/fonts/Roboto-Bold.ttf').readAsBytesSync(),
        italic: File('assets/fonts/Roboto-Italic.ttf').readAsBytesSync(),
        mono: File('assets/fonts/RobotoMono-Regular.ttf').readAsBytesSync(),
      );

      final longMd = StringBuffer()
        ..writeln('# Investment Committee Memo: PDF Test')
        ..writeln()
        ..writeln('> **SMH** vs **SPY** · Decision: **Swap** · Status: **Pending**')
        ..writeln()
        ..writeln('## Thesis Snapshot')
        ..writeln()
        ..writeln('| Field | Value |')
        ..writeln('| --- | --- |')
        ..writeln('| Hypothesis | `hyp_pdf_test` |')
        ..writeln('| Notes | Special chars: (parens), Δ +4.2%, — em-dash, • bullet |')
        ..writeln()
        ..writeln('## Evidence')
        ..writeln()
        ..writeln('- [SEC Filing](https://www.sec.gov/example) (SEC, 2026-01-15)')
        ..writeln('  > Preserved excerpt line.')
        ..writeln()
        ..writeln('```text')
        ..writeln('z1:${'a' * 220}')
        ..writeln('```')
        ..writeln();
      for (int i = 0; i < 65; i++) {
        longMd.writeln('- Line $i: Detailed committee memo bullet verifying multi-page pagination and word wrap cleanly.');
      }

      final pdfBytes = await RunPdfExporter.fromMarkdown(
        longMd.toString(),
        title: 'IC Memo: PDF Test',
        footerLabel: 'Unit Test Memo',
        fonts: fonts,
      );

      final head = latin1.decode(pdfBytes.take(8).toList());
      final tail = latin1.decode(pdfBytes.skip(pdfBytes.length - 12).toList());
      expect(head, startsWith('%PDF-1.'));
      expect(tail, contains('%%EOF'));
      expect(pdfBytes.length, greaterThan(4000));
    });
  });
}
