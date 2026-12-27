part of 'institutional_market_chart.dart';

/// Axis marker for saved hypotheses or macro statement releases.
class ChartEventMarker {
  final String date;
  final String label;
  final String detail;
  final Color color;
  final bool isMacro;

  const ChartEventMarker({
    required this.date,
    required this.label,
    required this.detail,
    required this.color,
    this.isMacro = false,
  });
}

/// Camera-only viewport state passed to [CustomPainter(repaint:)] so panning,
/// zooming, inertia, and crosshair hover never trigger full widget rebuilds
/// or array slices — delivering locked 60/120fps across macOS, mobile, and desktop.
typedef _LabelCacheKey = (String text, double fontSize, Color color, FontWeight weight);

class _ChartViewport extends ChangeNotifier {
  double viewStart = 0.0;
  double viewEnd = 0.0;
  double totalLen = 0.0;

  Offset? hoverPos;
  int? hoverIdx;
  int? rulerA;
  int? rulerB;

  // Damped Y-axis range (smooth vertical tracking without edge-popping).
  double? dampedMinY;
  double? dampedMaxY;
  double? targetMinY;
  double? targetMaxY;

  // Reusable Paint instances and bounded TextPainter cache so 60/120Hz pan/zoom
  // performs zero per-bar Paint allocations and zero repeated CoreText shaping.
  final Paint gridPaint = Paint()
    ..color = const Color(0xFF21262D)
    ..strokeWidth = 1.0;
  final Paint linePaint = Paint()..style = PaintingStyle.stroke;
  final Paint fillPaint = Paint()..style = PaintingStyle.fill;
  final Paint wickPaint = Paint()..style = PaintingStyle.stroke;
  final Paint posPaint = Paint()..color = AppColors.positive;
  final Paint negPaint = Paint()..color = AppColors.negative;
  final Paint volPosPaint = Paint()
    ..color = AppColors.positive.withValues(alpha: 0.42);
  final Paint volNegPaint = Paint()
    ..color = AppColors.negative.withValues(alpha: 0.42);
  final Paint crosshairVPaint = Paint()
    ..color = AppColors.accent.withValues(alpha: 0.5)
    ..strokeWidth = 1.0;
  final Paint crosshairHPaint = Paint()
    ..color = AppColors.hairline
    ..strokeWidth = 0.8;
  final Paint rulerLinePaint = Paint()..strokeWidth = 1.2;
  final Paint whiteDotPaint = Paint()..color = Colors.white;
  final Paint markerPaint = Paint();
  final Paint dashPaint = Paint()..strokeWidth = 1.1;

  static const int _maxCachedLabels = 160;
  final Map<_LabelCacheKey, TextPainter> _labelCache = {};
  int traceBurstPaintsLeft = 0;

  void recordPaintTiming(
    int elapsedUs, {
    required int visibleBars,
    required InstitutionalPriceMode mode,
  }) {
    if (!_kTraceChart) return;
    final ms = elapsedUs / 1000.0;
    final isBurst = traceBurstPaintsLeft > 0;
    if (isBurst) traceBurstPaintsLeft--;
    if (isBurst || ms >= 4.0) {
      _chartTrace(
        'paint=${ms.toStringAsFixed(1)}ms bars=$visibleBars mode=${mode.name} labels=${_labelCache.length} view=${_fmtWin(viewStart, viewEnd)}',
        tag: ms >= 8.0 ? DiagnosticTag.warn : DiagnosticTag.perf,
      );
    }
    if (ms >= 8.0) {
      PerfTimer.record('MarketChart.paint', ms.round());
    }
  }

  TextPainter getLabelPainter(
    String text, {
    double fontSize = 10.0,
    Color? color,
    FontWeight weight = FontWeight.normal,
  }) {
    final resolvedColor = color ?? AppColors.textSecondary;
    final key = (text, fontSize, resolvedColor, weight);
    final existing = _labelCache[key];
    if (existing != null) return existing;
    if (_labelCache.length >= _maxCachedLabels) {
      for (final tp in _labelCache.values) {
        tp.dispose();
      }
      _labelCache.clear();
    }
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(fontSize: fontSize, color: resolvedColor, fontWeight: weight),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    _labelCache[key] = tp;
    return tp;
  }

  double get span => math.max(1.0, viewEnd - viewStart);
  int get visibleBarCount => span.round().clamp(0, totalLen.round());
  bool get isZoomed => totalLen > 0 && (viewEnd - viewStart) < totalLen - 0.5;

  void setWindow(double start, double end) {
    if (start == viewStart && end == viewEnd) return;
    viewStart = start;
    viewEnd = end;
    notifyListeners();
  }

  void setHover(Offset? pos, int? idx) {
    if (pos == hoverPos && idx == hoverIdx) return;
    hoverPos = pos;
    hoverIdx = idx;
    notifyListeners();
  }

  void setRuler(int? a, int? b) {
    if (a == rulerA && b == rulerB) return;
    rulerA = a;
    rulerB = b;
    notifyListeners();
  }

  void resetDampedY() {
    dampedMinY = null;
    dampedMaxY = null;
    targetMinY = null;
    targetMaxY = null;
  }

  void notifyPaintOnly() => notifyListeners();

  @override
  void dispose() {
    for (final tp in _labelCache.values) {
      tp.dispose();
    }
    _labelCache.clear();
    super.dispose();
  }
}

/// Pre-aligned benchmark values indexed 1:1 with `fullPoints` so rebasing
/// during 120Hz pan/zoom is O(visibleBars) with zero allocations.
class _AlignedBenchmark {
  final List<double?> rawValues;
  final List<String> dates;

  const _AlignedBenchmark({required this.rawValues, required this.dates});

  static _AlignedBenchmark build(
    List<OhlcvPoint> tickerPts,
    List<SeriesPoint> benchPts,
  ) {
    final byDate = {for (final b in benchPts) b.date: b.value};
    double? last;
    final aligned = List<double?>.filled(tickerPts.length, null);
    final dates = List<String>.generate(tickerPts.length, (i) => tickerPts[i].date);
    for (int i = 0; i < tickerPts.length; i++) {
      final v = byDate[tickerPts[i].date];
      if (v != null && v > 0) last = v;
      aligned[i] = last;
    }
    return _AlignedBenchmark(rawValues: aligned, dates: dates);
  }
}
