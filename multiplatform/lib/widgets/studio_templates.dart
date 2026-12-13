import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Standard responsive shell for every analytics studio.
/// On wide viewports (>= 1040px), [sidebar] sits alongside [sections] in a two-column layout;
/// on narrower viewports, [sidebar] stacks above [sections].
class StudioScaffold extends StatelessWidget {
  final String title;
  final String subtitle;
  final List<Widget> headerActions;
  final Widget? sidebar;
  final List<Widget> sections;

  const StudioScaffold({
    super.key,
    required this.title,
    required this.subtitle,
    this.headerActions = const [],
    this.sidebar,
    required this.sections,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1320),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 12,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  if (headerActions.isNotEmpty)
                    Wrap(spacing: 8, runSpacing: 8, children: headerActions),
                ],
              ),
              const SizedBox(height: 16),
              if (sidebar == null)
                _buildSectionsColumn()
              else
                LayoutBuilder(
                  builder: (context, constraints) {
                    if (constraints.maxWidth >= 1040) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(width: 340, child: sidebar!),
                          const SizedBox(width: 16),
                          Expanded(child: _buildSectionsColumn()),
                        ],
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        sidebar!,
                        const SizedBox(height: 16),
                        _buildSectionsColumn(),
                      ],
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSectionsColumn() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (int i = 0; i < sections.length; i++) ...[
          if (i > 0) const SizedBox(height: 16),
          sections[i],
        ],
      ],
    );
  }
}

class ScorecardMetric {
  final String title;
  final String value;
  final String subtitle;
  final Color valueColor;

  const ScorecardMetric({
    required this.title,
    required this.value,
    required this.subtitle,
    this.valueColor = AppColors.textPrimary,
  });
}

/// Responsive KPI scorecard grid (1–4 columns depending on available width).
class ScorecardGrid extends StatelessWidget {
  final List<ScorecardMetric> metrics;
  final int maxColumns;

  const ScorecardGrid({
    super.key,
    required this.metrics,
    this.maxColumns = 4,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 780
            ? maxColumns.clamp(1, metrics.length)
            : (constraints.maxWidth >= 440 ? 2 : 1);
        final itemWidth = (constraints.maxWidth - (cols - 1) * 12) / cols;

        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: metrics.map((m) {
            return SizedBox(
              width: itemWidth,
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        m.title,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        m.value,
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: m.valueColor,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        m.subtitle,
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }
}

/// Standard card wrapper for charts with optional window/mode controls.
class ChartCard extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;

  const ChartCard({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 8,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
                if (trailing != null) trailing!,
              ],
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

/// Standard card wrapper for horizontally scrollable analytical data tables.
class AnalyticsTableCard extends StatelessWidget {
  final String title;
  final Widget? trailing;
  final List<DataColumn> columns;
  final List<DataRow> rows;

  const AnalyticsTableCard({
    super.key,
    required this.title,
    this.trailing,
    required this.columns,
    required this.rows,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                if (trailing != null) trailing!,
              ],
            ),
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowHeight: 36,
                dataRowMinHeight: 36,
                dataRowMaxHeight: 42,
                columns: columns,
                rows: rows,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class UniverseTickerItem {
  final String ticker;
  final String name;
  final bool isActive;
  final bool isFocused;

  const UniverseTickerItem({
    required this.ticker,
    required this.name,
    required this.isActive,
    required this.isFocused,
  });
}

/// Reusable fund universe selector with chips and space/comma/newline-delimited bulk loader.
class TickerUniverseBar extends StatelessWidget {
  final String label;
  final List<UniverseTickerItem> items;
  final ValueChanged<String> onSelectTicker;
  final TextEditingController bulkController;
  final ValueChanged<String> onLoadBulk;
  final String bulkStatus;
  final String hintText;

  const TickerUniverseBar({
    super.key,
    this.label = 'Active Funds (click a chip to focus)',
    required this.items,
    required this.onSelectTicker,
    required this.bulkController,
    required this.onLoadBulk,
    this.bulkStatus = '',
    this.hintText = 'Paste space, comma, or newline-delimited tickers (e.g. IJS IWN RZV VBR)...',
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.textPrimary),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: items.map((item) {
            return FilterChip(
              label: Text(item.ticker),
              tooltip: item.name,
              selected: item.isFocused,
              side: BorderSide(
                color: item.isFocused
                    ? AppColors.accent
                    : (item.isActive
                        ? AppColors.positive.withValues(alpha: 0.6)
                        : AppColors.border),
              ),
              onSelected: (_) => onSelectTicker(item.ticker),
            );
          }).toList(),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: bulkController,
                decoration: InputDecoration(hintText: hintText),
                onSubmitted: onLoadBulk,
              ),
            ),
            const SizedBox(width: 10),
            FilledButton(
              onPressed: () => onLoadBulk(bulkController.text),
              child: const Text('Load'),
            ),
          ],
        ),
        if (bulkStatus.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            bulkStatus,
            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
        ],
      ],
    );
  }
}
