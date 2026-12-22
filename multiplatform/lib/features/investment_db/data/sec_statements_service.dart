import 'dart:convert';
import 'package:http/http.dart' as http;

class StatementRow {
  final String label;
  final Map<String, double> valuesByYear; // '2025' -> value
  final bool isBold;

  const StatementRow({
    required this.label,
    required this.valuesByYear,
    this.isBold = false,
  });
}

class FinancialStatements {
  final List<String> years; // newest first or oldest first
  final List<StatementRow> income;
  final List<StatementRow> balance;
  final List<StatementRow> cashFlow;

  const FinancialStatements({
    required this.years,
    required this.income,
    required this.balance,
    required this.cashFlow,
  });
}

class SecStatementsService {
  static final Map<String, FinancialStatements> _cache = {};

  static Future<FinancialStatements> fetch(String cik10) async {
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
    final usGaap = ((jsonMap['facts'] as Map<String, dynamic>?)?['us-gaap'] as Map<String, dynamic>?) ?? {};

    Map<String, double> extractByYear(List<String> tags) {
      final byYear = <String, double>{};
      for (final tag in tags) {
        final node = usGaap[tag] as Map<String, dynamic>?;
        final units = (node?['units'] as Map<String, dynamic>?)?['USD'] as List<dynamic>?;
        if (units == null || units.isEmpty) continue;
        for (final item in units) {
          final m = item as Map<String, dynamic>;
          final form = (m['form'] as String?) ?? '';
          if (form != '10-K' && form != '10-K/A') continue;
          final end = (m['end'] as String?) ?? '';
          final val = (m['val'] as num?)?.toDouble();
          if (end.length < 4 || val == null) continue;
          final yr = end.substring(0, 4);
          byYear[yr] = val;
        }
        if (byYear.isNotEmpty) break;
      }
      return byYear;
    }

    StatementRow row(String label, List<String> tags, {bool bold = false}) =>
        StatementRow(label: label, valuesByYear: extractByYear(tags), isBold: bold);

    final income = [
      row('Revenue', ['RevenueFromContractWithCustomerExcludingAssessedTax', 'Revenues', 'SalesRevenueNet'], bold: true),
      row('Cost of Revenue', ['CostOfRevenue', 'CostOfGoodsAndServicesSold']),
      row('Gross Profit', ['GrossProfit'], bold: true),
      row('R&D Expense', ['ResearchAndDevelopmentExpense']),
      row('SG&A Expense', ['SellingGeneralAndAdministrativeExpense']),
      row('Operating Income', ['OperatingIncomeLoss'], bold: true),
      row('Interest Expense', ['InterestExpense']),
      row('Income Tax', ['IncomeTaxExpenseBenefit']),
      row('Net Income', ['NetIncomeLoss'], bold: true),
    ].where((r) => r.valuesByYear.isNotEmpty).toList();

    final balance = [
      row('Cash & Equivalents', ['CashAndCashEquivalentsAtCarryingValue', 'CashCashEquivalentsAndShortTermInvestments'], bold: true),
      row('Short-Term Investments', ['MarketableSecuritiesCurrent', 'ShortTermInvestments', 'AvailableForSaleSecuritiesDebtSecuritiesCurrent']),
      row('Accounts Receivable', ['AccountsReceivableNetCurrent']),
      row('Inventory', ['InventoryNet']),
      row('Current Assets', ['AssetsCurrent'], bold: true),
      row('Property, Plant & Equip.', ['PropertyPlantAndEquipmentNet']),
      row('Goodwill', ['Goodwill']),
      row('Total Assets', ['Assets'], bold: true),
      row('Accounts Payable', ['AccountsPayableCurrent']),
      row('Short-Term / Current Debt', ['LongTermDebtCurrent', 'ShortTermBorrowings', 'DebtCurrent', 'CommercialPaper']),
      row('Deferred Revenue', ['ContractWithCustomerLiabilityCurrent', 'DeferredRevenueCurrent']),
      row('Current Liabilities', ['LiabilitiesCurrent'], bold: true),
      row('Long-Term Debt', ['LongTermDebt', 'LongTermDebtNoncurrent']),
      row('Total Liabilities', ['Liabilities'], bold: true),
      row('Retained Earnings', ['RetainedEarningsAccumulatedDeficit']),
      row('Stockholders Equity', ['StockholdersEquity', 'StockholdersEquityIncludingPortionAttributableToNoncontrollingInterest'], bold: true),
    ].where((r) => r.valuesByYear.isNotEmpty).toList();

    final cashFlow = [
      row('Operating Cash Flow', ['NetCashProvidedByUsedInOperatingActivities'], bold: true),
      row('Depreciation & Amort.', ['DepreciationDepletionAndAmortization', 'DepreciationAndAmortization']),
      row('Stock-Based Comp', ['ShareBasedCompensation']),
      row('CapEx', ['PaymentsToAcquirePropertyPlantAndEquipment']),
      row('Investing Cash Flow', ['NetCashProvidedByUsedInInvestingActivities'], bold: true),
      row('Share Buybacks', ['PaymentsForRepurchaseOfCommonStock']),
      row('Dividends Paid', ['PaymentsOfDividendsCommonStock', 'PaymentsOfDividends']),
      row('Debt Issued', ['ProceedsFromIssuanceOfLongTermDebt']),
      row('Debt Repaid', ['RepaymentsOfLongTermDebt']),
      row('Financing Cash Flow', ['NetCashProvidedByUsedInFinancingActivities'], bold: true),
    ].where((r) => r.valuesByYear.isNotEmpty).toList();

    final yearSet = <String>{};
    for (final r in [...income, ...balance, ...cashFlow]) {
      yearSet.addAll(r.valuesByYear.keys);
    }
    final allYears = yearSet.toList()..sort();
    final latestYears = allYears.length > 5 ? allYears.sublist(allYears.length - 5) : allYears;

    final result = FinancialStatements(
      years: latestYears,
      income: income,
      balance: balance,
      cashFlow: cashFlow,
    );
    _cache[normalized] = result;
    return result;
  }
}
