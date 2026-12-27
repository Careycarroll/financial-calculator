import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

import '../../data/market_db.dart';
import 'concept_help_button.dart';
import '../../../../theme/app_theme.dart';

class QuantMetricsCard extends StatelessWidget {
  final List<SeriesPoint> points;
  final List<SeriesPoint> fullPoints;

  const QuantMetricsCard({
    super.key,
    required this.points,
    required this.fullPoints,
  });

  double? _trailingReturn(int tradingDays) {
    if (fullPoints.length <= tradingDays) return null;
    final latest = fullPoints.last.value;
    final prev = fullPoints[fullPoints.length - 1 - tradingDays].value;
    if (prev == 0) return null;
    return ((latest / prev) - 1.0) * 100.0;
  }

  double? _pctVsMa200() {
    if (fullPoints.length < 200) return null;
    double sum = 0;
    for (int i = fullPoints.length - 200; i < fullPoints.length; i++) {
      sum += fullPoints[i].value;
    }
    final ma = sum / 200.0;
    if (ma == 0) return null;
    return ((fullPoints.last.value / ma) - 1.0) * 100.0;
  }

  double? _annualizedVol(List<SeriesPoint> pts) {
    if (pts.length < 20) return null;
    final rets = <double>[];
    for (int i = 1; i < pts.length; i++) {
      final p = pts[i - 1].value;
      if (p > 0) rets.add((pts[i].value / p) - 1.0);
    }
    if (rets.length < 10) return null;
    final mean = rets.reduce((a, b) => a + b) / rets.length;
    double sumSq = 0;
    for (final r in rets) {
      final d = r - mean;
      sumSq += d * d;
    }
    final variance = sumSq / (rets.length - 1);
    return math.sqrt(variance) * math.sqrt(252) * 100.0;
  }

  double? _maxDrawdown(List<SeriesPoint> pts) {
    if (pts.length < 2) return null;
    double peak = pts.first.value;
    double maxDd = 0;
    for (final pt in pts) {
      if (pt.value > peak) peak = pt.value;
      if (peak > 0) {
        final dd = ((pt.value / peak) - 1.0) * 100.0;
        if (dd < maxDd) maxDd = dd;
      }
    }
    return maxDd;
  }

  double? _sharpe(List<SeriesPoint> pts) {
    if (pts.length < 30) return null;
    final rets = <double>[];
    for (int i = 1; i < pts.length; i++) {
      final p = pts[i - 1].value;
      if (p > 0) rets.add((pts[i].value / p) - 1.0);
    }
    if (rets.length < 20) return null;
    const rfDaily = 0.04 / 252.0; // ~4% risk-free baseline
    final excess = rets.map((r) => r - rfDaily).toList();
    final mean = excess.reduce((a, b) => a + b) / excess.length;
    double sumSq = 0;
    for (final r in excess) {
      final d = r - mean;
      sumSq += d * d;
    }
    final sd = math.sqrt(sumSq / (excess.length - 1));
    if (sd == 0) return null;
    return (mean / sd) * math.sqrt(252);
  }

  Widget _stat(String label, double? val, {String suffix = '%', bool signed = false, bool inverseColor = false}) {
    Color color = AppColors.textPrimary;
    String text = '—';
    if (val != null) {
      text = '${signed && val > 0 ? "+" : ""}${val.toStringAsFixed(val.abs() >= 100 ? 1 : 2)}$suffix';
      if (signed) {
        color = val > 0
            ? (inverseColor ? const Color(0xFFF85149) : const Color(0xFF3FB950))
            : val < 0
                ? (inverseColor ? const Color(0xFF3FB950) : const Color(0xFFF85149))
                : AppColors.ink(0.72);
      } else if (inverseColor && val < 0) {
        color = const Color(0xFFF85149);
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: TextStyle(fontSize: 10, color: AppColors.textSecondary)),
        Text(text, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: color)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final r1m = _trailingReturn(21);
    final r3m = _trailingReturn(63);
    final r6m = _trailingReturn(126);
    final r1y = _trailingReturn(252);
    final vs200 = _pctVsMa200();
    final vol = _annualizedVol(points);
    final maxDd = _maxDrawdown(points);
    final sharpe = _sharpe(points);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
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
              Text(
                'Momentum & Risk',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
              SizedBox(width: 6),
              ConceptHelpButton(conceptKey: 'momentum_risk'),
              Spacer(),
              Text(
                'Local DB • Selected Range',
                style: TextStyle(fontSize: 10.5, color: AppColors.textMuted),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 20,
            runSpacing: 10,
            children: [
              _stat('1M Ret', r1m, signed: true),
              _stat('3M Ret', r3m, signed: true),
              _stat('6M Ret', r6m, signed: true),
              _stat('1Y Ret', r1y, signed: true),
              _stat('vs 200D', vs200, signed: true),
              _stat('Ann. Vol', vol),
              _stat('Max DD', maxDd, inverseColor: true),
              _stat('Sharpe', sharpe, suffix: '', signed: true),
            ],
          ),
        ],
      ),
    );
  }
}
