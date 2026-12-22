import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/cache/cache_settings.dart';
import '../../data/sources/bundled_tickers.dart';
import '../../domain/models/company.dart';
import '../../domain/models/feed_item.dart';
import '../../domain/models/feed_source.dart';
import '../../domain/models/research_tag.dart';
import '../../state/research_controller.dart';
import '../widgets/company_header_card.dart';
import '../widgets/company_search_bar.dart';
import '../widgets/feed_item_card.dart';
import '../widgets/financial_snapshot_card.dart';
import '../widgets/financial_statements_view.dart';
import '../widgets/tag_filter_bar.dart';
import 'settings_screen.dart';
import 'ten_k_analyzer_screen.dart';

/// Adaptive Material 3 home screen for company search and live research feeds.
class ResearchHomeScreen extends StatefulWidget {
  const ResearchHomeScreen({
    super.key,
    required this.controller,
    this.cacheSettings,
    this.onClearCache,
    this.onOpenUrl,
    this.searchOpenNotifier,
  });

  final ResearchController controller;
  final CacheSettings? cacheSettings;
  final Future<void> Function()? onClearCache;
  final Future<bool> Function(Uri uri)? onOpenUrl;
  final ValueNotifier<bool>? searchOpenNotifier;

  static const double _wideBreakpoint = 720;

  @override
  State<ResearchHomeScreen> createState() => _ResearchHomeScreenState();
}

class _ResearchHomeScreenState extends State<ResearchHomeScreen> {
  String _leftTab = 'news'; // 'news' | 'income' | 'balance' | 'cashflow'

  ResearchController get controller => widget.controller;
  CacheSettings? get cacheSettings => widget.cacheSettings;
  Future<void> Function()? get onClearCache => widget.onClearCache;
  Future<bool> Function(Uri uri)? get onOpenUrl => widget.onOpenUrl;
  static const double _wideBreakpoint = ResearchHomeScreen._wideBreakpoint;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.searchOpenNotifier != null
          ? Listenable.merge([controller, widget.searchOpenNotifier!])
          : controller,
      builder: (context, _) {
        final company = controller.selectedCompany;

        return Scaffold(
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= _wideBreakpoint;
                final showSearch = company == null ||
                    (widget.searchOpenNotifier?.value ?? false);

                return Column(
                  children: [
                    if (showSearch)
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: (constraints.maxHeight * 0.75).clamp(72.0, 380.0),
                        ),
                        child: SingleChildScrollView(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                            child: Center(
                              child: ConstrainedBox(
                                constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.95),
                                child: CompanySearchBar(
                                  query: controller.query,
                                  suggestions: controller.searchResults,
                                  isSearching: controller.isSearching,
                                  onQueryChanged: controller.updateQuery,
                                  onSubmitted: (v) {
                                    widget.searchOpenNotifier?.value = false;
                                    controller.submitQuery(v);
                                  },
                                  onSuggestionSelected: (c) {
                                    widget.searchOpenNotifier?.value = false;
                                    controller.selectCompany(c);
                                  },
                                  onCleared: () => controller.updateQuery(''),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (controller.generalError != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 4,
                        ),
                        child: _ErrorBanner(
                          message: controller.generalError!,
                          isCors: false,
                        ),
                      ),
                    Expanded(
                      child: company == null
                          ? _EmptySearchState(
                              onSelectCompany: controller.selectCompany,
                            )
                          : _buildCompanyWorkspace(
                              context,
                              company: company,
                              isWide: isWide,
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }

  Widget _buildCompanyWorkspace(
    BuildContext context, {
    required Company company,
    required bool isWide,
  }) {
    final items = controller.filteredItems;
    final selectedItem = controller.selectedItem;

    final feedPane = Column(
      children: [
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final t in [
                  ('news', 'News'),
                  ('balance', 'Balance Sheet'),
                  ('income', 'P&L'),
                  ('cashflow', 'Cash Flow'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(t.$2, style: const TextStyle(fontSize: 12)),
                      selected: _leftTab == t.$1,
                      onSelected: (_) => setState(() => _leftTab = t.$1),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (_leftTab != 'news')
          Expanded(
            child: FinancialStatementsView(
              cik10: company.cik10,
              statementType: _leftTab,
            ),
          )
        else ...[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TagFilterBar(
            selectedSources: controller.selectedSources,
            selectedTags: controller.selectedTags,
            onToggleSource: controller.toggleSource,
            onToggleTag: controller.toggleTag,
            onClearFilters: controller.clearFilters,
          ),
        ),
        if (controller.sourceErrors.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: _ErrorBanner(
              message: _formatSourceErrors(),
              isCors: controller.hasCorsError,
            ),
          ),
        const SizedBox(height: 8),
        Expanded(
          child: _buildFeedBody(
            context,
            items: items,
            isWide: isWide,
            selectedItem: selectedItem,
          ),
        ),
        ],
      ],
    );

    if (!isWide) {
      return feedPane;
    }

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.95),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 3, child: feedPane),
            const VerticalDivider(width: 1),
            Expanded(
              flex: 2,
              child: _DetailPane(
                item: selectedItem,
                ticker: company.ticker,
                cik10: company.cik10,
                onBackToHealth: () => controller.selectItem(null),
                onOpenExternal: (item) => _openUrl(context, item.url),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFeedBody(
    BuildContext context, {
    required List<FeedItem> items,
    required bool isWide,
    required FeedItem? selectedItem,
  }) {
    if (controller.isLoadingFeed && controller.allItems.isEmpty) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 12),
            Text('Fetching Google News and Yahoo Finance…'),
          ],
        ),
      );
    }

    if (items.isEmpty) {
      final needsSecLoad =
          !controller.secLoaded &&
          (controller.selectedSources.contains(FeedSource.secEdgar) ||
              controller.selectedTags.contains(ResearchTag.secFiling));

      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.article_outlined,
                size: 40,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 12),
              Text(
                needsSecLoad
                    ? 'SEC EDGAR filings are loaded on demand to save proxy requests.'
                    : controller.hasActiveFilters
                    ? 'No items match your active filters.'
                    : 'No research items found for this company yet.',
                textAlign: TextAlign.center,
              ),
              if (needsSecLoad) ...[
                const SizedBox(height: 12),
                FilledButton.tonalIcon(
                  onPressed: controller.isLoadingSec
                      ? null
                      : controller.loadSecFilings,
                  icon: const Icon(Icons.account_balance_outlined, size: 18),
                  label: const Text('Load SEC Filings'),
                ),
              ] else if (controller.hasActiveFilters) ...[
                const SizedBox(height: 12),
                FilledButton.tonal(
                  onPressed: controller.clearFilters,
                  child: const Text('Clear filters'),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => controller.refreshFeed(forceRefresh: true),
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final item = items[index];
          return FeedItemCard(
            item: item,
            isSelected: isWide && item == selectedItem,
            onTap: () {
              if (isWide) {
                controller.selectItem(item);
              } else {
                _openUrl(context, item.url);
              }
            },
            onOpenExternal: () => _openUrl(context, item.url),
          );
        },
      ),
    );
  }

  String _formatSourceErrors() {
    final entries = controller.sourceErrors.entries
        .map((e) => '${e.key.label}: ${e.value}')
        .join(' | ');
    return 'Partial feed warning — $entries';
  }

  Future<void> _openUrl(BuildContext context, String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || !uri.hasScheme) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Invalid or missing article URL.')),
        );
      }
      return;
    }

    final launcher = onOpenUrl;
    final launched = launcher != null
        ? await launcher(uri)
        : await launchUrl(uri, mode: LaunchMode.externalApplication);

    if (!launched && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not open ${uri.host}')));
    }
  }
}

class _EmptySearchState extends StatelessWidget {
  const _EmptySearchState({required this.onSelectCompany});

  final ValueChanged<Company> onSelectCompany;

  static const List<String> _popularTickers = [
    'AAPL',
    'MSFT',
    'NVDA',
    'GOOGL',
    'AMZN',
    'TSLA',
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quickPicks = bundledTickers
        .where((c) => _popularTickers.contains(c.ticker))
        .toList(growable: false);

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.query_stats,
                size: 56,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(height: 16),
              Text(
                'Search any public company',
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                'Resolve tickers via SEC EDGAR and stream live Google News, Yahoo Finance, and 8-K/10-Q/10-K filings.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  for (final company in quickPicks)
                    ActionChip(
                      avatar: const Icon(Icons.trending_up, size: 16),
                      label: Text('${company.ticker} • ${company.name}'),
                      onPressed: () => onSelectCompany(company),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailPane extends StatelessWidget {
  const _DetailPane({
    required this.item,
    required this.ticker,
    required this.cik10,
    required this.onBackToHealth,
    required this.onOpenExternal,
  });

  final FeedItem? item;
  final String ticker;
  final String cik10;
  final VoidCallback onBackToHealth;
  final ValueChanged<FeedItem> onOpenExternal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selected = item;

    if (selected == null) {
      return TenKAnalyzerScreen(
        ticker: ticker,
        cik10: cik10,
        embedded: true,
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: TextButton.icon(
              onPressed: onBackToHealth,
              icon: const Icon(Icons.arrow_back, size: 16),
              label: const Text('Back to 10-K Health'),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final source in selected.allSources)
                Chip(label: Text(source.label)),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            selected.title,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            selected.publishedAt.toLocal().toString(),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (selected.summary.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(selected.summary, style: theme.textTheme.bodyLarge),
          ],
          const SizedBox(height: 20),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final tag in selected.tags)
                Chip(
                  label: Text(tag.label),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
          if (selected.url.isNotEmpty) ...[
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () => onOpenExternal(selected),
              icon: const Icon(Icons.open_in_new),
              label: const Text('Open in Browser'),
            ),
          ],
        ],
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, required this.isCors});

  final String message;
  final bool isCors;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.warning_amber_rounded,
            size: 20,
            color: colorScheme.onErrorContainer,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              isCors
                  ? '$message\nTip: Web builds require --dart-define=CORS_PROXY_URL=... for direct RSS/SEC feeds.'
                  : message,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: colorScheme.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }
}
