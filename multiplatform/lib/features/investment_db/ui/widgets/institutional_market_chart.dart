import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../services/diagnostics_log.dart';
import '../../../../services/perf_timer.dart';
import '../../../../theme/app_theme.dart';
import '../../data/institutional_chart_math.dart';
import '../../data/institutional_chart_prefs.dart';
import '../../data/market_db.dart';

const bool _kTraceChart =
    kDebugMode || bool.fromEnvironment('DEV_TOOLS', defaultValue: false);

void _chartTrace(String msg, {DiagnosticTag tag = DiagnosticTag.info}) {
  if (!_kTraceChart) return;
  DiagnosticsLog.instance.log('MarketChart', msg, tag: tag);
}

String _fmtWin(double s, double e) =>
    '[${s.toStringAsFixed(1)}..${e.toStringAsFixed(1)}]';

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

/// Pixel-synchronized institutional price canvas supporting:
/// - Sub-pixel continuous (`double`) pan & zoom with zero widget rebuilds
/// - Click-drag flick inertia + native macOS trackpad scroll momentum
/// - Proportional pinch-to-zoom (`pinchStartLen / event.scale`)
/// - Damped Y-axis auto-fit to prevent vertical popping at screen edges
/// - Line, Candlestick, and OHLC bars + Linear / Log10 scale + Volume histogram
/// - Warm-started SMA 50, SMA 200, EMA 20, and Bollinger Bands (20, 2σ)
/// - Benchmark overlay rebased to 0% or 100
/// - Two-point drag measurement ruler
/// - Horizontal 52W High/Low, Cost Basis, and Invalidation reference lines
/// - Hypothesis & FOMC axis event markers
class InstitutionalMarketChart extends StatefulWidget {
  final String ticker;
  final List<OhlcvPoint> fullPoints;
  final int rangeOffset;
  final int? rangeEnd;
  final InstitutionalChartPrefs prefs;
  final String? benchmarkTicker;
  final List<SeriesPoint> benchmarkSeries;
  final double? low52w;
  final double? high52w;
  final double? costBasis;
  final double? invalidationPrice;
  final bool measureMode;
  final bool isZoomed;
  final void Function(int start, int end)? onZoomWindowChanged;
  final VoidCallback? onResetZoom;
  final List<ChartEventMarker> hypothesisMarkers;
  final List<ChartEventMarker> eventMarkers;
  final ValueChanged<String>? onEventMarkerTap;
  final double height;

  const InstitutionalMarketChart({
    super.key,
    required this.ticker,
    required this.fullPoints,
    required this.rangeOffset,
    this.rangeEnd,
    required this.prefs,
    this.benchmarkTicker,
    this.benchmarkSeries = const [],
    this.low52w,
    this.high52w,
    this.costBasis,
    this.invalidationPrice,
    this.measureMode = false,
    this.isZoomed = false,
    this.onZoomWindowChanged,
    this.onResetZoom,
    this.hypothesisMarkers = const [],
    this.eventMarkers = const [],
    this.onEventMarkerTap,
    this.height = 440,
  });

  @override
  State<InstitutionalMarketChart> createState() =>
      _InstitutionalMarketChartState();
}

class _InstitutionalMarketChartState extends State<InstitutionalMarketChart>
    with SingleTickerProviderStateMixin {
  static const double _leftPad = 62.0;
  static const double _rightPad = 16.0;
  static const double _topPad = 14.0;
  static const double _bottomPad = 28.0;
  static const double _minSpanBars = 10.0;

  final _ChartViewport _viewport = _ChartViewport();
  final ValueNotifier<RulerMeasurement?> _rulerNotifier = ValueNotifier(null);
  final ValueNotifier<({Offset pos, int idx})?> _tooltipNotifier =
      ValueNotifier(null);
  final ValueNotifier<int?> _zoomPillBars = ValueNotifier(null);

  // Smooth inertia + damped Y-axis animation ticker (idle when stationary).
  late final Ticker _ticker;
  Duration? _lastTickElapsed;
  double _velocityBarsPerSec = 0.0;

  // Gesture origins.
  double? _panOriginStart;
  double? _panOriginDx;
  double? _pinchStartWindow;
  double? _pinchStartLen;
  double _pinchStartScale = 1.0;
  bool _isPinching = false;
  bool _isGestureActive = false;
  double _lastWidgetWidth = 800.0;

  // Debounced parent / sub-pane sync (zero MarketsScreen rebuilds during
  // active pan/zoom; flushes 180ms after pause or immediately on gesture end).
  static const Duration _parentSyncDebounce = Duration(milliseconds: 180);
  Timer? _parentSyncTimer;
  (int, int)? _pendingParentWindow;
  // Tracks recently emitted windows so delayed parent rebuild echoes can never
  // snap the live camera back to an earlier position when a new scroll starts.
  final List<(int, int)> _emittedParentWindows = [];

  // Debug-only burst & frame timing state for isolating initial stutter.
  int _lastActivityUs = 0;
  int _lastInputUs = 0;
  int _burstEvents = 0;
  int _burstFramesLeft = 0;
  late final TimingsCallback _timingsCb;

  // Cached per-ticker derived arrays (zero recomputation during gestures).
  List<OhlcvPoint>? _cachedPointsRef;
  List<double> _fullValues = const [];
  List<int> _pointEpochDays = const [];
  List<double?>? _fullSma50;
  List<double?>? _fullSma200;
  List<double?>? _fullEma20;
  BollingerBands? _fullBb;
  Map<int, List<ChartEventMarker>> _fullMarkers = const {};
  bool? _cachedShowHyp;
  bool? _cachedShowFomc;
  List<ChartEventMarker>? _cachedHypRef;
  List<ChartEventMarker>? _cachedEvtRef;
  List<SeriesPoint>? _cachedBenchRef;
  String? _cachedBenchTicker;
  _AlignedBenchmark? _alignedBench;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    _timingsCb = _onFrameTimings;
    if (_kTraceChart) {
      SchedulerBinding.instance.addTimingsCallback(_timingsCb);
    }
    _ensureDataCache();
    _syncCameraFromWidget(reason: 'init');
    _updateZoomPill();
  }

  @override
  void dispose() {
    if (_kTraceChart) {
      SchedulerBinding.instance.removeTimingsCallback(_timingsCb);
    }
    _parentSyncTimer?.cancel();
    _ticker.dispose();
    _viewport.dispose();
    _rulerNotifier.dispose();
    _tooltipNotifier.dispose();
    _zoomPillBars.dispose();
    super.dispose();
  }

  void _markBurstInput(String kind, String detail) {
    if (!_kTraceChart) return;
    final now = DateTime.now().microsecondsSinceEpoch;
    final gapMs = _lastInputUs == 0 ? 0.0 : (now - _lastInputUs) / 1000.0;
    final newBurst = _lastInputUs == 0 || gapMs > 180.0;
    _lastInputUs = now;
    _lastActivityUs = now;
    if (newBurst) {
      _burstEvents = 0;
      _burstFramesLeft = 4;
      _viewport.traceBurstPaintsLeft = 4;
      _chartTrace(
        'burst $kind gap=${gapMs.toStringAsFixed(0)}ms $detail view=${_fmtWin(_viewport.viewStart, _viewport.viewEnd)}',
      );
      return;
    }
    _burstEvents++;
    if (_burstEvents <= 4 || gapMs >= 35.0) {
      _chartTrace(
        '$kind #$_burstEvents gap=${gapMs.toStringAsFixed(1)}ms $detail view=${_fmtWin(_viewport.viewStart, _viewport.viewEnd)}',
        tag: gapMs >= 35.0 ? DiagnosticTag.warn : DiagnosticTag.info,
      );
    }
  }

  void _onFrameTimings(List<FrameTiming> timings) {
    if (!_kTraceChart || !mounted) return;
    final now = DateTime.now().microsecondsSinceEpoch;
    if (_lastActivityUs == 0 || now - _lastActivityUs > 600000) return;
    for (final t in timings) {
      final buildMs = t.buildDuration.inMicroseconds / 1000.0;
      final rasterMs = t.rasterDuration.inMicroseconds / 1000.0;
      final totalMs = t.totalSpan.inMicroseconds / 1000.0;
      final isBurst = _burstFramesLeft > 0;
      if (isBurst) _burstFramesLeft--;
      if (isBurst || buildMs >= 5.0 || rasterMs >= 7.0 || totalMs >= 10.0) {
        _chartTrace(
          'frame build=${buildMs.toStringAsFixed(1)}ms raster=${rasterMs.toStringAsFixed(1)}ms total=${totalMs.toStringAsFixed(1)}ms',
          tag: totalMs >= 12.0 ? DiagnosticTag.warn : DiagnosticTag.perf,
        );
      }
    }
  }

  void _stopMotion() {
    _velocityBarsPerSec = 0.0;
    _lastTickElapsed = null;
    if (_ticker.isActive) _ticker.stop();
  }

  void _ensureTickerRunning() {
    if (!_ticker.isActive) {
      _lastTickElapsed = null;
      _ticker.start();
    }
  }

  void _onTick(Duration elapsed) {
    final prev = _lastTickElapsed;
    _lastTickElapsed = elapsed;
    final dt = prev == null
        ? 1.0 / 60.0
        : ((elapsed - prev).inMicroseconds / 1e6).clamp(0.001, 0.05);

    bool needsMore = false;

    // 1. Exponential click-drag flick inertia.
    if (_velocityBarsPerSec.abs() > 0.25) {
      final totalLen = widget.fullPoints.length.toDouble();
      final span = _viewport.span;
      if (span < totalLen - 0.5) {
        final nextStart = (_viewport.viewStart + _velocityBarsPerSec * dt)
            .clamp(0.0, totalLen - span);
        if ((nextStart - _viewport.viewStart).abs() < 1e-4) {
          _velocityBarsPerSec = 0.0;
        } else {
          _applyContinuousWindow(nextStart, nextStart + span);
          _velocityBarsPerSec *= math.exp(-dt * 7.5);
          if (_velocityBarsPerSec.abs() > 0.25) {
            needsMore = true;
          } else {
            _velocityBarsPerSec = 0.0;
            _flushPendingWindow();
          }
        }
      } else {
        _velocityBarsPerSec = 0.0;
      }
    }

    // 2. Damped Y-axis interpolation (prevents vertical popping at edges).
    final tMin = _viewport.targetMinY;
    final tMax = _viewport.targetMaxY;
    if (tMin != null && tMax != null) {
      final cMin = _viewport.dampedMinY ?? tMin;
      final cMax = _viewport.dampedMaxY ?? tMax;
      final span = math.max(1e-6, (tMax - tMin).abs());
      final alpha = (1.0 - math.exp(-dt * 16.0)).clamp(0.0, 1.0);
      final nMin = cMin + (tMin - cMin) * alpha;
      final nMax = cMax + (tMax - cMax) * alpha;
      if ((nMin - tMin).abs() < span * 0.0015 &&
          (nMax - tMax).abs() < span * 0.0015) {
        if (_viewport.dampedMinY != tMin || _viewport.dampedMaxY != tMax) {
          _viewport.dampedMinY = tMin;
          _viewport.dampedMaxY = tMax;
          _viewport.notifyPaintOnly();
        }
      } else {
        _viewport.dampedMinY = nMin;
        _viewport.dampedMaxY = nMax;
        _viewport.notifyPaintOnly();
        needsMore = true;
      }
    }

    if (!needsMore) {
      _lastTickElapsed = null;
      _ticker.stop();
    }
  }

  void _syncCameraFromWidget({String reason = 'sync'}) {
    final prevStart = _viewport.viewStart;
    final prevEnd = _viewport.viewEnd;
    final total = widget.fullPoints.length.toDouble();
    final end = (widget.rangeEnd ?? widget.fullPoints.length)
        .toDouble()
        .clamp(0.0, total);
    final start = widget.rangeOffset.toDouble().clamp(0.0, end);
    _viewport.totalLen = total;
    _viewport.viewStart = start;
    _viewport.viewEnd = end;
    _viewport.resetDampedY();
    _viewport.notifyPaintOnly();
    _chartTrace(
      'syncCamera($reason) ${_fmtWin(prevStart, prevEnd)} -> ${_fmtWin(start, end)}',
      tag: reason == 'externalRange' ? DiagnosticTag.warn : DiagnosticTag.info,
    );
  }

  void _updateZoomPill() {
    final show =
        widget.onResetZoom != null && (widget.isZoomed || _viewport.isZoomed);
    final next = show ? _viewport.visibleBarCount : null;
    if (_zoomPillBars.value != next) _zoomPillBars.value = next;
  }

  void _clearRuler() {
    _viewport.setRuler(null, null);
    if (_rulerNotifier.value != null) _rulerNotifier.value = null;
  }

  void _resetZoom() {
    _chartTrace(
      'resetZoom view=${_fmtWin(_viewport.viewStart, _viewport.viewEnd)}',
    );
    _parentSyncTimer?.cancel();
    _parentSyncTimer = null;
    _pendingParentWindow = null;
    _emittedParentWindows.clear();
    _isGestureActive = false;
    _stopMotion();
    _viewport.totalLen = widget.fullPoints.length.toDouble();
    _viewport.viewStart = 0.0;
    _viewport.viewEnd = _viewport.totalLen;
    _viewport.resetDampedY();
    _viewport.notifyPaintOnly();
    _clearRuler();
    _updateZoomPill();
    widget.onResetZoom?.call();
  }

  void _emitParentWindow(int start, int end, {String via = 'debounce'}) {
    final cb = widget.onZoomWindowChanged;
    if (cb == null) return;
    _chartTrace('emit [$start..$end] via=$via');
    if (_emittedParentWindows.length >= 8) {
      _emittedParentWindows.removeAt(0);
    }
    _emittedParentWindows.add((start, end));
    cb(start, end);
  }

  void _ensureDataCache() {
    final pts = widget.fullPoints;
    if (!identical(_cachedPointsRef, pts)) {
      _cachedPointsRef = pts;
      _fullValues = [for (final p in pts) p.value];
      _pointEpochDays = [for (final p in pts) _isoToEpochDay(p.date) ?? -1];
      _fullSma50 = null;
      _fullSma200 = null;
      _fullEma20 = null;
      _fullBb = null;
      _cachedShowHyp = null;
      _cachedShowFomc = null;
      _cachedHypRef = null;
      _alignedBench = null;
      _cachedBenchRef = null;
    }

    if (widget.prefs.showSma50 && _fullSma50 == null) {
      _fullSma50 = computeSma(_fullValues, 50);
    }
    if (widget.prefs.showSma200 && _fullSma200 == null) {
      _fullSma200 = computeSma(_fullValues, 200);
    }
    if (widget.prefs.showEma20 && _fullEma20 == null) {
      _fullEma20 = computeEma(_fullValues, 20);
    }
    if (widget.prefs.showBollinger && _fullBb == null) {
      _fullBb = computeBollingerBands(_fullValues);
    }

    if (_cachedShowHyp != widget.prefs.showHypothesisMarkers ||
        _cachedShowFomc != widget.prefs.showFomcMarkers ||
        !_markersEqual(_cachedHypRef, widget.hypothesisMarkers) ||
        !_markersEqual(_cachedEvtRef, widget.eventMarkers)) {
      _cachedShowHyp = widget.prefs.showHypothesisMarkers;
      _cachedShowFomc = widget.prefs.showFomcMarkers;
      _cachedHypRef = widget.hypothesisMarkers;
      _cachedEvtRef = widget.eventMarkers;
      _fullMarkers = _buildFullMarkerMap(pts);
    }

    final bt = widget.benchmarkTicker;
    if (bt == null || bt.isEmpty || widget.benchmarkSeries.isEmpty) {
      _alignedBench = null;
      _cachedBenchRef = null;
      _cachedBenchTicker = null;
    } else if (!identical(_cachedBenchRef, widget.benchmarkSeries) ||
        _cachedBenchTicker != bt) {
      _cachedBenchRef = widget.benchmarkSeries;
      _cachedBenchTicker = bt;
      _alignedBench = _AlignedBenchmark.build(pts, widget.benchmarkSeries);
    }
  }

  static bool _markersEqual(
    List<ChartEventMarker>? a,
    List<ChartEventMarker> b,
  ) {
    if (identical(a, b)) return true;
    if (a == null || a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i].date != b[i].date ||
          a[i].label != b[i].label ||
          a[i].color != b[i].color ||
          a[i].isMacro != b[i].isMacro) {
        return false;
      }
    }
    return true;
  }

  static int? _isoToEpochDay(String iso) {
    if (iso.length < 10) return null;
    final y = int.tryParse(iso.substring(0, 4));
    final m = int.tryParse(iso.substring(5, 7));
    final d = int.tryParse(iso.substring(8, 10));
    if (y == null || m == null || d == null) return null;
    return DateTime.utc(y, m, d).millisecondsSinceEpoch ~/ 86400000;
  }

  int? _findNearestBarIndex(int targetDay, int maxGapDays) {
    final days = _pointEpochDays;
    if (days.isEmpty) return null;
    int lo = 0;
    int hi = days.length - 1;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (days[mid] < targetDay) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    final gap = days[lo] - targetDay;
    if (gap >= 0 && gap <= maxGapDays) return lo;
    return null;
  }

  Map<int, List<ChartEventMarker>> _buildFullMarkerMap(List<OhlcvPoint> pts) {
    final map = <int, List<ChartEventMarker>>{};
    if (pts.isEmpty) return map;

    void attach(String isoDate, ChartEventMarker marker, int maxGapDays) {
      final day = _isoToEpochDay(isoDate);
      if (day == null) return;
      final idx = _findNearestBarIndex(day, maxGapDays);
      if (idx != null) {
        map.putIfAbsent(idx, () => []).add(marker);
      }
    }

    if (widget.prefs.showHypothesisMarkers) {
      for (final m in widget.hypothesisMarkers) {
        attach(m.date, m, 3);
      }
    }
    if (widget.prefs.showFomcMarkers) {
      for (final e in kFomcStatementDates.entries) {
        attach(
          e.key,
          ChartEventMarker(
            date: e.key,
            label: e.value,
            detail: 'Scheduled Federal Reserve policy release (${e.key})',
            color: const Color(0xFF58A6FF),
            isMacro: true,
          ),
          2,
        );
      }
    }
    for (final m in widget.eventMarkers) {
      attach(m.date, m, 3);
    }
    return map;
  }

  @override
  void didUpdateWidget(covariant InstitutionalMarketChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    final dataChanged = oldWidget.ticker != widget.ticker ||
        oldWidget.fullPoints != widget.fullPoints;
    final modeChanged = oldWidget.prefs.logScale != widget.prefs.logScale ||
        oldWidget.prefs.priceMode != widget.prefs.priceMode ||
        oldWidget.prefs.rebaseAsPercent != widget.prefs.rebaseAsPercent ||
        oldWidget.benchmarkTicker != widget.benchmarkTicker ||
        oldWidget.benchmarkSeries != widget.benchmarkSeries;
    final propEnd = widget.rangeEnd ?? widget.fullPoints.length;
    final rangePropChanged = oldWidget.rangeOffset != widget.rangeOffset ||
        oldWidget.rangeEnd != widget.rangeEnd;

    _ensureDataCache();

    if (dataChanged) {
      _cachedHypRef = null;
      _cachedEvtRef = null;
      _parentSyncTimer?.cancel();
      _pendingParentWindow = null;
      _emittedParentWindows.clear();
      _isGestureActive = false;
      _stopMotion();
      _pinchStartLen = null;
      _pinchStartWindow = null;
      _pinchStartScale = 1.0;
      _syncCameraFromWidget(reason: 'dataChanged');
      _clearRuler();
      _tooltipNotifier.value = null;
    } else if (rangePropChanged) {
      // Ignore delayed echoes of our own emitted windows (e.g. when a new
      // swipe or trackpad momentum starts right after a flush) so the camera
      // never snaps back to an earlier position.
      final propWindow = (widget.rangeOffset, propEnd);
      final echoIdx = _emittedParentWindows.indexOf(propWindow);
      if (echoIdx >= 0) {
        _chartTrace(
          'didUpdate prop=[${widget.rangeOffset}..$propEnd] action=ECHO idx=$echoIdx view=${_fmtWin(_viewport.viewStart, _viewport.viewEnd)}',
        );
        _emittedParentWindows.removeRange(0, echoIdx + 1);
      } else {
        final curMatches = _viewport.viewStart.round() == widget.rangeOffset &&
            _viewport.viewEnd.round() == propEnd;
        if (!curMatches &&
            !_isGestureActive &&
            _parentSyncTimer?.isActive != true) {
          _chartTrace(
            'didUpdate prop=[${widget.rangeOffset}..$propEnd] action=SYNC view=${_fmtWin(_viewport.viewStart, _viewport.viewEnd)}',
            tag: DiagnosticTag.warn,
          );
          _stopMotion();
          _syncCameraFromWidget(reason: 'externalRange');
          _clearRuler();
        } else {
          _chartTrace(
            'didUpdate prop=[${widget.rangeOffset}..$propEnd] action=SKIP curMatch=$curMatches gesture=$_isGestureActive timer=${_parentSyncTimer?.isActive == true} view=${_fmtWin(_viewport.viewStart, _viewport.viewEnd)}',
          );
        }
      }
    }
    if (modeChanged) {
      _viewport.resetDampedY();
      _viewport.notifyPaintOnly();
    }
    _updateZoomPill();
  }

  /// Updates the continuous camera window with ZERO `setState()` calls.
  void _applyContinuousWindow(
    double newStart,
    double newEnd, {
    bool flushNow = false,
  }) {
    final totalLen = widget.fullPoints.length.toDouble();
    if (totalLen <= 0) return;
    final span = (newEnd - newStart).clamp(math.min(_minSpanBars, totalLen), totalLen);
    final clampedStart = newStart.clamp(0.0, totalLen - span);
    final clampedEnd = clampedStart + span;
    final changed = (clampedStart - _viewport.viewStart).abs() > 1e-4 ||
        (clampedEnd - _viewport.viewEnd).abs() > 1e-4;
    if (!changed && !flushNow) return;

    if (changed) {
      _viewport.setWindow(clampedStart, clampedEnd);
      _clearRuler();
      _updateZoomPill();
      // Keep Y-axis damping alive across smooth pan/zoom ticks.
      _ensureTickerRunning();
    }

    final cb = widget.onZoomWindowChanged;
    if (cb == null) return;

    final intStart = clampedStart.round().clamp(0, widget.fullPoints.length);
    final intEnd = clampedEnd.round().clamp(intStart, widget.fullPoints.length);
    final propEnd = widget.rangeEnd ?? widget.fullPoints.length;
    if (!_viewport.isZoomed &&
        widget.rangeOffset == 0 &&
        propEnd == widget.fullPoints.length &&
        widget.onResetZoom != null) {
      _chartTrace(
        'autoResetZoom view=${_fmtWin(clampedStart, clampedEnd)}',
      );
      _parentSyncTimer?.cancel();
      _parentSyncTimer = null;
      _pendingParentWindow = null;
      _emittedParentWindows.clear();
      widget.onResetZoom!.call();
      return;
    }

    _pendingParentWindow = (intStart, intEnd);
    if (flushNow) {
      _parentSyncTimer?.cancel();
      _parentSyncTimer = null;
      _pendingParentWindow = null;
      _emitParentWindow(intStart, intEnd, via: 'flushNow');
      return;
    }

    // Pure trailing debounce: zero parent rebuilds (or fl_chart sub-pane
    // churn) mid-gesture; flushes once the user pauses or lifts.
    _parentSyncTimer?.cancel();
    _parentSyncTimer = Timer(_parentSyncDebounce, () {
      final pending = _pendingParentWindow;
      _pendingParentWindow = null;
      if (mounted && pending != null) {
        _emitParentWindow(pending.$1, pending.$2, via: 'debounce');
      }
    });
  }

  void _flushPendingWindow() {
    final pending = _pendingParentWindow;
    _parentSyncTimer?.cancel();
    _parentSyncTimer = null;
    _pendingParentWindow = null;
    if (pending != null) {
      _emitParentWindow(pending.$1, pending.$2, via: 'gestureEnd');
    }
  }

  void _zoomAroundCursor({
    required double zoomFactor,
    required double localDx,
    required double widgetWidth,
    double? anchorStart,
    double? anchorLen,
  }) {
    final totalLen = widget.fullPoints.length.toDouble();
    if (widget.onZoomWindowChanged == null || totalLen <= _minSpanBars) return;
    if (zoomFactor <= 0 || !zoomFactor.isFinite) return;
    final start = anchorStart ?? _viewport.viewStart;
    final curLen = anchorLen ?? _viewport.span;
    final newLen = (curLen / zoomFactor).clamp(_minSpanBars, totalLen);
    if ((newLen - curLen).abs() < 1e-4 && anchorLen == null) return;
    final chartW = math.max(1.0, widgetWidth - _leftPad - _rightPad);
    final anchor = ((localDx - _leftPad) / chartW).clamp(0.0, 1.0);
    final newStart = (start + (curLen - newLen) * anchor)
        .clamp(0.0, totalLen - newLen);
    _applyContinuousWindow(newStart, newStart + newLen);
  }

  int? _indexForDx(double dx, double widgetWidth) {
    final n = widget.fullPoints.length;
    if (n <= 0) return null;
    final chartW = math.max(10.0, widgetWidth - _leftPad - _rightPad);
    if (dx < _leftPad || dx > _leftPad + chartW) return null;
    final raw =
        _viewport.viewStart + ((dx - _leftPad) / chartW) * _viewport.span - 0.5;
    return raw.round().clamp(0, n - 1);
  }

  void _updateHover(Offset? pos, double widgetWidth) {
    if (pos == null) {
      _viewport.setHover(null, null);
      if (_tooltipNotifier.value != null) _tooltipNotifier.value = null;
      return;
    }
    final idx = _indexForDx(pos.dx, widgetWidth);
    _viewport.setHover(pos, idx);
    final next = idx == null ? null : (pos: pos, idx: idx);
    final cur = _tooltipNotifier.value;
    if (cur?.idx != next?.idx || cur?.pos != next?.pos) {
      _tooltipNotifier.value = next;
    }
  }

  void _setRuler(int? a, int? b) {
    _viewport.setRuler(a, b);
    if (a != null && b != null) {
      _rulerNotifier.value = measureRulerWindow(widget.fullPoints, a, b);
    } else {
      _rulerNotifier.value = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    _ensureDataCache();
    final n = widget.fullPoints.length;
    if (n < 2) {
      return Container(
        height: 220,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFF161B22),
          border: Border.all(color: const Color(0xFF21262D)),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          'Insufficient price history for institutional chart.',
          style: TextStyle(color: AppColors.textSecondary),
        ),
      );
    }

    final comparing = _alignedBench != null;
    final hasVolume = !comparing &&
        widget.prefs.showVolume &&
        widget.fullPoints.any((p) => p.volume > 0);
    final canPanZoom = widget.onZoomWindowChanged != null && n > _minSpanBars;

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF161B22),
        border: Border.all(color: const Color(0xFF21262D)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ValueListenableBuilder<RulerMeasurement?>(
            valueListenable: _rulerNotifier,
            builder: (_, ruler, _) =>
                ruler == null ? const SizedBox.shrink() : _buildRulerBanner(ruler),
          ),
          SizedBox(
            height: widget.height,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final size = Size(constraints.maxWidth, widget.height);
                _lastWidgetWidth = size.width;
                final chartW = math.max(10.0, size.width - _leftPad - _rightPad);

                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Listener(
                      behavior: HitTestBehavior.translucent,
                      onPointerDown: (_) => _stopMotion(),
                      onPointerSignal: (event) {
                        if (event is PointerScrollEvent && canPanZoom) {
                          final dx = event.scrollDelta.dx;
                          final dy = event.scrollDelta.dy;
                          if (dx.abs() > dy.abs() && _viewport.isZoomed) {
                            // Continuous sub-pixel horizontal scroll preserves
                            // native macOS trackpad momentum 1:1.
                            GestureBinding.instance.pointerSignalResolver
                                .register(
                              event,
                              (_) {
                                _markBurstInput(
                                  'scrollPan',
                                  'dx=${dx.toStringAsFixed(1)} dy=${dy.toStringAsFixed(1)}',
                                );
                                _updateHover(null, size.width);
                                final span = _viewport.span;
                                final shift = (dx / chartW) * span;
                                _applyContinuousWindow(
                                  _viewport.viewStart + shift,
                                  _viewport.viewEnd + shift,
                                );
                              },
                            );
                          } else if (dy.abs() > 0.1) {
                            final zoomIn = dy < 0;
                            final atBoundary =
                                (zoomIn && _viewport.span <= _minSpanBars + 0.01) ||
                                (!zoomIn && !_viewport.isZoomed);
                            if (!atBoundary) {
                              GestureBinding.instance.pointerSignalResolver
                                  .register(
                                event,
                                (_) {
                                  _markBurstInput(
                                    'scrollZoom',
                                    'dx=${dx.toStringAsFixed(1)} dy=${dy.toStringAsFixed(1)}',
                                  );
                                  _updateHover(null, size.width);
                                  final factor = math
                                      .exp(-dy * 0.0028)
                                      .clamp(0.65, 1.55);
                                  _zoomAroundCursor(
                                    zoomFactor: factor,
                                    localDx: event.localPosition.dx,
                                    widgetWidth: size.width,
                                  );
                                },
                              );
                            }
                          }
                        }
                      },
                      onPointerPanZoomStart: (event) {
                        _stopMotion();
                        _isGestureActive = true;
                        _isPinching = false;
                        _pinchStartWindow = null;
                        _pinchStartLen = null;
                        _pinchStartScale = 1.0;
                        _markBurstInput('panZoomStart', 'pos=${event.localPosition.dx.toStringAsFixed(0)}');
                      },
                      onPointerPanZoomUpdate: (event) {
                        if (!canPanZoom) return;
                        if (!_isPinching && (event.scale - 1.0).abs() > 0.02) {
                          _isPinching = true;
                          // Capture anchor at the instant pinch latches so
                          // panning first never snaps back to touch-down origin.
                          _pinchStartWindow = _viewport.viewStart;
                          _pinchStartLen = _viewport.span;
                          _pinchStartScale = event.scale > 0 ? event.scale : 1.0;
                          _chartTrace(
                            'pinchLatch scale=${event.scale.toStringAsFixed(3)} anchor=${_fmtWin(_viewport.viewStart, _viewport.viewEnd)}',
                          );
                        }
                        if (_isPinching) {
                          _markBurstInput(
                            'pinch',
                            'scale=${event.scale.toStringAsFixed(3)} pdx=${event.panDelta.dx.toStringAsFixed(1)}',
                          );
                          _updateHover(null, size.width);
                          final relScale = event.scale / _pinchStartScale;
                          _zoomAroundCursor(
                            zoomFactor: relScale,
                            localDx: event.localPosition.dx,
                            widgetWidth: size.width,
                            anchorStart: _pinchStartWindow,
                            anchorLen: _pinchStartLen,
                          );
                        } else if (event.panDelta.dx.abs() > 0.05 &&
                            _viewport.isZoomed) {
                          _markBurstInput(
                            'pzPan',
                            'pdx=${event.panDelta.dx.toStringAsFixed(1)} pdy=${event.panDelta.dy.toStringAsFixed(1)} sc=${event.scale.toStringAsFixed(3)}',
                          );
                          _updateHover(null, size.width);
                          final shift =
                              (-event.panDelta.dx / chartW) * _viewport.span;
                          _applyContinuousWindow(
                            _viewport.viewStart + shift,
                            _viewport.viewEnd + shift,
                          );
                        }
                      },
                      onPointerPanZoomEnd: (_) {
                        _chartTrace(
                          'panZoomEnd view=${_fmtWin(_viewport.viewStart, _viewport.viewEnd)}',
                        );
                        _isGestureActive = false;
                        _isPinching = false;
                        _pinchStartWindow = null;
                        _pinchStartLen = null;
                        _pinchStartScale = 1.0;
                        // Keep the 180ms trailing debounce armed instead of
                        // flushing immediately: on macOS, trackpad momentum
                        // events keep arriving after fingers lift.
                      },
                      child: MouseRegion(
                        cursor: widget.measureMode
                            ? SystemMouseCursors.cell
                            : (canPanZoom
                                  ? SystemMouseCursors.grab
                                  : SystemMouseCursors.precise),
                        onHover: (e) => _updateHover(e.localPosition, size.width),
                        onExit: (_) => _updateHover(null, size.width),
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onDoubleTap: widget.onResetZoom == null
                              ? null
                              : () {
                                  if (_viewport.isZoomed || widget.isZoomed) {
                                    _resetZoom();
                                  }
                                },
                          onTapDown: widget.measureMode
                              ? (d) {
                                  final idx = _indexForDx(
                                    d.localPosition.dx,
                                    size.width,
                                  );
                                  if (idx == null) return;
                                  if (_viewport.rulerA == null ||
                                      _viewport.rulerB != null) {
                                    _setRuler(idx, null);
                                  } else {
                                    _setRuler(_viewport.rulerA, idx);
                                  }
                                }
                              : null,
                          onTapUp: (!widget.measureMode &&
                                  widget.onEventMarkerTap != null)
                              ? (d) {
                                  final idx = _indexForDx(
                                    d.localPosition.dx,
                                    size.width,
                                  );
                                  if (idx == null) return;
                                  for (final delta in const [0, -1, 1]) {
                                    final probe = idx + delta;
                                    final ms = _fullMarkers[probe];
                                    if (ms != null &&
                                        ms.isNotEmpty &&
                                        probe >= 0 &&
                                        probe < widget.fullPoints.length) {
                                      widget.onEventMarkerTap!(
                                        widget.fullPoints[probe].date,
                                      );
                                      return;
                                    }
                                  }
                                }
                              : null,
                          onPanStart: (widget.measureMode || canPanZoom)
                              ? (d) {
                                  _stopMotion();
                                  _isGestureActive = true;
                                  if (widget.measureMode) {
                                    final idx = _indexForDx(
                                      d.localPosition.dx,
                                      size.width,
                                    );
                                    if (idx == null) return;
                                    _setRuler(idx, idx);
                                    _updateHover(d.localPosition, size.width);
                                  } else if (_viewport.isZoomed) {
                                    _panOriginStart = _viewport.viewStart;
                                    _panOriginDx = d.localPosition.dx;
                                    _markBurstInput('dragStart', 'dx=${d.localPosition.dx.toStringAsFixed(0)}');
                                  }
                                }
                              : null,
                          onPanUpdate: (d) {
                            if (widget.measureMode) {
                              final idx = _indexForDx(
                                d.localPosition.dx,
                                size.width,
                              );
                              if (_viewport.rulerA != null && idx != null) {
                                _setRuler(_viewport.rulerA, idx);
                              }
                              _updateHover(d.localPosition, size.width);
                            } else if (canPanZoom &&
                                _panOriginStart != null &&
                                _panOriginDx != null) {
                              final span = _viewport.span;
                              final dx = d.localPosition.dx - _panOriginDx!;
                              final newStart =
                                  _panOriginStart! - (dx / chartW) * span;
                              _markBurstInput('dragPan', 'dx=${dx.toStringAsFixed(1)}');
                              _updateHover(null, size.width);
                              _applyContinuousWindow(newStart, newStart + span);
                            } else {
                              _updateHover(d.localPosition, size.width);
                            }
                          },
                          onPanCancel: () {
                            _isGestureActive = false;
                            _panOriginStart = null;
                            _panOriginDx = null;
                            _flushPendingWindow();
                          },
                          onPanEnd: (d) {
                            _isGestureActive = false;
                            final wasPanning = _panOriginStart != null;
                            _panOriginStart = null;
                            _panOriginDx = null;
                            if (wasPanning &&
                                !widget.measureMode &&
                                _viewport.isZoomed) {
                              final vPx = d.velocity.pixelsPerSecond.dx;
                              final vBars = -(vPx / chartW) * _viewport.span;
                              if (vBars.abs() > 1.5) {
                                _velocityBarsPerSec = vBars.clamp(-4000, 4000);
                                _ensureTickerRunning();
                              } else {
                                _flushPendingWindow();
                              }
                            } else {
                              _flushPendingWindow();
                            }
                            if (!widget.measureMode) {
                              _updateHover(null, size.width);
                            }
                          },
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Positioned.fill(
                                child: Semantics(
                                  container: true,
                                  image: true,
                                  label: _chartSemanticsLabel(),
                                  child: RepaintBoundary(
                                    child: CustomPaint(
                                    painter: _InstitutionalChartPainter(
                                      viewport: _viewport,
                                      points: widget.fullPoints,
                                      priceMode: widget.prefs.priceMode,
                                      logScale:
                                          !comparing && widget.prefs.logScale,
                                      hasVolume: hasVolume,
                                      alignedBench: _alignedBench,
                                      rebaseAsPercent:
                                          widget.prefs.rebaseAsPercent,
                                      sma50: widget.prefs.showSma50
                                          ? _fullSma50
                                          : null,
                                      sma200: widget.prefs.showSma200
                                          ? _fullSma200
                                          : null,
                                      ema20: widget.prefs.showEma20
                                          ? _fullEma20
                                          : null,
                                      bb: widget.prefs.showBollinger
                                          ? _fullBb
                                          : null,
                                      low52w: !comparing &&
                                              widget.prefs.show52WeekLines
                                          ? widget.low52w
                                          : null,
                                      high52w: !comparing &&
                                              widget.prefs.show52WeekLines
                                          ? widget.high52w
                                          : null,
                                      costBasis:
                                          comparing ? null : widget.costBasis,
                                      invalidationPrice: comparing
                                          ? null
                                          : widget.invalidationPrice,
                                      markers: _fullMarkers,
                                    ),
                                  ),
                                ),
                              ),
                              ),
                              Positioned.fill(
                                child: IgnorePointer(
                                  child: ValueListenableBuilder<
                                    ({Offset pos, int idx})?
                                  >(
                                    valueListenable: _tooltipNotifier,
                                    builder: (_, hover, _) {
                                      if (hover == null) {
                                        return const SizedBox.shrink();
                                      }
                                      return Stack(
                                        clipBehavior: Clip.none,
                                        children: [
                                          _buildTooltip(
                                            size: size,
                                            anchor: hover.pos,
                                            idx: hover.idx,
                                          ),
                                        ],
                                      );
                                    },
                                  ),
                                ),
                              ),
                              if (comparing)
                                Positioned(
                                  top: 8,
                                  left: _leftPad + 8,
                                  child: IgnorePointer(
                                    child: ListenableBuilder(
                                      listenable: _viewport,
                                      builder: (_, _) {
                                        final baseIdx = _viewport.viewStart
                                            .round()
                                            .clamp(0, n - 1);
                                        final baseDate =
                                            widget.fullPoints[baseIdx].date;
                                        return Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.black54,
                                            borderRadius:
                                                BorderRadius.circular(5),
                                            border: Border.all(
                                              color: const Color(0xFF30363D),
                                            ),
                                          ),
                                          child: Text(
                                            '${widget.ticker} vs ${widget.benchmarkTicker} • Rebased to '
                                            '${widget.prefs.rebaseAsPercent ? '0%' : '100'} ($baseDate)',
                                            style: const TextStyle(
                                              fontSize: 10.5,
                                              color: Colors.white70,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    // Sibling outside GestureDetector so clicks respond instantly
                    // without waiting on the double-tap gesture arena timer.
                    Positioned(
                      top: 8,
                      right: _rightPad + 4,
                      child: RepaintBoundary(
                        child: ValueListenableBuilder<int?>(
                          valueListenable: _zoomPillBars,
                          builder: (_, barCount, _) {
                            if (barCount == null || widget.onResetZoom == null) {
                              return const SizedBox.shrink();
                            }
                            return Material(
                              color: Colors.black54,
                              borderRadius: BorderRadius.circular(5),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(5),
                                onTap: _resetZoom,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(
                                      color: const Color(0xFF30363D),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.zoom_out_map,
                                        size: 13,
                                        color: Color(0xFF56D4DD),
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        '$barCount bars · Reset',
                                        style: const TextStyle(
                                          fontSize: 10.5,
                                          color: Color(0xFF56D4DD),
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRulerBanner(RulerMeasurement m) {
    final pos = m.returnPct >= 0;
    final color = pos ? AppColors.positive : AppColors.negative;
    final sign = pos ? '+' : '';
    final dSign = m.dollarChange >= 0 ? '+' : '';
    final cagrStr = m.annualizedCagrPct == null
        ? '—'
        : '${m.annualizedCagrPct! >= 0 ? '+' : ''}${m.annualizedCagrPct!.toStringAsFixed(1)}%/yr';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: const BoxDecoration(
        color: Color(0xFF0D1117),
        border: Border(bottom: BorderSide(color: Color(0xFF21262D))),
        borderRadius: BorderRadius.vertical(top: Radius.circular(9)),
      ),
      child: Row(
        children: [
          Icon(Icons.straighten, size: 14, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Wrap(
              spacing: 14,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '${m.startDate} → ${m.endDate}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                Text(
                  '$sign${m.returnPct.toStringAsFixed(2)}% ($dSign\$${m.dollarChange.toStringAsFixed(2)})',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
                Text(
                  '${m.tradingDays} trading d · ${m.calendarDays} cal d',
                  style: const TextStyle(fontSize: 11, color: Colors.white70),
                ),
                Text(
                  'CAGR: $cagrStr',
                  style: const TextStyle(fontSize: 11, color: Colors.white70),
                ),
                Text(
                  'Max DD: ${m.maxDrawdownPct.toStringAsFixed(2)}%',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.negative,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: _clearRuler,
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            child: const Text('Clear', style: TextStyle(fontSize: 11)),
          ),
        ],
      ),
    );
  }

  String _chartSemanticsLabel() {
    if (widget.fullPoints.isEmpty) {
      return '${widget.ticker} price chart: no data';
    }
    final startIdx = _viewport.viewStart.round().clamp(0, widget.fullPoints.length - 1);
    final endIdx = (_viewport.viewEnd.round() - 1).clamp(startIdx, widget.fullPoints.length - 1);
    final slice = widget.fullPoints.sublist(startIdx, endIdx + 1);
    final firstDate = slice.first.date;
    final lastPt = slice.last;
    double low = slice.first.low;
    double high = slice.first.high;
    for (final pt in slice) {
      if (pt.low < low) low = pt.low;
      if (pt.high > high) high = pt.high;
    }
    return '${widget.ticker} ${widget.prefs.priceMode.label} chart, '
        '$firstDate to ${lastPt.date} (${slice.length} bars), '
        'latest close ${lastPt.close.toStringAsFixed(2)}, '
        'low ${low.toStringAsFixed(2)}, high ${high.toStringAsFixed(2)}'
        '${widget.benchmarkTicker != null ? ', benchmark ${widget.benchmarkTicker}' : ''}';
  }

  Widget _buildTooltip({
    required Size size,
    required Offset anchor,
    required int idx,
  }) {
    final pts = widget.fullPoints;
    final p = pts[idx];
    final baseIdx = _viewport.viewStart.round().clamp(0, pts.length - 1);
    final basePrice = pts[baseIdx].value;
    final pctFromStart =
        basePrice > 0 ? ((p.value / basePrice) - 1.0) * 100.0 : 0.0;
    const tooltipW = 224.0;
    final placeLeft = anchor.dx > (_lastWidgetWidth - tooltipW - 24);
    final left = placeLeft
        ? math.max(8.0, anchor.dx - tooltipW - 14)
        : math.min(size.width - tooltipW - 8, anchor.dx + 14);
    final top = anchor.dy.clamp(8.0, math.max(8.0, size.height - 170.0));

    Widget row(String k, String v, {Color color = Colors.white}) {
      return Padding(
        padding: const EdgeInsets.only(top: 1.5),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(k, style: const TextStyle(fontSize: 10.5, color: Colors.white60)),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                v,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      );
    }

    String fmtVol(double vol) {
      if (vol >= 1e9) return '${(vol / 1e9).toStringAsFixed(2)}B';
      if (vol >= 1e6) return '${(vol / 1e6).toStringAsFixed(2)}M';
      if (vol >= 1e3) return '${(vol / 1e3).toStringAsFixed(1)}K';
      return vol.toStringAsFixed(0);
    }

    final ab = _alignedBench;
    double? tReb;
    double? bReb;
    if (ab != null) {
      final bBase = ab.rawValues[baseIdx];
      final bVal = ab.rawValues[idx];
      if (basePrice > 0 && bBase != null && bBase > 0) {
        tReb = widget.prefs.rebaseAsPercent
            ? ((p.value / basePrice) - 1.0) * 100.0
            : (p.value / basePrice) * 100.0;
        if (bVal != null && bVal > 0) {
          bReb = widget.prefs.rebaseAsPercent
              ? ((bVal / bBase) - 1.0) * 100.0
              : (bVal / bBase) * 100.0;
        }
      }
    }
    final markers = _fullMarkers[idx];

    return Positioned(
      left: left,
      top: top.toDouble(),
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
                color: Colors.black54,
                blurRadius: 10,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                p.date,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
              if (tReb != null) ...[
                row(
                  widget.ticker,
                  widget.prefs.rebaseAsPercent
                      ? '${tReb >= 0 ? '+' : ''}${tReb.toStringAsFixed(2)}%'
                      : tReb.toStringAsFixed(2),
                  color: AppColors.accent,
                ),
                if (bReb != null) ...[
                  row(
                    widget.benchmarkTicker ?? 'Bench',
                    widget.prefs.rebaseAsPercent
                        ? '${bReb >= 0 ? '+' : ''}${bReb.toStringAsFixed(2)}%'
                        : bReb.toStringAsFixed(2),
                    color: AppColors.warning,
                  ),
                  row(
                    'Spread',
                    '${(tReb - bReb) >= 0 ? '+' : ''}${(tReb - bReb).toStringAsFixed(2)}${widget.prefs.rebaseAsPercent ? '%' : ''}',
                    color: (tReb - bReb) >= 0
                        ? AppColors.positive
                        : AppColors.negative,
                  ),
                ],
                row('Raw Close', '\$${p.value.toStringAsFixed(2)}'),
              ] else ...[
                row('O / H', '\$${p.open.toStringAsFixed(2)} / \$${p.high.toStringAsFixed(2)}'),
                row('L / C', '\$${p.low.toStringAsFixed(2)} / \$${p.close.toStringAsFixed(2)}'),
                row(
                  'Range %',
                  '${pctFromStart >= 0 ? '+' : ''}${pctFromStart.toStringAsFixed(2)}%',
                  color: pctFromStart >= 0
                      ? AppColors.positive
                      : AppColors.negative,
                ),
                if (p.volume > 0) row('Volume', fmtVol(p.volume)),
                if (widget.prefs.showSma50 &&
                    _fullSma50 != null &&
                    _fullSma50![idx] != null)
                  row('SMA 50', '\$${_fullSma50![idx]!.toStringAsFixed(2)}',
                      color: const Color(0xFF38BDF8)),
                if (widget.prefs.showSma200 &&
                    _fullSma200 != null &&
                    _fullSma200![idx] != null)
                  row('SMA 200', '\$${_fullSma200![idx]!.toStringAsFixed(2)}',
                      color: const Color(0xFFFBBF24)),
                if (widget.prefs.showEma20 &&
                    _fullEma20 != null &&
                    _fullEma20![idx] != null)
                  row('EMA 20', '\$${_fullEma20![idx]!.toStringAsFixed(2)}',
                      color: const Color(0xFFA855F7)),
                if (widget.prefs.showBollinger &&
                    _fullBb != null &&
                    _fullBb!.upper[idx] != null &&
                    _fullBb!.lower[idx] != null)
                  row(
                    'BB (20,2)',
                    '${_fullBb!.lower[idx]!.toStringAsFixed(1)} – ${_fullBb!.upper[idx]!.toStringAsFixed(1)}',
                    color: Colors.white70,
                  ),
              ],
              if (markers != null && markers.isNotEmpty) ...[
                const Divider(height: 8, color: Color(0xFF30363D)),
                for (final m in markers.take(2))
                  Padding(
                    padding: const EdgeInsets.only(top: 1.5),
                    child: Text(
                      '◆ ${m.label}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: m.color,
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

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
