import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../models/market_hypothesis.dart';
import '../../../../widgets/quick_log_hypothesis_dialog.dart';
import '../../data/market_db.dart';
import '../../data/yahoo_info_service.dart';
import '../widgets/quant_metrics_card.dart';
import '../widgets/rsi_chart_panel.dart';
import '../widgets/style_box_card.dart';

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
  YahooTickerInfo? _yahooInfo;
  bool _detailLoading = false;
  bool _expandedChart = false;
  _RangePreset _range = _RangePreset.y1;

  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadTickers();
  }

  @override
  void dispose() {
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
      _yahooInfo = null;
    });
    try {
      final pts = await widget.db.getSeries(item.id, 'ticker');
      YahooTickerInfo? info;
      try {
        info = await YahooInfoService.fetchInfo(item.id);
      } catch (_) {}
      if (!mounted || _selected?.id != item.id) return;
      setState(() {
        _fullPoints = pts;
        _yahooInfo = info;
        _detailLoading = false;
      });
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

  List<SeriesPoint> get _rangedPoints {
    if (_fullPoints.isEmpty) return const [];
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
                    final table = _buildTablePanel();
                    final detail = _buildDetailPanel();
                    if (wide && !_expandedChart) {
                      return Row(
                        children: [
                          SizedBox(
                            width: math.min(620, constraints.maxWidth * 0.48),
                            child: table,
                          ),
                          const VerticalDivider(width: 1),
                          Expanded(child: detail),
                        ],
                      );
                    }
                    if (wide && _expandedChart && _selected != null) {
                      return detail;
                    }
                    return _selected == null ? table : detail;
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
                style: const TextStyle(fontSize: 12, color: Colors.white60),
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
                  ? Colors.white54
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
                          style: const TextStyle(
                            fontSize: 11,
                            color: Colors.white70,
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text(
                          _fmtCategory(item.group),
                          style: const TextStyle(
                            fontSize: 11,
                            color: Colors.white60,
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
                          style: const TextStyle(
                            fontSize: 11,
                            color: Colors.white60,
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
                    color: active ? const Color(0xFF58A6FF) : Colors.white60,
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
      return const Center(
        child: Text(
          'Select a ticker from the table to inspect price history, 52W range, style box, and stats.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white54),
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
                          const TextStyle(fontSize: 12, color: Colors.white60),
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
                onPressed: () =>
                    setState(() => _expandedChart = !_expandedChart),
                icon: Icon(
                  _expandedChart ? Icons.close_fullscreen : Icons.open_in_full,
                  size: 18,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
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
        child: const Text(
          'No price history loaded for this ticker.',
          style: TextStyle(color: Colors.white54),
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
                  style: const TextStyle(fontSize: 10, color: Colors.white54),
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
                    style: const TextStyle(fontSize: 10, color: Colors.white54),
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
