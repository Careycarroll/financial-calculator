import 'package:financial_calculator/engine/dynamic_withdrawal_engine.dart';
import 'package:financial_calculator/engine/social_security_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Social Security claiming engine (#300, #239)', () {
    test('computes exact SSA early reduction and delayed credits', () {
      expect(computeSocialSecurityFactor(67, fraAge: 67), closeTo(1.0, 1e-12));
      // 60 months early: 36 * (5/9%) + 24 * (5/12%) = 20% + 10% = 30% reduction.
      expect(computeSocialSecurityFactor(62, fraAge: 67), closeTo(0.70, 1e-12));
      // 36 months early: 20% reduction.
      expect(computeSocialSecurityFactor(64, fraAge: 67), closeTo(0.80, 1e-12));
      // 36 months delayed: +24% delayed retirement credit.
      expect(computeSocialSecurityFactor(70, fraAge: 67), closeTo(1.24, 1e-12));
      // Spousal early reduction at 62 (60 months early): 25% + 10% = 35% reduction -> 0.65.
      expect(computeSpousalReductionFactor(62, fraAge: 67), closeTo(0.65, 1e-12));
      // No delayed credits on spousal benefit past FRA.
      expect(computeSpousalReductionFactor(70, fraAge: 67), closeTo(1.0, 1e-12));
    });

    test('evaluates single ages 62–70 with mortality weighting and break-even', () {
      final res = compareSocialSecurityStrategies(
        primary: const SocialSecurityPersonInput(
          currentAge: 60,
          monthlyPiaAtFra: 3000,
          fraAge: 67,
          mortalityTable: MortalityTable.unisex,
        ),
        realDiscountRate: 0.02,
      );

      expect(res.schedules.length, 9);
      expect(res.age62Baseline.primaryAnnualAtStart, closeTo(25200, 1e-6));
      expect(res.age67Baseline.primaryAnnualAtStart, closeTo(36000, 1e-6));
      final age70 = res.schedules.firstWhere((s) => s.primaryClaimAge == 70);
      expect(age70.primaryAnnualAtStart, closeTo(44640, 1e-6));
      expect(age70.breakEvenAgeVs62, isNotNull);
      expect(age70.breakEvenAgeVs62!, inInclusiveRange(78, 84));
      expect(res.optimalPvSchedule.expectedPvLifetimeReal, greaterThan(0));
    });

    test('married grid computes 81 pairs, spousal top-up, and survivor step-up', () {
      final res = compareSocialSecurityStrategies(
        primary: const SocialSecurityPersonInput(
          currentAge: 60,
          monthlyPiaAtFra: 3600,
          mortalityTable: MortalityTable.male,
        ),
        spouse: const SocialSecurityPersonInput(
          currentAge: 58,
          monthlyPiaAtFra: 1000,
          mortalityTable: MortalityTable.female,
        ),
        realDiscountRate: 0.02,
      );

      expect(res.schedules.length, 81);
      // Lower earner gets excess up to 50% of 3600 = 1800 -> +800/mo = +9600/yr at FRA.
      final p70s67 = res.schedules.firstWhere(
        (s) => s.primaryClaimAge == 70 && s.spouseClaimAge == 67,
      );
      expect(p70s67.spousalTopUpAnnual, closeTo(9600, 1e-6));
      expect(p70s67.survivorAnnualIfPrimaryDies, closeTo(3600 * 12 * 1.24, 1e-6));

      final pv = socialSecurityPresentValue(
        primary: const SocialSecurityPersonInput(
          currentAge: 60,
          monthlyPiaAtFra: 3600,
          mortalityTable: MortalityTable.male,
        ),
        primaryClaimAge: 70,
        spouse: const SocialSecurityPersonInput(
          currentAge: 58,
          monthlyPiaAtFra: 1000,
          mortalityTable: MortalityTable.female,
        ),
        spouseClaimAge: 67,
        realDiscountRate: 0.02,
      );
      expect(pv, closeTo(p70s67.expectedPvLifetimeReal, 1e-6));
    });

    test('annualBenefitMapFor produces non-negative offset schedule', () {
      final res = compareSocialSecurityStrategies(
        primary: const SocialSecurityPersonInput(
          currentAge: 62,
          monthlyPiaAtFra: 2500,
        ),
      );
      final map = res.annualBenefitMapFor(res.age67Baseline, startPrimaryAge: 62);
      expect(map[0], 0.0); // age 62 < 67
      expect(map[5], closeTo(30000, 1e-6)); // age 67
    });
  });
}
