import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../engine/optimization_engine.dart';
import '../engine/portfolio_backtest_engine.dart';
import '../theme/app_theme.dart';
import 'chart_interaction.dart';
import 'customizable_dashboard_grid.dart';
import 'factor_charts.dart';

class DonutSlice {
  final String label;
  final double valuePct;
  final Color color;

  const DonutSlice({
    required this.label,
    required this.valuePct,
    required this.color,
  });
}

/// Interactive Donut Chart for Portfolio Allocation, Return Contribution, or Risk Contribution.
class AllocationDonutChart extends StatelessWidget {
  final List<DonutSlice> slices;

  const AllocationDonutChart({super.key, required this.slices});

  @override
  Widget build(BuildContext context) {
    final positiveSlices = slices.where((s) => s.valuePct > 0).toList();
    if (positiveSlices.isEmpty) {
      return const SizedBox(
        height: 180,
        child: Center(
          child: Text(
            'No positive weights to plot.',
            style: TextStyle(color: AppColors.textSecondary),
          ),
        ),
      );
    }

    final scope = DashboardCardSizeScope.maybeOf(context);
    final donutSize = scope != null
        ? math.min(scope.width * 0.48, math.max(88.0, scope.height - 96.0))
            .clamp(88.0, 220.0)
        : 210.0;

    return Wrap(
      spacing: 24,
      runSpacing: 16,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(
          width: donutSize,
          child: InteractiveChartFrame(
            height: donutSize,
            painterBuilder: (_) => _DonutPainter(positiveSlices),
            hitTest: (pos, size) {
              final center = Offset(size.width / 2, size.height / 2);
              final dx = pos.dx - center.dx;
              final dy = pos.dy - center.dy;
              final dist = math.sqrt(dx * dx + dy * dy);
              final radius = math.min(size.width, size.height) * 0.42;
              if (dist < radius * 0.45 || dist > radius * 1.08) return null;

              var angle = math.atan2(dy, dx) + math.pi / 2;
              if (angle < 0) angle += 2 * math.pi;

              final total = positiveSlices.fold<double>(
                0.0,
                (s, e) => s + e.valuePct,
              );
              double acc = 0.0;
              for (final s in positiveSlices) {
                final sweep = (s.valuePct / total) * 2 * math.pi;
                if (angle >= acc && angle <= acc + sweep) {
                  return ChartHoverResult(
                    anchor: pos,
                    title: s.label,
                    rows: [
                      (
                        label: 'Share',
                        value: '${s.valuePct.toStringAsFixed(1)}%',
                        color: s.color,
                      ),
                    ],
                  );
                }
                acc += sweep;
              }
              return null;
            },
          ),
        ),
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: positiveSlices.map((s) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: s.color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      s.label,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      '${s.valuePct.toStringAsFixed(1)}%',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }).toList(),
        ),
      ],
    );
  }
}

class _DonutPainter extends CustomPainter {
  final List<DonutSlice> slices;

  _DonutPainter(this.slices);

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) * 0.42;
    final strokeW = radius * 0.38;
    final rect = Rect.fromCircle(center: center, radius: radius - strokeW / 2);

    final total = slices.fold<double>(0.0, (s, e) => s + e.valuePct);
    if (total <= 0) return;

    double startAngle = -math.pi / 2;
    for (final s in slices) {
      final sweep = (s.valuePct / total) * 2 * math.pi;
      canvas.drawArc(
        rect,
        startAngle,
        math.max(0.01, sweep - 0.02),
        false,
        Paint()
          ..color = s.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeW,
      );
      startAngle += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter oldDelegate) => true;
}

/// Grouped yearly returns bar chart (Portfolio vs. Benchmark) with hover tooltips.
class AnnualComparisonBarChart extends StatelessWidget {
  final String portfolioLabel;
  final String benchmarkLabel;
  final List<BacktestAnnualRow> rows;

  const AnnualComparisonBarChart({
    super.key,
    this.portfolioLabel = 'Portfolio',
    required this.benchmarkLabel,
    required this.rows,
  });

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const SizedBox(height: 180);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 16,
          children: [
            _legend(AppColors.accent, portfolioLabel),
            _legend(AppColors.warning, benchmarkLabel),
          ],
        ),
        const SizedBox(height: 10),
        InteractiveChartFrame(
          height: DashboardCardSizeScope.maybeOf(context) != null
              ? math.max(100.0, DashboardCardSizeScope.maybeOf(context)!.height - 76.0)
              : 260,
          painterBuilder: (hoverPos) => _AnnualBarPainter(rows, hoverPos),
          hitTest: (pos, size) {
            const leftPad = 50.0;
            const rightPad = 16.0;
            final w = math.max(10.0, size.width - leftPad - rightPad);
            if (pos.dx < leftPad || pos.dx > leftPad + w) return null;
            final idx = (((pos.dx - leftPad) / w) * rows.length).floor().clamp(
              0,
              rows.length - 1,
            );
            final r = rows[idx];
            return ChartHoverResult(
              anchor: pos,
              title: 'Year ${r.year}',
              rows: [
                (
                  label: portfolioLabel,
                  value: '${(r.portfolioReturn * 100).toStringAsFixed(2)}%',
                  color: AppColors.accent,
                ),
                (
                  label: benchmarkLabel,
                  value: '${(r.benchmarkReturn * 100).toStringAsFixed(2)}%',
                  color: AppColors.warning,
                ),
                (
                  label: 'Excess',
                  value:
                      '${r.excessReturn >= 0 ? '+' : ''}${(r.excessReturn * 100).toStringAsFixed(2)}%',
                  color: r.excessReturn >= 0
                      ? AppColors.positive
                      : AppColors.negative,
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _legend(Color c, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: c, shape: BoxShape.circle),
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

class _AnnualBarPainter extends CustomPainter {
  final List<BacktestAnnualRow> rows;
  final Offset? hoverPos;

  _AnnualBarPainter(this.rows, this.hoverPos);

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 50.0;
    const rightPad = 16.0;
    const topPad = 12.0;
    const bottomPad = 24.0;
    final w = math.max(10.0, size.width - leftPad - rightPad);
    final h = math.max(10.0, size.height - topPad - bottomPad);

    double minY = 0.0;
    double maxY = 0.0;
    for (final r in rows) {
      minY = math.min(
        minY,
        math.min(r.portfolioReturn * 100, r.benchmarkReturn * 100),
      );
      maxY = math.max(
        maxY,
        math.max(r.portfolioReturn * 100, r.benchmarkReturn * 100),
      );
    }
    final pad = math.max(5.0, (maxY - minY) * 0.10);
    minY -= pad;
    maxY += pad;

    drawChartGridAndAxes(
      canvas: canvas,
      leftPad: leftPad,
      topPad: topPad,
      chartW: w,
      chartH: h,
      minY: minY,
      maxY: maxY,
      formatY: (v) => '${v.toStringAsFixed(0)}%',
      xLabels: [for (final r in rows) r.year],
      maxXTicks: 6,
    );

    double yFor(double pct) =>
        topPad + h - ((pct - minY) / math.max(1.0, maxY - minY)) * h;
    final zeroY = yFor(0.0);

    final slotW = w / rows.length;
    final barW = math.max(2.0, math.min(14.0, slotW * 0.36));

    for (int i = 0; i < rows.length; i++) {
      final cx = leftPad + slotW * (i + 0.5);
      final fy = yFor(rows[i].portfolioReturn * 100);
      final by = yFor(rows[i].benchmarkReturn * 100);

      canvas.drawRect(
        Rect.fromLTRB(
          cx - barW - 1,
          math.min(zeroY, fy),
          cx - 1,
          math.max(zeroY, fy),
        ),
        Paint()..color = AppColors.accent,
      );
      canvas.drawRect(
        Rect.fromLTRB(
          cx + 1,
          math.min(zeroY, by),
          cx + barW + 1,
          math.max(zeroY, by),
        ),
        Paint()..color = AppColors.warning,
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
  bool shouldRepaint(covariant _AnnualBarPainter oldDelegate) => true;
}

/// Monthly Return Distribution Histogram with hover tooltips.
class ReturnHistogramChart extends StatelessWidget {
  final List<HistogramBin> bins;

  const ReturnHistogramChart({super.key, required this.bins});

  @override
  Widget build(BuildContext context) {
    if (bins.isEmpty) return const SizedBox(height: 160);
    return InteractiveChartFrame(
      height: 240,
      painterBuilder: (hoverPos) => _HistogramPainter(bins, hoverPos),
      hitTest: (pos, size) {
        const leftPad = 42.0;
        const rightPad = 16.0;
        final w = math.max(10.0, size.width - leftPad - rightPad);
        if (pos.dx < leftPad || pos.dx > leftPad + w) return null;
        final idx = (((pos.dx - leftPad) / w) * bins.length).floor().clamp(
          0,
          bins.length - 1,
        );
        final b = bins[idx];
        return ChartHoverResult(
          anchor: pos,
          title: 'Bucket ~${b.midpointPct.toStringAsFixed(1)}%',
          rows: [
            (
              label: 'Months',
              value: '${b.count}',
              color: b.midpointPct >= 0
                  ? AppColors.positive
                  : AppColors.negative,
            ),
          ],
        );
      },
    );
  }
}

class _HistogramPainter extends CustomPainter {
  final List<HistogramBin> bins;
  final Offset? hoverPos;

  _HistogramPainter(this.bins, this.hoverPos);

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 42.0;
    const rightPad = 16.0;
    const topPad = 12.0;
    const bottomPad = 24.0;
    final w = math.max(10.0, size.width - leftPad - rightPad);
    final h = math.max(10.0, size.height - topPad - bottomPad);

    final maxCount = bins.map((b) => b.count).reduce(math.max).toDouble();
    final yMax = math.max(2.0, maxCount * 1.15);

    drawChartGridAndAxes(
      canvas: canvas,
      leftPad: leftPad,
      topPad: topPad,
      chartW: w,
      chartH: h,
      minY: 0.0,
      maxY: yMax,
      formatY: (v) => '${v.round()}',
      xLabels: [for (final b in bins) b.label],
      maxXTicks: 5,
    );

    final slotW = w / bins.length;
    final barW = math.max(4.0, slotW * 0.72);
    for (int i = 0; i < bins.length; i++) {
      final cx = leftPad + slotW * (i + 0.5);
      final barH = (bins[i].count / yMax) * h;
      final color = bins[i].midpointPct >= 0
          ? AppColors.positive.withValues(alpha: 0.85)
          : AppColors.negative.withValues(alpha: 0.85);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(
            cx - barW / 2,
            topPad + h - barH,
            cx + barW / 2,
            topPad + h,
          ),
          const Radius.circular(3),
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
  bool shouldRepaint(covariant _HistogramPainter oldDelegate) => true;
}

Color paletteColor(int idx) => overlayPalette[idx % overlayPalette.length];

class FrontierTransitionChart extends StatelessWidget {
  final List<String> tickers;
  final List<PortfolioOptPoint> frontier;

  const FrontierTransitionChart({
    super.key,
    required this.tickers,
    required this.frontier,
  });

  @override
  Widget build(BuildContext context) {
    if (frontier.length < 2 || tickers.isEmpty) {
      return const SizedBox(height: 220);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 14,
          runSpacing: 6,
          children: [
            for (int i = 0; i < tickers.length; i++)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: paletteColor(i),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      tickers[i],
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
        const SizedBox(height: 10),
        InteractiveChartFrame(
          height: 280,
          painterBuilder: (hoverPos) =>
              _FrontierTransitionPainter(tickers, frontier, hoverPos),
          hitTest: (pos, size) {
            const leftPad = 48.0;
            const rightPad = 16.0;
            final w = math.max(10.0, size.width - leftPad - rightPad);
            final idx = (((pos.dx - leftPad) / w) * (frontier.length - 1))
                .round()
                .clamp(0, frontier.length - 1);
            final pt = frontier[idx];
            final x = leftPad + (idx / math.max(1, frontier.length - 1)) * w;
            final entries = [
              for (int i = 0; i < tickers.length; i++)
                if (pt.weights[i] >= 0.005)
                  (
                    label: tickers[i],
                    numVal: pt.weights[i] * 100.0,
                    color: paletteColor(i),
                  ),
            ]..sort((a, b) => b.numVal.compareTo(a.numVal));
            return ChartHoverResult(
              anchor: Offset(x, pos.dy.clamp(20.0, size.height - 30.0)),
              title:
                  'Ret ${(pt.expectedReturn * 100).toStringAsFixed(1)}% · Vol ${(pt.volatility * 100).toStringAsFixed(1)}%',
              rows: [
                for (final e in entries)
                  (
                    label: e.label,
                    value: '${e.numVal.toStringAsFixed(1)}%',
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

class _FrontierTransitionPainter extends CustomPainter {
  final List<String> tickers;
  final List<PortfolioOptPoint> frontier;
  final Offset? hoverPos;

  _FrontierTransitionPainter(this.tickers, this.frontier, this.hoverPos);

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 48.0;
    const rightPad = 16.0;
    const topPad = 12.0;
    const bottomPad = 24.0;
    final w = math.max(10.0, size.width - leftPad - rightPad);
    final h = math.max(10.0, size.height - topPad - bottomPad);

    final nPts = frontier.length;
    final nAssets = tickers.length;
    double xAt(int i) => leftPad + (i / math.max(1, nPts - 1)) * w;
    double yPct(double pct) => topPad + h - (pct.clamp(0.0, 1.0)) * h;

    drawChartGridAndAxes(
      canvas: canvas,
      leftPad: leftPad,
      topPad: topPad,
      chartW: w,
      chartH: h,
      minY: 0,
      maxY: 100,
      formatY: (v) => '${v.toStringAsFixed(0)}%',
      xLabels: [
        for (int i = 0; i < 5; i++)
          '${(frontier[(i * (nPts - 1) / 4).round()].volatility * 100).toStringAsFixed(1)}%',
      ],
    );

    final cumBottom = List<double>.filled(nPts, 0.0);
    for (int a = 0; a < nAssets; a++) {
      final cumTop = [
        for (int i = 0; i < nPts; i++)
          (cumBottom[i] + frontier[i].weights[a]).clamp(0.0, 1.0),
      ];
      final path = Path()..moveTo(xAt(0), yPct(cumBottom[0]));
      for (int i = 1; i < nPts; i++) {
        path.lineTo(xAt(i), yPct(cumBottom[i]));
      }
      for (int i = nPts - 1; i >= 0; i--) {
        path.lineTo(xAt(i), yPct(cumTop[i]));
      }
      path.close();
      canvas.drawPath(
        path,
        Paint()..color = paletteColor(a).withValues(alpha: 0.78),
      );
      for (int i = 0; i < nPts; i++) {
        cumBottom[i] = cumTop[i];
      }
    }

    if (hoverPos != null) {
      final idx = (((hoverPos!.dx - leftPad) / w) * (nPts - 1)).round().clamp(
        0,
        nPts - 1,
      );
      final hx = xAt(idx);
      canvas.drawLine(
        Offset(hx, topPad),
        Offset(hx, topPad + h),
        Paint()
          ..color = AppColors.textPrimary.withValues(alpha: 0.4)
          ..strokeWidth = 1.0,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _FrontierTransitionPainter old) => true;
}
