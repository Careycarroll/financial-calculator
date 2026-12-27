import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../engine/factor_engine.dart';
import '../theme/app_theme.dart';
import 'chart_interaction.dart';
import 'chart_registry.dart';
import 'customizable_dashboard_grid.dart';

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
      return const Center(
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
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 10),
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
          style: const TextStyle(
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
          style: const TextStyle(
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
      return const SizedBox(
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
            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
        ),
      ],
    );
  }
}

/// Cumulative Actual Excess Return vs. Model-Predicted Factor Return.
class CumulativeAttributionChart extends StatelessWidget {
  final List<String> dates;
  final List<double> actualExcess;
  final List<double> fitted;
  final String? storageId;
  final bool showTypeSwitcher;

  const CumulativeAttributionChart({
    super.key,
    required this.dates,
    required this.actualExcess,
    required this.fitted,
    this.storageId,
    this.showTypeSwitcher = true,
  });

  @override
  Widget build(BuildContext context) {
    if (dates.length < 2) return const SizedBox(height: 180);

    final actCum = <double>[];
    final fitCum = <double>[];
    double aVal = 1.0;
    double fVal = 1.0;
    for (int i = 0; i < dates.length; i++) {
      aVal *= (1.0 + actualExcess[i]);
      fVal *= (1.0 + fitted[i]);
      actCum.add((aVal - 1.0) * 100.0);
      fitCum.add((fVal - 1.0) * 100.0);
    }

    return MultiSeriesLineChart(
      unitSuffix: '%',
      storageId: storageId,
      showTypeSwitcher: showTypeSwitcher,
      series: [
        OverlayLineSeries(
          label: 'Actual Cumulative Excess',
          color: AppColors.accent,
          dates: dates,
          values: actCum,
        ),
        OverlayLineSeries(
          label: 'Factor Model Predicted',
          color: AppColors.positive,
          dates: dates,
          values: fitCum,
        ),
      ],
    );
  }
}

/// Monthly OLS Residuals (ε_t = y_t - y_hat_t) bar chart with hover tooltips.
class ResidualsTimeSeriesChart extends StatelessWidget {
  final List<String> dates;
  final List<double> residuals;
  final String? storageId;
  final bool showTypeSwitcher;

  const ResidualsTimeSeriesChart({
    super.key,
    required this.dates,
    required this.residuals,
    this.storageId,
    this.showTypeSwitcher = true,
  });

  @override
  Widget build(BuildContext context) {
    if (residuals.length < 2) return const SizedBox(height: 160);
    final rMin = residuals.reduce(math.min) * 100.0;
    final rMax = residuals.reduce(math.max) * 100.0;
    return Semantics(
      container: true,
      image: true,
      label:
          'Monthly residuals chart: ${residuals.length} periods '
          '(${dates.first} to ${dates.last}), range ${rMin.toStringAsFixed(1)}% to ${rMax.toStringAsFixed(1)}%',
      child: SwitchableChartHost(
        shape: ChartDataShape.timeSeries,
        allowed: const [
          ChartType.column,
          ChartType.line,
          ChartType.area,
        ],
        defaultType: ChartType.column,
        storageId: storageId,
        showSwitcher: showTypeSwitcher,
        headerSpacing: 6,
      builder: (_, type) => InteractiveChartFrame(
        height: DashboardCardSizeScope.maybeOf(context) != null
            ? math.max(110.0, DashboardCardSizeScope.maybeOf(context)!.height - 72.0)
            : 220,
        painterBuilder: (hoverPos) => _ResidualsPainter(
          dates,
          residuals,
          hoverPos,
          chartType: type,
        ),
        hitTest: (pos, size) {
          const leftPad = 52.0;
          const rightPad = 16.0;
          final chartW = math.max(10.0, size.width - leftPad - rightPad);
          if (pos.dx < leftPad || pos.dx > leftPad + chartW) return null;
          final idx = (((pos.dx - leftPad) / chartW) * (residuals.length - 1))
              .round()
              .clamp(0, residuals.length - 1);
          final pct = residuals[idx] * 100.0;
          return ChartHoverResult(
            anchor: pos,
            title: dates[idx],
            rows: [
              (
                label: 'Value',
                value: '${pct >= 0 ? '+' : ''}${pct.toStringAsFixed(2)}%',
                color: pct >= 0 ? AppColors.positive : AppColors.negative,
              ),
            ],
          );
        },
      ),
    ),
    );
  }
}

class _ResidualsPainter extends CustomPainter {
  final List<String> dates;
  final List<double> residuals;
  final Offset? hoverPos;
  final ChartType chartType;

  _ResidualsPainter(
    this.dates,
    this.residuals,
    this.hoverPos, {
    this.chartType = ChartType.column,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 52.0;
    const rightPad = 16.0;
    const topPad = 10.0;
    const bottomPad = 24.0;
    final w = math.max(10.0, size.width - leftPad - rightPad);
    final h = math.max(10.0, size.height - topPad - bottomPad);

    double absMax = 1.0;
    for (final r in residuals) {
      absMax = math.max(absMax, (r * 100.0).abs());
    }
    absMax *= 1.15;

    double xFor(int idx) => leftPad + (idx / (residuals.length - 1)) * w;
    double yFor(double pct) => topPad + h - ((pct + absMax) / (2 * absMax)) * h;
    final zeroY = yFor(0.0);

    drawChartGridAndAxes(
      canvas: canvas,
      leftPad: leftPad,
      topPad: topPad,
      chartW: w,
      chartH: h,
      minY: -absMax,
      maxY: absMax,
      formatY: (v) => '${v.toStringAsFixed(1)}%',
      xLabels: dates,
    );

    if (chartType == ChartType.line || chartType == ChartType.area) {
      final path = Path();
      for (int i = 0; i < residuals.length; i++) {
        final x = xFor(i);
        final y = yFor(residuals[i] * 100.0);
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      if (chartType == ChartType.area) {
        final fill = Path.from(path)
          ..lineTo(xFor(residuals.length - 1), zeroY)
          ..lineTo(xFor(0), zeroY)
          ..close();
        canvas.save();
        canvas.clipRect(Rect.fromLTRB(leftPad, topPad, leftPad + w, zeroY));
        canvas.drawPath(
          fill,
          Paint()..color = AppColors.positive.withValues(alpha: 0.25),
        );
        canvas.restore();
        canvas.save();
        canvas.clipRect(
          Rect.fromLTRB(leftPad, zeroY, leftPad + w, topPad + h),
        );
        canvas.drawPath(
          fill,
          Paint()..color = AppColors.negative.withValues(alpha: 0.25),
        );
        canvas.restore();
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = AppColors.accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8,
      );
    } else {
      final barW = math.max(1.5, math.min(5.0, (w / residuals.length) * 0.75));
      for (int i = 0; i < residuals.length; i++) {
        final pct = residuals[i] * 100.0;
        final x = xFor(i);
        final y = yFor(pct);
        final color = pct >= 0
            ? AppColors.positive.withValues(alpha: 0.85)
            : AppColors.negative.withValues(alpha: 0.85);
        canvas.drawRect(
          Rect.fromLTRB(
            x - barW / 2,
            math.min(zeroY, y),
            x + barW / 2,
            math.max(zeroY, y),
          ),
          Paint()..color = color,
        );
      }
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
  bool shouldRepaint(covariant _ResidualsPainter oldDelegate) => true;
}

/// Rolling Annualized Alpha (%) and R² (%) time-series chart with hover tooltips.
class RollingAlphaR2Chart extends StatelessWidget {
  final List<RollingRegressionPoint> points;
  final String? storageId;
  final bool showTypeSwitcher;

  const RollingAlphaR2Chart({
    super.key,
    required this.points,
    this.storageId,
    this.showTypeSwitcher = true,
  });

  @override
  Widget build(BuildContext context) {
    if (points.length < 2) {
      return const SizedBox(
        height: 180,
        child: Center(
          child: Text(
            'Insufficient history for rolling window.',
            style: TextStyle(color: AppColors.textSecondary),
          ),
        ),
      );
    }
    final latest = points.last;
    return Semantics(
      container: true,
      image: true,
      label:
          'Rolling alpha and R-squared chart: ${points.length} periods, '
          'latest alpha ${(latest.alphaAnnualized * 100).toStringAsFixed(2)}%, '
          'R-squared ${(latest.rSquared * 100).toStringAsFixed(1)}%',
      child: SwitchableChartHost(
        shape: ChartDataShape.combo,
        allowed: const [
          ChartType.line,
          ChartType.areaAndLine,
          ChartType.barAndLine,
        ],
        defaultType: ChartType.line,
        storageId: storageId,
        showSwitcher: showTypeSwitcher,
        headerSpacing: 12,
      leadingHeader: const Wrap(
        spacing: 16,
        runSpacing: 6,
        children: [
          _SimpleLegend(
            color: AppColors.accent,
            label: 'Rolling Alpha (%/yr)',
          ),
          _SimpleLegend(color: AppColors.positive, label: 'Rolling R² (%)'),
        ],
      ),
      builder: (_, type) => InteractiveChartFrame(
        height: DashboardCardSizeScope.maybeOf(context) != null
            ? math.max(120.0, DashboardCardSizeScope.maybeOf(context)!.height - 78.0)
            : 260,
        painterBuilder: (hoverPos) =>
            _RollingAlphaR2Painter(points, hoverPos, chartType: type),
        hitTest: (pos, size) {
          const leftPad = 48.0;
          const rightPad = 46.0;
          final w = math.max(10.0, size.width - leftPad - rightPad);
          if (pos.dx < leftPad || pos.dx > leftPad + w) return null;
          final idx = (((pos.dx - leftPad) / w) * (points.length - 1))
              .round()
              .clamp(0, points.length - 1);
          final pt = points[idx];
          return ChartHoverResult(
            anchor: pos,
            title: pt.date,
            rows: [
              (
                label: 'Alpha/yr',
                value: '${(pt.alphaAnnualized * 100).toStringAsFixed(2)}%',
                color: AppColors.accent,
              ),
              (
                label: 'R²',
                value: '${(pt.rSquared * 100).toStringAsFixed(1)}%',
                color: AppColors.positive,
              ),
            ],
          );
        },
      ),
    ),
    );
  }
}

class _RollingAlphaR2Painter extends CustomPainter {
  final List<RollingRegressionPoint> points;
  final Offset? hoverPos;
  final ChartType chartType;

  _RollingAlphaR2Painter(
    this.points,
    this.hoverPos, {
    this.chartType = ChartType.line,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 48.0;
    const rightPad = 46.0;
    const topPad = 12.0;
    const bottomPad = 24.0;
    final w = math.max(10.0, size.width - leftPad - rightPad);
    final h = math.max(10.0, size.height - topPad - bottomPad);

    double minA = 0.0;
    double maxA = 0.0;
    for (final p in points) {
      if (!p.alphaAnnualized.isFinite) continue;
      final aPct = (p.alphaAnnualized * 100.0).clamp(-200.0, 200.0);
      minA = math.min(minA, aPct);
      maxA = math.max(maxA, aPct);
    }
    final padA = math.max(2.0, (maxA - minA) * 0.12);
    minA -= padA;
    maxA += padA;

    double xFor(int idx) => leftPad + (idx / (points.length - 1)) * w;
    double yForAlpha(double pct) =>
        topPad + h - ((pct - minA) / math.max(0.1, maxA - minA)) * h;
    double yForR2(double r2) => topPad + h - r2.clamp(0.0, 1.0) * h;
    final zeroAlphaY = yForAlpha(0.0).clamp(topPad, topPad + h).toDouble();

    drawChartGridAndAxes(
      canvas: canvas,
      leftPad: leftPad,
      topPad: topPad,
      chartW: w,
      chartH: h,
      minY: minA,
      maxY: maxA,
      formatY: (v) => '${v.toStringAsFixed(1)}%',
      xLabels: [for (final p in points) p.date],
    );

    for (final r2 in [0.0, 0.25, 0.5, 0.75, 1.0]) {
      final tp = TextPainter(
        text: TextSpan(
          text: '${(r2 * 100).toInt()}%',
          style: const TextStyle(color: AppColors.positive, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(leftPad + w + 6, yForR2(r2) - tp.height / 2));
    }

    final alphaPath = Path();
    final r2Path = Path();
    for (int i = 0; i < points.length; i++) {
      final x = xFor(i);
      final aPct = points[i].alphaAnnualized.isFinite
          ? (points[i].alphaAnnualized * 100.0).clamp(-200.0, 200.0)
          : 0.0;
      final ya = yForAlpha(aPct);
      final yr = yForR2(points[i].rSquared);
      if (i == 0) {
        alphaPath.moveTo(x, ya);
        r2Path.moveTo(x, yr);
      } else {
        alphaPath.lineTo(x, ya);
        r2Path.lineTo(x, yr);
      }
    }

    if (chartType == ChartType.barAndLine) {
      final barW = math.max(1.5, math.min(8.0, (w / points.length) * 0.7));
      for (int i = 0; i < points.length; i++) {
        final raw = points[i].alphaAnnualized;
        final aPct = raw.isFinite ? (raw * 100.0).clamp(-200.0, 200.0) : 0.0;
        final x = xFor(i);
        final ya = yForAlpha(aPct);
        canvas.drawRect(
          Rect.fromLTRB(
            x - barW / 2,
            math.min(zeroAlphaY, ya),
            x + barW / 2,
            math.max(zeroAlphaY, ya),
          ),
          Paint()
            ..color = (aPct >= 0 ? AppColors.accent : AppColors.negative)
                .withValues(alpha: 0.65),
        );
      }
    } else if (chartType == ChartType.areaAndLine) {
      final fill = Path.from(alphaPath)
        ..lineTo(xFor(points.length - 1), zeroAlphaY)
        ..lineTo(xFor(0), zeroAlphaY)
        ..close();
      canvas.save();
      canvas.clipRect(Rect.fromLTRB(leftPad, topPad, leftPad + w, zeroAlphaY));
      canvas.drawPath(
        fill,
        Paint()..color = AppColors.accent.withValues(alpha: 0.24),
      );
      canvas.restore();
      canvas.save();
      canvas.clipRect(
        Rect.fromLTRB(leftPad, zeroAlphaY, leftPad + w, topPad + h),
      );
      canvas.drawPath(
        fill,
        Paint()..color = AppColors.negative.withValues(alpha: 0.22),
      );
      canvas.restore();
      canvas.drawPath(
        alphaPath,
        Paint()
          ..color = AppColors.accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
    } else {
      canvas.drawPath(
        alphaPath,
        Paint()
          ..color = AppColors.accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
    }

    canvas.drawPath(
      r2Path,
      Paint()
        ..color = AppColors.positive
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );

    if (chartType == ChartType.barAndLine && points.length <= 48) {
      for (int i = 0; i < points.length; i++) {
        canvas.drawCircle(
          Offset(xFor(i), yForR2(points[i].rSquared)),
          2.6,
          Paint()..color = AppColors.positive,
        );
      }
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
  bool shouldRepaint(covariant _RollingAlphaR2Painter oldDelegate) => true;
}

/// Scatter plot of Predicted Excess Return (X) vs. Actual Excess Return (Y) with 45° fit line.
class ActualVsPredictedChart extends StatelessWidget {
  final List<double> actualExcess;
  final List<double> fitted;

  const ActualVsPredictedChart({
    super.key,
    required this.actualExcess,
    required this.fitted,
  });

  @override
  Widget build(BuildContext context) {
    if (actualExcess.length < 3) return const SizedBox(height: 200);
    final scope = DashboardCardSizeScope.maybeOf(context);
    return Semantics(
      container: true,
      image: true,
      label:
          'Actual versus predicted excess return scatter plot: '
          '${actualExcess.length} observations',
      child: InteractiveChartFrame(
        height: scope != null ? math.max(120.0, scope.height - 62.0) : 280,
      painterBuilder: (hoverPos) =>
          _ActualVsPredictedPainter(actualExcess, fitted, hoverPos),
      hitTest: (pos, size) {
        const leftPad = 48.0;
        const rightPad = 16.0;
        const topPad = 12.0;
        const bottomPad = 26.0;
        final w = math.max(10.0, size.width - leftPad - rightPad);
        final h = math.max(10.0, size.height - topPad - bottomPad);

        double absMax = 2.0;
        for (int i = 0; i < actualExcess.length; i++) {
          absMax = math.max(absMax, (actualExcess[i] * 100).abs());
          absMax = math.max(absMax, (fitted[i] * 100).abs());
        }
        absMax *= 1.1;

        double xFor(double pct) =>
            leftPad + ((pct + absMax) / (2 * absMax)) * w;
        double yFor(double pct) =>
            topPad + h - ((pct + absMax) / (2 * absMax)) * h;

        int? bestIdx;
        double bestDist = 18.0;
        for (int i = 0; i < actualExcess.length; i++) {
          final dx = xFor(fitted[i] * 100) - pos.dx;
          final dy = yFor(actualExcess[i] * 100) - pos.dy;
          final d = math.sqrt(dx * dx + dy * dy);
          if (d < bestDist) {
            bestDist = d;
            bestIdx = i;
          }
        }
        if (bestIdx == null) return null;
        return ChartHoverResult(
          anchor: pos,
          title: 'Observation #${bestIdx + 1}',
          rows: [
            (
              label: 'Actual',
              value: '${(actualExcess[bestIdx] * 100).toStringAsFixed(2)}%',
              color: AppColors.accent,
            ),
            (
              label: 'Predicted',
              value: '${(fitted[bestIdx] * 100).toStringAsFixed(2)}%',
              color: AppColors.warning,
            ),
          ],
        );
      },
    ),
    );
  }
}

class _ActualVsPredictedPainter extends CustomPainter {
  final List<double> actual;
  final List<double> fitted;
  final Offset? hoverPos;

  _ActualVsPredictedPainter(this.actual, this.fitted, this.hoverPos);

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 48.0;
    const rightPad = 16.0;
    const topPad = 12.0;
    const bottomPad = 26.0;
    final w = math.max(10.0, size.width - leftPad - rightPad);
    final h = math.max(10.0, size.height - topPad - bottomPad);

    double absMax = 2.0;
    for (int i = 0; i < actual.length; i++) {
      absMax = math.max(absMax, (actual[i] * 100).abs());
      absMax = math.max(absMax, (fitted[i] * 100).abs());
    }
    absMax *= 1.1;

    double xFor(double pct) => leftPad + ((pct + absMax) / (2 * absMax)) * w;
    double yFor(double pct) => topPad + h - ((pct + absMax) / (2 * absMax)) * h;

    drawChartGridAndAxes(
      canvas: canvas,
      leftPad: leftPad,
      topPad: topPad,
      chartW: w,
      chartH: h,
      minY: -absMax,
      maxY: absMax,
      formatY: (v) => '${v.toStringAsFixed(0)}%',
      xLabels: [
        for (int i = 0; i < 5; i++)
          '${(-absMax + 2 * absMax * (i / 4)).toStringAsFixed(0)}%',
      ],
    );

    canvas.drawLine(
      Offset(xFor(0), topPad),
      Offset(xFor(0), topPad + h),
      Paint()
        ..color = AppColors.border.withValues(alpha: 0.6)
        ..strokeWidth = 1,
    );

    canvas.drawLine(
      Offset(xFor(-absMax), yFor(-absMax)),
      Offset(xFor(absMax), yFor(absMax)),
      Paint()
        ..color = AppColors.warning.withValues(alpha: 0.75)
        ..strokeWidth = 1.6,
    );

    final dotPaint = Paint()..color = AppColors.accent.withValues(alpha: 0.72);
    for (int i = 0; i < actual.length; i++) {
      canvas.drawCircle(
        Offset(xFor(fitted[i] * 100), yFor(actual[i] * 100)),
        3.2,
        dotPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ActualVsPredictedPainter oldDelegate) => true;
}

class OverlayLineSeries {
  final String label;
  final Color color;
  final List<String> dates;
  final List<double> values;

  const OverlayLineSeries({
    required this.label,
    required this.color,
    required this.dates,
    required this.values,
  });
}

const overlayPalette = [
  Color(0xFF38BDF8), // Cyan
  Color(0xFF34D399), // Emerald
  Color(0xFFFBBF24), // Amber
  Color(0xFFA855F7), // Purple
  Color(0xFFF43F5E), // Rose
  Color(0xFF06B6D4), // Teal
];

/// Multi-fund overlay line chart with 5-tick axes and hover tooltips.
String _formatCompactOverlayValue(
  double v,
  String suffix, {
  bool axis = false,
  String prefix = '',
}) {
  if (suffix.isEmpty) {
    final av = v.abs();
    final sign = v < 0 ? '-' : '';
    if (av >= 1e9) return '$sign$prefix${(av / 1e9).toStringAsFixed(2)}B';
    if (av >= 1e6) return '$sign$prefix${(av / 1e6).toStringAsFixed(2)}M';
    if (av >= 1e4) return '$sign$prefix${(av / 1e3).toStringAsFixed(1)}k';
    if (av >= 1000) return '$sign$prefix${(av / 1e3).toStringAsFixed(2)}k';
    return '$sign$prefix${av.toStringAsFixed(axis ? 0 : 2)}';
  }
  return '${v.toStringAsFixed(axis ? 1 : 2)}$suffix';
}

class MultiSeriesLineChart extends StatelessWidget {
  final List<OverlayLineSeries> series;
  final String unitPrefix;
  final String unitSuffix;
  final bool sortDates;
  final double height;
  final String? storageId;
  final bool showTypeSwitcher;

  const MultiSeriesLineChart({
    super.key,
    required this.series,
    this.unitPrefix = '',
    this.unitSuffix = '%',
    this.sortDates = true,
    this.height = 300,
    this.storageId,
    this.showTypeSwitcher = true,
  });

  @override
  Widget build(BuildContext context) {
    final valid = series.where((s) => s.values.length >= 2).toList();
    if (valid.isEmpty) {
      return const SizedBox(
        height: 180,
        child: Center(
          child: Text(
            'Insufficient history for overlay.',
            style: TextStyle(color: AppColors.textSecondary),
          ),
        ),
      );
    }

    final dateSet = <String>{};
    final dateValueMaps = <Map<String, double>>[];
    for (final s in valid) {
      dateSet.addAll(s.dates);
      dateValueMaps.add({
        for (int i = 0; i < s.dates.length; i++) s.dates[i]: s.values[i],
      });
    }
    final allDates = dateSet.toList();
    if (sortDates) allDates.sort();

    final frameHeight = DashboardCardSizeScope.maybeOf(context) != null
        ? math.max(100.0, DashboardCardSizeScope.maybeOf(context)!.height - 78.0)
        : height;

    final latestSummaries = [
      for (final s in valid.take(4))
        '${s.label} $unitPrefix${s.values.last.toStringAsFixed(1)}$unitSuffix',
    ].join(', ');
    final dateRange = allDates.length >= 2
        ? '${allDates.first} to ${allDates.last}'
        : '';
    return Semantics(
      container: true,
      image: true,
      label:
          'Time series chart (${valid.length} series${dateRange.isNotEmpty ? ', $dateRange' : ''}): '
          '$latestSummaries',
      child: SwitchableChartHost(
        shape: ChartDataShape.timeSeries,
        allowed: const [
          ChartType.line,
          ChartType.area,
          ChartType.steppedLine,
          ChartType.column,
        ],
        defaultType: ChartType.line,
        storageId: storageId,
        showSwitcher: showTypeSwitcher,
        headerSpacing: 12,
      leadingHeader: Wrap(
        spacing: 14,
        runSpacing: 6,
        children: valid
            .map((s) => _SimpleLegend(color: s.color, label: s.label))
            .toList(),
      ),
      builder: (_, type) => InteractiveChartFrame(
        height: frameHeight,
        painterBuilder: (hoverPos) => _MultiSeriesPainter(
          valid,
          allDates,
          unitPrefix,
          unitSuffix,
          hoverPos,
          chartType: type,
        ),
        hitTest: (pos, size) {
          const leftPad = 56.0;
          const rightPad = 16.0;
          final w = math.max(10.0, size.width - leftPad - rightPad);
          if (allDates.length < 2 ||
              pos.dx < leftPad ||
              pos.dx > leftPad + w) {
            return null;
          }
          final idx = (((pos.dx - leftPad) / w) * (allDates.length - 1))
              .round()
              .clamp(0, allDates.length - 1);
          final date = allDates[idx];
          final entries = [
            for (int i = 0; i < valid.length; i++)
              if (dateValueMaps[i].containsKey(date))
                (
                  label: valid[i].label,
                  numVal: dateValueMaps[i][date]!,
                  color: valid[i].color,
                ),
          ]..sort((a, b) => b.numVal.compareTo(a.numVal));
          return ChartHoverResult(
            anchor: pos,
            title: date,
            rows: [
              for (final e in entries)
                (
                  label: e.label,
                  value: _formatCompactOverlayValue(
                    e.numVal,
                    unitSuffix,
                    prefix: unitPrefix,
                  ),
                  color: e.color,
                ),
            ],
          );
        },
      ),
    ),
    );
  }
}

class _MultiSeriesPainter extends CustomPainter {
  final List<OverlayLineSeries> series;
  final List<String> allDates;
  final String unitPrefix;
  final String unitSuffix;
  final Offset? hoverPos;
  final ChartType chartType;

  _MultiSeriesPainter(
    this.series,
    this.allDates,
    this.unitPrefix,
    this.unitSuffix,
    this.hoverPos, {
    this.chartType = ChartType.line,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (allDates.length < 2) return;
    const leftPad = 56.0;
    const rightPad = 16.0;
    const topPad = 12.0;
    const bottomPad = 24.0;
    final w = math.max(10.0, size.width - leftPad - rightPad);
    final h = math.max(10.0, size.height - topPad - bottomPad);

    final dateToIdx = {
      for (int i = 0; i < allDates.length; i++) allDates[i]: i,
    };

    double minY = chartType == ChartType.column ? 0.0 : series.first.values.first;
    double maxY = chartType == ChartType.column ? 0.0 : series.first.values.first;
    for (final s in series) {
      for (final v in s.values) {
        minY = math.min(minY, v);
        maxY = math.max(maxY, v);
      }
    }
    final rawMinY = minY;
    final pad = math.max(0.5, (maxY - minY) * 0.10);
    minY = rawMinY >= 0 ? math.max(0.0, minY - pad) : minY - pad;
    maxY += pad;

    double xForDate(String d) =>
        leftPad + ((dateToIdx[d] ?? 0) / (allDates.length - 1)) * w;
    double yFor(double v) =>
        topPad + h - ((v - minY) / math.max(0.01, maxY - minY)) * h;
    final baseY = yFor(0.0).clamp(topPad, topPad + h).toDouble();

    drawChartGridAndAxes(
      canvas: canvas,
      leftPad: leftPad,
      topPad: topPad,
      chartW: w,
      chartH: h,
      minY: minY,
      maxY: maxY,
      formatY: (v) => _formatCompactOverlayValue(
        v,
        unitSuffix,
        axis: true,
        prefix: unitPrefix,
      ),
      xLabels: allDates,
    );

    if (chartType == ChartType.column) {
      final slotW = w / math.max(1, allDates.length - 1);
      final groupW = math.max(1.8, math.min(28.0, slotW * 0.78));
      final barW = math.max(1.0, groupW / math.max(1, series.length));
      for (int si = 0; si < series.length; si++) {
        final s = series[si];
        final paint = Paint()..color = s.color.withValues(alpha: 0.85);
        final offset = (si - (series.length - 1) / 2.0) * barW;
        for (int i = 0; i < s.values.length; i++) {
          final cx = xForDate(s.dates[i]) + offset;
          final vy = yFor(s.values[i]);
          canvas.drawRect(
            Rect.fromLTRB(
              cx - barW * 0.45,
              math.min(baseY, vy),
              cx + barW * 0.45,
              math.max(baseY, vy),
            ),
            paint,
          );
        }
      }
    } else {
      final areaAlpha = series.length <= 1 ? 0.24 : 0.13;
      for (final s in series) {
        final path = Path();
        double? firstX;
        double? lastX;
        double? prevY;
        for (int i = 0; i < s.values.length; i++) {
          final x = xForDate(s.dates[i]);
          final y = yFor(s.values[i]);
          if (i == 0) {
            path.moveTo(x, y);
            firstX = x;
          } else if (chartType == ChartType.steppedLine && prevY != null) {
            path.lineTo(x, prevY);
            path.lineTo(x, y);
          } else {
            path.lineTo(x, y);
          }
          lastX = x;
          prevY = y;
        }
        if (chartType == ChartType.area && firstX != null && lastX != null) {
          final fill = Path.from(path)
            ..lineTo(lastX, baseY)
            ..lineTo(firstX, baseY)
            ..close();
          canvas.drawPath(
            fill,
            Paint()..color = s.color.withValues(alpha: areaAlpha),
          );
        }
        canvas.drawPath(
          path,
          Paint()
            ..color = s.color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0,
        );
      }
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
  bool shouldRepaint(covariant _MultiSeriesPainter oldDelegate) => true;
}

class GroupedExposureFund {
  final String ticker;
  final Color color;
  final Map<String, double> betasByFactorKey;

  const GroupedExposureFund({
    required this.ticker,
    required this.color,
    required this.betasByFactorKey,
  });
}

/// Grouped horizontal bar chart comparing factor betas across multiple funds.
class GroupedExposureChart extends StatelessWidget {
  final List<({String key, String symbol})> factors;
  final List<GroupedExposureFund> funds;
  final String? storageId;
  final bool showTypeSwitcher;

  const GroupedExposureChart({
    super.key,
    required this.factors,
    required this.funds,
    this.storageId,
    this.showTypeSwitcher = true,
  });

  @override
  Widget build(BuildContext context) {
    if (factors.isEmpty || funds.isEmpty) return const SizedBox(height: 160);
    final allowed = [
      ChartType.groupedBar,
      ChartType.dumbbell,
      if (factors.length >= 3) ChartType.radar,
    ];
    final scope = DashboardCardSizeScope.maybeOf(context);
    final defaultHeight = math.max(
      180.0,
      factors.length * (funds.length * 14.0 + 22.0) + 28.0,
    );
    final height = scope != null
        ? math.max(130.0, scope.height - 78.0)
        : defaultHeight;
    final radarHeight = scope != null
        ? math.max(160.0, scope.height - 78.0)
        : 270.0;
    final dumbbellHeight = scope != null
        ? math.max(130.0, scope.height - 78.0)
        : math.max(180.0, factors.length * 38.0 + 32.0);
    return Semantics(
      container: true,
      image: true,
      label:
          'Grouped factor exposure chart: ${funds.map((f) => f.ticker).join(', ')} '
          'across ${factors.map((f) => f.symbol).join(', ')}',
      child: SwitchableChartHost(
        shape: ChartDataShape.comparison,
        allowed: allowed,
        defaultType: ChartType.groupedBar,
        storageId: storageId,
        showSwitcher: showTypeSwitcher,
        headerSpacing: 10,
      leadingHeader: Wrap(
        spacing: 14,
        runSpacing: 6,
        children: funds
            .map((f) => _SimpleLegend(color: f.color, label: f.ticker))
            .toList(),
      ),
      builder: (_, type) {
        if (type == ChartType.radar && factors.length >= 3) {
          return InteractiveChartFrame(
            height: radarHeight,
            painterBuilder: (hoverPos) => _FactorRadarPainter(
              labels: [for (final f in factors) f.symbol],
              series: [
                for (final fund in funds)
                  (
                    color: fund.color,
                    values: [
                      for (final fac in factors)
                        fund.betasByFactorKey[fac.key] ?? 0.0,
                    ],
                  ),
              ],
              hoverPos: hoverPos,
            ),
            hitTest: (pos, size) {
              final gIdx = _radarNearestSpoke(pos, size, factors.length);
              if (gIdx == null) return null;
              final fac = factors[gIdx];
              return ChartHoverResult(
                anchor: pos,
                title: '${fac.symbol} Loadings',
                rows: [
                  for (final f in funds)
                    (
                      label: f.ticker,
                      value: (f.betasByFactorKey[fac.key] ?? 0.0)
                          .toStringAsFixed(3),
                      color: f.color,
                    ),
                ],
              );
            },
          );
        }

        return InteractiveChartFrame(
          height: type == ChartType.dumbbell ? dumbbellHeight : height,
          painterBuilder: (_) => _GroupedExposurePainter(
            factors,
            funds,
            dumbbell: type == ChartType.dumbbell,
          ),
          hitTest: (pos, size) {
            const topPad = 10.0;
            const bottomPad = 22.0;
            final h = math.max(10.0, size.height - topPad - bottomPad);
            final gIdx = (((pos.dy - topPad) / h) * factors.length).floor();
            if (gIdx < 0 || gIdx >= factors.length) return null;
            final fac = factors[gIdx];
            return ChartHoverResult(
              anchor: pos,
              title: '${fac.symbol} Loadings',
              rows: [
                for (final f in funds)
                  (
                    label: f.ticker,
                    value: (f.betasByFactorKey[fac.key] ?? 0.0).toStringAsFixed(
                      3,
                    ),
                    color: f.color,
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

class _GroupedExposurePainter extends CustomPainter {
  final List<({String key, String symbol})> factors;
  final List<GroupedExposureFund> funds;
  final bool dumbbell;

  _GroupedExposurePainter(this.factors, this.funds, {this.dumbbell = false});

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 76.0;
    const rightPad = 48.0;
    const topPad = 10.0;
    const bottomPad = 22.0;
    final w = math.max(10.0, size.width - leftPad - rightPad);
    final h = math.max(10.0, size.height - topPad - bottomPad);

    double minV = 0.0;
    double maxV = 0.0;
    for (final f in funds) {
      for (final fac in factors) {
        final v = f.betasByFactorKey[fac.key] ?? 0.0;
        minV = math.min(minV, v);
        maxV = math.max(maxV, v);
      }
    }
    final absMax = math.max(0.5, math.max(minV.abs(), maxV.abs()) * 1.15);
    final rMin = minV < 0 ? -absMax : 0.0;
    final rMax = absMax;
    double xFor(double v) => leftPad + ((v - rMin) / (rMax - rMin)) * w;
    final zeroX = xFor(0.0);

    final gridPaint = Paint()
      ..color = AppColors.border.withValues(alpha: 0.35)
      ..strokeWidth = 1;
    for (int i = 0; i < 5; i++) {
      final v = rMin + (rMax - rMin) * (i / 4);
      final x = xFor(v);
      canvas.drawLine(Offset(x, topPad), Offset(x, topPad + h), gridPaint);
      final tp = TextPainter(
        text: TextSpan(
          text: v.toStringAsFixed(1),
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(x - tp.width / 2, topPad + h + 4));
    }

    canvas.drawLine(
      Offset(zeroX, topPad),
      Offset(zeroX, topPad + h),
      Paint()
        ..color = AppColors.border
        ..strokeWidth = 1.2,
    );

    final groupH = h / factors.length;
    final barH = math.min(12.0, (groupH - 10.0) / funds.length);

    for (int g = 0; g < factors.length; g++) {
      final fac = factors[g];
      final gTop = topPad + g * groupH;
      final cy = gTop + groupH / 2;

      final lbl = TextPainter(
        text: TextSpan(
          text: fac.symbol,
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      lbl.paint(canvas, Offset(leftPad - lbl.width - 10, cy - lbl.height / 2));

      if (dumbbell) {
        final xs = [
          for (final f in funds) xFor(f.betasByFactorKey[fac.key] ?? 0.0),
        ];
        final minX = xs.reduce(math.min);
        final maxX = xs.reduce(math.max);
        canvas.drawLine(
          Offset(minX, cy),
          Offset(maxX, cy),
          Paint()
            ..color = AppColors.border.withValues(alpha: 0.9)
            ..strokeWidth = 2.6
            ..strokeCap = StrokeCap.round,
        );
        for (int i = 0; i < funds.length; i++) {
          canvas.drawCircle(
            Offset(xs[i], cy),
            5.2,
            Paint()..color = funds[i].color,
          );
          canvas.drawCircle(
            Offset(xs[i], cy),
            5.2,
            Paint()
              ..color = AppColors.surfaceElevated
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.2,
          );
        }
      } else {
        for (int i = 0; i < funds.length; i++) {
          final v = funds[i].betasByFactorKey[fac.key] ?? 0.0;
          final y = gTop + 6.0 + i * (barH + 2.0);
          final endX = xFor(v);
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTRB(
                math.min(zeroX, endX),
                y,
                math.max(zeroX, endX),
                y + barH,
              ),
              const Radius.circular(3),
            ),
            Paint()..color = funds[i].color,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _GroupedExposurePainter oldDelegate) => true;
}

int? _radarNearestSpoke(Offset pos, Size size, int count) {
  if (count < 3) return null;
  final center = Offset(size.width / 2, size.height / 2);
  final radius = math.min(size.width, size.height) * 0.36;
  final dx = pos.dx - center.dx;
  final dy = pos.dy - center.dy;
  final dist = math.sqrt(dx * dx + dy * dy);
  if (dist > radius * 1.28) return null;
  var angle = math.atan2(dy, dx) + math.pi / 2;
  if (angle < 0) angle += 2 * math.pi;
  final sector = (2 * math.pi) / count;
  return ((angle + sector / 2) / sector).floor() % count;
}

class _FactorRadarPainter extends CustomPainter {
  final List<String> labels;
  final List<({Color color, List<double> values})> series;
  final Offset? hoverPos;

  _FactorRadarPainter({
    required this.labels,
    required this.series,
    this.hoverPos,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final n = labels.length;
    if (n < 3 || series.isEmpty) return;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.max(36.0, math.min(size.width, size.height) * 0.36);

    double minV = 0.0;
    double maxV = 0.0;
    for (final s in series) {
      for (final v in s.values) {
        minV = math.min(minV, v);
        maxV = math.max(maxV, v);
      }
    }
    final hasNeg = minV < 0;
    final absMax = math.max(0.5, math.max(minV.abs(), maxV.abs()) * 1.15);
    final rMin = hasNeg ? -absMax : 0.0;
    final rMax = absMax;
    final span = math.max(0.01, rMax - rMin);

    double angleAt(int i) => -math.pi / 2 + (2 * math.pi * i) / n;
    double radFor(double v) =>
        ((v - rMin) / span).clamp(0.0, 1.0) * radius;

    final gridPaint = Paint()
      ..color = AppColors.border.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    for (final frac in [0.25, 0.5, 0.75, 1.0]) {
      final poly = Path();
      for (int i = 0; i < n; i++) {
        final a = angleAt(i);
        final pt = Offset(
          center.dx + math.cos(a) * radius * frac,
          center.dy + math.sin(a) * radius * frac,
        );
        if (i == 0) {
          poly.moveTo(pt.dx, pt.dy);
        } else {
          poly.lineTo(pt.dx, pt.dy);
        }
      }
      poly.close();
      canvas.drawPath(poly, gridPaint);
    }

    if (hasNeg) {
      final zeroR = radFor(0.0);
      canvas.drawCircle(
        center,
        zeroR,
        Paint()
          ..color = AppColors.border.withValues(alpha: 0.9)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
    }

    final hoveredIdx =
        hoverPos != null ? _radarNearestSpoke(hoverPos!, size, n) : null;

    for (int i = 0; i < n; i++) {
      final a = angleAt(i);
      final end = Offset(
        center.dx + math.cos(a) * radius,
        center.dy + math.sin(a) * radius,
      );
      canvas.drawLine(
        center,
        end,
        Paint()
          ..color = i == hoveredIdx
              ? AppColors.accent.withValues(alpha: 0.7)
              : AppColors.border.withValues(alpha: 0.45)
          ..strokeWidth = i == hoveredIdx ? 1.5 : 1.0,
      );

      final tp = TextPainter(
        text: TextSpan(
          text: labels[i],
          style: TextStyle(
            color: i == hoveredIdx
                ? AppColors.textPrimary
                : AppColors.textSecondary,
            fontSize: 10.5,
            fontWeight: i == hoveredIdx ? FontWeight.w700 : FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final rawLx = center.dx + math.cos(a) * (radius + 14) - tp.width / 2;
      final rawLy = center.dy + math.sin(a) * (radius + 14) - tp.height / 2;
      final lx = rawLx.clamp(2.0, math.max(2.0, size.width - tp.width - 2.0));
      final ly = rawLy.clamp(2.0, math.max(2.0, size.height - tp.height - 2.0));
      tp.paint(canvas, Offset(lx.toDouble(), ly.toDouble()));
    }

    final scaleText = hasNeg
        ? '0 ring · ±${absMax.toStringAsFixed(1)}'
        : 'max ${absMax.toStringAsFixed(1)}';
    final scaleTp = TextPainter(
      text: TextSpan(
        text: scaleText,
        style: const TextStyle(color: AppColors.textMuted, fontSize: 9.5),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    scaleTp.paint(canvas, Offset(8, size.height - scaleTp.height - 4));

    final fillAlpha = series.length <= 1 ? 0.22 : 0.12;
    for (final s in series) {
      final path = Path();
      final pts = <Offset>[];
      for (int i = 0; i < n; i++) {
        final a = angleAt(i);
        final r = radFor(i < s.values.length ? s.values[i] : 0.0);
        final pt = Offset(center.dx + math.cos(a) * r, center.dy + math.sin(a) * r);
        pts.add(pt);
        if (i == 0) {
          path.moveTo(pt.dx, pt.dy);
        } else {
          path.lineTo(pt.dx, pt.dy);
        }
      }
      path.close();
      canvas.drawPath(path, Paint()..color = s.color.withValues(alpha: fillAlpha));
      canvas.drawPath(
        path,
        Paint()
          ..color = s.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
      for (final pt in pts) {
        canvas.drawCircle(pt, 3.2, Paint()..color = s.color);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _FactorRadarPainter oldDelegate) => true;
}
