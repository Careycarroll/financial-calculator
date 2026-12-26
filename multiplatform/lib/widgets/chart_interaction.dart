import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

class ChartHoverResult {
  final Offset anchor;
  final String title;
  final List<({String label, String value, Color color})> rows;

  const ChartHoverResult({
    required this.anchor,
    required this.title,
    required this.rows,
  });
}

/// Shared hover/touch wrapper that renders a vertical crosshair and floating tooltip
/// on top of any [CustomPainter] chart.
class InteractiveChartFrame extends StatefulWidget {
  final double height;
  final CustomPainter Function(Offset? hoverPos) painterBuilder;
  final ChartHoverResult? Function(Offset hoverPos, Size size)? hitTest;

  const InteractiveChartFrame({
    super.key,
    required this.height,
    required this.painterBuilder,
    this.hitTest,
  });

  @override
  State<InteractiveChartFrame> createState() => _InteractiveChartFrameState();
}

class _InteractiveChartFrameState extends State<InteractiveChartFrame> {
  Offset? _hoverPos;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: widget.height,
      width: double.infinity,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = Size(constraints.maxWidth, widget.height);
          final hover = (_hoverPos != null && widget.hitTest != null)
              ? widget.hitTest!(_hoverPos!, size)
              : null;

          return MouseRegion(
            cursor: SystemMouseCursors.precise,
            onHover: (e) => setState(() => _hoverPos = e.localPosition),
            onExit: (_) => setState(() => _hoverPos = null),
            child: GestureDetector(
              onPanUpdate: (d) => setState(() => _hoverPos = d.localPosition),
              onPanEnd: (_) => setState(() => _hoverPos = null),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: widget.painterBuilder(_hoverPos),
                    ),
                  ),
                  if (hover != null) _buildTooltip(hover, size),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildTooltip(ChartHoverResult hover, Size size) {
    const tooltipW = 232.0;
    final placeLeft = hover.anchor.dx > size.width - tooltipW - 24;
    final left = placeLeft
        ? math.max(8.0, hover.anchor.dx - tooltipW - 12)
        : math.min(size.width - tooltipW - 8, hover.anchor.dx + 12);
    final top = hover.anchor.dy
        .clamp(6.0, math.max(6.0, size.height - 96.0))
        .toDouble();

    return Positioned(
      left: left,
      top: top,
      width: tooltipW,
      child: IgnorePointer(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: AppColors.surfaceElevated.withValues(alpha: 0.96),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppColors.border),
            boxShadow: const [
              BoxShadow(
                color: Colors.black45,
                blurRadius: 8,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                hover.title,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              for (final r in hover.rows)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: r.color,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                r.label,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        r.value,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Draws 5 horizontal gridlines + Y labels and up to 5 evenly-spaced X date/category labels.
void drawChartGridAndAxes({
  required Canvas canvas,
  required double leftPad,
  required double topPad,
  required double chartW,
  required double chartH,
  required double minY,
  required double maxY,
  required String Function(double) formatY,
  required List<String> xLabels,
  int yTicks = 5,
  int maxXTicks = 5,
}) {
  final gridPaint = Paint()
    ..color = AppColors.border.withValues(alpha: 0.35)
    ..strokeWidth = 1;

  for (int i = 0; i < yTicks; i++) {
    final frac = yTicks == 1 ? 0.0 : i / (yTicks - 1);
    final val = minY + (maxY - minY) * frac;
    final y = topPad + chartH - frac * chartH;
    canvas.drawLine(Offset(leftPad, y), Offset(leftPad + chartW, y), gridPaint);

    final tp = TextPainter(
      text: TextSpan(
        text: formatY(val),
        style: const TextStyle(color: AppColors.textSecondary, fontSize: 10),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(leftPad - tp.width - 6, y - tp.height / 2));
  }

  // Highlight zero line if inside range
  if (minY < 0 && maxY > 0) {
    final zeroY = topPad + chartH - ((0.0 - minY) / (maxY - minY)) * chartH;
    canvas.drawLine(
      Offset(leftPad, zeroY),
      Offset(leftPad + chartW, zeroY),
      Paint()
        ..color = AppColors.border.withValues(alpha: 0.8)
        ..strokeWidth = 1.2,
    );
  }

  if (xLabels.length >= 2 && chartW > 0) {
    final tickCount = math.min(maxXTicks, xLabels.length);
    for (int i = 0; i < tickCount; i++) {
      final idx = tickCount == 1
          ? 0
          : ((i / (tickCount - 1)) * (xLabels.length - 1)).round();
      final x = leftPad + (idx / (xLabels.length - 1)) * chartW;
      final tp = TextPainter(
        text: TextSpan(
          text: xLabels[idx],
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final maxDx = math.max(leftPad, leftPad + chartW - tp.width);
      final dx = (x - tp.width / 2).clamp(leftPad, maxDx).toDouble();
      tp.paint(canvas, Offset(dx, topPad + chartH + 6));
    }
  }
}

void drawHoverCrosshair(
  Canvas canvas, {
  required Offset? hoverPos,
  required double leftPad,
  required double topPad,
  required double chartW,
  required double chartH,
}) {
  if (hoverPos == null) return;
  if (hoverPos.dx < leftPad || hoverPos.dx > leftPad + chartW) return;
  canvas.drawLine(
    Offset(hoverPos.dx, topPad),
    Offset(hoverPos.dx, topPad + chartH),
    Paint()
      ..color = AppColors.accent.withValues(alpha: 0.45)
      ..strokeWidth = 1.0,
  );
}
