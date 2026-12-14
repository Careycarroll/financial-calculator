import 'dart:math' as math;

class TvmResult {
  final double presentValue;
  final double futureValue;
  final double pvOfLumpSum;
  final double pvOfAnnuity;
  final List<String> periods;
  final List<double> balanceCurve;

  const TvmResult({
    required this.presentValue,
    required this.futureValue,
    required this.pvOfLumpSum,
    required this.pvOfAnnuity,
    required this.periods,
    required this.balanceCurve,
  });
}

class NpvIrrResult {
  final double npv;
  final double? irrPct;
  final double mirrPct;
  final double profitabilityIndex;
  final double? paybackYears;
  final List<String> rates;
  final List<double> npvProfile;

  const NpvIrrResult({
    required this.npv,
    this.irrPct,
    required this.mirrPct,
    required this.profitabilityIndex,
    this.paybackYears,
    required this.rates,
    required this.npvProfile,
  });
}

class LoanYearRow {
  final int year;
  final double principalPaid;
  final double interestPaid;
  final double endingBalance;

  const LoanYearRow({
    required this.year,
    required this.principalPaid,
    required this.interestPaid,
    required this.endingBalance,
  });
}

class LoanAmortizationResult {
  final double monthlyPayment;
  final double totalInterestStandard;
  final double totalInterestAccelerated;
  final double interestSaved;
  final int standardMonths;
  final int acceleratedMonths;
  final double refiMonthlyPayment;
  final double refiMonthlySavings;
  final double? refiBreakEvenMonths;
  final List<String> years;
  final List<double> standardBalanceCurve;
  final List<double> acceleratedBalanceCurve;
  final List<LoanYearRow> schedule;

  const LoanAmortizationResult({
    required this.monthlyPayment,
    required this.totalInterestStandard,
    required this.totalInterestAccelerated,
    required this.interestSaved,
    required this.standardMonths,
    required this.acceleratedMonths,
    required this.refiMonthlyPayment,
    required this.refiMonthlySavings,
    this.refiBreakEvenMonths,
    required this.years,
    required this.standardBalanceCurve,
    required this.acceleratedBalanceCurve,
    required this.schedule,
  });
}

TvmResult computeTvm({
  required double futureTarget,
  required double annualPayment,
  required double discountRatePct,
  required int years,
}) {
  final r = discountRatePct / 100.0;
  final pvLump = futureTarget / math.pow(1.0 + r, years);
  final pvAnn = r.abs() < 1e-8
      ? annualPayment * years
      : annualPayment * (1.0 - math.pow(1.0 + r, -years)) / r;
  final pv = pvLump + pvAnn;

  final periods = <String>[];
  final curve = <double>[];
  double bal = pv;
  for (int y = 0; y <= years; y++) {
    periods.add('Yr $y');
    curve.add(bal);
    bal = bal * (1.0 + r) - annualPayment;
  }

  return TvmResult(
    presentValue: pv,
    futureValue: futureTarget,
    pvOfLumpSum: pvLump,
    pvOfAnnuity: pvAnn,
    periods: periods,
    balanceCurve: curve,
  );
}

NpvIrrResult computeNpvIrr({
  required List<double> cashFlows,
  required double discountRatePct,
}) {
  if (cashFlows.isEmpty) {
    return const NpvIrrResult(
      npv: 0,
      mirrPct: 0,
      profitabilityIndex: 0,
      rates: [],
      npvProfile: [],
    );
  }
  final r = discountRatePct / 100.0;
  double npvAt(double rate) {
    double s = 0.0;
    for (int t = 0; t < cashFlows.length; t++) {
      s += cashFlows[t] / math.pow(1.0 + rate, t);
    }
    return s;
  }

  final npv = npvAt(r);
  final initOutlay = cashFlows.first < 0 ? -cashFlows.first : 1.0;
  final pvInflows = npv - cashFlows.first;
  final pi = initOutlay > 0 ? pvInflows / initOutlay : 0.0;

  // Payback
  double cum = 0.0;
  double? payback;
  for (int t = 0; t < cashFlows.length; t++) {
    final prev = cum;
    cum += cashFlows[t];
    if (t > 0 && cum >= 0 && payback == null) {
      final frac = cashFlows[t] > 0 ? (-prev / cashFlows[t]).clamp(0.0, 1.0) : 0.0;
      payback = (t - 1) + frac;
    }
  }

  // IRR via bisection + Newton
  double? irr;
  double lo = -0.90, hi = 2.0;
  double fLo = npvAt(lo), fHi = npvAt(hi);
  if (fLo * fHi <= 0) {
    for (int i = 0; i < 60; i++) {
      final mid = 0.5 * (lo + hi);
      final fm = npvAt(mid);
      if (fm * fLo <= 0) {
        hi = mid;
        fHi = fm;
      } else {
        lo = mid;
        fLo = fm;
      }
    }
    irr = 0.5 * (lo + hi) * 100.0;
  }

  // MIRR
  final n = math.max(1, cashFlows.length - 1);
  double fvPos = 0.0;
  double pvNeg = 0.0;
  for (int t = 0; t < cashFlows.length; t++) {
    if (cashFlows[t] >= 0) {
      fvPos += cashFlows[t] * math.pow(1.0 + r, n - t);
    } else {
      pvNeg += -cashFlows[t] / math.pow(1.0 + r, t);
    }
  }
  final mirr = (pvNeg > 0 && fvPos > 0)
      ? (math.pow(fvPos / pvNeg, 1.0 / n).toDouble() - 1.0) * 100.0
      : 0.0;

  final rates = <String>[];
  final profile = <double>[];
  for (int pct = 0; pct <= 25; pct += 2) {
    rates.add('$pct%');
    profile.add(npvAt(pct / 100.0));
  }

  return NpvIrrResult(
    npv: npv,
    irrPct: irr,
    mirrPct: mirr,
    profitabilityIndex: pi,
    paybackYears: payback,
    rates: rates,
    npvProfile: profile,
  );
}

LoanAmortizationResult computeLoanAmortization({
  required double principal,
  required double annualRatePct,
  required int termYears,
  double extraMonthly = 0.0,
  double refiRatePct = 5.0,
  double refiClosingCosts = 4000.0,
}) {
  final nMonths = math.max(1, termYears * 12);
  final rm = (annualRatePct / 100.0) / 12.0;
  final pmt = rm < 1e-8
      ? principal / nMonths
      : principal * (rm * math.pow(1.0 + rm, nMonths)) / (math.pow(1.0 + rm, nMonths) - 1.0);

  double balStd = principal;
  double balAcc = principal;
  double intStd = 0.0;
  double intAcc = 0.0;
  int accMonths = 0;

  final years = <String>['Yr 0'];
  final stdCurve = <double>[principal];
  final accCurve = <double>[principal];
  final schedule = <LoanYearRow>[];

  double yrPrin = 0.0;
  double yrInt = 0.0;

  for (int m = 1; m <= nMonths; m++) {
    if (balStd > 0) {
      final iS = balStd * rm;
      final pS = math.min(balStd, pmt - iS);
      intStd += iS;
      balStd = math.max(0.0, balStd - pS);
    }
    if (balAcc > 0) {
      accMonths = m;
      final iA = balAcc * rm;
      final pA = math.min(balAcc, pmt + extraMonthly - iA);
      intAcc += iA;
      yrInt += iA;
      yrPrin += pA;
      balAcc = math.max(0.0, balAcc - pA);
    }
    if (m % 12 == 0) {
      final yr = m ~/ 12;
      years.add('Yr $yr');
      stdCurve.add(balStd);
      accCurve.add(balAcc);
      if (yrPrin > 0 || yrInt > 0) {
        schedule.add(LoanYearRow(
          year: yr,
          principalPaid: yrPrin,
          interestPaid: yrInt,
          endingBalance: balAcc,
        ));
      }
      yrPrin = 0.0;
      yrInt = 0.0;
    }
  }

  final refiRm = (refiRatePct / 100.0) / 12.0;
  final refiPmt = refiRm < 1e-8
      ? principal / nMonths
      : principal * (refiRm * math.pow(1.0 + refiRm, nMonths)) / (math.pow(1.0 + refiRm, nMonths) - 1.0);
  final refiSavings = pmt - refiPmt;
  final breakEven = refiSavings > 1.0 ? refiClosingCosts / refiSavings : null;

  return LoanAmortizationResult(
    monthlyPayment: pmt,
    totalInterestStandard: intStd,
    totalInterestAccelerated: intAcc,
    interestSaved: math.max(0.0, intStd - intAcc),
    standardMonths: nMonths,
    acceleratedMonths: accMonths,
    refiMonthlyPayment: refiPmt,
    refiMonthlySavings: refiSavings,
    refiBreakEvenMonths: breakEven,
    years: years,
    standardBalanceCurve: stdCurve,
    acceleratedBalanceCurve: accCurve,
    schedule: schedule,
  );
}
