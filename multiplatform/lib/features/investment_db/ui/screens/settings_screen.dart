import 'package:material_ui/material_ui.dart';

import '../../data/cache/cache_settings.dart';

/// Settings screen for adjusting cache retention durations and clearing cache.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.cacheSettings,
    this.onClearCache,
  });

  final CacheSettings cacheSettings;
  final Future<void> Function()? onClearCache;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: cacheSettings,
        builder: (context, _) {
          return Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.98),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text(
                    'Cache Retention',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Longer cache durations reduce network and Cloudflare Worker requests.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: Column(
                      children: [
                        ListTile(
                          title: const Text('News & SEC Filings Feed'),
                          subtitle: const Text(
                            'How long company feeds stay cached',
                          ),
                          trailing: DropdownButton<int>(
                            value: cacheSettings.feedCacheMinutes,
                            underline: const SizedBox.shrink(),
                            items: [
                              for (final mins
                                  in CacheSettings.feedMinuteOptions)
                                DropdownMenuItem(
                                  value: mins,
                                  child: Text(
                                    CacheSettings.formatMinutesLabel(mins),
                                  ),
                                ),
                            ],
                            onChanged: (value) {
                              if (value != null) {
                                cacheSettings.setFeedCacheMinutes(value);
                              }
                            },
                          ),
                        ),
                        const Divider(height: 1),
                        ListTile(
                          title: const Text('SEC Financial Snapshot'),
                          subtitle: const Text(
                            'XBRL metrics from 10-K/10-Q filings',
                          ),
                          trailing: DropdownButton<int>(
                            value: cacheSettings.snapshotCacheDays,
                            underline: const SizedBox.shrink(),
                            items: [
                              for (final days in CacheSettings.dayOptions)
                                DropdownMenuItem(
                                  value: days,
                                  child: Text(
                                    CacheSettings.formatDaysLabel(days),
                                  ),
                                ),
                            ],
                            onChanged: (value) {
                              if (value != null) {
                                cacheSettings.setSnapshotCacheDays(value);
                              }
                            },
                          ),
                        ),
                        const Divider(height: 1),
                        ListTile(
                          title: const Text('SEC Ticker Directory'),
                          subtitle: const Text(
                            'Company name & CIK autocomplete index',
                          ),
                          trailing: DropdownButton<int>(
                            value: cacheSettings.tickerCacheDays,
                            underline: const SizedBox.shrink(),
                            items: [
                              for (final days in CacheSettings.dayOptions)
                                DropdownMenuItem(
                                  value: days,
                                  child: Text(
                                    CacheSettings.formatDaysLabel(days),
                                  ),
                                ),
                            ],
                            onChanged: (value) {
                              if (value != null) {
                                cacheSettings.setTickerCacheDays(value);
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (onClearCache != null) ...[
                    const SizedBox(height: 20),
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        await onClearCache!();
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Cleared cached feeds and filings.',
                              ),
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Clear Cached Data'),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
