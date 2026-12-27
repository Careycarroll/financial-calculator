part of 'factor_charts.dart';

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
  final String? storageId;
  final bool showTypeSwitcher;

  const GroupedExposureChart({
    super.key,
    required this.factors,
    required this.funds,
    this.storageId,
    this.showTypeSwitcher = true,
  });

  @override
  Widget build(BuildContext context) {
    if (factors.isEmpty || funds.isEmpty) return const SizedBox(height: 160);
    final allowed = [
      ChartType.groupedBar,
      ChartType.dumbbell,
      if (factors.length >= 3) ChartType.radar,
    ];
    final scope = DashboardCardSizeScope.maybeOf(context);
    final defaultHeight = math.max(
      180.0,
      factors.length * (funds.length * 14.0 + 22.0) + 28.0,
    );
    final height = scope != null
        ? math.max(130.0, scope.height - 78.0)
        : defaultHeight;
    final radarHeight = scope != null
        ? math.max(160.0, scope.height - 78.0)
        : 270.0;
    final dumbbellHeight = scope != null
        ? math.max(130.0, scope.height - 78.0)
        : math.max(180.0, factors.length * 38.0 + 32.0);
    return Semantics(
      container: true,
      image: true,
      label:
          'Grouped factor exposure chart: ${funds.map((f) => f.ticker).join(', ')} '
          'across ${factors.map((f) => f.symbol).join(', ')}',
      child: SwitchableChartHost(
        shape: ChartDataShape.comparison,
        allowed: allowed,
        defaultType: ChartType.groupedBar,
        storageId: storageId,
        showSwitcher: showTypeSwitcher,
        headerSpacing: 10,
      leadingHeader: Wrap(
        spacing: 14,
        runSpacing: 6,
        children: funds
            .map((f) => _SimpleLegend(color: f.color, label: f.ticker))
            .toList(),
      ),
      builder: (_, type) {
        if (type == ChartType.radar && factors.length >= 3) {
          return InteractiveChartFrame(
            height: radarHeight,
            painterBuilder: (hoverPos) => _FactorRadarPainter(
              labels: [for (final f in factors) f.symbol],
              series: [
                for (final fund in funds)
                  (
                    color: fund.color,
                    values: [
                      for (final fac in factors)
                        fund.betasByFactorKey[fac.key] ?? 0.0,
                    ],
                  ),
              ],
              hoverPos: hoverPos,
            ),
            hitTest: (pos, size) {
              final gIdx = _radarNearestSpoke(pos, size, factors.length);
              if (gIdx == null) return null;
              final fac = factors[gIdx];
              return ChartHoverResult(
                anchor: pos,
                title: '${fac.symbol} Loadings',
                rows: [
                  for (final f in funds)
                    (
                      label: f.ticker,
                      value: (f.betasByFactorKey[fac.key] ?? 0.0)
                          .toStringAsFixed(3),
                      color: f.color,
                    ),
                ],
              );
            },
          );
        }

        return InteractiveChartFrame(
          height: type == ChartType.dumbbell ? dumbbellHeight : height,
          painterBuilder: (_) => _GroupedExposurePainter(
            factors,
            funds,
            dumbbell: type == ChartType.dumbbell,
          ),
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
        );
      },
    ),
    );
  }
}

class _GroupedExposurePainter extends CustomPainter {
  final List<({String key, String symbol})> factors;
  final List<GroupedExposureFund> funds;
  final bool dumbbell;

  _GroupedExposurePainter(this.factors, this.funds, {this.dumbbell = false});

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
          style: TextStyle(color: AppColors.textSecondary, fontSize: 10),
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
      final cy = gTop + groupH / 2;

      final lbl = TextPainter(
        text: TextSpan(
          text: fac.symbol,
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      lbl.paint(canvas, Offset(leftPad - lbl.width - 10, cy - lbl.height / 2));

      if (dumbbell) {
        final xs = [
          for (final f in funds) xFor(f.betasByFactorKey[fac.key] ?? 0.0),
        ];
        final minX = xs.reduce(math.min);
        final maxX = xs.reduce(math.max);
        canvas.drawLine(
          Offset(minX, cy),
          Offset(maxX, cy),
          Paint()
            ..color = AppColors.border.withValues(alpha: 0.9)
            ..strokeWidth = 2.6
            ..strokeCap = StrokeCap.round,
        );
        for (int i = 0; i < funds.length; i++) {
          canvas.drawCircle(
            Offset(xs[i], cy),
            5.2,
            Paint()..color = funds[i].color,
          );
          canvas.drawCircle(
            Offset(xs[i], cy),
            5.2,
            Paint()
              ..color = AppColors.surfaceElevated
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.2,
          );
        }
      } else {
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
  }

  @override
  bool shouldRepaint(covariant _GroupedExposurePainter oldDelegate) => true;
}

int? _radarNearestSpoke(Offset pos, Size size, int count) {
  if (count < 3) return null;
  final center = Offset(size.width / 2, size.height / 2);
  final radius = math.min(size.width, size.height) * 0.36;
  final dx = pos.dx - center.dx;
  final dy = pos.dy - center.dy;
  final dist = math.sqrt(dx * dx + dy * dy);
  if (dist > radius * 1.28) return null;
  var angle = math.atan2(dy, dx) + math.pi / 2;
  if (angle < 0) angle += 2 * math.pi;
  final sector = (2 * math.pi) / count;
  return ((angle + sector / 2) / sector).floor() % count;
}

class _FactorRadarPainter extends CustomPainter {
  final List<String> labels;
  final List<({Color color, List<double> values})> series;
  final Offset? hoverPos;

  _FactorRadarPainter({
    required this.labels,
    required this.series,
    this.hoverPos,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final n = labels.length;
    if (n < 3 || series.isEmpty) return;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.max(36.0, math.min(size.width, size.height) * 0.36);

    double minV = 0.0;
    double maxV = 0.0;
    for (final s in series) {
      for (final v in s.values) {
        minV = math.min(minV, v);
        maxV = math.max(maxV, v);
      }
    }
    final hasNeg = minV < 0;
    final absMax = math.max(0.5, math.max(minV.abs(), maxV.abs()) * 1.15);
    final rMin = hasNeg ? -absMax : 0.0;
    final rMax = absMax;
    final span = math.max(0.01, rMax - rMin);

    double angleAt(int i) => -math.pi / 2 + (2 * math.pi * i) / n;
    double radFor(double v) =>
        ((v - rMin) / span).clamp(0.0, 1.0) * radius;

    final gridPaint = Paint()
      ..color = AppColors.border.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    for (final frac in [0.25, 0.5, 0.75, 1.0]) {
      final poly = Path();
      for (int i = 0; i < n; i++) {
        final a = angleAt(i);
        final pt = Offset(
          center.dx + math.cos(a) * radius * frac,
          center.dy + math.sin(a) * radius * frac,
        );
        if (i == 0) {
          poly.moveTo(pt.dx, pt.dy);
        } else {
          poly.lineTo(pt.dx, pt.dy);
        }
      }
      poly.close();
      canvas.drawPath(poly, gridPaint);
    }

    if (hasNeg) {
      final zeroR = radFor(0.0);
      canvas.drawCircle(
        center,
        zeroR,
        Paint()
          ..color = AppColors.border.withValues(alpha: 0.9)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
    }

    final hoveredIdx =
        hoverPos != null ? _radarNearestSpoke(hoverPos!, size, n) : null;

    for (int i = 0; i < n; i++) {
      final a = angleAt(i);
      final end = Offset(
        center.dx + math.cos(a) * radius,
        center.dy + math.sin(a) * radius,
      );
      canvas.drawLine(
        center,
        end,
        Paint()
          ..color = i == hoveredIdx
              ? AppColors.accent.withValues(alpha: 0.7)
              : AppColors.border.withValues(alpha: 0.45)
          ..strokeWidth = i == hoveredIdx ? 1.5 : 1.0,
      );

      final tp = TextPainter(
        text: TextSpan(
          text: labels[i],
          style: TextStyle(
            color: i == hoveredIdx
                ? AppColors.textPrimary
                : AppColors.textSecondary,
            fontSize: 10.5,
            fontWeight: i == hoveredIdx ? FontWeight.w700 : FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final rawLx = center.dx + math.cos(a) * (radius + 14) - tp.width / 2;
      final rawLy = center.dy + math.sin(a) * (radius + 14) - tp.height / 2;
      final lx = rawLx.clamp(2.0, math.max(2.0, size.width - tp.width - 2.0));
      final ly = rawLy.clamp(2.0, math.max(2.0, size.height - tp.height - 2.0));
      tp.paint(canvas, Offset(lx.toDouble(), ly.toDouble()));
    }

    final scaleText = hasNeg
        ? '0 ring · ±${absMax.toStringAsFixed(1)}'
        : 'max ${absMax.toStringAsFixed(1)}';
    final scaleTp = TextPainter(
      text: TextSpan(
        text: scaleText,
        style: TextStyle(color: AppColors.textMuted, fontSize: 9.5),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    scaleTp.paint(canvas, Offset(8, size.height - scaleTp.height - 4));

    final fillAlpha = series.length <= 1 ? 0.22 : 0.12;
    for (final s in series) {
      final path = Path();
      final pts = <Offset>[];
      for (int i = 0; i < n; i++) {
        final a = angleAt(i);
        final r = radFor(i < s.values.length ? s.values[i] : 0.0);
        final pt = Offset(center.dx + math.cos(a) * r, center.dy + math.sin(a) * r);
        pts.add(pt);
        if (i == 0) {
          path.moveTo(pt.dx, pt.dy);
        } else {
          path.lineTo(pt.dx, pt.dy);
        }
      }
      path.close();
      canvas.drawPath(path, Paint()..color = s.color.withValues(alpha: fillAlpha));
      canvas.drawPath(
        path,
        Paint()
          ..color = s.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
      for (final pt in pts) {
        canvas.drawCircle(pt, 3.2, Paint()..color = s.color);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _FactorRadarPainter oldDelegate) => true;
}
