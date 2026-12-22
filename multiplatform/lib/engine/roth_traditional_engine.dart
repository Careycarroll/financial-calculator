import 'dart:math' as math;

enum FilingStatus {
  single('Single'),
  marriedJoint('Married (MFJ)'),
  headOfHousehold('Head of Household');

  final String label;
  const FilingStatus(this.label);
}

class TaxEstimateResult {
  final double taxableIncome;
  final double federalMarginalPct;
  final double federalEffectivePct;
  final double totalMarginalPct;

  const TaxEstimateResult({
    required this.taxableIncome,
    required this.federalMarginalPct,
    required this.federalEffectivePct,
    required this.totalMarginalPct,
  });
}

/// Estimates 2025/2026 US federal marginal & effective tax rates from gross
/// salary, filing status, and state tax rate.
TaxEstimateResult estimateMarginalTaxRate({
  required double grossIncome,
  required FilingStatus status,
  double stateTaxPct = 5.0,
}) {
  final stdDed = switch (status) {
    FilingStatus.single => 15000.0,
    FilingStatus.marriedJoint => 30000.0,
    FilingStatus.headOfHousehold => 22500.0,
  };

  final brackets = switch (status) {
    FilingStatus.single => const [
        (11925.0, 0.10),
        (48475.0, 0.12),
        (103350.0, 0.22),
        (197300.0, 0.24),
        (250525.0, 0.32),
        (626350.0, 0.35),
        (double.infinity, 0.37),
      ],
    FilingStatus.marriedJoint => const [
        (23850.0, 0.10),
        (96950.0, 0.12),
        (206700.0, 0.22),
        (394600.0, 0.24),
        (501050.0, 0.32),
        (751600.0, 0.35),
        (double.infinity, 0.37),
      ],
    FilingStatus.headOfHousehold => const [
        (17000.0, 0.10),
        (64850.0, 0.12),
        (103350.0, 0.22),
        (197300.0, 0.24),
        (250500.0, 0.32),
        (626350.0, 0.35),
        (double.infinity, 0.37),
      ],
  };

  final taxable = math.max(0.0, grossIncome - stdDed);
  double prevCap = 0.0;
  double totalFedTax = 0.0;
  double marginal = 0.10;

  for (final (cap, rate) in brackets) {
    if (taxable <= prevCap) break;
    final slice = math.min(taxable, cap) - prevCap;
    totalFedTax += slice * rate;
    marginal = rate;
    prevCap = cap;
  }

  final fedMarginalPct = taxable <= 0 ? 0.0 : marginal * 100.0;
  final fedEffectivePct =
      grossIncome > 0 ? (totalFedTax / grossIncome) * 100.0 : 0.0;

  return TaxEstimateResult(
    taxableIncome: taxable,
    federalMarginalPct: fedMarginalPct,
    federalEffectivePct: fedEffectivePct,
    totalMarginalPct: (fedMarginalPct + stateTaxPct).clamp(0.0, 55.0),
  );
}

class TaxSensitivityRow {
  final double retirementTaxPct;
  final double rothAfterTax;
  final double tradWithSideAfterTax;
  final double diffRothMinusTrad;
  final String winner;

  const TaxSensitivityRow({
    required this.retirementTaxPct,
    required this.rothAfterTax,
    required this.tradWithSideAfterTax,
    required this.diffRothMinusTrad,
    required this.winner,
  });
}

class RothTraditionalResult {
  final List<String> years;
  final List<double> rothAfterTaxCurve;
  final List<double> tradWithSideAfterTaxCurve;
  final List<double> tradOnlyAfterTaxCurve;
  final double rothFinalAfterTax;
  final double tradWithSideFinalAfterTax;
  final double tradOnlyFinalAfterTax;
  final double annualTaxSavedToday;
  final double breakEvenRetirementTaxPct;
  final String winner;
  final double advantageDollars;
  final List<TaxSensitivityRow> sensitivityRows;

  const RothTraditionalResult({
    required this.years,
    required this.rothAfterTaxCurve,
    required this.tradWithSideAfterTaxCurve,
    required this.tradOnlyAfterTaxCurve,
    required this.rothFinalAfterTax,
    required this.tradWithSideFinalAfterTax,
    required this.tradOnlyFinalAfterTax,
    required this.annualTaxSavedToday,
    required this.breakEvenRetirementTaxPct,
    required this.winner,
    required this.advantageDollars,
    required this.sensitivityRows,
  });
}

/// Compares contributing [annualContribution] to a Roth account (post-tax)
/// vs. a Traditional pre-tax account (plus investing the upfront tax savings
/// in a taxable brokerage account when [investTaxSavings] is true).
///
/// All output curves and final values are in real (CPI-adjusted) dollars.
RothTraditionalResult computeRothVsTraditional({
  required int yearsToRetirement,
  required double annualContribution,
  required double currentMarginalTaxPct,
  required double retirementEffectiveTaxPct,
  required double expectedNominalReturnPct,
  required double inflationPct,
  double sideAccountCapGainsTaxPct = 15.0,
  bool investTaxSavings = true,
}) {
  final yrs = math.max(1, yearsToRetirement);
  final curTax = (currentMarginalTaxPct / 100.0).clamp(0.0, 0.60);
  final retTax = (retirementEffectiveTaxPct / 100.0).clamp(0.0, 0.60);
  final capGainsTax = (sideAccountCapGainsTaxPct / 100.0).clamp(0.0, 0.40);
  final nomRet = expectedNominalReturnPct / 100.0;
  final inf = inflationPct / 100.0;

  // Annual tax saved today by choosing Traditional over Roth for the same
  // contribution amount (e.g. $15k Roth costs $15k/(1-t) pre-tax, or equivalently
  // choosing Traditional saves $15k * t in current-year taxes).
  final annualTaxSaved = annualContribution * curTax;

  // Side brokerage account experiences modest annual dividend tax drag (~1.5% yield * capGainsTax)
  final sideEffectiveRet = nomRet - (0.015 * capGainsTax);

  ({
    List<double> roth,
    List<double> tradWithSide,
    List<double> tradOnly,
  }) simulateForRetTax(double rTax) {
    final rothCurve = <double>[0.0];
    final tradSideCurve = <double>[0.0];
    final tradOnlyCurve = <double>[0.0];

    double rothNom = 0.0;
    double tradNom = 0.0;
    double sideNom = 0.0;
    double sideBasis = 0.0;

    for (int y = 1; y <= yrs; y++) {
      rothNom = (rothNom + annualContribution) * (1.0 + nomRet);
      tradNom = (tradNom + annualContribution) * (1.0 + nomRet);

      if (investTaxSavings) {
        sideNom = (sideNom + annualTaxSaved) * (1.0 + sideEffectiveRet);
        sideBasis += annualTaxSaved;
      }

      final deflator = math.pow(1.0 + inf, y).toDouble();
      final rothReal = rothNom / deflator;
      final tradAfterTaxReal = (tradNom * (1.0 - rTax)) / deflator;

      final sideGain = math.max(0.0, sideNom - sideBasis);
      final sideAfterTaxReal =
          (sideNom - sideGain * capGainsTax) / deflator;

      rothCurve.add(rothReal);
      tradOnlyCurve.add(tradAfterTaxReal);
      tradSideCurve.add(
        investTaxSavings ? tradAfterTaxReal + sideAfterTaxReal : tradAfterTaxReal,
      );
    }

    return (
      roth: rothCurve,
      tradWithSide: tradSideCurve,
      tradOnly: tradOnlyCurve,
    );
  }

  final mainSim = simulateForRetTax(retTax);
  final rothFinal = mainSim.roth.last;
  final tradSideFinal = mainSim.tradWithSide.last;
  final tradOnlyFinal = mainSim.tradOnly.last;

  // Solve break-even retirement tax rate where Roth == Traditional (+ side fund)
  double breakEvenPct = currentMarginalTaxPct;
  double bestDiff = double.infinity;
  for (double r = 0.0; r <= 60.0; r += 0.25) {
    final s = simulateForRetTax(r / 100.0);
    final diff = (s.roth.last - s.tradWithSide.last).abs();
    if (diff < bestDiff) {
      bestDiff = diff;
      breakEvenPct = r;
    }
  }

  final diff = rothFinal - tradSideFinal;
  final winner = diff.abs() < 500
      ? 'Tie'
      : diff > 0
          ? 'Roth'
          : 'Traditional';

  final sensitivity = <TaxSensitivityRow>[
    for (final rate in [10.0, 12.0, 15.0, 18.0, 22.0, 24.0, 28.0, 32.0])
      () {
        final s = simulateForRetTax(rate / 100.0);
        final rVal = s.roth.last;
        final tVal = s.tradWithSide.last;
        final d = rVal - tVal;
        return TaxSensitivityRow(
          retirementTaxPct: rate,
          rothAfterTax: rVal,
          tradWithSideAfterTax: tVal,
          diffRothMinusTrad: d,
          winner: d.abs() < 500 ? 'Tie' : (d > 0 ? 'Roth' : 'Traditional'),
        );
      }(),
  ];

  return RothTraditionalResult(
    years: [for (int y = 0; y <= yrs; y++) 'Yr $y'],
    rothAfterTaxCurve: mainSim.roth,
    tradWithSideAfterTaxCurve: mainSim.tradWithSide,
    tradOnlyAfterTaxCurve: mainSim.tradOnly,
    rothFinalAfterTax: rothFinal,
    tradWithSideFinalAfterTax: tradSideFinal,
    tradOnlyFinalAfterTax: tradOnlyFinal,
    annualTaxSavedToday: annualTaxSaved,
    breakEvenRetirementTaxPct: breakEvenPct,
    winner: winner,
    advantageDollars: diff.abs(),
    sensitivityRows: sensitivity,
  );
}
