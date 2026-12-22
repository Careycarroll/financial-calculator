import '../models/feed_source.dart';
import '../models/research_tag.dart';

/// Assigns deterministic [ResearchTag]s based on feed source and item text.
abstract final class ResearchTagger {
  static final RegExp _earningsRegex = RegExp(
    r'\b(earnings|eps|quarter|quarterly|q[1-4]|revenue|profit|results|10-q|10-k)\b',
    caseSensitive: false,
  );
  static final RegExp _guidanceRegex = RegExp(
    r'\b(guidance|outlook|forecast|raises\s+forecast|cuts\s+forecast|full-year)\b',
    caseSensitive: false,
  );
  static final RegExp _maRegex = RegExp(
    r'\b(acquire|acquires|acquisition|merger|merges|buyout|takeover|divest|spin-off|spinoff)\b',
    caseSensitive: false,
  );
  static final RegExp _analystRegex = RegExp(
    r'\b(upgrade|upgrades|downgrade|downgrades|price\s+target|analyst|rating|overweight|underweight)\b',
    caseSensitive: false,
  );
  static final RegExp _macroRegex = RegExp(
    r'\b(fed|federal\s+reserve|inflation|gdp|tariffs|interest\s+rates|central\s+bank|economy|macro)\b',
    caseSensitive: false,
  );

  /// Computes tags for an item given its [source], [title], and optional [summary].
  static Set<ResearchTag> tag({
    required FeedSource source,
    required String title,
    String summary = '',
  }) {
    final tags = <ResearchTag>{};

    if (source == FeedSource.secEdgar) {
      tags.add(ResearchTag.secFiling);
    } else if (source == FeedSource.pressReleases) {
      tags.add(ResearchTag.pressRelease);
    } else if (source == FeedSource.economist) {
      tags.add(ResearchTag.macro);
    }

    final text = '$title $summary';
    if (_earningsRegex.hasMatch(text)) {
      tags.add(ResearchTag.earnings);
    }
    if (_guidanceRegex.hasMatch(text)) {
      tags.add(ResearchTag.guidance);
    }
    if (_maRegex.hasMatch(text)) {
      tags.add(ResearchTag.ma);
    }
    if (_analystRegex.hasMatch(text)) {
      tags.add(ResearchTag.analyst);
    }
    if (_macroRegex.hasMatch(text)) {
      tags.add(ResearchTag.macro);
    }

    if (tags.isEmpty) {
      tags.add(ResearchTag.news);
    }

    return Set.unmodifiable(tags);
  }
}
