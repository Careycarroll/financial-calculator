import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../engine/factor_engine.dart';
import '../theme/app_theme.dart';

class FactorLoadingsChart extends StatelessWidget {
  final List<FactorLoadingResult> loadings;

  const FactorLoadingsChart({super.key, required this.loadings});

  @override
  Widget build(BuildContext context) {
    if (loadings.isEmpty) {
      return const Center(
        child: Text('No factor loadings', style: TextStyle(color: AppColors.textSecondary)),
      );
    }

    return SizedBox(
      height: math.max(160.0, loadings.length * 42.0 + 32.0),
      width: double.infinity,
      child: CustomPaint(
        painter: _FactorLoadingsPainter(loadings),
      ),
    );
  }
}

class _FactorLoadingsPainter extends CustomPainter {
  final List<FactorLoadingResult> loadings;

  _FactorLoadingsPainter(this.loadings);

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

    double xFor(double v) => leftPad + ((v - rangeMin) / totalSpan) * chartWidth;
    final zeroX = xFor(0.0);

    // Zero axis line
    final axisPaint = Paint()
      ..color = AppColors.border
      ..strokeWidth = 1.2;
    canvas.drawLine(
      Offset(zeroX, topPad),
      Offset(zeroX, topPad + chartHeight),
      axisPaint,
    );

    final rowHeight = chartHeight / loadings.length;
    final barHeight = math.min(22.0, rowHeight * 0.58);

    for (int i = 0; i < loadings.length; i++) {
      final l = loadings[i];
      final centerY = topPad + rowHeight * (i + 0.5);
      final topY = centerY - barHeight / 2;

      // Label on left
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
        Offset(leftPad - labelPainter.width - 10, centerY - labelPainter.height / 2),
      );

      // Bar
      final endX = xFor(l.beta);
      final rect = Rect.fromLTRB(
        math.min(zeroX, endX),
        topY,
        math.max(zeroX, endX),
        topY + barHeight,
      );
      final barPaint = Paint()..color = colorFromHex(l.colorHex);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(4)),
        barPaint,
      );

      // Value label
      final valText = '${l.beta >= 0 ? '+' : ''}${l.beta.toStringAsFixed(2)}${l.stars}';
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
  bool shouldRepaint(covariant _FactorLoadingsPainter oldDelegate) {
    return oldDelegate.loadings != loadings;
  }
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
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: colorFromHex(f.colorHex),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  f.symbol,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            );
          }).toList(),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 220,
          width: double.infinity,
          child: CustomPaint(
            painter: _RollingLoadingsPainter(points, factorMeta),
          ),
        ),
      ],
    );
  }
}

class _RollingLoadingsPainter extends CustomPainter {
  final List<RollingRegressionPoint> points;
  final List<FactorLoadingResult> factorMeta;

  _RollingLoadingsPainter(this.points, this.factorMeta);

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 46.0;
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

    // Horizontal gridlines (min, 0, max)
    final gridPaint = Paint()
      ..color = AppColors.border.withValues(alpha: 0.45)
      ..strokeWidth = 1;

    for (final val in [minY, 0.0, maxY]) {
      if (val < minY || val > maxY) continue;
      final y = yFor(val);
      canvas.drawLine(Offset(leftPad, y), Offset(leftPad + chartW, y), gridPaint);
      final tp = TextPainter(
        text: TextSpan(
          text: val.toStringAsFixed(1),
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(leftPad - tp.width - 6, y - tp.height / 2));
    }

    // Series lines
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
      final linePaint = Paint()
        ..color = colorFromHex(f.colorHex)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0;
      canvas.drawPath(path, linePaint);
    }

    // Start and end date labels
    for (final pair in [
      (0, points.first.date, Alignment.centerLeft),
      (points.length - 1, points.last.date, Alignment.centerRight),
    ]) {
      final tp = TextPainter(
        text: TextSpan(
          text: pair.$2,
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final dx = pair.$1 == 0 ? leftPad : leftPad + chartW - tp.width;
      tp.paint(canvas, Offset(dx, topPad + chartH + 6));
    }
  }

  @override
  bool shouldRepaint(covariant _RollingLoadingsPainter oldDelegate) {
    return oldDelegate.points != points || oldDelegate.factorMeta != factorMeta;
  }
}
