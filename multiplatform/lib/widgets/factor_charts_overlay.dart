part of 'factor_charts.dart';

class OverlayLineSeries {
  final String label;
  final Color color;
  final List<String> dates;
  final List<double> values;

  const OverlayLineSeries({
    required this.label,
    required this.color,
    required this.dates,
    required this.values,
  });
}

const overlayPalette = [
  Color(0xFF38BDF8), // Cyan
  Color(0xFF34D399), // Emerald
  Color(0xFFFBBF24), // Amber
  Color(0xFFA855F7), // Purple
  Color(0xFFF43F5E), // Rose
  Color(0xFF06B6D4), // Teal
];

/// Multi-fund overlay line chart with 5-tick axes and hover tooltips.
String _formatCompactOverlayValue(
  double v,
  String suffix, {
  bool axis = false,
  String prefix = '',
}) {
  if (suffix.isEmpty) {
    final av = v.abs();
    final sign = v < 0 ? '-' : '';
    if (av >= 1e9) return '$sign$prefix${(av / 1e9).toStringAsFixed(2)}B';
    if (av >= 1e6) return '$sign$prefix${(av / 1e6).toStringAsFixed(2)}M';
    if (av >= 1e4) return '$sign$prefix${(av / 1e3).toStringAsFixed(1)}k';
    if (av >= 1000) return '$sign$prefix${(av / 1e3).toStringAsFixed(2)}k';
    return '$sign$prefix${av.toStringAsFixed(axis ? 0 : 2)}';
  }
  return '${v.toStringAsFixed(axis ? 1 : 2)}$suffix';
}

class MultiSeriesLineChart extends StatelessWidget {
  final List<OverlayLineSeries> series;
  final String unitPrefix;
  final String unitSuffix;
  final bool sortDates;
  final double height;
  final String? storageId;
  final bool showTypeSwitcher;

  const MultiSeriesLineChart({
    super.key,
    required this.series,
    this.unitPrefix = '',
    this.unitSuffix = '%',
    this.sortDates = true,
    this.height = 300,
    this.storageId,
    this.showTypeSwitcher = true,
  });

  @override
  Widget build(BuildContext context) {
    final valid = series.where((s) => s.values.length >= 2).toList();
    if (valid.isEmpty) {
      return SizedBox(
        height: 180,
        child: Center(
          child: Text(
            'Insufficient history for overlay.',
            style: TextStyle(color: AppColors.textSecondary),
          ),
        ),
      );
    }

    final dateSet = <String>{};
    final dateValueMaps = <Map<String, double>>[];
    for (final s in valid) {
      dateSet.addAll(s.dates);
      dateValueMaps.add({
        for (int i = 0; i < s.dates.length; i++) s.dates[i]: s.values[i],
      });
    }
    final allDates = dateSet.toList();
    if (sortDates) allDates.sort();

    final frameHeight = DashboardCardSizeScope.maybeOf(context) != null
        ? math.max(100.0, DashboardCardSizeScope.maybeOf(context)!.height - 78.0)
        : height;

    final latestSummaries = [
      for (final s in valid.take(4))
        '${s.label} $unitPrefix${s.values.last.toStringAsFixed(1)}$unitSuffix',
    ].join(', ');
    final dateRange = allDates.length >= 2
        ? '${allDates.first} to ${allDates.last}'
        : '';
    return Semantics(
      container: true,
      image: true,
      label:
          'Time series chart (${valid.length} series${dateRange.isNotEmpty ? ', $dateRange' : ''}): '
          '$latestSummaries',
      child: SwitchableChartHost(
        shape: ChartDataShape.timeSeries,
        allowed: const [
          ChartType.line,
          ChartType.area,
          ChartType.steppedLine,
          ChartType.column,
        ],
        defaultType: ChartType.line,
        storageId: storageId,
        showSwitcher: showTypeSwitcher,
        headerSpacing: 12,
      leadingHeader: Wrap(
        spacing: 14,
        runSpacing: 6,
        children: valid
            .map((s) => _SimpleLegend(color: s.color, label: s.label))
            .toList(),
      ),
      builder: (_, type) => InteractiveChartFrame(
        height: frameHeight,
        painterBuilder: (hoverPos) => _MultiSeriesPainter(
          valid,
          allDates,
          unitPrefix,
          unitSuffix,
          hoverPos,
          chartType: type,
        ),
        hitTest: (pos, size) {
          const leftPad = 56.0;
          const rightPad = 16.0;
          final w = math.max(10.0, size.width - leftPad - rightPad);
          if (allDates.length < 2 ||
              pos.dx < leftPad ||
              pos.dx > leftPad + w) {
            return null;
          }
          final idx = (((pos.dx - leftPad) / w) * (allDates.length - 1))
              .round()
              .clamp(0, allDates.length - 1);
          final date = allDates[idx];
          final entries = [
            for (int i = 0; i < valid.length; i++)
              if (dateValueMaps[i].containsKey(date))
                (
                  label: valid[i].label,
                  numVal: dateValueMaps[i][date]!,
                  color: valid[i].color,
                ),
          ]..sort((a, b) => b.numVal.compareTo(a.numVal));
          return ChartHoverResult(
            anchor: pos,
            title: date,
            rows: [
              for (final e in entries)
                (
                  label: e.label,
                  value: _formatCompactOverlayValue(
                    e.numVal,
                    unitSuffix,
                    prefix: unitPrefix,
                  ),
                  color: e.color,
                ),
            ],
          );
        },
      ),
    ),
    );
  }
}

class _MultiSeriesPainter extends CustomPainter {
  final List<OverlayLineSeries> series;
  final List<String> allDates;
  final String unitPrefix;
  final String unitSuffix;
  final Offset? hoverPos;
  final ChartType chartType;

  _MultiSeriesPainter(
    this.series,
    this.allDates,
    this.unitPrefix,
    this.unitSuffix,
    this.hoverPos, {
    this.chartType = ChartType.line,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (allDates.length < 2) return;
    const leftPad = 56.0;
    const rightPad = 16.0;
    const topPad = 12.0;
    const bottomPad = 24.0;
    final w = math.max(10.0, size.width - leftPad - rightPad);
    final h = math.max(10.0, size.height - topPad - bottomPad);

    final dateToIdx = {
      for (int i = 0; i < allDates.length; i++) allDates[i]: i,
    };

    double minY = chartType == ChartType.column ? 0.0 : series.first.values.first;
    double maxY = chartType == ChartType.column ? 0.0 : series.first.values.first;
    for (final s in series) {
      for (final v in s.values) {
        minY = math.min(minY, v);
        maxY = math.max(maxY, v);
      }
    }
    final rawMinY = minY;
    final pad = math.max(0.5, (maxY - minY) * 0.10);
    minY = rawMinY >= 0 ? math.max(0.0, minY - pad) : minY - pad;
    maxY += pad;

    double xForDate(String d) =>
        leftPad + ((dateToIdx[d] ?? 0) / (allDates.length - 1)) * w;
    double yFor(double v) =>
        topPad + h - ((v - minY) / math.max(0.01, maxY - minY)) * h;
    final baseY = yFor(0.0).clamp(topPad, topPad + h).toDouble();

    drawChartGridAndAxes(
      canvas: canvas,
      leftPad: leftPad,
      topPad: topPad,
      chartW: w,
      chartH: h,
      minY: minY,
      maxY: maxY,
      formatY: (v) => _formatCompactOverlayValue(
        v,
        unitSuffix,
        axis: true,
        prefix: unitPrefix,
      ),
      xLabels: allDates,
    );

    if (chartType == ChartType.column) {
      final slotW = w / math.max(1, allDates.length - 1);
      final groupW = math.max(1.8, math.min(28.0, slotW * 0.78));
      final barW = math.max(1.0, groupW / math.max(1, series.length));
      for (int si = 0; si < series.length; si++) {
        final s = series[si];
        final paint = Paint()..color = s.color.withValues(alpha: 0.85);
        final offset = (si - (series.length - 1) / 2.0) * barW;
        for (int i = 0; i < s.values.length; i++) {
          final cx = xForDate(s.dates[i]) + offset;
          final vy = yFor(s.values[i]);
          canvas.drawRect(
            Rect.fromLTRB(
              cx - barW * 0.45,
              math.min(baseY, vy),
              cx + barW * 0.45,
              math.max(baseY, vy),
            ),
            paint,
          );
        }
      }
    } else {
      final areaAlpha = series.length <= 1 ? 0.24 : 0.13;
      for (final s in series) {
        final path = Path();
        double? firstX;
        double? lastX;
        double? prevY;
        for (int i = 0; i < s.values.length; i++) {
          final x = xForDate(s.dates[i]);
          final y = yFor(s.values[i]);
          if (i == 0) {
            path.moveTo(x, y);
            firstX = x;
          } else if (chartType == ChartType.steppedLine && prevY != null) {
            path.lineTo(x, prevY);
            path.lineTo(x, y);
          } else {
            path.lineTo(x, y);
          }
          lastX = x;
          prevY = y;
        }
        if (chartType == ChartType.area && firstX != null && lastX != null) {
          final fill = Path.from(path)
            ..lineTo(lastX, baseY)
            ..lineTo(firstX, baseY)
            ..close();
          canvas.drawPath(
            fill,
            Paint()..color = s.color.withValues(alpha: areaAlpha),
          );
        }
        canvas.drawPath(
          path,
          Paint()
            ..color = s.color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0,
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
  bool shouldRepaint(covariant _MultiSeriesPainter oldDelegate) => true;
}

