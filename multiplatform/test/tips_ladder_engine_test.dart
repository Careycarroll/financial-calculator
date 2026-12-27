import 'package:financial_calculator/engine/tips_ladder_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TIPS ladder engine (#300)', () {
    test('zero-coupon flat yield ladder prices exactly as sum of discounted targets', () {
      final res = buildTipsLadder(
        targetAnnualRealSpend: 50000,
        ladderYears: 5,
        startYear: 2026,
        startYearOffset: 1,
        flatRealYieldPct: 2.0,
        couponRatePct: 0.0,
        portfolioBalance: 300000,
      );

      expect(res.rungs.length, 5);
      for (final r in res.rungs) {
        expect(r.parNeeded, closeTo(50000, 1e-6));
        expect(r.couponIncomeInYear, 0.0);
      }
      // Exact annuity PV at 2% for 5 years.
      final expectedPv = 50000 * (1 - 1 / (1.02 * 1.02 * 1.02 * 1.02 * 1.02)) / 0.02;
      expect(res.totalRealCost, closeTo(expectedPv, 1e-4));
      expect(res.remainingPortfolioAfterLadder, closeTo(300000 - expectedPv, 1e-4));
      expect(res.fundingRatio, closeTo(300000 / expectedPv, 1e-6));
    });

    test('backward induction coupons reduce earlier rung par and keep PV invariant', () {
      final zeroCpn = buildTipsLadder(
        targetAnnualRealSpend: 60000,
        ladderYears: 10,
        flatRealYieldPct: 2.0,
        couponRatePct: 0.0,
      );
      final withCpn = buildTipsLadder(
        targetAnnualRealSpend: 60000,
        ladderYears: 10,
        flatRealYieldPct: 2.0,
        couponRatePct: 1.5,
      );

      // Total PV of an identical cash-flow stream under a flat real yield curve is invariant.
      expect(withCpn.totalRealCost, closeTo(zeroCpn.totalRealCost, 1e-3));
      expect(withCpn.rungs.first.parNeeded, lessThan(zeroCpn.rungs.first.parNeeded));
      expect(withCpn.rungs.first.couponIncomeInYear, greaterThan(0.0));
      expect(withCpn.portfolioDurationYears, greaterThan(0.0));
    });

    test('Social Security offset lowers required net gap and ladder cost', () {
      final full = buildTipsLadder(
        targetAnnualRealSpend: 70000,
        ladderYears: 10,
        flatRealYieldPct: 2.0,
      );
      final offset = buildTipsLadder(
        targetAnnualRealSpend: 70000,
        ladderYears: 10,
        flatRealYieldPct: 2.0,
        annualOffsetByYear: {
          for (int yr = 1; yr <= 10; yr++) yr: 30000.0,
        },
      );

      expect(offset.totalNetGapReal, closeTo(400000, 1e-6));
      expect(offset.totalRealCost, lessThan(full.totalRealCost * 0.65));
    });
  });
}
