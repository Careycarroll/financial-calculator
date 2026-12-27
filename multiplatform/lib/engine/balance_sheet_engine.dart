import 'dart:math' as math;

import 'dynamic_withdrawal_engine.dart';
import 'social_security_engine.dart';

/// Liquid investment or cash account entry inside a household balance sheet (#239).
class LiquidAccountEntry {
  final String name;
  final String accountType; // 'taxable' | 'traditional' | 'roth' | 'cash'
  final double balance;

  const LiquidAccountEntry({
    required this.name,
    this.accountType = 'taxable',
    required this.balance,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'accountType': accountType,
        'balance': balance,
      };

  factory LiquidAccountEntry.fromJson(Map<String, dynamic> m) =>
      LiquidAccountEntry(
        name: (m['name'] as String?) ?? 'Account',
        accountType: (m['accountType'] as String?) ?? 'taxable',
        balance: math.max(0.0, (m['balance'] as num?)?.toDouble() ?? 0.0),
      );
}

/// Real estate property line item (#239).
class RealEstateEntry {
  final String name;
  final double marketValue;
  final double annualNetRent;

  const RealEstateEntry({
    required this.name,
    required this.marketValue,
    this.annualNetRent = 0.0,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'marketValue': marketValue,
        'annualNetRent': annualNetRent,
      };

  factory RealEstateEntry.fromJson(Map<String, dynamic> m) => RealEstateEntry(
        name: (m['name'] as String?) ?? 'Property',
        marketValue: math.max(0.0, (m['marketValue'] as num?)?.toDouble() ?? 0.0),
        annualNetRent: (m['annualNetRent'] as num?)?.toDouble() ?? 0.0,
      );
}

/// Fixed-rate amortizing mortgage liability (#239).
class MortgageEntry {
  final String name;
  final double principalBalance;
  final double annualRatePct;
  final int remainingMonths;

  const MortgageEntry({
    required this.name,
    required this.principalBalance,
    required this.annualRatePct,
    required this.remainingMonths,
  });

  double get monthlyPayment {
    final p = math.max(0.0, principalBalance);
    final n = math.max(1, remainingMonths);
    if (p <= 0) return 0.0;
    final r = math.max(0.0, annualRatePct) / 100.0 / 12.0;
    if (r <= 1e-12) return p / n;
    final pow = math.pow(1.0 + r, n).toDouble();
    return p * (r * pow) / (pow - 1.0);
  }

  double get totalRemainingInterest {
    final totalPaid = monthlyPayment * math.max(1, remainingMonths);
    return math.max(0.0, totalPaid - math.max(0.0, principalBalance));
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'principalBalance': principalBalance,
        'annualRatePct': annualRatePct,
        'remainingMonths': remainingMonths,
      };

  factory MortgageEntry.fromJson(Map<String, dynamic> m) => MortgageEntry(
        name: (m['name'] as String?) ?? 'Mortgage',
        principalBalance:
            math.max(0.0, (m['principalBalance'] as num?)?.toDouble() ?? 0.0),
        annualRatePct:
            ((m['annualRatePct'] as num?)?.toDouble() ?? 4.5).clamp(0.0, 25.0),
        remainingMonths:
            ((m['remainingMonths'] as num?)?.toInt() ?? 300).clamp(1, 480),
      );
}

/// Non-mortgage liability (auto, student loan, margin, HELOC) (#239).
class OtherDebtEntry {
  final String name;
  final double balance;
  final double annualRatePct;
  final double monthlyPayment;

  const OtherDebtEntry({
    required this.name,
    required this.balance,
    this.annualRatePct = 6.0,
    this.monthlyPayment = 0.0,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'balance': balance,
        'annualRatePct': annualRatePct,
        'monthlyPayment': monthlyPayment,
      };

  factory OtherDebtEntry.fromJson(Map<String, dynamic> m) => OtherDebtEntry(
        name: (m['name'] as String?) ?? 'Liability',
        balance: math.max(0.0, (m['balance'] as num?)?.toDouble() ?? 0.0),
        annualRatePct:
            ((m['annualRatePct'] as num?)?.toDouble() ?? 6.0).clamp(0.0, 40.0),
        monthlyPayment:
            math.max(0.0, (m['monthlyPayment'] as num?)?.toDouble() ?? 0.0),
      );
}

/// Unvested RSU equity compensation grant (#239).
class RsuGrantEntry {
  final String label;
  final double unvestedShares;
  final double sharePrice;
  final int yearsRemaining;
  final double ordinaryTaxPct;

  const RsuGrantEntry({
    required this.label,
    required this.unvestedShares,
    required this.sharePrice,
    this.yearsRemaining = 3,
    this.ordinaryTaxPct = 32.0,
  });

  double get grossValue =>
      math.max(0.0, unvestedShares) * math.max(0.0, sharePrice);

  double get netAfterTaxValue =>
      grossValue * (1.0 - ordinaryTaxPct.clamp(0.0, 60.0) / 100.0);

  double get annualVestingGross =>
      grossValue / math.max(1, yearsRemaining);

  Map<String, dynamic> toJson() => {
        'label': label,
        'unvestedShares': unvestedShares,
        'sharePrice': sharePrice,
        'yearsRemaining': yearsRemaining,
        'ordinaryTaxPct': ordinaryTaxPct,
      };

  factory RsuGrantEntry.fromJson(Map<String, dynamic> m) => RsuGrantEntry(
        label: (m['label'] as String?) ?? 'RSU Grant',
        unvestedShares:
            math.max(0.0, (m['unvestedShares'] as num?)?.toDouble() ?? 0.0),
        sharePrice: math.max(0.0, (m['sharePrice'] as num?)?.toDouble() ?? 0.0),
        yearsRemaining:
            ((m['yearsRemaining'] as num?)?.toInt() ?? 3).clamp(1, 10),
        ordinaryTaxPct:
            ((m['ordinaryTaxPct'] as num?)?.toDouble() ?? 32.0).clamp(0.0, 60.0),
      );
}

/// Incentive Stock Option (ISO) grant with simplified AMT exposure (#239).
class IsoGrantEntry {
  final String label;
  final double shares;
  final double strikePrice;
  final double sharePrice;
  final double amtExemptionRemaining;
  final double amtRatePct;
  final double ltcgTaxPct;

  const IsoGrantEntry({
    required this.label,
    required this.shares,
    required this.strikePrice,
    required this.sharePrice,
    this.amtExemptionRemaining = 88100.0,
    this.amtRatePct = 28.0,
    this.ltcgTaxPct = 15.0,
  });

  double get bargainElement =>
      math.max(0.0, shares) * math.max(0.0, sharePrice - strikePrice);

  double get estimatedAmtTax =>
      math.max(0.0, bargainElement - math.max(0.0, amtExemptionRemaining)) *
      (amtRatePct.clamp(0.0, 40.0) / 100.0);

  double get netValueAfterAmtAndLtcg {
    final ltcgTax = bargainElement * (ltcgTaxPct.clamp(0.0, 35.0) / 100.0);
    return math.max(0.0, bargainElement - math.max(estimatedAmtTax, ltcgTax));
  }

  Map<String, dynamic> toJson() => {
        'label': label,
        'shares': shares,
        'strikePrice': strikePrice,
        'sharePrice': sharePrice,
        'amtExemptionRemaining': amtExemptionRemaining,
        'amtRatePct': amtRatePct,
        'ltcgTaxPct': ltcgTaxPct,
      };

  factory IsoGrantEntry.fromJson(Map<String, dynamic> m) => IsoGrantEntry(
        label: (m['label'] as String?) ?? 'ISO Grant',
        shares: math.max(0.0, (m['shares'] as num?)?.toDouble() ?? 0.0),
        strikePrice:
            math.max(0.0, (m['strikePrice'] as num?)?.toDouble() ?? 0.0),
        sharePrice: math.max(0.0, (m['sharePrice'] as num?)?.toDouble() ?? 0.0),
        amtExemptionRemaining: math.max(
          0.0,
          (m['amtExemptionRemaining'] as num?)?.toDouble() ?? 88100.0,
        ),
        amtRatePct:
            ((m['amtRatePct'] as num?)?.toDouble() ?? 28.0).clamp(0.0, 40.0),
        ltcgTaxPct:
            ((m['ltcgTaxPct'] as num?)?.toDouble() ?? 15.0).clamp(0.0, 35.0),
      );
}

/// Defined-benefit pension entry valued with Gompertz-Makeham survival weights (#239).
class PensionEntry {
  final String label;
  final double annualBenefitReal;
  final int startAge;
  final int currentAge;
  final double realDiscountRatePct;
  final MortalityTable mortalityTable;

  const PensionEntry({
    required this.label,
    required this.annualBenefitReal,
    this.startAge = 65,
    this.currentAge = 45,
    this.realDiscountRatePct = 2.5,
    this.mortalityTable = MortalityTable.unisex,
  });

  double get presentValue {
    final benefit = math.max(0.0, annualBenefitReal);
    if (benefit <= 0) return 0.0;
    final start = currentAge.clamp(18, 95);
    final r = realDiscountRatePct.clamp(-2.0, 12.0) / 100.0;
    double pv = 0.0;
    for (int age = start; age <= 105; age++) {
      if (age < startAge) continue;
      final t = age - start;
      final surv = survivalProbabilityToAge(
        start,
        math.min(110, age),
        table: mortalityTable == MortalityTable.jointLastSurvivor
            ? MortalityTable.unisex
            : mortalityTable,
      );
      pv += (surv * benefit) / math.pow(1.0 + r, t).toDouble();
    }
    return pv;
  }

  Map<String, dynamic> toJson() => {
        'label': label,
        'annualBenefitReal': annualBenefitReal,
        'startAge': startAge,
        'currentAge': currentAge,
        'realDiscountRatePct': realDiscountRatePct,
        'mortalityTable': mortalityTable.name,
      };

  factory PensionEntry.fromJson(Map<String, dynamic> m) => PensionEntry(
        label: (m['label'] as String?) ?? 'Pension',
        annualBenefitReal:
            math.max(0.0, (m['annualBenefitReal'] as num?)?.toDouble() ?? 0.0),
        startAge: ((m['startAge'] as num?)?.toInt() ?? 65).clamp(50, 80),
        currentAge: ((m['currentAge'] as num?)?.toInt() ?? 45).clamp(18, 95),
        realDiscountRatePct:
            ((m['realDiscountRatePct'] as num?)?.toDouble() ?? 2.5)
                .clamp(-2.0, 12.0),
        mortalityTable: switch (m['mortalityTable'] as String?) {
          'male' => MortalityTable.male,
          'female' => MortalityTable.female,
          _ => MortalityTable.unisex,
        },
      );
}

/// Human capital parameters for remaining working years (#239).
class HumanCapitalInput {
  final int currentAge;
  final int retirementAge;
  final double annualAfterTaxIncome;
  final double realEarningsGrowthPct;
  final double realDiscountRatePct;
  final double savingsRatePct;

  const HumanCapitalInput({
    this.currentAge = 40,
    this.retirementAge = 65,
    this.annualAfterTaxIncome = 140000.0,
    this.realEarningsGrowthPct = 1.0,
    this.realDiscountRatePct = 4.0,
    this.savingsRatePct = 20.0,
  });

  Map<String, dynamic> toJson() => {
        'currentAge': currentAge,
        'retirementAge': retirementAge,
        'annualAfterTaxIncome': annualAfterTaxIncome,
        'realEarningsGrowthPct': realEarningsGrowthPct,
        'realDiscountRatePct': realDiscountRatePct,
        'savingsRatePct': savingsRatePct,
      };

  factory HumanCapitalInput.fromJson(Map<String, dynamic> m) =>
      HumanCapitalInput(
        currentAge: ((m['currentAge'] as num?)?.toInt() ?? 40).clamp(18, 85),
        retirementAge:
            ((m['retirementAge'] as num?)?.toInt() ?? 65).clamp(25, 90),
        annualAfterTaxIncome: math.max(
          0.0,
          (m['annualAfterTaxIncome'] as num?)?.toDouble() ?? 0.0,
        ),
        realEarningsGrowthPct:
            ((m['realEarningsGrowthPct'] as num?)?.toDouble() ?? 1.0)
                .clamp(-5.0, 10.0),
        realDiscountRatePct:
            ((m['realDiscountRatePct'] as num?)?.toDouble() ?? 4.0)
                .clamp(0.0, 15.0),
        savingsRatePct:
            ((m['savingsRatePct'] as num?)?.toDouble() ?? 20.0).clamp(0.0, 90.0),
      );
}

/// Social Security inputs linked to the shared `social_security_engine.dart` (#300, #239).
class BalanceSheetSsInput {
  final SocialSecurityFilingMode mode;
  final int primaryAge;
  final double primaryMonthlyPia;
  final int primaryClaimAge;
  final MortalityTable primaryMortality;
  final int spouseAge;
  final double spouseMonthlyPia;
  final int spouseClaimAge;
  final MortalityTable spouseMortality;
  final double realDiscountRatePct;

  const BalanceSheetSsInput({
    this.mode = SocialSecurityFilingMode.single,
    this.primaryAge = 40,
    this.primaryMonthlyPia = 3000.0,
    this.primaryClaimAge = 67,
    this.primaryMortality = MortalityTable.unisex,
    this.spouseAge = 38,
    this.spouseMonthlyPia = 0.0,
    this.spouseClaimAge = 67,
    this.spouseMortality = MortalityTable.female,
    this.realDiscountRatePct = 2.0,
  });

  Map<String, dynamic> toJson() => {
        'mode': mode.name,
        'primaryAge': primaryAge,
        'primaryMonthlyPia': primaryMonthlyPia,
        'primaryClaimAge': primaryClaimAge,
        'primaryMortality': primaryMortality.name,
        'spouseAge': spouseAge,
        'spouseMonthlyPia': spouseMonthlyPia,
        'spouseClaimAge': spouseClaimAge,
        'spouseMortality': spouseMortality.name,
        'realDiscountRatePct': realDiscountRatePct,
      };

  factory BalanceSheetSsInput.fromJson(Map<String, dynamic> m) =>
      BalanceSheetSsInput(
        mode: m['mode'] == 'married'
            ? SocialSecurityFilingMode.married
            : SocialSecurityFilingMode.single,
        primaryAge: ((m['primaryAge'] as num?)?.toInt() ?? 40).clamp(18, 95),
        primaryMonthlyPia: math.max(
          0.0,
          (m['primaryMonthlyPia'] as num?)?.toDouble() ?? 3000.0,
        ),
        primaryClaimAge:
            ((m['primaryClaimAge'] as num?)?.toInt() ?? 67).clamp(62, 70),
        primaryMortality: switch (m['primaryMortality'] as String?) {
          'male' => MortalityTable.male,
          'female' => MortalityTable.female,
          _ => MortalityTable.unisex,
        },
        spouseAge: ((m['spouseAge'] as num?)?.toInt() ?? 38).clamp(18, 95),
        spouseMonthlyPia: math.max(
          0.0,
          (m['spouseMonthlyPia'] as num?)?.toDouble() ?? 0.0,
        ),
        spouseClaimAge:
            ((m['spouseClaimAge'] as num?)?.toInt() ?? 67).clamp(62, 70),
        spouseMortality: switch (m['spouseMortality'] as String?) {
          'male' => MortalityTable.male,
          'unisex' => MortalityTable.unisex,
          _ => MortalityTable.female,
        },
        realDiscountRatePct:
            ((m['realDiscountRatePct'] as num?)?.toDouble() ?? 2.0)
                .clamp(-2.0, 10.0),
      );
}

/// Complete household balance sheet input snapshot (#239).
class BalanceSheetInput {
  final List<LiquidAccountEntry> liquidAccounts;
  final List<RealEstateEntry> realEstate;
  final List<MortgageEntry> mortgages;
  final List<OtherDebtEntry> otherDebts;
  final List<RsuGrantEntry> rsuGrants;
  final List<IsoGrantEntry> isoGrants;
  final List<PensionEntry> pensions;
  final HumanCapitalInput humanCapital;
  final BalanceSheetSsInput socialSecurity;

  const BalanceSheetInput({
    this.liquidAccounts = const [],
    this.realEstate = const [],
    this.mortgages = const [],
    this.otherDebts = const [],
    this.rsuGrants = const [],
    this.isoGrants = const [],
    this.pensions = const [],
    this.humanCapital = const HumanCapitalInput(),
    this.socialSecurity = const BalanceSheetSsInput(),
  });

  factory BalanceSheetInput.defaults() => const BalanceSheetInput(
        liquidAccounts: [
          LiquidAccountEntry(
            name: 'Taxable Brokerage',
            accountType: 'taxable',
            balance: 180000,
          ),
          LiquidAccountEntry(
            name: '401(k) / Traditional',
            accountType: 'traditional',
            balance: 240000,
          ),
          LiquidAccountEntry(
            name: 'Roth IRA',
            accountType: 'roth',
            balance: 75000,
          ),
          LiquidAccountEntry(
            name: 'Emergency Cash',
            accountType: 'cash',
            balance: 35000,
          ),
        ],
        realEstate: [
          RealEstateEntry(name: 'Primary Residence', marketValue: 550000),
        ],
        mortgages: [
          MortgageEntry(
            name: 'Primary Mortgage',
            principalBalance: 380000,
            annualRatePct: 4.75,
            remainingMonths: 312,
          ),
        ],
        rsuGrants: [
          RsuGrantEntry(
            label: 'Unvested RSUs',
            unvestedShares: 400,
            sharePrice: 120,
            yearsRemaining: 3,
            ordinaryTaxPct: 32.0,
          ),
        ],
        isoGrants: [],
        pensions: [],
        humanCapital: HumanCapitalInput(),
        socialSecurity: BalanceSheetSsInput(
          mode: SocialSecurityFilingMode.married,
          primaryAge: 40,
          primaryMonthlyPia: 3200,
          primaryClaimAge: 67,
          primaryMortality: MortalityTable.male,
          spouseAge: 38,
          spouseMonthlyPia: 1800,
          spouseClaimAge: 67,
          spouseMortality: MortalityTable.female,
        ),
      );

  Map<String, dynamic> toJson() => {
        'liquidAccounts': [for (final a in liquidAccounts) a.toJson()],
        'realEstate': [for (final r in realEstate) r.toJson()],
        'mortgages': [for (final m in mortgages) m.toJson()],
        'otherDebts': [for (final d in otherDebts) d.toJson()],
        'rsuGrants': [for (final g in rsuGrants) g.toJson()],
        'isoGrants': [for (final g in isoGrants) g.toJson()],
        'pensions': [for (final p in pensions) p.toJson()],
        'humanCapital': humanCapital.toJson(),
        'socialSecurity': socialSecurity.toJson(),
      };

  factory BalanceSheetInput.fromJson(Map<String, dynamic> m) {
    List<T> parseList<T>(
      String key,
      T Function(Map<String, dynamic>) builder,
    ) {
      final raw = m[key];
      if (raw is! List) return const [];
      return [
        for (final item in raw)
          if (item is Map) builder(Map<String, dynamic>.from(item)),
      ];
    }

    return BalanceSheetInput(
      liquidAccounts: parseList('liquidAccounts', LiquidAccountEntry.fromJson),
      realEstate: parseList('realEstate', RealEstateEntry.fromJson),
      mortgages: parseList('mortgages', MortgageEntry.fromJson),
      otherDebts: parseList('otherDebts', OtherDebtEntry.fromJson),
      rsuGrants: parseList('rsuGrants', RsuGrantEntry.fromJson),
      isoGrants: parseList('isoGrants', IsoGrantEntry.fromJson),
      pensions: parseList('pensions', PensionEntry.fromJson),
      humanCapital: m['humanCapital'] is Map
          ? HumanCapitalInput.fromJson(
              Map<String, dynamic>.from(m['humanCapital'] as Map),
            )
          : const HumanCapitalInput(),
      socialSecurity: m['socialSecurity'] is Map
          ? BalanceSheetSsInput.fromJson(
              Map<String, dynamic>.from(m['socialSecurity'] as Map),
            )
          : const BalanceSheetSsInput(),
    );
  }
}

/// Complete holistic household balance sheet valuation output (#239).
class BalanceSheetResult {
  final double liquidAssets;
  final double realEstateValue;
  final double mortgageDebt;
  final double otherDebt;
  final double totalDebt;
  final double netRealEstateEquity;
  final double rsuGrossValue;
  final double rsuNetAfterTaxValue;
  final double isoBargainElement;
  final double isoEstimatedAmt;
  final double isoNetAfterTaxValue;
  final double pensionPv;
  final double socialSecuritySelectedPv;
  final double socialSecurityOptimalPv;
  final String socialSecurityOptimalLabel;
  final double socialSecurityTimingUpsidePv;
  final double humanCapitalEarningsPv;
  final double humanCapitalSavingsPv;
  final double liquidNetWorth;
  final double tangibleNetWorth;
  final double comprehensiveNetWorth;
  final double debtToAssetRatio;
  final double realEstateLtv;
  final double illiquidityShare;
  final double monthlyDebtService;
  final double weightedAvgDebtRatePct;
  final List<String> flags;

  const BalanceSheetResult({
    required this.liquidAssets,
    required this.realEstateValue,
    required this.mortgageDebt,
    required this.otherDebt,
    required this.totalDebt,
    required this.netRealEstateEquity,
    required this.rsuGrossValue,
    required this.rsuNetAfterTaxValue,
    required this.isoBargainElement,
    required this.isoEstimatedAmt,
    required this.isoNetAfterTaxValue,
    required this.pensionPv,
    required this.socialSecuritySelectedPv,
    required this.socialSecurityOptimalPv,
    required this.socialSecurityOptimalLabel,
    required this.socialSecurityTimingUpsidePv,
    required this.humanCapitalEarningsPv,
    required this.humanCapitalSavingsPv,
    required this.liquidNetWorth,
    required this.tangibleNetWorth,
    required this.comprehensiveNetWorth,
    required this.debtToAssetRatio,
    required this.realEstateLtv,
    required this.illiquidityShare,
    required this.monthlyDebtService,
    required this.weightedAvgDebtRatePct,
    required this.flags,
  });

  Map<String, dynamic> toJson() => {
        'liquidAssets': liquidAssets,
        'realEstateValue': realEstateValue,
        'mortgageDebt': mortgageDebt,
        'otherDebt': otherDebt,
        'totalDebt': totalDebt,
        'netRealEstateEquity': netRealEstateEquity,
        'rsuGrossValue': rsuGrossValue,
        'rsuNetAfterTaxValue': rsuNetAfterTaxValue,
        'isoBargainElement': isoBargainElement,
        'isoEstimatedAmt': isoEstimatedAmt,
        'isoNetAfterTaxValue': isoNetAfterTaxValue,
        'pensionPv': pensionPv,
        'socialSecuritySelectedPv': socialSecuritySelectedPv,
        'socialSecurityOptimalPv': socialSecurityOptimalPv,
        'socialSecurityOptimalLabel': socialSecurityOptimalLabel,
        'socialSecurityTimingUpsidePv': socialSecurityTimingUpsidePv,
        'humanCapitalEarningsPv': humanCapitalEarningsPv,
        'humanCapitalSavingsPv': humanCapitalSavingsPv,
        'liquidNetWorth': liquidNetWorth,
        'tangibleNetWorth': tangibleNetWorth,
        'comprehensiveNetWorth': comprehensiveNetWorth,
        'debtToAssetRatio': debtToAssetRatio,
        'realEstateLtv': realEstateLtv,
        'illiquidityShare': illiquidityShare,
        'monthlyDebtService': monthlyDebtService,
        'weightedAvgDebtRatePct': weightedAvgDebtRatePct,
        'flags': flags,
      };
}

/// Evaluates the holistic household balance sheet, reusing
/// `social_security_engine.dart` for all Social Security PV & claiming math.
BalanceSheetResult evaluateBalanceSheet(BalanceSheetInput input) {
  final liquid = input.liquidAccounts.fold<double>(0.0, (s, a) => s + a.balance);
  final realEstate =
      input.realEstate.fold<double>(0.0, (s, r) => s + r.marketValue);
  final mortgageDebt =
      input.mortgages.fold<double>(0.0, (s, m) => s + m.principalBalance);
  final otherDebt =
      input.otherDebts.fold<double>(0.0, (s, d) => s + d.balance);
  final totalDebt = mortgageDebt + otherDebt;
  final netReEquity = realEstate - mortgageDebt;

  final rsuGross = input.rsuGrants.fold<double>(0.0, (s, g) => s + g.grossValue);
  final rsuNet =
      input.rsuGrants.fold<double>(0.0, (s, g) => s + g.netAfterTaxValue);

  final isoSpread =
      input.isoGrants.fold<double>(0.0, (s, g) => s + g.bargainElement);
  final isoAmt =
      input.isoGrants.fold<double>(0.0, (s, g) => s + g.estimatedAmtTax);
  final isoNet =
      input.isoGrants.fold<double>(0.0, (s, g) => s + g.netValueAfterAmtAndLtcg);

  final pensionPv =
      input.pensions.fold<double>(0.0, (s, p) => s + p.presentValue);

  // Shared Social Security engine (#300 / #239).
  final ssPrimary = SocialSecurityPersonInput(
    currentAge: input.socialSecurity.primaryAge,
    monthlyPiaAtFra: input.socialSecurity.primaryMonthlyPia,
    mortalityTable: input.socialSecurity.primaryMortality,
  );
  final ssSpouse = input.socialSecurity.mode == SocialSecurityFilingMode.married
      ? SocialSecurityPersonInput(
          currentAge: input.socialSecurity.spouseAge,
          monthlyPiaAtFra: input.socialSecurity.spouseMonthlyPia,
          mortalityTable: input.socialSecurity.spouseMortality,
        )
      : null;

  final ssComparison = compareSocialSecurityStrategies(
    primary: ssPrimary,
    spouse: ssSpouse,
    realDiscountRate: input.socialSecurity.realDiscountRatePct / 100.0,
    maxAge: 100,
  );
  final ssSelected = ssComparison.schedules.firstWhere(
    (s) =>
        s.primaryClaimAge == input.socialSecurity.primaryClaimAge &&
        (ssSpouse == null ||
            s.spouseClaimAge == input.socialSecurity.spouseClaimAge),
    orElse: () => ssComparison.age67Baseline,
  );
  final ssSelectedPv = ssSelected.expectedPvLifetimeReal;
  final ssOptimalPv = ssComparison.optimalPvSchedule.expectedPvLifetimeReal;
  final ssUpside = math.max(0.0, ssOptimalPv - ssSelectedPv);

  // Human capital PV over remaining working years.
  final hc = input.humanCapital;
  final workYears = math.max(0, hc.retirementAge - hc.currentAge);
  final g = hc.realEarningsGrowthPct / 100.0;
  final d = hc.realDiscountRatePct / 100.0;
  double hcEarningsPv = 0.0;
  for (int yr = 1; yr <= workYears; yr++) {
    hcEarningsPv += hc.annualAfterTaxIncome *
        math.pow(1.0 + g, yr - 1).toDouble() /
        math.pow(1.0 + d, yr).toDouble();
  }
  final hcSavingsPv = hcEarningsPv * (hc.savingsRatePct.clamp(0.0, 90.0) / 100.0);

  // Monthly debt service & weighted-average borrowing rate.
  double monthlyDebt = 0.0;
  double rateNum = 0.0;
  for (final m in input.mortgages) {
    monthlyDebt += m.monthlyPayment;
    rateNum += m.principalBalance * m.annualRatePct;
  }
  for (final o in input.otherDebts) {
    monthlyDebt += o.monthlyPayment > 0
        ? o.monthlyPayment
        : (o.balance * (o.annualRatePct / 100.0) / 12.0);
    rateNum += o.balance * o.annualRatePct;
  }
  final avgDebtRate = totalDebt > 0 ? rateNum / totalDebt : 0.0;

  // Balance sheet tiers.
  final tangibleAssets = liquid + realEstate;
  final totalAssets = tangibleAssets +
      rsuNet +
      isoNet +
      pensionPv +
      ssSelectedPv +
      hcEarningsPv;
  final liquidNetWorth = liquid - otherDebt;
  final tangibleNetWorth = tangibleAssets - totalDebt;
  final comprehensiveNetWorth = totalAssets - totalDebt;

  final debtToAsset = totalAssets > 0 ? totalDebt / totalAssets : 0.0;
  final ltv = realEstate > 0 ? mortgageDebt / realEstate : 0.0;
  final illiquidShare = tangibleAssets > 0 ? realEstate / tangibleAssets : 0.0;

  final flags = <String>[];
  if (ltv > 0.80) {
    flags.add(
      'Real estate LTV is ${(ltv * 100).toStringAsFixed(0)}% (>80% — monitor PMI & refinance risk).',
    );
  }
  if (isoAmt > 0) {
    flags.add(
      'ISO exercise triggers ~\$${isoAmt.toStringAsFixed(0)} simplified AMT exposure.',
    );
  }
  if (illiquidShare > 0.70) {
    flags.add(
      'Real estate represents ${(illiquidShare * 100).toStringAsFixed(0)}% of tangible assets (high illiquidity).',
    );
  }
  if (ssUpside > 10000) {
    flags.add(
      'Adjusting Social Security claiming to ${ssComparison.optimalPvSchedule.strategyLabel} could add ~\$${(ssUpside / 1000).toStringAsFixed(0)}k real PV.',
    );
  }

  return BalanceSheetResult(
    liquidAssets: liquid,
    realEstateValue: realEstate,
    mortgageDebt: mortgageDebt,
    otherDebt: otherDebt,
    totalDebt: totalDebt,
    netRealEstateEquity: netReEquity,
    rsuGrossValue: rsuGross,
    rsuNetAfterTaxValue: rsuNet,
    isoBargainElement: isoSpread,
    isoEstimatedAmt: isoAmt,
    isoNetAfterTaxValue: isoNet,
    pensionPv: pensionPv,
    socialSecuritySelectedPv: ssSelectedPv,
    socialSecurityOptimalPv: ssOptimalPv,
    socialSecurityOptimalLabel: ssComparison.optimalPvSchedule.strategyLabel,
    socialSecurityTimingUpsidePv: ssUpside,
    humanCapitalEarningsPv: hcEarningsPv,
    humanCapitalSavingsPv: hcSavingsPv,
    liquidNetWorth: liquidNetWorth,
    tangibleNetWorth: tangibleNetWorth,
    comprehensiveNetWorth: comprehensiveNetWorth,
    debtToAssetRatio: debtToAsset,
    realEstateLtv: ltv,
    illiquidityShare: illiquidShare,
    monthlyDebtService: monthlyDebt,
    weightedAvgDebtRatePct: avgDebtRate,
    flags: flags,
  );
}
