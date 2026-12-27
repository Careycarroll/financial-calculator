import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'backtest_charts.dart';
import 'chart_registry.dart';

/// Multi-view composition widget supporting Donut, Horizontal Bar, and
/// Compact List — persisted per [storageId] via [ChartRegistry].
class CompositionChart extends StatefulWidget {
  final String storageId;
  final List<DonutSlice> slices;

  const CompositionChart({
    super.key,
    required this.storageId,
    required this.slices,
  });

  @override
  State<CompositionChart> createState() => _CompositionChartState();
}

class _CompositionChartState extends State<CompositionChart> {
  static const _allowed = [
    ChartType.donut,
    ChartType.horizontalBar,
    ChartType.compactList,
  ];

  ChartType _type = ChartType.donut;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final saved = await ChartRegistry.loadForCard(
      widget.storageId,
      shape: ChartDataShape.composition,
    );
    if (!mounted || saved == null || !_allowed.contains(saved)) return;
    setState(() => _type = saved);
  }

  void _select(ChartType next) {
    setState(() => _type = next);
    ChartRegistry.saveForCard(widget.storageId, next);
  }

  @override
  Widget build(BuildContext context) {
    final positive = widget.slices.where((s) => s.valuePct > 0).toList();
    final semLabel = positive.isEmpty
        ? 'Composition chart: no positive weights'
        : 'Composition chart (${_type.label}): '
            '${positive.take(6).map((s) => '${s.label} ${s.valuePct.toStringAsFixed(1)}%').join(', ')}'
            '${positive.length > 6 ? ', and ${positive.length - 6} more' : ''}';
    return Semantics(
      container: true,
      label: semLabel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: ChartTypeSwitcher(
              shape: ChartDataShape.composition,
              allowed: _allowed,
              selected: _type,
              onChanged: _select,
            ),
          ),
          const SizedBox(height: 6),
          if (positive.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text(
                  'No positive weights to plot.',
                  style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
                ),
              ),
            )
          else
            switch (_type) {
              ChartType.horizontalBar => _buildHorizontalBars(positive),
              ChartType.compactList => _buildCompactList(positive),
              _ => AllocationDonutChart(slices: positive),
            },
        ],
      ),
    );
  }

  Widget _buildHorizontalBars(List<DonutSlice> slices) {
    final maxVal = slices.fold<double>(
      1.0,
      (m, s) => math.max(m, s.valuePct),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final s in slices)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Flexible(
                  flex: 2,
                  child: Text(
                    s.label,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  flex: 4,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: (s.valuePct / maxVal).clamp(0.0, 1.0),
                      minHeight: 14,
                      backgroundColor: Colors.white.withValues(alpha: 0.06),
                      valueColor: AlwaysStoppedAnimation<Color>(s.color),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  flex: 2,
                  child: Text(
                    '${s.valuePct.toStringAsFixed(1)}%',
                    textAlign: TextAlign.right,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildCompactList(List<DonutSlice> slices) {
    final sorted = [...slices]..sort((a, b) => b.valuePct.compareTo(a.valuePct));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final s in sorted)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
            decoration: const BoxDecoration(
              border: Border(
                bottom: BorderSide(color: AppColors.borderSubtle),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: s.color,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    s.label,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    '${s.valuePct.toStringAsFixed(1)}%',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
