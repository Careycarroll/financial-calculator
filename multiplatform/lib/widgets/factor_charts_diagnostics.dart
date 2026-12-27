part of 'factor_charts.dart';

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
      return SizedBox(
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
      leadingHeader: Wrap(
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
          style: TextStyle(color: AppColors.positive, fontSize: 10),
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

