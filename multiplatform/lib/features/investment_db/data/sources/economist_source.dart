import '../../core/http/app_http_client.dart';
import '../../domain/models/company.dart';
import '../../domain/models/feed_item.dart';
import '../../domain/models/feed_source.dart';
import '../parsers/rss_atom_parser.dart';

/// Fetches *The Economist* articles mentioning a company (via Google News RSS)
/// as well as *The Economist*'s Business & Finance macro RSS feeds.
class EconomistSource {
  EconomistSource(this._httpClient);

  final AppHttpClient _httpClient;

  static final Uri businessFeedUri = Uri.https(
    'www.economist.com',
    '/business/rss.xml',
  );

  static Uri buildCompanyUri(Company company) {
    final query = 'site:economist.com ("${company.name}" OR ${company.ticker})';
    return Uri.https('news.google.com', '/rss/search', {
      'q': query,
      'hl': 'en-US',
      'gl': 'US',
      'ceid': 'US:en',
    });
  }

  Future<List<FeedItem>> fetchCompany(Company company) async {
    final response = await _httpClient.get(
      buildCompanyUri(company),
      headers: const {
        'Accept': 'application/rss+xml, application/xml, text/xml',
      },
    );
    return RssAtomParser.parse(response.body, source: FeedSource.economist);
  }

  Future<List<FeedItem>> fetchBusinessMacro() async {
    final response = await _httpClient.get(
      businessFeedUri,
      headers: const {
        'Accept': 'application/rss+xml, application/xml, text/xml',
      },
    );
    return RssAtomParser.parse(response.body, source: FeedSource.economist);
  }
}
