import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/app_theme.dart';

/// Broad data shape used to filter compatible chart types per card.
enum ChartDataShape {
  timeSeries,
  composition,
  comparison,
  distribution,
  combo,
}

/// Catalog of supported financial chart types, grouped by [ChartDataShape].
enum ChartType {
  // Time Series
  line('Line', Icons.show_chart_rounded, ChartDataShape.timeSeries),
  area('Area', Icons.area_chart_outlined, ChartDataShape.timeSeries),
  steppedLine('Stepped Line', Icons.stairs_outlined, ChartDataShape.timeSeries),
  candlestick('Candlestick', Icons.candlestick_chart_outlined, ChartDataShape.timeSeries),
  ohlcBars('OHLC Bars', Icons.bar_chart_outlined, ChartDataShape.timeSeries),
  column('Column', Icons.equalizer_outlined, ChartDataShape.timeSeries),
  underwater('Underwater DD', Icons.water_outlined, ChartDataShape.timeSeries),
  sparkline('Sparkline', Icons.timeline_outlined, ChartDataShape.timeSeries),
  percentileFan('Fan / Cone', Icons.waves_outlined, ChartDataShape.timeSeries),

  // Composition
  donut('Donut', Icons.donut_large_outlined, ChartDataShape.composition),
  pie('Pie', Icons.pie_chart_outline, ChartDataShape.composition),
  horizontalBar('Horizontal Bar', Icons.align_horizontal_left_outlined, ChartDataShape.composition),
  stackedBar('Stacked Bar', Icons.stacked_bar_chart_outlined, ChartDataShape.composition),
  stackedArea('Stacked Area', Icons.layers_outlined, ChartDataShape.composition),
  treemap('Treemap', Icons.grid_view_outlined, ChartDataShape.composition),
  waterfall('Waterfall', Icons.waterfall_chart_outlined, ChartDataShape.composition),
  compactList('Compact List', Icons.format_list_bulleted_outlined, ChartDataShape.composition),

  // Comparison & Ranking
  groupedBar('Grouped Bar', Icons.bar_chart_rounded, ChartDataShape.comparison),
  divergingBar('Diverging Bar', Icons.compare_arrows_outlined, ChartDataShape.comparison),
  lollipop('Lollipop', Icons.linear_scale_outlined, ChartDataShape.comparison),
  dumbbell('Dumbbell', Icons.commit_outlined, ChartDataShape.comparison),
  radar('Radar', Icons.radar_outlined, ChartDataShape.comparison),
  bullet('Bullet', Icons.view_stream_outlined, ChartDataShape.comparison),

  // Distribution & Relationship
  histogram('Histogram', Icons.assessment_outlined, ChartDataShape.distribution),
  scatter('Scatter', Icons.scatter_plot_outlined, ChartDataShape.distribution),
  heatmap('Heatmap', Icons.grid_on_outlined, ChartDataShape.distribution),
  boxWhisker('Box & Whisker', Icons.tune_outlined, ChartDataShape.distribution),

  // Combo / Dual-Series
  barAndLine('Bar + Line', Icons.ssid_chart_outlined, ChartDataShape.combo),
  areaAndLine('Area + Line', Icons.multiline_chart_outlined, ChartDataShape.combo),
  stackedBarAndLine('Stacked Bar + Total', Icons.stacked_line_chart_outlined, ChartDataShape.combo),
  histogramAndCurve('Histogram + Curve', Icons.insights_outlined, ChartDataShape.combo);

  final String label;
  final IconData icon;
  final ChartDataShape shape;

  const ChartType(this.label, this.icon, this.shape);
}

/// Registry & persistence helpers for per-card chart type selection.
class ChartRegistry {
  static const _prefix = 'fc_chart_type_';

  static List<ChartType> forShape(ChartDataShape shape) =>
      ChartType.values.where((t) => t.shape == shape).toList(growable: false);

  static Future<ChartType?> loadForCard(
    String cardId, {
    required ChartDataShape shape,
    List<ChartType>? allowed,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final name = prefs.getString('$_prefix$cardId');
      if (name == null) return null;
      for (final t in ChartType.values) {
        if (t.name != name) continue;
        if (allowed != null) {
          return allowed.contains(t) ? t : null;
        }
        if (t.shape == shape) return t;
      }
    } catch (_) {}
    return null;
  }

  static Future<void> saveForCard(String cardId, ChartType type) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('$_prefix$cardId', type.name);
    } catch (_) {}
  }
}

/// Reusable host that pairs a [ChartTypeSwitcher] pill with optional
/// [ChartRegistry] persistence (in-memory when [storageId] is null).
class SwitchableChartHost extends StatefulWidget {
  final ChartDataShape shape;
  final List<ChartType> allowed;
  final ChartType defaultType;
  final String? storageId;
  final bool showSwitcher;
  final Widget? leadingHeader;
  final Widget Function(BuildContext context, ChartType selectedType)?
      leadingHeaderBuilder;
  final double headerSpacing;
  final Widget Function(BuildContext context, ChartType selectedType) builder;

  const SwitchableChartHost({
    super.key,
    required this.shape,
    required this.allowed,
    required this.defaultType,
    this.storageId,
    this.showSwitcher = true,
    this.leadingHeader,
    this.leadingHeaderBuilder,
    this.headerSpacing = 8,
    required this.builder,
  });

  @override
  State<SwitchableChartHost> createState() => _SwitchableChartHostState();
}

class _SwitchableChartHostState extends State<SwitchableChartHost> {
  late ChartType _type;
  int _loadToken = 0;

  @override
  void initState() {
    super.initState();
    _type = widget.defaultType;
    _load();
  }

  @override
  void didUpdateWidget(covariant SwitchableChartHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.storageId != widget.storageId) {
      _type = widget.defaultType;
      _load();
    } else if (!widget.allowed.contains(_type)) {
      _type = widget.defaultType;
    }
  }

  Future<void> _load() async {
    final id = widget.storageId;
    final token = ++_loadToken;
    if (id == null) return;
    final saved = await ChartRegistry.loadForCard(
      id,
      shape: widget.shape,
      allowed: widget.allowed,
    );
    if (!mounted || token != _loadToken || saved == null) return;
    if (!widget.allowed.contains(saved)) return;
    setState(() => _type = saved);
  }

  void _select(ChartType next) {
    if (!widget.allowed.contains(next)) return;
    setState(() => _type = next);
    final id = widget.storageId;
    if (id != null) {
      ChartRegistry.saveForCard(id, next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final effectiveType = widget.allowed.contains(_type)
        ? _type
        : (widget.allowed.contains(widget.defaultType)
              ? widget.defaultType
              : widget.allowed.first);
    final showPill = widget.showSwitcher && widget.allowed.length > 1;
    final header = widget.leadingHeaderBuilder != null
        ? widget.leadingHeaderBuilder!(context, effectiveType)
        : widget.leadingHeader;
    final hasHeader = header != null || showPill;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (hasHeader) ...[
          if (header == null)
            Align(
              alignment: Alignment.centerRight,
              child: ChartTypeSwitcher(
                shape: widget.shape,
                allowed: widget.allowed,
                selected: effectiveType,
                onChanged: _select,
              ),
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: header),
                if (showPill) ...[
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 168),
                    child: ChartTypeSwitcher(
                      shape: widget.shape,
                      allowed: widget.allowed,
                      selected: effectiveType,
                      onChanged: _select,
                    ),
                  ),
                ],
              ],
            ),
          SizedBox(height: widget.headerSpacing),
        ],
        widget.builder(context, effectiveType),
      ],
    );
  }
}

/// Compact header pill for switching between compatible [ChartType]s.
class ChartTypeSwitcher extends StatelessWidget {
  final ChartDataShape shape;
  final ChartType selected;
  final ValueChanged<ChartType> onChanged;
  final List<ChartType>? allowed;

  const ChartTypeSwitcher({
    super.key,
    required this.shape,
    required this.selected,
    required this.onChanged,
    this.allowed,
  });

  @override
  Widget build(BuildContext context) {
    final options = allowed ?? ChartRegistry.forShape(shape);
    return PopupMenuButton<ChartType>(
      tooltip: 'Change chart type',
      initialValue: selected,
      onSelected: onChanged,
      color: AppColors.surfaceElevated,
      itemBuilder: (_) => [
        for (final t in options)
          PopupMenuItem<ChartType>(
            value: t,
            height: 32,
            child: Row(
              children: [
                Icon(
                  t.icon,
                  size: 15,
                  color: t == selected
                      ? Theme.of(context).colorScheme.primary
                      : AppColors.textSecondary,
                ),
                const SizedBox(width: 8),
                Text(
                  t.label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight:
                        t == selected ? FontWeight.w700 : FontWeight.w400,
                    color: t == selected
                        ? Theme.of(context).colorScheme.primary
                        : AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(selected.icon, size: 13, color: AppColors.textSecondary),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                selected.label,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
            const SizedBox(width: 2),
            const Icon(
              Icons.arrow_drop_down,
              size: 14,
              color: AppColors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}
