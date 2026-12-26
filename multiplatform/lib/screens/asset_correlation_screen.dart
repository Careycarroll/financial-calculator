import 'package:material_ui/material_ui.dart';

import '../engine/factor_engine.dart';
import '../services/factor_dataset_loader.dart';
import '../engine/screener_engine.dart';
import '../services/ticker_universe_store.dart';
import '../services/workspace_context.dart';
import '../theme/app_theme.dart';
import '../widgets/customizable_dashboard_grid.dart';
import '../widgets/export_menu_button.dart';
import '../widgets/factor_charts.dart';
import '../widgets/template_charts.dart';
import '../models/saved_portfolio.dart';
import '../widgets/portfolio_saver_dialog.dart';
import '../widgets/studio_templates.dart';
import '../models/tool_io_envelope.dart';
import '../services/market_snapshot_service.dart';
import '../widgets/ticker_import_dialog.dart';
import '../widgets/tool_json_io_dialog.dart';

class AssetCorrelationScreen extends StatefulWidget {
  const AssetCorrelationScreen({super.key});

  @override
  State<AssetCorrelationScreen> createState() => _AssetCorrelationScreenState();
}

class _AssetCorrelationScreenState extends State<AssetCorrelationScreen> {
  FactorDataset? _dataset;
  String? _loadError;

  final TextEditingController _bulkController = TextEditingController();
  final GlobalKey _pageCaptureKey = GlobalKey();
  String _bulkStatus = '';
  List<String> _suggestions = const [];

  CorrelationRegime _regime = CorrelationRegime.all;
  bool _clusterOrder = true;
  int _rollingWindow = 24;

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
    final fundMap = {for (final f in allFunds) f.ticker: f};
    final benchFund = fundMap[_ws.benchmarkTicker] ?? mktProxy;
    final activeFunds = _ws.activeTickers
        .map((t) => fundMap[t])
        .whereType<FactorFund>()
        .toList();

    CorrelationBreakdownResult? corrRes;
    String? corrErr;
    try {
      corrRes = computeCorrelationBreakdown(
        activeFunds,
        benchmark: benchFund,
        regime: _regime,
        clusterOrder: _clusterOrder,
        rollingWindowMonths: _rollingWindow,
        maxMonths: _ws.dateWindow.months,
      );
    } catch (e) {
      corrErr = e.toString();
    }

    return StudioScaffold(
      captureKey: _pageCaptureKey,
      title: 'Asset Correlation Matrix',
      subtitle: corrRes == null
          ? 'Select at least 2 active tickers'
          : '${corrRes.tickers.length} assets · ${corrRes.sampleMonths}/${corrRes.fullSampleMonths}M (${_regime.label}) · ENB: ${corrRes.effectiveBets.toStringAsFixed(1)}',
      jsonIoButton: ToolJsonIoButton(
        toolId: 'asset_correlation',
        buildExportEnvelope: () => ToolIoEnvelope.now(
          tool: 'asset_correlation',
          dataSnapshotId: MarketSnapshotService.idForFactorFunds(
            [...activeFunds, benchFund],
            asOfDate: asOfYm,
          ),
          asOfDate: asOfYm,
          provenance: buildFundsProvenanceSummary(
            [...activeFunds, benchFund],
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
          buildPayload: corrRes == null
              ? null
              : () => ExportPayload(
                  baseFileName: 'asset_correlation_matrix',
                  pngBoundaryKey: _pageCaptureKey,
                  csvHeaders: ['Ticker', ...corrRes!.tickers],
                  csvRows: [
                    for (int i = 0; i < corrRes.tickers.length; i++)
                      [
                        corrRes.tickers[i],
                        for (int j = 0; j < corrRes.tickers.length; j++)
                          corrRes.corrMatrix[i][j].toStringAsFixed(3),
                      ],
                  ],
                  jsonPayload: {
                    'tickers': corrRes.tickers,
                    'regime': _regime.name,
                    'sampleMonths': corrRes.sampleMonths,
                    'effectiveBets': corrRes.effectiveBets,
                    'avgPairwiseCorr': corrRes.avgPairwiseCorr,
                    'correlationMatrix': corrRes.corrMatrix,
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
        if (corrErr != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                corrErr,
                style: const TextStyle(color: AppColors.negative),
              ),
            ),
          )
        else if (corrRes != null) ...[
          _buildScorecards(corrRes),
          CustomizableDashboardGrid(
            storageKey: 'asset_correlation_main',
            items: [
              DashboardItem(
                id: 'corr_heatmap',
                title: 'Pairwise Asset Correlation Heatmap',
                defaultFullWidth: true,
                defaultRows: 9,
                canAutoFit: true,
                child: ChartCard(
                  title:
                      'Pairwise Asset Correlation Heatmap (${corrRes.sampleMonths}M · ${_regime.label})',
                  infoText: 'Values range from -1.0 (inverse movement) to +1.0 (lockstep). Toggle Regime to inspect how correlations tighten in down/stress months, and enable Similarity Clustering to group co-moving assets together.',
                  child: CorrelationHeatmapGrid(
                    labels: corrRes.tickers,
                    matrix: corrRes.corrMatrix,
                  ),
                ),
              ),
              if (corrRes.rollingDates.length >= 2)
                DashboardItem(
                  id: 'corr_rolling_drift',
                  title: 'Rolling Correlation Drift',
                  defaultFullWidth: true,
                  defaultRows: 10,
                  preferredAspectRatio: 2.5,
                  child: ChartCard(
                    title: 'Rolling ${_rollingWindow}M Correlation Drift',
                    infoText: 'Tracks how the basket average correlation and its best/worst pairs evolved over time. Spikes indicate macro regimes where diversification compressed.',
                    child: MultiSeriesLineChart(
                      unitSuffix: '',
                      series: [
                        OverlayLineSeries(
                          label: 'Basket Avg',
                          color: AppColors.accent,
                          dates: corrRes.rollingDates,
                          values: corrRes.rollingAvgCorr,
                        ),
                        if (corrRes.rollingBestPairCorr.length ==
                                corrRes.rollingDates.length &&
                            corrRes.bestPairLabel != null)
                          OverlayLineSeries(
                            label: 'Best (${corrRes.bestPairLabel})',
                            color: AppColors.positive,
                            dates: corrRes.rollingDates,
                            values: corrRes.rollingBestPairCorr,
                          ),
                        if (corrRes.rollingWorstPairCorr.length ==
                                corrRes.rollingDates.length &&
                            corrRes.worstPairLabel != null)
                          OverlayLineSeries(
                            label: 'Highest (${corrRes.worstPairLabel})',
                            color: AppColors.negative,
                            dates: corrRes.rollingDates,
                            values: corrRes.rollingWorstPairCorr,
                          ),
                      ],
                    ),
                  ),
                ),
              DashboardItem(
                id: 'corr_low_pairs',
                title: 'Best Diversifier Pairs',
                defaultSpan: 6,
                defaultRows: 7,
                canAutoFit: true,
                child: _buildPairsTable(
                  'Best Diversifier Pairs (Lowest Correlation)',
                  corrRes.lowestPairs,
                  positiveForLow: true,
                ),
              ),
              DashboardItem(
                id: 'corr_high_pairs',
                title: 'Most Redundant Pairs',
                defaultSpan: 6,
                defaultRows: 7,
                canAutoFit: true,
                child: _buildPairsTable(
                  'Most Redundant Pairs (Highest Correlation)',
                  corrRes.highestPairs,
                  positiveForLow: false,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildSidebar(List<FactorFund> allFunds) {
    final indexed = TickerUniverseStore.instance.indexedCount;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text(
                  'Market Regime',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(width: 5),
                const InfoBubbleIcon(
                  title: 'Regime Correlation',
                  message: 'All Months measures full-sample correlation. Down/Stress regimes filter for months when the benchmark declined or fell into its worst 25%, revealing whether diversifiers hold up in selloffs.',
                  size: 13,
                ),
              ],
            ),
            const SizedBox(height: 4),
            DropdownButtonFormField<CorrelationRegime>(
              isExpanded: true,
              initialValue: _regime,
              dropdownColor: AppColors.surfaceElevated,
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
              ),
              items: CorrelationRegime.values
                  .map((r) => DropdownMenuItem(value: r, child: Text(r.label)))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _regime = v);
              },
            ),
            const SizedBox(height: 10),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text(
                'Cluster by Similarity',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
              value: _clusterOrder,
              onChanged: (v) => setState(() => _clusterOrder = v),
            ),
            const SizedBox(height: 6),
            const Text(
              'Rolling Correlation Window',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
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
              label: 'Correlation Basket (min 2 assets)',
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
              onRemoveTicker: _ws.activeTickers.length > 2
                  ? _ws.removeActiveTicker
                  : null,
              onSelectAll: () {
                _ws.setActiveTickers(
                  allFunds.map((f) => f.ticker).toList(),
                  focus: _ws.focusTicker,
                );
              },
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

  Widget _buildScorecards(CorrelationBreakdownResult res) {
    final low = res.lowestPairs.isNotEmpty ? res.lowestPairs.first : null;
    final high = res.highestPairs.isNotEmpty ? res.highestPairs.first : null;

    return ScorecardGrid(
      metrics: [
        ScorecardMetric(
          title: 'Effective Bets (ENB)',
          value:
              '${res.effectiveBets.toStringAsFixed(1)} / ${res.tickers.length}',
          subtitle: 'Eigenvalue-entropy independence',
          valueColor: res.effectiveBets >= res.tickers.length * 0.65
              ? AppColors.positive
              : AppColors.accent,
          infoText: 'Effective Number of Bets (ENB) uses correlation matrix eigenvalue entropy to measure how many truly independent risk drivers exist in your basket.',
        ),
        ScorecardMetric(
          title: 'Average Pairwise Corr',
          value: res.avgPairwiseCorr.toStringAsFixed(2),
          subtitle: '${res.sampleMonths}M (${_regime.label})',
          valueColor: res.avgPairwiseCorr < 0.4
              ? AppColors.positive
              : AppColors.accent,
          infoText: 'Lower average pairwise correlation (< 0.40) means stronger portfolio-level diversification.',
        ),
        if (low != null)
          ScorecardMetric(
            title: 'Best Diversifier Pair',
            value: '${low.assetA} / ${low.assetB}',
            subtitle: 'Correlation: ${low.correlation.toStringAsFixed(2)}',
            valueColor: AppColors.positive,
          ),
        if (high != null)
          ScorecardMetric(
            title: 'Most Redundant Pair',
            value: '${high.assetA} / ${high.assetB}',
            subtitle: 'Correlation: ${high.correlation.toStringAsFixed(2)}',
            valueColor: high.correlation > 0.85
                ? AppColors.negative
                : AppColors.warning,
          ),
      ],
    );
  }

  Widget _buildPairsTable(
    String title,
    List<CorrelationPairRow> pairs, {
    required bool positiveForLow,
  }) {
    final showDelta = _regime != CorrelationRegime.all;
    return AnalyticsTableCard(
      title: title,
      columns: [
        const DataColumn(label: Text('Pair')),
        const DataColumn(label: Text('Corr'), numeric: true),
        if (showDelta) const DataColumn(label: Text('vs. All'), numeric: true),
      ],
      rows: pairs.map((p) {
        final col = positiveForLow
            ? (p.correlation <= 0.25 ? AppColors.positive : AppColors.accent)
            : (p.correlation >= 0.85 ? AppColors.negative : AppColors.warning);
        final delta = p.fullSampleCorrelation != null
            ? p.correlation - p.fullSampleCorrelation!
            : null;
        return DataRow(
          cells: [
            DataCell(
              Text(
                '${p.assetA} × ${p.assetB}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            DataCell(
              Text(
                p.correlation.toStringAsFixed(3),
                style: TextStyle(fontWeight: FontWeight.w700, color: col),
              ),
            ),
            if (showDelta)
              DataCell(
                Text(
                  delta == null
                      ? '—'
                      : '${delta >= 0 ? '+' : ''}${delta.toStringAsFixed(2)}',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: delta != null && delta > 0.10
                        ? AppColors.negative
                        : (delta != null && delta < -0.10
                              ? AppColors.positive
                              : AppColors.textSecondary),
                  ),
                ),
              ),
          ],
        );
      }).toList(),
    );
  }
}
