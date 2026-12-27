import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/market_db.dart';
import 'concept_help_button.dart';
import '../../../../theme/app_theme.dart';

class RsiChartPanel extends StatelessWidget {
  final List<SeriesPoint> points;
  final int period;

  const RsiChartPanel({
    super.key,
    required this.points,
    this.period = 14,
  });

  List<FlSpot> _computeRsiSpots() {
    if (points.length <= period) return const [];
    final spots = <FlSpot>[];
    double gainSum = 0;
    double lossSum = 0;
    for (int i = 1; i <= period; i++) {
      final diff = points[i].value - points[i - 1].value;
      if (diff >= 0) {
        gainSum += diff;
      } else {
        lossSum -= diff;
      }
    }
    double avgGain = gainSum / period;
    double avgLoss = lossSum / period;
    double rsiAt(double g, double l) => l == 0 ? 100.0 : 100.0 - (100.0 / (1.0 + (g / l)));
    spots.add(FlSpot(period.toDouble(), rsiAt(avgGain, avgLoss)));

    for (int i = period + 1; i < points.length; i++) {
      final diff = points[i].value - points[i - 1].value;
      final gain = diff >= 0 ? diff : 0.0;
      final loss = diff < 0 ? -diff : 0.0;
      avgGain = ((avgGain * (period - 1)) + gain) / period;
      avgLoss = ((avgLoss * (period - 1)) + loss) / period;
      spots.add(FlSpot(i.toDouble(), rsiAt(avgGain, avgLoss)));
    }
    return spots;
  }

  @override
  Widget build(BuildContext context) {
    final spots = _computeRsiSpots();
    if (spots.isEmpty) {
      return const SizedBox.shrink();
    }
    final latest = spots.last.y;
    final badgeColor = latest >= 70
        ? const Color(0xFFF85149)
        : latest <= 30
            ? const Color(0xFF3FB950)
            : const Color(0xFFA371F7);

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
          Row(
            children: [
              const Text('RSI (14)', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
              const SizedBox(width: 6),
              const ConceptHelpButton(conceptKey: 'rsi', size: 14),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  latest.toStringAsFixed(1),
                  style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: badgeColor),
                ),
              ),
              const Spacer(),
              Text('70 OB  •  30 OS', style: TextStyle(fontSize: 10, color: AppColors.textMuted)),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 86,
            child: LineChart(
              duration: Duration.zero,
              LineChartData(
                minY: 0,
                maxY: 100,
                gridData: const FlGridData(show: false),
                borderData: FlBorderData(show: false),
                titlesData: const FlTitlesData(
                  topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(showTitles: true, reservedSize: 28, interval: 50),
                  ),
                ),
                extraLinesData: ExtraLinesData(
                  horizontalLines: [
                    HorizontalLine(y: 70, color: const Color(0xFFF85149).withValues(alpha: 0.5), strokeWidth: 1, dashArray: [4, 4]),
                    HorizontalLine(y: 30, color: const Color(0xFF3FB950).withValues(alpha: 0.5), strokeWidth: 1, dashArray: [4, 4]),
                  ],
                ),
                lineBarsData: [
                  LineChartBarData(
                    spots: spots,
                    isCurved: false,
                    color: const Color(0xFFA371F7),
                    barWidth: 1.4,
                    dotData: const FlDotData(show: false),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
