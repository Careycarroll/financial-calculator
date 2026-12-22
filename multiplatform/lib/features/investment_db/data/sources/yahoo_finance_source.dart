import '../../core/http/app_http_client.dart';
import '../../domain/models/company.dart';
import '../../domain/models/feed_item.dart';
import '../../domain/models/feed_source.dart';
import '../parsers/rss_atom_parser.dart';

/// Fetches ticker-specific headlines via Yahoo Finance RSS.
class YahooFinanceSource {
  YahooFinanceSource(this._httpClient);

  final AppHttpClient _httpClient;

  static Uri buildUri(Company company) {
    return Uri.https('feeds.finance.yahoo.com', '/rss/2.0/headline', {
      's': company.ticker,
      'region': 'US',
      'lang': 'en-US',
    });
  }

  Future<List<FeedItem>> fetch(Company company) async {
    final response = await _httpClient.get(
      buildUri(company),
      headers: const {
        'Accept': 'application/rss+xml, application/xml, text/xml',
      },
    );
    return RssAtomParser.parse(response.body, source: FeedSource.yahooFinance);
  }
}
