import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Standard responsive shell for every analytics studio.
/// On wide viewports (>= 1040px), [sidebar] sits alongside [sections] in a two-column layout;
/// on narrower viewports, [sidebar] stacks above [sections].
class StudioScaffold extends StatefulWidget {
  final String title;
  final String subtitle;
  final List<Widget> headerActions;
  final Widget? sidebar;
  final List<Widget> sections;
  final GlobalKey? captureKey;

  const StudioScaffold({
    super.key,
    required this.title,
    required this.subtitle,
    this.headerActions = const [],
    this.sidebar,
    required this.sections,
    this.captureKey,
  });

  @override
  State<StudioScaffold> createState() => _StudioScaffoldState();
}

class _StudioScaffoldState extends State<StudioScaffold> {
  bool _showSidebar = true;

  @override
  Widget build(BuildContext context) {
    final actions = <Widget>[
      if (widget.sidebar != null)
        OutlinedButton.icon(
          onPressed: () => setState(() => _showSidebar = !_showSidebar),
          icon: Icon(
            _showSidebar ? Icons.view_sidebar_outlined : Icons.view_sidebar,
            size: 16,
          ),
          label: Text(_showSidebar ? 'Hide Controls' : 'Show Controls'),
        ),
      ...widget.headerActions,
    ];

    final content = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 1560),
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
                    widget.title,
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    widget.subtitle,
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
              if (actions.isNotEmpty)
                Wrap(spacing: 8, runSpacing: 8, children: actions),
            ],
          ),
          const SizedBox(height: 16),
          if (widget.sidebar == null || !_showSidebar)
            _buildSectionsColumn()
          else
            LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth >= 1040) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 300, child: widget.sidebar!),
                      const SizedBox(width: 16),
                      Expanded(child: _buildSectionsColumn()),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    widget.sidebar!,
                    const SizedBox(height: 16),
                    _buildSectionsColumn(),
                  ],
                );
              },
            ),
        ],
      ),
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: widget.captureKey == null
            ? content
            : RepaintBoundary(
                key: widget.captureKey,
                child: ColoredBox(
                  color: AppColors.bg,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: content,
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildSectionsColumn() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (int i = 0; i < widget.sections.length; i++) ...[
          if (i > 0) const SizedBox(height: 16),
          widget.sections[i],
        ],
      ],
    );
  }
}

class InfoBubbleIcon extends StatelessWidget {
  final String title;
  final String message;
  final double size;

  const InfoBubbleIcon({
    super.key,
    required this.title,
    required this.message,
    this.size = 15,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: message,
      waitDuration: const Duration(milliseconds: 250),
      preferBelow: false,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      textStyle: const TextStyle(
        fontSize: 18,
        color: AppColors.textPrimary,
        height: 1.4,
      ),
      child: InkWell(
        onTap: () {
          showDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
              backgroundColor: AppColors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: AppColors.border),
              ),
              title: Row(
                children: [
                  const Icon(
                    Icons.info_outline,
                    size: 24,
                    color: AppColors.accent,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: SingleChildScrollView(
                  child: Text(
                    message,
                    style: const TextStyle(
                      fontSize: 19,
                      height: 1.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Got it', style: TextStyle(fontSize: 16)),
                ),
              ],
            ),
          );
        },
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: Icon(
            Icons.info_outline,
            size: size,
            color: AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

class ScorecardMetric {
  final String title;
  final String value;
  final String subtitle;
  final Color valueColor;
  final String? infoText;

  const ScorecardMetric({
    required this.title,
    required this.value,
    required this.subtitle,
    this.valueColor = AppColors.textPrimary,
    this.infoText,
  });
}

/// Responsive KPI scorecard grid (1–4 columns depending on available width).
class ScorecardGrid extends StatelessWidget {
  final List<ScorecardMetric> metrics;
  final int maxColumns;

  const ScorecardGrid({super.key, required this.metrics, this.maxColumns = 4});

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
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              m.title,
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                          if (m.infoText != null)
                            InfoBubbleIcon(
                              title: m.title,
                              message: m.infoText!,
                              size: 14,
                            ),
                        ],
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
  final String? infoText;
  final Widget? trailing;
  final Widget child;

  const ChartCard({
    super.key,
    required this.title,
    this.subtitle,
    this.infoText,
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
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        if (infoText != null) ...[
                          const SizedBox(width: 6),
                          InfoBubbleIcon(title: title, message: infoText!),
                        ],
                      ],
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
                ?trailing,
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
  final String? infoText;
  final Widget? trailing;
  final List<DataColumn> columns;
  final List<DataRow> rows;
  final int? sortColumnIndex;
  final bool sortAscending;

  const AnalyticsTableCard({
    super.key,
    required this.title,
    this.infoText,
    this.trailing,
    required this.columns,
    required this.rows,
    this.sortColumnIndex,
    this.sortAscending = true,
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
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      if (infoText != null) ...[
                        const SizedBox(width: 6),
                        InfoBubbleIcon(title: title, message: infoText!),
                      ],
                    ],
                  ),
                ),
                ?trailing,
              ],
            ),
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowHeight: 36,
                dataRowMinHeight: 36,
                dataRowMaxHeight: 42,
                sortColumnIndex: sortColumnIndex,
                sortAscending: sortAscending,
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
  final ValueChanged<String>? onRemoveTicker;
  final VoidCallback? onSelectAll;
  final TextEditingController bulkController;
  final ValueChanged<String> onLoadBulk;
  final ValueChanged<String>? onBulkInputChanged;
  final List<String> suggestions;
  final String? indexBadge;
  final String bulkStatus;
  final String hintText;

  const TickerUniverseBar({
    super.key,
    this.label = 'Active Funds (click a chip to focus)',
    required this.items,
    required this.onSelectTicker,
    this.onRemoveTicker,
    this.onSelectAll,
    required this.bulkController,
    required this.onLoadBulk,
    this.onBulkInputChanged,
    this.suggestions = const [],
    this.indexBadge,
    this.bulkStatus = '',
    this.hintText = 'Paste space, comma, or newline-delimited tickers (e.g. IJS IWN RZV VBR)...',
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            if (onSelectAll != null)
              TextButton(
                onPressed: onSelectAll,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('Select All', style: TextStyle(fontSize: 12)),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: items.map((item) {
            return InputChip(
              label: Text(
                item.ticker,
                style: TextStyle(
                  color: item.isFocused
                      ? AppColors.accent
                      : AppColors.textPrimary,
                  fontWeight: item.isFocused
                      ? FontWeight.w700
                      : FontWeight.w500,
                ),
              ),
              tooltip: item.isActive
                  ? '${item.name} · Click to focus, × to remove'
                  : '${item.name} · Click to add',
              selected: item.isActive,
              selectedColor: AppColors.surfaceElevated,
              backgroundColor: AppColors.bg,
              showCheckmark: item.isActive,
              checkmarkColor: item.isFocused
                  ? AppColors.accent
                  : AppColors.positive,
              side: BorderSide(
                color: item.isFocused
                    ? AppColors.accent
                    : (item.isActive
                          ? AppColors.positive.withValues(alpha: 0.7)
                          : AppColors.border),
              ),
              onPressed: () => onSelectTicker(item.ticker),
              onDeleted: item.isActive && onRemoveTicker != null
                  ? () => onRemoveTicker!(item.ticker)
                  : null,
              deleteIconColor: AppColors.textSecondary,
            );
          }).toList(),
        ),
        const SizedBox(height: 12),
        if (indexBadge != null) ...[
          Text(
            indexBadge!,
            style: const TextStyle(
              fontSize: 11,
              color: AppColors.positive,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 6),
        ],
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: bulkController,
                decoration: InputDecoration(hintText: hintText),
                onChanged: onBulkInputChanged,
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
        if (suggestions.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: suggestions.map((sym) {
              return ActionChip(
                label: Text('+ $sym', style: const TextStyle(fontSize: 12)),
                onPressed: () => onLoadBulk(sym),
              );
            }).toList(),
          ),
        ],
        if (bulkStatus.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            bulkStatus,
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ],
    );
  }
}

class WeightAllocationItem {
  final String ticker;
  final String name;
  final double weightPct;

  const WeightAllocationItem({
    required this.ticker,
    required this.name,
    required this.weightPct,
  });
}

/// Reusable portfolio weight/allocation editor with sliders, total indicator, and Normalize button.
class WeightAllocationEditor extends StatelessWidget {
  final String title;
  final List<WeightAllocationItem> items;
  final void Function(String ticker, double newWeightPct) onWeightChanged;
  final VoidCallback? onNormalize;

  const WeightAllocationEditor({
    super.key,
    this.title = 'Portfolio Weights',
    required this.items,
    required this.onWeightChanged,
    this.onNormalize,
  });

  @override
  Widget build(BuildContext context) {
    final total = items.fold<double>(0.0, (s, e) => s + e.weightPct);
    final isBalanced = (total - 100.0).abs() < 0.1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            Row(
              children: [
                Text(
                  'Total: ${total.toStringAsFixed(1)}%',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: isBalanced ? AppColors.positive : AppColors.warning,
                  ),
                ),
                if (onNormalize != null && !isBalanced) ...[
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: onNormalize,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text(
                      'Normalize',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        ...items.map((item) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      item.ticker,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    _EditableMetricValue(
                      rawValue: item.weightPct,
                      formattedText: '${item.weightPct.toStringAsFixed(1)}%',
                      min: 0,
                      max: 100,
                      color: AppColors.accent,
                      onCommit: (v) => onWeightChanged(item.ticker, v),
                    ),
                  ],
                ),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 6,
                    ),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 12,
                    ),
                  ),
                  child: Slider(
                    value: item.weightPct.clamp(0.0, 100.0),
                    min: 0,
                    max: 100,
                    divisions: 100,
                    onChanged: (v) => onWeightChanged(item.ticker, v),
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }
}

class ParameterSliderItem {
  final String id;
  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String Function(double) formatValue;
  final String? infoText;

  const ParameterSliderItem({
    required this.id,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.formatValue,
    this.infoText,
  });
}

/// Reusable parameter slider group for Monte Carlo, Retirement, and Fixed Income studios.
class ParameterSliderGroup extends StatelessWidget {
  final String title;
  final String? infoText;
  final List<ParameterSliderItem> items;
  final void Function(String id, double newValue) onChanged;

  const ParameterSliderGroup({
    super.key,
    required this.title,
    this.infoText,
    required this.items,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            if (infoText != null) ...[
              const SizedBox(width: 6),
              InfoBubbleIcon(title: title, message: infoText!),
            ],
          ],
        ),
        const SizedBox(height: 10),
        ...items.map((p) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        p.label,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _EditableMetricValue(
                      rawValue: p.value,
                      formattedText: p.formatValue(p.value),
                      min: p.min,
                      max: p.max,
                      color: AppColors.textPrimary,
                      onCommit: (v) => onChanged(p.id, v),
                    ),
                  ],
                ),
                Slider(
                  value: p.value.clamp(p.min, p.max),
                  min: p.min,
                  max: p.max,
                  divisions: p.divisions,
                  onChanged: (v) => onChanged(p.id, v),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }
}

/// Top filter & search toolbar for Screener and Matrix pages.
class FilterToolbar extends StatelessWidget {
  final TextEditingController searchController;
  final String searchHint;
  final ValueChanged<String> onSearchChanged;
  final List<Widget> filters;

  const FilterToolbar({
    super.key,
    required this.searchController,
    this.searchHint = 'Filter by ticker, name, or category...',
    required this.onSearchChanged,
    this.filters = const [],
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Wrap(
          spacing: 12,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 280,
              child: TextField(
                controller: searchController,
                onChanged: onSearchChanged,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search, size: 18),
                  hintText: searchHint,
                ),
              ),
            ),
            ...filters,
          ],
        ),
      ),
    );
  }
}

/// Click-to-edit numeric value badge used by [WeightAllocationEditor] and [ParameterSliderGroup].
class _EditableMetricValue extends StatefulWidget {
  final double rawValue;
  final String formattedText;
  final double min;
  final double max;
  final Color color;
  final ValueChanged<double> onCommit;

  const _EditableMetricValue({
    required this.rawValue,
    required this.formattedText,
    required this.min,
    required this.max,
    required this.color,
    required this.onCommit,
  });

  @override
  State<_EditableMetricValue> createState() => _EditableMetricValueState();
}

class _EditableMetricValueState extends State<_EditableMetricValue> {
  bool _editing = false;
  late TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _startEdit() {
    final isWhole =
        (widget.rawValue - widget.rawValue.roundToDouble()).abs() < 1e-6;
    _controller.text = isWhole
        ? widget.rawValue.round().toString()
        : widget.rawValue.toStringAsFixed(2);
    _controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _controller.text.length,
    );
    setState(() => _editing = true);
  }

  void _commitEdit() {
    if (!_editing) return;
    final cleaned = _controller.text.replaceAll(RegExp(r'[^0-9.\-]'), '');
    final parsed = double.tryParse(cleaned);
    setState(() => _editing = false);
    if (parsed != null) {
      widget.onCommit(parsed.clamp(widget.min, widget.max).toDouble());
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_editing) {
      return TapRegion(
        onTapOutside: (_) => _commitEdit(),
        child: SizedBox(
          width: 88,
          height: 28,
          child: TextField(
            controller: _controller,
            autofocus: true,
            textAlign: TextAlign.right,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: const TextStyle(fontSize: 13, color: AppColors.textPrimary),
            decoration: const InputDecoration(
              isDense: true,
              contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            ),
            onSubmitted: (_) => _commitEdit(),
          ),
        ),
      );
    }

    return Tooltip(
      message: 'Click to type exact value',
      child: InkWell(
        onTap: _startEdit,
        borderRadius: BorderRadius.circular(4),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: widget.color.withValues(alpha: 0.45),
                width: 1,
              ),
            ),
          ),
          child: Text(
            widget.formattedText,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: widget.color,
            ),
          ),
        ),
      ),
    );
  }
}
