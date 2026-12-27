import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../models/market_hypothesis.dart';
import '../../../../services/diagnostics_log.dart';
import '../../../../services/hypothesis_store.dart';
import '../../../../widgets/quick_log_hypothesis_dialog.dart';
import '../../data/event_attribution_service.dart';
import '../../data/event_sync_service.dart';
import '../../data/institutional_chart_prefs.dart';
import '../../data/market_db.dart';
import '../../data/yahoo_info_service.dart';
import 'window_research_sheet.dart';
import '../widgets/institutional_market_chart.dart';
import '../widgets/quant_metrics_card.dart';
import '../widgets/rsi_chart_panel.dart';
import '../widgets/style_box_card.dart';
import '../widgets/sub_pane_charts.dart';
import '../../../../theme/app_theme.dart';

enum _SortCol { ticker, type, category, lastPrice, chg1dPct, dollarVolM }

enum _RangePreset {
  m1('1M', 21),
  m3('3M', 63),
  m6('6M', 126),
  y1('1Y', 252),
  y3('3Y', 756),
  all('ALL', 0);

  final String label;
  final int tradingDays;
  const _RangePreset(this.label, this.tradingDays);
}

class MarketsScreen extends StatefulWidget {
  final MarketDb db;

  const MarketsScreen({super.key, required this.db});

  @override
  State<MarketsScreen> createState() => _MarketsScreenState();
}

class _MarketsScreenState extends State<MarketsScreen> {
  List<CatalogItem> _items = const [];
  bool _loading = true;
  String? _error;
  String _query = '';
  _SortCol _sortCol = _SortCol.ticker;
  bool _sortAsc = true;

  CatalogItem? _selected;
  List<SeriesPoint> _fullPoints = const [];
  List<OhlcvPoint> _fullOhlcv = const [];
  YahooTickerInfo? _yahooInfo;
  bool _detailLoading = false;
  bool _expandedChart = false;
  bool _measureMode = false;
  final ValueNotifier<({int? start, int? end})> _zoomWindow =
      ValueNotifier((start: null, end: null));
  _RangePreset _range = _RangePreset.y1;
  InstitutionalChartPrefs _chartPrefs = const InstitutionalChartPrefs();
  final Map<String, List<SeriesPoint>> _benchCache = {};
  final Map<String, double> _costBasisByTicker = {};
  final Map<String, double> _invalidationByTicker = {};
  List<StoredMarketEvent> _storedEvents = const [];
  bool _syncingEvents = false;

  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadPrefs();
    _loadTickers();
  }

  Future<void> _loadPrefs() async {
    final loaded = await InstitutionalChartPrefs.load();
    if (!mounted) return;
    setState(() => _chartPrefs = loaded);
    final b = loaded.benchmarkTicker;
    if (b != null && b.isNotEmpty) {
      _ensureBenchmarkLoaded(b);
    }
  }

  void _updateChartPrefs(InstitutionalChartPrefs next) {
    setState(() => _chartPrefs = next);
    InstitutionalChartPrefs.save(next);
    final b = next.benchmarkTicker;
    if (b != null && b.isNotEmpty) {
      _ensureBenchmarkLoaded(b);
    }
  }

  Future<void> _ensureBenchmarkLoaded(String ticker) async {
    final sym = ticker.toUpperCase();
    if (_benchCache.containsKey(sym)) return;
    try {
      final pts = await widget.db.getSeries(sym, 'ticker');
      if (!mounted) return;
      setState(() => _benchCache[sym] = pts);
    } catch (_) {}
  }

  @override
  void dispose() {
    _zoomWindow.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadTickers() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await widget.db.getTickers();
      if (!mounted) return;
      setState(() {
        _items = rows;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _selectTicker(CatalogItem item) async {
    setState(() {
      _selected = item;
      _detailLoading = true;
      _fullPoints = const [];
      _fullOhlcv = const [];
      _storedEvents = const [];
      _yahooInfo = null;
      _zoomWindow.value = (start: null, end: null);
    });
    try {
      final ohlcv = await widget.db.getOhlcvSeries(item.id);
      List<StoredMarketEvent> stored = const [];
      try {
        stored = await widget.db.getMarketEvents(item.id, includeMacro: true);
      } catch (_) {}
      await HypothesisStore.instance.ensureLoaded();
      YahooTickerInfo? info;
      try {
        info = await YahooInfoService.fetchInfo(item.id);
      } catch (_) {}
      if (!mounted || _selected?.id != item.id) return;
      final pts = [
        for (final p in ohlcv) SeriesPoint(date: p.date, value: p.value),
      ];
      setState(() {
        _fullOhlcv = ohlcv;
        _fullPoints = pts;
        _storedEvents = stored;
        _yahooInfo = info;
        _detailLoading = false;
      });
      final activeBench = _chartPrefs.benchmarkTicker;
      if (activeBench != null && activeBench.isNotEmpty) {
        _ensureBenchmarkLoaded(activeBench);
      } else if (_expandedChart &&
          _items.any((e) => e.id == 'SPY') &&
          item.id != 'SPY') {
        _ensureBenchmarkLoaded('SPY');
      }
    } catch (_) {
      if (!mounted || _selected?.id != item.id) return;
      setState(() => _detailLoading = false);
    }
  }

  void _toggleSort(_SortCol col) {
    setState(() {
      if (_sortCol == col) {
        _sortAsc = !_sortAsc;
      } else {
        _sortCol = col;
        _sortAsc = col == _SortCol.ticker ||
            col == _SortCol.type ||
            col == _SortCol.category;
      }
    });
  }

  List<CatalogItem> get _filteredAndSorted {
    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? List<CatalogItem>.from(_items)
        : _items
            .where(
              (e) =>
                  e.id.toLowerCase().contains(q) ||
                  e.label.toLowerCase().contains(q) ||
                  e.group.toLowerCase().contains(q),
            )
            .toList();

    int cmpNum(double? a, double? b) {
      if (a == null && b == null) return 0;
      if (a == null) return 1;
      if (b == null) return -1;
      return _sortAsc ? a.compareTo(b) : b.compareTo(a);
    }

    int cmpStr(String a, String b) =>
        _sortAsc ? a.compareTo(b) : b.compareTo(a);

    filtered.sort((a, b) {
      switch (_sortCol) {
        case _SortCol.ticker:
          return cmpStr(a.id, b.id);
        case _SortCol.type:
          return cmpStr(a.label, b.label);
        case _SortCol.category:
          return cmpStr(a.group, b.group);
        case _SortCol.lastPrice:
          return cmpNum(a.lastPrice, b.lastPrice);
        case _SortCol.chg1dPct:
          return cmpNum(a.chg1dPct, b.chg1dPct);
        case _SortCol.dollarVolM:
          return cmpNum(a.dollarVolM, b.dollarVolM);
      }
    });
    return filtered;
  }

  int get _rangeOffset {
    if (_fullOhlcv.isEmpty) return 0;
    if (_range.tradingDays <= 0 || _fullOhlcv.length <= _range.tradingDays) {
      return 0;
    }
    return _fullOhlcv.length - _range.tradingDays;
  }

  int get _effectiveRangeStart {
    if (_fullOhlcv.isEmpty) return 0;
    final zs = _zoomWindow.value.start;
    if (zs != null) return zs.clamp(0, _fullOhlcv.length);
    return _rangeOffset;
  }

  int get _effectiveRangeEnd {
    if (_fullOhlcv.isEmpty) return 0;
    final start = _effectiveRangeStart;
    final ze = _zoomWindow.value.end;
    if (ze != null) return ze.clamp(start, _fullOhlcv.length);
    return _fullOhlcv.length;
  }

  bool get _isZoomed =>
      _zoomWindow.value.start != null || _zoomWindow.value.end != null;

  List<OhlcvPoint> get _rangedOhlcv {
    if (_fullOhlcv.isEmpty) return const [];
    return _fullOhlcv.sublist(_effectiveRangeStart, _effectiveRangeEnd);
  }

  String? _cachedMarkersTicker;
  int _cachedMarkersHypCount = -1;
  List<ChartEventMarker> _cachedMarkers = const [];

  List<ChartEventMarker> _hypothesisMarkersFor(String ticker) {
    final sym = ticker.toUpperCase();
    final hyps = HypothesisStore.instance.hypotheses;
    if (_cachedMarkersTicker == sym && _cachedMarkersHypCount == hyps.length) {
      return _cachedMarkers;
    }
    final markers = <ChartEventMarker>[];
    for (final h in hyps) {
      if (!h.affectedTickers.any((t) => t.toUpperCase() == sym)) continue;
      final label = '${h.decision.label}: ${h.eventSummary}'.trim();
      markers.add(
        ChartEventMarker(
          date: h.asOfDate,
          label: label.length > 48 ? '${label.substring(0, 48)}…' : label,
          detail: h.invalidationNote,
          color: const Color(0xFFFBBF24),
        ),
      );
    }
    _cachedMarkersTicker = sym;
    _cachedMarkersHypCount = hyps.length;
    _cachedMarkers = markers;
    return markers;
  }

  String? _cachedEvtTicker;
  int _cachedEvtPtsLen = -1;
  int _cachedEvtStoredLen = -1;
  int _cachedEvtMask = -1;
  List<ChartEventMarker> _cachedEvtMarkers = const [];

  List<ChartEventMarker> _eventMarkersFor(String ticker) {
    final sym = ticker.toUpperCase();
    final p = _chartPrefs;
    final mask = (p.showSpikeMarkers ? 1 : 0) |
        (p.showVolDrawdownMarkers ? 2 : 0) |
        (p.showEarningsMarkers ? 4 : 0) |
        (p.showFomcMarkers ? 8 : 0);
    if (_cachedEvtTicker == sym &&
        _cachedEvtPtsLen == _fullPoints.length &&
        _cachedEvtStoredLen == _storedEvents.length &&
        _cachedEvtMask == mask) {
      return _cachedEvtMarkers;
    }

    final markers = <ChartEventMarker>[];
    if (p.showSpikeMarkers && _fullPoints.length >= 10) {
      final spikes = EventAttributionService.detectSpikesFromSeries(
        symbol: sym,
        series: _fullPoints,
      );
      for (final s in spikes) {
        markers.add(
          ChartEventMarker(
            date: s.date,
            label: s.title,
            detail: s.detail,
            color: s.kind == TimelineEventKind.spikeUp
                ? const Color(0xFF3FB950)
                : const Color(0xFFF85149),
          ),
        );
      }
    }
    if (p.showVolDrawdownMarkers && _fullPoints.length >= 50) {
      final bursts = EventAttributionService.detectVolatilityBursts(
        symbol: sym,
        series: _fullPoints,
      );
      for (final b in bursts) {
        markers.add(
          ChartEventMarker(
            date: b.date,
            label: b.title,
            detail: b.detail,
            color: const Color(0xFFF59E0B),
          ),
        );
      }
      final dds = EventAttributionService.detectDrawdownTroughs(
        symbol: sym,
        series: _fullPoints,
      );
      for (final d in dds) {
        markers.add(
          ChartEventMarker(
            date: d.date,
            label: d.title,
            detail: d.detail,
            color: const Color(0xFFFB7185),
          ),
        );
      }
    }
    if (p.showEarningsMarkers) {
      for (final se in _storedEvents) {
        if (se.kind != TimelineEventKind.earningsFiling &&
            se.kind != TimelineEventKind.secFiling) {
          continue;
        }
        final isEarn = se.kind == TimelineEventKind.earningsFiling;
        markers.add(
          ChartEventMarker(
            date: se.date,
            label: isEarn ? 'Earnings 8-K (2.02)' : se.title,
            detail: se.detail,
            color: isEarn ? const Color(0xFFA855F7) : const Color(0xFF8B949E),
          ),
        );
      }
    }
    if (p.showFomcMarkers) {
      for (final se in _storedEvents) {
        if (se.kind != TimelineEventKind.macroRelease) continue;
        markers.add(
          ChartEventMarker(
            date: se.date,
            label: se.title,
            detail: se.detail,
            color: const Color(0xFF38BDF8),
            isMacro: true,
          ),
        );
      }
    }
    _cachedEvtTicker = sym;
    _cachedEvtPtsLen = _fullPoints.length;
    _cachedEvtStoredLen = _storedEvents.length;
    _cachedEvtMask = mask;
    _cachedEvtMarkers = markers;
    return markers;
  }

  Future<void> _syncEventsForSelected(String ticker) async {
    if (_syncingEvents) return;
    setState(() => _syncingEvents = true);
    try {
      final result = await EventSyncService.syncForSymbol(
        db: widget.db,
        symbol: ticker,
        force: true,
      );
      final stored = await widget.db.getMarketEvents(ticker, includeMacro: true);
      if (!mounted || _selected?.id != ticker) return;
      setState(() {
        _storedEvents = stored;
        _syncingEvents = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${ticker.toUpperCase()}: ${result.message}'),
          duration: const Duration(seconds: 3),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _syncingEvents = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Event sync failed: $e')),
      );
    }
  }

  Future<void> _openWindowResearchForDate(String ticker, String isoDate) async {
    final idx = _fullPoints.indexWhere((p) => p.date == isoDate);
    if (idx < 0) return;
    final from = (idx - 5).clamp(0, _fullPoints.length - 1);
    final to = (idx + 5).clamp(0, _fullPoints.length - 1);
    final windowPts = _fullPoints.sublist(from, to + 1);
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF161B22),
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.85,
        child: WindowResearchSheet(
          db: widget.db,
          symbol: ticker,
          windowPoints: windowPts,
        ),
      ),
    );
  }

  Future<void> _openReferenceLevelsDialog(String ticker) async {
    final basisCtrl = TextEditingController(
      text: _costBasisByTicker[ticker]?.toStringAsFixed(2) ?? '',
    );
    final invCtrl = TextEditingController(
      text: _invalidationByTicker[ticker]?.toStringAsFixed(2) ?? '',
    );
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('$ticker Reference Levels'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: basisCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Cost Basis (\$)',
                hintText: 'Leave blank to clear',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: invCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Thesis Invalidation Level (\$)',
                hintText: 'Leave blank to clear',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              setState(() {
                _costBasisByTicker.remove(ticker);
                _invalidationByTicker.remove(ticker);
              });
              Navigator.of(ctx).pop();
            },
            child: const Text('Clear'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final b = double.tryParse(basisCtrl.text.trim());
              final inv = double.tryParse(invCtrl.text.trim());
              setState(() {
                if (b != null && b > 0) {
                  _costBasisByTicker[ticker] = b;
                } else {
                  _costBasisByTicker.remove(ticker);
                }
                if (inv != null && inv > 0) {
                  _invalidationByTicker[ticker] = inv;
                } else {
                  _invalidationByTicker.remove(ticker);
                }
              });
              Navigator.of(ctx).pop();
            },
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    basisCtrl.dispose();
    invCtrl.dispose();
  }

  List<SeriesPoint> get _rangedPoints {
    if (_fullPoints.isEmpty) return const [];
    if (_expandedChart && _isZoomed) {
      return _fullPoints.sublist(
        _effectiveRangeStart.clamp(0, _fullPoints.length),
        _effectiveRangeEnd.clamp(0, _fullPoints.length),
      );
    }
    if (_range.tradingDays <= 0 || _fullPoints.length <= _range.tradingDays) {
      return _fullPoints;
    }
    return _fullPoints.sublist(_fullPoints.length - _range.tradingDays);
  }

  (double? lo, double? hi) _compute52WeekRange() {
    if (_yahooInfo?.fiftyTwoLow != null && _yahooInfo?.fiftyTwoHigh != null) {
      return (_yahooInfo!.fiftyTwoLow, _yahooInfo!.fiftyTwoHigh);
    }
    if (_fullPoints.isEmpty) return (null, null);
    final window = _fullPoints.length > 252
        ? _fullPoints.sublist(_fullPoints.length - 252)
        : _fullPoints;
    double lo = window.first.value;
    double hi = window.first.value;
    for (final pt in window) {
      if (pt.value < lo) lo = pt.value;
      if (pt.value > hi) hi = pt.value;
    }
    return (lo, hi);
  }

  String _fmtCategory(String raw) {
    switch (raw) {
      case 'tier1_core':
        return 'Core';
      case 'tier2_tactical':
        return 'Tactical';
      case 'benchmark_only':
        return 'Benchmark';
      case 'tier1_challenger':
        return 'Challenger';
      default:
        return raw.replaceAll('_', ' ');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _error!,
                      style: const TextStyle(color: Colors.redAccent),
                    ),
                  ),
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final wide = constraints.maxWidth >= 980;
                    if (wide && _expandedChart && _selected != null) {
                      return _buildDetailPanel();
                    }
                    if (wide && !_expandedChart) {
                      return Row(
                        children: [
                          SizedBox(
                            width: math.min(620, constraints.maxWidth * 0.48),
                            child: _buildTablePanel(),
                          ),
                          const VerticalDivider(width: 1),
                          Expanded(child: _buildDetailPanel()),
                        ],
                      );
                    }
                    return _selected == null
                        ? _buildTablePanel()
                        : _buildDetailPanel();
                  },
                ),
    );
  }

  Widget _buildTablePanel() {
    final rows = _filteredAndSorted;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    hintText: 'Filter ticker, type, or category…',
                    prefixIcon: const Icon(Icons.search, size: 18),
                    isDense: true,
                    suffixIcon: _query.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear, size: 16),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _query = '');
                            },
                          )
                        : null,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '${rows.length} tickers',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
              IconButton(
                tooltip: 'Reload tickers',
                onPressed: _loadTickers,
                icon: const Icon(Icons.refresh, size: 18),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        _buildHeaderRow(),
        const Divider(height: 1),
        Expanded(
          child: ListView.separated(
            itemCount: rows.length,
            separatorBuilder: (_, _) =>
                const Divider(height: 1, color: Color(0xFF21262D)),
            itemBuilder: (context, i) {
              final item = rows[i];
              final isSelected = _selected?.id == item.id;
              final chg = item.chg1dPct;
              final chgColor = chg == null
                  ? AppColors.textSecondary
                  : chg >= 0
                      ? const Color(0xFF3FB950)
                      : const Color(0xFFF85149);
              return InkWell(
                onTap: () => _selectTicker(item),
                child: Container(
                  color: isSelected
                      ? const Color(0xFF1F6FEB).withValues(alpha: 0.18)
                      : Colors.transparent,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: Text(
                          item.id,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text(
                          item.label.toUpperCase(),
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.ink(0.72),
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text(
                          _fmtCategory(item.group),
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.textSecondary,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text(
                          item.lastPrice == null
                              ? '—'
                              : '\$${item.lastPrice!.toStringAsFixed(2)}',
                          textAlign: TextAlign.right,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text(
                          chg == null
                              ? '—'
                              : '${chg >= 0 ? '+' : ''}${chg.toStringAsFixed(2)}%',
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: chgColor,
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text(
                          item.dollarVolM == null
                              ? '—'
                              : '\$${item.dollarVolM!.toStringAsFixed(1)}M',
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildHeaderRow() {
    Widget col(String label, _SortCol colKey,
        {int flex = 2, bool alignRight = false}) {
      final active = _sortCol == colKey;
      return Expanded(
        flex: flex,
        child: InkWell(
          onTap: () => _toggleSort(colKey),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              mainAxisAlignment: alignRight
                  ? MainAxisAlignment.end
                  : MainAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: active ? const Color(0xFF58A6FF) : AppColors.textSecondary,
                  ),
                ),
                if (active)
                  Icon(
                    _sortAsc ? Icons.arrow_drop_up : Icons.arrow_drop_down,
                    size: 16,
                    color: const Color(0xFF58A6FF),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      color: const Color(0xFF161B22),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          col('Ticker', _SortCol.ticker),
          col('Type', _SortCol.type),
          col('Category', _SortCol.category),
          col('Close', _SortCol.lastPrice, alignRight: true),
          col('% Gain', _SortCol.chg1dPct, alignRight: true),
          col('\$Vol', _SortCol.dollarVolM, alignRight: true),
        ],
      ),
    );
  }

  Widget _buildDetailPanel() {
    final sel = _selected;
    if (sel == null) {
      return Center(
        child: Text(
          'Select a ticker from the table to inspect price history, 52W range, style box, and stats.',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.textSecondary),
        ),
      );
    }
    if (_detailLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final pts = _rangedPoints;
    final (lo52, hi52) = _compute52WeekRange();
    final currentPrice =
        _fullPoints.isNotEmpty ? _fullPoints.last.value : sel.lastPrice;
    final info = _yahooInfo;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (MediaQuery.of(context).size.width < 980)
                IconButton(
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () => setState(() => _selected = null),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      info?.longName != null
                          ? '${sel.id} — ${info!.longName}'
                          : sel.id,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${sel.label.toUpperCase()} • ${_fmtCategory(sel.group)}'
                      '${info?.sector != null ? ' • ${info!.sector}' : ''}',
                      style:
                          TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
              if (currentPrice != null)
                Text(
                  '\$${currentPrice.toStringAsFixed(2)}',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Log thesis to Hypothesis Journal',
                onPressed: () => showQuickLogHypothesisDialog(
                  context,
                  initialTickers: [sel.id],
                  initialBenchmark: 'SPY',
                  initialCategory: HypothesisCategory.positionThesis,
                  initialSummary: '${sel.id} thesis',
                ),
                icon: const Icon(Icons.menu_book_outlined, size: 18),
              ),
              IconButton(
                tooltip: _expandedChart
                    ? 'Exit advanced chart view'
                    : 'Expand to advanced chart view',
                onPressed: () {
                  final next = !_expandedChart;
                  setState(() {
                    _expandedChart = next;
                    if (!next) _measureMode = false;
                  });
                  if (next) {
                    final activeBench = _chartPrefs.benchmarkTicker;
                    if (activeBench != null && activeBench.isNotEmpty) {
                      _ensureBenchmarkLoaded(activeBench);
                    } else if (_items.any((e) => e.id == 'SPY') &&
                        sel.id != 'SPY') {
                      _ensureBenchmarkLoaded('SPY');
                    }
                  }
                },
                icon: Icon(
                  _expandedChart ? Icons.close_fullscreen : Icons.open_in_full,
                  size: 18,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_expandedChart) ...[
            _buildInstitutionalToolbar(sel),
            const SizedBox(height: 10),
            InstitutionalMarketChart(
              ticker: sel.id,
              fullPoints: _fullOhlcv,
              rangeOffset: _effectiveRangeStart,
              rangeEnd: _effectiveRangeEnd,
              prefs: _chartPrefs,
              benchmarkTicker: _chartPrefs.benchmarkTicker,
              benchmarkSeries: _chartPrefs.benchmarkTicker == null
                  ? const []
                  : (_benchCache[_chartPrefs.benchmarkTicker!.toUpperCase()] ??
                      const []),
              low52w: lo52,
              high52w: hi52,
              costBasis: _costBasisByTicker[sel.id],
              invalidationPrice: _invalidationByTicker[sel.id],
              measureMode: _measureMode,
              isZoomed: _isZoomed,
              onZoomWindowChanged: (start, end) {
                if (kDebugMode) {
                  DiagnosticsLog.instance.log(
                    'MarketsScreen',
                    'zoomWindow [$start..$end] items=${_items.length}',
                  );
                }
                // Update only the sub-panes listener — never call setState()
                // here, or the toolbar's DropdownButton of all MarketDb tickers
                // rebuilds/measures (~150-180ms) right after trackpad lift.
                _zoomWindow.value = (start: start, end: end);
              },
              onResetZoom: () => setState(() {
                _zoomWindow.value = (start: null, end: null);
              }),
              hypothesisMarkers: _hypothesisMarkersFor(sel.id),
              eventMarkers: _eventMarkersFor(sel.id),
              onEventMarkerTap: (isoDate) =>
                  _openWindowResearchForDate(sel.id, isoDate),
            ),
            const SizedBox(height: 12),
            _buildStatsGrid(info, lo52, hi52),
            const SizedBox(height: 12),
            if (info != null) ...[
              StyleBoxCard(info: info, currentPrice: currentPrice),
              const SizedBox(height: 12),
            ],
            if (_fullPoints.isNotEmpty)
              ValueListenableBuilder<({int? start, int? end})>(
                valueListenable: _zoomWindow,
                builder: (_, _, _) {
                  final sw = kDebugMode ? (Stopwatch()..start()) : null;
                  final zPts = _rangedPoints;
                  final zOhlcv = _rangedOhlcv;
                  final rsBench = (_chartPrefs.benchmarkTicker != null &&
                          _chartPrefs.benchmarkTicker!.isNotEmpty)
                      ? _chartPrefs.benchmarkTicker!.toUpperCase()
                      : (sel.id != 'SPY' ? 'SPY' : 'QQQ');
                  final col = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      QuantMetricsCard(points: zPts, fullPoints: _fullPoints),
                      if (_chartPrefs.showRsiPane) RsiChartPanel(points: zPts),
                      if (_chartPrefs.showDrawdownPane)
                        DrawdownSubPane(points: zOhlcv),
                      if (_chartPrefs.showRelStrengthPane)
                        RelativeStrengthSubPane(
                          ticker: sel.id,
                          benchmarkTicker: rsBench,
                          points: zOhlcv,
                          benchmarkSeries: _benchCache[rsBench] ?? const [],
                        ),
                    ],
                  );
                  if (sw != null) {
                    sw.stop();
                    final ms = sw.elapsedMicroseconds / 1000.0;
                    if (ms >= 4.0) {
                      DiagnosticsLog.instance.log(
                        'MarketsScreen',
                        'subPanesBuild=${ms.toStringAsFixed(1)}ms bars=${zPts.length}',
                        tag: DiagnosticTag.perf,
                      );
                    }
                  }
                  return col;
                },
              ),
          ] else ...[
            Wrap(
              spacing: 6,
              children: _RangePreset.values.map((r) {
                return ChoiceChip(
                  label: Text(r.label, style: const TextStyle(fontSize: 11)),
                  selected: _range == r,
                  onSelected: (_) => setState(() => _range = r),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            _buildPriceChart(pts),
            const SizedBox(height: 12),
            _buildStatsGrid(info, lo52, hi52),
            const SizedBox(height: 12),
            if (info != null) ...[
              StyleBoxCard(info: info, currentPrice: currentPrice),
              const SizedBox(height: 12),
            ],
            if (pts.isNotEmpty) ...[
              QuantMetricsCard(points: pts, fullPoints: _fullPoints),
              const SizedBox(height: 12),
              RsiChartPanel(points: pts),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildInstitutionalToolbar(CatalogItem sel) {
    final p = _chartPrefs;
    final benchOptions = <String>[
      for (final item in _items)
        if (item.id != sel.id) item.id,
    ];
    final currentBench =
        (p.benchmarkTicker != null && benchOptions.contains(p.benchmarkTicker))
            ? p.benchmarkTicker
            : null;

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF161B22),
        border: Border.all(color: const Color(0xFF21262D)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 4,
                children: _RangePreset.values.map((r) {
                  return ChoiceChip(
                    label: Text(r.label, style: const TextStyle(fontSize: 11)),
                    selected: _range == r,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setState(() {
                      _range = r;
                      _zoomWindow.value = (start: null, end: null);
                    }),
                  );
                }).toList(),
              ),
              SegmentedButton<InstitutionalPriceMode>(
                style: ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                segments: [
                  for (final m in InstitutionalPriceMode.values)
                    ButtonSegment(
                      value: m,
                      label: Text(m.label, style: const TextStyle(fontSize: 11)),
                    ),
                ],
                selected: {p.priceMode},
                onSelectionChanged: (s) =>
                    _updateChartPrefs(p.copyWith(priceMode: s.first)),
              ),
              FilterChip(
                label: const Text('Log', style: TextStyle(fontSize: 11)),
                selected: p.logScale,
                visualDensity: VisualDensity.compact,
                onSelected: (v) => _updateChartPrefs(p.copyWith(logScale: v)),
              ),
              FilterChip(
                label: const Text('Vol', style: TextStyle(fontSize: 11)),
                selected: p.showVolume,
                visualDensity: VisualDensity.compact,
                onSelected: (v) => _updateChartPrefs(p.copyWith(showVolume: v)),
              ),
              FilterChip(
                avatar: const Icon(Icons.straighten, size: 14),
                label: const Text('Measure', style: TextStyle(fontSize: 11)),
                selected: _measureMode,
                visualDensity: VisualDensity.compact,
                onSelected: (v) => setState(() => _measureMode = v),
              ),
              DropdownButton<String?>(
                value: currentBench,
                hint: const Text(
                  'Overlay Bench',
                  style: TextStyle(fontSize: 11.5),
                ),
                isDense: true,
                underline: const SizedBox.shrink(),
                dropdownColor: const Color(0xFF1F242C),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('No Overlay', style: TextStyle(fontSize: 11.5)),
                  ),
                  for (final sym in benchOptions)
                    DropdownMenuItem<String?>(
                      value: sym,
                      child: Text(sym, style: const TextStyle(fontSize: 11.5)),
                    ),
                ],
                onChanged: (val) => val == null
                    ? _updateChartPrefs(p.copyWith(clearBenchmark: true))
                    : _updateChartPrefs(p.copyWith(benchmarkTicker: val)),
              ),
              if (currentBench == null &&
                  benchOptions.contains('SPY'))
                ActionChip(
                  label: const Text('+ SPY', style: TextStyle(fontSize: 11)),
                  visualDensity: VisualDensity.compact,
                  onPressed: () =>
                      _updateChartPrefs(p.copyWith(benchmarkTicker: 'SPY')),
                ),
              if (currentBench != null)
                ChoiceChip(
                  label: Text(
                    p.rebaseAsPercent ? 'Rebase: 0%' : 'Rebase: 100',
                    style: const TextStyle(fontSize: 11),
                  ),
                  selected: true,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => _updateChartPrefs(
                    p.copyWith(rebaseAsPercent: !p.rebaseAsPercent),
                  ),
                ),
              ActionChip(
                avatar: const Icon(Icons.horizontal_rule, size: 14),
                label: const Text('Levels', style: TextStyle(fontSize: 11)),
                visualDensity: VisualDensity.compact,
                onPressed: () => _openReferenceLevelsDialog(sel.id),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              FilterChip(
                label: const Text('SMA 50', style: TextStyle(fontSize: 11)),
                selected: p.showSma50,
                visualDensity: VisualDensity.compact,
                onSelected: (v) => _updateChartPrefs(p.copyWith(showSma50: v)),
              ),
              FilterChip(
                label: const Text('SMA 200', style: TextStyle(fontSize: 11)),
                selected: p.showSma200,
                visualDensity: VisualDensity.compact,
                onSelected: (v) => _updateChartPrefs(p.copyWith(showSma200: v)),
              ),
              FilterChip(
                label: const Text('EMA 20', style: TextStyle(fontSize: 11)),
                selected: p.showEma20,
                visualDensity: VisualDensity.compact,
                onSelected: (v) => _updateChartPrefs(p.copyWith(showEma20: v)),
              ),
              FilterChip(
                label: const Text('Bollinger', style: TextStyle(fontSize: 11)),
                selected: p.showBollinger,
                visualDensity: VisualDensity.compact,
                onSelected: (v) =>
                    _updateChartPrefs(p.copyWith(showBollinger: v)),
              ),
              FilterChip(
                label: const Text('52W H/L', style: TextStyle(fontSize: 11)),
                selected: p.show52WeekLines,
                visualDensity: VisualDensity.compact,
                onSelected: (v) =>
                    _updateChartPrefs(p.copyWith(show52WeekLines: v)),
              ),
              FilterChip(
                label: const Text('Theses', style: TextStyle(fontSize: 11)),
                selected: p.showHypothesisMarkers,
                visualDensity: VisualDensity.compact,
                onSelected: (v) =>
                    _updateChartPrefs(p.copyWith(showHypothesisMarkers: v)),
              ),
              FilterChip(
                label: const Text('FOMC', style: TextStyle(fontSize: 11)),
                selected: p.showFomcMarkers,
                visualDensity: VisualDensity.compact,
                onSelected: (v) =>
                    _updateChartPrefs(p.copyWith(showFomcMarkers: v)),
              ),
              FilterChip(
                label: const Text('Spikes', style: TextStyle(fontSize: 11)),
                selected: p.showSpikeMarkers,
                visualDensity: VisualDensity.compact,
                onSelected: (v) =>
                    _updateChartPrefs(p.copyWith(showSpikeMarkers: v)),
              ),
              FilterChip(
                label: const Text('Vol / DD', style: TextStyle(fontSize: 11)),
                selected: p.showVolDrawdownMarkers,
                visualDensity: VisualDensity.compact,
                onSelected: (v) =>
                    _updateChartPrefs(p.copyWith(showVolDrawdownMarkers: v)),
              ),
              FilterChip(
                label: const Text('Earnings / 8-K', style: TextStyle(fontSize: 11)),
                selected: p.showEarningsMarkers,
                visualDensity: VisualDensity.compact,
                onSelected: (v) =>
                    _updateChartPrefs(p.copyWith(showEarningsMarkers: v)),
              ),
              ActionChip(
                avatar: _syncingEvents
                    ? const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(strokeWidth: 1.5),
                      )
                    : const Icon(Icons.sync, size: 14),
                label: const Text('Sync Events', style: TextStyle(fontSize: 11)),
                visualDensity: VisualDensity.compact,
                onPressed: _syncingEvents
                    ? null
                    : () => _syncEventsForSelected(sel.id),
              ),
              FilterChip(
                label: const Text('RSI', style: TextStyle(fontSize: 11)),
                selected: p.showRsiPane,
                visualDensity: VisualDensity.compact,
                onSelected: (v) =>
                    _updateChartPrefs(p.copyWith(showRsiPane: v)),
              ),
              FilterChip(
                label: const Text('Drawdown', style: TextStyle(fontSize: 11)),
                selected: p.showDrawdownPane,
                visualDensity: VisualDensity.compact,
                onSelected: (v) =>
                    _updateChartPrefs(p.copyWith(showDrawdownPane: v)),
              ),
              FilterChip(
                label: const Text('Rel Str', style: TextStyle(fontSize: 11)),
                selected: p.showRelStrengthPane,
                visualDensity: VisualDensity.compact,
                onSelected: (v) =>
                    _updateChartPrefs(p.copyWith(showRelStrengthPane: v)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPriceChart(List<SeriesPoint> pts) {
    if (pts.length < 2) {
      return Container(
        height: 200,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFF161B22),
          border: Border.all(color: const Color(0xFF21262D)),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          'No price history loaded for this ticker.',
          style: TextStyle(color: AppColors.textSecondary),
        ),
      );
    }
    final isUp = pts.last.value >= pts.first.value;
    final color = isUp ? const Color(0xFF3FB950) : const Color(0xFFF85149);
    final spots = [
      for (int i = 0; i < pts.length; i++) FlSpot(i.toDouble(), pts[i].value),
    ];
    final firstVal = pts.first.value;
    return Container(
      height: _expandedChart ? 420 : 220,
      padding: const EdgeInsets.fromLTRB(8, 16, 16, 8),
      decoration: BoxDecoration(
        color: const Color(0xFF161B22),
        border: Border.all(color: const Color(0xFF21262D)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: LineChart(
        LineChartData(
          lineTouchData: LineTouchData(
            enabled: true,
            handleBuiltInTouches: true,
            touchTooltipData: LineTouchTooltipData(
              getTooltipItems: (touchedSpots) => touchedSpots.map((spot) {
                final idx = spot.x.round().clamp(0, pts.length - 1);
                final pt = pts[idx];
                final pct = firstVal == 0
                    ? 0.0
                    : ((pt.value / firstVal) - 1.0) * 100.0;
                final sign = pct >= 0 ? '+' : '';
                return LineTooltipItem(
                  '${pt.date}\n\$${pt.value.toStringAsFixed(2)} ($sign${pct.toStringAsFixed(2)}%)',
                  const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                );
              }).toList(),
            ),
          ),
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            getDrawingHorizontalLine: (_) =>
                const FlLine(color: Color(0xFF21262D), strokeWidth: 1),
          ),
          titlesData: FlTitlesData(
            topTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            bottomTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 48,
                getTitlesWidget: (v, _) => Text(
                  '\$${v.toStringAsFixed(0)}',
                  style: TextStyle(fontSize: 10, color: AppColors.textSecondary),
                ),
              ),
            ),
          ),
          borderData: FlBorderData(show: false),
          lineBarsData: [
            LineChartBarData(
              spots: spots,
              isCurved: false,
              color: color,
              barWidth: 2,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(
                show: true,
                color: color.withValues(alpha: 0.12),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatsGrid(YahooTickerInfo? info, double? lo52, double? hi52) {
    String fmtNum(double? v, {int d = 2, String suffix = ''}) =>
        v == null ? '—' : '${v.toStringAsFixed(d)}$suffix';
    String fmtPrice(double? v) =>
        v == null ? '—' : '\$${v.toStringAsFixed(2)}';

    final items = <(String, String)>[
      ('52W Low', fmtPrice(lo52)),
      ('52W High', fmtPrice(hi52)),
      ('Trailing P/E', fmtNum(info?.trailingPe)),
      ('Forward P/E', fmtNum(info?.forwardPe)),
      ('Market Cap', info?.marketCapFmt ?? '—'),
      ('Div Yield', fmtNum(info?.divYieldPct, suffix: '%')),
      ('Beta', fmtNum(info?.beta)),
    ];

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: items
          .map(
            (e) => Container(
              width: 120,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFF161B22),
                border: Border.all(color: const Color(0xFF21262D)),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    e.$1,
                    style: TextStyle(fontSize: 10, color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    e.$2,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          )
          .toList(),
    );
  }
}
