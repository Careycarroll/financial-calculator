import 'package:material_ui/material_ui.dart';

import '../../domain/models/feed_item.dart';
import '../../domain/models/feed_source.dart';
import '../../domain/models/research_tag.dart';

/// Renders a single deduplicated [FeedItem] with source badges, tags, and timestamp.
class FeedItemCard extends StatelessWidget {
  const FeedItemCard({
    super.key,
    required this.item,
    required this.isSelected,
    required this.onTap,
    required this.onOpenExternal,
  });

  final FeedItem item;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback onOpenExternal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      color: isSelected
          ? colorScheme.secondaryContainer.withValues(alpha: 0.45)
          : null,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        for (final source in item.allSources)
                          _SourceBadge(source: source),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _formatRelativeTime(item.publishedAt),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (item.url.isNotEmpty)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Open in browser',
                      icon: const Icon(Icons.open_in_new, size: 18),
                      onPressed: onOpenExternal,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                item.title,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
              if (item.summary.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  item.summary,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
              if (item.tags.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [for (final tag in item.tags) _TagPill(tag: tag)],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  static String _formatRelativeTime(DateTime publishedAt) {
    final now = DateTime.now().toUtc();
    final diff = now.difference(publishedAt.toUtc());

    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';

    final local = publishedAt.toLocal();
    final month = local.month.toString().padLeft(2, '0');
    final day = local.day.toString().padLeft(2, '0');
    return '${local.year}-$month-$day';
  }
}

class _SourceBadge extends StatelessWidget {
  const _SourceBadge({required this.source});

  final FeedSource source;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final (bg, fg) = switch (source) {
      FeedSource.secEdgar => (
        colorScheme.tertiaryContainer,
        colorScheme.onTertiaryContainer,
      ),
      FeedSource.yahooFinance => (
        colorScheme.primaryContainer,
        colorScheme.onPrimaryContainer,
      ),
      FeedSource.pressReleases => (
        colorScheme.secondaryContainer,
        colorScheme.onSecondaryContainer,
      ),
      FeedSource.seekingAlpha => (
        colorScheme.primaryContainer.withValues(alpha: 0.7),
        colorScheme.onPrimaryContainer,
      ),
      FeedSource.economist => (
        colorScheme.errorContainer,
        colorScheme.onErrorContainer,
      ),
      FeedSource.googleNews => (
        colorScheme.surfaceContainerHighest,
        colorScheme.onSurfaceVariant,
      ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        source.label,
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: fg, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _TagPill extends StatelessWidget {
  const _TagPill({required this.tag});

  final ResearchTag tag;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Text(
        tag.label,
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: colorScheme.onSurfaceVariant),
      ),
    );
  }
}
