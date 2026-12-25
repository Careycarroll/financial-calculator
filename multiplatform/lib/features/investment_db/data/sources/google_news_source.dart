import '../../core/http/app_http_client.dart';
import '../../domain/models/company.dart';
import '../../domain/models/feed_item.dart';
import '../../domain/models/feed_source.dart';
import '../parsers/rss_atom_parser.dart';

/// Fetches live news headlines for a [Company] via Google News RSS.
class GoogleNewsSource {
  GoogleNewsSource(this._httpClient);

  final AppHttpClient _httpClient;

  static Uri buildUri(Company company) {
    final query = '"${company.name}" OR ${company.ticker}';
    return Uri.https('news.google.com', '/rss/search', {
      'q': query,
      'hl': 'en-US',
      'gl': 'US',
      'ceid': 'US:en',
    });
  }

  Future<List<FeedItem>> fetch(Company company) async {
    final response = await _httpClient.get(
      buildUri(company),
      headers: const {
        'Accept': 'application/rss+xml, application/xml, text/xml',
      },
    );
    return RssAtomParser.parse(response.body, source: FeedSource.googleNews);
  }
}
