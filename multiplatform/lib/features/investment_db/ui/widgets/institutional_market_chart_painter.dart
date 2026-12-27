part of 'institutional_market_chart.dart';

class _InstitutionalChartPainter extends CustomPainter {
  final _ChartViewport viewport;
  final List<OhlcvPoint> points;
  final InstitutionalPriceMode priceMode;
  final bool logScale;
  final bool hasVolume;
  final _AlignedBenchmark? alignedBench;
  final bool rebaseAsPercent;
  final List<double?>? sma50;
  final List<double?>? sma200;
  final List<double?>? ema20;
  final BollingerBands? bb;
  final double? low52w;
  final double? high52w;
  final double? costBasis;
  final double? invalidationPrice;
  final Map<int, List<ChartEventMarker>> markers;

  _InstitutionalChartPainter({
    required this.viewport,
    required this.points,
    required this.priceMode,
    required this.logScale,
    required this.hasVolume,
    required this.alignedBench,
    required this.rebaseAsPercent,
    required this.sma50,
    required this.sma200,
    required this.ema20,
    required this.bb,
    required this.low52w,
    required this.high52w,
    required this.costBasis,
    required this.invalidationPrice,
    required this.markers,
  }) : super(repaint: viewport);

  @override
  void paint(Canvas canvas, Size size) {
    final n = points.length;
    if (n < 2) return;
    final sw = _kTraceChart ? (Stopwatch()..start()) : null;

    const leftPad = _InstitutionalMarketChartState._leftPad;
    const rightPad = _InstitutionalMarketChartState._rightPad;
    const topPad = _InstitutionalMarketChartState._topPad;
    const bottomPad = _InstitutionalMarketChartState._bottomPad;
    final chartW = math.max(10.0, size.width - leftPad - rightPad);
    final totalH = math.max(40.0, size.height - topPad - bottomPad);
    final volH = hasVolume ? totalH * 0.20 : 0.0;
    final priceH = hasVolume ? totalH - volH - 8.0 : totalH;
    final volTop = topPad + priceH + 8.0;

    final vStart = viewport.viewStart.clamp(0.0, n.toDouble());
    final vEnd = viewport.viewEnd.clamp(vStart + 1.0, n.toDouble());
    final span = math.max(1.0, vEnd - vStart);
    final i0 = math.max(0, vStart.floor() - 1);
    final i1 = math.min(n - 1, vEnd.ceil());
    final visStart = i0.clamp(0, n - 1);
    final visEnd = i1.clamp(visStart, n - 1);
    final baseIdx = vStart.round().clamp(0, n - 1);

    // Continuous sub-pixel bar positioning (bar i centered at i + 0.5).
    double xAt(int i) => leftPad + (((i + 0.5) - vStart) / span) * chartW;
    final slotW = chartW / span;

    final ab = alignedBench;
    final comparing = ab != null;
    double? tickerBase;
    double? benchBase;
    if (comparing) {
      for (int i = baseIdx; i <= visEnd; i++) {
        final bv = ab.rawValues[i];
        if (bv != null && bv > 0 && points[i].value > 0) {
          tickerBase = points[i].value;
          benchBase = bv;
          break;
        }
      }
    }
    final activeRebase =
        comparing && tickerBase != null && benchBase != null;

    double rebase(double v, double base) =>
        rebaseAsPercent ? ((v / base) - 1.0) * 100.0 : (v / base) * 100.0;

    bool allPositive = true;
    if (logScale && !activeRebase) {
      for (int i = visStart; i <= visEnd; i++) {
        if (points[i].low <= 0 || points[i].value <= 0) {
          allPositive = false;
          break;
        }
      }
    }
    final effLog = logScale && !activeRebase && allPositive;

    double minRaw = double.infinity;
    double maxRaw = double.negativeInfinity;

    void include(double? v) {
      if (v == null || !v.isFinite) return;
      if (effLog && v <= 0) return;
      if (v < minRaw) minRaw = v;
      if (v > maxRaw) maxRaw = v;
    }

    if (activeRebase) {
      for (int i = visStart; i <= visEnd; i++) {
        include(rebase(points[i].value, tickerBase));
        final bv = ab.rawValues[i];
        if (bv != null && bv > 0) include(rebase(bv, benchBase));
      }
    } else {
      for (int i = visStart; i <= visEnd; i++) {
        final p = points[i];
        if (priceMode == InstitutionalPriceMode.line) {
          include(p.value);
        } else {
          include(p.low);
          include(p.high);
        }
        if (sma50 != null) include(sma50![i]);
        if (sma200 != null) include(sma200![i]);
        if (ema20 != null) include(ema20![i]);
        if (bb != null) {
          include(bb!.upper[i]);
          include(bb!.lower[i]);
        }
      }
      include(low52w);
      include(high52w);
      include(costBasis);
      include(invalidationPrice);
    }

    if (!minRaw.isFinite || !maxRaw.isFinite) {
      minRaw = 0;
      maxRaw = 1;
    }
    if ((maxRaw - minRaw).abs() < 1e-9) {
      final pad = math.max(1.0, minRaw.abs() * 0.05);
      minRaw -= pad;
      maxRaw += pad;
    }

    final targetMinScaled = scaleYValue(minRaw, logScale: effLog);
    final targetMaxScaled = scaleYValue(maxRaw, logScale: effLog);
    final padScaled = (targetMaxScaled - targetMinScaled) * 0.06;
    final tMin = targetMinScaled - padScaled;
    final tMax = targetMaxScaled + padScaled;

    // Update damped Y-axis targets; snap on first paint, glide smoothly after.
    viewport.targetMinY = tMin;
    viewport.targetMaxY = tMax;
    final sMin = viewport.dampedMinY ?? (viewport.dampedMinY = tMin);
    final sMax = viewport.dampedMaxY ?? (viewport.dampedMaxY = tMax);
    final sSpan = math.max(1e-9, sMax - sMin);

    double yAt(double raw) {
      final sv = scaleYValue(raw, logScale: effLog);
      return topPad + priceH - ((sv - sMin) / sSpan) * priceH;
    }

    // Horizontal gridlines & Y ticks
    final displayMin = effLog ? math.pow(10.0, sMin).toDouble() : sMin;
    final displayMax = effLog ? math.pow(10.0, sMax).toDouble() : sMax;
    final yTicks = generateYAxisTicks(
      displayMin,
      displayMax,
      logScale: effLog,
      targetCount: 5,
    );
    final gridPaint = viewport.gridPaint;

    for (final tick in yTicks) {
      final y = yAt(tick);
      if (y < topPad - 2 || y > topPad + priceH + 2) continue;
      canvas.drawLine(Offset(leftPad, y), Offset(leftPad + chartW, y), gridPaint);
      final label = activeRebase
          ? (rebaseAsPercent
              ? '${tick >= 0 ? '+' : ''}${tick.toStringAsFixed(0)}%'
              : tick.toStringAsFixed(0))
          : '\$${tick >= 1000 ? tick.toStringAsFixed(0) : tick.toStringAsFixed(tick < 10 ? 2 : 0)}';
      final tp = viewport.getLabelPainter(label);
      tp.paint(canvas, Offset(leftPad - tp.width - 6, y - tp.height / 2));
    }

    // Adaptive date ticks locked to data coordinates (glide smoothly on pan!).
    final tickTarget = 6;
    final stepBars = math.max(1, (span / tickTarget).round());
    final firstTick = ((vStart / stepBars).ceil() * stepBars).clamp(0, n - 1);
    for (int idx = firstTick; idx <= visEnd; idx += stepBars) {
      final x = xAt(idx);
      if (x < leftPad || x > leftPad + chartW) continue;
      final raw = points[idx].date;
      final label = span <= 180
          ? (raw.length >= 10 ? raw.substring(5) : raw)
          : span <= 760
              ? (raw.length >= 7 ? raw.substring(0, 7) : raw)
              : (raw.length >= 4 ? raw.substring(0, 4) : raw);
      final tp = viewport.getLabelPainter(label);
      final dx = (x - tp.width / 2)
          .clamp(leftPad, math.max(leftPad, leftPad + chartW - tp.width));
      tp.paint(canvas, Offset(dx.toDouble(), size.height - bottomPad + 8));
    }

    // Clip all plotted data to the chart frame for crisp sub-pixel edges.
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(leftPad, topPad, chartW, totalH));

    // Rebased baseline
    if (activeRebase) {
      _drawDashedHLine(
        canvas,
        yAt(rebaseAsPercent ? 0.0 : 100.0),
        leftPad,
        leftPad + chartW,
        AppColors.textMuted,
      );
    }

    // Shaded ruler window
    final rA = viewport.rulerA;
    final rB = viewport.rulerB;
    if (rA != null && rB != null) {
      final iA = math.min(rA, rB).clamp(0, n - 1);
      final iB = math.max(rA, rB).clamp(0, n - 1);
      final x0 = xAt(iA);
      final x1 = xAt(iB);
      final rc = points[iB].value >= points[iA].value
          ? AppColors.positive
          : AppColors.negative;
      canvas.drawRect(
        Rect.fromLTRB(x0, topPad, x1, topPad + totalH),
        viewport.fillPaint..color = rc.withValues(alpha: 0.14),
      );
      final rulerLine = viewport.rulerLinePaint
        ..color = rc.withValues(alpha: 0.75);
      canvas.drawLine(Offset(x0, topPad), Offset(x0, topPad + totalH), rulerLine);
      canvas.drawLine(Offset(x1, topPad), Offset(x1, topPad + totalH), rulerLine);
    }

    // Event marker vertical lines (only visible slice)
    final mPaint = viewport.markerPaint;
    for (final entry in markers.entries) {
      if (entry.key < visStart || entry.key > visEnd) continue;
      final x = xAt(entry.key);
      final m = entry.value.first;
      mPaint
        ..color = m.color.withValues(alpha: m.isMacro ? 0.25 : 0.45)
        ..strokeWidth = m.isMacro ? 1.0 : 1.2;
      canvas.drawLine(Offset(x, topPad), Offset(x, topPad + priceH), mPaint);
    }

    // Price region sub-clip
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(leftPad, topPad, chartW, priceH));

    // Horizontal reference lines
    if (high52w != null) {
      _drawDashedHLine(
        canvas,
        yAt(high52w!),
        leftPad,
        leftPad + chartW,
        AppColors.positive.withValues(alpha: 0.55),
        label: '52W H \$${high52w!.toStringAsFixed(0)}',
      );
    }
    if (low52w != null) {
      _drawDashedHLine(
        canvas,
        yAt(low52w!),
        leftPad,
        leftPad + chartW,
        AppColors.negative.withValues(alpha: 0.55),
        label: '52W L \$${low52w!.toStringAsFixed(0)}',
      );
    }
    if (costBasis != null) {
      _drawDashedHLine(
        canvas,
        yAt(costBasis!),
        leftPad,
        leftPad + chartW,
        const Color(0xFF38BDF8),
        label: 'Basis \$${costBasis!.toStringAsFixed(2)}',
      );
    }
    if (invalidationPrice != null) {
      _drawDashedHLine(
        canvas,
        yAt(invalidationPrice!),
        leftPad,
        leftPad + chartW,
        const Color(0xFFF43F5E),
        label: 'Invalid \$${invalidationPrice!.toStringAsFixed(2)}',
      );
    }

    // Bollinger Bands fill & lines
    if (bb != null) {
      final fill = Path();
      final upper = bb!.upper;
      final lower = bb!.lower;
      final mid = bb!.middle;
      int? firstIdx;
      for (int i = visStart; i <= visEnd; i++) {
        if (upper[i] != null && lower[i] != null) {
          final pt = Offset(xAt(i), yAt(upper[i]!));
          if (firstIdx == null) {
            fill.moveTo(pt.dx, pt.dy);
            firstIdx = i;
          } else {
            fill.lineTo(pt.dx, pt.dy);
          }
        }
      }
      if (firstIdx != null) {
        for (int i = visEnd; i >= firstIdx; i--) {
          if (upper[i] != null && lower[i] != null) {
            fill.lineTo(xAt(i), yAt(lower[i]!));
          }
        }
        fill.close();
        canvas.drawPath(
          fill,
          viewport.fillPaint
            ..color = const Color(0xFF38BDF8).withValues(alpha: 0.08),
        );
        _drawOptionalRange(
          canvas,
          upper,
          visStart,
          visEnd,
          xAt,
          yAt,
          const Color(0xFF38BDF8).withValues(alpha: 0.45),
          strokeWidth: 1.0,
        );
        _drawOptionalRange(
          canvas,
          lower,
          visStart,
          visEnd,
          xAt,
          yAt,
          const Color(0xFF38BDF8).withValues(alpha: 0.45),
          strokeWidth: 1.0,
        );
        _drawOptionalRange(
          canvas,
          mid,
          visStart,
          visEnd,
          xAt,
          yAt,
          const Color(0xFF38BDF8).withValues(alpha: 0.35),
          strokeWidth: 1.0,
        );
      }
    }

    // Main price / comparison series
    if (activeRebase) {
      final bPath = Path();
      bool bStarted = false;
      for (int i = visStart; i <= visEnd; i++) {
        final bv = ab.rawValues[i];
        if (bv == null || bv <= 0) {
          bStarted = false;
          continue;
        }
        final pt = Offset(xAt(i), yAt(rebase(bv, benchBase)));
        if (!bStarted) {
          bPath.moveTo(pt.dx, pt.dy);
          bStarted = true;
        } else {
          bPath.lineTo(pt.dx, pt.dy);
        }
      }
      canvas.drawPath(
        bPath,
        viewport.linePaint
          ..color = AppColors.warning
          ..strokeWidth = 1.9,
      );

      final tPath = Path();
      for (int i = visStart; i <= visEnd; i++) {
        final pt = Offset(xAt(i), yAt(rebase(points[i].value, tickerBase)));
        if (i == visStart) {
          tPath.moveTo(pt.dx, pt.dy);
        } else {
          tPath.lineTo(pt.dx, pt.dy);
        }
      }
      canvas.drawPath(
        tPath,
        viewport.linePaint
          ..color = AppColors.accent
          ..strokeWidth = 2.2,
      );
    } else if (priceMode == InstitutionalPriceMode.line) {
      final isUp = points[visEnd].value >= points[visStart].value;
      final c = isUp ? AppColors.positive : AppColors.negative;
      final line = Path();
      for (int i = visStart; i <= visEnd; i++) {
        final pt = Offset(xAt(i), yAt(points[i].value));
        if (i == visStart) {
          line.moveTo(pt.dx, pt.dy);
        } else {
          line.lineTo(pt.dx, pt.dy);
        }
      }
      final area = Path.from(line)
        ..lineTo(xAt(visEnd), topPad + priceH)
        ..lineTo(xAt(visStart), topPad + priceH)
        ..close();
      canvas.drawPath(area, viewport.fillPaint..color = c.withValues(alpha: 0.10));
      canvas.drawPath(
        line,
        viewport.linePaint
          ..color = c
          ..strokeWidth = 2.0,
      );
    } else {
      final bodyW = math.max(1.2, math.min(14.0, slotW * 0.68));
      final tickW = math.max(1.5, math.min(6.0, bodyW * 0.55));
      final wickPaint = viewport.wickPaint
        ..strokeWidth = slotW < 3 ? 0.8 : 1.2;
      final posPaint = viewport.posPaint;
      final negPaint = viewport.negPaint;
      for (int i = visStart; i <= visEnd; i++) {
        final p = points[i];
        final cx = xAt(i);
        final yO = yAt(p.open);
        final yH = yAt(p.high);
        final yL = yAt(p.low);
        final yC = yAt(p.close);
        final isUp = p.close >= p.open;
        wickPaint.color = isUp ? AppColors.positive : AppColors.negative;
        canvas.drawLine(Offset(cx, yH), Offset(cx, yL), wickPaint);
        if (priceMode == InstitutionalPriceMode.ohlc) {
          canvas.drawLine(Offset(cx - tickW, yO), Offset(cx, yO), wickPaint);
          canvas.drawLine(Offset(cx, yC), Offset(cx + tickW, yC), wickPaint);
        } else {
          final top = math.min(yO, yC);
          final bot = math.max(yO, yC);
          canvas.drawRect(
            Rect.fromLTRB(
              cx - bodyW / 2,
              top,
              cx + bodyW / 2,
              math.max(top + 1.2, bot),
            ),
            isUp ? posPaint : negPaint,
          );
        }
      }
    }

    // Moving averages
    if (sma50 != null) {
      _drawOptionalRange(canvas, sma50!, visStart, visEnd, xAt, yAt, const Color(0xFF38BDF8));
    }
    if (sma200 != null) {
      _drawOptionalRange(canvas, sma200!, visStart, visEnd, xAt, yAt, const Color(0xFFFBBF24));
    }
    if (ema20 != null) {
      _drawOptionalRange(canvas, ema20!, visStart, visEnd, xAt, yAt, const Color(0xFFA855F7));
    }

    canvas.restore(); // end price region clip

    // Volume histogram sub-band
    if (hasVolume) {
      double maxVol = 0.0;
      for (int i = visStart; i <= visEnd; i++) {
        if (points[i].volume > maxVol) maxVol = points[i].volume;
      }
      if (maxVol > 0) {
        final barW = math.max(1.0, math.min(12.0, slotW * 0.68));
        final volPos = viewport.volPosPaint;
        final volNeg = viewport.volNegPaint;
        for (int i = visStart; i <= visEnd; i++) {
          final p = points[i];
          if (p.volume <= 0) continue;
          final cx = xAt(i);
          final h = (p.volume / maxVol) * volH;
          canvas.drawRect(
            Rect.fromLTRB(
              cx - barW / 2,
              volTop + volH - h,
              cx + barW / 2,
              volTop + volH,
            ),
            p.close >= p.open ? volPos : volNeg,
          );
        }
      }
    }

    // Axis event diamonds
    for (final entry in markers.entries) {
      if (entry.key < visStart || entry.key > visEnd) continue;
      final x = xAt(entry.key);
      final y = topPad + priceH + 1;
      final m = entry.value.first;
      final d = m.isMacro ? 3.5 : 5.0;
      final diamond = Path()
        ..moveTo(x, y - d)
        ..lineTo(x + d, y)
        ..lineTo(x, y + d)
        ..lineTo(x - d, y)
        ..close();
      canvas.drawPath(diamond, viewport.markerPaint..color = m.color);
    }

    // Crosshair & ruler anchor dots
    final hoverIdx = viewport.hoverIdx;
    final hoverPos = viewport.hoverPos;
    if (hoverIdx != null && hoverPos != null) {
      final hx = xAt(hoverIdx);
      canvas.drawLine(
        Offset(hx, topPad),
        Offset(hx, topPad + totalH),
        viewport.crosshairVPaint,
      );
      if (hoverPos.dy >= topPad && hoverPos.dy <= topPad + priceH) {
        canvas.drawLine(
          Offset(leftPad, hoverPos.dy),
          Offset(leftPad + chartW, hoverPos.dy),
          viewport.crosshairHPaint,
        );
      }
    }
    if (rA != null) {
      final i = rA.clamp(0, n - 1);
      final v = activeRebase ? rebase(points[i].value, tickerBase) : points[i].value;
      canvas.drawCircle(Offset(xAt(i), yAt(v)), 4.5, viewport.whiteDotPaint);
    }
    if (rB != null) {
      final i = rB.clamp(0, n - 1);
      final v = activeRebase ? rebase(points[i].value, tickerBase) : points[i].value;
      canvas.drawCircle(Offset(xAt(i), yAt(v)), 4.5, viewport.whiteDotPaint);
    }

    canvas.restore(); // end main chart clip
    if (sw != null) {
      sw.stop();
      viewport.recordPaintTiming(
        sw.elapsedMicroseconds,
        visibleBars: (visEnd - visStart + 1),
        mode: priceMode,
      );
    }
  }

  void _drawDashedHLine(
    Canvas canvas,
    double y,
    double x0,
    double x1,
    Color color, {
    String? label,
  }) {
    final paint = viewport.dashPaint..color = color;
    const dash = 5.0;
    const gap = 4.0;
    double x = x0;
    while (x < x1) {
      canvas.drawLine(Offset(x, y), Offset(math.min(x + dash, x1), y), paint);
      x += dash + gap;
    }
    if (label != null) {
      final tp = viewport.getLabelPainter(
        label,
        fontSize: 9.5,
        color: color,
        weight: FontWeight.w600,
      );
      tp.paint(
        canvas,
        Offset(x1 - tp.width - 2, math.max(2.0, y - tp.height - 2)),
      );
    }
  }

  void _drawOptionalRange(
    Canvas canvas,
    List<double?> values,
    int visStart,
    int visEnd,
    double Function(int) xAt,
    double Function(double) yAt,
    Color color, {
    double strokeWidth = 1.5,
  }) {
    final path = Path();
    bool started = false;
    for (int i = visStart; i <= visEnd; i++) {
      final v = values[i];
      if (v == null || !v.isFinite) {
        started = false;
        continue;
      }
      final pt = Offset(xAt(i), yAt(v));
      if (!started) {
        path.moveTo(pt.dx, pt.dy);
        started = true;
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    canvas.drawPath(
      path,
      viewport.linePaint
        ..color = color
        ..strokeWidth = strokeWidth,
    );
  }

  @override
  bool shouldRepaint(covariant _InstitutionalChartPainter old) =>
      !identical(old.points, points) ||
      old.priceMode != priceMode ||
      old.logScale != logScale ||
      old.hasVolume != hasVolume ||
      !identical(old.alignedBench, alignedBench) ||
      old.rebaseAsPercent != rebaseAsPercent ||
      old.low52w != low52w ||
      old.high52w != high52w ||
      old.costBasis != costBasis ||
      old.invalidationPrice != invalidationPrice ||
      !identical(old.sma50, sma50) ||
      !identical(old.sma200, sma200) ||
      !identical(old.ema20, ema20) ||
      !identical(old.bb, bb) ||
      !identical(old.markers, markers);
}
