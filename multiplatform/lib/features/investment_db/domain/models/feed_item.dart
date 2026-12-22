import 'feed_source.dart';
import 'research_tag.dart';

/// Normalized article or filing entry in a company's research feed.
class FeedItem {
  const FeedItem({
    required this.id,
    required this.title,
    required this.summary,
    required this.url,
    required this.publishedAt,
    required this.source,
    required this.tags,
    this.secondarySources = const {},
  });

  final String id;
  final String title;
  final String summary;
  final String url;
  final DateTime publishedAt;
  final FeedSource source;
  final Set<ResearchTag> tags;

  /// Additional sources that reported the same deduplicated item.
  final Set<FeedSource> secondarySources;

  Set<FeedSource> get allSources => {source, ...secondarySources};

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'summary': summary,
    'url': url,
    'publishedAt': publishedAt.toUtc().toIso8601String(),
    'source': source.name,
    'tags': tags.map((t) => t.name).toList(growable: false),
    'secondarySources': secondarySources
        .map((s) => s.name)
        .toList(growable: false),
  };

  factory FeedItem.fromJson(Map<String, dynamic> json) {
    final source = FeedSource.values.byName(json['source'] as String);
    final rawTags = json['tags'] as List<dynamic>? ?? const [];
    final rawSecondary = json['secondarySources'] as List<dynamic>? ?? const [];

    return FeedItem(
      id: json['id'] as String,
      title: json['title'] as String,
      summary: json['summary'] as String? ?? '',
      url: json['url'] as String? ?? '',
      publishedAt: DateTime.parse(json['publishedAt'] as String).toUtc(),
      source: source,
      tags: rawTags.map((t) => ResearchTag.values.byName(t as String)).toSet(),
      secondarySources: rawSecondary
          .map((s) => FeedSource.values.byName(s as String))
          .toSet(),
    );
  }

  FeedItem copyWith({
    String? id,
    String? title,
    String? summary,
    String? url,
    DateTime? publishedAt,
    FeedSource? source,
    Set<ResearchTag>? tags,
    Set<FeedSource>? secondarySources,
  }) {
    return FeedItem(
      id: id ?? this.id,
      title: title ?? this.title,
      summary: summary ?? this.summary,
      url: url ?? this.url,
      publishedAt: publishedAt ?? this.publishedAt,
      source: source ?? this.source,
      tags: tags ?? this.tags,
      secondarySources: secondarySources ?? this.secondarySources,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FeedItem &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          url == other.url &&
          source == other.source;

  @override
  int get hashCode => Object.hash(id, url, source);
}
