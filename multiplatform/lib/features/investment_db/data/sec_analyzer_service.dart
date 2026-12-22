import 'dart:convert';
import 'package:http/http.dart' as http;

class TenKHealthReport {
  final String entityName;
  final String? fiscalEnd;
  final double? revenue;
  final double? revenuePrev;
  final double? netIncome;
  final double? operatingIncome;
  final double? operatingCashFlow;
  final double? capEx;
  final double? freeCashFlow;
  final double? totalDebt;
  final double? cash;
  final double? equity;
  final double? totalAssets;
  final double? grossProfit;
  final double? interestExpense;
  final double? currentAssets;
  final double? currentLiabilities;
  final double? shares;
  final double? sharesPrev;

  final int healthScore; // 0-100
  final List<String> redFlags;
  final List<String> greenFlags;

  const TenKHealthReport({
    required this.entityName,
    this.fiscalEnd,
    this.revenue,
    this.revenuePrev,
    this.netIncome,
    this.operatingIncome,
    this.operatingCashFlow,
    this.capEx,
    this.freeCashFlow,
    this.totalDebt,
    this.cash,
    this.equity,
    this.totalAssets,
    this.grossProfit,
    this.interestExpense,
    this.currentAssets,
    this.currentLiabilities,
    this.shares,
    this.sharesPrev,
    required this.healthScore,
    required this.redFlags,
    required this.greenFlags,
  });

  double? get netMarginPct =>
      (revenue != null && revenue! > 0 && netIncome != null) ? (netIncome! / revenue!) * 100.0 : null;
  double? get grossMarginPct =>
      (revenue != null && revenue! > 0 && grossProfit != null) ? (grossProfit! / revenue!) * 100.0 : null;
  double? get opMarginPct =>
      (revenue != null && revenue! > 0 && operatingIncome != null) ? (operatingIncome! / revenue!) * 100.0 : null;
  double? get fcfMarginPct =>
      (revenue != null && revenue! > 0 && freeCashFlow != null) ? (freeCashFlow! / revenue!) * 100.0 : null;
  double? get debtToEquity =>
      (equity != null && equity! > 0 && totalDebt != null) ? totalDebt! / equity! : null;
  double? get netDebt =>
      (totalDebt != null || cash != null) ? ((totalDebt ?? 0) - (cash ?? 0)) : null;
  double? get interestCoverage =>
      (operatingIncome != null && interestExpense != null && interestExpense! > 0)
          ? operatingIncome! / interestExpense!
          : null;
  double? get currentRatio =>
      (currentLiabilities != null && currentLiabilities! > 0 && currentAssets != null)
          ? currentAssets! / currentLiabilities!
          : null;
  double? get roePct =>
      (equity != null && equity! > 0 && netIncome != null) ? (netIncome! / equity!) * 100.0 : null;
  double? get roaPct =>
      (totalAssets != null && totalAssets! > 0 && netIncome != null) ? (netIncome! / totalAssets!) * 100.0 : null;
  double? get revGrowthPct =>
      (revenue != null && revenuePrev != null && revenuePrev! > 0)
          ? ((revenue! / revenuePrev!) - 1.0) * 100.0
          : null;
  double? get dilutionPct =>
      (shares != null && sharesPrev != null && sharesPrev! > 0)
          ? ((shares! / sharesPrev!) - 1.0) * 100.0
          : null;
}

class SecAnalyzerService {
  static final Map<String, TenKHealthReport> _cache = {};

  static Future<TenKHealthReport> analyzeCik(String cik10) async {
    final normalized = cik10.padLeft(10, '0');
    final cached = _cache[normalized];
    if (cached != null) return cached;

    final uri = Uri.parse('https://data.sec.gov/api/xbrl/companyfacts/CIK$normalized.json');
    final resp = await http.get(
      uri,
      headers: {
        'User-Agent': 'InvestmentDBApp personal-research@example.com',
        'Accept': 'application/json',
      },
    ).timeout(const Duration(seconds: 25));
    if (resp.statusCode != 200) {
      throw Exception('SEC XBRL HTTP ${resp.statusCode}');
    }
    final jsonMap = jsonDecode(resp.body) as Map<String, dynamic>;
    final entityName = (jsonMap['entityName'] as String?) ?? normalized;
    final usGaap = ((jsonMap['facts'] as Map<String, dynamic>?)?['us-gaap'] as Map<String, dynamic>?) ?? {};

    List<({String end, double val})> annualValues(List<String> tags, {String unit = 'USD'}) {
      for (final tag in tags) {
        final node = usGaap[tag] as Map<String, dynamic>?;
        final units = (node?['units'] as Map<String, dynamic>?)?[unit] as List<dynamic>?;
        if (units == null || units.isEmpty) continue;
        final byEnd = <String, double>{};
        for (final item in units) {
          final m = item as Map<String, dynamic>;
          final form = (m['form'] as String?) ?? '';
          if (form != '10-K' && form != '10-K/A') continue;
          final end = (m['end'] as String?) ?? '';
          final val = (m['val'] as num?)?.toDouble();
          if (end.isEmpty || val == null) continue;
          byEnd[end] = val;
        }
        if (byEnd.isNotEmpty) {
          final keys = byEnd.keys.toList()..sort();
          return keys.map((k) => (end: k, val: byEnd[k]!)).toList();
        }
      }
      return const [];
    }

    final revList = annualValues([
      'RevenueFromContractWithCustomerExcludingAssessedTax',
      'Revenues',
      'SalesRevenueNet',
    ]);
    final niList = annualValues(['NetIncomeLoss']);
    final opList = annualValues(['OperatingIncomeLoss']);
    final ocfList = annualValues(['NetCashProvidedByUsedInOperatingActivities']);
    final capexList = annualValues(['PaymentsToAcquirePropertyPlantAndEquipment']);
    final ltDebtList = annualValues(['LongTermDebt', 'LongTermDebtNoncurrent']);
    final stDebtList = annualValues(['ShortTermBorrowings', 'DebtCurrent', 'LongTermDebtCurrent']);
    final cashList = annualValues(['CashAndCashEquivalentsAtCarryingValue', 'CashCashEquivalentsAndShortTermInvestments']);
    final eqList = annualValues(['StockholdersEquity', 'StockholdersEquityIncludingPortionAttributableToNoncontrollingInterest']);
    final assetsList = annualValues(['Assets']);
    final gpList = annualValues(['GrossProfit']);
    final intList = annualValues(['InterestExpense', 'InterestExpenseDebt']);
    final caList = annualValues(['AssetsCurrent']);
    final clList = annualValues(['LiabilitiesCurrent']);
    final shList = annualValues(['CommonStockSharesOutstanding', 'WeightedAverageNumberOfDilutedSharesOutstanding'], unit: 'shares');

    double? lastVal(List<({String end, double val})> l) => l.isNotEmpty ? l.last.val : null;
    double? prevVal(List<({String end, double val})> l) => l.length >= 2 ? l[l.length - 2].val : null;

    final rev = lastVal(revList);
    final revPrev = prevVal(revList);
    final ni = lastVal(niList);
    final op = lastVal(opList);
    final ocf = lastVal(ocfList);
    final capex = lastVal(capexList)?.abs();
    final fcf = (ocf != null && capex != null) ? (ocf - capex) : ocf;
    final ltDebt = lastVal(ltDebtList);
    final stDebt = lastVal(stDebtList);
    final debt = (ltDebt != null || stDebt != null) ? ((ltDebt ?? 0) + (stDebt ?? 0)) : null;
    final cash = lastVal(cashList);
    final eq = lastVal(eqList);
    final totalAssets = lastVal(assetsList);
    final grossProfit = lastVal(gpList);
    final interestExpense = lastVal(intList)?.abs();
    final ca = lastVal(caList);
    final cl = lastVal(clList);
    final sh = lastVal(shList);
    final shPrev = prevVal(shList);
    final fiscalEnd = revList.isNotEmpty
        ? revList.last.end
        : (niList.isNotEmpty ? niList.last.end : null);

    int score = 50;
    final redFlags = <String>[];
    final greenFlags = <String>[];

    if (fcf != null) {
      if (fcf > 0) {
        score += 15;
        greenFlags.add('Positive Free Cash Flow');
      } else {
        score -= 15;
        redFlags.add('Negative Free Cash Flow (burning cash)');
      }
    }
    if (ni != null) {
      if (ni > 0) {
        score += 10;
        greenFlags.add('Profitable (positive Net Income)');
      } else {
        score -= 10;
        redFlags.add('Net loss on latest 10-K');
      }
    }
    if (eq != null && eq > 0 && debt != null) {
      final de = debt / eq;
      if (de > 2.0) {
        score -= 15;
        redFlags.add('High leverage (Debt/Equity ${de.toStringAsFixed(2)}x)');
      } else if (de < 0.7) {
        score += 10;
        greenFlags.add('Conservative leverage (Debt/Equity ${de.toStringAsFixed(2)}x)');
      }
    } else if (eq != null && eq < 0) {
      score -= 15;
      redFlags.add('Negative stockholders\' equity');
    }
    if (ca != null && cl != null && cl > 0) {
      final cr = ca / cl;
      if (cr < 1.0) {
        score -= 10;
        redFlags.add('Weak short-term liquidity (Current Ratio ${cr.toStringAsFixed(2)}x)');
      } else if (cr >= 1.5) {
        score += 5;
        greenFlags.add('Healthy Current Ratio (${cr.toStringAsFixed(2)}x)');
      }
    }
    if (sh != null && shPrev != null && shPrev > 0) {
      final dil = ((sh / shPrev) - 1.0) * 100.0;
      if (dil > 8.0) {
        score -= 10;
        redFlags.add('Heavy share dilution (+${dil.toStringAsFixed(1)}% YoY)');
      } else if (dil < -1.0) {
        score += 5;
        greenFlags.add('Share buybacks (${dil.toStringAsFixed(1)}% YoY)');
      }
    }
    if (rev != null && revPrev != null && revPrev > 0) {
      final g = ((rev / revPrev) - 1.0) * 100.0;
      if (g > 15.0) {
        score += 10;
        greenFlags.add('Strong revenue growth (+${g.toStringAsFixed(1)}% YoY)');
      } else if (g < -5.0) {
        score -= 10;
        redFlags.add('Shrinking revenue (${g.toStringAsFixed(1)}% YoY)');
      }
    }

    final report = TenKHealthReport(
      entityName: entityName,
      fiscalEnd: fiscalEnd,
      revenue: rev,
      revenuePrev: revPrev,
      netIncome: ni,
      operatingIncome: op,
      operatingCashFlow: ocf,
      capEx: capex,
      freeCashFlow: fcf,
      totalDebt: debt,
      cash: cash,
      equity: eq,
      totalAssets: totalAssets,
      grossProfit: grossProfit,
      interestExpense: interestExpense,
      currentAssets: ca,
      currentLiabilities: cl,
      shares: sh,
      sharesPrev: shPrev,
      healthScore: score.clamp(0, 100),
      redFlags: redFlags,
      greenFlags: greenFlags,
    );
    _cache[normalized] = report;
    return report;
  }
}
