import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../engine/capm_engine.dart';
import '../theme/app_theme.dart';
import 'chart_interaction.dart';
import 'customizable_dashboard_grid.dart';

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

    return Semantics(
      container: true,
      image: true,
      label:
          'Security Market Line scatter chart vs $benchmarkTicker: '
          '${analyses.length} asset(s), beta ${minBeta.toStringAsFixed(2)} to ${maxBeta.toStringAsFixed(2)}, '
          'focus $focusTicker',
      child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 16,
          runSpacing: 6,
          children: [
            _legendItem(AppColors.accent, 'Theoretical SML'),
            _legendItem(
              const Color(0xFFA855F7),
              '$benchmarkTicker (Benchmark)',
            ),
            _legendItem(AppColors.positive, 'Positive Alpha (+α)'),
            _legendItem(AppColors.negative, 'Negative Alpha (-α)'),
          ],
        ),
        const SizedBox(height: 12),
        InteractiveChartFrame(
          height: DashboardCardSizeScope.maybeOf(context) != null
              ? math.max(140.0, DashboardCardSizeScope.maybeOf(context)!.height - 78.0)
              : 300,
          painterBuilder: (_) => _SmlPainter(
            analyses: analyses,
            benchmarkTicker: benchmarkTicker,
            benchmarkCagr: benchmarkCagr,
            annualRf: annualRf,
            focusTicker: focusTicker,
            minBeta: minBeta,
            maxBeta: maxBeta,
            minRet: minRet,
            maxRet: maxRet,
          ),
          hitTest: (pos, size) {
            const leftPad = 54.0;
            const rightPad = 24.0;
            const topPad = 16.0;
            const bottomPad = 32.0;
            final w = math.max(10.0, size.width - leftPad - rightPad);
            final h = math.max(10.0, size.height - topPad - bottomPad);

            double xFor(double beta) =>
                leftPad +
                ((beta - minBeta) / math.max(0.1, maxBeta - minBeta)) * w;
            double yFor(double retPct) =>
                topPad +
                h -
                ((retPct - minRet) / math.max(1.0, maxRet - minRet)) * h;

            FundCapmAnalysis? best;
            double bestDist = 24.0;
            for (final a in analyses) {
              final dx = xFor(a.capm.beta) - pos.dx;
              final dy = yFor(a.risk.cagr * 100) - pos.dy;
              final d = math.sqrt(dx * dx + dy * dy);
              if (d < bestDist) {
                bestDist = d;
                best = a;
              }
            }
            if (best == null) return null;
            final alphaPct = (best.capm.annualizedAlpha * 100).toStringAsFixed(
              2,
            );
            return ChartHoverResult(
              anchor: pos,
              title: best.fund.ticker,
              rows: [
                (
                  label: 'CAGR',
                  value: '${(best.risk.cagr * 100).toStringAsFixed(2)}%',
                  color: AppColors.accent,
                ),
                (
                  label: 'Beta (β)',
                  value: best.capm.beta.toStringAsFixed(2),
                  color: AppColors.textSecondary,
                ),
                (
                  label: 'Alpha',
                  value:
                      '${best.capm.annualizedAlpha >= 0 ? '+' : ''}$alphaPct%',
                  color: best.capm.annualizedAlpha >= 0
                      ? AppColors.positive
                      : AppColors.negative,
                ),
                (
                  label: 'Sharpe',
                  value: best.risk.sharpeRatio.toStringAsFixed(2),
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
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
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
  final double minBeta;
  final double maxBeta;
  final double minRet;
  final double maxRet;

  _SmlPainter({
    required this.analyses,
    required this.benchmarkTicker,
    required this.benchmarkCagr,
    required this.annualRf,
    required this.focusTicker,
    required this.minBeta,
    required this.maxBeta,
    required this.minRet,
    required this.maxRet,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 54.0;
    const rightPad = 24.0;
    const topPad = 16.0;
    const bottomPad = 32.0;

    final w = math.max(10.0, size.width - leftPad - rightPad);
    final h = math.max(10.0, size.height - topPad - bottomPad);

    double xFor(double beta) =>
        leftPad + ((beta - minBeta) / math.max(0.1, maxBeta - minBeta)) * w;
    double yFor(double retPct) =>
        topPad + h - ((retPct - minRet) / math.max(1.0, maxRet - minRet)) * h;

    drawChartGridAndAxes(
      canvas: canvas,
      leftPad: leftPad,
      topPad: topPad,
      chartW: w,
      chartH: h,
      minY: minRet,
      maxY: maxRet,
      formatY: (v) => '${v.toStringAsFixed(1)}%',
      xLabels: [
        for (int i = 0; i < 5; i++)
          'β=${(minBeta + (maxBeta - minBeta) * (i / 4)).toStringAsFixed(2)}',
      ],
    );

    final rfPct = annualRf * 100;
    final rmPct = benchmarkCagr * 100;
    final smlStart = Offset(
      xFor(minBeta),
      yFor(rfPct + minBeta * (rmPct - rfPct)),
    );
    final smlEnd = Offset(
      xFor(maxBeta),
      yFor(rfPct + maxBeta * (rmPct - rfPct)),
    );
    canvas.drawLine(
      smlStart,
      smlEnd,
      Paint()
        ..color = AppColors.accent.withValues(alpha: 0.8)
        ..strokeWidth = 2.0,
    );

    final rfPt = Offset(xFor(0.0), yFor(rfPct));
    canvas.drawCircle(rfPt, 4, Paint()..color = AppColors.warning);
    final rfLabel = TextPainter(
      text: TextSpan(
        text: 'Rf: ${rfPct.toStringAsFixed(1)}%',
        style: const TextStyle(
          color: AppColors.warning,
          fontSize: 10,
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    rfLabel.paint(canvas, Offset(rfPt.dx + 6, rfPt.dy - rfLabel.height - 2));

    for (final a in analyses) {
      final isBench = a.fund.ticker == benchmarkTicker;
      final isFocus = a.fund.ticker == focusTicker;
      final pt = Offset(xFor(a.capm.beta), yFor(a.risk.cagr * 100));

      final dotColor = isBench
          ? const Color(0xFFA855F7)
          : (a.capm.annualizedAlpha >= 0
                ? AppColors.positive
                : AppColors.negative);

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
