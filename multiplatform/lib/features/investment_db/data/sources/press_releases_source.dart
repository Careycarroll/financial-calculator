import '../../core/http/app_http_client.dart';
import '../../domain/models/company.dart';
import '../../domain/models/feed_item.dart';
import '../../domain/models/feed_source.dart';
import '../parsers/rss_atom_parser.dart';

/// Fetches official company press releases from Business Wire, PR Newswire,
/// and GlobeNewswire via Google News RSS.
class PressReleasesSource {
  PressReleasesSource(this._httpClient);

  final AppHttpClient _httpClient;

  static Uri buildUri(Company company) {
    final query =
        '(site:businesswire.com OR site:prnewswire.com OR site:globenewswire.com) '
        '("${company.name}" OR ${company.ticker})';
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
    return RssAtomParser.parse(response.body, source: FeedSource.pressReleases);
  }
}
