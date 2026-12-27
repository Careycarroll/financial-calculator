import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'chart_interaction.dart';
import 'chart_registry.dart';
import 'customizable_dashboard_grid.dart';

class ScreePlotChart extends StatelessWidget {
  final List<double> varianceRatios;
  final List<double> cumulativeRatios;
  final String? storageId;
  final bool showTypeSwitcher;

  const ScreePlotChart({
    super.key,
    required this.varianceRatios,
    required this.cumulativeRatios,
    this.storageId,
    this.showTypeSwitcher = true,
  });

  @override
  Widget build(BuildContext context) {
    if (varianceRatios.isEmpty) {
      return const SizedBox(height: 200);
    }

    final topPct = (varianceRatios.first * 100).toStringAsFixed(1);
    final cumPct = cumulativeRatios.isEmpty
        ? '0.0'
        : (cumulativeRatios.last * 100).toStringAsFixed(1);
    return Semantics(
      container: true,
      image: true,
      label:
          'PCA scree plot: ${varianceRatios.length} components, '
          'PC1 explains $topPct%, cumulative variance $cumPct%',
      child: SwitchableChartHost(
      shape: ChartDataShape.combo,
      allowed: const [
        ChartType.barAndLine,
        ChartType.areaAndLine,
        ChartType.stackedBarAndLine,
      ],
      defaultType: ChartType.barAndLine,
      storageId: storageId,
      showSwitcher: showTypeSwitcher,
      headerSpacing: 12,
      leadingHeader: const Wrap(
        spacing: 16,
        runSpacing: 6,
        children: [
          _LegendDot(color: AppColors.accent, label: 'Individual Variance %'),
          _LegendDot(
            color: AppColors.warning,
            label: 'Cumulative Variance %',
          ),
        ],
      ),
      builder: (_, type) => InteractiveChartFrame(
        height: DashboardCardSizeScope.maybeOf(context) != null
            ? math.max(120.0, DashboardCardSizeScope.maybeOf(context)!.height - 78.0)
            : 240,
        painterBuilder: (hoverPos) => _ScreePainter(
          varianceRatios,
          cumulativeRatios,
          hoverPos,
          chartType: type,
        ),
        hitTest: (pos, size) {
          const leftPad = 46.0;
          const rightPad = 16.0;
          final w = math.max(10.0, size.width - leftPad - rightPad);
          if (pos.dx < leftPad || pos.dx > leftPad + w) return null;
          final idx = (((pos.dx - leftPad) / w) * varianceRatios.length)
              .floor()
              .clamp(0, varianceRatios.length - 1);
          return ChartHoverResult(
            anchor: pos,
            title: 'Principal Component ${idx + 1}',
            rows: [
              (
                label: 'Individual',
                value: '${(varianceRatios[idx] * 100).toStringAsFixed(2)}%',
                color: AppColors.accent,
              ),
              (
                label: 'Cumulative',
                value: '${(cumulativeRatios[idx] * 100).toStringAsFixed(2)}%',
                color: AppColors.warning,
              ),
            ],
          );
        },
      ),
    ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;

  const _LegendDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
        ),
      ],
    );
  }
}

class _ScreePainter extends CustomPainter {
  final List<double> varianceRatios;
  final List<double> cumulativeRatios;
  final Offset? hoverPos;
  final ChartType chartType;

  _ScreePainter(
    this.varianceRatios,
    this.cumulativeRatios,
    this.hoverPos, {
    this.chartType = ChartType.barAndLine,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 46.0;
    const rightPad = 16.0;
    const topPad = 18.0;
    const bottomPad = 28.0;

    final w = math.max(10.0, size.width - leftPad - rightPad);
    final h = math.max(10.0, size.height - topPad - bottomPad);
    final n = varianceRatios.length;

    double yForPct(double pct) =>
        topPad + h - (pct.clamp(0.0, 100.0) / 100.0) * h;

    drawChartGridAndAxes(
      canvas: canvas,
      leftPad: leftPad,
      topPad: topPad,
      chartW: w,
      chartH: h,
      minY: 0.0,
      maxY: 100.0,
      formatY: (v) => '${v.toInt()}%',
      xLabels: const [],
    );

    final slotW = w / n;
    final barW = math.min(44.0, slotW * 0.55);
    final linePath = Path();
    final indAreaPath = Path();
    final indStrokePath = Path();

    for (int i = 0; i < n; i++) {
      final cx = leftPad + slotW * (i + 0.5);
      final barPct = varianceRatios[i] * 100.0;
      final cumPct = cumulativeRatios[i] * 100.0;
      final prevCumPct = i == 0 ? 0.0 : cumulativeRatios[i - 1] * 100.0;

      if (chartType == ChartType.areaAndLine) {
        final iy = yForPct(barPct);
        if (i == 0) {
          indAreaPath.moveTo(cx, topPad + h);
          indAreaPath.lineTo(cx, iy);
          indStrokePath.moveTo(cx, iy);
        } else {
          indAreaPath.lineTo(cx, iy);
          indStrokePath.lineTo(cx, iy);
        }
        if (i == n - 1) {
          indAreaPath.lineTo(cx, topPad + h);
          indAreaPath.close();
        }
      } else if (chartType == ChartType.stackedBarAndLine) {
        final baseTop = yForPct(prevCumPct);
        final totalTop = yForPct(cumPct);
        if (prevCumPct > 0.0) {
          canvas.drawRect(
            Rect.fromLTRB(cx - barW / 2, baseTop, cx + barW / 2, topPad + h),
            Paint()..color = AppColors.accent.withValues(alpha: 0.25),
          );
        }
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(cx - barW / 2, totalTop, cx + barW / 2, baseTop),
            const Radius.circular(3),
          ),
          Paint()..color = AppColors.accent.withValues(alpha: 0.9),
        );
      } else {
        final barTop = yForPct(barPct);
        final barRect = Rect.fromLTRB(
          cx - barW / 2,
          barTop,
          cx + barW / 2,
          topPad + h,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(barRect, const Radius.circular(4)),
          Paint()..color = AppColors.accent.withValues(alpha: 0.85),
        );
      }

      final labelTop = chartType == ChartType.stackedBarAndLine
          ? yForPct(cumPct)
          : yForPct(barPct);
      final barLabel = TextPainter(
        text: TextSpan(
          text: '${barPct.toStringAsFixed(1)}%',
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 10,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      barLabel.paint(
        canvas,
        Offset(
          cx - barLabel.width / 2,
          math.max(0, labelTop - barLabel.height - 2),
        ),
      );

      final xLabel = TextPainter(
        text: TextSpan(
          text: 'PC${i + 1}',
          style: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      xLabel.paint(canvas, Offset(cx - xLabel.width / 2, topPad + h + 6));

      final linePt = Offset(cx, yForPct(cumPct));
      if (i == 0) {
        linePath.moveTo(linePt.dx, linePt.dy);
      } else {
        linePath.lineTo(linePt.dx, linePt.dy);
      }
    }

    if (chartType == ChartType.areaAndLine) {
      canvas.drawPath(
        indAreaPath,
        Paint()..color = AppColors.accent.withValues(alpha: 0.24),
      );
      canvas.drawPath(
        indStrokePath,
        Paint()
          ..color = AppColors.accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
    }

    canvas.drawPath(
      linePath,
      Paint()
        ..color = AppColors.warning
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );

    for (int i = 0; i < n; i++) {
      final cx = leftPad + slotW * (i + 0.5);
      final cy = yForPct(cumulativeRatios[i] * 100.0);
      canvas.drawCircle(Offset(cx, cy), 4, Paint()..color = AppColors.warning);
    }

    drawHoverCrosshair(
      canvas,
      hoverPos: hoverPos,
      leftPad: leftPad,
      topPad: topPad,
      chartW: w,
      chartH: h,
    );
  }

  @override
  bool shouldRepaint(covariant _ScreePainter oldDelegate) => true;
}
