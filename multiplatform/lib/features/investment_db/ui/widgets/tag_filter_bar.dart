import 'package:material_ui/material_ui.dart';

import '../../domain/models/feed_source.dart';
import '../../domain/models/research_tag.dart';

/// Horizontal filter bar for toggling [FeedSource]s and [ResearchTag]s.
class TagFilterBar extends StatelessWidget {
  const TagFilterBar({
    super.key,
    required this.selectedSources,
    required this.selectedTags,
    required this.onToggleSource,
    required this.onToggleTag,
    required this.onClearFilters,
  });

  final Set<FeedSource> selectedSources;
  final Set<ResearchTag> selectedTags;
  final ValueChanged<FeedSource> onToggleSource;
  final ValueChanged<ResearchTag> onToggleTag;
  final VoidCallback onClearFilters;

  @override
  Widget build(BuildContext context) {
    final hasFilters = selectedSources.isNotEmpty || selectedTags.isNotEmpty;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          if (hasFilters) ...[
            ActionChip(
              avatar: const Icon(Icons.close, size: 16),
              label: const Text('Clear'),
              onPressed: onClearFilters,
            ),
            const SizedBox(width: 8),
          ],
          for (final source in FeedSource.values) ...[
            FilterChip(
              label: Text(source.label),
              selected: selectedSources.contains(source),
              onSelected: (_) => onToggleSource(source),
            ),
            const SizedBox(width: 6),
          ],
          const SizedBox(height: 24, child: VerticalDivider(width: 12)),
          for (final tag in ResearchTag.values) ...[
            FilterChip(
              label: Text(tag.label),
              selected: selectedTags.contains(tag),
              onSelected: (_) => onToggleTag(tag),
            ),
            const SizedBox(width: 6),
          ],
        ],
      ),
    );
  }
}
