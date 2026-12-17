import 'package:flutter_test/flutter_test.dart';
import 'package:financial_calculator/engine/econ_cost_engine.dart';
import 'package:financial_calculator/engine/options_stress_engine.dart';
import 'package:financial_calculator/engine/retirement_fire_engine.dart';
import 'package:financial_calculator/engine/tvm_loan_engine.dart';
import 'package:financial_calculator/engine/valuation_engine.dart';

void main() {
  test('M6.1 Retirement FIRE, projections & drawdown produce valid trajectories', () {
    final fire = computeFirePlan(
      currentAge: 30,
      retirementAge: 55,
      annualIncome: 120000,
      annualExpenses: 60000,
      currentSavings: 150000,
      monthlyContribution: 2500,
      expectedNominalReturnPct: 8.0,
      inflationPct: 2.5,
      swrPct: 4.0,
    );
    expect(fire.regularFireTarget, closeTo(1500000, 1e-2));
    expect(fire.yearsToFi, greaterThan(0));
    expect(fire.probReachFiByTargetAgePct, inInclusiveRange(0, 100));
    expect(fire.p90Curve.last, greaterThanOrEqualTo(fire.p10Curve.last));

    final proj = computeWealthProjections(
      initialPrincipal: 100000,
      monthlyContribution: 1000,
      years: 20,
      nominalReturnPct: 8.0,
      inflationPct: 2.5,
      taxDragPct: 10.0,
    );
    expect(proj.length, 21);
    expect(proj.last.nominalBalance, greaterThan(proj.last.realBalance));

    final dd = computeDrawdownEngine(
      initialBalance: 1500000,
      annualWithdrawal: 60000,
      horizonYears: 30,
      expectedRealReturnPct: 5.0,
      guardrailBandPct: 20.0,
      socialSecurityAnnual: 24000,
      socialSecurityStartYear: 5,
    );
    expect(dd.basePath.length, 31);
    expect(dd.guardrailEndingWealth, greaterThan(0));
    expect(dd.swrMatrix.length, 7);
    expect(dd.solvedMaxSwr95Pct, greaterThan(2.0));
  });

  test('M6.2 TVM, NPV/IRR & Loan amortization math matches standard identities', () {
    final tvm = computeTvm(
      futureTarget: 100000,
      annualPayment: 0,
      discountRatePct: 10.0,
      years: 1,
    );
    expect(tvm.presentValue, closeTo(90909.09, 0.5));

    final npv = computeNpvIrr(cashFlows: [-100, 60, 60], discountRatePct: 10.0);
    expect(npv.npv, closeTo(4.13, 0.1));
    expect(npv.irrPct, closeTo(13.07, 0.2));

    final loan = computeLoanAmortization(
      principal: 300000,
      annualRatePct: 6.0,
      termYears: 30,
      extraMonthly: 200,
    );
    expect(loan.monthlyPayment, closeTo(1798.65, 1.0));
    expect(loan.interestSaved, greaterThan(0));
    expect(loan.acceleratedMonths, lessThan(360));
  });

  test('M6.3 DCF Valuation & 10-K DuPont/Altman Z-Score', () {
    final dcf = computeDcfValuation(
      sharePrice: 100,
      fcfPerShare: 6,
      stage1GrowthPct: 10,
      terminalGrowthPct: 2.5,
      waccPct: 9.0,
      marginOfSafetyPct: 20,
      eps: 6.5,
      bookValuePerShare: 25,
    );
    expect(dcf.intrinsicValuePerShare, greaterThan(0));
    expect(dcf.marginOfSafetyPrice, closeTo(dcf.intrinsicValuePerShare * 0.8, 1e-4));

    final tenK = computeTenKAnalysis(
      revenue: 10000,
      netIncome: 1500,
      ebit: 2000,
      totalAssets: 10000,
      totalLiabilities: 4000,
      currentAssets: 3000,
      currentLiabilities: 1500,
      retainedEarnings: 4000,
      marketCap: 25000,
    );
    expect(tenK.dupontRoePct, closeTo(25.0, 0.1));
    expect(tenK.altmanZScore, greaterThan(2.99));
  });

  test('M6.4 Black-Scholes put-call parity & Market Stress recovery', () {
    final q = computeBlackScholes(
      spot: 100,
      strike: 100,
      daysToExpiry: 365,
      ivPct: 20,
      rfPct: 5,
    );
    // C - P = S - K*e^(-rT)
    expect(q.callPrice - q.putPrice, closeTo(100 - 100 * 0.951229, 0.05));

    final straddle = evaluateOptionStrategy(
      strategy: OptionStrategy.longStraddle,
      spot: 100,
      strike: 100,
      spreadWidth: 5,
      daysToExpiry: 45,
      ivPct: 24,
      rfPct: 4.5,
    );
    expect(straddle.breakevens.length, 2);
    expect(straddle.breakevens.first, lessThan(100));
    expect(straddle.breakevens.last, greaterThan(100));
    expect(straddle.probOfProfitPct, inInclusiveRange(10, 90));

    for (final strat in OptionStrategy.values) {
      final res = evaluateOptionStrategy(
        strategy: strat,
        spot: 100,
        strike: 100,
        spreadWidth: 5,
        daysToExpiry: 45,
        ivPct: 24,
        rfPct: 4.5,
      );
      expect(res.breakevens, isNotEmpty, reason: 'Missing breakeven for $strat');
      expect(guideForOptionStrategy(strat, 100, 100, 5).explanation, isNotEmpty);
    }

    final stress = computeMarketStress(
      portfolioValue: 100000,
      equityWeightPct: 100,
      scenario: StressScenario.gfc2008,
      annualRecoveryReturnPct: 10,
    );
    expect(stress.stressedValue, closeTo(50000, 1.0));
    expect(stress.gainNeededToRecoverPct, closeTo(100.0, 0.1));
  });

  test('M6.5 Break-Even, Supply/Demand DWL & Consumer Choice', () {
    final be = computeBreakEven(
      unitPrice: 100,
      variableCost: 60,
      fixedCosts: 40000,
      currentUnits: 1500,
    );
    expect(be.breakEvenUnits, closeTo(1000, 1e-4));
    expect(be.operatingIncome, closeTo(20000, 1e-4));

    final sd = computeSupplyDemand(
      demandIntercept: 100,
      demandSlope: 1.0,
      supplyIntercept: 20,
      supplySlope: 1.0,
      unitTax: 10,
    );
    expect(sd.eqQuantity, closeTo(40, 1e-4));
    expect(sd.deadweightLoss, greaterThan(0));

    final ct = computeConsumerChoice(
      income: 1000,
      priceX: 20,
      priceY: 25,
      alpha: 0.5,
    );
    expect(ct.optimalX, closeTo(25, 1e-4));
    expect(ct.optimalY, closeTo(20, 1e-4));
  });
}
