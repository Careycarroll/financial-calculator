import 'dart:math' as math;

/// Flat-rate tax profile covering federal ordinary, federal LTCG/qualified
/// dividends, state tax, and optional 3.8% NIIT (#235 Phase 1).
class TaxProfile {
  final double fedOrdinaryPct;
  final double fedLtcgPct;
  final double stateTaxPct;
  final double retirementOrdinaryPct;
  final bool includeNiit;

  const TaxProfile({
    this.fedOrdinaryPct = 24.0,
    this.fedLtcgPct = 15.0,
    this.stateTaxPct = 5.0,
    this.retirementOrdinaryPct = 15.0,
    this.includeNiit = false,
  });

  double get niitPct => includeNiit ? 3.8 : 0.0;

  /// Effective combined rate applied to ordinary income (interest, REITs, STCG).
  double get effectiveOrdinaryRate =>
      ((fedOrdinaryPct + stateTaxPct + niitPct).clamp(0.0, 65.0)) / 100.0;

  /// Effective combined rate applied to qualified dividends & LTCG.
  double get effectiveLtcgRate =>
      ((fedLtcgPct + stateTaxPct + niitPct).clamp(0.0, 65.0)) / 100.0;

  /// Effective ordinary rate paid on Traditional IRA/401(k) withdrawals in retirement.
  double get effectiveRetirementRate =>
      ((retirementOrdinaryPct + stateTaxPct).clamp(0.0, 65.0)) / 100.0;
}

/// Asset class candidate to place across Roth, Traditional, and Taxable buckets.
class AssetLocationCandidate {
  final String id;
  final String label;
  final double targetDollars;
  final double expectedReturnPct;
  final double dividendYieldPct;
  final double turnoverPct;
  final bool isQualifiedDividend;
  final bool isTaxExemptMuni;

  const AssetLocationCandidate({
    required this.id,
    required this.label,
    required this.targetDollars,
    required this.expectedReturnPct,
    required this.dividendYieldPct,
    this.turnoverPct = 5.0,
    this.isQualifiedDividend = true,
    this.isTaxExemptMuni = false,
  });

  /// Annual taxable yield + turnover drag as a decimal return reduction.
  double annualTaxDrag(TaxProfile tax) {
    if (isTaxExemptMuni) return 0.0;
    final yieldRate = dividendYieldPct / 100.0;
    final yieldTaxRate =
        isQualifiedDividend ? tax.effectiveLtcgRate : tax.effectiveOrdinaryRate;
    final incomeDrag = yieldRate * yieldTaxRate;

    final priceAppreciation =
        math.max(0.0, (expectedReturnPct - dividendYieldPct) / 100.0);
    final turnoverDrag =
        priceAppreciation * (turnoverPct / 100.0) * tax.effectiveLtcgRate;
    return incomeDrag + turnoverDrag;
  }

  /// Annual tax drag expressed in basis points (bps).
  double annualTaxDragBps(TaxProfile tax) => annualTaxDrag(tax) * 10000.0;

  /// Computes after-tax terminal value of `$1` held for [years] in Roth.
  double rothMultiplier(int years) {
    final r = expectedReturnPct / 100.0;
    return math.pow(1.0 + r, years).toDouble();
  }

  /// Computes after-tax terminal value of `$1` held for [years] in Traditional
  /// (assumes pre-tax principal grows tax-deferred, taxed at retirement rate).
  double traditionalMultiplier(int years, TaxProfile tax) {
    final r = expectedReturnPct / 100.0;
    final gross = math.pow(1.0 + r, years).toDouble();
    return gross * (1.0 - tax.effectiveRetirementRate);
  }

  /// Computes after-tax terminal value of `$1` held for [years] in Taxable
  /// (annual yield/turnover drag plus LTCG tax on remaining unrealized gain).
  double taxableMultiplier(int years, TaxProfile tax) {
    final rNet = (expectedReturnPct / 100.0) - annualTaxDrag(tax);
    final preSale = math.pow(1.0 + rNet, years).toDouble();
    if (isTaxExemptMuni || preSale <= 1.0) return preSale;
    final unrealizedGain = preSale - 1.0;
    return preSale - (unrealizedGain * tax.effectiveLtcgRate);
  }
}

/// Bucket sizes (in dollars) across the three major account tax types.
class AccountBuckets {
  final double rothDollars;
  final double traditionalDollars;
  final double taxableDollars;

  const AccountBuckets({
    required this.rothDollars,
    required this.traditionalDollars,
    required this.taxableDollars,
  });

  double get total => rothDollars + traditionalDollars + taxableDollars;
}

/// Allocation of a single asset across Roth, Traditional, and Taxable buckets.
class AssetLocationPlacement {
  final AssetLocationCandidate asset;
  final double rothDollars;
  final double traditionalDollars;
  final double taxableDollars;
  final double annualDragBps;

  const AssetLocationPlacement({
    required this.asset,
    required this.rothDollars,
    required this.traditionalDollars,
    required this.taxableDollars,
    required this.annualDragBps,
  });

  String get primaryBucket {
    if (rothDollars >= traditionalDollars && rothDollars >= taxableDollars) {
      return 'Roth';
    }
    if (traditionalDollars >= taxableDollars) return 'Traditional';
    return 'Taxable';
  }
}

/// Full comparison returned by [AssetLocationOptimizer.optimize].
class AssetLocationReport {
  final List<AssetLocationPlacement> placements;
  final double optimalAfterTaxTotal;
  final double naiveAfterTaxTotal;
  final double dollarAdvantage;
  final double bpsPerYearAdvantage;
  final int horizonYears;

  const AssetLocationReport({
    required this.placements,
    required this.optimalAfterTaxTotal,
    required this.naiveAfterTaxTotal,
    required this.dollarAdvantage,
    required this.bpsPerYearAdvantage,
    required this.horizonYears,
  });

  /// Default textbook portfolio candidates scaled to [totalDollars].
  static List<AssetLocationCandidate> defaultCandidates(double totalDollars) {
    return [
      AssetLocationCandidate(
        id: 'growth_eq',
        label: 'US Growth Equities',
        targetDollars: totalDollars * 0.40,
        expectedReturnPct: 9.0,
        dividendYieldPct: 1.0,
        turnoverPct: 5.0,
        isQualifiedDividend: true,
      ),
      AssetLocationCandidate(
        id: 'intl_eq',
        label: 'Total Market / Intl ETF',
        targetDollars: totalDollars * 0.25,
        expectedReturnPct: 7.5,
        dividendYieldPct: 2.2,
        turnoverPct: 4.0,
        isQualifiedDividend: true,
      ),
      AssetLocationCandidate(
        id: 'taxable_bonds',
        label: 'Taxable Bonds / TIPS',
        targetDollars: totalDollars * 0.25,
        expectedReturnPct: 4.5,
        dividendYieldPct: 4.5,
        turnoverPct: 10.0,
        isQualifiedDividend: false,
      ),
      AssetLocationCandidate(
        id: 'reit',
        label: 'REITs (Ordinary Income)',
        targetDollars: totalDollars * 0.10,
        expectedReturnPct: 7.0,
        dividendYieldPct: 5.0,
        turnoverPct: 8.0,
        isQualifiedDividend: false,
      ),
    ];
  }
}

/// Pure-Dart asset location optimizer (#235 Phase 1).
abstract final class AssetLocationOptimizer {
  /// Places assets across Roth, Traditional, and Taxable buckets to maximize
  /// after-tax terminal wealth over [horizonYears], compared against a naive
  /// pro-rata split across all three buckets.
  static AssetLocationReport optimize({
    required AccountBuckets buckets,
    required List<AssetLocationCandidate> candidates,
    required TaxProfile tax,
    int horizonYears = 25,
  }) {
    final totalBuckets = buckets.total;
    final totalTarget = candidates.fold<double>(
      0.0,
      (sum, c) => sum + c.targetDollars,
    );
    if (totalBuckets <= 0 || totalTarget <= 0 || candidates.isEmpty) {
      return AssetLocationReport(
        placements: const [],
        optimalAfterTaxTotal: 0.0,
        naiveAfterTaxTotal: 0.0,
        dollarAdvantage: 0.0,
        bpsPerYearAdvantage: 0.0,
        horizonYears: horizonYears,
      );
    }

    // Normalize candidate dollars to match total bucket capacity.
    final scale = totalBuckets / totalTarget;
    final scaled = [
      for (final c in candidates)
        AssetLocationCandidate(
          id: c.id,
          label: c.label,
          targetDollars: c.targetDollars * scale,
          expectedReturnPct: c.expectedReturnPct,
          dividendYieldPct: c.dividendYieldPct,
          turnoverPct: c.turnoverPct,
          isQualifiedDividend: c.isQualifiedDividend,
          isTaxExemptMuni: c.isTaxExemptMuni,
        ),
    ];

    // 1. Naive pro-rata baseline
    final rothShare = buckets.rothDollars / totalBuckets;
    final tradShare = buckets.traditionalDollars / totalBuckets;
    final taxShare = buckets.taxableDollars / totalBuckets;
    var naiveTotal = 0.0;
    for (final c in scaled) {
      naiveTotal += c.targetDollars *
          (rothShare * c.rothMultiplier(horizonYears) +
              tradShare * c.traditionalMultiplier(horizonYears, tax) +
              taxShare * c.taxableMultiplier(horizonYears, tax));
    }

    // 2. Optimal greedy placement:
    //    - Fill Traditional first with highest ordinary-income tax drag (bonds/REITs).
    //    - Fill Roth next with highest expected growth (maximizes tax-free compounding).
    //    - Remainder goes to Taxable (tax-efficient ETFs / munis).
    var remRoth = buckets.rothDollars;
    var remTrad = buckets.traditionalDollars;
    var remTax = buckets.taxableDollars;

    final placedRoth = <String, double>{};
    final placedTrad = <String, double>{};
    final placedTax = <String, double>{};
    final remainingNeed = <String, double>{
      for (final c in scaled) c.id: c.targetDollars,
    };

    // Pass A: highest annual tax drag -> Traditional
    final byDragDesc = [...scaled]
      ..sort((a, b) => b.annualTaxDrag(tax).compareTo(a.annualTaxDrag(tax)));
    for (final c in byDragDesc) {
      if (remTrad <= 0) break;
      final need = remainingNeed[c.id] ?? 0.0;
      if (need <= 0) continue;
      final take = math.min(need, remTrad);
      placedTrad[c.id] = (placedTrad[c.id] ?? 0.0) + take;
      remainingNeed[c.id] = need - take;
      remTrad -= take;
    }

    // Pass B: highest expected return -> Roth
    final byReturnDesc = [...scaled]
      ..sort((a, b) => b.expectedReturnPct.compareTo(a.expectedReturnPct));
    for (final c in byReturnDesc) {
      if (remRoth <= 0) break;
      final need = remainingNeed[c.id] ?? 0.0;
      if (need <= 0) continue;
      final take = math.min(need, remRoth);
      placedRoth[c.id] = (placedRoth[c.id] ?? 0.0) + take;
      remainingNeed[c.id] = need - take;
      remRoth -= take;
    }

    // Pass C: everything remaining -> Taxable (then spill into any unused room)
    for (final c in scaled) {
      var need = remainingNeed[c.id] ?? 0.0;
      if (need > 0 && remTax > 0) {
        final take = math.min(need, remTax);
        placedTax[c.id] = (placedTax[c.id] ?? 0.0) + take;
        need -= take;
        remTax -= take;
      }
      if (need > 0 && remTrad > 0) {
        final take = math.min(need, remTrad);
        placedTrad[c.id] = (placedTrad[c.id] ?? 0.0) + take;
        need -= take;
        remTrad -= take;
      }
      if (need > 0 && remRoth > 0) {
        final take = math.min(need, remRoth);
        placedRoth[c.id] = (placedRoth[c.id] ?? 0.0) + take;
        remRoth -= take;
      }
    }

    var optTotal = 0.0;
    final placements = <AssetLocationPlacement>[];
    for (final c in scaled) {
      final rAmt = placedRoth[c.id] ?? 0.0;
      final tAmt = placedTrad[c.id] ?? 0.0;
      final xAmt = placedTax[c.id] ?? 0.0;
      optTotal += rAmt * c.rothMultiplier(horizonYears) +
          tAmt * c.traditionalMultiplier(horizonYears, tax) +
          xAmt * c.taxableMultiplier(horizonYears, tax);
      placements.add(
        AssetLocationPlacement(
          asset: c,
          rothDollars: rAmt,
          traditionalDollars: tAmt,
          taxableDollars: xAmt,
          annualDragBps: c.annualTaxDragBps(tax),
        ),
      );
    }

    final dollarAdv = optTotal - naiveTotal;
    final bpsAdv = (naiveTotal > 0 && horizonYears > 0)
        ? ((math.pow(optTotal / naiveTotal, 1.0 / horizonYears) - 1.0) *
            10000.0)
        : 0.0;

    return AssetLocationReport(
      placements: placements,
      optimalAfterTaxTotal: optTotal,
      naiveAfterTaxTotal: naiveTotal,
      dollarAdvantage: dollarAdv,
      bpsPerYearAdvantage: bpsAdv,
      horizonYears: horizonYears,
    );
  }
}
