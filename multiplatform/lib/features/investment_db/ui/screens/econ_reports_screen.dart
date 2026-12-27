import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/market_db.dart';
import '../../../../theme/app_theme.dart';

enum _EconSortCol { id, category, description }

enum _EconRangePreset {
  y1('1Y', 12),
  y3('3Y', 36),
  y5('5Y', 60),
  y10('10Y', 120),
  all('ALL', 0);

  final String label;
  final int approxMonths;
  const _EconRangePreset(this.label, this.approxMonths);
}

class EconReportsScreen extends StatefulWidget {
  final MarketDb db;

  const EconReportsScreen({super.key, required this.db});

  @override
  State<EconReportsScreen> createState() => _EconReportsScreenState();
}

class _EconReportsScreenState extends State<EconReportsScreen> {
  List<CatalogItem> _items = const [];
  bool _loading = true;
  String? _error;
  String _query = '';
  String _selectedCategory = 'All';
  _EconSortCol _sortCol = _EconSortCol.id;
  bool _sortAsc = true;

  CatalogItem? _selected;
  List<SeriesPoint> _fullPoints = const [];
  bool _detailLoading = false;
  bool _expandedChart = false;
  _EconRangePreset _range = _EconRangePreset.y5;

  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadSeriesList();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSeriesList() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await widget.db.getFredSeries();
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

  Future<void> _selectSeries(CatalogItem item) async {
    setState(() {
      _selected = item;
      _detailLoading = true;
      _fullPoints = const [];
    });
    try {
      final pts = await widget.db.getSeries(item.id, 'fred');
      if (!mounted || _selected?.id != item.id) return;
      setState(() {
        _fullPoints = pts;
        _detailLoading = false;
      });
    } catch (_) {
      if (!mounted || _selected?.id != item.id) return;
      setState(() => _detailLoading = false);
    }
  }

  void _toggleSort(_EconSortCol col) {
    setState(() {
      if (_sortCol == col) {
        _sortAsc = !_sortAsc;
      } else {
        _sortCol = col;
        _sortAsc = true;
      }
    });
  }

  String _categoryFor(CatalogItem item) {
    final id = item.id.toUpperCase();
    final desc = item.label.toLowerCase();
    if (id.contains('CPI') ||
        id == 'PCEPILFE' ||
        id.contains('T10YIE') ||
        id.contains('T5YIFR') ||
        desc.contains('inflation') ||
        desc.contains('breakeven') ||
        desc.contains('consumer price')) {
      return 'Inflation';
    }
    if (id.startsWith('DGS') ||
        id.startsWith('DFII') ||
        id == 'FEDFUNDS' ||
        id == 'SOFR' ||
        id == 'T10Y2Y' ||
        id == 'T10Y3M' ||
        id.contains('MORTGAGE') ||
        desc.contains('treasury') ||
        desc.contains('federal funds')) {
      return 'Rates & Curve';
    }
    if (id == 'ICSA' ||
        id == 'UNRATE' ||
        id.contains('SAHM') ||
        id == 'PAYEMS' ||
        id == 'CIVPART' ||
        id == 'MANEMP' ||
        id.startsWith('CES') ||
        desc.contains('unemployment') ||
        desc.contains('payroll') ||
        desc.contains('claims') ||
        desc.contains('earnings') ||
        desc.contains('employees')) {
      return 'Labor';
    }
    if (id == 'HOUST' ||
        id == 'PERMIT' ||
        id.contains('CSUSH') ||
        desc.contains('housing') ||
        desc.contains('home price') ||
        desc.contains('building permit')) {
      return 'Housing';
    }
    if (id == 'UMCSENT' ||
        id == 'RSAFS' ||
        id == 'GDPC1' ||
        id == 'INDPRO' ||
        id == 'PCE' ||
        desc.contains('gdp') ||
        desc.contains('retail') ||
        desc.contains('sentiment') ||
        desc.contains('industrial production') ||
        desc.contains('personal consumption')) {
      return 'Consumer & Growth';
    }
    if (id.contains('RRP') ||
        id == 'WTREGEN' ||
        id == 'M2SL' ||
        id == 'WALCL' ||
        id == 'NFCI' ||
        id.contains('BAML') ||
        id.contains('STLFSI') ||
        id.contains('DTWEX') ||
        desc.contains('liquidity') ||
        desc.contains('money supply') ||
        desc.contains('financial stress') ||
        desc.contains('high yield') ||
        desc.contains('dollar')) {
      return 'Liquidity & Credit';
    }
    return 'Other';
  }

  List<String> get _categories {
    final set = <String>{for (final item in _items) _categoryFor(item)};
    final sorted = set.toList()..sort();
    return ['All', ...sorted];
  }

  List<CatalogItem> get _filteredAndSorted {
    final q = _query.trim().toLowerCase();
    final filtered = _items.where((e) {
      if (_selectedCategory != 'All' &&
          _categoryFor(e) != _selectedCategory) {
        return false;
      }
      if (q.isEmpty) return true;
      return e.id.toLowerCase().contains(q) ||
          e.label.toLowerCase().contains(q) ||
          _categoryFor(e).toLowerCase().contains(q);
    }).toList();

    filtered.sort((a, b) {
      int cmp;
      switch (_sortCol) {
        case _EconSortCol.id:
          cmp = a.id.compareTo(b.id);
          break;
        case _EconSortCol.category:
          cmp = _categoryFor(a).compareTo(_categoryFor(b));
          break;
        case _EconSortCol.description:
          cmp = a.label.compareTo(b.label);
          break;
      }
      return _sortAsc ? cmp : -cmp;
    });
    return filtered;
  }

  List<SeriesPoint> get _rangedPoints {
    if (_fullPoints.isEmpty) return const [];
    if (_range.approxMonths <= 0) return _fullPoints;
    final cutoffDate = DateTime.now().subtract(
      Duration(days: _range.approxMonths * 31),
    );
    final cutoff =
        '${cutoffDate.year.toString().padLeft(4, '0')}-${cutoffDate.month.toString().padLeft(2, '0')}-${cutoffDate.day.toString().padLeft(2, '0')}';
    final filtered =
        _fullPoints.where((p) => p.date.compareTo(cutoff) >= 0).toList();
    return filtered.length >= 2 ? filtered : _fullPoints;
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
                            width: math.min(520, constraints.maxWidth * 0.42),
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
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    hintText: 'Filter series ID, category, or description…',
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
                '${rows.length} series',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
              IconButton(
                tooltip: 'Reload FRED series',
                onPressed: _loadSeriesList,
                icon: const Icon(Icons.refresh, size: 18),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
        ),
        SizedBox(
          height: 36,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            itemCount: _categories.length,
            separatorBuilder: (_, _) => const SizedBox(width: 6),
            itemBuilder: (context, idx) {
              final cat = _categories[idx];
              return ChoiceChip(
                label: Text(cat, style: const TextStyle(fontSize: 11)),
                selected: _selectedCategory == cat,
                onSelected: (_) => setState(() => _selectedCategory = cat),
                visualDensity: VisualDensity.compact,
              );
            },
          ),
        ),
        const SizedBox(height: 6),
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
              return InkWell(
                onTap: () => _selectSeries(item),
                child: Container(
                  color: isSelected
                      ? const Color(0xFF1F6FEB).withValues(alpha: 0.18)
                      : Colors.transparent,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 110,
                        child: Text(
                          item.id,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 6),
                      SizedBox(
                        width: 108,
                        child: Text(
                          _categoryFor(item),
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF58A6FF),
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          item.label,
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.ink(0.72),
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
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
    Widget col(String label, _EconSortCol colKey, {double? width}) {
      final active = _sortCol == colKey;
      final child = InkWell(
        onTap: () => _toggleSort(colKey),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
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
      );
      if (width != null) return SizedBox(width: width, child: child);
      return Expanded(child: child);
    }

    return Container(
      color: const Color(0xFF161B22),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          col('Series ID', _EconSortCol.id, width: 110),
          const SizedBox(width: 6),
          col('Category', _EconSortCol.category, width: 108),
          const SizedBox(width: 6),
          col('Description', _EconSortCol.description),
        ],
      ),
    );
  }

  Widget _buildDetailPanel() {
    final sel = _selected;
    if (sel == null) {
      return Center(
        child: Text(
          'Select a FRED series from the table to inspect its historical chart and recent observations.',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.textSecondary),
        ),
      );
    }
    if (_detailLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final pts = _rangedPoints;
    final latest = _fullPoints.isNotEmpty ? _fullPoints.last : null;
    final prior =
        _fullPoints.length >= 2 ? _fullPoints[_fullPoints.length - 2] : null;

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
                      sel.id,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      sel.label,
                      style:
                          TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
              if (latest != null)
                Text(
                  latest.value.toStringAsFixed(2),
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              const SizedBox(width: 8),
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
            children: _EconRangePreset.values.map((r) {
              return ChoiceChip(
                label: Text(r.label, style: const TextStyle(fontSize: 11)),
                selected: _range == r,
                onSelected: (_) => setState(() => _range = r),
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
          _buildChart(pts),
          const SizedBox(height: 12),
          _buildStatsGrid(pts, latest, prior),
          const SizedBox(height: 12),
          if (_fullPoints.isNotEmpty) _buildRecentTable(),
        ],
      ),
    );
  }

  Widget _buildChart(List<SeriesPoint> pts) {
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
          'No observations loaded for this series.',
          style: TextStyle(color: AppColors.textSecondary),
        ),
      );
    }

    const lineColor = Color(0xFF58A6FF);
    final spots = [
      for (int i = 0; i < pts.length; i++) FlSpot(i.toDouble(), pts[i].value),
    ];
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
                return LineTooltipItem(
                  '${pt.date}\n${pt.value.toStringAsFixed(3)}',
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
                reservedSize: 52,
                getTitlesWidget: (v, _) => Text(
                  v.abs() >= 1000
                      ? '${(v / 1000).toStringAsFixed(1)}k'
                      : v.toStringAsFixed(1),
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
              color: lineColor,
              barWidth: 2,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(
                show: true,
                color: lineColor.withValues(alpha: 0.12),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatsGrid(
    List<SeriesPoint> pts,
    SeriesPoint? latest,
    SeriesPoint? prior,
  ) {
    double? lo;
    double? hi;
    for (final p in pts) {
      if (lo == null || p.value < lo) lo = p.value;
      if (hi == null || p.value > hi) hi = p.value;
    }
    final delta = (latest != null && prior != null)
        ? latest.value - prior.value
        : null;

    final items = <(String, String)>[
      ('Latest', latest == null ? '—' : latest.value.toStringAsFixed(3)),
      ('Latest Date', latest?.date ?? '—'),
      ('Prior', prior == null ? '—' : prior.value.toStringAsFixed(3)),
      (
        'Δ vs Prior',
        delta == null
            ? '—'
            : '${delta >= 0 ? '+' : ''}${delta.toStringAsFixed(3)}',
      ),
      ('Range Low', lo == null ? '—' : lo.toStringAsFixed(2)),
      ('Range High', hi == null ? '—' : hi.toStringAsFixed(2)),
      ('Observations', '${_fullPoints.length}'),
    ];

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: items
          .map(
            (e) => Container(
              width: 132,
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

  Widget _buildRecentTable() {
    final recent = _fullPoints.reversed.take(12).toList();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF161B22),
        border: Border.all(color: const Color(0xFF21262D)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Recent Observations',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          for (final pt in recent)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    pt.date,
                    style: TextStyle(fontSize: 12, color: AppColors.ink(0.72)),
                  ),
                  Text(
                    pt.value.toStringAsFixed(3),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
