import 'package:material_ui/material_ui.dart';

import '../engine/factor_engine.dart';
import '../services/factor_dataset_loader.dart';
import '../engine/screener_engine.dart';
import '../services/ticker_universe_store.dart';
import '../services/workspace_context.dart';
import '../theme/app_theme.dart';
import '../widgets/export_menu_button.dart';
import '../models/saved_portfolio.dart';
import '../widgets/portfolio_saver_dialog.dart';
import '../widgets/studio_templates.dart';
import '../models/tool_io_envelope.dart';
import '../services/market_snapshot_service.dart';
import '../widgets/ticker_import_dialog.dart';
import '../widgets/tool_json_io_dialog.dart';

class FundScreenerScreen extends StatefulWidget {
  const FundScreenerScreen({super.key});

  @override
  State<FundScreenerScreen> createState() => _FundScreenerScreenState();
}

class _FundScreenerScreenState extends State<FundScreenerScreen> {
  FactorDataset? _dataset;
  String? _loadError;

  ScreenerSortField _sortBy = ScreenerSortField.sharpe;
  bool _sortAscending = false;
  double _minSharpe = -2.0;
  double _maxDdLimitPct = 100.0;
  double _maxVolLimitPct = 100.0;
  int _minMonths = 12;
  bool _activeOnly = false;
  String _searchQuery = '';

  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _bulkController = TextEditingController();
  final GlobalKey _pageCaptureKey = GlobalKey();
  String _bulkStatus = '';
  List<String> _suggestions = const [];

  WorkspaceContext get _ws => WorkspaceContext.instance;

  @override
  void initState() {
    super.initState();
    _ws.addListener(_onWorkspaceChanged);
    _loadData();
  }

  void _onWorkspaceChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _ws.removeListener(_onWorkspaceChanged);
    _searchController.dispose();
    _bulkController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    try {
      final ds = await loadFactorDatasetFromAssets();
      if (!mounted) return;
      setState(() => _dataset = ds);
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadError = e.toString());
    }
  }

  Future<void> _applyBulkTickers(String raw) async {
    final ds = _dataset;
    if (ds == null) return;
    final tokens = raw
        .replaceAll('+', ' ')
        .split(RegExp(r'[,\s]+'))
        .map((s) => s.trim().toUpperCase())
        .where((s) => s.isNotEmpty)
        .toSet()
        .toList();
    if (tokens.isEmpty) return;

    final res = await TickerUniverseStore.instance.resolveTickers(
      tokens,
      ds.preloadedFunds,
    );
    if (!mounted) return;
    setState(() {
      if (res.found.isNotEmpty) {
        final merged = {
          ..._ws.activeTickers,
          for (final f in res.found) f.ticker,
        }.toList();
        _ws.setActiveTickers(merged, focus: res.found.first.ticker);
        _bulkStatus = 'Added ${res.found.length} fund(s) to universe';
      } else {
        _bulkStatus = 'No matching funds for: ${res.missing.join(', ')}';
      }
    });
  }

  void _onBulkInputChanged(String raw) {
    final tokens = raw.trim().split(RegExp(r'[,\s]+'));
    final lastToken = tokens.isNotEmpty ? tokens.last : '';
    setState(() {
      _suggestions = TickerUniverseStore.instance.searchIndexedTickers(
        lastToken,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Failed to load dataset:\n$_loadError',
            style: const TextStyle(color: AppColors.negative),
          ),
        ),
      );
    }

    final ds = _dataset;
    if (ds == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final asOfYm = _ws.asOfYm;
    final effFactorSeries = trimFactorSeriesAsOf(ds.factorSeries, asOfYm);
    final mktProxy = FactorFund(
      ticker: 'MKT',
      name: 'Broad Market (FF Mkt-RF + RF)',
      returns: [
        for (final pt in effFactorSeries)
          MonthlyReturnPoint(date: pt.date, ret: pt.mktRf + pt.rf),
      ],
    );

    final allFunds = trimFactorFundsAsOf(<FactorFund>[
      ...ds.preloadedFunds,
      ...TickerUniverseStore.instance.importedFunds.where(
        (imp) => !ds.preloadedFunds.any((p) => p.ticker == imp.ticker),
      ),
    ], asOfYm);
    final benchPool = [mktProxy, ...allFunds];
    final benchFund =
        benchPool.where((f) => f.ticker == _ws.benchmarkTicker).firstOrNull ??
        mktProxy;

    final rows = screenAndRankFunds(
      funds: allFunds,
      benchmark: benchFund,
      annualRf: _ws.riskFreeRateAnnual,
      minSharpe: _minSharpe,
      maxDrawdownAbsPct: _maxDdLimitPct,
      maxVolPct: _maxVolLimitPct < 100.0 ? _maxVolLimitPct : null,
      minMonths: _minMonths,
      maxMonths: _ws.dateWindow.months,
      searchQuery: _searchQuery,
      onlyTickers: _activeOnly ? _ws.activeTickers.toSet() : null,
      sortBy: _sortBy,
      sortAscending: _sortAscending,
    );

    return StudioScaffold(
      captureKey: _pageCaptureKey,
      title: 'Fund Screener & Rankings',
      subtitle:
          '${rows.length} of ${allFunds.length} loaded funds passing filters · Benchmark: ${benchFund.ticker} · Sorted by: ${_sortBy.label} (${_sortAscending ? 'Asc' : 'Desc'})',
      jsonIoButton: ToolJsonIoButton(
          toolId: 'fund_screener',
          buildExportEnvelope: () => ToolIoEnvelope.now(
            tool: 'fund_screener',
            dataSnapshotId: MarketSnapshotService.idForFactorFunds(
              [...allFunds, benchFund],
              asOfDate: asOfYm,
            ),
            asOfDate: asOfYm,
            provenance: buildFundsProvenanceSummary(
              [...allFunds, benchFund],
              asOfDate: asOfYm,
            ),
            inputs: {'tickers': _ws.activeTickers},
          ),
          onImportEnvelope: (env) {
            final raw = env.inputs['tickers'];
            if (raw is List) {
              _ws.setActiveTickers(
                raw.map((e) => e.toString().toUpperCase()).toList(),
              );
            }
          },
        ),
        marketDbButton: TickerImportButton(onImported: () => setState(() {})),
        exportButton: ExportMenuButton(
          buildPayload: rows.isEmpty
              ? null
              : () => ExportPayload(
                  baseFileName: 'fund_screener_${_sortBy.name}',
                  pngBoundaryKey: _pageCaptureKey,
                  csvHeaders: const [
                    'Ticker',
                    'QualityScore',
                    'Months',
                    'CAGR_%',
                    'Vol_%',
                    'Sharpe',
                    'Sortino',
                    'Calmar',
                    'MaxDD_%',
                    'Beta',
                    'Alpha_%',
                    'InfoRatio',
                    'UpCapture_%',
                    'DownCapture_%',
                    '1Y_%',
                    '3Y_%',
                    '5Y_%',
                  ],
                  csvRows: [
                    for (final r in rows)
                      [
                        r.ticker,
                        r.qualityScore.toStringAsFixed(0),
                        '${r.months}',
                        (r.cagr * 100).toStringAsFixed(2),
                        (r.annualVol * 100).toStringAsFixed(2),
                        r.sharpe.toStringAsFixed(2),
                        r.sortino.toStringAsFixed(2),
                        r.calmar.toStringAsFixed(2),
                        (r.maxDrawdown * 100).toStringAsFixed(2),
                        r.beta.toStringAsFixed(2),
                        (r.alpha * 100).toStringAsFixed(2),
                        r.infoRatio.toStringAsFixed(2),
                        r.upCapture != null
                            ? (r.upCapture! * 100).toStringAsFixed(1)
                            : '',
                        r.downCapture != null
                            ? (r.downCapture! * 100).toStringAsFixed(1)
                            : '',
                        r.trailing1Y != null
                            ? (r.trailing1Y! * 100).toStringAsFixed(2)
                            : '',
                        r.trailing3Y != null
                            ? (r.trailing3Y! * 100).toStringAsFixed(2)
                            : '',
                        r.trailing5Y != null
                            ? (r.trailing5Y! * 100).toStringAsFixed(2)
                            : '',
                      ],
                  ],
                  jsonPayload: {
                    'sortBy': _sortBy.name,
                    'count': rows.length,
                    'topTicker': rows.first.ticker,
                  },
                ),
        ),
      portfoliosButton: PortfolioPickerButton(
        currentHoldings: () => [
          for (final t in _ws.activeTickers)
            PortfolioHolding(
              ticker: t,
              weightPct: _ws.weightsPct[t] ??
                  (_ws.activeTickers.isEmpty
                      ? 0.0
                      : 100.0 / _ws.activeTickers.length),
            ),
        ],
        currentBenchmark: () => _ws.benchmarkTicker,
        onLoadPortfolio: (pf) async {
          final res = await TickerUniverseStore.instance.resolveTickers(
            pf.holdings.map((h) => h.ticker).toList(),
            ds.preloadedFunds,
          );
          if (!mounted) return;
          final loaded = <String>[];
          final wMap = <String, double>{};
          for (final h in pf.holdings) {
            final sym = h.ticker.toUpperCase();
            if (res.found.any((f) => f.ticker == sym)) {
              loaded.add(sym);
              wMap[sym] = h.weightPct;
            }
          }
          if (loaded.isNotEmpty) {
            _ws.setActiveTickers(loaded, focus: loaded.first, weightsPct: wMap);
          }
        },
      ),
      sidebar: _buildSidebar(allFunds, benchPool, benchFund),
      sections: [
        if (rows.isNotEmpty) _buildLeaderScorecards(rows),
        _buildRankingsTable(rows, benchFund.ticker),
      ],
    );
  }

  Widget _buildSidebar(
    List<FactorFund> allFunds,
    List<FactorFund> benchPool,
    FactorFund benchFund,
  ) {
    final indexed = TickerUniverseStore.instance.indexedCount;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Screener & Filtering Controls',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Filter ticker or fund name...',
                isDense: true,
                prefixIcon: const Icon(Icons.search, size: 18),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 16),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        },
                      )
                    : null,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
              ),
              onChanged: (v) => setState(() => _searchQuery = v),
            ),
            const SizedBox(height: 6),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text(
                'Workspace Basket Only',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
              value: _activeOnly,
              onChanged: (v) => setState(() => _activeOnly = v),
            ),
            const SizedBox(height: 8),
            const Text(
              'Benchmark (for Beta, Alpha & Capture)',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 4),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: benchPool.any((f) => f.ticker == benchFund.ticker)
                  ? benchFund.ticker
                  : benchPool.first.ticker,
              dropdownColor: AppColors.surfaceElevated,
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
              ),
              items: benchPool
                  .map(
                    (f) => DropdownMenuItem(
                      value: f.ticker,
                      child: Text(
                        '${f.ticker} — ${f.name}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) _ws.setBenchmarkTicker(v);
              },
            ),
            const SizedBox(height: 14),
            ParameterSliderGroup(
              title: 'Screening Filters',
              infoText: 'Exclude funds that fall below your minimum Sharpe ratio, exceed your Max Drawdown limit, or lack sufficient history.',
              items: [
                ParameterSliderItem(
                  id: 'minSharpe',
                  label: 'Min Sharpe Ratio',
                  value: _minSharpe,
                  min: -2.0,
                  max: 2.5,
                  divisions: 45,
                  formatValue: (v) => v.toStringAsFixed(1),
                ),
                ParameterSliderItem(
                  id: 'maxDd',
                  label: 'Max Drawdown Limit',
                  value: _maxDdLimitPct,
                  min: 10.0,
                  max: 100.0,
                  divisions: 18,
                  formatValue: (v) => '-${v.toStringAsFixed(0)}%',
                ),
                ParameterSliderItem(
                  id: 'maxVol',
                  label: 'Max Volatility Limit',
                  value: _maxVolLimitPct,
                  min: 5.0,
                  max: 100.0,
                  divisions: 19,
                  formatValue: (v) =>
                      v >= 100.0 ? 'No Cap' : '${v.toStringAsFixed(0)}%',
                ),
                ParameterSliderItem(
                  id: 'minMo',
                  label: 'Min History (Months)',
                  value: _minMonths.toDouble(),
                  min: 6,
                  max: 120,
                  divisions: 19,
                  formatValue: (v) => '${v.toInt()}M',
                ),
              ],
              onChanged: (id, val) => setState(() {
                if (id == 'minSharpe') _minSharpe = val;
                if (id == 'maxDd') _maxDdLimitPct = val;
                if (id == 'maxVol') _maxVolLimitPct = val;
                if (id == 'minMo') _minMonths = val.round();
              }),
            ),
            const SizedBox(height: 12),
            TickerUniverseBar(
              label: 'Load Local Tickers to Screen',
              items: allFunds
                  .map(
                    (f) => UniverseTickerItem(
                      ticker: f.ticker,
                      name: f.name,
                      isActive: _ws.activeTickers.contains(f.ticker),
                      isFocused: f.ticker == _ws.focusTicker,
                    ),
                  )
                  .toList(),
              onSelectTicker: _ws.setFocusTicker,
              bulkController: _bulkController,
              onLoadBulk: _applyBulkTickers,
              onBulkInputChanged: _onBulkInputChanged,
              suggestions: _suggestions,
              indexBadge: indexed > 0
                  ? '$indexed local tickers indexed — type tickers to load & screen'
                  : null,
              bulkStatus: _bulkStatus,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLeaderScorecards(List<FundScreenRow> rows) {
    final bestSharpe = List<FundScreenRow>.from(rows)
      ..sort((a, b) => b.sharpe.compareTo(a.sharpe));
    final bestCagr = List<FundScreenRow>.from(rows)
      ..sort((a, b) => b.cagr.compareTo(a.cagr));
    final bestAlpha = List<FundScreenRow>.from(rows)
      ..sort((a, b) => b.alpha.compareTo(a.alpha));
    final shallowDd = List<FundScreenRow>.from(rows)
      ..sort((a, b) => b.maxDrawdown.compareTo(a.maxDrawdown));

    return ScorecardGrid(
      metrics: [
        ScorecardMetric(
          title: 'Top Sharpe Ratio',
          value:
              '${bestSharpe.first.ticker} (${bestSharpe.first.sharpe.toStringAsFixed(2)})',
          subtitle:
              'CAGR: ${(bestSharpe.first.cagr * 100).toStringAsFixed(2)}%',
          valueColor: AppColors.accent,
        ),
        ScorecardMetric(
          title: 'Highest CAGR',
          value:
              '${bestCagr.first.ticker} (${(bestCagr.first.cagr * 100).toStringAsFixed(2)}%)',
          subtitle:
              'Vol: ${(bestCagr.first.annualVol * 100).toStringAsFixed(2)}%',
          valueColor: AppColors.positive,
        ),
        ScorecardMetric(
          title: 'Highest CAPM Alpha',
          value:
              '${bestAlpha.first.ticker} (${(bestAlpha.first.alpha * 100).toStringAsFixed(2)}%)',
          subtitle: 'Beta: ${bestAlpha.first.beta.toStringAsFixed(2)}',
          valueColor: AppColors.warning,
        ),
        ScorecardMetric(
          title: 'Shallowest Max DD',
          value:
              '${shallowDd.first.ticker} (${(shallowDd.first.maxDrawdown * 100).toStringAsFixed(1)}%)',
          subtitle: '${shallowDd.first.months}M history',
        ),
      ],
    );
  }

  void _onSortColumn(ScreenerSortField field) {
    setState(() {
      if (_sortBy == field) {
        _sortAscending = !_sortAscending;
      } else {
        _sortBy = field;
        _sortAscending =
            field == ScreenerSortField.ticker ||
            field == ScreenerSortField.annualVol ||
            field == ScreenerSortField.beta ||
            field == ScreenerSortField.downCapture;
      }
    });
  }

  int get _sortColumnIndex {
    switch (_sortBy) {
      case ScreenerSortField.ticker:
        return 1;
      case ScreenerSortField.qualityScore:
        return 2;
      case ScreenerSortField.months:
        return 3;
      case ScreenerSortField.cagr:
        return 4;
      case ScreenerSortField.annualVol:
        return 5;
      case ScreenerSortField.sharpe:
        return 6;
      case ScreenerSortField.sortino:
        return 7;
      case ScreenerSortField.calmar:
        return 8;
      case ScreenerSortField.maxDrawdown:
        return 9;
      case ScreenerSortField.beta:
        return 10;
      case ScreenerSortField.alpha:
        return 11;
      case ScreenerSortField.infoRatio:
        return 12;
      case ScreenerSortField.upCapture:
        return 13;
      case ScreenerSortField.downCapture:
        return 14;
      case ScreenerSortField.trailing1Y:
        return 15;
      case ScreenerSortField.trailing3Y:
        return 16;
      case ScreenerSortField.trailing5Y:
        return 17;
    }
  }

  Widget _buildRankingsTable(List<FundScreenRow> rows, String benchTicker) {
    String optPct(double? v) =>
        v == null ? '—' : '${(v * 100).toStringAsFixed(1)}%';
    String optCap(double? v) =>
        v == null ? '—' : '${(v * 100).toStringAsFixed(0)}%';
    return AnalyticsTableCard(
      title: 'Screener Rankings (${rows.length} funds · vs. $benchTicker)',
      infoText: 'Click any column header to sort asc/desc. Quality Score (0–100) averages cross-sectional percentile ranks across Sharpe, Sortino, Calmar, and Alpha. Up/Down Capture >100% / <100% indicates asymmetric upside participation and downside protection.',
      sortColumnIndex: _sortColumnIndex,
      sortAscending: _sortAscending,
      columns: [
        const DataColumn(label: Text('#'), numeric: true),
        DataColumn(
          label: const Text('Ticker'),
          onSort: (_, _) => _onSortColumn(ScreenerSortField.ticker),
        ),
        DataColumn(
          label: const Text('Quality'),
          numeric: true,
          onSort: (_, _) => _onSortColumn(ScreenerSortField.qualityScore),
        ),
        DataColumn(
          label: const Text('Months'),
          numeric: true,
          onSort: (_, _) => _onSortColumn(ScreenerSortField.months),
        ),
        DataColumn(
          label: const Text('CAGR'),
          numeric: true,
          onSort: (_, _) => _onSortColumn(ScreenerSortField.cagr),
        ),
        DataColumn(
          label: const Text('Vol'),
          numeric: true,
          onSort: (_, _) => _onSortColumn(ScreenerSortField.annualVol),
        ),
        DataColumn(
          label: const Text('Sharpe'),
          numeric: true,
          onSort: (_, _) => _onSortColumn(ScreenerSortField.sharpe),
        ),
        DataColumn(
          label: const Text('Sortino'),
          numeric: true,
          onSort: (_, _) => _onSortColumn(ScreenerSortField.sortino),
        ),
        DataColumn(
          label: const Text('Calmar'),
          numeric: true,
          onSort: (_, _) => _onSortColumn(ScreenerSortField.calmar),
        ),
        DataColumn(
          label: const Text('Max DD'),
          numeric: true,
          onSort: (_, _) => _onSortColumn(ScreenerSortField.maxDrawdown),
        ),
        DataColumn(
          label: const Text('Beta'),
          numeric: true,
          onSort: (_, _) => _onSortColumn(ScreenerSortField.beta),
        ),
        DataColumn(
          label: const Text('Alpha'),
          numeric: true,
          onSort: (_, _) => _onSortColumn(ScreenerSortField.alpha),
        ),
        DataColumn(
          label: const Text('IR'),
          numeric: true,
          onSort: (_, _) => _onSortColumn(ScreenerSortField.infoRatio),
        ),
        DataColumn(
          label: const Text('Up Cap'),
          numeric: true,
          onSort: (_, _) => _onSortColumn(ScreenerSortField.upCapture),
        ),
        DataColumn(
          label: const Text('Dn Cap'),
          numeric: true,
          onSort: (_, _) => _onSortColumn(ScreenerSortField.downCapture),
        ),
        DataColumn(
          label: const Text('1Y'),
          numeric: true,
          onSort: (_, _) => _onSortColumn(ScreenerSortField.trailing1Y),
        ),
        DataColumn(
          label: const Text('3Y'),
          numeric: true,
          onSort: (_, _) => _onSortColumn(ScreenerSortField.trailing3Y),
        ),
        DataColumn(
          label: const Text('5Y'),
          numeric: true,
          onSort: (_, _) => _onSortColumn(ScreenerSortField.trailing5Y),
        ),
        const DataColumn(label: Text('Workspace')),
      ],
      rows: [
        for (int i = 0; i < rows.length; i++)
          (() {
            final r = rows[i];
            final inWs = _ws.activeTickers.contains(r.ticker);
            return DataRow(
              cells: [
                DataCell(Text('${i + 1}')),
                DataCell(
                  Text(
                    r.ticker,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                DataCell(
                  Text(
                    r.qualityScore.toStringAsFixed(0),
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: r.qualityScore >= 70
                          ? AppColors.positive
                          : (r.qualityScore <= 30
                                ? AppColors.negative
                                : AppColors.textPrimary),
                    ),
                  ),
                ),
                DataCell(Text('${r.months}')),
                DataCell(
                  Text(
                    '${(r.cagr * 100).toStringAsFixed(2)}%',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: r.cagr >= 0
                          ? AppColors.positive
                          : AppColors.negative,
                    ),
                  ),
                ),
                DataCell(Text('${(r.annualVol * 100).toStringAsFixed(2)}%')),
                DataCell(
                  Text(
                    r.sharpe.toStringAsFixed(2),
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.accent,
                    ),
                  ),
                ),
                DataCell(Text(r.sortino.toStringAsFixed(2))),
                DataCell(Text(r.calmar.toStringAsFixed(2))),
                DataCell(
                  Text(
                    '${(r.maxDrawdown * 100).toStringAsFixed(1)}%',
                    style: const TextStyle(color: AppColors.negative),
                  ),
                ),
                DataCell(Text(r.beta.toStringAsFixed(2))),
                DataCell(
                  Text(
                    '${r.alpha >= 0 ? '+' : ''}${(r.alpha * 100).toStringAsFixed(2)}%',
                    style: TextStyle(
                      color: r.alpha >= 0
                          ? AppColors.positive
                          : AppColors.negative,
                    ),
                  ),
                ),
                DataCell(
                  Text(
                    r.infoRatio.toStringAsFixed(2),
                    style: TextStyle(
                      color: r.infoRatio >= 0.3
                          ? AppColors.positive
                          : AppColors.textSecondary,
                    ),
                  ),
                ),
                DataCell(Text(optCap(r.upCapture))),
                DataCell(
                  Text(
                    optCap(r.downCapture),
                    style: TextStyle(
                      color: (r.downCapture != null && r.downCapture! < 0.85)
                          ? AppColors.positive
                          : AppColors.textPrimary,
                    ),
                  ),
                ),
                DataCell(Text(optPct(r.trailing1Y))),
                DataCell(Text(optPct(r.trailing3Y))),
                DataCell(Text(optPct(r.trailing5Y))),
                DataCell(
                  inWs
                      ? const Text(
                          'Active',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.positive,
                            fontWeight: FontWeight.w600,
                          ),
                        )
                      : TextButton(
                          onPressed: () {
                            _ws.setActiveTickers([
                              ..._ws.activeTickers,
                              r.ticker,
                            ], focus: r.ticker);
                          },
                          child: const Text('+ Add'),
                        ),
                ),
              ],
            );
          })(),
      ],
    );
  }
}
