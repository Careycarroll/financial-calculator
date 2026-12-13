import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../engine/capm_engine.dart';
import '../theme/app_theme.dart';

class SmlScatterChart extends StatelessWidget {
  final List<FundCapmAnalysis> analyses;
  final String benchmarkTicker;
  final double benchmarkCagr;
  final double annualRf;
  final String focusTicker;

  const SmlScatterChart({
    super.key,
    required this.analyses,
    required this.benchmarkTicker,
    required this.benchmarkCagr,
    required this.annualRf,
    required this.focusTicker,
  });

  @override
  Widget build(BuildContext context) {
    if (analyses.isEmpty) {
      return const SizedBox(
        height: 260,
        child: Center(
          child: Text(
            'Select at least one fund with overlapping history.',
            style: TextStyle(color: AppColors.textSecondary),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 16,
          runSpacing: 6,
          children: [
            _legendItem(AppColors.accent, 'Theoretical SML'),
            _legendItem(const Color(0xFFA855F7), '$benchmarkTicker (Benchmark)'),
            _legendItem(AppColors.positive, 'Positive Alpha (+α)'),
            _legendItem(AppColors.negative, 'Negative Alpha (-α)'),
          ],
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 300,
          width: double.infinity,
          child: CustomPaint(
            painter: _SmlPainter(
              analyses: analyses,
              benchmarkTicker: benchmarkTicker,
              benchmarkCagr: benchmarkCagr,
              annualRf: annualRf,
              focusTicker: focusTicker,
            ),
          ),
        ),
      ],
    );
  }

  Widget _legendItem(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
      ],
    );
  }
}

class _SmlPainter extends CustomPainter {
  final List<FundCapmAnalysis> analyses;
  final String benchmarkTicker;
  final double benchmarkCagr;
  final double annualRf;
  final String focusTicker;

  _SmlPainter({
    required this.analyses,
    required this.benchmarkTicker,
    required this.benchmarkCagr,
    required this.annualRf,
    required this.focusTicker,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 54.0;
    const rightPad = 24.0;
    const topPad = 16.0;
    const bottomPad = 32.0;

    final w = math.max(10.0, size.width - leftPad - rightPad);
    final h = math.max(10.0, size.height - topPad - bottomPad);

    double minBeta = 0.0;
    double maxBeta = 1.3;
    double minRet = math.min(0.0, annualRf * 100);
    double maxRet = math.max(benchmarkCagr * 100 + 3.0, 12.0);

    for (final a in analyses) {
      minBeta = math.min(minBeta, a.capm.beta - 0.15);
      maxBeta = math.max(maxBeta, a.capm.beta + 0.15);
      minRet = math.min(minRet, a.risk.cagr * 100 - 2.0);
      maxRet = math.max(maxRet, a.risk.cagr * 100 + 2.0);
    }

    double xFor(double beta) =>
        leftPad + ((beta - minBeta) / math.max(0.1, maxBeta - minBeta)) * w;
    double yFor(double retPct) =>
        topPad + h - ((retPct - minRet) / math.max(1.0, maxRet - minRet)) * h;

    // Gridlines
    final gridPaint = Paint()
      ..color = AppColors.border.withValues(alpha: 0.4)
      ..strokeWidth = 1;

    for (int i = 0; i <= 4; i++) {
      final r = minRet + (maxRet - minRet) * (i / 4);
      final y = yFor(r);
      canvas.drawLine(Offset(leftPad, y), Offset(leftPad + w, y), gridPaint);
      final tp = TextPainter(
        text: TextSpan(
          text: '${r.toStringAsFixed(0)}%',
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(leftPad - tp.width - 6, y - tp.height / 2));
    }

    for (int i = 0; i <= 4; i++) {
      final b = minBeta + (maxBeta - minBeta) * (i / 4);
      final x = xFor(b);
      canvas.drawLine(Offset(x, topPad), Offset(x, topPad + h), gridPaint);
      final tp = TextPainter(
        text: TextSpan(
          text: 'β=${b.toStringAsFixed(1)}',
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(x - tp.width / 2, topPad + h + 6));
    }

    // Theoretical SML: E(R) = Rf + Beta * (E(Rm) - Rf)
    final rfPct = annualRf * 100;
    final rmPct = benchmarkCagr * 100;
    final smlStart = Offset(xFor(minBeta), yFor(rfPct + minBeta * (rmPct - rfPct)));
    final smlEnd = Offset(xFor(maxBeta), yFor(rfPct + maxBeta * (rmPct - rfPct)));
    canvas.drawLine(
      smlStart,
      smlEnd,
      Paint()
        ..color = AppColors.accent.withValues(alpha: 0.8)
        ..strokeWidth = 2.0,
    );

    // Rf intercept label
    final rfPt = Offset(xFor(0.0), yFor(rfPct));
    canvas.drawCircle(rfPt, 4, Paint()..color = AppColors.warning);
    final rfLabel = TextPainter(
      text: TextSpan(
        text: 'Rf: ${rfPct.toStringAsFixed(1)}%',
        style: const TextStyle(color: AppColors.warning, fontSize: 10, fontWeight: FontWeight.w600),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    rfLabel.paint(canvas, Offset(rfPt.dx + 6, rfPt.dy - rfLabel.height - 2));

    // Plot fund points
    for (final a in analyses) {
      final isBench = a.fund.ticker == benchmarkTicker;
      final isFocus = a.fund.ticker == focusTicker;
      final pt = Offset(xFor(a.capm.beta), yFor(a.risk.cagr * 100));

      final dotColor = isBench
          ? const Color(0xFFA855F7)
          : (a.capm.annualizedAlpha >= 0 ? AppColors.positive : AppColors.negative);

      if (isFocus) {
        canvas.drawCircle(
          pt,
          10,
          Paint()
            ..color = AppColors.accent.withValues(alpha: 0.35)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5,
        );
      }
      canvas.drawCircle(pt, isFocus ? 6.5 : 5.5, Paint()..color = dotColor);

      final tp = TextPainter(
        text: TextSpan(
          text: a.fund.ticker,
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 11,
            fontWeight: isFocus ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(pt.dx + 8, pt.dy - tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(covariant _SmlPainter oldDelegate) => true;
}
