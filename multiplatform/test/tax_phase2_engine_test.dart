import 'package:flutter_test/flutter_test.dart';

import 'package:financial_calculator/engine/tax_phase2_engine.dart';

void main() {
  group('RothConversionPlanner', () {
    test('converting at lower rate beats higher future RMD rate', () {
      final report = RothConversionPlanner.simulate(
        startingTraditional: 400000,
        startingRoth: 50000,
        annualConversionDollars: 50000,
        gapYears: 6,
        expectedReturnPct: 6.0,
        conversionFedRatePct: 12.0,
        futureRmdFedRatePct: 24.0,
        stateTaxPct: 5.0,
      );

      expect(report.schedule.length, 6);
      expect(report.totalConverted, closeTo(300000.0, 1e-6));
      expect(report.lifetimeTaxSaved, greaterThan(0.0));
      expect(
        report.endingSpendableWithLadder,
        greaterThan(report.endingSpendableWithoutLadder),
      );
    });
  });

  group('TaxLossHarvestingSimulator', () {
    test('applies \$3,000 ordinary offset cap and carries excess loss forward', () {
      final report = TaxLossHarvestingSimulator.simulate(
        taxableBalance: 200000,
        expectedReturnPct: 7.0,
        annualHarvestPct: 5.0, // ~$10k+ harvested/yr
        annualRealizedGains: 2000,
        fedOrdinaryPct: 24.0,
        fedLtcgPct: 15.0,
        stateTaxPct: 5.0,
        horizonYears: 3,
      );

      expect(report.totalLossesHarvested, greaterThan(30000));
      expect(report.totalTaxSaved, greaterThan(0.0));
      expect(report.endingCarryforward, greaterThan(0.0));
      expect(report.annualizedAlphaBps, greaterThan(0.0));
      expect(report.washSaleNote, contains('30 days'));
    });
  });
}
