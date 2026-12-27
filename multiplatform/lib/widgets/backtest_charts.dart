import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../engine/optimization_engine.dart';
import '../engine/portfolio_backtest_engine.dart';
import '../theme/app_theme.dart';
import 'chart_interaction.dart';
import 'chart_registry.dart';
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

    final semLabel =
        'Allocation donut chart: ${positiveSlices.take(6).map((s) => '${s.label} ${s.valuePct.toStringAsFixed(1)}%').join(', ')}'
        '${positiveSlices.length > 6 ? ', and ${positiveSlices.length - 6} more' : ''}';
    return Semantics(
      container: true,
      image: true,
      label: semLabel,
      child: Wrap(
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
    ),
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
  final String? storageId;
  final bool showTypeSwitcher;

  const AnnualComparisonBarChart({
    super.key,
    this.portfolioLabel = 'Portfolio',
    required this.benchmarkLabel,
    required this.rows,
    this.storageId,
    this.showTypeSwitcher = true,
  });

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const SizedBox(height: 180);
    final frameHeight = DashboardCardSizeScope.maybeOf(context) != null
        ? math.max(100.0, DashboardCardSizeScope.maybeOf(context)!.height - 76.0)
        : 260.0;

    final firstYr = rows.first.year;
    final lastYr = rows.last.year;
    final lastP = (rows.last.portfolioReturn * 100).toStringAsFixed(1);
    final lastB = (rows.last.benchmarkReturn * 100).toStringAsFixed(1);
    return Semantics(
      container: true,
      image: true,
      label:
          'Annual returns comparison: $portfolioLabel vs $benchmarkLabel, '
          '$firstYr to $lastYr, latest $lastYr: $portfolioLabel $lastP%, $benchmarkLabel $lastB%',
      child: SwitchableChartHost(
        shape: ChartDataShape.comparison,
        allowed: const [
          ChartType.groupedBar,
          ChartType.divergingBar,
          ChartType.dumbbell,
        ],
        defaultType: ChartType.groupedBar,
      storageId: storageId,
      showSwitcher: showTypeSwitcher,
      headerSpacing: 10,
      leadingHeaderBuilder: (_, type) => type == ChartType.divergingBar
          ? Wrap(
              spacing: 16,
              runSpacing: 6,
              children: [
                _legend(
                  AppColors.positive,
                  '$portfolioLabel − $benchmarkLabel (+)',
                ),
                _legend(AppColors.negative, 'Underperformance (−)'),
              ],
            )
          : Wrap(
              spacing: 16,
              runSpacing: 6,
              children: [
                _legend(AppColors.accent, portfolioLabel),
                _legend(AppColors.warning, benchmarkLabel),
              ],
            ),
      builder: (_, type) => InteractiveChartFrame(
        height: frameHeight,
        painterBuilder: (hoverPos) =>
            _AnnualBarPainter(rows, hoverPos, chartType: type),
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
    ),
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
  final ChartType chartType;

  _AnnualBarPainter(
    this.rows,
    this.hoverPos, {
    this.chartType = ChartType.groupedBar,
  });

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
    if (chartType == ChartType.divergingBar) {
      for (final r in rows) {
        final ex = r.excessReturn * 100;
        minY = math.min(minY, ex);
        maxY = math.max(maxY, ex);
      }
    } else {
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
    }
    final pad = math.max(
      chartType == ChartType.divergingBar ? 2.0 : 5.0,
      (maxY - minY) * 0.12,
    );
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
      formatY: (v) => '${v.toStringAsFixed(chartType == ChartType.divergingBar ? 1 : 0)}%',
      xLabels: [for (final r in rows) r.year],
      maxXTicks: 6,
    );

    double yFor(double pct) =>
        topPad + h - ((pct - minY) / math.max(1.0, maxY - minY)) * h;
    final zeroY = yFor(0.0);

    final slotW = w / rows.length;
    if (chartType == ChartType.divergingBar) {
      final barW = math.max(3.0, math.min(26.0, slotW * 0.62));
      for (int i = 0; i < rows.length; i++) {
        final cx = leftPad + slotW * (i + 0.5);
        final ex = rows[i].excessReturn * 100;
        final ey = yFor(ex);
        final color = ex >= 0 ? AppColors.positive : AppColors.negative;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(
              cx - barW / 2,
              math.min(zeroY, ey),
              cx + barW / 2,
              math.max(zeroY, ey),
            ),
            const Radius.circular(3),
          ),
          Paint()..color = color.withValues(alpha: 0.88),
        );
        if (rows.length <= 16) {
          final tp = TextPainter(
            text: TextSpan(
              text: '${ex >= 0 ? '+' : ''}${ex.toStringAsFixed(1)}%',
              style: TextStyle(
                color: color,
                fontSize: 9.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          final labelY = ex >= 0
              ? math.max(0.0, ey - tp.height - 2)
              : math.min(size.height - tp.height, ey + 2);
          tp.paint(canvas, Offset(cx - tp.width / 2, labelY));
        }
      }
    } else if (chartType == ChartType.dumbbell) {
      for (int i = 0; i < rows.length; i++) {
        final cx = leftPad + slotW * (i + 0.5);
        final fy = yFor(rows[i].portfolioReturn * 100);
        final by = yFor(rows[i].benchmarkReturn * 100);
        final gapColor = rows[i].excessReturn >= 0
            ? AppColors.positive.withValues(alpha: 0.65)
            : AppColors.negative.withValues(alpha: 0.65);
        canvas.drawLine(
          Offset(cx, by),
          Offset(cx, fy),
          Paint()
            ..color = gapColor
            ..strokeWidth = 3.0
            ..strokeCap = StrokeCap.round,
        );
        canvas.drawCircle(Offset(cx, by), 4.8, Paint()..color = AppColors.warning);
        canvas.drawCircle(Offset(cx, fy), 5.2, Paint()..color = AppColors.accent);
        canvas.drawCircle(
          Offset(cx, fy),
          5.2,
          Paint()
            ..color = AppColors.surfaceElevated
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2,
        );
      }
    } else {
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

class _BinSummaryStats {
  final int totalCount;
  final double min;
  final double q1;
  final double median;
  final double q3;
  final double max;
  final double mean;
  final double stdDev;
  final double binWidth;

  const _BinSummaryStats({
    required this.totalCount,
    required this.min,
    required this.q1,
    required this.median,
    required this.q3,
    required this.max,
    required this.mean,
    required this.stdDev,
    required this.binWidth,
  });

  static _BinSummaryStats? fromBins(List<HistogramBin> bins) {
    final sorted = [...bins.where((b) => b.count > 0)]
      ..sort((a, b) => a.midpointPct.compareTo(b.midpointPct));
    if (sorted.isEmpty) return null;

    final total = sorted.fold<int>(0, (s, b) => s + b.count);
    if (total <= 0) return null;

    final mean =
        sorted.fold<double>(0.0, (s, b) => s + b.midpointPct * b.count) / total;
    final variance = sorted.fold<double>(
          0.0,
          (s, b) => s + b.count * math.pow(b.midpointPct - mean, 2),
        ) /
        total;
    final stdDev = math.sqrt(math.max(0.0, variance));

    double quantile(double q) {
      final target = q * total;
      double acc = 0.0;
      for (final b in sorted) {
        acc += b.count;
        if (acc >= target) return b.midpointPct;
      }
      return sorted.last.midpointPct;
    }

    double binWidth = 1.0;
    final allSorted = [...bins]
      ..sort((a, b) => a.midpointPct.compareTo(b.midpointPct));
    if (allSorted.length >= 2) {
      double sumDiff = 0.0;
      int diffs = 0;
      for (int i = 1; i < allSorted.length; i++) {
        final d = allSorted[i].midpointPct - allSorted[i - 1].midpointPct;
        if (d > 1e-9) {
          sumDiff += d;
          diffs++;
        }
      }
      if (diffs > 0) binWidth = sumDiff / diffs;
    }

    return _BinSummaryStats(
      totalCount: total,
      min: sorted.first.midpointPct,
      q1: quantile(0.25),
      median: quantile(0.50),
      q3: quantile(0.75),
      max: sorted.last.midpointPct,
      mean: mean,
      stdDev: stdDev,
      binWidth: binWidth,
    );
  }
}

/// Monthly Return Distribution Histogram with hover tooltips.
class ReturnHistogramChart extends StatelessWidget {
  final List<HistogramBin> bins;
  final String? storageId;
  final bool showTypeSwitcher;

  const ReturnHistogramChart({
    super.key,
    required this.bins,
    this.storageId,
    this.showTypeSwitcher = true,
  });

  @override
  Widget build(BuildContext context) {
    if (bins.isEmpty) return const SizedBox(height: 160);
    final stats = _BinSummaryStats.fromBins(bins);
    final scope = DashboardCardSizeScope.maybeOf(context);
    final boxHeight = scope != null
        ? math.max(120.0, scope.height - 70.0)
        : 200.0;
    final histHeight = scope != null
        ? math.max(120.0, scope.height - 70.0)
        : 240.0;
    final semLabel = stats == null
        ? 'Return histogram chart: ${bins.length} bins'
        : 'Return distribution histogram: ${stats.totalCount} observations, '
            'min ${stats.min.toStringAsFixed(1)}%, median ${stats.median.toStringAsFixed(1)}%, '
            'max ${stats.max.toStringAsFixed(1)}%';
    return Semantics(
      container: true,
      image: true,
      label: semLabel,
      child: SwitchableChartHost(
        shape: ChartDataShape.distribution,
        allowed: const [
          ChartType.histogram,
          ChartType.histogramAndCurve,
          ChartType.boxWhisker,
        ],
        defaultType: ChartType.histogram,
      storageId: storageId,
      showSwitcher: showTypeSwitcher,
      headerSpacing: 6,
      builder: (_, type) {
        if (type == ChartType.boxWhisker && stats != null) {
          return InteractiveChartFrame(
            height: boxHeight,
            painterBuilder: (hoverPos) => _BoxWhiskerPainter(stats, hoverPos),
            hitTest: (pos, _) => ChartHoverResult(
              anchor: pos,
              title: 'Distribution Summary (${stats.totalCount} obs)',
              rows: [
                (
                  label: 'Max',
                  value: '${stats.max.toStringAsFixed(2)}%',
                  color: AppColors.positive,
                ),
                (
                  label: 'Q3 (75th)',
                  value: '${stats.q3.toStringAsFixed(2)}%',
                  color: AppColors.accent,
                ),
                (
                  label: 'Median',
                  value: '${stats.median.toStringAsFixed(2)}%',
                  color: AppColors.textPrimary,
                ),
                (
                  label: 'Mean (μ)',
                  value: '${stats.mean.toStringAsFixed(2)}%',
                  color: AppColors.warning,
                ),
                (
                  label: 'Q1 (25th)',
                  value: '${stats.q1.toStringAsFixed(2)}%',
                  color: AppColors.accent,
                ),
                (
                  label: 'Min',
                  value: '${stats.min.toStringAsFixed(2)}%',
                  color: AppColors.negative,
                ),
                (
                  label: 'Std Dev (σ)',
                  value: '${stats.stdDev.toStringAsFixed(2)}%',
                  color: AppColors.textSecondary,
                ),
              ],
            ),
          );
        }

        return InteractiveChartFrame(
          height: histHeight,
          painterBuilder: (hoverPos) => _HistogramPainter(
            bins,
            hoverPos,
            showCurve: type == ChartType.histogramAndCurve,
            stats: stats,
          ),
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
      },
    ),
    );
  }
}

class _HistogramPainter extends CustomPainter {
  final List<HistogramBin> bins;
  final Offset? hoverPos;
  final bool showCurve;
  final _BinSummaryStats? stats;

  _HistogramPainter(
    this.bins,
    this.hoverPos, {
    this.showCurve = false,
    this.stats,
  });

  double _gaussianCount(double x, _BinSummaryStats s) {
    if (s.stdDev <= 1e-9) return 0.0;
    final z = (x - s.mean) / s.stdDev;
    final pdf = math.exp(-0.5 * z * z) / (s.stdDev * math.sqrt(2.0 * math.pi));
    return s.totalCount * s.binWidth * pdf;
  }

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 42.0;
    const rightPad = 16.0;
    const topPad = 12.0;
    const bottomPad = 24.0;
    final w = math.max(10.0, size.width - leftPad - rightPad);
    final h = math.max(10.0, size.height - topPad - bottomPad);

    double maxCount = bins.map((b) => b.count).reduce(math.max).toDouble();
    final s = stats;
    final canDrawCurve =
        showCurve && s != null && bins.length >= 2 && s.stdDev > 1e-9;
    if (canDrawCurve) {
      final curvePeak = _gaussianCount(s.mean, s);
      maxCount = math.max(maxCount, curvePeak);
    }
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
    final barAlpha = canDrawCurve ? 0.68 : 0.85;
    for (int i = 0; i < bins.length; i++) {
      final cx = leftPad + slotW * (i + 0.5);
      final barH = (bins[i].count / yMax) * h;
      final color = bins[i].midpointPct >= 0
          ? AppColors.positive.withValues(alpha: barAlpha)
          : AppColors.negative.withValues(alpha: barAlpha);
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

    if (canDrawCurve) {
      final minMid = bins.first.midpointPct;
      final maxMid = bins.last.midpointPct;
      final midSpan = maxMid - minMid;
      if (midSpan > 1e-9) {
        const samples = 64;
        final path = Path();
        for (int i = 0; i <= samples; i++) {
          final frac = i / samples;
          final xVal = minMid + midSpan * frac;
          final xPx = leftPad + slotW * 0.5 + frac * (w - slotW);
          final yVal = _gaussianCount(xVal, s);
          final yPx = topPad + h - (yVal / yMax) * h;
          if (i == 0) {
            path.moveTo(xPx, yPx);
          } else {
            path.lineTo(xPx, yPx);
          }
        }
        canvas.drawPath(
          path,
          Paint()
            ..color = AppColors.warning
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.2,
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
  bool shouldRepaint(covariant _HistogramPainter oldDelegate) => true;
}

class _BoxWhiskerPainter extends CustomPainter {
  final _BinSummaryStats stats;
  final Offset? hoverPos;

  _BoxWhiskerPainter(this.stats, this.hoverPos);

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 24.0;
    const rightPad = 24.0;
    const topPad = 28.0;
    const bottomPad = 48.0;
    final w = math.max(20.0, size.width - leftPad - rightPad);
    final h = math.max(40.0, size.height - topPad - bottomPad);
    final cy = topPad + h * 0.52;

    final spanRaw = stats.max - stats.min;
    final pad = math.max(1.0, spanRaw * 0.10);
    final minX = stats.min - pad;
    final maxX = stats.max + pad;
    final spanX = math.max(0.1, maxX - minX);
    double xFor(double v) => leftPad + ((v - minX) / spanX) * w;

    // Axis line + 5 ticks
    final axisY = topPad + h;
    canvas.drawLine(
      Offset(leftPad, axisY),
      Offset(leftPad + w, axisY),
      Paint()
        ..color = AppColors.border
        ..strokeWidth = 1.0,
    );
    for (int i = 0; i < 5; i++) {
      final val = minX + spanX * (i / 4);
      final x = xFor(val);
      canvas.drawLine(
        Offset(x, topPad),
        Offset(x, axisY),
        Paint()
          ..color = AppColors.border.withValues(alpha: 0.25)
          ..strokeWidth = 1.0,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: '${val.toStringAsFixed(1)}%',
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final dx = (x - tp.width / 2).clamp(leftPad, math.max(leftPad, leftPad + w - tp.width));
      tp.paint(canvas, Offset(dx.toDouble(), axisY + 6));
    }

    // Zero reference line when visible
    if (minX < 0 && maxX > 0) {
      final zx = xFor(0.0);
      canvas.drawLine(
        Offset(zx, topPad),
        Offset(zx, axisY),
        Paint()
          ..color = AppColors.border.withValues(alpha: 0.85)
          ..strokeWidth = 1.2,
      );
    }

    final xMin = xFor(stats.min);
    final xQ1 = xFor(stats.q1);
    final xMed = xFor(stats.median);
    final xQ3 = xFor(stats.q3);
    final xMax = xFor(stats.max);
    final xMean = xFor(stats.mean);
    final boxH = math.min(54.0, h * 0.56);

    // Whisker line + caps
    final whiskerPaint = Paint()
      ..color = AppColors.textSecondary
      ..strokeWidth = 2.0;
    canvas.drawLine(Offset(xMin, cy), Offset(xMax, cy), whiskerPaint);
    canvas.drawLine(
      Offset(xMin, cy - boxH * 0.3),
      Offset(xMin, cy + boxH * 0.3),
      whiskerPaint,
    );
    canvas.drawLine(
      Offset(xMax, cy - boxH * 0.3),
      Offset(xMax, cy + boxH * 0.3),
      whiskerPaint,
    );

    // IQR box
    final boxLeft = math.min(xQ1, xQ3);
    final boxRight = math.max(xQ1, xQ3);
    final boxRect = Rect.fromLTRB(
      boxLeft,
      cy - boxH / 2,
      math.max(boxLeft + 3.0, boxRight),
      cy + boxH / 2,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(boxRect, const Radius.circular(6)),
      Paint()..color = AppColors.accent.withValues(alpha: 0.28),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(boxRect, const Radius.circular(6)),
      Paint()
        ..color = AppColors.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8,
    );

    // Median line
    canvas.drawLine(
      Offset(xMed, cy - boxH / 2),
      Offset(xMed, cy + boxH / 2),
      Paint()
        ..color = AppColors.textPrimary
        ..strokeWidth = 2.6,
    );

    // Mean diamond marker
    final diamond = Path()
      ..moveTo(xMean, cy - 7)
      ..lineTo(xMean + 6, cy)
      ..lineTo(xMean, cy + 7)
      ..lineTo(xMean - 6, cy)
      ..close();
    canvas.drawPath(diamond, Paint()..color = AppColors.warning);

    // Summary caption
    final summary =
        'Min ${stats.min.toStringAsFixed(1)}% · Q1 ${stats.q1.toStringAsFixed(1)}% · '
        'Med ${stats.median.toStringAsFixed(1)}% · Q3 ${stats.q3.toStringAsFixed(1)}% · '
        'Max ${stats.max.toStringAsFixed(1)}%  |  μ ${stats.mean.toStringAsFixed(2)}% · '
        'σ ${stats.stdDev.toStringAsFixed(2)}%';
    final stp = TextPainter(
      text: TextSpan(
        text: summary,
        style: const TextStyle(
          color: AppColors.textSecondary,
          fontSize: 10.5,
          fontWeight: FontWeight.w500,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: size.width - 16);
    stp.paint(
      canvas,
      Offset(math.max(8.0, (size.width - stp.width) / 2), size.height - stp.height - 8),
    );
  }

  @override
  bool shouldRepaint(covariant _BoxWhiskerPainter oldDelegate) => true;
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
    return Semantics(
      container: true,
      image: true,
      label:
          'Frontier weight transition chart across ${frontier.length} portfolios '
          'for ${tickers.join(', ')}',
      child: Column(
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
          height: DashboardCardSizeScope.maybeOf(context) != null
              ? math.max(120.0, DashboardCardSizeScope.maybeOf(context)!.height - 78.0)
              : 280,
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
    ),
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
