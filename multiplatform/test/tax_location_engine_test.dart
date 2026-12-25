import 'package:flutter_test/flutter_test.dart';

import 'package:financial_calculator/engine/tax_location_engine.dart';

void main() {
  group('TaxLocationEngine', () {
    test('TaxProfile includes optional 3.8% NIIT in combined rates', () {
      const noNiit = TaxProfile(
        fedOrdinaryPct: 24.0,
        fedLtcgPct: 15.0,
        stateTaxPct: 5.0,
        includeNiit: false,
      );
      const withNiit = TaxProfile(
        fedOrdinaryPct: 24.0,
        fedLtcgPct: 15.0,
        stateTaxPct: 5.0,
        includeNiit: true,
      );

      expect(noNiit.effectiveOrdinaryRate, closeTo(0.29, 1e-9));
      expect(withNiit.effectiveOrdinaryRate, closeTo(0.328, 1e-9));
      expect(withNiit.effectiveLtcgRate, closeTo(0.238, 1e-9));
    });

    test('ordinary-income bonds carry higher annual tax drag than equity ETFs', () {
      const tax = TaxProfile();
      const bonds = AssetLocationCandidate(
        id: 'bonds',
        label: 'Taxable Bonds',
        targetDollars: 100000,
        expectedReturnPct: 4.5,
        dividendYieldPct: 4.5,
        isQualifiedDividend: false,
      );
      const eq = AssetLocationCandidate(
        id: 'eq',
        label: 'US Growth Equity',
        targetDollars: 100000,
        expectedReturnPct: 9.0,
        dividendYieldPct: 1.0,
        isQualifiedDividend: true,
      );

      expect(bonds.annualTaxDragBps(tax), greaterThan(eq.annualTaxDragBps(tax)));
    });

    test('optimal asset location outperforms naive pro-rata placement', () {
      const buckets = AccountBuckets(
        rothDollars: 100000,
        traditionalDollars: 150000,
        taxableDollars: 150000,
      );
      final report = AssetLocationOptimizer.optimize(
        buckets: buckets,
        candidates: AssetLocationReport.defaultCandidates(400000),
        tax: const TaxProfile(includeNiit: true),
        horizonYears: 25,
      );

      expect(report.placements.length, 4);
      expect(report.optimalAfterTaxTotal, greaterThan(report.naiveAfterTaxTotal));
      expect(report.dollarAdvantage, greaterThan(0.0));
      expect(report.bpsPerYearAdvantage, greaterThan(0.0));
    });
  });
}
