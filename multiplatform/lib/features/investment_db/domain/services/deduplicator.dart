import '../../core/utils/text_sanitizer.dart';
import '../models/feed_item.dart';
import '../models/feed_source.dart';

/// Deduplicates overlapping [FeedItem]s across multiple feed sources.
abstract final class FeedDeduplicator {
  static const double defaultTitleSimilarityThreshold = 0.78;
  static const Duration defaultWindow = Duration(hours: 48);

  static final RegExp _nonAlphanumericRegex = RegExp(r'[^a-z0-9\s]');
  static final RegExp _trailingSourceRegex = RegExp(r'\s+-\s+[^-]+$');

  static const Set<String> _stopWords = {
    'a',
    'an',
    'and',
    'as',
    'at',
    'by',
    'for',
    'from',
    'in',
    'is',
    'of',
    'on',
    'or',
    'the',
    'to',
    'with',
  };

  /// Deduplicates [items] by canonical URL and near-duplicate title within
  /// [window], returning items sorted newest-first.
  static List<FeedItem> deduplicate(
    List<FeedItem> items, {
    double titleSimilarityThreshold = defaultTitleSimilarityThreshold,
    Duration window = defaultWindow,
  }) {
    if (items.isEmpty) return const [];

    final sorted = [...items]
      ..sort((a, b) => b.publishedAt.compareTo(a.publishedAt));

    final result = <_DedupeBucket>[];

    for (final item in sorted) {
      final canonicalUrl = TextSanitizer.normalizeUrl(item.url);
      final tokens = _tokenizeTitle(item.title);

      final matchIndex = _findMatchingBucket(
        result,
        canonicalUrl: canonicalUrl,
        tokens: tokens,
        publishedAt: item.publishedAt,
        threshold: titleSimilarityThreshold,
        window: window,
      );

      if (matchIndex == -1) {
        result.add(
          _DedupeBucket(
            item: item,
            canonicalUrl: canonicalUrl,
            titleTokens: tokens,
          ),
        );
      } else {
        result[matchIndex] = result[matchIndex].merge(item);
      }
    }

    return List.unmodifiable(result.map((bucket) => bucket.item));
  }

  static int _findMatchingBucket(
    List<_DedupeBucket> buckets, {
    required String canonicalUrl,
    required Set<String> tokens,
    required DateTime publishedAt,
    required double threshold,
    required Duration window,
  }) {
    for (var i = 0; i < buckets.length; i++) {
      final bucket = buckets[i];
      if (canonicalUrl.isNotEmpty && bucket.canonicalUrl == canonicalUrl) {
        return i;
      }

      final timeDiff = bucket.item.publishedAt.difference(publishedAt).abs();
      if (timeDiff <= window &&
          _jaccardSimilarity(bucket.titleTokens, tokens) >= threshold) {
        return i;
      }
    }
    return -1;
  }

  static Set<String> _tokenizeTitle(String title) {
    // Google News titles often end with " - Publisher Name".
    final withoutPublisher = title.replaceFirst(_trailingSourceRegex, '');
    final cleaned = withoutPublisher.toLowerCase().replaceAll(
      _nonAlphanumericRegex,
      ' ',
    );

    return cleaned
        .split(RegExp(r'\s+'))
        .where((token) => token.length > 1 && !_stopWords.contains(token))
        .toSet();
  }

  static double _jaccardSimilarity(Set<String> a, Set<String> b) {
    if (a.isEmpty || b.isEmpty) return 0;
    final intersection = a.intersection(b).length;
    if (intersection == 0) return 0;
    final union = a.length + b.length - intersection;
    return intersection / union;
  }
}

class _DedupeBucket {
  const _DedupeBucket({
    required this.item,
    required this.canonicalUrl,
    required this.titleTokens,
  });

  final FeedItem item;
  final String canonicalUrl;
  final Set<String> titleTokens;

  _DedupeBucket merge(FeedItem incoming) {
    final keepIncomingSummary =
        incoming.summary.trim().length > item.summary.trim().length;
    final mergedTags = Set.unmodifiable({...item.tags, ...incoming.tags});
    final secondary = <FeedSource>{
      ...item.secondarySources,
      if (incoming.source != item.source) incoming.source,
      ...incoming.secondarySources,
    }..remove(item.source);

    return _DedupeBucket(
      item: item.copyWith(
        summary: keepIncomingSummary ? incoming.summary : item.summary,
        tags: mergedTags,
        secondarySources: Set.unmodifiable(secondary),
      ),
      canonicalUrl: canonicalUrl,
      titleTokens: titleTokens,
    );
  }
}
