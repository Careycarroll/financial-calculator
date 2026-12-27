import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../engine/factor_engine.dart';
import '../theme/app_theme.dart';
import 'chart_interaction.dart';
import 'chart_registry.dart';
import 'customizable_dashboard_grid.dart';

part 'factor_charts_diagnostics.dart';
part 'factor_charts_overlay.dart';
part 'factor_charts_exposure.dart';

class FactorLoadingsChart extends StatelessWidget {
  final List<FactorLoadingResult> loadings;
  final String? storageId;
  final bool showTypeSwitcher;

  const FactorLoadingsChart({
    super.key,
    required this.loadings,
    this.storageId,
    this.showTypeSwitcher = true,
  });

  @override
  Widget build(BuildContext context) {
    if (loadings.isEmpty) {
      return Center(
        child: Text(
          'No factor loadings',
          style: TextStyle(color: AppColors.textSecondary),
        ),
      );
    }

    final allowed = [
      ChartType.divergingBar,
      ChartType.lollipop,
      if (loadings.length >= 3) ChartType.radar,
    ];
    final scope = DashboardCardSizeScope.maybeOf(context);
    final defaultBarHeight = math.max(160.0, loadings.length * 42.0 + 36.0);
    final barHeight = scope != null
        ? math.max(120.0, scope.height - 72.0)
        : defaultBarHeight;
    final radarHeight = scope != null
        ? math.max(160.0, scope.height - 72.0)
        : 260.0;

    final semLabel =
        'Factor loadings chart: ${loadings.map((l) => '${l.symbol} ${l.beta.toStringAsFixed(2)}').join(', ')}';
    return Semantics(
      container: true,
      image: true,
      label: semLabel,
      child: SwitchableChartHost(
        shape: ChartDataShape.comparison,
        allowed: allowed,
        defaultType: ChartType.divergingBar,
        storageId: storageId,
        showSwitcher: showTypeSwitcher,
        headerSpacing: 6,
        builder: (_, type) {
        if (type == ChartType.radar && loadings.length >= 3) {
          return InteractiveChartFrame(
            height: radarHeight,
            painterBuilder: (hoverPos) => _FactorRadarPainter(
              labels: [for (final l in loadings) l.symbol],
              series: [
                (
                  color: AppColors.accent,
                  values: [for (final l in loadings) l.beta],
                ),
              ],
              hoverPos: hoverPos,
            ),
            hitTest: (pos, size) {
              final idx = _radarNearestSpoke(pos, size, loadings.length);
              if (idx == null) return null;
              final l = loadings[idx];
              return ChartHoverResult(
                anchor: pos,
                title: '${l.symbol} — ${l.name}',
                rows: [
                  (
                    label: 'Beta (β)',
                    value: '${l.beta.toStringAsFixed(3)}${l.stars}',
                    color: colorFromHex(l.colorHex),
                  ),
                  (
                    label: 't-Stat',
                    value: l.tStat.toStringAsFixed(2),
                    color: AppColors.textSecondary,
                  ),
                  (
                    label: 'p-Value',
                    value: l.pVal.toStringAsFixed(4),
                    color: AppColors.textSecondary,
                  ),
                ],
              );
            },
          );
        }

        return InteractiveChartFrame(
          height: barHeight,
          painterBuilder: (hoverPos) => _FactorLoadingsPainter(
            loadings,
            hoverPos,
            lollipop: type == ChartType.lollipop,
          ),
          hitTest: (pos, size) {
            const topPad = 14.0;
            const bottomPad = 24.0;
            final chartH = math.max(10.0, size.height - topPad - bottomPad);
            final idx = (((pos.dy - topPad) / chartH) * loadings.length)
                .floor();
            if (idx < 0 || idx >= loadings.length) return null;
            final l = loadings[idx];
            return ChartHoverResult(
              anchor: pos,
              title: '${l.symbol} — ${l.name}',
              rows: [
                (
                  label: 'Beta (β)',
                  value: '${l.beta.toStringAsFixed(3)}${l.stars}',
                  color: colorFromHex(l.colorHex),
                ),
                (
                  label: 't-Stat',
                  value: l.tStat.toStringAsFixed(2),
                  color: AppColors.textSecondary,
                ),
                (
                  label: 'p-Value',
                  value: l.pVal.toStringAsFixed(4),
                  color: AppColors.textSecondary,
                ),
              ],
            );
          },
        );
      },
    ),
    );
  }
}

class _FactorLoadingsPainter extends CustomPainter {
  final List<FactorLoadingResult> loadings;
  final Offset? hoverPos;
  final bool lollipop;

  _FactorLoadingsPainter(this.loadings, this.hoverPos, {this.lollipop = false});

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 78.0;
    const rightPad = 56.0;
    const topPad = 14.0;
    const bottomPad = 24.0;

    final chartWidth = math.max(10.0, size.width - leftPad - rightPad);
    final chartHeight = math.max(10.0, size.height - topPad - bottomPad);

    double minVal = 0.0;
    double maxVal = 0.0;
    for (final l in loadings) {
      minVal = math.min(minVal, l.beta);
      maxVal = math.max(maxVal, l.beta);
    }
    final absMax = math.max(0.5, math.max(minVal.abs(), maxVal.abs()) * 1.18);
    final rangeMin = minVal < 0 ? -absMax : 0.0;
    final rangeMax = absMax;
    final totalSpan = rangeMax - rangeMin;

    double xFor(double v) =>
        leftPad + ((v - rangeMin) / totalSpan) * chartWidth;
    final zeroX = xFor(0.0);

    // Vertical X-axis ticks (5 ticks)
    final gridPaint = Paint()
      ..color = AppColors.border.withValues(alpha: 0.35)
      ..strokeWidth = 1;
    for (int i = 0; i < 5; i++) {
      final v = rangeMin + totalSpan * (i / 4);
      final x = xFor(v);
      canvas.drawLine(
        Offset(x, topPad),
        Offset(x, topPad + chartHeight),
        gridPaint,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: v.toStringAsFixed(1),
          style: TextStyle(color: AppColors.textSecondary, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(x - tp.width / 2, topPad + chartHeight + 6));
    }

    canvas.drawLine(
      Offset(zeroX, topPad),
      Offset(zeroX, topPad + chartHeight),
      Paint()
        ..color = AppColors.border
        ..strokeWidth = 1.2,
    );

    final rowHeight = chartHeight / loadings.length;
    final barHeight = math.min(22.0, rowHeight * 0.58);

    for (int i = 0; i < loadings.length; i++) {
      final l = loadings[i];
      final centerY = topPad + rowHeight * (i + 0.5);
      final topY = centerY - barHeight / 2;

      final labelPainter = TextPainter(
        text: TextSpan(
          text: l.symbol,
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: leftPad - 8);
      labelPainter.paint(
        canvas,
        Offset(
          leftPad - labelPainter.width - 10,
          centerY - labelPainter.height / 2,
        ),
      );

      final endX = xFor(l.beta);
      final c = colorFromHex(l.colorHex);
      if (lollipop) {
        canvas.drawLine(
          Offset(zeroX, centerY),
          Offset(endX, centerY),
          Paint()
            ..color = c.withValues(alpha: 0.85)
            ..strokeWidth = 2.4
            ..strokeCap = StrokeCap.round,
        );
        canvas.drawCircle(Offset(endX, centerY), 6.0, Paint()..color = c);
        canvas.drawCircle(
          Offset(endX, centerY),
          6.0,
          Paint()
            ..color = AppColors.surfaceElevated
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4,
        );
      } else {
        final rect = Rect.fromLTRB(
          math.min(zeroX, endX),
          topY,
          math.max(zeroX, endX),
          topY + barHeight,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(4)),
          Paint()..color = c,
        );
      }

      final valText =
          '${l.beta >= 0 ? '+' : ''}${l.beta.toStringAsFixed(2)}${l.stars}';
      final valPainter = TextPainter(
        text: TextSpan(
          text: valText,
          style: TextStyle(
            color: AppColors.textSecondary,
            fontSize: 11,
            fontWeight: FontWeight.w500,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final valOffset = lollipop ? 9.0 : 6.0;
      final valX = l.beta >= 0
          ? endX + valOffset
          : endX - valPainter.width - valOffset;
      valPainter.paint(canvas, Offset(valX, centerY - valPainter.height / 2));
    }
  }

  @override
  bool shouldRepaint(covariant _FactorLoadingsPainter oldDelegate) => true;
}

class RollingLoadingsChart extends StatelessWidget {
  final List<RollingRegressionPoint> points;
  final List<FactorLoadingResult> factorMeta;
  final String? storageId;
  final bool showTypeSwitcher;

  const RollingLoadingsChart({
    super.key,
    required this.points,
    required this.factorMeta,
    this.storageId,
    this.showTypeSwitcher = true,
  });

  @override
  Widget build(BuildContext context) {
    if (points.length < 2) {
      return SizedBox(
        height: 180,
        child: Center(
          child: Text(
            'Insufficient history for selected rolling window.',
            style: TextStyle(color: AppColors.textSecondary),
          ),
        ),
      );
    }

    return Semantics(
      container: true,
      image: true,
      label:
          'Rolling factor loadings chart: ${points.length} periods '
          'for ${factorMeta.map((f) => f.symbol).join(', ')}',
      child: SwitchableChartHost(
        shape: ChartDataShape.timeSeries,
        allowed: const [
          ChartType.line,
          ChartType.area,
          ChartType.steppedLine,
        ],
        defaultType: ChartType.line,
        storageId: storageId,
        showSwitcher: showTypeSwitcher,
        headerSpacing: 12,
      leadingHeader: Wrap(
        spacing: 14,
        runSpacing: 6,
        children: factorMeta.map((f) {
          return _SimpleLegend(
            color: colorFromHex(f.colorHex),
            label: f.symbol,
          );
        }).toList(),
      ),
      builder: (_, type) => InteractiveChartFrame(
        height: DashboardCardSizeScope.maybeOf(context) != null
            ? math.max(120.0, DashboardCardSizeScope.maybeOf(context)!.height - 78.0)
            : 260,
        painterBuilder: (hoverPos) => _RollingLoadingsPainter(
          points,
          factorMeta,
          hoverPos,
          chartType: type,
        ),
        hitTest: (pos, size) {
          const leftPad = 48.0;
          const rightPad = 16.0;
          final chartW = math.max(10.0, size.width - leftPad - rightPad);
          if (pos.dx < leftPad || pos.dx > leftPad + chartW) return null;
          final idx = (((pos.dx - leftPad) / chartW) * (points.length - 1))
              .round()
              .clamp(0, points.length - 1);
          final pt = points[idx];
          return ChartHoverResult(
            anchor: pos,
            title: pt.date,
            rows: [
              for (final f in factorMeta)
                (
                  label: f.symbol,
                  value: (pt.loadings[f.key] ?? 0.0).toStringAsFixed(3),
                  color: colorFromHex(f.colorHex),
                ),
            ],
          );
        },
      ),
    ),
    );
  }
}

class _RollingLoadingsPainter extends CustomPainter {
  final List<RollingRegressionPoint> points;
  final List<FactorLoadingResult> factorMeta;
  final Offset? hoverPos;
  final ChartType chartType;

  _RollingLoadingsPainter(
    this.points,
    this.factorMeta,
    this.hoverPos, {
    this.chartType = ChartType.line,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 48.0;
    const rightPad = 16.0;
    const topPad = 12.0;
    const bottomPad = 26.0;

    final chartW = math.max(10.0, size.width - leftPad - rightPad);
    final chartH = math.max(10.0, size.height - topPad - bottomPad);

    double minY = 0.0;
    double maxY = 0.0;
    for (final pt in points) {
      for (final f in factorMeta) {
        final v = pt.loadings[f.key] ?? 0.0;
        minY = math.min(minY, v);
        maxY = math.max(maxY, v);
      }
    }
    final pad = math.max(0.2, (maxY - minY) * 0.12);
    minY -= pad;
    maxY += pad;
    final spanY = math.max(0.01, maxY - minY);

    double xFor(int idx) => leftPad + (idx / (points.length - 1)) * chartW;
    double yFor(double v) => topPad + chartH - ((v - minY) / spanY) * chartH;
    final baseY = yFor(0.0).clamp(topPad, topPad + chartH).toDouble();

    drawChartGridAndAxes(
      canvas: canvas,
      leftPad: leftPad,
      topPad: topPad,
      chartW: chartW,
      chartH: chartH,
      minY: minY,
      maxY: maxY,
      formatY: (v) => v.toStringAsFixed(1),
      xLabels: [for (final p in points) p.date],
    );

    final areaAlpha = factorMeta.length <= 1 ? 0.24 : 0.13;
    for (final f in factorMeta) {
      final color = colorFromHex(f.colorHex);
      final path = Path();
      double? firstX;
      double? lastX;
      double? prevY;
      for (int i = 0; i < points.length; i++) {
        final v = points[i].loadings[f.key] ?? 0.0;
        final dx = xFor(i);
        final dy = yFor(v);
        if (i == 0) {
          path.moveTo(dx, dy);
          firstX = dx;
        } else if (chartType == ChartType.steppedLine && prevY != null) {
          path.lineTo(dx, prevY);
          path.lineTo(dx, dy);
        } else {
          path.lineTo(dx, dy);
        }
        lastX = dx;
        prevY = dy;
      }
      if (chartType == ChartType.area && firstX != null && lastX != null) {
        final fill = Path.from(path)
          ..lineTo(lastX, baseY)
          ..lineTo(firstX, baseY)
          ..close();
        canvas.drawPath(
          fill,
          Paint()..color = color.withValues(alpha: areaAlpha),
        );
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
    }

    drawHoverCrosshair(
      canvas,
      hoverPos: hoverPos,
      leftPad: leftPad,
      topPad: topPad,
      chartW: chartW,
      chartH: chartH,
    );
  }

  @override
  bool shouldRepaint(covariant _RollingLoadingsPainter oldDelegate) => true;
}

class _SimpleLegend extends StatelessWidget {
  final Color color;
  final String label;
  const _SimpleLegend({required this.color, required this.label});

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
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
        ),
      ],
    );
  }
}

