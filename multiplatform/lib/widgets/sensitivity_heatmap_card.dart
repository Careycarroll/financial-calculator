import 'package:material_ui/material_ui.dart';

import '../models/sensitivity_grid.dart';
import '../theme/app_theme.dart';

/// Reusable 2D sensitivity heatmap grid widget (#245).
///
/// Colors cells from red (low / below threshold) through amber to green (high),
/// outlines the baseline cell, and supports tapping any cell to inspect values.
class SensitivityHeatmapCard extends StatelessWidget {
  final SensitivityGrid grid;
  final String Function(double) formatX;
  final String Function(double) formatY;
  final String Function(double) formatValue;
  final void Function(int row, int col, double x, double y, double value)?
      onCellTap;
  final int? selectedRow;
  final int? selectedCol;

  const SensitivityHeatmapCard({
    super.key,
    required this.grid,
    required this.formatX,
    required this.formatY,
    required this.formatValue,
    this.onCellTap,
    this.selectedRow,
    this.selectedCol,
  });

  Color _cellColor(double value) {
    final t = grid.threshold;
    if (t != null && value < t) {
      final ratio = grid.normalize(value);
      return Color.lerp(
        const Color(0xFF7A1F24),
        const Color(0xFF4A2628),
        ratio,
      )!;
    }
    final norm = grid.normalize(value);
    if (norm < 0.5) {
      return Color.lerp(
        const Color(0xFF8E2B2E),
        const Color(0xFF6B531B),
        norm * 2.0,
      )!;
    }
    return Color.lerp(
      const Color(0xFF6B531B),
      const Color(0xFF2E7D32),
      (norm - 0.5) * 2.0,
    )!;
  }

  @override
  Widget build(BuildContext context) {
    final flat = [for (final row in grid.matrix) ...row];
    final minVal = flat.isEmpty ? 0.0 : flat.reduce((a, b) => a < b ? a : b);
    final maxVal = flat.isEmpty ? 0.0 : flat.reduce((a, b) => a > b ? a : b);
    final semLabel =
        '${grid.metricLabel} heatmap, ${grid.yLabel} by ${grid.xLabel}, '
        '${grid.totalCellCount} cells, range ${formatValue(minVal)} to ${formatValue(maxVal)}'
        '${grid.threshold != null ? ', ${grid.passRatePct.toStringAsFixed(0)}% pass rate' : ''}';
    return Semantics(
      container: true,
      label: semLabel,
      child: Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${grid.metricLabel}  ·  ${grid.yLabel} (rows) vs ${grid.xLabel} (cols)',
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                if (grid.threshold != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: (grid.failingCellCount == 0
                              ? AppColors.positive
                              : AppColors.warning)
                          .withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '${grid.passRatePct.toStringAsFixed(0)}% pass '
                      '(${grid.totalCellCount - grid.failingCellCount}/${grid.totalCellCount})',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: grid.failingCellCount == 0
                            ? AppColors.positive
                            : AppColors.warning,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  RotatedBox(
                    quarterTurns: 3,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        grid.yLabel,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(left: 76, bottom: 4),
                        child: SizedBox(
                          width: grid.xValues.length * 96.0,
                          child: Text(
                            grid.xLabel,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          const SizedBox(width: 76),
                          for (final x in grid.xValues)
                            Container(
                              width: 92,
                              margin: const EdgeInsets.symmetric(horizontal: 2),
                              alignment: Alignment.center,
                              child: Text(
                                formatX(x),
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      for (var r = 0; r < grid.yValues.length; r++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 72,
                                child: Text(
                                  formatY(grid.yValues[r]),
                                  textAlign: TextAlign.right,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              for (var c = 0; c < grid.xValues.length; c++)
                                _buildCell(r, c),
                            ],
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
    );
  }

  Widget _buildCell(int r, int c) {
    final val = grid.matrix[r][c];
    final isBase = r == grid.baselineRow && c == grid.baselineCol;
    final isSelected = r == selectedRow && c == selectedCol;
    final borderColor = isSelected
        ? AppColors.accent
        : isBase
            ? Colors.white70
            : Colors.transparent;

    return Semantics(
      button: onCellTap != null,
      label:
          '${grid.yLabel} ${formatY(grid.yValues[r])}, '
          '${grid.xLabel} ${formatX(grid.xValues[c])}: ${formatValue(val)}'
          '${isBase ? ' (baseline)' : ''}'
          '${isSelected ? ' (selected)' : ''}',
      child: GestureDetector(
        onTap: onCellTap == null
            ? null
            : () => onCellTap!(r, c, grid.xValues[c], grid.yValues[r], val),
        child: Container(
          width: 92,
          height: 44,
          margin: const EdgeInsets.symmetric(horizontal: 2),
          decoration: BoxDecoration(
            color: _cellColor(val),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: borderColor,
              width: isSelected ? 2.2 : isBase ? 1.5 : 0,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            formatValue(val),
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: Color(0xFFE6EDF3),
            ),
          ),
        ),
      ),
    );
  }
}
