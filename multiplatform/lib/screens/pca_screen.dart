import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../engine/factor_engine.dart';
import '../services/factor_dataset_loader.dart';
import '../engine/pca_engine.dart';
import '../models/saved_portfolio.dart';
import '../services/ticker_universe_store.dart';
import '../services/workspace_context.dart';
import '../theme/app_theme.dart';
import '../widgets/customizable_dashboard_grid.dart';
import '../widgets/export_menu_button.dart';
import '../widgets/pca_charts.dart';
import '../widgets/portfolio_saver_dialog.dart';
import '../widgets/studio_templates.dart';
import '../widgets/template_charts.dart';
import '../models/tool_io_envelope.dart';
import '../services/market_snapshot_service.dart';
import '../widgets/ticker_import_dialog.dart';
import '../widgets/tool_json_io_dialog.dart';

class PcaScreen extends StatefulWidget {
  const PcaScreen({super.key});

  @override
  State<PcaScreen> createState() => _PcaScreenState();
}

class _PcaScreenState extends State<PcaScreen> {
  FactorDataset? _dataset;
  String? _loadError;
  PcaMatrixMode _mode = PcaMatrixMode.correlation;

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
        _bulkStatus =
            'Loaded ${res.found.length} fund${res.found.length == 1 ? '' : 's'}'
            '${res.missing.isNotEmpty ? ' · Not found: ${res.missing.join(', ')}' : ''}';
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

    PcaResult? pca;
    String? pcaError;
    try {
      pca = runPrincipalComponentAnalysis(
        activeFunds,
        mode: _mode,
        maxMonths: _ws.dateWindow.months,
      );
    } catch (e) {
      pcaError = e.toString();
    }

    return StudioScaffold(
      captureKey: _pageCaptureKey,
      title: 'PCA & Eigen-Portfolio Studio',
      subtitle:
          'Jacobi eigendecomposition · Matrix: ${_mode == PcaMatrixMode.correlation ? 'Correlation' : 'Covariance'} · Window: ${_ws.dateWindow.label}',
      jsonIoButton: ToolJsonIoButton(
          toolId: 'pca',
          buildExportEnvelope: () => ToolIoEnvelope.now(
            tool: 'pca',
            dataSnapshotId: MarketSnapshotService.idForFactorFunds(
              activeFunds,
              asOfDate: asOfYm,
            ),
            asOfDate: asOfYm,
            provenance: buildFundsProvenanceSummary(
              activeFunds,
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
          buildPayload: pca == null
              ? null
              : () => ExportPayload(
                  baseFileName:
                      'pca_${_mode.name}_${pca!.tickers.length}assets',
                  pngBoundaryKey: _pageCaptureKey,
                  csvHeaders: [
                    'Asset',
                    for (int c = 0; c < pca.tickers.length; c++)
                      'PC${c + 1}_Loading',
                  ],
                  csvRows: [
                    for (int r = 0; r < pca.tickers.length; r++)
                      [
                        pca.tickers[r],
                        for (int c = 0; c < pca.tickers.length; c++)
                          pca.loadings[r][c].toStringAsFixed(4),
                      ],
                  ],
                  jsonPayload: {
                    'mode': _mode.name,
                    'sampleMonths': pca.sampleMonths,
                    'tickers': pca.tickers,
                    'eigenvalues': pca.eigenvalues,
                    'varianceRatios': pca.varianceRatios,
                    'cumulativeRatios': pca.cumulativeRatios,
                    'kaiserCount': pca.kaiserCount,
                  },
                ),
        ),
        portfoliosButton: PortfolioPickerButton(
          currentHoldings: () {
            final eq = _ws.activeTickers.isEmpty
                ? 100.0
                : 100.0 / _ws.activeTickers.length;
            return _ws.activeTickers
                .map((t) => PortfolioHolding(ticker: t, weightPct: eq))
                .toList();
          },
          currentBenchmark: () => _ws.benchmarkTicker,
          onLoadPortfolio: (pf) async {
            final res = await TickerUniverseStore.instance.resolveTickers(
              pf.holdings.map((h) => h.ticker).toList(),
              ds.preloadedFunds,
            );
            if (!mounted) return;
            final loaded = res.found.map((f) => f.ticker).toList();
            if (loaded.isNotEmpty) {
              _ws.setActiveTickers(loaded, focus: loaded.first);
            }
          },
        ),
      sidebar: _buildSidebar(allFunds),
      sections: [
        if (pcaError != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                pcaError,
                style: const TextStyle(color: AppColors.negative),
              ),
            ),
          )
        else if (pca != null) ...[
          ScorecardGrid(
            metrics: [
              ScorecardMetric(
                title: 'PC1 (Market Factor)',
                value: '${pca.pc1Pct.toStringAsFixed(1)}%',
                subtitle: 'Primary variance explained',
                valueColor: AppColors.accent,
              ),
              ScorecardMetric(
                title: 'Top 3 Components',
                value: '${pca.top3Pct.toStringAsFixed(1)}%',
                subtitle: 'Cumulative variance explained',
                valueColor: AppColors.positive,
              ),
              ScorecardMetric(
                title: 'Kaiser Factors',
                value: '${pca.kaiserCount}',
                subtitle: 'Significant orthogonal bets',
              ),
              ScorecardMetric(
                title: 'Aligned Horizon',
                value: '${pca.sampleMonths}M',
                subtitle: '${pca.tickers.length} active assets',
              ),
            ],
          ),
          CustomizableDashboardGrid(
            storageKey: 'pca_main',
            items: [
              DashboardItem(
                id: 'pca_scree_card',
                title: 'Scree Plot',
                defaultFullWidth: true,
                defaultRows: 10,
                preferredAspectRatio: 2.3,
                child: ChartCard(
                  title: 'Scree Plot — Variance Explained per Principal Component',
                  infoText: 'Shows how much total variance each orthogonal Principal Component explains. If PC1 alone explains 85%+, one macro market factor drives almost all movement.',
                  child: ScreePlotChart(
                    storageId: 'pca_scree',
                    varianceRatios: pca.varianceRatios,
                    cumulativeRatios: pca.cumulativeRatios,
                  ),
                ),
              ),
              DashboardItem(
                id: 'pca_eigen_table',
                title: 'Eigen Portfolios',
                defaultSpan: 6,
                defaultRows: 7,
                canAutoFit: true,
                child: _buildEigenPortfoliosTable(pca),
              ),
              DashboardItem(
                id: 'pca_loadings_table',
                title: 'Component Loadings',
                defaultSpan: 6,
                defaultRows: 7,
                canAutoFit: true,
                child: _buildLoadingsTable(pca),
              ),
              DashboardItem(
                id: 'pca_corr_matrix',
                title: 'Asset Correlation Matrix',
                defaultFullWidth: true,
                defaultRows: 8,
                canAutoFit: true,
                child: ChartCard(
                  title: 'Asset Correlation Matrix',
                  infoText: 'Pairwise correlations across your active basket. High positive clusters indicate redundant bets that PCA collapses into a single component.',
                  child: CorrelationHeatmapGrid(
                    labels: pca.tickers,
                    matrix: pca.corrMatrix,
                  ),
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
            const Text(
              'Decomposition Matrix',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Correlation'),
                  selected: _mode == PcaMatrixMode.correlation,
                  onSelected: (_) =>
                      setState(() => _mode = PcaMatrixMode.correlation),
                ),
                ChoiceChip(
                  label: const Text('Covariance'),
                  selected: _mode == PcaMatrixMode.covariance,
                  onSelected: (_) =>
                      setState(() => _mode = PcaMatrixMode.covariance),
                ),
              ],
            ),
            const SizedBox(height: 16),
            TickerUniverseBar(
              label: 'Active Basket (click to add/focus)',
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

  Widget _buildEigenPortfoliosTable(PcaResult pca) {
    final colsToShow = math.min(pca.tickers.length, 4);
    return AnalyticsTableCard(
      title: 'Principal Component Portfolios (Eigenvector Weights %)',
      infoText: 'Normalized eigenvector weights forming uncorrelated synthetic portfolios. PC1 is typically the long-only market factor; PC2+ represent long-short style spreads.',
      columns: [
        const DataColumn(label: Text('Asset')),
        for (int c = 0; c < colsToShow; c++)
          DataColumn(
            label: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('PC${c + 1}'),
                if (c == 0) ...const [
                  SizedBox(width: 3),
                  InfoBubbleIcon(
                    title: 'Principal Components',
                    message:
                        'Uncorrelated eigenvectors ordered by variance explained. PC1 usually tracks broad market direction; PC2+ capture rate, sector, or style spreads. Sign flips are arbitrary.',
                  ),
                ],
              ],
            ),
            numeric: true,
          ),
      ],
      rows: [
        for (int r = 0; r < pca.tickers.length; r++)
          DataRow(
            cells: [
              DataCell(
                Text(
                  pca.tickers[r],
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              for (int c = 0; c < colsToShow; c++)
                DataCell(
                  Text('${(pca.eigenvectors[r][c] * 100).toStringAsFixed(2)}%'),
                ),
            ],
          ),
      ],
    );
  }

  Widget _buildLoadingsTable(PcaResult pca) {
    final colsToShow = math.min(pca.tickers.length, 4);
    return AnalyticsTableCard(
      title: 'Principal Component Loadings (Top $colsToShow PCs)',
      infoText: 'Correlation of each asset with each Principal Component. Assets with opposite signs on PC2 act as diversifiers against each other.',
      columns: [
        const DataColumn(label: Text('Asset')),
        for (int c = 0; c < colsToShow; c++)
          DataColumn(
            label: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('PC${c + 1}'),
                if (c == 0) ...const [
                  SizedBox(width: 3),
                  InfoBubbleIcon(
                    title: 'Principal Components',
                    message:
                        'Uncorrelated eigenvectors ordered by variance explained. PC1 usually tracks broad market direction; PC2+ capture rate, sector, or style spreads. Sign flips are arbitrary.',
                  ),
                ],
              ],
            ),
            numeric: true,
          ),
      ],
      rows: [
        for (int r = 0; r < pca.tickers.length; r++)
          DataRow(
            cells: [
              DataCell(
                Text(
                  pca.tickers[r],
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              for (int c = 0; c < colsToShow; c++)
                DataCell(
                  Text(
                    pca.loadings[r][c].toStringAsFixed(3),
                    style: TextStyle(
                      color: pca.loadings[r][c].abs() >= 0.5
                          ? AppColors.accent
                          : AppColors.textSecondary,
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
