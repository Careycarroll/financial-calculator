import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../theme/app_theme.dart';
import '../../../../widgets/chart_interaction.dart';
import '../../data/institutional_chart_math.dart';
import '../../data/market_db.dart';

/// Underwater drawdown (%) sub-pane aligned to the visible chart range.
class DrawdownSubPane extends StatelessWidget {
  final List<OhlcvPoint> points;

  const DrawdownSubPane({super.key, required this.points});

  @override
  Widget build(BuildContext context) {
    if (points.length < 2) return const SizedBox.shrink();
    final dd = computeUnderwaterDrawdown(points);
    final current = dd.last;
    final worst = dd.reduce(math.min);

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        color: const Color(0xFF161B22),
        border: Border.all(color: const Color(0xFF21262D)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text(
                    'Underwater Drawdown (%)',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.negative.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      'Now ${current.toStringAsFixed(1)}%',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.negative,
                      ),
                    ),
                  ),
                ],
              ),
              Text(
                'Max DD: ${worst.toStringAsFixed(1)}%',
                style: TextStyle(fontSize: 10.5, color: AppColors.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 6),
          InteractiveChartFrame(
            height: 100,
            painterBuilder: (hoverPos) => _DrawdownPainter(dd, hoverPos),
            hitTest: (pos, size) {
              const leftPad = 42.0;
              const rightPad = 12.0;
              final w = math.max(10.0, size.width - leftPad - rightPad);
              if (pos.dx < leftPad || pos.dx > leftPad + w) return null;
              final idx = (((pos.dx - leftPad) / w) * (dd.length - 1))
                  .round()
                  .clamp(0, dd.length - 1);
              return ChartHoverResult(
                anchor: pos,
                title: points[idx].date,
                rows: [
                  (
                    label: 'Drawdown',
                    value: '${dd[idx].toStringAsFixed(2)}%',
                    color: AppColors.negative,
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

class _DrawdownPainter extends CustomPainter {
  final List<double> values;
  final Offset? hoverPos;

  _DrawdownPainter(this.values, this.hoverPos);

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 42.0;
    const rightPad = 12.0;
    const topPad = 6.0;
    const bottomPad = 8.0;
    final w = math.max(10.0, size.width - leftPad - rightPad);
    final h = math.max(10.0, size.height - topPad - bottomPad);

    final minY = math.min(-1.0, values.reduce(math.min) * 1.1);
    double xAt(int i) => leftPad + (i / (values.length - 1)) * w;
    double yAt(double v) => topPad + ((0.0 - v) / (0.0 - minY)) * h;

    for (final tick in [0.0, minY / 2, minY]) {
      final y = yAt(tick);
      canvas.drawLine(
        Offset(leftPad, y),
        Offset(leftPad + w, y),
        Paint()
          ..color = const Color(0xFF21262D)
          ..strokeWidth = 0.8,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: '${tick.toStringAsFixed(0)}%',
          style: TextStyle(fontSize: 9.5, color: AppColors.textSecondary),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(leftPad - tp.width - 5, y - tp.height / 2));
    }

    final line = Path();
    for (int i = 0; i < values.length; i++) {
      final pt = Offset(xAt(i), yAt(values[i]));
      if (i == 0) {
        line.moveTo(pt.dx, pt.dy);
      } else {
        line.lineTo(pt.dx, pt.dy);
      }
    }
    final fill = Path.from(line)
      ..lineTo(xAt(values.length - 1), topPad)
      ..lineTo(xAt(0), topPad)
      ..close();
    canvas.drawPath(fill, Paint()..color = AppColors.negative.withValues(alpha: 0.2));
    canvas.drawPath(
      line,
      Paint()
        ..color = AppColors.negative
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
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
  bool shouldRepaint(covariant _DrawdownPainter old) => true;
}

/// Rolling relative strength ratio (`Ticker / Benchmark`, rebased to 100) sub-pane.
class RelativeStrengthSubPane extends StatelessWidget {
  final String ticker;
  final String benchmarkTicker;
  final List<OhlcvPoint> points;
  final List<SeriesPoint> benchmarkSeries;

  const RelativeStrengthSubPane({
    super.key,
    required this.ticker,
    required this.benchmarkTicker,
    required this.points,
    required this.benchmarkSeries,
  });

  @override
  Widget build(BuildContext context) {
    final ratio = computeRelativeStrengthRatio(points, benchmarkSeries);
    if (ratio.length < 2) {
      return Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFF161B22),
          border: Border.all(color: const Color(0xFF21262D)),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          'Relative Strength ($ticker / $benchmarkTicker): load $benchmarkTicker in MarketDb to compare.',
          style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
        ),
      );
    }

    final latest = ratio.last.value;
    final outperforming = latest >= 100.0;
    final badgeColor = outperforming ? AppColors.positive : AppColors.negative;
    final sma50 = computeSma([for (final r in ratio) r.value], 50);

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        color: const Color(0xFF161B22),
        border: Border.all(color: const Color(0xFF21262D)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Relative Strength ($ticker / $benchmarkTicker · 100 = start)',
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: badgeColor.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      '${latest.toStringAsFixed(1)} (${outperforming ? 'Outperf' : 'Lagging'})',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: badgeColor,
                      ),
                    ),
                  ),
                  Text(
                    'Amber = 50D SMA',
                    style: TextStyle(fontSize: 10, color: AppColors.textMuted),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 6),
          InteractiveChartFrame(
            height: 104,
            painterBuilder: (hoverPos) =>
                _RelativeStrengthPainter(ratio, sma50, hoverPos),
            hitTest: (pos, size) {
              const leftPad = 42.0;
              const rightPad = 12.0;
              final w = math.max(10.0, size.width - leftPad - rightPad);
              if (pos.dx < leftPad || pos.dx > leftPad + w) return null;
              final idx = (((pos.dx - leftPad) / w) * (ratio.length - 1))
                  .round()
                  .clamp(0, ratio.length - 1);
              return ChartHoverResult(
                anchor: pos,
                title: ratio[idx].date,
                rows: [
                  (
                    label: '$ticker/$benchmarkTicker',
                    value: ratio[idx].value.toStringAsFixed(2),
                    color: AppColors.accent,
                  ),
                  if (sma50[idx] != null)
                    (
                      label: '50D SMA',
                      value: sma50[idx]!.toStringAsFixed(2),
                      color: AppColors.warning,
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

class _RelativeStrengthPainter extends CustomPainter {
  final List<SeriesPoint> ratio;
  final List<double?> sma50;
  final Offset? hoverPos;

  _RelativeStrengthPainter(this.ratio, this.sma50, this.hoverPos);

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 42.0;
    const rightPad = 12.0;
    const topPad = 6.0;
    const bottomPad = 8.0;
    final w = math.max(10.0, size.width - leftPad - rightPad);
    final h = math.max(10.0, size.height - topPad - bottomPad);

    double minY = 100.0;
    double maxY = 100.0;
    for (final r in ratio) {
      if (r.value < minY) minY = r.value;
      if (r.value > maxY) maxY = r.value;
    }
    final pad = math.max(1.5, (maxY - minY) * 0.12);
    minY -= pad;
    maxY += pad;
    final span = math.max(1e-6, maxY - minY);

    double xAt(int i) => leftPad + (i / (ratio.length - 1)) * w;
    double yAt(double v) => topPad + h - ((v - minY) / span) * h;

    for (final tick in [maxY, 100.0, minY]) {
      final y = yAt(tick);
      canvas.drawLine(
        Offset(leftPad, y),
        Offset(leftPad + w, y),
        Paint()
          ..color = tick == 100.0 ? AppColors.textMuted : const Color(0xFF21262D)
          ..strokeWidth = tick == 100.0 ? 1.0 : 0.8,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: tick.toStringAsFixed(0),
          style: TextStyle(fontSize: 9.5, color: AppColors.textSecondary),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(leftPad - tp.width - 5, y - tp.height / 2));
    }

    final path = Path();
    for (int i = 0; i < ratio.length; i++) {
      final pt = Offset(xAt(i), yAt(ratio[i].value));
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
        ..strokeWidth = 1.6,
    );

    final smaPath = Path();
    bool started = false;
    for (int i = 0; i < sma50.length; i++) {
      final v = sma50[i];
      if (v == null) {
        started = false;
        continue;
      }
      final pt = Offset(xAt(i), yAt(v));
      if (!started) {
        smaPath.moveTo(pt.dx, pt.dy);
        started = true;
      } else {
        smaPath.lineTo(pt.dx, pt.dy);
      }
    }
    canvas.drawPath(
      smaPath,
      Paint()
        ..color = AppColors.warning
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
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
  bool shouldRepaint(covariant _RelativeStrengthPainter old) => true;
}
