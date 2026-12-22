import 'dart:convert';

import '../../core/config/app_config.dart';
import '../../core/http/app_http_client.dart';
import '../../core/utils/date_parser.dart';
import '../../domain/models/company.dart';
import '../../domain/models/feed_item.dart';
import '../../domain/models/feed_source.dart';
import '../../domain/services/tagger.dart';

/// Fetches recent Core (`8-K`, `10-Q`, `10-K`) and Insider (`Form 4`) filings
/// from SEC EDGAR's `data.sec.gov/submissions` JSON API.
class SecEdgarFeedSource {
  SecEdgarFeedSource(this._httpClient);

  final AppHttpClient _httpClient;

  static const Set<String> allowedForms = {
    '8-K',
    '8-K/A',
    '10-Q',
    '10-Q/A',
    '10-K',
    '10-K/A',
    '4',
    '4/A',
  };

  static const Map<String, String> _formLabels = {
    '8-K': '8-K — Current report',
    '8-K/A': '8-K/A — Current report (Amended)',
    '10-Q': '10-Q — Quarterly report',
    '10-Q/A': '10-Q/A — Quarterly report (Amended)',
    '10-K': '10-K — Annual report',
    '10-K/A': '10-K/A — Annual report (Amended)',
    '4': 'Form 4 — Insider ownership change',
    '4/A': 'Form 4/A — Insider ownership change (Amended)',
  };

  static Uri buildUri(Company company) {
    return Uri.https('data.sec.gov', '/submissions/CIK${company.cik10}.json');
  }

  Future<List<FeedItem>> fetch(
    Company company, {
    int maxItems = 40,
    int maxForm4Items = 15,
  }) async {
    final response = await _httpClient.get(
      buildUri(company),
      headers: const {
        'User-Agent': AppConfig.secUserAgent,
        'Accept': 'application/json',
      },
    );

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Unexpected SEC submissions JSON shape');
    }

    final filings = decoded['filings'];
    if (filings is! Map<String, dynamic>) return const [];

    final recent = filings['recent'];
    if (recent is! Map<String, dynamic>) return const [];

    return parseRecentFilings(
      recent,
      cik: company.cik,
      maxItems: maxItems,
      maxForm4Items: maxForm4Items,
    );
  }

  /// Parses `filings.recent` columnar arrays into filtered [FeedItem]s.
  static List<FeedItem> parseRecentFilings(
    Map<String, dynamic> recent, {
    required int cik,
    int maxItems = 40,
    int maxForm4Items = 15,
  }) {
    final forms = _stringList(recent['form']);
    final accessionNumbers = _stringList(recent['accessionNumber']);
    final filingDates = _stringList(recent['filingDate']);
    final acceptanceDates = _stringList(recent['acceptanceDateTime']);
    final primaryDocs = _stringList(recent['primaryDocument']);
    final primaryDescs = _stringList(recent['primaryDocDescription']);
    final reportItems = recent['items'] as List<dynamic>? ?? const [];

    final count = forms.length;
    final results = <FeedItem>[];
    var form4Count = 0;

    for (var i = 0; i < count && results.length < maxItems; i++) {
      final form = forms[i].trim().toUpperCase();
      if (!allowedForms.contains(form)) continue;

      final isForm4 = form == '4' || form == '4/A';
      if (isForm4) {
        if (form4Count >= maxForm4Items) continue;
        form4Count++;
      }

      final accession = i < accessionNumbers.length ? accessionNumbers[i] : '';
      final primaryDoc = i < primaryDocs.length ? primaryDocs[i] : '';
      final filingDate = i < filingDates.length ? filingDates[i] : '';
      final acceptance = i < acceptanceDates.length ? acceptanceDates[i] : '';
      final desc = i < primaryDescs.length ? primaryDescs[i].trim() : '';
      final itemsRaw = i < reportItems.length ? reportItems[i] : null;

      final publishedAt =
          DateParser.tryParse(acceptance) ??
          DateParser.tryParse(filingDate) ??
          DateTime.now().toUtc();

      final url = _buildDocumentUrl(
        cik: cik,
        accessionNumber: accession,
        primaryDocument: primaryDoc,
      );

      final baseTitle = _formLabels[form] ?? 'Form $form';
      final itemCodes = _formatItemCodes(itemsRaw);
      final title = itemCodes.isNotEmpty
          ? '$baseTitle (Items $itemCodes)'
          : baseTitle;

      final summaryParts = <String>[
        if (filingDate.isNotEmpty) 'Filed $filingDate',
        if (desc.isNotEmpty && desc.toUpperCase() != form) desc,
      ];
      final summary = summaryParts.join(' • ');

      results.add(
        FeedItem(
          id: accession.isNotEmpty ? 'sec:$accession' : 'sec:$form:$i',
          title: title,
          summary: summary,
          url: url,
          publishedAt: publishedAt,
          source: FeedSource.secEdgar,
          tags: ResearchTagger.tag(
            source: FeedSource.secEdgar,
            title: title,
            summary: summary,
          ),
        ),
      );
    }

    return results;
  }

  static String _buildDocumentUrl({
    required int cik,
    required String accessionNumber,
    required String primaryDocument,
  }) {
    final accNoDash = accessionNumber.replaceAll('-', '').trim();
    if (accNoDash.isEmpty) return '';
    final doc = primaryDocument.trim();
    if (doc.isEmpty) {
      return 'https://www.sec.gov/Archives/edgar/data/$cik/$accNoDash/';
    }
    return 'https://www.sec.gov/Archives/edgar/data/$cik/$accNoDash/$doc';
  }

  static String _formatItemCodes(dynamic raw) {
    if (raw is List) {
      return raw
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .join(', ');
    }
    if (raw is String) return raw.trim();
    return '';
  }

  static List<String> _stringList(dynamic raw) {
    if (raw is! List) return const [];
    return raw.map((e) => e?.toString() ?? '').toList(growable: false);
  }
}
