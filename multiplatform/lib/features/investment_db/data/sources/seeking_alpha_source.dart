import '../../core/http/app_http_client.dart';
import '../../domain/models/company.dart';
import '../../domain/models/feed_item.dart';
import '../../domain/models/feed_source.dart';
import '../parsers/rss_atom_parser.dart';

/// Fetches ticker-specific news and analysis via Seeking Alpha's combined RSS.
class SeekingAlphaSource {
  SeekingAlphaSource(this._httpClient);

  final AppHttpClient _httpClient;

  static Uri buildUri(Company company) {
    return Uri.https(
      'seekingalpha.com',
      '/api/sa/combined/${company.ticker.toUpperCase()}.xml',
    );
  }

  Future<List<FeedItem>> fetch(Company company) async {
    final response = await _httpClient.get(
      buildUri(company),
      headers: const {
        'Accept': 'application/rss+xml, application/xml, text/xml',
      },
    );
    return RssAtomParser.parse(response.body, source: FeedSource.seekingAlpha);
  }
}
