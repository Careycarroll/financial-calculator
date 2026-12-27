import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../engine/factor_engine.dart';
import '../services/factor_dataset_loader.dart';
import '../engine/portfolio_backtest_engine.dart';
import '../engine/tail_risk_engine.dart';
import '../engine/timeseries_engine.dart';
import '../services/ticker_universe_store.dart';
import '../services/workspace_context.dart';
import '../theme/app_theme.dart';
import '../widgets/backtest_charts.dart';
import '../widgets/customizable_dashboard_grid.dart';
import '../widgets/export_menu_button.dart';
import '../widgets/factor_charts.dart';
import '../widgets/fx_decomposition_card.dart';
import '../models/saved_portfolio.dart';
import '../widgets/portfolio_saver_dialog.dart';
import '../widgets/studio_templates.dart';
import '../widgets/tail_risk_advanced_card.dart';
import '../models/tool_io_envelope.dart';
import '../services/market_snapshot_service.dart';
import '../widgets/ticker_import_dialog.dart';
import '../widgets/tool_json_io_dialog.dart';

class AssetAnalyticsScreen extends StatefulWidget {
  const AssetAnalyticsScreen({super.key});

  @override
  State<AssetAnalyticsScreen> createState() => _AssetAnalyticsScreenState();
}

class _AssetAnalyticsScreenState extends State<AssetAnalyticsScreen> {
  FactorDataset? _dataset;
  String? _loadError;
  int _rollingWindow = 24;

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
        final foundTickers = res.found.map((f) => f.ticker).toList();
        _ws.setActiveTickers(foundTickers, focus: foundTickers.first);
        _bulkStatus = 'Loaded ${res.found.length} ticker(s)';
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
            style: TextStyle(color: AppColors.negative),
          ),
        ),
      );
    }
    final ds = _dataset;
    if (ds == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final asOfYm = _ws.asOfYm;
    final allFunds = trimFactorFundsAsOf(<FactorFund>[
      ...ds.preloadedFunds,
      ...TickerUniverseStore.instance.importedFunds.where(
        (imp) => !ds.preloadedFunds.any((p) => p.ticker == imp.ticker),
      ),
    ], asOfYm);
    final fundMap = {for (final f in allFunds) f.ticker: f};
    final activeFunds = _ws.activeTickers
        .map((t) => fundMap[t])
        .whereType<FactorFund>()
        .toList();

    TimeSeriesWorkbenchResult? res;
    String? err;
    try {
      res = computeTimeSeriesWorkbench(
        funds: activeFunds,
        focusTicker: _ws.focusTicker,
        rollingWindowMonths: _rollingWindow,
        annualRf: _ws.riskFreeRateAnnual,
        maxMonths: _ws.dateWindow.months,
      );
    } catch (e) {
      err = e.toString();
    }

    final alignedAssetReturns = <List<double>>[];
    final alignedWeights = <double>[];
    List<double> focusReturns = const [];
    if (res != null) {
      final dateKeys = res.dates;
      for (final f in activeFunds) {
        final byDate = {for (final r in f.returns) r.date: r.ret};
        final series = [for (final d in dateKeys) byDate[d] ?? 0.0];
        alignedAssetReturns.add(series);
        alignedWeights.add(
          _ws.weightsPct[f.ticker] ??
              (activeFunds.isEmpty ? 0.0 : 100.0 / activeFunds.length),
        );
        if (f.ticker == res.focusTicker) {
          focusReturns = series;
        }
      }
      if (focusReturns.isEmpty && alignedAssetReturns.isNotEmpty) {
        focusReturns = alignedAssetReturns.first;
      }
    }

    return StudioScaffold(
      captureKey: _pageCaptureKey,
      title: 'Time-Series & Tail-Risk Workbench',
      subtitle: res == null
          ? 'Select at least 1 active ticker'
          : '${res.tickers.length} assets · ${res.dates.length}M aligned · Rolling ${res.rollingWindowMonths}M',
      jsonIoButton: ToolJsonIoButton(
        toolId: 'asset_analytics',
        buildExportEnvelope: () => ToolIoEnvelope.now(
          tool: 'asset_analytics',
          dataSnapshotId: MarketSnapshotService.idForFactorFunds(
            activeFunds,
            asOfDate: asOfYm,
          ),
          asOfDate: asOfYm,
          provenance: buildFundsProvenanceSummary(activeFunds, asOfDate: asOfYm),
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
          buildPayload: res == null
              ? null
              : () => ExportPayload(
                  baseFileName: 'tail_risk_timeseries',
                  pngBoundaryKey: _pageCaptureKey,
                  csvHeaders: const [
                    'Ticker',
                    'CAGR_%',
                    'Vol_%',
                    'Skew',
                    'ExcessKurt',
                    'VaR95_M_%',
                    'CVaR95_M_%',
                    'Omega',
                    'Ulcer',
                    'WinRate_%',
                  ],
                  csvRows: [
                    for (final r in res!.tailRiskRows)
                      [
                        r.ticker,
                        (r.cagr * 100).toStringAsFixed(2),
                        (r.annualVol * 100).toStringAsFixed(2),
                        r.skewness.toStringAsFixed(2),
                        r.excessKurtosis.toStringAsFixed(2),
                        (r.var95Monthly * 100).toStringAsFixed(2),
                        (r.cvar95Monthly * 100).toStringAsFixed(2),
                        r.omegaRatio.toStringAsFixed(2),
                        r.ulcerIndex.toStringAsFixed(2),
                        r.winRatePct.toStringAsFixed(1),
                      ],
                  ],
                  jsonPayload: {
                    'tickers': res.tickers,
                    'rollingWindow': res.rollingWindowMonths,
                    if (focusReturns.length >= 5)
                      'cornishFisher95': () {
                        final cf = computeCornishFisherVar(focusReturns);
                        return {
                          'focusTicker': res!.focusTicker,
                          'gaussianVar': cf.gaussianVar,
                          'cornishFisherVar': cf.cornishFisherVar,
                          'historicalVar': cf.historicalVar,
                          'historicalCvar': cf.historicalCvar,
                          'cfMonotonic': cf.cfMonotonic,
                          'lag1AbsAutocorr': cf.moments.lag1AbsAutocorr,
                        };
                      }(),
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
      sidebar: _buildSidebar(allFunds),
      sections: [
        if (err != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                err,
                style: TextStyle(color: AppColors.negative),
              ),
            ),
          )
        else if (res != null)
          CustomizableDashboardGrid(
            storageKey: 'asset_analytics_main',
            items: [
              DashboardItem(
                id: 'aa_tail_risk_table',
                title: 'Tail Risk & Distribution Summary',
                defaultFullWidth: true,
                defaultRows: 8,
                canAutoFit: true,
                child: _buildTailRiskTable(res),
              ),
              if (res.rollingDates.length >= 2) ...[
                DashboardItem(
                  id: 'aa_rolling_ret_card',
                  title: 'Rolling Annualized Return (%)',
                  defaultSpan: 6,
                  defaultRows: 10,
                  preferredAspectRatio: 1.9,
                  child: ChartCard(
                    title:
                        'Rolling ${res.rollingWindowMonths}M Annualized Return (%)',
                    child: MultiSeriesLineChart(
                      storageId: 'aa_rolling_ret',
                      unitSuffix: '%',
                      series: [
                        for (int i = 0; i < res.rollingSeries.length; i++)
                          OverlayLineSeries(
                            label: res.rollingSeries[i].ticker,
                            color: paletteColor(i),
                            dates: res.rollingDates,
                            values: res.rollingSeries[i].rollingReturnPct,
                          ),
                      ],
                    ),
                  ),
                ),
                DashboardItem(
                  id: 'aa_rolling_vol_card',
                  title: 'Rolling Annualized Volatility (%)',
                  defaultSpan: 6,
                  defaultRows: 10,
                  preferredAspectRatio: 1.9,
                  child: ChartCard(
                    title:
                        'Rolling ${res.rollingWindowMonths}M Annualized Volatility (%)',
                    child: MultiSeriesLineChart(
                      storageId: 'aa_rolling_vol',
                      unitSuffix: '%',
                      series: [
                        for (int i = 0; i < res.rollingSeries.length; i++)
                          OverlayLineSeries(
                            label: res.rollingSeries[i].ticker,
                            color: paletteColor(i),
                            dates: res.rollingDates,
                            values: res.rollingSeries[i].rollingVolPct,
                          ),
                      ],
                    ),
                  ),
                ),
                DashboardItem(
                  id: 'aa_rolling_sharpe_card',
                  title: 'Rolling Sharpe Ratio',
                  defaultSpan: 6,
                  defaultRows: 10,
                  preferredAspectRatio: 1.9,
                  child: ChartCard(
                    title: 'Rolling ${res.rollingWindowMonths}M Sharpe Ratio',
                    child: MultiSeriesLineChart(
                      storageId: 'aa_rolling_sharpe',
                      unitSuffix: '',
                      series: [
                        for (int i = 0; i < res.rollingSeries.length; i++)
                          OverlayLineSeries(
                            label: res.rollingSeries[i].ticker,
                            color: paletteColor(i),
                            dates: res.rollingDates,
                            values: res.rollingSeries[i].rollingSharpe,
                          ),
                      ],
                    ),
                  ),
                ),
              ],
              DashboardItem(
                id: 'aa_ret_hist_card',
                title: 'Monthly Return Distribution',
                defaultSpan: res.rollingDates.length >= 2 ? 6 : 12,
                defaultRows: 10,
                preferredAspectRatio: 1.9,
                child: ChartCard(
                  title: 'Monthly Return Distribution — ${res.focusTicker} (%)',
                  infoText: 'Histogram of monthly returns for the focused ticker (click any chip in the sidebar to switch focus).',
                  child: ReturnHistogramChart(
                    storageId: 'aa_ret_hist',
                    bins: _buildHistogramBins(res.focusMonthlyReturnsPct),
                  ),
                ),
              ),
              DashboardItem(
                id: 'aa_advanced_tail_risk',
                title: 'Advanced Tail Risk (CF / Bootstrap / Copula)',
                defaultFullWidth: true,
                defaultRows: 12,
                canAutoFit: true,
                child: TailRiskAdvancedCard(
                  focusTicker: res.focusTicker,
                  focusReturns: focusReturns,
                  assetTickers: res.tickers,
                  alignedAssetReturns: alignedAssetReturns,
                  assetWeights: alignedWeights,
                ),
              ),
              if (res.dates.length >= 2 && focusReturns.length == res.dates.length)
                DashboardItem(
                  id: 'aa_fx_decomp',
                  title: 'Multi-Currency & FX-Hedged Decomposition',
                  defaultFullWidth: true,
                  defaultRows: 9,
                  canAutoFit: true,
                  child: FxDecompositionCard(
                    title: 'FX Decomposition — ${res.focusTicker}',
                    assetReturns: [
                      for (int i = 0; i < res.dates.length; i++)
                        (date: res.dates[i], ret: focusReturns[i]),
                    ],
                  ),
                ),
            ],
          ),
      ],
    );
  }

  List<HistogramBin> _buildHistogramBins(List<double> valuesPct) {
    if (valuesPct.isEmpty) return const [];
    final minV = valuesPct.reduce(math.min);
    final maxV = valuesPct.reduce(math.max);
    final span = math.max(1.0, maxV - minV);
    const numBins = 12;
    final step = span / numBins;
    final counts = List<int>.filled(numBins, 0);
    for (final v in valuesPct) {
      final idx = ((v - minV) / step).floor().clamp(0, numBins - 1);
      counts[idx]++;
    }
    return [
      for (int i = 0; i < numBins; i++)
        HistogramBin(
          label: '${(minV + i * step).toStringAsFixed(1)}%',
          count: counts[i],
          midpointPct: minV + (i + 0.5) * step,
        ),
    ];
  }

  Widget _buildSidebar(List<FactorFund> allFunds) {
    final indexed = TickerUniverseStore.instance.indexedCount;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Rolling Window',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [12, 24, 36].map((w) {
                return ChoiceChip(
                  label: Text('${w}M'),
                  selected: _rollingWindow == w,
                  onSelected: (_) => setState(() => _rollingWindow = w),
                );
              }).toList(),
            ),
            const SizedBox(height: 14),
            TickerUniverseBar(
              label: 'Active Assets (tap to focus histogram)',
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
              onRemoveTicker: _ws.activeTickers.length > 1
                  ? _ws.removeActiveTicker
                  : null,
              bulkController: _bulkController,
              onLoadBulk: _applyBulkTickers,
              onBulkInputChanged: _onBulkInputChanged,
              suggestions: _suggestions,
              indexBadge: indexed > 0
                  ? '$indexed local tickers indexed — type any ticker to search & load'
                  : null,
              bulkStatus: _bulkStatus,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTailRiskTable(TimeSeriesWorkbenchResult res) {
    return AnalyticsTableCard(
      title: 'Tail-Risk & Higher-Moment Diagnostics',
      infoText: 'Skewness < 0 indicates left-tail crash risk. Excess Kurtosis > 0 indicates fat tails. VaR/CVaR 95% show worst-5% monthly tail thresholds; Ulcer Index measures depth and duration of drawdowns.',
      columns: const [
        DataColumn(label: Text('Ticker')),
        DataColumn(label: Text('CAGR'), numeric: true),
        DataColumn(label: Text('Vol'), numeric: true),
        DataColumn(label: Text('Skew'), numeric: true),
        DataColumn(label: Text('Kurt'), numeric: true),
        DataColumn(label: Text('VaR 95%'), numeric: true),
        DataColumn(label: Text('CVaR 95%'), numeric: true),
        DataColumn(label: Text('Omega'), numeric: true),
        DataColumn(label: Text('Ulcer'), numeric: true),
        DataColumn(label: Text('Win %'), numeric: true),
        DataColumn(label: Text('Best M'), numeric: true),
        DataColumn(label: Text('Worst M'), numeric: true),
      ],
      rows: res.tailRiskRows.map((r) {
        return DataRow(
          cells: [
            DataCell(
              Text(
                r.ticker,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            DataCell(Text('${(r.cagr * 100).toStringAsFixed(2)}%')),
            DataCell(Text('${(r.annualVol * 100).toStringAsFixed(2)}%')),
            DataCell(
              Text(
                r.skewness.toStringAsFixed(2),
                style: TextStyle(
                  color: r.skewness < -0.3
                      ? AppColors.negative
                      : AppColors.textPrimary,
                ),
              ),
            ),
            DataCell(Text(r.excessKurtosis.toStringAsFixed(2))),
            DataCell(
              Text(
                '${(r.var95Monthly * 100).toStringAsFixed(1)}%',
                style: TextStyle(color: AppColors.warning),
              ),
            ),
            DataCell(
              Text(
                '${(r.cvar95Monthly * 100).toStringAsFixed(1)}%',
                style: TextStyle(
                  color: AppColors.negative,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            DataCell(Text(r.omegaRatio.toStringAsFixed(2))),
            DataCell(Text(r.ulcerIndex.toStringAsFixed(2))),
            DataCell(Text('${r.winRatePct.toStringAsFixed(0)}%')),
            DataCell(
              Text(
                '+${(r.bestMonth * 100).toStringAsFixed(1)}%',
                style: TextStyle(color: AppColors.positive),
              ),
            ),
            DataCell(
              Text(
                '${(r.worstMonth * 100).toStringAsFixed(1)}%',
                style: TextStyle(color: AppColors.negative),
              ),
            ),
          ],
        );
      }).toList(),
    );
  }
}
