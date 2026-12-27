import 'dart:convert';
import 'package:http/http.dart' as http;

import '../../../services/diagnostics_log.dart';

class YahooTickerInfo {
  final String? longName;
  final String? sector;
  final String? industry;
  final String? marketCapFmt;
  final double? trailingPe;
  final double? forwardPe;
  final double? divYieldPct;
  final double? fiftyTwoLow;
  final double? fiftyTwoHigh;
  final double? beta;

  const YahooTickerInfo({
    this.longName,
    this.sector,
    this.industry,
    this.marketCapFmt,
    this.trailingPe,
    this.forwardPe,
    this.divYieldPct,
    this.fiftyTwoLow,
    this.fiftyTwoHigh,
    this.beta,
  });
}

class YahooInfoService {
  static String? _cookie;
  static String? _crumb;
  static final Map<String, YahooTickerInfo> _cache = {};

  static double? _rawNum(dynamic node) {
    if (node is Map && node['raw'] is num) {
      return (node['raw'] as num).toDouble();
    }
    if (node is num) return node.toDouble();
    return null;
  }

  static String? _fmt(dynamic node) {
    if (node is Map && node['fmt'] is String) {
      return node['fmt'] as String;
    }
    return null;
  }

  static Future<void> _ensureCrumb(http.Client client) async {
    if (_cookie != null && _crumb != null) return;
    final cResp = await client
        .get(
          Uri.parse('https://fc.yahoo.com'),
          headers: {'User-Agent': 'Mozilla/5.0'},
        )
        .timeout(const Duration(seconds: 10));
    final setCookie = cResp.headers['set-cookie'];
    if (setCookie != null && setCookie.isNotEmpty) {
      _cookie = setCookie.split(';').first;
    }
    final crResp = await client
        .get(
          Uri.parse('https://query1.finance.yahoo.com/v1/test/getcrumb'),
          headers: {
            'User-Agent': 'Mozilla/5.0',
            'Cookie': ?_cookie,
          },
        )
        .timeout(const Duration(seconds: 10));
    if (crResp.statusCode == 200 && crResp.body.trim().isNotEmpty) {
      _crumb = crResp.body.trim();
    }
  }

  static Future<YahooTickerInfo?> fetchInfo(String symbol) async {
    final key = symbol.trim().toUpperCase();
    if (_cache.containsKey(key)) return _cache[key];

    final client = http.Client();
    try {
      await _ensureCrumb(client);
      if (_crumb == null || _crumb!.isEmpty) return null;

      final uri = Uri.https(
        'query1.finance.yahoo.com',
        '/v10/finance/quoteSummary/${Uri.encodeComponent(key)}',
        {
          'modules': 'price,summaryDetail,defaultKeyStatistics,assetProfile',
          'crumb': _crumb!,
        },
      );
      final resp = await client
          .get(uri, headers: {
            'User-Agent': 'Mozilla/5.0',
            'Cookie': ?_cookie,
          })
          .timeout(const Duration(seconds: 12));

      if (resp.statusCode == 401 || resp.statusCode == 403) {
        _cookie = null;
        _crumb = null;
        return null;
      }
      if (resp.statusCode != 200) return null;

      final jsonMap = jsonDecode(resp.body) as Map<String, dynamic>;
      final results = (jsonMap['quoteSummary']?['result'] as List<dynamic>?);
      if (results == null || results.isEmpty) return null;
      final r = results.first as Map<String, dynamic>;

      final price = (r['price'] as Map<String, dynamic>?) ?? {};
      final detail = (r['summaryDetail'] as Map<String, dynamic>?) ?? {};
      final stats = (r['defaultKeyStatistics'] as Map<String, dynamic>?) ?? {};
      final profile = (r['assetProfile'] as Map<String, dynamic>?) ?? {};

      final divRaw = _rawNum(detail['dividendYield']) ?? _rawNum(detail['yield']);
      final info = YahooTickerInfo(
        longName: (price['longName'] ?? price['shortName']) as String?,
        sector: profile['sector'] as String?,
        industry: profile['industry'] as String?,
        marketCapFmt: _fmt(price['marketCap']) ?? _fmt(detail['totalAssets']),
        trailingPe: _rawNum(detail['trailingPE']),
        forwardPe: _rawNum(detail['forwardPE']) ?? _rawNum(stats['forwardPE']),
        divYieldPct: divRaw != null ? divRaw * 100.0 : null,
        fiftyTwoLow: _rawNum(detail['fiftyTwoWeekLow']),
        fiftyTwoHigh: _rawNum(detail['fiftyTwoWeekHigh']),
        beta: _rawNum(detail['beta']) ?? _rawNum(stats['beta3Year']),
      );
      _cache[key] = info;
      return info;
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'YahooInfo',
        'Failed to load info for $key',
        e,
        isError: false,
      );
      return null;
    } finally {
      client.close();
    }
  }
}
