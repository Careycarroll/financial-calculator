import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../engine/factor_engine.dart';
import '../theme/app_theme.dart';
import 'chart_interaction.dart';
import 'customizable_dashboard_grid.dart';

class FactorLoadingsChart extends StatelessWidget {
  final List<FactorLoadingResult> loadings;

  const FactorLoadingsChart({super.key, required this.loadings});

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

    final height = math.max(160.0, loadings.length * 42.0 + 36.0);
    return InteractiveChartFrame(
      height: height,
      painterBuilder: (hoverPos) => _FactorLoadingsPainter(loadings, hoverPos),
      hitTest: (pos, size) {
        const topPad = 14.0;
        const bottomPad = 24.0;
        final chartH = math.max(10.0, size.height - topPad - bottomPad);
        final idx = (((pos.dy - topPad) / chartH) * loadings.length).floor();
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
  }
}

class _FactorLoadingsPainter extends CustomPainter {
  final List<FactorLoadingResult> loadings;
  final Offset? hoverPos;

  _FactorLoadingsPainter(this.loadings, this.hoverPos);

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
      final rect = Rect.fromLTRB(
        math.min(zeroX, endX),
        topY,
        math.max(zeroX, endX),
        topY + barHeight,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(4)),
        Paint()..color = colorFromHex(l.colorHex),
      );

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
      final valX = l.beta >= 0 ? endX + 6 : endX - valPainter.width - 6;
      valPainter.paint(canvas, Offset(valX, centerY - valPainter.height / 2));
    }
  }

  @override
  bool shouldRepaint(covariant _FactorLoadingsPainter oldDelegate) => true;
}

class RollingLoadingsChart extends StatelessWidget {
  final List<RollingRegressionPoint> points;
  final List<FactorLoadingResult> factorMeta;

  const RollingLoadingsChart({
    super.key,
    required this.points,
    required this.factorMeta,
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 14,
          runSpacing: 6,
          children: factorMeta.map((f) {
            return _SimpleLegend(
              color: colorFromHex(f.colorHex),
              label: f.symbol,
            );
          }).toList(),
        ),
        const SizedBox(height: 12),
        InteractiveChartFrame(
          height: 260,
          painterBuilder: (hoverPos) =>
              _RollingLoadingsPainter(points, factorMeta, hoverPos),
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
      ],
    );
  }
}

class _RollingLoadingsPainter extends CustomPainter {
  final List<RollingRegressionPoint> points;
  final List<FactorLoadingResult> factorMeta;
  final Offset? hoverPos;

  _RollingLoadingsPainter(this.points, this.factorMeta, this.hoverPos);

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

    for (final f in factorMeta) {
      final path = Path();
      for (int i = 0; i < points.length; i++) {
        final v = points[i].loadings[f.key] ?? 0.0;
        final dx = xFor(i);
        final dy = yFor(v);
        if (i == 0) {
          path.moveTo(dx, dy);
        } else {
          path.lineTo(dx, dy);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = colorFromHex(f.colorHex)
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

  const CumulativeAttributionChart({
    super.key,
    required this.dates,
    required this.actualExcess,
    required this.fitted,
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

  const ResidualsTimeSeriesChart({
    super.key,
    required this.dates,
    required this.residuals,
  });

  @override
  Widget build(BuildContext context) {
    if (residuals.length < 2) return const SizedBox(height: 160);
    return InteractiveChartFrame(
      height: 220,
      painterBuilder: (hoverPos) =>
          _ResidualsPainter(dates, residuals, hoverPos),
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
    );
  }
}

class _ResidualsPainter extends CustomPainter {
  final List<String> dates;
  final List<double> residuals;
  final Offset? hoverPos;

  _ResidualsPainter(this.dates, this.residuals, this.hoverPos);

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

  const RollingAlphaR2Chart({super.key, required this.points});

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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Wrap(
          spacing: 16,
          children: [
            _SimpleLegend(
              color: AppColors.accent,
              label: 'Rolling Alpha (%/yr)',
            ),
            _SimpleLegend(color: AppColors.positive, label: 'Rolling R² (%)'),
          ],
        ),
        const SizedBox(height: 12),
        InteractiveChartFrame(
          height: 260,
          painterBuilder: (hoverPos) =>
              _RollingAlphaR2Painter(points, hoverPos),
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
      ],
    );
  }
}

class _RollingAlphaR2Painter extends CustomPainter {
  final List<RollingRegressionPoint> points;
  final Offset? hoverPos;

  _RollingAlphaR2Painter(this.points, this.hoverPos);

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
      final ya = yForAlpha(points[i].alphaAnnualized * 100.0);
      final yr = yForR2(points[i].rSquared);
      if (i == 0) {
        alphaPath.moveTo(x, ya);
        r2Path.moveTo(x, yr);
      } else {
        alphaPath.lineTo(x, ya);
        r2Path.lineTo(x, yr);
      }
    }

    canvas.drawPath(
      r2Path,
      Paint()
        ..color = AppColors.positive
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8,
    );
    canvas.drawPath(
      alphaPath,
      Paint()
        ..color = AppColors.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );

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
    return InteractiveChartFrame(
      height: 280,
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

  const MultiSeriesLineChart({
    super.key,
    required this.series,
    this.unitPrefix = '',
    this.unitSuffix = '%',
    this.sortDates = true,
    this.height = 300,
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 14,
          runSpacing: 6,
          children: valid
              .map((s) => _SimpleLegend(color: s.color, label: s.label))
              .toList(),
        ),
        const SizedBox(height: 12),
        InteractiveChartFrame(
          height: DashboardCardSizeScope.maybeOf(context) != null
              ? math.max(100.0, DashboardCardSizeScope.maybeOf(context)!.height - 78.0)
              : height,
          painterBuilder: (hoverPos) => _MultiSeriesPainter(
            valid,
            allDates,
            unitPrefix,
            unitSuffix,
            hoverPos,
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
      ],
    );
  }
}

class _MultiSeriesPainter extends CustomPainter {
  final List<OverlayLineSeries> series;
  final List<String> allDates;
  final String unitPrefix;
  final String unitSuffix;
  final Offset? hoverPos;

  _MultiSeriesPainter(
    this.series,
    this.allDates,
    this.unitPrefix,
    this.unitSuffix,
    this.hoverPos,
  );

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

    double minY = series.first.values.first;
    double maxY = series.first.values.first;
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

    for (final s in series) {
      final path = Path();
      for (int i = 0; i < s.values.length; i++) {
        final pt = Offset(xForDate(s.dates[i]), yFor(s.values[i]));
        if (i == 0) {
          path.moveTo(pt.dx, pt.dy);
        } else {
          path.lineTo(pt.dx, pt.dy);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = s.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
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

  const GroupedExposureChart({
    super.key,
    required this.factors,
    required this.funds,
  });

  @override
  Widget build(BuildContext context) {
    if (factors.isEmpty || funds.isEmpty) return const SizedBox(height: 160);
    final height = math.max(
      180.0,
      factors.length * (funds.length * 14.0 + 22.0) + 28.0,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 14,
          runSpacing: 6,
          children: funds
              .map((f) => _SimpleLegend(color: f.color, label: f.ticker))
              .toList(),
        ),
        const SizedBox(height: 10),
        InteractiveChartFrame(
          height: height,
          painterBuilder: (hoverPos) => _GroupedExposurePainter(factors, funds),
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
        ),
      ],
    );
  }
}

class _GroupedExposurePainter extends CustomPainter {
  final List<({String key, String symbol})> factors;
  final List<GroupedExposureFund> funds;

  _GroupedExposurePainter(this.factors, this.funds);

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
      lbl.paint(
        canvas,
        Offset(leftPad - lbl.width - 10, gTop + groupH / 2 - lbl.height / 2),
      );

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

  @override
  bool shouldRepaint(covariant _GroupedExposurePainter oldDelegate) => true;
}
