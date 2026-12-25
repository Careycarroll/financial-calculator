import 'package:material_ui/material_ui.dart';

import '../../domain/models/company.dart';

/// Displays the resolved company ticker, legal name, CIK, and feed controls.
class CompanyHeaderCard extends StatelessWidget {
  const CompanyHeaderCard({
    super.key,
    required this.company,
    required this.itemCount,
    required this.isLoading,
    required this.secLoaded,
    required this.isLoadingSec,
    required this.snapshotLoaded,
    required this.isLoadingSnapshot,
    required this.onRefresh,
    required this.onLoadSecFilings,
    required this.onLoadFinancialSnapshot,
  });

  final Company company;
  final int itemCount;
  final bool isLoading;
  final bool secLoaded;
  final bool isLoadingSec;
  final bool snapshotLoaded;
  final bool isLoadingSnapshot;
  final VoidCallback onRefresh;
  final VoidCallback onLoadSecFilings;
  final VoidCallback onLoadFinancialSnapshot;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    company.ticker,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        company.name,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'CIK ${company.cik10} • $itemCount items',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh feed',
                  onPressed: isLoading ? null : onRefresh,
                  icon: isLoading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (secLoaded)
                  OutlinedButton.icon(
                    onPressed: isLoadingSec ? null : onLoadSecFilings,
                    icon: _loadingOrIcon(
                      isLoadingSec,
                      Icons.check_circle_outline,
                    ),
                    label: const Text('SEC Filings Loaded'),
                  )
                else
                  FilledButton.tonalIcon(
                    onPressed: isLoadingSec ? null : onLoadSecFilings,
                    icon: _loadingOrIcon(
                      isLoadingSec,
                      Icons.account_balance_outlined,
                    ),
                    label: Text(
                      isLoadingSec
                          ? 'Loading SEC Filings…'
                          : 'Load SEC Filings (8-K/10-Q/10-K/4)',
                    ),
                  ),
                if (snapshotLoaded)
                  OutlinedButton.icon(
                    onPressed: isLoadingSnapshot
                        ? null
                        : onLoadFinancialSnapshot,
                    icon: _loadingOrIcon(
                      isLoadingSnapshot,
                      Icons.check_circle_outline,
                    ),
                    label: const Text('Financials Loaded'),
                  )
                else
                  FilledButton.tonalIcon(
                    onPressed: isLoadingSnapshot
                        ? null
                        : onLoadFinancialSnapshot,
                    icon: _loadingOrIcon(
                      isLoadingSnapshot,
                      Icons.analytics_outlined,
                    ),
                    label: Text(
                      isLoadingSnapshot
                          ? 'Loading Financials…'
                          : 'Load Financial Snapshot',
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static Widget _loadingOrIcon(bool loading, IconData icon) {
    if (loading) {
      return const SizedBox(
        width: 14,
        height: 14,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    }
    return Icon(icon, size: 18);
  }
}
