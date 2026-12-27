import 'package:financial_calculator/features/investment_db/data/sec_filing_diff_service.dart';
import 'package:financial_calculator/features/investment_db/data/sec_statements_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SecFilingDiffService (#240)', () {
    test('strips HTML tags, scripts, styles, and entities cleanly', () {
      const html = '''
        <html><head><style>.x{color:red}</style><script>alert(1)</script></head>
        <body><p>Item 1A. Risk Factors</p>
        <div>Supply&nbsp;chain &amp; tariff risks&mdash;elevated.</div></body></html>
      ''';
      final clean = SecFilingDiffService.stripHtmlToText(html);
      expect(clean, contains('Item 1A. Risk Factors'));
      expect(clean, contains('Supply chain & tariff risks—elevated.'));
      expect(clean, isNot(contains('alert(1)')));
      expect(clean, isNot(contains('color:red')));
    });

    test('detects added/removed/modified sentences, materiality, and XBRL deltas', () {
      final sample = SecFilingDiffService.sampleFilingPair('NVDA');
      const stmts = FinancialStatements(
        years: ['2025', '2026'],
        income: [
          StatementRow(
            label: 'Revenue',
            valuesByYear: {'2025': 1000.0, '2026': 1250.0},
            isBold: true,
          ),
        ],
        balance: [],
        cashFlow: [],
      );
      final report = SecFilingDiffService.diffFilingTexts(
        ticker: 'NVDA',
        priorLabel: 'FY25 10-K',
        currentLabel: 'FY26 10-K',
        priorHtmlOrText: sample.prior,
        currentHtmlOrText: sample.current,
        statements: stmts,
      );

      expect(report.sections.length, equals(3));
      expect(report.totalAdded + report.totalModified, greaterThan(0));
      expect(report.highMaterialityCount, greaterThan(0));
      expect(report.xbrlDeltas.single.pctDelta, closeTo(25.0, 1e-6));

      final prompt = SecFilingDiffService.buildFilingDiffAiPrompt(report);
      expect(prompt, contains('NVDA'));
      expect(prompt, contains('Revenue'));
      expect(prompt, contains('+25.0%'));
      expect(prompt, contains('litigation'));
    });

    test('FilingMetadataEntry builds valid EDGAR archive URL', () {
      const entry = FilingMetadataEntry(
        form: '10-K',
        filingDate: '2026-02-20',
        reportDate: '2025-12-31',
        accessionNumber: '0001045810-26-000012',
        primaryDocument: 'nvda-20251231.htm',
        cik10: '0001045810',
      );
      expect(
        entry.edgarUrl,
        equals('https://www.sec.gov/Archives/edgar/data/1045810/000104581026000012/nvda-20251231.htm'),
      );
    });
  });
}
