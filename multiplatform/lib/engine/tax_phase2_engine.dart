import 'dart:math' as math;

/// A single year in a Roth conversion ladder schedule (#235 Phase 2).
class ConversionYearRow {
  final int year;
  final double startTraditional;
  final double converted;
  final double taxPaid;
  final double endTraditional;
  final double endRoth;

  const ConversionYearRow({
    required this.year,
    required this.startTraditional,
    required this.converted,
    required this.taxPaid,
    required this.endTraditional,
    required this.endRoth,
  });
}

/// Result returned by [RothConversionPlanner.simulate].
class RothConversionReport {
  final List<ConversionYearRow> schedule;
  final double totalConverted;
  final double totalTaxWithLadder;
  final double totalTaxWithoutLadder;
  final double lifetimeTaxSaved;
  final double endingSpendableWithLadder;
  final double endingSpendableWithoutLadder;

  const RothConversionReport({
    required this.schedule,
    required this.totalConverted,
    required this.totalTaxWithLadder,
    required this.totalTaxWithoutLadder,
    required this.lifetimeTaxSaved,
    required this.endingSpendableWithLadder,
    required this.endingSpendableWithoutLadder,
  });
}

/// Pure-Dart Roth conversion ladder simulator comparing converting Traditional
/// balances at a lower gap-year tax rate vs. paying higher future RMD rates.
abstract final class RothConversionPlanner {
  static RothConversionReport simulate({
    required double startingTraditional,
    required double startingRoth,
    required double annualConversionDollars,
    required int gapYears,
    required double expectedReturnPct,
    required double conversionFedRatePct,
    required double futureRmdFedRatePct,
    required double stateTaxPct,
  }) {
    final r = expectedReturnPct / 100.0;
    final convRate =
        ((conversionFedRatePct + stateTaxPct).clamp(0.0, 65.0)) / 100.0;
    final rmdRate =
        ((futureRmdFedRatePct + stateTaxPct).clamp(0.0, 65.0)) / 100.0;

    var trad = math.max(0.0, startingTraditional);
    var roth = math.max(0.0, startingRoth);
    var totalConv = 0.0;
    var totalTaxPaid = 0.0;
    final schedule = <ConversionYearRow>[];

    for (var yr = 1; yr <= math.max(0, gapYears); yr++) {
      final startTrad = trad;
      final convert = math.min(math.max(0.0, annualConversionDollars), trad);
      final tax = convert * convRate;
      trad = (trad - convert) * (1.0 + r);
      roth = (roth + convert - tax) * (1.0 + r);
      totalConv += convert;
      totalTaxPaid += tax;
      schedule.add(
        ConversionYearRow(
          year: yr,
          startTraditional: startTrad,
          converted: convert,
          taxPaid: tax,
          endTraditional: trad,
          endRoth: roth,
        ),
      );
    }

    // Remaining Traditional balance taxed at future RMD rate at end of window.
    final remainingTradTax = trad * rmdRate;
    final totalTaxWithLadder = totalTaxPaid + remainingTradTax;
    final spendableWithLadder = (trad - remainingTradTax) + roth;

    // Baseline: zero conversions over the same gap window.
    final growthFactor = math.pow(1.0 + r, math.max(0, gapYears)).toDouble();
    final noConvTradEnd = math.max(0.0, startingTraditional) * growthFactor;
    final noConvRothEnd = math.max(0.0, startingRoth) * growthFactor;
    final totalTaxWithoutLadder = noConvTradEnd * rmdRate;
    final spendableWithoutLadder =
        (noConvTradEnd - totalTaxWithoutLadder) + noConvRothEnd;

    return RothConversionReport(
      schedule: schedule,
      totalConverted: totalConv,
      totalTaxWithLadder: totalTaxWithLadder,
      totalTaxWithoutLadder: totalTaxWithoutLadder,
      lifetimeTaxSaved: totalTaxWithoutLadder - totalTaxWithLadder,
      endingSpendableWithLadder: spendableWithLadder,
      endingSpendableWithoutLadder: spendableWithoutLadder,
    );
  }
}

/// Result returned by [TaxLossHarvestingSimulator.simulate].
class TlhSimulationReport {
  final double totalLossesHarvested;
  final double totalTaxSaved;
  final double endingCarryforward;
  final double annualizedAlphaBps;
  final String washSaleNote;

  const TlhSimulationReport({
    required this.totalLossesHarvested,
    required this.totalTaxSaved,
    required this.endingCarryforward,
    required this.annualizedAlphaBps,
    required this.washSaleNote,
  });
}

/// Pure-Dart Tax-Loss Harvesting (TLH) simulator honoring the IRS $3,000/yr
/// ordinary-income deduction cap and unlimited loss carryforward (#235 Phase 2).
abstract final class TaxLossHarvestingSimulator {
  static const double annualOrdinaryOffsetCap = 3000.0;

  static TlhSimulationReport simulate({
    required double taxableBalance,
    required double expectedReturnPct,
    required double annualHarvestPct,
    required double annualRealizedGains,
    required double fedOrdinaryPct,
    required double fedLtcgPct,
    required double stateTaxPct,
    required int horizonYears,
  }) {
    final r = expectedReturnPct / 100.0;
    final harvestRate = math.max(0.0, annualHarvestPct) / 100.0;
    final ordRate = ((fedOrdinaryPct + stateTaxPct).clamp(0.0, 65.0)) / 100.0;
    final ltcgRate = ((fedLtcgPct + stateTaxPct).clamp(0.0, 65.0)) / 100.0;

    var bal = math.max(0.0, taxableBalance);
    var carryforward = 0.0;
    var totalHarvested = 0.0;
    var totalTaxSaved = 0.0;

    for (var yr = 1; yr <= math.max(0, horizonYears); yr++) {
      final harvested = bal * harvestRate;
      totalHarvested += harvested;
      var availableLoss = carryforward + harvested;

      // 1. Offset realized capital gains dollar-for-dollar first.
      final offsetGains = math.min(availableLoss, math.max(0.0, annualRealizedGains));
      availableLoss -= offsetGains;
      totalTaxSaved += offsetGains * ltcgRate;

      // 2. Offset ordinary income up to $3,000/yr cap.
      final offsetOrd = math.min(availableLoss, annualOrdinaryOffsetCap);
      availableLoss -= offsetOrd;
      totalTaxSaved += offsetOrd * ordRate;

      // 3. Carry remaining losses forward to future tax years.
      carryforward = availableLoss;

      // Reinvest tax savings back into the taxable account.
      bal = (bal + (offsetGains * ltcgRate) + (offsetOrd * ordRate)) * (1.0 + r);
    }

    final alphaBps = (taxableBalance > 0 && horizonYears > 0)
        ? ((totalTaxSaved / taxableBalance) / horizonYears) * 10000.0
        : 0.0;

    return TlhSimulationReport(
      totalLossesHarvested: totalHarvested,
      totalTaxSaved: totalTaxSaved,
      endingCarryforward: carryforward,
      annualizedAlphaBps: alphaBps,
      washSaleNote:
          'Avoid repurchasing a substantially identical security within 30 days before or after the sale (IRS wash-sale rule).',
    );
  }
}
