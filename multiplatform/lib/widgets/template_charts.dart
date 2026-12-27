import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'chart_interaction.dart';
import 'customizable_dashboard_grid.dart';

class FrontierPoint {
  final String label;
  final double risk;
  final double ret;
  final bool isPortfolio;

  const FrontierPoint({
    required this.label,
    required this.risk,
    required this.ret,
    this.isPortfolio = false,
  });
}

/// Scatter + curve CustomPainter for Efficient Frontier / SML / CAPM previews.
class EfficientFrontierChart extends StatelessWidget {
  final List<FrontierPoint> frontierCurve;
  final List<FrontierPoint> assets;

  const EfficientFrontierChart({
    super.key,
    required this.frontierCurve,
    required this.assets,
  });

  @override
  Widget build(BuildContext context) {
    final all = [...frontierCurve, ...assets];
    if (all.isEmpty) {
      return const SizedBox(height: 240);
    }

    double minX = all.first.risk;
    double maxX = all.first.risk;
    double minY = all.first.ret;
    double maxY = all.first.ret;
    for (final p in all) {
      minX = math.min(minX, p.risk);
      maxX = math.max(maxX, p.risk);
      minY = math.min(minY, p.ret);
      maxY = math.max(maxY, p.ret);
    }
    minX = math.max(0.0, minX - 2.0);
    maxX += 2.0;
    minY = math.max(0.0, minY - 2.0);
    maxY += 2.0;

    final scope = DashboardCardSizeScope.maybeOf(context);
    final chartHeight = scope != null
        ? math.max(110.0, scope.height - 56.0)
        : 320.0;

    return Semantics(
      container: true,
      image: true,
      label:
          'Efficient frontier chart: ${frontierCurve.length} frontier points, '
          '${assets.length} asset(s), volatility ${minX.toStringAsFixed(1)}% to ${maxX.toStringAsFixed(1)}%, '
          'return ${minY.toStringAsFixed(1)}% to ${maxY.toStringAsFixed(1)}%',
      child: InteractiveChartFrame(
      height: chartHeight,
      painterBuilder: (_) =>
          _FrontierPainter(frontierCurve, assets, minX, maxX, minY, maxY),
      hitTest: (pos, size) {
        const leftPad = 52.0;
        const rightPad = 24.0;
        const topPad = 14.0;
        const bottomPad = 28.0;
        final w = math.max(10.0, size.width - leftPad - rightPad);
        final h = math.max(10.0, size.height - topPad - bottomPad);

        double xFor(double x) =>
            leftPad + ((x - minX) / math.max(0.1, maxX - minX)) * w;
        double yFor(double y) =>
            topPad + h - ((y - minY) / math.max(0.1, maxY - minY)) * h;

        FrontierPoint? best;
        double bestDist = 24.0;
        for (final p in all) {
          final dx = xFor(p.risk) - pos.dx;
          final dy = yFor(p.ret) - pos.dy;
          final d = math.sqrt(dx * dx + dy * dy);
          if (d < bestDist) {
            bestDist = d;
            best = p;
          }
        }
        if (best == null) return null;
        return ChartHoverResult(
          anchor: pos,
          title: best.label.isEmpty ? 'Frontier Portfolio' : best.label,
          rows: [
            (
              label: 'Expected Return',
              value: '${best.ret.toStringAsFixed(2)}%',
              color: best.isPortfolio ? AppColors.positive : AppColors.warning,
            ),
            (
              label: 'Volatility (σ)',
              value: '${best.risk.toStringAsFixed(2)}%',
              color: AppColors.accent,
            ),
          ],
        );
      },
    ),
    );
  }
}

class _FrontierPainter extends CustomPainter {
  final List<FrontierPoint> frontierCurve;
  final List<FrontierPoint> assets;
  final double minX;
  final double maxX;
  final double minY;
  final double maxY;

  _FrontierPainter(
    this.frontierCurve,
    this.assets,
    this.minX,
    this.maxX,
    this.minY,
    this.maxY,
  );

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 52.0;
    const rightPad = 24.0;
    const topPad = 14.0;
    const bottomPad = 28.0;

    final w = math.max(10.0, size.width - leftPad - rightPad);
    final h = math.max(10.0, size.height - topPad - bottomPad);

    double xFor(double x) =>
        leftPad + ((x - minX) / math.max(0.1, maxX - minX)) * w;
    double yFor(double y) =>
        topPad + h - ((y - minY) / math.max(0.1, maxY - minY)) * h;

    drawChartGridAndAxes(
      canvas: canvas,
      leftPad: leftPad,
      topPad: topPad,
      chartW: w,
      chartH: h,
      minY: minY,
      maxY: maxY,
      formatY: (v) => '${v.toStringAsFixed(1)}%',
      xLabels: [
        for (int i = 0; i < 5; i++)
          '${(minX + (maxX - minX) * (i / 4)).toStringAsFixed(1)}%',
      ],
    );

    if (frontierCurve.length >= 2) {
      final path = Path();
      for (int i = 0; i < frontierCurve.length; i++) {
        final pt = Offset(
          xFor(frontierCurve[i].risk),
          yFor(frontierCurve[i].ret),
        );
        if (i == 0) {
          path.moveTo(pt.dx, pt.dy);
        } else {
          path.lineTo(pt.dx, pt.dy);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = AppColors.accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
    }

    final placed = <Rect>[];
    for (final a in assets) {
      final pt = Offset(xFor(a.risk), yFor(a.ret));
      canvas.drawCircle(
        pt,
        a.isPortfolio ? 7 : 5,
        Paint()..color = a.isPortfolio ? AppColors.positive : AppColors.warning,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: a.label,
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 11,
            fontWeight: a.isPortfolio ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      final preferLeft = pt.dx + 8 + tp.width > size.width - rightPad;
      final baseX = preferLeft ? pt.dx - 8 - tp.width : pt.dx + 8;
      final baseY = pt.dy - tp.height / 2;
      var candidate = Rect.fromLTWH(baseX, baseY, tp.width, tp.height);
      const offsets = [0.0, -14.0, 14.0, -26.0, 26.0];
      for (final dy in offsets) {
        final test = Rect.fromLTWH(baseX, baseY + dy, tp.width, tp.height);
        if (!placed.any((r) => r.overlaps(test))) {
          candidate = test;
          break;
        }
      }
      placed.add(candidate);
      tp.paint(canvas, candidate.topLeft);
    }
  }

  @override
  bool shouldRepaint(covariant _FrontierPainter oldDelegate) => true;
}

class FanBandPoint {
  final int year;
  final double p10;
  final double p25;
  final double p50;
  final double p75;
  final double p90;

  const FanBandPoint({
    required this.year,
    required this.p10,
    required this.p25,
    required this.p50,
    required this.p75,
    required this.p90,
  });
}

/// Monte Carlo / Wealth Trajectory percentile fan chart.
class PercentileFanChart extends StatelessWidget {
  final List<FanBandPoint> points;

  const PercentileFanChart({super.key, required this.points});

  @override
  Widget build(BuildContext context) {
    final semLabel = points.isEmpty
        ? 'Percentile fan chart: no data'
        : 'Percentile fan chart across ${points.length} periods (Year ${points.first.year} to ${points.last.year}), '
            'final median \$${points.last.p50.toStringAsFixed(0)}, '
            'p10 \$${points.last.p10.toStringAsFixed(0)} to p90 \$${points.last.p90.toStringAsFixed(0)}';
    return Semantics(
      container: true,
      image: true,
      label: semLabel,
      child: SizedBox(
        height: 280,
        width: double.infinity,
        child: CustomPaint(painter: _FanChartPainter(points)),
      ),
    );
  }
}

class _FanChartPainter extends CustomPainter {
  final List<FanBandPoint> points;

  _FanChartPainter(this.points);

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    const leftPad = 58.0;
    const rightPad = 16.0;
    const topPad = 12.0;
    const bottomPad = 24.0;

    final w = math.max(10.0, size.width - leftPad - rightPad);
    final h = math.max(10.0, size.height - topPad - bottomPad);

    double maxY = points.map((p) => p.p90).reduce(math.max) * 1.05;
    maxY = math.max(1.0, maxY);

    double xFor(int idx) => leftPad + (idx / (points.length - 1)) * w;
    double yFor(double val) => topPad + h - (val / maxY) * h;

    void drawBand(
      double Function(FanBandPoint) low,
      double Function(FanBandPoint) high,
      double alpha,
    ) {
      final path = Path();
      for (int i = 0; i < points.length; i++) {
        final x = xFor(i);
        final y = yFor(high(points[i]));
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      for (int i = points.length - 1; i >= 0; i--) {
        path.lineTo(xFor(i), yFor(low(points[i])));
      }
      path.close();
      canvas.drawPath(
        path,
        Paint()..color = AppColors.accent.withValues(alpha: alpha),
      );
    }

    drawBand((p) => p.p10, (p) => p.p90, 0.14);
    drawBand((p) => p.p25, (p) => p.p75, 0.24);

    final medianPath = Path();
    for (int i = 0; i < points.length; i++) {
      final pt = Offset(xFor(i), yFor(points[i].p50));
      if (i == 0) {
        medianPath.moveTo(pt.dx, pt.dy);
      } else {
        medianPath.lineTo(pt.dx, pt.dy);
      }
    }
    canvas.drawPath(
      medianPath,
      Paint()
        ..color = AppColors.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );

    for (final frac in [0.0, 0.5, 1.0]) {
      final val = maxY * frac;
      final y = yFor(val);
      final tp = TextPainter(
        text: TextSpan(
          text: '\$${(val / 1000).toStringAsFixed(0)}k',
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(leftPad - tp.width - 6, y - tp.height / 2));
    }

    for (final idx in [0, points.length - 1]) {
      final tp = TextPainter(
        text: TextSpan(
          text: 'Yr ${points[idx].year}',
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final dx = idx == 0 ? leftPad : leftPad + w - tp.width;
      tp.paint(canvas, Offset(dx, topPad + h + 6));
    }
  }

  @override
  bool shouldRepaint(covariant _FanChartPainter oldDelegate) => true;
}

/// Pairwise correlation heatmap widget for Screener & Correlation Matrix pages.
class CorrelationHeatmapGrid extends StatelessWidget {
  final List<String> labels;
  final List<List<double>> matrix;

  const CorrelationHeatmapGrid({
    super.key,
    required this.labels,
    required this.matrix,
  });

  Color _cellColor(double v, {required bool isDiagonal}) {
    if (isDiagonal) return const Color(0xFF343A46);
    if (v >= 0) {
      return Color.lerp(
        const Color(0xFF1A221E),
        const Color(0xFF2E7D32),
        v.clamp(0.0, 1.0),
      )!;
    }
    return Color.lerp(
      const Color(0xFF261C1E),
      const Color(0xFF8E2B2E),
      (-v).clamp(0.0, 1.0),
    )!;
  }

  @override
  Widget build(BuildContext context) {
    double? minOff;
    double? maxOff;
    for (int r = 0; r < matrix.length; r++) {
      for (int c = 0; c < matrix[r].length; c++) {
        if (r == c) continue;
        final v = matrix[r][c];
        minOff = minOff == null ? v : math.min(minOff, v);
        maxOff = maxOff == null ? v : math.max(maxOff, v);
      }
    }
    final semLabel = minOff == null
        ? 'Correlation heatmap: ${labels.join(', ')}'
        : 'Correlation heatmap for ${labels.join(', ')}, '
            'off-diagonal range ${minOff.toStringAsFixed(2)} to ${maxOff!.toStringAsFixed(2)}';
    return Semantics(
      container: true,
      label: semLabel,
      child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const SizedBox(width: 64),
              ...labels.map(
                (l) => SizedBox(
                  width: 68,
                  child: Center(
                    child: Text(
                      l,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (int r = 0; r < labels.length; r++)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  SizedBox(
                    width: 64,
                    child: Text(
                      labels[r],
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  for (int c = 0; c < labels.length; c++)
                    Container(
                      width: 64,
                      height: 36,
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      decoration: BoxDecoration(
                        color: _cellColor(matrix[r][c], isDiagonal: r == c),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        matrix[r][c].toStringAsFixed(2),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: r == c
                              ? const Color(0xFFA9B1BC)
                              : const Color(0xFFE6EDF3),
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    ),
    );
  }
}
