import 'dart:convert';

import '../../core/config/app_config.dart';
import '../../core/http/app_http_client.dart';
import '../../domain/models/company.dart';
import '../../domain/models/financial_snapshot.dart';

/// Fetches and extracts key US-GAAP metrics from SEC EDGAR `companyfacts` JSON.
class SecFinancialSnapshotSource {
  SecFinancialSnapshotSource(this._httpClient);

  final AppHttpClient _httpClient;

  static const Set<String> _reportForms = {'10-K', '10-Q', '10-K/A', '10-Q/A'};

  static Uri buildUri(Company company) {
    return Uri.https(
      'data.sec.gov',
      '/api/xbrl/companyfacts/CIK${company.cik10}.json',
    );
  }

  Future<FinancialSnapshot> fetch(Company company) async {
    final response = await _httpClient.get(
      buildUri(company),
      headers: const {
        'User-Agent': AppConfig.secUserAgent,
        'Accept': 'application/json',
      },
    );

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Unexpected SEC companyfacts JSON shape');
    }

    return parseCompanyFacts(decoded, ticker: company.ticker);
  }

  static FinancialSnapshot parseCompanyFacts(
    Map<String, dynamic> decoded, {
    required String ticker,
  }) {
    final facts = decoded['facts'];
    if (facts is! Map<String, dynamic>) {
      return FinancialSnapshot(ticker: ticker);
    }

    final usGaap = facts['us-gaap'];
    if (usGaap is! Map<String, dynamic>) {
      return FinancialSnapshot(ticker: ticker);
    }

    return FinancialSnapshot(
      ticker: ticker,
      revenue: _extractLatestMetric(
        usGaap,
        label: 'Revenue',
        concepts: const [
          'RevenueFromContractWithCustomerExcludingAssessedTax',
          'Revenues',
          'SalesRevenueNet',
        ],
        unit: 'USD',
      ),
      netIncome: _extractLatestMetric(
        usGaap,
        label: 'Net Income',
        concepts: const ['NetIncomeLoss', 'ProfitLoss'],
        unit: 'USD',
      ),
      epsDiluted: _extractLatestMetric(
        usGaap,
        label: 'Diluted EPS',
        concepts: const ['EarningsPerShareDiluted', 'EarningsPerShareBasic'],
        unit: 'USD/shares',
      ),
      cashAndEquivalents: _extractLatestMetric(
        usGaap,
        label: 'Cash & Equiv.',
        concepts: const [
          'CashAndCashEquivalentsAtCarryingValue',
          'CashCashEquivalentsRestrictedCashAndRestrictedCashEquivalents',
        ],
        unit: 'USD',
      ),
      totalDebt: _extractLatestMetric(
        usGaap,
        label: 'Long-Term Debt',
        concepts: const [
          'LongTermDebt',
          'LongTermDebtNoncurrent',
          'LongTermDebtAndCapitalLeaseObligations',
        ],
        unit: 'USD',
      ),
    );
  }

  static FinancialMetric? _extractLatestMetric(
    Map<String, dynamic> usGaap, {
    required String label,
    required List<String> concepts,
    required String unit,
  }) {
    FinancialMetric? best;

    for (final concept in concepts) {
      final fact = usGaap[concept];
      if (fact is! Map<String, dynamic>) continue;
      final units = fact['units'];
      if (units is! Map<String, dynamic>) continue;
      final entries = units[unit];
      if (entries is! List) continue;

      for (final raw in entries) {
        if (raw is! Map<String, dynamic>) continue;
        final form = (raw['form']?.toString() ?? '').trim().toUpperCase();
        if (!_reportForms.contains(form)) continue;

        final val = raw['val'];
        if (val is! num) continue;

        final end = (raw['end']?.toString() ?? '').trim();
        if (end.isEmpty) continue;

        if (best == null || end.compareTo(best.periodEnd) > 0) {
          best = FinancialMetric(
            label: label,
            value: val.toDouble(),
            unit: unit,
            periodEnd: end,
            form: form,
          );
        }
      }

      if (best != null) return best;
    }

    return best;
  }
}
