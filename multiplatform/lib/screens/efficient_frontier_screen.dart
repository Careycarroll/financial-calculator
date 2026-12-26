import 'package:material_ui/material_ui.dart';

import '../engine/factor_engine.dart';
import '../services/factor_dataset_loader.dart';
import '../engine/optimization_engine.dart';
import '../models/saved_portfolio.dart';
import '../services/ticker_universe_store.dart';
import '../services/workspace_context.dart';
import '../theme/app_theme.dart';
import '../widgets/backtest_charts.dart';
import '../widgets/customizable_dashboard_grid.dart';
import '../widgets/export_menu_button.dart';
import '../widgets/factor_charts.dart';
import '../widgets/portfolio_saver_dialog.dart';
import '../widgets/studio_templates.dart';
import '../widgets/template_charts.dart';
import '../models/tool_io_envelope.dart';
import '../services/market_snapshot_service.dart';
import '../widgets/ticker_import_dialog.dart';
import '../widgets/tool_json_io_dialog.dart';

enum _OptGoal { tangency, gmv, riskParity }

enum _EfPortfolioType {
  tickers('Tickers'),
  savedPortfolio('Saved Portfolio');

  final String label;
  const _EfPortfolioType(this.label);
}

enum _EfTimePeriod {
  yearToYear('Year-to-Year'),
  monthToMonth('Month-to-Month');

  final String label;
  const _EfTimePeriod(this.label);
}

class EfficientFrontierScreen extends StatefulWidget {
  const EfficientFrontierScreen({super.key});

  @override
  State<EfficientFrontierScreen> createState() =>
      _EfficientFrontierScreenState();
}

class _EfficientFrontierScreenState extends State<EfficientFrontierScreen> {
  FactorDataset? _dataset;
  String? _loadError;

  _OptGoal _goal = _OptGoal.tangency;
  _EfPortfolioType _portfolioType = _EfPortfolioType.tickers;
  _EfTimePeriod _timePeriod = _EfTimePeriod.yearToYear;
  String? _startYear;
  String? _endYear;
  int _startMonth = 1;
  int _endMonth = 12;

  bool _robustOptimization = false;
  bool _useHistoricalReturns = true;
  final Map<String, double> _customReturnsPct = {};

  bool _assetConstraints = true;
  double _minWeightPct = 0.0;
  double _maxWeightPct = 100.0;

  bool _groupConstraints = false;
  final Map<String, int> _assetGroup = {}; // 0 = Group A, 1 = Group B
  double _groupAMinPct = 20.0;
  double _groupAMaxPct = 80.0;
  double _groupBMinPct = 20.0;
  double _groupBMaxPct = 80.0;

  bool _excessReturnFrontier = false;
  int _wfLookbackMonths = 36;
  int _sidebarTab = 0; // 0 = Settings, 1 = Asset Pool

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
            'Loaded ${res.found.length} asset(s)'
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

    final availableYears = _computeAvailableYears(activeFunds);
    final effectiveStartYear =
        (_startYear != null && availableYears.contains(_startYear))
        ? _startYear!
        : (availableYears.isNotEmpty ? availableYears.first : '1985');
    final effectiveEndYear =
        (_endYear != null && availableYears.contains(_endYear))
        ? _endYear!
        : (availableYears.isNotEmpty ? availableYears.last : '2026');

    final startYm = _timePeriod == _EfTimePeriod.monthToMonth
        ? '$effectiveStartYear-${_startMonth.toString().padLeft(2, '0')}'
        : '$effectiveStartYear-01';
    final endYm = _timePeriod == _EfTimePeriod.monthToMonth
        ? '$effectiveEndYear-${_endMonth.toString().padLeft(2, '0')}'
        : '$effectiveEndYear-12';

    final customMu = _useHistoricalReturns
        ? null
        : {
            for (final f in activeFunds)
              if (_customReturnsPct.containsKey(f.ticker))
                f.ticker: _customReturnsPct[f.ticker]! / 100.0,
          };

    final groupAssign = _groupConstraints
        ? [
            for (int i = 0; i < activeFunds.length; i++)
              _assetGroup[activeFunds[i].ticker] ?? (i.isEven ? 0 : 1),
          ]
        : null;
    final groupBounds = _groupConstraints
        ? [
            (min: _groupAMinPct / 100.0, max: _groupAMaxPct / 100.0),
            (min: _groupBMinPct / 100.0, max: _groupBMaxPct / 100.0),
          ]
        : null;

    EfficientFrontierResult? res;
    String? optError;
    try {
      res = computeEfficientFrontierAnalysis(
        activeFunds,
        minWeight: _assetConstraints ? (_minWeightPct / 100.0) : 0.0,
        maxWeight: _assetConstraints ? (_maxWeightPct / 100.0) : 1.0,
        groupAssignments: groupAssign,
        groupBounds: groupBounds,
        customExpectedReturns: customMu,
        robustOptimization: _robustOptimization,
        excessReturnFrontier: _excessReturnFrontier,
        annualRf: _ws.riskFreeRateAnnual,
        startYm: availableYears.isNotEmpty ? startYm : null,
        endYm: availableYears.isNotEmpty ? endYm : null,
        maxMonths: _startYear == null && _endYear == null
            ? _ws.dateWindow.months
            : null,
      );
    } catch (e) {
      optError = e.toString();
    }

    WalkForwardResult? wfRes;
    if (res != null) {
      try {
        wfRes = runWalkForwardOptimization(
          activeFunds,
          lookbackMonths: _wfLookbackMonths,
          minWeight: _assetConstraints ? (_minWeightPct / 100.0) : 0.0,
          maxWeight: _assetConstraints ? (_maxWeightPct / 100.0) : 1.0,
          annualRf: _ws.riskFreeRateAnnual,
          startYm: availableYears.isNotEmpty ? startYm : null,
          endYm: availableYears.isNotEmpty ? endYm : null,
        );
      } catch (_) {}
    }

    final selectedOpt = res == null
        ? null
        : switch (_goal) {
            _OptGoal.tangency => res.tangency,
            _OptGoal.gmv => res.gmv,
            _OptGoal.riskParity => res.riskParity,
          };

    return StudioScaffold(
      captureKey: _pageCaptureKey,
      title: 'Portfolio Optimization & Efficient Frontier',
      subtitle:
          '${_robustOptimization ? 'Robust (Resampled)' : 'Mean-Variance'} ${_excessReturnFrontier ? 'Excess Return ' : ''}Frontier · Bounds: ${_assetConstraints ? '${_minWeightPct.toInt()}%–${_maxWeightPct.toInt()}%' : 'Unconstrained'} · Rf: ${(_ws.riskFreeRateAnnual * 100).toStringAsFixed(1)}%',
      jsonIoButton: ToolJsonIoButton(
          toolId: 'efficient_frontier',
          buildExportEnvelope: () => ToolIoEnvelope.now(
            tool: 'efficient_frontier',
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
          buildPayload: (res == null || selectedOpt == null)
              ? null
              : () => ExportPayload(
                  baseFileName: 'efficient_frontier_${_goal.name}',
                  pngBoundaryKey: _pageCaptureKey,
                  csvHeaders: const [
                    'Ticker',
                    'Weight_%',
                    'Expected_Return_%',
                    'Volatility_%',
                    'Risk_Contribution_%',
                  ],
                  csvRows: [
                    for (int i = 0; i < res!.stats.tickers.length; i++)
                      [
                        res.stats.tickers[i],
                        (selectedOpt.weights[i] * 100).toStringAsFixed(2),
                        (res.stats.expectedReturns[i] * 100).toStringAsFixed(2),
                        (res.stats.volatilities[i] * 100).toStringAsFixed(2),
                        selectedOpt.riskContributionsPct[i].toStringAsFixed(2),
                      ],
                  ],
                  jsonPayload: {
                    'goal': _goal.name,
                    'expectedReturn': selectedOpt.expectedReturn,
                    'volatility': selectedOpt.volatility,
                    'sharpeRatio': selectedOpt.sharpeRatio,
                    'weights': {
                      for (int i = 0; i < res.stats.tickers.length; i++)
                        res.stats.tickers[i]: selectedOpt.weights[i],
                    },
                  },
                ),
        ),
        portfoliosButton: PortfolioPickerButton(
          label: 'Save / Load Optimal',
          currentHoldings: () {
            if (res == null || selectedOpt == null) return const [];
            return [
              for (int i = 0; i < res.stats.tickers.length; i++)
                PortfolioHolding(
                  ticker: res.stats.tickers[i],
                  weightPct: selectedOpt.weights[i] * 100.0,
                ),
            ];
          },
          currentBenchmark: () => _ws.benchmarkTicker,
          onLoadPortfolio: (pf) async {
            final resolved = await TickerUniverseStore.instance.resolveTickers(
              pf.holdings.map((h) => h.ticker).toList(),
              ds.preloadedFunds,
            );
            if (!mounted) return;
            final loaded = resolved.found.map((f) => f.ticker).toList();
            if (loaded.isNotEmpty) {
              _ws.setActiveTickers(loaded, focus: loaded.first);
            }
          },
        ),
      sidebar: _buildSidebar(
        allFunds,
        activeFunds,
        res,
        availableYears,
        effectiveStartYear,
        effectiveEndYear,
      ),
      sections: [
        if (optError != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                optError,
                style: const TextStyle(color: AppColors.negative),
              ),
            ),
          )
        else if (res != null && selectedOpt != null) ...[
          _buildScorecards(selectedOpt, res.equalWeight),
          CustomizableDashboardGrid(
            storageKey: 'efficient_frontier_main',
            items: [
              DashboardItem(
                id: 'ef_tangency_donut',
                title: 'Tangency Portfolio (Max Sharpe)',
                defaultSpan: 6,
                defaultRows: 9,
                preferredAspectRatio: 1.4,
                child: ChartCard(
                  title: 'Tangency Portfolio (Max Sharpe)',
                  infoText: 'Optimal weight mix achieving the highest excess return per unit of volatility (Sharpe Ratio) given your constraints.',
                  subtitle:
                      'Return: ${(res.tangency.expectedReturn * 100).toStringAsFixed(2)}% · Vol: ${(res.tangency.volatility * 100).toStringAsFixed(2)}% · Sharpe: ${res.tangency.sharpeRatio.toStringAsFixed(2)}',
                  child: AllocationDonutChart(
                    slices: [
                      for (int i = 0; i < res.stats.tickers.length; i++)
                        if (res.tangency.weights[i] >= 0.005)
                          DonutSlice(
                            label: res.stats.tickers[i],
                            valuePct: res.tangency.weights[i] * 100.0,
                            color: paletteColor(i),
                          ),
                    ],
                  ),
                ),
              ),
              DashboardItem(
                id: 'ef_gmv_donut',
                title: 'Minimum Variance Portfolio (GMV)',
                defaultSpan: 6,
                defaultRows: 9,
                preferredAspectRatio: 1.4,
                child: ChartCard(
                  title: 'Minimum Variance Portfolio (GMV)',
                  infoText: 'Lowest-volatility portfolio achievable from your asset pool regardless of expected returns. Useful as a defensive anchor.',
                  subtitle:
                      'Return: ${(res.gmv.expectedReturn * 100).toStringAsFixed(2)}% · Vol: ${(res.gmv.volatility * 100).toStringAsFixed(2)}% · Sharpe: ${res.gmv.sharpeRatio.toStringAsFixed(2)}',
                  child: AllocationDonutChart(
                    slices: [
                      for (int i = 0; i < res.stats.tickers.length; i++)
                        if (res.gmv.weights[i] >= 0.005)
                          DonutSlice(
                            label: res.stats.tickers[i],
                            valuePct: res.gmv.weights[i] * 100.0,
                            color: paletteColor(i),
                          ),
                    ],
                  ),
                ),
              ),
              DashboardItem(
                id: 'ef_frontier_chart',
                title: 'Efficient Frontier Curve',
                defaultSpan: 6,
                defaultRows: 11,
                preferredAspectRatio: 1.45,
                child: ChartCard(
                  title:
                      '${_robustOptimization ? 'Robust ' : ''}${_excessReturnFrontier ? 'Excess Return ' : 'Mean-Variance '}Efficient Frontier (${res.stats.sampleMonths}M)',
                  infoText: 'Each point on the curve represents the lowest possible volatility for a given return target. Assets lying well below the curve are dominated by diversified combinations.',
                  subtitle:
                      'Hover over any point to inspect ${_excessReturnFrontier ? 'Excess Return' : 'Expected Return'} & Volatility',
                  child: EfficientFrontierChart(
                    frontierCurve: [
                      for (final pt in res.frontier)
                        FrontierPoint(
                          label: '',
                          risk: pt.volatility * 100.0,
                          ret: pt.expectedReturn * 100.0,
                        ),
                    ],
                    assets: [
                      for (int i = 0; i < res.stats.tickers.length; i++)
                        FrontierPoint(
                          label: res.stats.tickers[i],
                          risk: res.stats.volatilities[i] * 100.0,
                          ret: res.stats.expectedReturns[i] * 100.0,
                        ),
                      FrontierPoint(
                        label: 'Equal (1/N)',
                        risk: res.equalWeight.volatility * 100.0,
                        ret: res.equalWeight.expectedReturn * 100.0,
                      ),
                      FrontierPoint(
                        label: 'GMV',
                        risk: res.gmv.volatility * 100.0,
                        ret: res.gmv.expectedReturn * 100.0,
                        isPortfolio: _goal == _OptGoal.gmv,
                      ),
                      FrontierPoint(
                        label: 'Max Sharpe',
                        risk: res.tangency.volatility * 100.0,
                        ret: res.tangency.expectedReturn * 100.0,
                        isPortfolio: _goal == _OptGoal.tangency,
                      ),
                      if (_goal == _OptGoal.riskParity)
                        FrontierPoint(
                          label: 'Risk Parity',
                          risk: res.riskParity.volatility * 100.0,
                          ret: res.riskParity.expectedReturn * 100.0,
                          isPortfolio: true,
                        ),
                    ],
                  ),
                ),
              ),
              DashboardItem(
                id: 'ef_transition_chart',
                title: 'Frontier Transition Map',
                defaultSpan: 6,
                defaultRows: 11,
                preferredAspectRatio: 1.45,
                child: ChartCard(
                  title: 'Transition Map — Asset Weights Along the Frontier',
                  infoText: 'Shows how optimal asset weights shift as you move from Minimum Variance (left) to Maximum Return (right). Smooth transitions indicate stable diversification.',
                  subtitle: 'Hover across volatility levels from Min Variance (left) to Max Return (right)',
                  child: FrontierTransitionChart(
                    tickers: res.stats.tickers,
                    frontier: res.frontier,
                  ),
                ),
              ),
              DashboardItem(
                id: 'ef_weights_table',
                title: 'Optimal Weights',
                defaultSpan: 6,
                defaultRows: 7,
                canAutoFit: true,
                child: _buildWeightsTable(res.stats, selectedOpt),
              ),
              DashboardItem(
                id: 'ef_comparison_table',
                title: 'Portfolio Comparison',
                defaultSpan: 6,
                defaultRows: 7,
                canAutoFit: true,
                child: _buildComparisonTable(res),
              ),
              if (res.stats.corrMatrix.isNotEmpty)
                DashboardItem(
                  id: 'ef_corr_matrix',
                  title: 'Asset Correlations Matrix',
                  defaultSpan: 6,
                  defaultRows: 8,
                  canAutoFit: true,
                  child: ChartCard(
                    title: 'Asset Correlations Matrix',
                    infoText: 'Pairwise return correlations (-1.0 to +1.0). Lower correlations allow the optimizer to reduce portfolio volatility below individual asset volatilities.',
                    child: CorrelationHeatmapGrid(
                      labels: res.stats.tickers,
                      matrix: res.stats.corrMatrix,
                    ),
                  ),
                ),
              DashboardItem(
                id: 'ef_walk_forward',
                title: 'Walk-Forward Validation',
                defaultFullWidth: true,
                defaultRows: 13,
                canAutoFit: true,
                child: _buildWalkForwardSection(wfRes),
              ),
              DashboardItem(
                id: 'ef_frontier_table',
                title: 'Frontier Portfolios',
                defaultFullWidth: true,
                defaultRows: 8,
                canAutoFit: true,
                child: _buildFrontierPortfoliosTable(res),
              ),
            ],
          ),
        ],
      ],
    );
  }

  List<String> _computeAvailableYears(List<FactorFund> activeFunds) {
    if (activeFunds.isEmpty) return const [];
    final maps = [
      for (final f in activeFunds) {for (final r in f.returns) r.date},
    ];
    final common = maps.first
        .where((d) => maps.every((m) => m.contains(d)))
        .toList();
    final yrs = {
      for (final d in common)
        if (d.length >= 4) d.substring(0, 4),
    }.toList()..sort();
    return yrs;
  }

  Widget _buildSidebar(
    List<FactorFund> allFunds,
    List<FactorFund> activeFunds,
    EfficientFrontierResult? res,
    List<String> availableYears,
    String effectiveStartYear,
    String effectiveEndYear,
  ) {
    final indexed = TickerUniverseStore.instance.indexedCount;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Efficient Frontier Configuration',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _EfTabBtn(
                    label: 'Settings',
                    selected: _sidebarTab == 0,
                    onTap: () => setState(() => _sidebarTab = 0),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _EfTabBtn(
                    label: 'Asset Pool',
                    selected: _sidebarTab == 1,
                    onTap: () => setState(() => _sidebarTab = 1),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (_sidebarTab == 0)
              _buildSettingsTab(
                activeFunds,
                res,
                availableYears,
                effectiveStartYear,
                effectiveEndYear,
              )
            else ...[
              const Text(
                'Optimization Objective',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Max Sharpe'),
                    selected: _goal == _OptGoal.tangency,
                    onSelected: (_) =>
                        setState(() => _goal = _OptGoal.tangency),
                  ),
                  ChoiceChip(
                    label: const Text('Min Vol (GMV)'),
                    selected: _goal == _OptGoal.gmv,
                    onSelected: (_) => setState(() => _goal = _OptGoal.gmv),
                  ),
                  ChoiceChip(
                    label: const Text('Risk Parity'),
                    selected: _goal == _OptGoal.riskParity,
                    onSelected: (_) =>
                        setState(() => _goal = _OptGoal.riskParity),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              TickerUniverseBar(
                label: 'Asset Pool (click × to remove)',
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
          ],
        ),
      ),
    );
  }

  Widget _buildSettingsTab(
    List<FactorFund> activeFunds,
    EfficientFrontierResult? res,
    List<String> availableYears,
    String effectiveStartYear,
    String effectiveEndYear,
  ) {
    const monthNames = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _settingDropdown<_EfPortfolioType>(
          label: 'Portfolio Type',
          infoText: 'Optimize across individual Tickers in your pool or load a Saved Portfolio to rebalance.',
          value: _portfolioType,
          items: _EfPortfolioType.values
              .map((m) => DropdownMenuItem(value: m, child: Text(m.label)))
              .toList(),
          onChanged: (v) {
            if (v != null) {
              setState(() {
                _portfolioType = v;
                if (v == _EfPortfolioType.savedPortfolio) {
                  _sidebarTab = 1;
                }
              });
            }
          },
        ),
        _settingDropdown<_EfTimePeriod>(
          label: 'Time Period',
          infoText: 'Choose Year-to-Year for full calendar years or Month-to-Month to slice exact start/end months.',
          value: _timePeriod,
          items: _EfTimePeriod.values
              .map((m) => DropdownMenuItem(value: m, child: Text(m.label)))
              .toList(),
          onChanged: (v) {
            if (v != null) setState(() => _timePeriod = v);
          },
        ),
        if (availableYears.isNotEmpty) ...[
          _settingDropdown<String>(
            label: 'Start Year',
            value: effectiveStartYear,
            items: availableYears
                .map((y) => DropdownMenuItem(value: y, child: Text(y)))
                .toList(),
            onChanged: (v) {
              if (v != null) setState(() => _startYear = v);
            },
          ),
          if (_timePeriod == _EfTimePeriod.monthToMonth)
            _settingDropdown<int>(
              label: 'Start Month',
              value: _startMonth,
              items: [
                for (int m = 1; m <= 12; m++)
                  DropdownMenuItem(value: m, child: Text(monthNames[m - 1])),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _startMonth = v);
              },
            ),
          _settingDropdown<String>(
            label: 'End Year',
            value: effectiveEndYear,
            items: availableYears.reversed
                .map((y) => DropdownMenuItem(value: y, child: Text(y)))
                .toList(),
            onChanged: (v) {
              if (v != null) setState(() => _endYear = v);
            },
          ),
          if (_timePeriod == _EfTimePeriod.monthToMonth)
            _settingDropdown<int>(
              label: 'End Month',
              value: _endMonth,
              items: [
                for (int m = 1; m <= 12; m++)
                  DropdownMenuItem(value: m, child: Text(monthNames[m - 1])),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _endMonth = v);
              },
            ),
        ],
        _yesNoDropdown(
          label: 'Robust Optimization',
          infoText: 'Yes applies covariance shrinkage (20%) and Michaud-style bootstrap resampling across 16 perturbations to prevent extreme, fragile corner weights.',
          value: _robustOptimization,
          onChanged: (v) => setState(() => _robustOptimization = v),
        ),
        _yesNoDropdown(
          label: 'Use Historical Returns',
          infoText: 'Yes uses historical sample returns; No lets you enter forward-looking Expected Return (%) assumptions per asset.',
          value: _useHistoricalReturns,
          onChanged: (v) => setState(() => _useHistoricalReturns = v),
        ),
        if (!_useHistoricalReturns && activeFunds.isNotEmpty)
          ParameterSliderGroup(
            title: 'Custom Expected Returns (%/yr)',
            items: [
              for (int i = 0; i < activeFunds.length; i++)
                ParameterSliderItem(
                  id: activeFunds[i].ticker,
                  label: activeFunds[i].ticker,
                  value:
                      _customReturnsPct[activeFunds[i].ticker] ??
                      (res != null && i < res.stats.expectedReturns.length
                          ? (res.stats.expectedReturns[i] * 100.0).clamp(
                              -10.0,
                              40.0,
                            )
                          : 8.0),
                  min: -10.0,
                  max: 40.0,
                  divisions: 100,
                  formatValue: (v) => '${v.toStringAsFixed(1)}%',
                ),
            ],
            onChanged: (ticker, val) {
              setState(() => _customReturnsPct[ticker] = val);
            },
          ),
        _yesNoDropdown(
          label: 'Asset Constraints',
          infoText: 'Yes enforces Min and Max weight bounds per asset; No optimizes unconstrained (0%–100%).',
          value: _assetConstraints,
          onChanged: (v) => setState(() => _assetConstraints = v),
        ),
        if (_assetConstraints)
          ParameterSliderGroup(
            title: 'Asset Weight Bounds',
            items: [
              ParameterSliderItem(
                id: 'minW',
                label: 'Min Weight per Asset',
                value: _minWeightPct,
                min: 0,
                max: 25,
                divisions: 25,
                formatValue: (v) => '${v.toStringAsFixed(0)}%',
              ),
              ParameterSliderItem(
                id: 'maxW',
                label: 'Max Weight per Asset',
                value: _maxWeightPct,
                min: 20,
                max: 100,
                divisions: 16,
                formatValue: (v) => '${v.toStringAsFixed(0)}%',
              ),
            ],
            onChanged: (id, val) {
              setState(() {
                if (id == 'minW') _minWeightPct = val;
                if (id == 'maxW') _maxWeightPct = val;
              });
            },
          ),
        _yesNoDropdown(
          label: 'Group Constraints',
          infoText: 'Yes lets you assign assets to Group A / Group B and cap total allocation per group (e.g., Equities vs. Alternatives).',
          value: _groupConstraints,
          onChanged: (v) => setState(() => _groupConstraints = v),
        ),
        if (_groupConstraints) ...[
          const Text(
            'Asset Group Assignment (tap to toggle A/B)',
            style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (int i = 0; i < activeFunds.length; i++)
                ActionChip(
                  label: Text(
                    '${activeFunds[i].ticker}: ${(_assetGroup[activeFunds[i].ticker] ?? (i.isEven ? 0 : 1)) == 0 ? 'Grp A' : 'Grp B'}',
                    style: const TextStyle(fontSize: 11),
                  ),
                  onPressed: () {
                    final cur =
                        _assetGroup[activeFunds[i].ticker] ??
                        (i.isEven ? 0 : 1);
                    setState(
                      () =>
                          _assetGroup[activeFunds[i].ticker] = cur == 0 ? 1 : 0,
                    );
                  },
                ),
            ],
          ),
          const SizedBox(height: 8),
          ParameterSliderGroup(
            title: 'Group Sum Bounds (%)',
            items: [
              ParameterSliderItem(
                id: 'gAMin',
                label: 'Group A Min %',
                value: _groupAMinPct,
                min: 0,
                max: 80,
                divisions: 16,
                formatValue: (v) => '${v.toStringAsFixed(0)}%',
              ),
              ParameterSliderItem(
                id: 'gAMax',
                label: 'Group A Max %',
                value: _groupAMaxPct,
                min: 20,
                max: 100,
                divisions: 16,
                formatValue: (v) => '${v.toStringAsFixed(0)}%',
              ),
              ParameterSliderItem(
                id: 'gBMin',
                label: 'Group B Min %',
                value: _groupBMinPct,
                min: 0,
                max: 80,
                divisions: 16,
                formatValue: (v) => '${v.toStringAsFixed(0)}%',
              ),
              ParameterSliderItem(
                id: 'gBMax',
                label: 'Group B Max %',
                value: _groupBMaxPct,
                min: 20,
                max: 100,
                divisions: 16,
                formatValue: (v) => '${v.toStringAsFixed(0)}%',
              ),
            ],
            onChanged: (id, val) => setState(() {
              if (id == 'gAMin') _groupAMinPct = val;
              if (id == 'gAMax') _groupAMaxPct = val;
              if (id == 'gBMin') _groupBMinPct = val;
              if (id == 'gBMax') _groupBMaxPct = val;
            }),
          ),
        ],
        _yesNoDropdown(
          label: 'Excess Return Frontier',
          infoText: 'Yes plots excess return above the Risk-Free Rate (μ - Rf) on the vertical axis instead of total return.',
          value: _excessReturnFrontier,
          onChanged: (v) => setState(() => _excessReturnFrontier = v),
        ),
      ],
    );
  }

  Widget _settingDropdown<T>({
    required String label,
    String? infoText,
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  label,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              if (infoText != null) ...[
                const SizedBox(width: 5),
                InfoBubbleIcon(title: label, message: infoText, size: 13),
              ],
            ],
          ),
          const SizedBox(height: 4),
          DropdownButtonFormField<T>(
            isExpanded: true,
            initialValue: value,
            dropdownColor: AppColors.surfaceElevated,
            decoration: const InputDecoration(
              isDense: true,
              contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            ),
            items: items,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }

  Widget _yesNoDropdown({
    required String label,
    String? infoText,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return _settingDropdown<bool>(
      label: label,
      infoText: infoText,
      value: value,
      items: const [
        DropdownMenuItem(value: true, child: Text('Yes')),
        DropdownMenuItem(value: false, child: Text('No')),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }

  Widget _buildScorecards(PortfolioOptPoint opt, PortfolioOptPoint eq) {
    return ScorecardGrid(
      metrics: [
        ScorecardMetric(
          title: _excessReturnFrontier ? 'Excess Return' : 'Expected Return',
          value: '${(opt.expectedReturn * 100).toStringAsFixed(2)}%',
          subtitle:
              'Equal Weight: ${(eq.expectedReturn * 100).toStringAsFixed(2)}%',
          valueColor: AppColors.positive,
        ),
        ScorecardMetric(
          title: 'Portfolio Volatility (σ)',
          value: '${(opt.volatility * 100).toStringAsFixed(2)}%',
          subtitle:
              'Equal Weight: ${(eq.volatility * 100).toStringAsFixed(2)}%',
          valueColor: AppColors.accent,
        ),
        ScorecardMetric(
          title: 'Sharpe Ratio',
          value: opt.sharpeRatio.toStringAsFixed(2),
          subtitle: 'Equal Weight: ${eq.sharpeRatio.toStringAsFixed(2)}',
          valueColor: AppColors.warning,
        ),
        ScorecardMetric(
          title: 'Diversification',
          value: '${opt.diversificationRatio.toStringAsFixed(2)}x',
          subtitle:
              'ENB: ${opt.effectiveBets.toStringAsFixed(1)} effective bets',
        ),
      ],
    );
  }

  Widget _buildWeightsTable(
    AssetOptimizationStats stats,
    PortfolioOptPoint opt,
  ) {
    return AnalyticsTableCard(
      title: '${opt.label} — Weights & Risk Contributions',
      trailing: Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          FilledButton.tonalIcon(
            onPressed: () {
              final nextWeights = {
                for (int i = 0; i < stats.tickers.length; i++)
                  stats.tickers[i]: opt.weights[i] * 100.0,
              };
              _ws.setActiveTickers(stats.tickers, weightsPct: nextWeights);
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  const SnackBar(
                    duration: Duration(seconds: 2),
                    content: Text(
                      'Applied optimal weights to global Workspace.',
                    ),
                  ),
                );
            },
            icon: const Icon(Icons.sync, size: 16),
            label: const Text('Apply to Workspace'),
          ),
          FilledButton.icon(
            onPressed: () {
              final nextWeights = {
                for (int i = 0; i < stats.tickers.length; i++)
                  stats.tickers[i]: opt.weights[i] * 100.0,
              };
              _ws.setActiveTickers(stats.tickers, weightsPct: nextWeights);
              _ws.requestOpenTool('portfolio-backtest');
            },
            icon: const Icon(Icons.play_arrow, size: 16),
            label: const Text('Backtest Optimal'),
          ),
        ],
      ),
      columns: [
        const DataColumn(label: Text('Asset')),
        const DataColumn(label: Text('Optimal Weight'), numeric: true),
        DataColumn(
          label: Text(_excessReturnFrontier ? 'Excess Ret' : 'Exp Return'),
          numeric: true,
        ),
        const DataColumn(label: Text('Volatility'), numeric: true),
        const DataColumn(label: Text('Risk Contrib'), numeric: true),
      ],
      rows: [
        for (int i = 0; i < stats.tickers.length; i++)
          DataRow(
            cells: [
              DataCell(
                Text(
                  stats.tickers[i],
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              DataCell(
                Text(
                  '${(opt.weights[i] * 100).toStringAsFixed(1)}%',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: opt.weights[i] > 0.01
                        ? AppColors.accent
                        : AppColors.textSecondary,
                  ),
                ),
              ),
              DataCell(
                Text('${(stats.expectedReturns[i] * 100).toStringAsFixed(2)}%'),
              ),
              DataCell(
                Text('${(stats.volatilities[i] * 100).toStringAsFixed(2)}%'),
              ),
              DataCell(
                Text('${opt.riskContributionsPct[i].toStringAsFixed(1)}%'),
              ),
            ],
          ),
      ],
    );
  }

  Widget _buildComparisonTable(EfficientFrontierResult res) {
    final strategies = [res.tangency, res.gmv, res.riskParity, res.equalWeight];
    return AnalyticsTableCard(
      title: 'Strategy Comparison',
      columns: [
        const DataColumn(label: Text('Strategy')),
        DataColumn(
          label: Text(_excessReturnFrontier ? 'Excess Ret' : 'Exp Return'),
          numeric: true,
        ),
        const DataColumn(label: Text('Volatility'), numeric: true),
        const DataColumn(label: Text('Sharpe'), numeric: true),
        const DataColumn(label: Text('Div Ratio'), numeric: true),
        const DataColumn(label: Text('Eff Bets'), numeric: true),
      ],
      rows: strategies.map((s) {
        return DataRow(
          cells: [
            DataCell(
              Text(
                s.label,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            DataCell(Text('${(s.expectedReturn * 100).toStringAsFixed(2)}%')),
            DataCell(Text('${(s.volatility * 100).toStringAsFixed(2)}%')),
            DataCell(
              Text(
                s.sharpeRatio.toStringAsFixed(2),
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  color: AppColors.accent,
                ),
              ),
            ),
            DataCell(Text('${s.diversificationRatio.toStringAsFixed(2)}x')),
            DataCell(Text(s.effectiveBets.toStringAsFixed(1))),
          ],
        );
      }).toList(),
    );
  }

  Widget _buildWalkForwardSection(WalkForwardResult? wf) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'Walk-Forward Out-of-Sample Validation',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(width: 6),
                        const InfoBubbleIcon(
                          title: 'Walk-Forward Out-of-Sample Validation',
                          message: 'Tests whether optimal portfolios hold up in real time: optimizes weights using only the trailing lookback window, holds them out-of-sample for 1 quarter, and repeats. Beats hindsight bias.',
                        ),
                      ],
                    ),
                    Text(
                      wf == null
                          ? 'Requires at least ${_wfLookbackMonths + 6} overlapping months'
                          : 'Rolling ${_wfLookbackMonths}M lookback · Quarterly OOS rebalance (${wf.rebalanceCount} rebalances, ${wf.dates.length}M realized)',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final m in [24, 36, 60])
                      ChoiceChip(
                        label: Text('${m}M'),
                        selected: _wfLookbackMonths == m,
                        onSelected: (_) =>
                            setState(() => _wfLookbackMonths = m),
                      ),
                  ],
                ),
              ],
            ),
            if (wf != null) ...[
              const SizedBox(height: 14),
              MultiSeriesLineChart(
                unitSuffix: '',
                series: [
                  OverlayLineSeries(
                    label: 'Max Sharpe (OOS)',
                    color: AppColors.positive,
                    dates: wf.dates,
                    values: wf.tangencyWealth,
                  ),
                  OverlayLineSeries(
                    label: 'GMV (OOS)',
                    color: AppColors.accent,
                    dates: wf.dates,
                    values: wf.gmvWealth,
                  ),
                  OverlayLineSeries(
                    label: 'Risk Parity (OOS)',
                    color: AppColors.warning,
                    dates: wf.dates,
                    values: wf.riskParityWealth,
                  ),
                  OverlayLineSeries(
                    label: 'Equal (1/N)',
                    color: AppColors.textSecondary,
                    dates: wf.dates,
                    values: wf.equalWeightWealth,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columns: const [
                    DataColumn(label: Text('OOS Strategy')),
                    DataColumn(label: Text('Realized CAGR'), numeric: true),
                    DataColumn(label: Text('Realized Vol'), numeric: true),
                    DataColumn(label: Text('OOS Sharpe'), numeric: true),
                    DataColumn(label: Text('Max DD'), numeric: true),
                  ],
                  rows:
                      [
                        wf.tangencyStats,
                        wf.gmvStats,
                        wf.riskParityStats,
                        wf.equalWeightStats,
                      ].map((s) {
                        final beatEq =
                            s.sharpeRatio >= wf.equalWeightStats.sharpeRatio;
                        return DataRow(
                          cells: [
                            DataCell(
                              Text(
                                s.label,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            DataCell(
                              Text('${(s.cagr * 100).toStringAsFixed(2)}%'),
                            ),
                            DataCell(
                              Text(
                                '${(s.annualVolatility * 100).toStringAsFixed(2)}%',
                              ),
                            ),
                            DataCell(
                              Text(
                                s.sharpeRatio.toStringAsFixed(2),
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: beatEq
                                      ? AppColors.positive
                                      : AppColors.negative,
                                ),
                              ),
                            ),
                            DataCell(
                              Text(
                                '${(s.maxDrawdown * 100).toStringAsFixed(1)}%',
                                style: const TextStyle(
                                  color: AppColors.negative,
                                ),
                              ),
                            ),
                          ],
                        );
                      }).toList(),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildFrontierPortfoliosTable(EfficientFrontierResult res) {
    return AnalyticsTableCard(
      title: 'Efficient Frontier Portfolios (${res.frontier.length} points)',
      columns: [
        const DataColumn(label: Text('#'), numeric: true),
        DataColumn(
          label: Text(_excessReturnFrontier ? 'Excess Ret' : 'Exp Return'),
          numeric: true,
        ),
        const DataColumn(label: Text('Volatility'), numeric: true),
        const DataColumn(label: Text('Sharpe'), numeric: true),
        for (final t in res.stats.tickers)
          DataColumn(label: Text(t), numeric: true),
      ],
      rows: [
        for (int i = 0; i < res.frontier.length; i++)
          DataRow(
            cells: [
              DataCell(Text('${i + 1}')),
              DataCell(
                Text(
                  '${(res.frontier[i].expectedReturn * 100).toStringAsFixed(2)}%',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              DataCell(
                Text(
                  '${(res.frontier[i].volatility * 100).toStringAsFixed(2)}%',
                ),
              ),
              DataCell(
                Text(
                  res.frontier[i].sharpeRatio.toStringAsFixed(2),
                  style: const TextStyle(
                    color: AppColors.accent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              for (int j = 0; j < res.stats.tickers.length; j++)
                DataCell(
                  Text(
                    '${(res.frontier[i].weights[j] * 100).toStringAsFixed(1)}%',
                    style: TextStyle(
                      color: res.frontier[i].weights[j] >= 0.01
                          ? AppColors.textPrimary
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

class _EfTabBtn extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _EfTabBtn({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.accent.withValues(alpha: 0.16)
              : AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? AppColors.accent : AppColors.border,
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: selected ? AppColors.accent : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}
