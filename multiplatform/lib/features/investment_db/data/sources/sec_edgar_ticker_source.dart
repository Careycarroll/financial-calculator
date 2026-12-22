import 'dart:convert';

import '../../core/config/app_config.dart';
import '../../core/http/app_http_client.dart';
import '../../domain/models/company.dart';

/// Fetches and parses SEC EDGAR's `company_tickers.json` directory.
class SecEdgarTickerSource {
  SecEdgarTickerSource(this._httpClient);

  static final Uri _endpoint = Uri.parse(
    'https://www.sec.gov/files/company_tickers.json',
  );

  final AppHttpClient _httpClient;

  /// Downloads and parses all public company ticker mappings from SEC EDGAR.
  Future<List<Company>> fetchAll() async {
    final response = await _httpClient.get(
      _endpoint,
      headers: {
        'User-Agent': AppConfig.secUserAgent,
        'Accept': 'application/json',
      },
    );

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Unexpected SEC company_tickers.json shape');
    }

    final companies = <Company>[];
    for (final entry in decoded.values) {
      if (entry is Map<String, dynamic>) {
        companies.add(Company.fromSecJson(entry));
      }
    }
    return companies;
  }
}
