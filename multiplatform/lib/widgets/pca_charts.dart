import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

class ScreePlotChart extends StatelessWidget {
  final List<double> varianceRatios;
  final List<double> cumulativeRatios;

  const ScreePlotChart({
    super.key,
    required this.varianceRatios,
    required this.cumulativeRatios,
  });

  @override
  Widget build(BuildContext context) {
    if (varianceRatios.isEmpty) {
      return const SizedBox(height: 200);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Wrap(
          spacing: 16,
          children: [
            _LegendDot(color: AppColors.accent, label: 'Individual Variance %'),
            _LegendDot(color: AppColors.warning, label: 'Cumulative Variance %'),
          ],
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 240,
          width: double.infinity,
          child: CustomPaint(
            painter: _ScreePainter(varianceRatios, cumulativeRatios),
          ),
        ),
      ],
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
        Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
      ],
    );
  }
}

class _ScreePainter extends CustomPainter {
  final List<double> varianceRatios;
  final List<double> cumulativeRatios;

  _ScreePainter(this.varianceRatios, this.cumulativeRatios);

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 46.0;
    const rightPad = 16.0;
    const topPad = 18.0;
    const bottomPad = 28.0;

    final w = math.max(10.0, size.width - leftPad - rightPad);
    final h = math.max(10.0, size.height - topPad - bottomPad);
    final n = varianceRatios.length;

    double yForPct(double pct) => topPad + h - (pct.clamp(0.0, 100.0) / 100.0) * h;

    final gridPaint = Paint()
      ..color = AppColors.border.withValues(alpha: 0.4)
      ..strokeWidth = 1;

    for (final pct in [0.0, 25.0, 50.0, 75.0, 100.0]) {
      final y = yForPct(pct);
      canvas.drawLine(Offset(leftPad, y), Offset(leftPad + w, y), gridPaint);
      final tp = TextPainter(
        text: TextSpan(
          text: '${pct.toInt()}%',
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(leftPad - tp.width - 6, y - tp.height / 2));
    }

    final slotW = w / n;
    final barW = math.min(44.0, slotW * 0.55);
    final linePath = Path();

    for (int i = 0; i < n; i++) {
      final cx = leftPad + slotW * (i + 0.5);
      final barPct = varianceRatios[i] * 100.0;
      final cumPct = cumulativeRatios[i] * 100.0;

      final barTop = yForPct(barPct);
      final barRect = Rect.fromLTRB(cx - barW / 2, barTop, cx + barW / 2, topPad + h);
      canvas.drawRRect(
        RRect.fromRectAndRadius(barRect, const Radius.circular(4)),
        Paint()..color = AppColors.accent.withValues(alpha: 0.85),
      );

      final barLabel = TextPainter(
        text: TextSpan(
          text: '${barPct.toStringAsFixed(1)}%',
          style: const TextStyle(color: AppColors.textPrimary, fontSize: 10, fontWeight: FontWeight.w600),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      barLabel.paint(canvas, Offset(cx - barLabel.width / 2, math.max(0, barTop - barLabel.height - 2)));

      final xLabel = TextPainter(
        text: TextSpan(
          text: 'PC${i + 1}',
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 11, fontWeight: FontWeight.w600),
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
  }

  @override
  bool shouldRepaint(covariant _ScreePainter oldDelegate) => true;
}
