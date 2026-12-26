import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../theme/app_theme.dart';
import '../../data/institutional_chart_math.dart';
import '../../data/institutional_chart_prefs.dart';
import '../../data/market_db.dart';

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

/// Pixel-synchronized institutional price canvas supporting:
/// - Line, Candlestick, and OHLC bars
/// - Linear / Log10 Y-axis scaling
/// - Bottom-anchored up/down Volume histogram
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
    this.height = 440,
  });

  @override
  State<InstitutionalMarketChart> createState() =>
      _InstitutionalMarketChartState();
}

class _InstitutionalMarketChartState extends State<InstitutionalMarketChart> {
  static const double _leftPad = 62.0;
  static const double _rightPad = 16.0;
  static const double _topPad = 14.0;
  static const double _bottomPad = 28.0;

  Offset? _hoverPos;
  int? _rulerA;
  int? _rulerB;
  int? _panOriginStart;
  double? _panOriginDx;

  // Local high-frequency window state so macOS 120Hz trackpad gestures only
  // repaint this chart inside its RepaintBoundary; parent/sub-panes receive
  // leading + throttled (80ms) + gesture-end sync updates.
  late int _localStart;
  late int _localEnd;
  double _scrollPanRemainder = 0.0;
  int? _pinchStartLen;
  int? _pinchStartWindow;
  Timer? _parentSyncTimer;
  (int, int)? _pendingParentWindow;

  // Cached per-ticker derived arrays (never recomputed on hover/pan/zoom).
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

  // Cached slice & benchmark comparison for the active window.
  int _cachedSliceStart = -1;
  int _cachedSliceEnd = -1;
  List<OhlcvPoint> _visiblePointsCache = const [];
  List<SeriesPoint>? _cachedBenchRef;
  String? _cachedBenchTicker;
  bool? _cachedRebasePct;
  RebasedComparison? _cachedRebased;

  @override
  void initState() {
    super.initState();
    _syncLocalFromWidget();
    _ensureDataCache();
  }

  @override
  void dispose() {
    _parentSyncTimer?.cancel();
    super.dispose();
  }

  void _syncLocalFromWidget() {
    final len = widget.fullPoints.length;
    _localEnd = (widget.rangeEnd ?? len).clamp(0, len);
    _localStart = widget.rangeOffset.clamp(0, _localEnd);
  }

  int get _effectiveEnd => _localEnd.clamp(0, widget.fullPoints.length);

  int get _effectiveStart => _localStart.clamp(0, _effectiveEnd);

  List<OhlcvPoint> get _visiblePoints {
    final s = _effectiveStart;
    final e = _effectiveEnd;
    if (_cachedSliceStart != s || _cachedSliceEnd != e) {
      _cachedSliceStart = s;
      _cachedSliceEnd = e;
      _visiblePointsCache = widget.fullPoints.isEmpty
          ? const []
          : widget.fullPoints.sublist(s, e);
      _cachedRebased = null;
    }
    return _visiblePointsCache;
  }

  void _ensureDataCache() {
    final pts = widget.fullPoints;
    if (!identical(_cachedPointsRef, pts)) {
      _cachedPointsRef = pts;
      _fullValues = [for (final p in pts) p.value];
      _pointEpochDays = [
        for (final p in pts) _isoToEpochDay(p.date) ?? -1,
      ];
      _fullSma50 = null;
      _fullSma200 = null;
      _fullEma20 = null;
      _fullBb = null;
      _cachedSliceStart = -1;
      _cachedSliceEnd = -1;
      _cachedRebased = null;
      _cachedShowHyp = null;
      _cachedShowFomc = null;
      _cachedHypRef = null;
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
        !identical(_cachedHypRef, widget.hypothesisMarkers)) {
      _cachedShowHyp = widget.prefs.showHypothesisMarkers;
      _cachedShowFomc = widget.prefs.showFomcMarkers;
      _cachedHypRef = widget.hypothesisMarkers;
      _fullMarkers = _buildFullMarkerMap(pts);
    }
  }

  RebasedComparison? _getRebased(List<OhlcvPoint> pts) {
    final bt = widget.benchmarkTicker;
    if (bt == null || bt.isEmpty || widget.benchmarkSeries.isEmpty) {
      _cachedRebased = null;
      _cachedBenchRef = null;
      _cachedBenchTicker = null;
      _cachedRebasePct = null;
      return null;
    }
    if (_cachedRebased != null &&
        identical(_cachedBenchRef, widget.benchmarkSeries) &&
        _cachedBenchTicker == bt &&
        _cachedRebasePct == widget.prefs.rebaseAsPercent) {
      return _cachedRebased;
    }
    _cachedBenchRef = widget.benchmarkSeries;
    _cachedBenchTicker = bt;
    _cachedRebasePct = widget.prefs.rebaseAsPercent;
    _cachedRebased = alignAndRebase(
      pts,
      widget.benchmarkSeries,
      asPercent: widget.prefs.rebaseAsPercent,
    );
    return _cachedRebased;
  }

  static int? _isoToEpochDay(String iso) {
    if (iso.length < 10) return null;
    final y = int.tryParse(iso.substring(0, 4));
    final m = int.tryParse(iso.substring(5, 7));
    final d = int.tryParse(iso.substring(8, 10));
    if (y == null || m == null || d == null) return null;
    return DateTime.utc(y, m, d).millisecondsSinceEpoch ~/ 86400000;
  }

  /// Binary-searches [_pointEpochDays] for the first bar within `[0, maxGapDays]`.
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
    return map;
  }

  @override
  void didUpdateWidget(covariant InstitutionalMarketChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    final dataChanged = oldWidget.ticker != widget.ticker ||
        oldWidget.fullPoints != widget.fullPoints;
    final rangePropChanged = oldWidget.rangeOffset != widget.rangeOffset ||
        oldWidget.rangeEnd != widget.rangeEnd;

    if (dataChanged) {
      _parentSyncTimer?.cancel();
      _pendingParentWindow = null;
      _scrollPanRemainder = 0.0;
      _pinchStartLen = null;
      _pinchStartWindow = null;
      _syncLocalFromWidget();
      _rulerA = null;
      _rulerB = null;
    } else if (rangePropChanged &&
        (_localStart != widget.rangeOffset ||
            _localEnd != (widget.rangeEnd ?? widget.fullPoints.length))) {
      // Only adopt parent range when it wasn't just echoed from our own flush.
      final pending = _pendingParentWindow;
      final matchesPending = pending != null &&
          pending.$1 == widget.rangeOffset &&
          pending.$2 == (widget.rangeEnd ?? widget.fullPoints.length);
      if (!matchesPending && _parentSyncTimer?.isActive != true) {
        _syncLocalFromWidget();
        _rulerA = null;
        _rulerB = null;
      }
    }
    _ensureDataCache();
  }

  void _setLocalWindow(int newStart, int newEnd, {bool flushNow = false}) {
    final totalLen = widget.fullPoints.length;
    final clampedEnd = newEnd.clamp(0, totalLen);
    final clampedStart = newStart.clamp(0, clampedEnd);
    final changed = clampedStart != _localStart || clampedEnd != _localEnd;
    if (!changed && !flushNow) return;

    if (changed) {
      setState(() {
        _localStart = clampedStart;
        _localEnd = clampedEnd;
        _rulerA = null;
        _rulerB = null;
      });
    }

    final cb = widget.onZoomWindowChanged;
    if (cb == null) return;
    if (clampedEnd - clampedStart >= totalLen && widget.onResetZoom != null) {
      _parentSyncTimer?.cancel();
      _pendingParentWindow = null;
      widget.onResetZoom!.call();
      return;
    }

    _pendingParentWindow = (clampedStart, clampedEnd);
    if (flushNow) {
      _parentSyncTimer?.cancel();
      _parentSyncTimer = null;
      _pendingParentWindow = null;
      cb(clampedStart, clampedEnd);
      return;
    }

    // Leading-edge + 80ms trailing throttle for silky 120Hz trackpad gestures.
    if (_parentSyncTimer == null || !_parentSyncTimer!.isActive) {
      _pendingParentWindow = null;
      cb(clampedStart, clampedEnd);
      _parentSyncTimer = Timer(const Duration(milliseconds: 80), () {
        final pending = _pendingParentWindow;
        _pendingParentWindow = null;
        if (mounted && pending != null) {
          widget.onZoomWindowChanged?.call(pending.$1, pending.$2);
        }
      });
    }
  }

  void _flushPendingWindow() {
    final pending = _pendingParentWindow;
    _parentSyncTimer?.cancel();
    _parentSyncTimer = null;
    _pendingParentWindow = null;
    if (pending != null) {
      widget.onZoomWindowChanged?.call(pending.$1, pending.$2);
    }
  }

  void _applyZoomFactor({
    required double zoomFactor,
    required double localDx,
    required double widgetWidth,
    int? anchorStart,
    int? anchorLen,
  }) {
    final totalLen = widget.fullPoints.length;
    if (widget.onZoomWindowChanged == null || totalLen <= 10) return;
    final start = anchorStart ?? _effectiveStart;
    final curLen = anchorLen ?? (_effectiveEnd - start);
    if (zoomFactor <= 0 || !zoomFactor.isFinite) return;
    final newLen = (curLen / zoomFactor).round().clamp(10, totalLen);
    if (newLen == curLen && anchorLen == null) return;
    final chartW = math.max(1.0, widgetWidth - _leftPad - _rightPad);
    final anchor = ((localDx - _leftPad) / chartW).clamp(0.0, 1.0);
    final diff = curLen - newLen;
    final newStart = (start + (diff * anchor).round()).clamp(0, totalLen - newLen);
    _setLocalWindow(newStart, newStart + newLen);
  }

  void _applyPanByFloatBars(double deltaBars) {
    final totalLen = widget.fullPoints.length;
    if (widget.onZoomWindowChanged == null) return;
    final start = _effectiveStart;
    final curLen = _effectiveEnd - start;
    if (curLen >= totalLen) {
      _scrollPanRemainder = 0.0;
      return;
    }
    _scrollPanRemainder += deltaBars;
    final shift = _scrollPanRemainder.truncate();
    if (shift == 0) return;
    _scrollPanRemainder -= shift;
    final newStart = (start + shift).clamp(0, totalLen - curLen);
    if (newStart == start) {
      _scrollPanRemainder = 0.0;
      return;
    }
    _setLocalWindow(newStart, newStart + curLen);
  }

  int? _indexForDx(double dx, Size size, int count) {
    if (count <= 0) return null;
    final chartW = math.max(10.0, size.width - _leftPad - _rightPad);
    if (dx < _leftPad || dx > _leftPad + chartW) return null;
    if (count == 1) return 0;
    return (((dx - _leftPad) / chartW) * (count - 1)).round().clamp(
      0,
      count - 1,
    );
  }

  @override
  Widget build(BuildContext context) {
    _ensureDataCache();
    final pts = _visiblePoints;
    if (pts.length < 2) {
      return Container(
        height: 220,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFF161B22),
          border: Border.all(color: const Color(0xFF21262D)),
          borderRadius: BorderRadius.circular(10),
        ),
        child: const Text(
          'Insufficient price history for institutional chart.',
          style: TextStyle(color: Colors.white54),
        ),
      );
    }

    final startIdx = _effectiveStart;
    final endIdx = _effectiveEnd;
    List<double?> sliceIndicator(List<double?> full) =>
        full.sublist(startIdx, endIdx);

    final rebased = _getRebased(pts);
    final comparing = rebased != null;

    final sma50 = (!comparing && _fullSma50 != null && widget.prefs.showSma50)
        ? sliceIndicator(_fullSma50!)
        : null;
    final sma200 = (!comparing && _fullSma200 != null && widget.prefs.showSma200)
        ? sliceIndicator(_fullSma200!)
        : null;
    final ema20 = (!comparing && _fullEma20 != null && widget.prefs.showEma20)
        ? sliceIndicator(_fullEma20!)
        : null;
    final bb = (!comparing && _fullBb != null && widget.prefs.showBollinger)
        ? _fullBb
        : null;
    final bbUpper = bb == null ? null : sliceIndicator(bb.upper);
    final bbMid = bb == null ? null : sliceIndicator(bb.middle);
    final bbLower = bb == null ? null : sliceIndicator(bb.lower);

    final hasVolume = !comparing &&
        widget.prefs.showVolume &&
        pts.any((p) => p.volume > 0);
    final allPositive = pts.every((p) => p.low > 0 && p.value > 0);
    final effectiveLog = !comparing && widget.prefs.logScale && allPositive;
    final markerMap = <int, List<ChartEventMarker>>{
      for (final e in _fullMarkers.entries)
        if (e.key >= startIdx && e.key < endIdx) e.key - startIdx: e.value,
    };
    final localIsZoomed =
        widget.isZoomed || (endIdx - startIdx) < widget.fullPoints.length;

    final ruler = (_rulerA != null && _rulerB != null)
        ? measureRulerWindow(pts, _rulerA!, _rulerB!)
        : null;

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF161B22),
        border: Border.all(color: const Color(0xFF21262D)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (ruler != null) _buildRulerBanner(ruler),
          SizedBox(
            height: widget.height,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final size = Size(constraints.maxWidth, widget.height);
                final hoverIdx = _hoverPos == null
                    ? null
                    : _indexForDx(_hoverPos!.dx, size, pts.length);

                final canPanDrag = !widget.measureMode &&
                    widget.onZoomWindowChanged != null &&
                    (_effectiveEnd - _effectiveStart) < widget.fullPoints.length;

                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Listener(
                      behavior: HitTestBehavior.translucent,
                      onPointerSignal: (event) {
                        if (event is PointerScrollEvent &&
                            widget.onZoomWindowChanged != null &&
                            widget.fullPoints.length > 10) {
                          final dx = event.scrollDelta.dx;
                          final dy = event.scrollDelta.dy;
                          final curLen = _effectiveEnd - _effectiveStart;
                          if (dx.abs() > dy.abs() &&
                              curLen < widget.fullPoints.length) {
                            GestureBinding.instance.pointerSignalResolver
                                .register(
                              event,
                              (_) {
                                final barsPerPx = curLen /
                                    math.max(
                                      10.0,
                                      size.width - _leftPad - _rightPad,
                                    );
                                _applyPanByFloatBars(dx * barsPerPx);
                              },
                            );
                          } else if (dy.abs() > 0.1) {
                            final zoomIn = dy < 0;
                            final atBoundary = (zoomIn && curLen <= 10) ||
                                (!zoomIn && curLen >= widget.fullPoints.length);
                            if (!atBoundary) {
                              GestureBinding.instance.pointerSignalResolver
                                  .register(
                                event,
                                (_) {
                                  // Continuous proportional zoom works cleanly
                                  // for both tiny macOS trackpad deltas and
                                  // discrete ±120 mouse-wheel notches.
                                  final factor = math
                                      .exp(-dy * 0.0028)
                                      .clamp(0.65, 1.55);
                                  _applyZoomFactor(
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
                        _pinchStartWindow = _effectiveStart;
                        _pinchStartLen = _effectiveEnd - _effectiveStart;
                        _scrollPanRemainder = 0.0;
                      },
                      onPointerPanZoomUpdate: (event) {
                        if (widget.onZoomWindowChanged == null ||
                            widget.fullPoints.length <= 10) {
                          return;
                        }
                        if ((event.scale - 1.0).abs() > 0.015) {
                          _applyZoomFactor(
                            zoomFactor: event.scale,
                            localDx: event.localPosition.dx,
                            widgetWidth: size.width,
                            anchorStart: _pinchStartWindow,
                            anchorLen: _pinchStartLen,
                          );
                        } else if (event.panDelta.dx.abs() > 0.1 &&
                            (_effectiveEnd - _effectiveStart) <
                                widget.fullPoints.length) {
                          final barsPerPx = (_effectiveEnd - _effectiveStart) /
                              math.max(10.0, size.width - _leftPad - _rightPad);
                          _applyPanByFloatBars(-event.panDelta.dx * barsPerPx);
                        }
                      },
                      onPointerPanZoomEnd: (_) {
                        _pinchStartWindow = null;
                        _pinchStartLen = null;
                        _scrollPanRemainder = 0.0;
                        _flushPendingWindow();
                      },
                  child: MouseRegion(
                    cursor: widget.measureMode
                        ? SystemMouseCursors.cell
                        : (canPanDrag
                              ? SystemMouseCursors.grab
                              : SystemMouseCursors.precise),
                    onHover: (e) => setState(() => _hoverPos = e.localPosition),
                    onExit: (_) => setState(() => _hoverPos = null),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onDoubleTap: (widget.isZoomed && widget.onResetZoom != null)
                          ? widget.onResetZoom
                          : null,
                      onTapDown: widget.measureMode
                          ? (d) {
                              final idx = _indexForDx(
                                d.localPosition.dx,
                                size,
                                pts.length,
                              );
                              if (idx == null) return;
                              setState(() {
                                if (_rulerA == null || _rulerB != null) {
                                  _rulerA = idx;
                                  _rulerB = null;
                                } else {
                                  _rulerB = idx;
                                }
                              });
                            }
                          : null,
                      onPanStart: (widget.measureMode || canPanDrag)
                          ? (d) {
                              if (widget.measureMode) {
                                final idx = _indexForDx(
                                  d.localPosition.dx,
                                  size,
                                  pts.length,
                                );
                                if (idx == null) return;
                                setState(() {
                                  _rulerA = idx;
                                  _rulerB = idx;
                                  _hoverPos = d.localPosition;
                                });
                              } else {
                                _panOriginStart = _effectiveStart;
                                _panOriginDx = d.localPosition.dx;
                              }
                            }
                          : null,
                      onPanUpdate: (d) {
                        if (widget.measureMode) {
                          final idx = _indexForDx(
                            d.localPosition.dx,
                            size,
                            pts.length,
                          );
                          setState(() {
                            _hoverPos = d.localPosition;
                            if (_rulerA != null && idx != null) {
                              _rulerB = idx;
                            }
                          });
                        } else if (canPanDrag &&
                            _panOriginStart != null &&
                            _panOriginDx != null) {
                          final chartW =
                              math.max(10.0, size.width - _leftPad - _rightPad);
                          final curLen = _effectiveEnd - _effectiveStart;
                          final totalLen = widget.fullPoints.length;
                          final dx = d.localPosition.dx - _panOriginDx!;
                          final shift = (-(dx / chartW) * curLen).round();
                          final newStart = (_panOriginStart! + shift)
                              .clamp(0, totalLen - curLen);
                          if (newStart != _effectiveStart) {
                            _setLocalWindow(newStart, newStart + curLen);
                          }
                          setState(() => _hoverPos = d.localPosition);
                        } else {
                          setState(() => _hoverPos = d.localPosition);
                        }
                      },
                      onPanEnd: (_) {
                        _panOriginStart = null;
                        _panOriginDx = null;
                        _flushPendingWindow();
                        if (!widget.measureMode) {
                          setState(() => _hoverPos = null);
                        }
                      },
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned.fill(
                            child: RepaintBoundary(
                              child: CustomPaint(
                                painter: _InstitutionalChartPainter(
                                points: pts,
                                priceMode: widget.prefs.priceMode,
                                logScale: effectiveLog,
                                hasVolume: hasVolume,
                                rebased: rebased,
                                rebaseAsPercent: widget.prefs.rebaseAsPercent,
                                sma50: sma50,
                                sma200: sma200,
                                ema20: ema20,
                                bbUpper: bbUpper,
                                bbMid: bbMid,
                                bbLower: bbLower,
                                low52w:
                                    !comparing && widget.prefs.show52WeekLines
                                        ? widget.low52w
                                        : null,
                                high52w:
                                    !comparing && widget.prefs.show52WeekLines
                                        ? widget.high52w
                                        : null,
                                costBasis: comparing ? null : widget.costBasis,
                                invalidationPrice:
                                    comparing ? null : widget.invalidationPrice,
                                markers: markerMap,
                                hoverPos: _hoverPos,
                                hoverIdx: hoverIdx,
                                rulerA: _rulerA,
                                rulerB: _rulerB,
                              ),
                            ),
                          ),
                          ),
                          if (hoverIdx != null && _hoverPos != null)
                            _buildTooltip(
                              size: size,
                              anchor: _hoverPos!,
                              idx: hoverIdx,
                              pts: pts,
                              rebased: rebased,
                              sma50: sma50,
                              sma200: sma200,
                              ema20: ema20,
                              bbUpper: bbUpper,
                              bbLower: bbLower,
                              markers: markerMap[hoverIdx],
                            ),
                          if (comparing)
                            Positioned(
                              top: 8,
                              left: _leftPad + 8,
                              child: IgnorePointer(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black54,
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(
                                      color: const Color(0xFF30363D),
                                    ),
                                  ),
                                  child: Text(
                                    '${widget.ticker} vs ${widget.benchmarkTicker} • Rebased to '
                                    '${widget.prefs.rebaseAsPercent ? '0%' : '100'} (${rebased.baseDate})',
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      color: Colors.white70,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                    if (localIsZoomed && widget.onResetZoom != null)
                      Positioned(
                        top: 8,
                        right: _rightPad + 4,
                        child: Material(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(5),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(5),
                            onTap: widget.onResetZoom,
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
                                    '${pts.length} bars · Reset',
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
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.negative,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () => setState(() {
              _rulerA = null;
              _rulerB = null;
            }),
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

  Widget _buildTooltip({
    required Size size,
    required Offset anchor,
    required int idx,
    required List<OhlcvPoint> pts,
    required RebasedComparison? rebased,
    required List<double?>? sma50,
    required List<double?>? sma200,
    required List<double?>? ema20,
    required List<double?>? bbUpper,
    required List<double?>? bbLower,
    required List<ChartEventMarker>? markers,
  }) {
    final p = pts[idx];
    final firstVal = pts.first.value;
    final pctFromStart =
        firstVal > 0 ? ((p.value / firstVal) - 1.0) * 100.0 : 0.0;
    const tooltipW = 224.0;
    final placeLeft = anchor.dx > size.width - tooltipW - 24;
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
              if (rebased != null) ...[
                row(
                  widget.ticker,
                  widget.prefs.rebaseAsPercent
                      ? '${rebased.tickerValues[idx] >= 0 ? '+' : ''}${rebased.tickerValues[idx].toStringAsFixed(2)}%'
                      : rebased.tickerValues[idx].toStringAsFixed(2),
                  color: AppColors.accent,
                ),
                if (rebased.benchValues[idx] != null) ...[
                  row(
                    widget.benchmarkTicker ?? 'Bench',
                    widget.prefs.rebaseAsPercent
                        ? '${rebased.benchValues[idx]! >= 0 ? '+' : ''}${rebased.benchValues[idx]!.toStringAsFixed(2)}%'
                        : rebased.benchValues[idx]!.toStringAsFixed(2),
                    color: AppColors.warning,
                  ),
                  row(
                    'Spread',
                    '${(rebased.tickerValues[idx] - rebased.benchValues[idx]!) >= 0 ? '+' : ''}${(rebased.tickerValues[idx] - rebased.benchValues[idx]!).toStringAsFixed(2)}${widget.prefs.rebaseAsPercent ? '%' : ''}',
                    color: (rebased.tickerValues[idx] -
                                rebased.benchValues[idx]!) >=
                            0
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
                if (sma50 != null && sma50[idx] != null)
                  row('SMA 50', '\$${sma50[idx]!.toStringAsFixed(2)}',
                      color: const Color(0xFF38BDF8)),
                if (sma200 != null && sma200[idx] != null)
                  row('SMA 200', '\$${sma200[idx]!.toStringAsFixed(2)}',
                      color: const Color(0xFFFBBF24)),
                if (ema20 != null && ema20[idx] != null)
                  row('EMA 20', '\$${ema20[idx]!.toStringAsFixed(2)}',
                      color: const Color(0xFFA855F7)),
                if (bbUpper != null &&
                    bbLower != null &&
                    bbUpper[idx] != null &&
                    bbLower[idx] != null)
                  row(
                    'BB (20,2)',
                    '${bbLower[idx]!.toStringAsFixed(1)} – ${bbUpper[idx]!.toStringAsFixed(1)}',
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
  final List<OhlcvPoint> points;
  final InstitutionalPriceMode priceMode;
  final bool logScale;
  final bool hasVolume;
  final RebasedComparison? rebased;
  final bool rebaseAsPercent;
  final List<double?>? sma50;
  final List<double?>? sma200;
  final List<double?>? ema20;
  final List<double?>? bbUpper;
  final List<double?>? bbMid;
  final List<double?>? bbLower;
  final double? low52w;
  final double? high52w;
  final double? costBasis;
  final double? invalidationPrice;
  final Map<int, List<ChartEventMarker>> markers;
  final Offset? hoverPos;
  final int? hoverIdx;
  final int? rulerA;
  final int? rulerB;

  _InstitutionalChartPainter({
    required this.points,
    required this.priceMode,
    required this.logScale,
    required this.hasVolume,
    required this.rebased,
    required this.rebaseAsPercent,
    required this.sma50,
    required this.sma200,
    required this.ema20,
    required this.bbUpper,
    required this.bbMid,
    required this.bbLower,
    required this.low52w,
    required this.high52w,
    required this.costBasis,
    required this.invalidationPrice,
    required this.markers,
    required this.hoverPos,
    required this.hoverIdx,
    required this.rulerA,
    required this.rulerB,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = _InstitutionalMarketChartState._leftPad;
    const rightPad = _InstitutionalMarketChartState._rightPad;
    const topPad = _InstitutionalMarketChartState._topPad;
    const bottomPad = _InstitutionalMarketChartState._bottomPad;
    final chartW = math.max(10.0, size.width - leftPad - rightPad);
    final totalH = math.max(40.0, size.height - topPad - bottomPad);
    final volH = hasVolume ? totalH * 0.20 : 0.0;
    final priceH = hasVolume ? totalH - volH - 8.0 : totalH;
    final volTop = topPad + priceH + 8.0;
    final n = points.length;

    double xAt(int i) =>
        n <= 1 ? leftPad : leftPad + (i / (n - 1)) * chartW;

    double minRaw = double.infinity;
    double maxRaw = double.negativeInfinity;

    void include(double? v) {
      if (v == null || !v.isFinite) return;
      if (logScale && v <= 0) return;
      if (v < minRaw) minRaw = v;
      if (v > maxRaw) maxRaw = v;
    }

    if (rebased != null) {
      for (final v in rebased!.tickerValues) {
        include(v);
      }
      for (final v in rebased!.benchValues) {
        include(v);
      }
    } else {
      for (final p in points) {
        if (priceMode == InstitutionalPriceMode.line) {
          include(p.value);
        } else {
          include(p.low);
          include(p.high);
        }
      }
      for (final list in [sma50, sma200, ema20, bbUpper, bbLower]) {
        if (list == null) continue;
        for (final v in list) {
          include(v);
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

    final minScaled = scaleYValue(minRaw, logScale: logScale);
    final maxScaled = scaleYValue(maxRaw, logScale: logScale);
    final padScaled = (maxScaled - minScaled) * 0.06;
    final sMin = minScaled - padScaled;
    final sMax = maxScaled + padScaled;
    final sSpan = math.max(1e-9, sMax - sMin);

    double yAt(double raw) {
      final sv = scaleYValue(raw, logScale: logScale);
      return topPad + priceH - ((sv - sMin) / sSpan) * priceH;
    }

    // Horizontal gridlines & Y ticks
    final displayMin = logScale ? math.pow(10.0, sMin).toDouble() : sMin;
    final displayMax = logScale ? math.pow(10.0, sMax).toDouble() : sMax;
    final yTicks = generateYAxisTicks(
      displayMin,
      displayMax,
      logScale: logScale,
      targetCount: 5,
    );
    final gridPaint = Paint()
      ..color = const Color(0xFF21262D)
      ..strokeWidth = 1.0;

    for (final tick in yTicks) {
      final y = yAt(tick);
      if (y < topPad - 2 || y > topPad + priceH + 2) continue;
      canvas.drawLine(Offset(leftPad, y), Offset(leftPad + chartW, y), gridPaint);
      final label = rebased != null
          ? (rebaseAsPercent
              ? '${tick >= 0 ? '+' : ''}${tick.toStringAsFixed(0)}%'
              : tick.toStringAsFixed(0))
          : '\$${tick >= 1000 ? tick.toStringAsFixed(0) : tick.toStringAsFixed(tick < 10 ? 2 : 0)}';
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: const TextStyle(fontSize: 10, color: Colors.white54),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(leftPad - tp.width - 6, y - tp.height / 2));
    }

    // X date ticks
    final xTickCount = math.min(6, n);
    for (int i = 0; i < xTickCount; i++) {
      final idx = xTickCount == 1
          ? 0
          : ((i / (xTickCount - 1)) * (n - 1)).round();
      final x = xAt(idx);
      final raw = points[idx].date;
      final label = n <= 180
          ? (raw.length >= 10 ? raw.substring(5) : raw)
          : n <= 760
              ? (raw.length >= 7 ? raw.substring(0, 7) : raw)
              : (raw.length >= 4 ? raw.substring(0, 4) : raw);
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: const TextStyle(fontSize: 10, color: Colors.white54),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final dx = (x - tp.width / 2)
          .clamp(leftPad, math.max(leftPad, leftPad + chartW - tp.width));
      tp.paint(canvas, Offset(dx.toDouble(), size.height - bottomPad + 8));
    }

    // Reference baseline for rebased comparison
    if (rebased != null) {
      final baseVal = rebaseAsPercent ? 0.0 : 100.0;
      _drawDashedHLine(
        canvas,
        yAt(baseVal),
        leftPad,
        leftPad + chartW,
        Colors.white38,
      );
    }

    // Shaded ruler window behind series
    if (rulerA != null && rulerB != null) {
      final x0 = xAt(math.min(rulerA!, rulerB!).clamp(0, n - 1));
      final x1 = xAt(math.max(rulerA!, rulerB!).clamp(0, n - 1));
      final p0 = points[math.min(rulerA!, rulerB!).clamp(0, n - 1)].value;
      final p1 = points[math.max(rulerA!, rulerB!).clamp(0, n - 1)].value;
      final rc = p1 >= p0 ? AppColors.positive : AppColors.negative;
      canvas.drawRect(
        Rect.fromLTRB(x0, topPad, x1, topPad + totalH),
        Paint()..color = rc.withValues(alpha: 0.14),
      );
      canvas.drawLine(
        Offset(x0, topPad),
        Offset(x0, topPad + totalH),
        Paint()
          ..color = rc.withValues(alpha: 0.75)
          ..strokeWidth = 1.2,
      );
      canvas.drawLine(
        Offset(x1, topPad),
        Offset(x1, topPad + totalH),
        Paint()
          ..color = rc.withValues(alpha: 0.75)
          ..strokeWidth = 1.2,
      );
    }

    // Event marker vertical lines
    for (final entry in markers.entries) {
      final x = xAt(entry.key);
      final primary = entry.value.first;
      canvas.drawLine(
        Offset(x, topPad),
        Offset(x, topPad + priceH),
        Paint()
          ..color = primary.color.withValues(alpha: primary.isMacro ? 0.25 : 0.45)
          ..strokeWidth = primary.isMacro ? 1.0 : 1.2,
      );
    }

    // Clip main price region
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(leftPad, topPad, chartW, priceH));

    // Horizontal reference lines (52W H/L, cost basis, invalidation)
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

    // Bollinger Bands fill & borders
    if (bbUpper != null && bbLower != null) {
      final fill = Path();
      final starts = <int>[];
      for (int i = 0; i < n; i++) {
        if (bbUpper![i] != null && bbLower![i] != null) starts.add(i);
      }
      if (starts.length >= 2) {
        for (int k = 0; k < starts.length; k++) {
          final i = starts[k];
          final pt = Offset(xAt(i), yAt(bbUpper![i]!));
          if (k == 0) {
            fill.moveTo(pt.dx, pt.dy);
          } else {
            fill.lineTo(pt.dx, pt.dy);
          }
        }
        for (int k = starts.length - 1; k >= 0; k--) {
          final i = starts[k];
          fill.lineTo(xAt(i), yAt(bbLower![i]!));
        }
        fill.close();
        canvas.drawPath(
          fill,
          Paint()..color = const Color(0xFF38BDF8).withValues(alpha: 0.08),
        );
        _drawOptionalLine(
          canvas,
          bbUpper!,
          xAt,
          yAt,
          const Color(0xFF38BDF8).withValues(alpha: 0.45),
          strokeWidth: 1.0,
        );
        _drawOptionalLine(
          canvas,
          bbLower!,
          xAt,
          yAt,
          const Color(0xFF38BDF8).withValues(alpha: 0.45),
          strokeWidth: 1.0,
        );
        if (bbMid != null) {
          _drawOptionalLine(
            canvas,
            bbMid!,
            xAt,
            yAt,
            const Color(0xFF38BDF8).withValues(alpha: 0.35),
            strokeWidth: 1.0,
          );
        }
      }
    }

    // Main series (rebased comparison OR OHLC/Candlestick/Line)
    if (rebased != null) {
      _drawOptionalLine(
        canvas,
        rebased!.benchValues,
        xAt,
        yAt,
        AppColors.warning,
        strokeWidth: 1.9,
      );
      _drawSolidLine(
        canvas,
        rebased!.tickerValues,
        xAt,
        yAt,
        AppColors.accent,
        strokeWidth: 2.2,
      );
    } else if (priceMode == InstitutionalPriceMode.line) {
      final isUp = points.last.value >= points.first.value;
      final c = isUp ? AppColors.positive : AppColors.negative;
      final line = Path();
      for (int i = 0; i < n; i++) {
        final pt = Offset(xAt(i), yAt(points[i].value));
        if (i == 0) {
          line.moveTo(pt.dx, pt.dy);
        } else {
          line.lineTo(pt.dx, pt.dy);
        }
      }
      final area = Path.from(line)
        ..lineTo(xAt(n - 1), topPad + priceH)
        ..lineTo(xAt(0), topPad + priceH)
        ..close();
      canvas.drawPath(area, Paint()..color = c.withValues(alpha: 0.10));
      canvas.drawPath(
        line,
        Paint()
          ..color = c
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
    } else {
      final slotW = chartW / math.max(1, n - 1);
      final bodyW = math.max(1.2, math.min(10.0, slotW * 0.68));
      final tickW = math.max(1.5, math.min(5.0, bodyW * 0.55));
      for (int i = 0; i < n; i++) {
        final p = points[i];
        final cx = xAt(i);
        final yO = yAt(p.open);
        final yH = yAt(p.high);
        final yL = yAt(p.low);
        final yC = yAt(p.close);
        final up = p.close >= p.open;
        final col = up ? AppColors.positive : AppColors.negative;
        final wickPaint = Paint()
          ..color = col
          ..strokeWidth = slotW < 3 ? 0.8 : 1.2;
        canvas.drawLine(Offset(cx, yH), Offset(cx, yL), wickPaint);

        if (priceMode == InstitutionalPriceMode.ohlc) {
          canvas.drawLine(Offset(cx - tickW, yO), Offset(cx, yO), wickPaint);
          canvas.drawLine(Offset(cx, yC), Offset(cx + tickW, yC), wickPaint);
        } else {
          final top = math.min(yO, yC);
          final bot = math.max(yO, yC);
          final rect = Rect.fromLTRB(
            cx - bodyW / 2,
            top,
            cx + bodyW / 2,
            math.max(top + 1.2, bot),
          );
          canvas.drawRect(rect, Paint()..color = col);
        }
      }
    }

    // Moving averages
    if (sma50 != null) {
      _drawOptionalLine(canvas, sma50!, xAt, yAt, const Color(0xFF38BDF8));
    }
    if (sma200 != null) {
      _drawOptionalLine(canvas, sma200!, xAt, yAt, const Color(0xFFFBBF24));
    }
    if (ema20 != null) {
      _drawOptionalLine(canvas, ema20!, xAt, yAt, const Color(0xFFA855F7));
    }

    canvas.restore();

    // Volume histogram sub-band
    if (hasVolume) {
      double maxVol = 0.0;
      for (final p in points) {
        if (p.volume > maxVol) maxVol = p.volume;
      }
      if (maxVol > 0) {
        final slotW = chartW / math.max(1, n - 1);
        final barW = math.max(1.0, math.min(8.0, slotW * 0.68));
        for (int i = 0; i < n; i++) {
          final p = points[i];
          if (p.volume <= 0) continue;
          final cx = xAt(i);
          final h = (p.volume / maxVol) * volH;
          final col = (p.close >= p.open ? AppColors.positive : AppColors.negative)
              .withValues(alpha: 0.42);
          canvas.drawRect(
            Rect.fromLTRB(
              cx - barW / 2,
              volTop + volH - h,
              cx + barW / 2,
              volTop + volH,
            ),
            Paint()..color = col,
          );
        }
      }
    }

    // Bottom axis event diamonds
    for (final entry in markers.entries) {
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
      canvas.drawPath(diamond, Paint()..color = m.color);
    }

    // Crosshair & ruler anchor dots
    if (hoverIdx != null && hoverPos != null) {
      final hx = xAt(hoverIdx!);
      canvas.drawLine(
        Offset(hx, topPad),
        Offset(hx, topPad + totalH),
        Paint()
          ..color = AppColors.accent.withValues(alpha: 0.5)
          ..strokeWidth = 1.0,
      );
      if (hoverPos!.dy >= topPad && hoverPos!.dy <= topPad + priceH) {
        canvas.drawLine(
          Offset(leftPad, hoverPos!.dy),
          Offset(leftPad + chartW, hoverPos!.dy),
          Paint()
            ..color = Colors.white24
            ..strokeWidth = 0.8,
        );
      }
    }
    if (rulerA != null) {
      final i = rulerA!.clamp(0, n - 1);
      final v = rebased != null ? rebased!.tickerValues[i] : points[i].value;
      canvas.drawCircle(
        Offset(xAt(i), yAt(v)),
        4.5,
        Paint()..color = Colors.white,
      );
    }
    if (rulerB != null) {
      final i = rulerB!.clamp(0, n - 1);
      final v = rebased != null ? rebased!.tickerValues[i] : points[i].value;
      canvas.drawCircle(
        Offset(xAt(i), yAt(v)),
        4.5,
        Paint()..color = Colors.white,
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
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.1;
    const dash = 5.0;
    const gap = 4.0;
    double x = x0;
    while (x < x1) {
      canvas.drawLine(
        Offset(x, y),
        Offset(math.min(x + dash, x1), y),
        paint,
      );
      x += dash + gap;
    }
    if (label != null) {
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(x1 - tp.width - 2, math.max(2.0, y - tp.height - 2)));
    }
  }

  void _drawSolidLine(
    Canvas canvas,
    List<double> values,
    double Function(int) xAt,
    double Function(double) yAt,
    Color color, {
    double strokeWidth = 1.6,
  }) {
    final path = Path();
    for (int i = 0; i < values.length; i++) {
      final pt = Offset(xAt(i), yAt(values[i]));
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth,
    );
  }

  void _drawOptionalLine(
    Canvas canvas,
    List<double?> values,
    double Function(int) xAt,
    double Function(double) yAt,
    Color color, {
    double strokeWidth = 1.5,
  }) {
    final path = Path();
    bool started = false;
    for (int i = 0; i < values.length; i++) {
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
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth,
    );
  }

  @override
  bool shouldRepaint(covariant _InstitutionalChartPainter old) =>
      !identical(old.points, points) ||
      old.priceMode != priceMode ||
      old.logScale != logScale ||
      old.hasVolume != hasVolume ||
      !identical(old.rebased, rebased) ||
      old.rebaseAsPercent != rebaseAsPercent ||
      old.low52w != low52w ||
      old.high52w != high52w ||
      old.costBasis != costBasis ||
      old.invalidationPrice != invalidationPrice ||
      old.hoverIdx != hoverIdx ||
      old.hoverPos != hoverPos ||
      old.rulerA != rulerA ||
      old.rulerB != rulerB ||
      old.sma50?.length != sma50?.length ||
      old.sma200?.length != sma200?.length ||
      old.ema20?.length != ema20?.length ||
      old.bbUpper?.length != bbUpper?.length ||
      old.markers.length != markers.length;
}
