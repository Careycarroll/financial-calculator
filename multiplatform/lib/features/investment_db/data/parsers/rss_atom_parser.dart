import 'package:xml/xml.dart';

import '../../core/utils/date_parser.dart';
import '../../core/utils/text_sanitizer.dart';
import '../../domain/models/feed_item.dart';
import '../../domain/models/feed_source.dart';
import '../../domain/services/tagger.dart';

/// Unified parser for RSS 2.0 (`<rss><channel><item>`) and Atom (`<feed><entry>`) feeds.
abstract final class RssAtomParser {
  /// Parses [xmlContent] into normalized [FeedItem]s for [source].
  ///
  /// Throws [XmlException] or [FormatException] when [xmlContent] is invalid.
  static List<FeedItem> parse(
    String xmlContent, {
    required FeedSource source,
    DateTime? fallbackTime,
  }) {
    final document = XmlDocument.parse(xmlContent);
    final root = document.rootElement;
    final now = (fallbackTime ?? DateTime.now()).toUtc();

    if (root.name.local == 'feed') {
      return _parseAtom(root, source: source, fallbackTime: now);
    }

    if (root.name.local == 'rss' || root.findElements('channel').isNotEmpty) {
      return _parseRss(root, source: source, fallbackTime: now);
    }

    throw FormatException('Unsupported XML root element: <${root.name.local}>');
  }

  static List<FeedItem> _parseRss(
    XmlElement root, {
    required FeedSource source,
    required DateTime fallbackTime,
  }) {
    final channel = root.findElements('channel').firstOrNull;
    final items = (channel ?? root).findElements('item');

    return items
        .map(
          (item) => _rssItemToFeedItem(
            item,
            source: source,
            fallbackTime: fallbackTime,
          ),
        )
        .whereType<FeedItem>()
        .toList(growable: false);
  }

  static FeedItem? _rssItemToFeedItem(
    XmlElement element, {
    required FeedSource source,
    required DateTime fallbackTime,
  }) {
    final rawTitle = _childText(element, 'title');
    final link = _childText(element, 'link');
    final title = TextSanitizer.stripHtml(rawTitle);
    if (title.isEmpty && link.isEmpty) return null;

    final rawSummary = _childText(element, 'description');
    final summary = TextSanitizer.stripHtml(rawSummary);
    final pubDate = DateParser.tryParse(_childText(element, 'pubDate'));
    final guid = _childText(element, 'guid');
    final canonicalUrl = TextSanitizer.normalizeUrl(link);
    final id = guid.isNotEmpty
        ? guid
        : (canonicalUrl.isNotEmpty ? canonicalUrl : '${source.name}:$title');

    return FeedItem(
      id: id,
      title: title.isNotEmpty ? title : link,
      summary: summary,
      url: link.trim(),
      publishedAt: pubDate ?? fallbackTime,
      source: source,
      tags: ResearchTagger.tag(source: source, title: title, summary: summary),
    );
  }

  static List<FeedItem> _parseAtom(
    XmlElement root, {
    required FeedSource source,
    required DateTime fallbackTime,
  }) {
    final entries = root.findElements('entry');
    return entries
        .map(
          (entry) => _atomEntryToFeedItem(
            entry,
            source: source,
            fallbackTime: fallbackTime,
          ),
        )
        .whereType<FeedItem>()
        .toList(growable: false);
  }

  static FeedItem? _atomEntryToFeedItem(
    XmlElement element, {
    required FeedSource source,
    required DateTime fallbackTime,
  }) {
    final title = TextSanitizer.stripHtml(_childText(element, 'title'));
    final link = _extractAtomLink(element);
    if (title.isEmpty && link.isEmpty) return null;

    final rawSummary = _childText(element, 'summary').isNotEmpty
        ? _childText(element, 'summary')
        : _childText(element, 'content');
    final summary = TextSanitizer.stripHtml(rawSummary);

    final rawDate = _childText(element, 'updated').isNotEmpty
        ? _childText(element, 'updated')
        : _childText(element, 'published');
    final publishedAt = DateParser.tryParse(rawDate);
    final idText = _childText(element, 'id');
    final canonicalUrl = TextSanitizer.normalizeUrl(link);
    final id = idText.isNotEmpty
        ? idText
        : (canonicalUrl.isNotEmpty ? canonicalUrl : '${source.name}:$title');

    return FeedItem(
      id: id,
      title: title.isNotEmpty ? title : link,
      summary: summary,
      url: link.trim(),
      publishedAt: publishedAt ?? fallbackTime,
      source: source,
      tags: ResearchTagger.tag(source: source, title: title, summary: summary),
    );
  }

  static String _childText(XmlElement parent, String localName) {
    for (final child in parent.childElements) {
      if (child.name.local == localName) {
        return child.innerText.trim();
      }
    }
    return '';
  }

  static String _extractAtomLink(XmlElement entry) {
    String? firstHref;
    for (final child in entry.childElements) {
      if (child.name.local != 'link') continue;
      final href = child.getAttribute('href')?.trim() ?? '';
      if (href.isEmpty) continue;
      firstHref ??= href;
      final rel = child.getAttribute('rel')?.toLowerCase();
      if (rel == null || rel == 'alternate') {
        return href;
      }
    }
    return firstHref ?? '';
  }
}
