import 'package:flutter_test/flutter_test.dart';
import 'package:financial_calculator/engine/fixed_income_engine.dart';

void main() {
  test('Par bond prices at face value when coupon equals YTM', () {
    final res = analyzeFixedIncomeBond(
      faceValue: 1000.0,
      couponRate: 0.05,
      ytm: 0.05,
      maturityYears: 10.0,
      frequency: CouponFrequency.semiAnnual,
    );

    expect(res.price, closeTo(1000.0, 1e-4));
    expect(res.modifiedDuration, greaterThan(7.0));
    expect(res.modifiedDuration, lessThan(8.5));
    expect(res.convexity, greaterThan(60.0));

    final krdSum = res.krdProfile.fold<double>(0.0, (s, k) => s + k.krd);
    expect(krdSum, closeTo(res.modifiedDuration, 0.05));
  });

  test('solveYtmFromPrice recovers exact YTM from bond price', () {
    final price = calculateBondPrice(
      faceValue: 1000.0,
      couponRate: 0.04,
      ytm: 0.0625,
      maturityYears: 7.0,
      frequency: 2,
    );
    final solvedYtm = solveYtmFromPrice(
      targetPrice: price,
      faceValue: 1000.0,
      couponRate: 0.04,
      maturityYears: 7.0,
      frequency: 2,
    );
    expect(solvedYtm, closeTo(0.0625, 1e-5));
  });

  test('Term structure bootstrap produces upward spot & forward curves for normal regime', () {
    final curve = buildTermStructure(presetParCurve(YieldCurvePreset.normal));
    expect(curve.length, 30);
    expect(curve.last.spotRate, greaterThan(curve.first.spotRate));
    expect(curve.last.forwardRate1Y, greaterThan(curve.first.forwardRate1Y));
  });
}
