import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../engine/factor_engine.dart';
import '../services/factor_dataset_loader.dart';
import '../engine/portfolio_backtest_engine.dart';
import '../engine/portfolio_optimizer_engine.dart';
import '../models/formula_trace.dart';
import '../models/market_hypothesis.dart';
import '../models/saved_portfolio.dart';
import '../services/ticker_universe_store.dart';
import '../services/workspace_context.dart';
import '../theme/app_theme.dart';
import '../widgets/backtest_charts.dart';
import '../widgets/composition_chart.dart';
import '../widgets/customizable_dashboard_grid.dart';
import '../widgets/export_menu_button.dart';
import '../widgets/factor_charts.dart';
import '../widgets/portfolio_saver_dialog.dart';
import '../widgets/quick_log_hypothesis_dialog.dart';
import '../widgets/studio_templates.dart';
import '../widgets/template_charts.dart';
import '../widgets/walk_forward_validator_card.dart';
import '../models/tool_io_envelope.dart';
import '../services/market_snapshot_service.dart';
import '../widgets/ticker_import_dialog.dart';
import '../widgets/tool_json_io_dialog.dart';

class PortfolioOptimizerScreen extends StatefulWidget {
  const PortfolioOptimizerScreen({super.key});

  @override
  State<PortfolioOptimizerScreen> createState() =>
      _PortfolioOptimizerScreenState();
}

class _PortfolioOptimizerScreenState extends State<PortfolioOptimizerScreen> {
  String? _cachedOptKey;
  PortfolioOptimizationResult? _cachedOptRes;
  String? _cachedOptErr;
  FactorDataset? _dataset;
  String? _loadError;

  OptimizationGoal _goal = OptimizationGoal.maxSharpe;
  CovarianceEstimator _covEstimator = CovarianceEstimator.ledoitWolf;
  OptimizerBaseline _baseline = OptimizerBaseline.equalWeight;
  bool _robustOptimization = false;
  bool _showRegimePerformance = true;
  double _riskAversion = 3.0;
  double _targetPct = 10.0;
  double _globalMinPct = 0.0;
  double _globalMaxPct = 100.0;
  double _maxTurnoverPct = 100.0;
  double _costBps = 10.0;
  int _activeTab = 0;
  final Map<String, ({double min, double max})> _perAssetBounds = {};
  final Map<String, AssetGroup> _assetGroups = {};
  final Map<AssetGroup, ({double min, double max})> _groupBoundsPct = {
    AssetGroup.equities: (min: 0.0, max: 100.0),
    AssetGroup.fixedIncome: (min: 0.0, max: 100.0),
    AssetGroup.hedges: (min: 0.0, max: 100.0),
  };

  final TextEditingController _bulkController = TextEditingController();
  final GlobalKey _pageCaptureKey = GlobalKey();
  String _bulkStatus = '';
  List<String> _suggestions = const [];

  WorkspaceContext get _ws => WorkspaceContext.instance;

  static const _palette = [
    AppColors.accent,
    AppColors.positive,
    AppColors.warning,
    Color(0xFFA855F7),
    Color(0xFFF43F5E),
    Color(0xFF06B6D4),
    Color(0xFF84CC16),
    Color(0xFFF97316),
  ];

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

  ({double min, double max}) _boundsFor(String ticker) {
    return _perAssetBounds[ticker] ?? (min: _globalMinPct, max: _globalMaxPct);
  }

  void _applyWeightsToWorkspace(
    PortfolioOptimizationResult res, {
    bool openBacktest = false,
  }) {
    final map = <String, double>{
      for (final r in res.assetRows) r.ticker: r.optimalWeight * 100.0,
    };
    _ws.setActiveTickers(
      res.assetRows.map((r) => r.ticker).toList(),
      focus: _ws.focusTicker,
      weightsPct: map,
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          openBacktest
              ? 'Applied ${res.goal.label} weights — opening Portfolio Backtest...'
              : 'Applied ${res.goal.label} weights to Workspace.',
        ),
      ),
    );
    if (openBacktest) {
      _ws.requestOpenTool('portfolio-backtest');
    }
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
    final fundMap = {for (final f in allFunds) f.ticker: f};
    final activeFunds = _ws.activeTickers
        .map((t) => fundMap[t])
        .whereType<FactorFund>()
        .toList();

    final effectiveBounds = <String, ({double min, double max})>{
      for (final f in activeFunds) f.ticker: _boundsFor(f.ticker),
    };

    final optKey =
        '${activeFunds.map((f) => f.ticker).join(",")}|${benchFund.ticker}|'
        '${allFunds.length}|${_goal.name}|${_covEstimator.name}|${_baseline.name}|'
        '$_robustOptimization|${activeFunds.map((f) => _ws.weightsPct[f.ticker] ?? "").join(",")}|'
        '${effectiveBounds.entries.map((e) => "${e.key}:${e.value.min}-${e.value.max}").join(",")}|'
        '${_assetGroups.entries.map((e) => "${e.key}:${e.value}").join(",")}|'
        '${_groupBoundsPct.entries.map((e) => "${e.key}:${e.value.min}-${e.value.max}").join(",")}|'
        '$_maxTurnoverPct|$_costBps|${_ws.riskFreeRateAnnual}|'
        '$_riskAversion|$_targetPct|${_ws.dateWindow.months}|${asOfYm ?? ""}';
    PortfolioOptimizationResult? res;
    String? optErr;
    if (_cachedOptKey == optKey) {
      res = _cachedOptRes;
      optErr = _cachedOptErr;
    } else {
      try {
        res = runMultiObjectiveOptimization(
          funds: activeFunds,
          goal: _goal,
          benchmark: benchFund,
          factorSeries: effFactorSeries,
          covEstimator: _covEstimator,
          baseline: _baseline,
          robustOptimization: _robustOptimization,
          workspaceWeights: _ws.weightsPct,
          assetBoundsPct: effectiveBounds,
          assetGroups: _assetGroups.isEmpty ? null : _assetGroups,
          groupBoundsPct: _assetGroups.isEmpty ? null : _groupBoundsPct,
          maxTurnoverPct: _maxTurnoverPct < 100.0 ? _maxTurnoverPct : null,
          transactionCostBps: _costBps,
          rf: _ws.riskFreeRateAnnual,
          riskAversion: _riskAversion,
          targetValue: _targetPct / 100.0,
          maxMonths: _ws.dateWindow.months,
        );
      } catch (e) {
        optErr = e.toString();
      }
      _cachedOptKey = optKey;
      _cachedOptRes = res;
      _cachedOptErr = optErr;
    }

    return StudioScaffold(
      captureKey: _pageCaptureKey,
      title: 'Portfolio Optimization Studio',
      subtitle: res == null
          ? 'Select at least 2 active tickers'
          : '${res.tickers.length} assets · ${res.goal.label} · ${res.covEstimator.label} (κ = ${res.usedConditionNumber.toStringAsFixed(1)}) · ${res.startDate} → ${res.endDate}',
      jsonIoButton: ToolJsonIoButton(
          toolId: 'portfolio_optimizer',
          buildExportEnvelope: () => ToolIoEnvelope.now(
            tool: 'portfolio_optimizer',
            dataSnapshotId: MarketSnapshotService.idForFactorFunds(
              [...activeFunds, benchFund],
              factorSeries: effFactorSeries,
              asOfDate: asOfYm,
            ),
            asOfDate: asOfYm,
            provenance: buildFundsProvenanceSummary(
              [...activeFunds, benchFund],
              factorSeries: effFactorSeries,
              asOfDate: asOfYm,
            ),
            inputs: {
              'goal': _goal.name,
              'covEstimator': _covEstimator.name,
              'riskAversion': _riskAversion,
              'targetValue': _targetPct / 100.0,
            },
            outputs: res == null
                ? null
                : {
                    'goal': res.goal.name,
                    'covEstimator': res.covEstimator.name,
                    'benchmarkTicker': res.benchmarkTicker,
                    'tickers': res.tickers,
                    'sampleMonths': res.sampleMonths,
                    'shrinkageIntensity': res.shrinkageIntensity,
                    'usedConditionNumber': res.usedConditionNumber,
                  },
          ),
          onImportEnvelope: (env) {
            final inp = env.inputs;
            setState(() {
              if (inp['goal'] is String) {
                final name = inp['goal'] as String;
                _goal = OptimizationGoal.values.firstWhere(
                  (g) => g.name == name,
                  orElse: () => _goal,
                );
              }
              if (inp['covEstimator'] is String) {
                final name = inp['covEstimator'] as String;
                _covEstimator = CovarianceEstimator.values.firstWhere(
                  (c) => c.name == name,
                  orElse: () => _covEstimator,
                );
              }
              if (inp['riskAversion'] is num) {
                _riskAversion = (inp['riskAversion'] as num).toDouble();
              }
              if (inp['targetValue'] is num) {
                _targetPct = (inp['targetValue'] as num).toDouble() * 100.0;
              }
            });
          },
        ),
        marketDbButton: TickerImportButton(onImported: () => setState(() {})),
        headerActions: [
          IconButton(
            tooltip: 'Log thesis to Hypothesis Journal',
            icon: const Icon(Icons.menu_book_outlined, size: 18),
            onPressed: res == null
                ? null
                : () {
                    final r = res;
                    if (r == null) return;
                    showQuickLogHypothesisDialog(
                      context,
                      initialTickers: r.tickers,
                      initialBenchmark: r.benchmarkTicker,
                      initialDecision: HypothesisDecision.swap,
                      initialCategory: HypothesisCategory.positionThesis,
                      initialSummary:
                          'Optimize ${r.tickers.join(', ')} (${r.goal.label})',
                    );
                  },
          ),
        ],
        exportButton: ExportMenuButton(
          buildPayload: res == null
              ? null
              : () => ExportPayload(
                  baseFileName: 'portfolio_optimizer_${_goal.name}',
                  pngBoundaryKey: _pageCaptureKey,
                  csvHeaders: const [
                    'Ticker',
                    'Optimal_Wgt_%',
                    'Baseline_Wgt_%',
                    'Optimal_Risk_%',
                    'Baseline_Risk_%',
                    'Exp_Ret_%',
                    'Standalone_Vol_%',
                  ],
                  csvRows: [
                    for (final r in res!.assetRows)
                      [
                        r.ticker,
                        (r.optimalWeight * 100).toStringAsFixed(2),
                        (r.baselineWeight * 100).toStringAsFixed(2),
                        (r.optimalRiskContrib * 100).toStringAsFixed(2),
                        (r.baselineRiskContrib * 100).toStringAsFixed(2),
                        (r.expectedReturn * 100).toStringAsFixed(2),
                        (r.standaloneVol * 100).toStringAsFixed(2),
                      ],
                  ],
                  jsonPayload: {
                    'goal': _goal.name,
                    'covEstimator': _covEstimator.name,
                    'optimalSharpe': res.optimalMetrics.sharpe,
                    'baselineSharpe': res.baselineMetrics.sharpe,
                  },
                ),
        ),
        portfoliosButton: PortfolioPickerButton(
          label: 'Save / Load Optimal',
          currentHoldings: () => res == null
              ? [
                  for (final t in _ws.activeTickers)
                    PortfolioHolding(
                      ticker: t,
                      weightPct:
                          _ws.weightsPct[t] ??
                          (100.0 / _ws.activeTickers.length),
                    ),
                ]
              : [
                  for (final r in res.assetRows)
                    PortfolioHolding(
                      ticker: r.ticker,
                      weightPct: r.optimalWeight * 100.0,
                    ),
                ],
          currentBenchmark: () => _ws.benchmarkTicker,
          onLoadPortfolio: (p) async {
            final tickers = [for (final h in p.holdings) h.ticker];
            final resolved = await TickerUniverseStore.instance.resolveTickers(
              tickers,
              ds.preloadedFunds,
            );
            if (!mounted) return;
            final foundTickers = [for (final f in resolved.found) f.ticker];
            final weights = {for (final h in p.holdings) h.ticker: h.weightPct};
            if (foundTickers.isNotEmpty) {
              _ws.setActiveTickers(foundTickers, weightsPct: weights);
            } else {
              _ws.setActiveTickers(tickers, weightsPct: weights);
            }
            if (p.benchmarkTicker.isNotEmpty) {
              _ws.setBenchmarkTicker(p.benchmarkTicker);
            }
            setState(() {});
          },
        ),
      sidebar: _buildSidebar(allFunds, benchPool, benchFund, activeFunds),
      sections: [
        if (optErr != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                optErr,
                style: const TextStyle(color: AppColors.negative),
              ),
            ),
          )
        else if (res != null) ...[
          _buildScorecards(res),
          Align(alignment: Alignment.centerLeft, child: _buildViewTabs()),
          if (_activeTab == 0) ...[
            if (res.mandateComparison.isNotEmpty) _buildAllMandatesTable(res),
            _buildDonutsRow(res),
            _twoCol(
              _buildMetricsComparisonTable(res),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildTrailingReturnsTable(res),
                  const SizedBox(height: 12),
                  _buildAssetWeightsTable(res),
                ],
              ),
            ),
          ] else if (_activeTab == 1) ...[
            _buildHistoryCharts(res),
            _twoCol(
              _buildTrailingReturnsTable(res),
              res.walkForwardOos != null
                  ? _buildWalkForwardSection(res)
                  : const SizedBox.shrink(),
            ),
            if (activeFunds.length >= 2) ...[
              const SizedBox(height: 12),
              WalkForwardValidatorCard.optimizer(
                funds: activeFunds,
                benchmark: benchFund,
                annualRf: _ws.riskFreeRateAnnual,
                asOfDate: asOfYm,
              ),
            ],
            _buildDrawdownAndRollingSection(res),
          ] else if (_activeTab == 2) ...[
            if (res.frontier.length >= 2) _buildFrontierSection(res),
            if (_showRegimePerformance && res.regimeRows.isNotEmpty)
              _twoCol(_buildCorrelationSection(res), _buildRegimeTable(res))
            else
              _buildCorrelationSection(res),
            if (res.optimalFactorReg != null && res.providedFactorReg != null)
              _buildFactorExposureTable(res),
          ] else ...[
            CustomizableDashboardGrid(
              storageKey: 'portfolio_optimizer_all',
              items: [
                if (res.mandateComparison.isNotEmpty)
                  DashboardItem(
                    id: 'mandates',
                    title: 'All-Mandate Comparison Matrix',
                    defaultFullWidth: true,
                    defaultRows: 6,
                    canAutoFit: true,
                    child: _buildAllMandatesTable(res),
                  ),
                DashboardItem(
                  id: 'donut_provided',
                  title: 'Provided Portfolio Donut',
                  defaultSpan: 4,
                  defaultRows: 8,
                  preferredAspectRatio: 1.3,
                  child: _buildProvidedDonut(res),
                ),
                DashboardItem(
                  id: 'donut_optimal',
                  title: 'Optimal Portfolio Donut',
                  defaultSpan: 4,
                  defaultRows: 8,
                  preferredAspectRatio: 1.3,
                  child: _buildOptimalDonut(res),
                ),
                DashboardItem(
                  id: 'donut_risk',
                  title: 'Optimal Risk Contribution Donut',
                  defaultSpan: 4,
                  defaultRows: 8,
                  preferredAspectRatio: 1.3,
                  child: _buildRiskDonut(res),
                ),
                DashboardItem(
                  id: 'metrics',
                  title: 'Portfolio Performance Metrics',
                  defaultFullWidth: false,
                  defaultRows: 11,
                  canAutoFit: true,
                  child: _buildMetricsComparisonTable(res),
                ),
                DashboardItem(
                  id: 'trailing',
                  title: 'Trailing Returns',
                  defaultFullWidth: false,
                  defaultRows: 5,
                  canAutoFit: true,
                  child: _buildTrailingReturnsTable(res),
                ),
                DashboardItem(
                  id: 'weights',
                  title: 'Asset Weights & Contributions',
                  defaultFullWidth: false,
                  defaultRows: 5,
                  canAutoFit: true,
                  child: _buildAssetWeightsTable(res),
                ),
                DashboardItem(
                  id: 'portfolio_growth',
                  title: 'Portfolio Growth (\$10,000 Initial)',
                  defaultFullWidth: true,
                  defaultRows: 10,
                  preferredAspectRatio: 2.5,
                  child: _buildPortfolioGrowthChart(res),
                ),
                if (res.annualRows.isNotEmpty)
                  DashboardItem(
                    id: 'annual_returns',
                    title: 'Annual Returns (Optimal vs. Provided)',
                    defaultFullWidth: true,
                    defaultRows: 10,
                    preferredAspectRatio: 2.5,
                    child: _buildAnnualReturnsChart(res),
                  ),
                if (res.walkForwardOos != null)
                  DashboardItem(
                    id: 'walk_forward',
                    title: 'Walk-Forward Validation',
                    defaultFullWidth: true,
                    defaultRows: 10,
                    preferredAspectRatio: 2.3,
                    child: _buildWalkForwardSection(res),
                  ),
                if (res.optimalFactorReg != null && res.providedFactorReg != null)
                  DashboardItem(
                    id: 'factor_exposure',
                    title: 'Factor Exposure',
                    defaultFullWidth: true,
                    defaultRows: 8,
                    canAutoFit: true,
                    child: _buildFactorExposureTable(res),
                  ),
                if (res.frontier.length >= 2) ...[
                  DashboardItem(
                    id: 'efficient_frontier',
                    title: 'Efficient Frontier & Portfolio Placement',
                    defaultFullWidth: false,
                    defaultRows: 11,
                    preferredAspectRatio: 1.45,
                    child: _buildEfficientFrontierChart(res),
                  ),
                  DashboardItem(
                    id: 'frontier_transition',
                    title: 'Portfolio Transition Map',
                    defaultFullWidth: false,
                    defaultRows: 12,
                    preferredAspectRatio: 1.35,
                    child: _buildFrontierTransitionChart(res),
                  ),
                ],
                DashboardItem(
                  id: 'correlation',
                  title: 'Asset Correlation Matrix',
                  defaultSpan: 7,
                  defaultRows: 8,
                  preferredAspectRatio: 1.4,
                  child: _buildCorrelationSection(res),
                ),
                if (_showRegimePerformance && res.regimeRows.isNotEmpty)
                  DashboardItem(
                    id: 'regimes',
                    title: 'Market Regime Performance',
                    defaultFullWidth: false,
                    defaultRows: 5,
                    canAutoFit: true,
                    child: _buildRegimeTable(res),
                  ),
                DashboardItem(
                  id: 'drawdown_chart',
                  title: 'Historical Drawdowns (%)',
                  defaultSpan: 12,
                  defaultRows: 10,
                  preferredAspectRatio: 2.6,
                  child: _buildHistoricalDrawdownChart(res),
                ),
                if (res.rolling3YDates.length >= 2)
                  DashboardItem(
                    id: 'rolling_return',
                    title: 'Rolling 36M Annualized Return (%)',
                    defaultSpan: 12,
                    defaultRows: 10,
                    preferredAspectRatio: 2.5,
                    child: _buildRollingReturnChart(res),
                  ),
                if (res.optimalTopDrawdowns.isNotEmpty)
                  DashboardItem(
                    id: 'top_drawdowns',
                    title: 'Top Drawdown Periods',
                    defaultSpan: 6,
                    defaultRows: 6,
                    canAutoFit: true,
                    child: _buildTopDrawdownsTable(res),
                  ),
              ],
            ),
          ],
        ],
      ],
    );
  }

  Widget _twoCol(Widget left, Widget right) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 920) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              left,
              const SizedBox(height: 12),
              right,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: left),
            const SizedBox(width: 12),
            Expanded(child: right),
          ],
        );
      },
    );
  }

  Widget _buildViewTabs() {
    const tabs = [
      (0, 'Overview', Icons.dashboard_outlined),
      (1, 'Performance', Icons.show_chart_rounded),
      (2, 'Frontier & Risk', Icons.scatter_plot_outlined),
      (3, 'All', Icons.view_agenda_outlined),
    ];
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (idx, label, icon) in tabs) ...[
            InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () => setState(() => _activeTab = idx),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: _activeTab == idx
                      ? AppColors.accent.withValues(alpha: 0.16)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: _activeTab == idx
                        ? AppColors.accent.withValues(alpha: 0.45)
                        : Colors.transparent,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      icon,
                      size: 14,
                      color: _activeTab == idx
                          ? AppColors.accent
                          : AppColors.textSecondary,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: _activeTab == idx
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: _activeTab == idx
                            ? AppColors.accent
                            : AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSidebar(
    List<FactorFund> allFunds,
    List<FactorFund> benchPool,
    FactorFund benchFund,
    List<FactorFund> activeFunds,
  ) {
    final indexed = TickerUniverseStore.instance.indexedCount;
    final showTargetSlider =
        _goal == OptimizationGoal.targetReturn ||
        _goal == OptimizationGoal.targetRisk ||
        _goal == OptimizationGoal.minCvarTargetRet ||
        _goal == OptimizationGoal.maxRetTargetCvar ||
        _goal == OptimizationGoal.maxExcessTargetTe ||
        _goal == OptimizationGoal.minMaxDrawdown ||
        _goal == OptimizationGoal.maxOmega ||
        _goal == OptimizationGoal.maxSortino;
    final targetLabel = switch (_goal) {
      OptimizationGoal.targetRisk => 'Max Annual Volatility',
      OptimizationGoal.maxRetTargetCvar => 'Max Tail Risk (|CVaR 95%|)',
      OptimizationGoal.maxExcessTargetTe => 'Max Tracking Error',
      _ => 'Min Target Annual Return',
    };
    final showUtilitySlider = _goal == OptimizationGoal.maxUtility;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Flexible(
                  child: Text(
                    'Optimization Mandate',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                const InfoBubbleIcon(
                  title: 'Optimization Mandate',
                  message: 'Choose the mathematical objective: Max Sharpe (tangency), Min Volatility (GMV), Equal Risk Contribution (Risk Parity), Hierarchical Risk Parity (HRP), Min CVaR (95% tail-risk), Max Utility, or Target Return/Risk.',
                  size: 13,
                ),
              ],
            ),
            const SizedBox(height: 4),
            DropdownButtonFormField<OptimizationGoal>(
              isExpanded: true,
              initialValue: _goal,
              dropdownColor: AppColors.surfaceElevated,
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
              ),
              items: OptimizationGoal.values
                  .map((g) => DropdownMenuItem(value: g, child: Text(g.label)))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _goal = v);
              },
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                const Flexible(
                  child: Text(
                    'Covariance Estimator',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                const InfoBubbleIcon(
                  title: 'Ledoit-Wolf Shrinkage',
                  message: 'Sample covariance matrices can amplify estimation noise into extreme corner weights. Ledoit-Wolf shrinks sample covariances toward a constant-correlation target, lowering condition number κ(Σ) and stabilizing out-of-sample weights.',
                  size: 13,
                ),
              ],
            ),
            const SizedBox(height: 4),
            DropdownButtonFormField<CovarianceEstimator>(
              isExpanded: true,
              initialValue: _covEstimator,
              dropdownColor: AppColors.surfaceElevated,
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
              ),
              items: CovarianceEstimator.values
                  .map((c) => DropdownMenuItem(value: c, child: Text(c.label)))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _covEstimator = v);
              },
            ),
            const SizedBox(height: 10),
            const Text(
              'Comparison Baseline',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 4),
            DropdownButtonFormField<OptimizerBaseline>(
              isExpanded: true,
              initialValue: _baseline,
              dropdownColor: AppColors.surfaceElevated,
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
              ),
              items: OptimizerBaseline.values
                  .map((b) => DropdownMenuItem(value: b, child: Text(b.label)))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _baseline = v);
              },
            ),
            const SizedBox(height: 10),
            const Text(
              'Benchmark',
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
            const SizedBox(height: 10),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text(
                'Robust Optimization (Resampled)',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
              value: _robustOptimization,
              onChanged: (v) => setState(() => _robustOptimization = v),
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text(
                'Show Regime Performance',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
              value: _showRegimePerformance,
              onChanged: (v) => setState(() => _showRegimePerformance = v),
            ),
            const SizedBox(height: 8),
            ParameterSliderGroup(
              title: 'Constraints & Targets',
              infoText: 'Cap min/max allocation weights to avoid single-asset concentration.',
              items: [
                if (showTargetSlider)
                  ParameterSliderItem(
                    id: 'target',
                    label: targetLabel,
                    value: _targetPct,
                    min: 2.0,
                    max: 30.0,
                    divisions: 28,
                    formatValue: (v) => '${v.toStringAsFixed(1)}%',
                  ),
                if (showUtilitySlider)
                  ParameterSliderItem(
                    id: 'riskAversion',
                    label: 'Risk Aversion (λ)',
                    value: _riskAversion,
                    min: 1.0,
                    max: 10.0,
                    divisions: 18,
                    formatValue: (v) => v.toStringAsFixed(1),
                  ),
                ParameterSliderItem(
                  id: 'minW',
                  label: 'Global Min Weight %',
                  value: _globalMinPct,
                  min: 0.0,
                  max: 25.0,
                  divisions: 25,
                  formatValue: (v) => '${v.toStringAsFixed(0)}%',
                ),
                ParameterSliderItem(
                  id: 'maxW',
                  label: 'Global Max Weight %',
                  value: _globalMaxPct,
                  min: 15.0,
                  max: 100.0,
                  divisions: 17,
                  formatValue: (v) => '${v.toStringAsFixed(0)}%',
                ),
                ParameterSliderItem(
                  id: 'maxTo',
                  label: 'Max One-Way Turnover %',
                  value: _maxTurnoverPct,
                  min: 10.0,
                  max: 100.0,
                  divisions: 18,
                  formatValue: (v) =>
                      v >= 100.0 ? 'Uncapped' : '${v.toStringAsFixed(0)}%',
                ),
                ParameterSliderItem(
                  id: 'costBps',
                  label: 'Rebalance Cost (bps)',
                  value: _costBps,
                  min: 0.0,
                  max: 50.0,
                  divisions: 10,
                  formatValue: (v) => '${v.toStringAsFixed(0)} bps',
                ),
              ],
              onChanged: (id, val) => setState(() {
                if (id == 'target') _targetPct = val;
                if (id == 'riskAversion') _riskAversion = val;
                if (id == 'minW') {
                  _globalMinPct = val;
                  _perAssetBounds.clear();
                }
                if (id == 'maxW') {
                  _globalMaxPct = val;
                  _perAssetBounds.clear();
                }
                if (id == 'maxTo') _maxTurnoverPct = val;
                if (id == 'costBps') _costBps = val;
              }),
            ),
            if (activeFunds.isNotEmpty) ...[
              const SizedBox(height: 8),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text(
                  'Per-Asset Weight Bounds',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
                children: activeFunds.map((f) {
                  final b = _boundsFor(f.ticker);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              f.ticker,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              '${b.min.toStringAsFixed(0)}% – ${b.max.toStringAsFixed(0)}%',
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                        RangeSlider(
                          values: RangeValues(
                            b.min.clamp(0.0, 100.0),
                            b.max.clamp(0.0, 100.0),
                          ),
                          min: 0.0,
                          max: 100.0,
                          divisions: 20,
                          onChanged: (rv) {
                            setState(() {
                              _perAssetBounds[f.ticker] = (
                                min: rv.start,
                                max: rv.end,
                              );
                            });
                          },
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text(
                  'Asset Group / Sleeve Caps',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
                children: [
                  for (final f in activeFunds)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 54,
                            child: Text(
                              f.ticker,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Expanded(
                            child: DropdownButtonFormField<AssetGroup>(
                              isExpanded: true,
                              initialValue:
                                  _assetGroups[f.ticker] ?? AssetGroup.other,
                              dropdownColor: AppColors.surfaceElevated,
                              decoration: const InputDecoration(
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 6,
                                ),
                              ),
                              items: AssetGroup.values
                                  .map(
                                    (g) => DropdownMenuItem(
                                      value: g,
                                      child: Text(
                                        g.label,
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (g) {
                                if (g != null) {
                                  setState(() => _assetGroups[f.ticker] = g);
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 6),
                  for (final grp in [
                    AssetGroup.equities,
                    AssetGroup.fixedIncome,
                    AssetGroup.hedges,
                  ])
                    (() {
                      final gb = _groupBoundsPct[grp] ?? (min: 0.0, max: 100.0);
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '${grp.label} Cap',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                '${gb.min.toStringAsFixed(0)}% – ${gb.max.toStringAsFixed(0)}%',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                          RangeSlider(
                            values: RangeValues(gb.min, gb.max),
                            min: 0.0,
                            max: 100.0,
                            divisions: 20,
                            onChanged: (rv) {
                              setState(() {
                                _groupBoundsPct[grp] = (
                                  min: rv.start,
                                  max: rv.end,
                                );
                              });
                            },
                          ),
                        ],
                      );
                    })(),
                ],
              ),
            ],
            const SizedBox(height: 12),
            TickerUniverseBar(
              label: 'Asset Universe (min 2 assets)',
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

  Widget _buildScorecards(PortfolioOptimizationResult res) {
    final opt = res.optimalMetrics;
    final base = res.baselineMetrics;
    final dSharpe = opt.sharpe - base.sharpe;

    return ScorecardGrid(
      metrics: [
        ScorecardMetric(
          title: 'Optimal Return',
          value: '${(opt.expectedReturn * 100).toStringAsFixed(2)}%',
          subtitle:
              'Baseline: ${(base.expectedReturn * 100).toStringAsFixed(2)}%',
          valueColor: opt.expectedReturn >= base.expectedReturn
              ? AppColors.positive
              : AppColors.accent,
        ),
        ScorecardMetric(
          title: 'Optimal Volatility',
          value: '${(opt.volatility * 100).toStringAsFixed(2)}%',
          subtitle: 'Baseline: ${(base.volatility * 100).toStringAsFixed(2)}%',
          valueColor: opt.volatility <= base.volatility
              ? AppColors.positive
              : AppColors.warning,
          traceBuilder: () => FormulaCatalog.fromCatalog(
            metric: 'volatility',
            value: '${(opt.volatility * 100).toStringAsFixed(2)}%',
            terms: {
              'kappa(Sigma)': res.usedConditionNumber.toStringAsFixed(1),
              'shrinkage': '${(res.shrinkageIntensity * 100).toStringAsFixed(0)}%',
            },
          )!,
        ),
        ScorecardMetric(
          title: 'Sharpe / Sortino',
          value:
              '${opt.sharpe.toStringAsFixed(2)} / ${opt.sortino.toStringAsFixed(2)}',
          subtitle:
              'Δ Sharpe vs. base: ${dSharpe >= 0 ? '+' : ''}${dSharpe.toStringAsFixed(2)}',
          valueColor: dSharpe >= 0 ? AppColors.positive : AppColors.accent,
          traceBuilder: () => FormulaCatalog.fromCatalog(
            metric: 'sharpe',
            value: opt.sharpe.toStringAsFixed(2),
            terms: {
              'R_p': '${(opt.expectedReturn * 100).toStringAsFixed(2)}%',
              'sigma_p': '${(opt.volatility * 100).toStringAsFixed(2)}%',
              'Sortino': opt.sortino.toStringAsFixed(2),
            },
          )!,
        ),
        ScorecardMetric(
          title: 'CVaR 95% · κ(Σ)',
          value:
              '${(opt.cvar95 * 100).toStringAsFixed(1)}% · ${res.usedConditionNumber.toStringAsFixed(1)}',
          subtitle: res.covEstimator == CovarianceEstimator.ledoitWolf
              ? 'Shrinkage δ=${(res.shrinkageIntensity * 100).toStringAsFixed(0)}% (raw κ=${res.sampleConditionNumber.toStringAsFixed(1)})'
              : 'Raw sample covariance',
          infoText: 'CVaR 95% measures annualized expected loss in the worst 5% of months. Condition number κ(Σ) measures covariance matrix stability (lower is more stable).',
        ),
      ],
    );
  }

  Widget _buildProvidedDonut(PortfolioOptimizationResult res) {
    final baseSlices = [
      for (int i = 0; i < res.assetRows.length; i++)
        DonutSlice(
          label: res.assetRows[i].ticker,
          valuePct: res.assetRows[i].baselineWeight * 100.0,
          color: _palette[i % _palette.length],
        ),
    ];
    return ChartCard(
      title: 'Provided Portfolio (${res.baseline.label})',
      child: CompositionChart(
        storageId: 'opt_donut_provided',
        slices: baseSlices,
      ),
    );
  }

  Widget _buildOptimalDonut(PortfolioOptimizationResult res) {
    final optSlices = [
      for (int i = 0; i < res.assetRows.length; i++)
        DonutSlice(
          label: res.assetRows[i].ticker,
          valuePct: res.assetRows[i].optimalWeight * 100.0,
          color: _palette[i % _palette.length],
        ),
    ];
    return ChartCard(
      title: 'Optimal Portfolio (${res.goal.label})',
      infoText: 'Target capital weights solving the selected mandate under your min/max bounds.',
      child: CompositionChart(
        storageId: 'opt_donut_optimal',
        slices: optSlices,
      ),
    );
  }

  Widget _buildRiskDonut(PortfolioOptimizationResult res) {
    final riskSlices = [
      for (int i = 0; i < res.assetRows.length; i++)
        DonutSlice(
          label: res.assetRows[i].ticker,
          valuePct: math.max(0.0, res.assetRows[i].optimalRiskContrib * 100.0),
          color: _palette[i % _palette.length],
        ),
    ];
    return ChartCard(
      title: 'Optimal Risk Contribution (%)',
      infoText: 'Share of total portfolio variance contributed by each asset. Compare against capital weights to spot hidden risk concentration.',
      child: CompositionChart(
        storageId: 'opt_donut_risk',
        slices: riskSlices,
      ),
    );
  }

  Widget _buildDonutsRow(PortfolioOptimizationResult res) {
    final baseSlices = [
      for (int i = 0; i < res.assetRows.length; i++)
        DonutSlice(
          label: res.assetRows[i].ticker,
          valuePct: res.assetRows[i].baselineWeight * 100.0,
          color: _palette[i % _palette.length],
        ),
    ];
    final optSlices = [
      for (int i = 0; i < res.assetRows.length; i++)
        DonutSlice(
          label: res.assetRows[i].ticker,
          valuePct: res.assetRows[i].optimalWeight * 100.0,
          color: _palette[i % _palette.length],
        ),
    ];
    final riskSlices = [
      for (int i = 0; i < res.assetRows.length; i++)
        DonutSlice(
          label: res.assetRows[i].ticker,
          valuePct: math.max(0.0, res.assetRows[i].optimalRiskContrib * 100.0),
          color: _palette[i % _palette.length],
        ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final bCard = ChartCard(
          title: 'Provided Portfolio (${res.baseline.label})',
          child: AllocationDonutChart(slices: baseSlices),
        );
        final wCard = ChartCard(
          title: 'Optimal Portfolio (${res.goal.label})',
          infoText: 'Target capital weights solving the selected mandate under your min/max bounds.',
          child: AllocationDonutChart(slices: optSlices),
        );
        final rCard = ChartCard(
          title: 'Optimal Risk Contribution (%)',
          infoText: 'Share of total portfolio variance contributed by each asset. Compare against capital weights to spot hidden risk concentration.',
          child: AllocationDonutChart(slices: riskSlices),
        );
        final cardHeight = 365.0 + res.assetRows.length * 28.0;
        Widget minBox(Widget child) => ConstrainedBox(
          constraints: BoxConstraints(minHeight: cardHeight),
          child: child,
        );
        if (constraints.maxWidth >= 860) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: minBox(bCard)),
              const SizedBox(width: 12),
              Expanded(child: minBox(wCard)),
              const SizedBox(width: 12),
              Expanded(child: minBox(rCard)),
            ],
          );
        }
        if (constraints.maxWidth >= 560) {
          return Column(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: minBox(bCard)),
                  const SizedBox(width: 12),
                  Expanded(child: minBox(wCard)),
                ],
              ),
              const SizedBox(height: 12),
              rCard,
            ],
          );
        }
        return Column(
          children: [
            bCard,
            const SizedBox(height: 12),
            wCard,
            const SizedBox(height: 12),
            rCard,
          ],
        );
      },
    );
  }

  Widget _buildMetricsComparisonTable(PortfolioOptimizationResult res) {
    final o = res.optimalMetrics;
    final b = res.baselineMetrics;
    final m = res.benchmarkMetrics;

    DataRow row(
      String metric,
      String bStr,
      String oStr,
      String mStr,
      double diff, {
      bool lowerIsBetter = false,
    }) {
      final good = lowerIsBetter ? diff < 0 : diff > 0;
      final col = diff.abs() < 1e-4
          ? AppColors.textSecondary
          : (good ? AppColors.positive : AppColors.negative);
      return DataRow(
        cells: [
          DataCell(
            Text(metric, style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          DataCell(Text(bStr)),
          DataCell(
            Text(
              oStr,
              style: TextStyle(fontWeight: FontWeight.w700, color: col),
            ),
          ),
          DataCell(Text(mStr)),
        ],
      );
    }

    return AnalyticsTableCard(
      title:
          'Portfolio Performance (Provided vs. Optimal vs. ${res.benchmarkTicker})',
      trailing: Wrap(
        spacing: 8,
        children: [
          FilledButton.icon(
            onPressed: () => _applyWeightsToWorkspace(res),
            icon: const Icon(Icons.sync, size: 16),
            label: const Text('Apply to Workspace'),
          ),
          OutlinedButton.icon(
            onPressed: () => _applyWeightsToWorkspace(res, openBacktest: true),
            icon: const Icon(Icons.play_arrow, size: 16),
            label: const Text('Backtest Optimal'),
          ),
        ],
      ),
      columns: [
        const DataColumn(label: Text('Metric')),
        const DataColumn(label: Text('Provided'), numeric: true),
        const DataColumn(label: Text('Optimal'), numeric: true),
        DataColumn(label: Text(res.benchmarkTicker), numeric: true),
      ],
      rows: [
        row('Start Balance', '\$10,000', '\$10,000', '\$10,000', 0),
        row(
          'End Balance',
          '\$${b.endBalance.toStringAsFixed(0)}',
          '\$${o.endBalance.toStringAsFixed(0)}',
          '\$${m.endBalance.toStringAsFixed(0)}',
          o.endBalance - b.endBalance,
        ),
        row(
          'Annualized Return (CAGR)',
          '${(b.cagr * 100).toStringAsFixed(2)}%',
          '${(o.cagr * 100).toStringAsFixed(2)}%',
          '${(m.cagr * 100).toStringAsFixed(2)}%',
          o.cagr - b.cagr,
        ),
        row(
          'Annual Volatility',
          '${(b.volatility * 100).toStringAsFixed(2)}%',
          '${(o.volatility * 100).toStringAsFixed(2)}%',
          '${(m.volatility * 100).toStringAsFixed(2)}%',
          o.volatility - b.volatility,
          lowerIsBetter: true,
        ),
        row(
          'Best Year',
          '${(b.bestYear * 100).toStringAsFixed(2)}%',
          '${(o.bestYear * 100).toStringAsFixed(2)}%',
          '${(m.bestYear * 100).toStringAsFixed(2)}%',
          o.bestYear - b.bestYear,
        ),
        row(
          'Worst Year',
          '${(b.worstYear * 100).toStringAsFixed(2)}%',
          '${(o.worstYear * 100).toStringAsFixed(2)}%',
          '${(m.worstYear * 100).toStringAsFixed(2)}%',
          o.worstYear - b.worstYear,
        ),
        row(
          'Max Drawdown',
          '${(b.maxDrawdown * 100).toStringAsFixed(2)}%',
          '${(o.maxDrawdown * 100).toStringAsFixed(2)}%',
          '${(m.maxDrawdown * 100).toStringAsFixed(2)}%',
          o.maxDrawdown - b.maxDrawdown,
        ),
        row(
          'Sharpe Ratio',
          b.sharpe.toStringAsFixed(2),
          o.sharpe.toStringAsFixed(2),
          m.sharpe.toStringAsFixed(2),
          o.sharpe - b.sharpe,
        ),
        row(
          'Sortino Ratio',
          b.sortino.toStringAsFixed(2),
          o.sortino.toStringAsFixed(2),
          m.sortino.toStringAsFixed(2),
          o.sortino - b.sortino,
        ),
        row(
          'Tail Risk (CVaR 95%)',
          '${(b.cvar95 * 100).toStringAsFixed(1)}%',
          '${(o.cvar95 * 100).toStringAsFixed(1)}%',
          '${(m.cvar95 * 100).toStringAsFixed(1)}%',
          o.cvar95 - b.cvar95,
        ),
        row(
          'Benchmark Correlation',
          b.benchCorr.toStringAsFixed(2),
          o.benchCorr.toStringAsFixed(2),
          '1.00',
          0,
        ),
        row(
          'Effective Risk Bets (ENB)',
          b.effectiveBets.toStringAsFixed(2),
          o.effectiveBets.toStringAsFixed(2),
          '1.00',
          o.effectiveBets - b.effectiveBets,
        ),
        row(
          'One-Way Turnover',
          '0.0%',
          '${res.oneWayTurnoverPct.toStringAsFixed(1)}%',
          '—',
          0,
        ),
        row(
          'Net CAGR (${_costBps.toStringAsFixed(0)} bps)',
          '${(b.cagr * 100).toStringAsFixed(2)}%',
          '${(res.netCagr * 100).toStringAsFixed(2)}%',
          '${(m.cagr * 100).toStringAsFixed(2)}%',
          res.netCagr - b.cagr,
        ),
      ],
    );
  }

  Widget _buildAllMandatesTable(PortfolioOptimizationResult res) {
    String shortLabel(OptimizationGoal g) => switch (g) {
      OptimizationGoal.maxSharpe => 'Max Sharpe',
      OptimizationGoal.minVol => 'Min Variance',
      OptimizationGoal.riskParity => 'Risk Parity (ERC)',
      OptimizationGoal.hrp => 'HRP',
      OptimizationGoal.minCvar => 'Min CVaR 95%',
      OptimizationGoal.maxKelly => 'Max Kelly',
      _ => g.label,
    };
    return AnalyticsTableCard(
      title: 'All-Mandate Comparison Matrix (Solve All)',
      infoText: 'Solves 6 institutional mandates simultaneously on your active basket & constraints. Click "Use" to switch the active studio mandate.',
      columns: const [
        DataColumn(label: Text('Mandate')),
        DataColumn(label: Text('CAGR'), numeric: true),
        DataColumn(label: Text('Vol'), numeric: true),
        DataColumn(label: Text('Sharpe'), numeric: true),
        DataColumn(label: Text('Sortino'), numeric: true),
        DataColumn(label: Text('Max DD'), numeric: true),
        DataColumn(label: Text('CVaR 95%'), numeric: true),
        DataColumn(label: Text('ENB'), numeric: true),
        DataColumn(label: Text('Turn %'), numeric: true),
        DataColumn(label: Text('Select')),
      ],
      rows: res.mandateComparison.map((m) {
        final active = m.goal == _goal;
        return DataRow(
          cells: [
            DataCell(
              Text(
                shortLabel(m.goal),
                style: TextStyle(
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  color: active ? AppColors.accent : AppColors.textPrimary,
                ),
              ),
            ),
            DataCell(Text('${(m.cagr * 100).toStringAsFixed(2)}%')),
            DataCell(Text('${(m.volatility * 100).toStringAsFixed(2)}%')),
            DataCell(
              Text(
                m.sharpe.toStringAsFixed(2),
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.positive,
                ),
              ),
            ),
            DataCell(Text(m.sortino.toStringAsFixed(2))),
            DataCell(
              Text(
                '${(m.maxDrawdown * 100).toStringAsFixed(1)}%',
                style: const TextStyle(color: AppColors.negative),
              ),
            ),
            DataCell(Text('${(m.cvar95 * 100).toStringAsFixed(1)}%')),
            DataCell(Text(m.effectiveBets.toStringAsFixed(2))),
            DataCell(Text('${m.oneWayTurnoverPct.toStringAsFixed(1)}%')),
            DataCell(
              active
                  ? const Text(
                      'Active',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.accent,
                        fontWeight: FontWeight.w700,
                      ),
                    )
                  : TextButton(
                      onPressed: () => setState(() => _goal = m.goal),
                      child: const Text('Use'),
                    ),
            ),
          ],
        );
      }).toList(),
    );
  }

  Widget _buildWalkForwardSection(PortfolioOptimizationResult res) {
    final oos = res.walkForwardOos!;
    return ChartCard(
      title:
          'Out-of-Sample Walk-Forward Validation (${oos.rebalanceCount} Annual Rebalances)',
      infoText:
          'Re-solves the active mandate every 12M using ONLY trailing history available at that rebalance date (no look-ahead bias). OOS CAGR: ${(oos.oosCagr * 100).toStringAsFixed(2)}%, Vol: ${(oos.oosVol * 100).toStringAsFixed(2)}%, Sharpe: ${oos.oosSharpe.toStringAsFixed(2)}, Max DD: ${(oos.oosMaxDd * 100).toStringAsFixed(1)}%.',
      child: MultiSeriesLineChart(
        storageId: 'opt_walk_forward',
        unitSuffix: '',
        series: [
          OverlayLineSeries(
            label:
                'Walk-Forward OOS (Sharpe ${oos.oosSharpe.toStringAsFixed(2)})',
            color: AppColors.positive,
            dates: oos.dates,
            values: oos.oosGrowth,
          ),
          OverlayLineSeries(
            label: 'Provided (${res.baseline.label})',
            color: AppColors.accent,
            dates: oos.dates,
            values: oos.baselineGrowth,
          ),
        ],
      ),
    );
  }

  Widget _buildFactorExposureTable(PortfolioOptimizationResult res) {
    final opt = res.optimalFactorReg!;
    final prov = res.providedFactorReg!;
    const keys = ['mkt_rf', 'smb', 'hml', 'rmw', 'cma', 'mom'];
    const labels = {
      'mkt_rf': 'Market Beta (Mkt-RF)',
      'smb': 'Size (SMB)',
      'hml': 'Value (HML)',
      'rmw': 'Profitability (RMW)',
      'cma': 'Investment (CMA)',
      'mom': 'Momentum (MOM)',
    };

    double? betaOf(RegressionResult r, String k) =>
        r.loadings.where((c) => c.key == k).firstOrNull?.beta;

    return AnalyticsTableCard(
      title: 'FF6 Factor Exposure Check (Provided vs. Optimal)',
      infoText: 'Regresses both portfolios against the 6-Factor model to reveal whether optimization reduced market beta or shifted style tilts.',
      columns: const [
        DataColumn(label: Text('Factor / Metric')),
        DataColumn(label: Text('Provided'), numeric: true),
        DataColumn(label: Text('Optimal'), numeric: true),
        DataColumn(label: Text('Tilt Δ'), numeric: true),
      ],
      rows: [
        DataRow(
          cells: [
            const DataCell(
              Text(
                'Annualized Alpha',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            DataCell(
              Text('${(prov.alpha.annualized * 100).toStringAsFixed(2)}%'),
            ),
            DataCell(
              Text(
                '${(opt.alpha.annualized * 100).toStringAsFixed(2)}%',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: opt.alpha.annualized >= prov.alpha.annualized
                      ? AppColors.positive
                      : AppColors.negative,
                ),
              ),
            ),
            DataCell(
              Text(
                '${((opt.alpha.annualized - prov.alpha.annualized) * 100).toStringAsFixed(2)}%',
              ),
            ),
          ],
        ),
        DataRow(
          cells: [
            const DataCell(
              Text('R-Squared', style: TextStyle(fontWeight: FontWeight.w600)),
            ),
            DataCell(Text('${(prov.rSquared * 100).toStringAsFixed(1)}%')),
            DataCell(Text('${(opt.rSquared * 100).toStringAsFixed(1)}%')),
            DataCell(
              Text(
                '${((opt.rSquared - prov.rSquared) * 100).toStringAsFixed(1)}%',
              ),
            ),
          ],
        ),
        for (final k in keys)
          (() {
            final pb = betaOf(prov, k) ?? 0.0;
            final ob = betaOf(opt, k) ?? 0.0;
            final d = ob - pb;
            return DataRow(
              cells: [
                DataCell(
                  Text(
                    labels[k] ?? k,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                DataCell(Text(pb.toStringAsFixed(2))),
                DataCell(
                  Text(
                    ob.toStringAsFixed(2),
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.accent,
                    ),
                  ),
                ),
                DataCell(Text('${d >= 0 ? '+' : ''}${d.toStringAsFixed(2)}')),
              ],
            );
          })(),
      ],
    );
  }

  Widget _buildTrailingReturnsTable(PortfolioOptimizationResult res) {
    String pct(double? v) =>
        v == null ? '—' : '${(v * 100).toStringAsFixed(2)}%';
    final b = res.baselineMetrics;
    final o = res.optimalMetrics;
    final m = res.benchmarkMetrics;

    return AnalyticsTableCard(
      title: 'Trailing Returns',
      columns: const [
        DataColumn(label: Text('Portfolio')),
        DataColumn(label: Text('1 Year'), numeric: true),
        DataColumn(label: Text('3 Year'), numeric: true),
        DataColumn(label: Text('5 Year'), numeric: true),
        DataColumn(label: Text('Full Sample'), numeric: true),
      ],
      rows: [
        DataRow(
          cells: [
            DataCell(Text('Provided (${res.baseline.label})')),
            DataCell(Text(pct(b.trailing1Y))),
            DataCell(Text(pct(b.trailing3Y))),
            DataCell(Text(pct(b.trailing5Y))),
            DataCell(Text(pct(b.cagr))),
          ],
        ),
        DataRow(
          cells: [
            DataCell(
              Text(
                'Optimal (${res.goal.label})',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.positive,
                ),
              ),
            ),
            DataCell(
              Text(
                pct(o.trailing1Y),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            DataCell(
              Text(
                pct(o.trailing3Y),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            DataCell(
              Text(
                pct(o.trailing5Y),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            DataCell(
              Text(
                pct(o.cagr),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        DataRow(
          cells: [
            DataCell(Text(res.benchmarkTicker)),
            DataCell(Text(pct(m.trailing1Y))),
            DataCell(Text(pct(m.trailing3Y))),
            DataCell(Text(pct(m.trailing5Y))),
            DataCell(Text(pct(m.cagr))),
          ],
        ),
      ],
    );
  }

  Widget _buildAssetWeightsTable(PortfolioOptimizationResult res) {
    return AnalyticsTableCard(
      title: 'Asset Expected Returns, Weights & Contributions',
      infoText: 'Compares capital weights against return contribution and variance risk contribution.',
      columns: const [
        DataColumn(label: Text('Ticker')),
        DataColumn(label: Text('Provided Wgt'), numeric: true),
        DataColumn(label: Text('Optimal Wgt'), numeric: true),
        DataColumn(label: Text('Shift'), numeric: true),
        DataColumn(label: Text('Ret Contrib'), numeric: true),
        DataColumn(label: Text('Risk Contrib'), numeric: true),
        DataColumn(label: Text('CAGR'), numeric: true),
        DataColumn(label: Text('Vol'), numeric: true),
        DataColumn(label: Text('Sharpe'), numeric: true),
      ],
      rows: res.assetRows.map((r) {
        final shift = (r.optimalWeight - r.baselineWeight) * 100.0;
        return DataRow(
          cells: [
            DataCell(
              Text(
                r.ticker,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            DataCell(Text('${(r.baselineWeight * 100).toStringAsFixed(1)}%')),
            DataCell(
              Text(
                '${(r.optimalWeight * 100).toStringAsFixed(1)}%',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.accent,
                ),
              ),
            ),
            DataCell(
              Text(
                '${shift >= 0 ? '+' : ''}${shift.toStringAsFixed(1)}%',
                style: TextStyle(
                  color: shift.abs() < 0.2
                      ? AppColors.textSecondary
                      : (shift > 0 ? AppColors.positive : AppColors.negative),
                ),
              ),
            ),
            DataCell(
              Text('${(r.optimalReturnContrib * 100).toStringAsFixed(1)}%'),
            ),
            DataCell(
              Text('${(r.optimalRiskContrib * 100).toStringAsFixed(1)}%'),
            ),
            DataCell(Text('${(r.expectedReturn * 100).toStringAsFixed(2)}%')),
            DataCell(Text('${(r.standaloneVol * 100).toStringAsFixed(2)}%')),
            DataCell(Text(r.standaloneSharpe.toStringAsFixed(2))),
          ],
        );
      }).toList(),
    );
  }

  Widget _buildPortfolioGrowthChart(PortfolioOptimizationResult res) {
    return ChartCard(
      title: 'Portfolio Growth (\$10,000 Initial)',
      infoText:
          'Tracks cumulative growth of Optimal vs. Provided vs. Benchmark.',
      child: MultiSeriesLineChart(
        storageId: 'opt_growth',
        unitSuffix: '',
        series: [
          OverlayLineSeries(
            label: 'Optimal (${res.goal.label})',
            color: AppColors.positive,
            dates: res.dates,
            values: res.optimalGrowth,
          ),
          OverlayLineSeries(
            label: 'Provided (${res.baseline.label})',
            color: AppColors.accent,
            dates: res.dates,
            values: res.baselineGrowth,
          ),
          OverlayLineSeries(
            label: res.benchmarkTicker,
            color: AppColors.warning,
            dates: res.dates,
            values: res.benchmarkGrowth,
          ),
        ],
      ),
    );
  }

  Widget _buildAnnualReturnsChart(PortfolioOptimizationResult res) {
    final barRows = [
      for (final a in res.annualRows)
        BacktestAnnualRow(
          year: a.year,
          portfolioReturn: a.optimalReturn,
          benchmarkReturn: a.baselineReturn,
        ),
    ];
    return ChartCard(
      title: 'Annual Returns (Optimal vs. Provided)',
      child: AnnualComparisonBarChart(
        storageId: 'opt_annual',
        portfolioLabel: 'Optimal',
        benchmarkLabel: 'Provided',
        rows: barRows,
      ),
    );
  }

  Widget _buildHistoryCharts(PortfolioOptimizationResult res) {
    return Column(
      children: [
        _buildPortfolioGrowthChart(res),
        if (res.annualRows.isNotEmpty) ...[
          const SizedBox(height: 14),
          _buildAnnualReturnsChart(res),
        ],
      ],
    );
  }

  Widget _buildFrontierSection(PortfolioOptimizationResult res) {
    return Column(
      children: [
        _buildEfficientFrontierChart(res),
        const SizedBox(height: 14),
        _buildFrontierTransitionChart(res),
      ],
    );
  }

  Widget _buildEfficientFrontierChart(PortfolioOptimizationResult res) {
    final pts = <FrontierPoint>[
      for (final r in res.assetRows)
        FrontierPoint(
          label: r.ticker,
          risk: r.standaloneVol * 100.0,
          ret: r.expectedReturn * 100.0,
        ),
      FrontierPoint(
        label: 'Provided',
        risk: res.baselineMetrics.volatility * 100.0,
        ret: res.baselineMetrics.expectedReturn * 100.0,
        isPortfolio: true,
      ),
      FrontierPoint(
        label: 'Optimal',
        risk: res.optimalMetrics.volatility * 100.0,
        ret: res.optimalMetrics.expectedReturn * 100.0,
        isPortfolio: true,
      ),
    ];
    final curve = [
      for (final p in res.frontier)
        FrontierPoint(
          label: p.label,
          risk: p.volatility * 100.0,
          ret: p.expectedReturn * 100.0,
        ),
    ];
    return ChartCard(
      title: 'Efficient Frontier & Portfolio Placement',
      infoText:
          'Shows individual holdings, Provided portfolio, and Optimal portfolio against the efficient frontier.',
      child: SizedBox(
        height: 260,
        child: EfficientFrontierChart(frontierCurve: curve, assets: pts),
      ),
    );
  }

  Widget _buildFrontierTransitionChart(PortfolioOptimizationResult res) {
    return ChartCard(
      title: 'Portfolio Transition Map (Weight Shift Along Frontier)',
      child: FrontierTransitionChart(
        tickers: res.tickers,
        frontier: res.frontier,
      ),
    );
  }

  Widget _buildCorrelationSection(PortfolioOptimizationResult res) {
    return ChartCard(
      title: 'Asset Correlation Matrix (${res.sampleMonths}M)',
      infoText: 'Pairwise return correlations across the active holdings.',
      child: CorrelationHeatmapGrid(
        labels: res.tickers,
        matrix: res.corrMatrix,
      ),
    );
  }

  Widget _buildRegimeTable(PortfolioOptimizationResult res) {
    String pct(double v) => '${(v * 100).toStringAsFixed(2)}%';
    return AnalyticsTableCard(
      title: 'Market Regime Performance (Annualized)',
      infoText: 'Compares annualized return across Bull, Bear, Low-Volatility, and High-Volatility months.',
      columns: [
        const DataColumn(label: Text('Market Regime')),
        const DataColumn(label: Text('Months'), numeric: true),
        const DataColumn(label: Text('Provided'), numeric: true),
        const DataColumn(label: Text('Optimal'), numeric: true),
        DataColumn(label: Text(res.benchmarkTicker), numeric: true),
      ],
      rows: res.regimeRows.map((r) {
        final better = r.optimalCagr >= r.providedCagr;
        return DataRow(
          cells: [
            DataCell(
              Text(
                r.regime,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            DataCell(Text('${r.months}')),
            DataCell(Text(pct(r.providedCagr))),
            DataCell(
              Text(
                pct(r.optimalCagr),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: better ? AppColors.positive : AppColors.accent,
                ),
              ),
            ),
            DataCell(Text(pct(r.benchmarkCagr))),
          ],
        );
      }).toList(),
    );
  }

  Widget _buildHistoricalDrawdownChart(PortfolioOptimizationResult res) {
    return ChartCard(
      title: 'Historical Drawdowns (%)',
      child: MultiSeriesLineChart(
        storageId: 'opt_drawdown',
        unitSuffix: '%',
        series: [
          OverlayLineSeries(
            label: 'Optimal DD',
            color: AppColors.positive,
            dates: res.dates,
            values: res.optimalDrawdownPct,
          ),
          OverlayLineSeries(
            label: 'Provided DD',
            color: AppColors.negative,
            dates: res.dates,
            values: res.baselineDrawdownPct,
          ),
        ],
      ),
    );
  }

  Widget _buildTopDrawdownsTable(PortfolioOptimizationResult res) {
    return AnalyticsTableCard(
      title: 'Optimal Portfolio — Top Drawdown Periods',
      columns: const [
        DataColumn(label: Text('Start')),
        DataColumn(label: Text('Trough')),
        DataColumn(label: Text('Recovery')),
        DataColumn(label: Text('Depth'), numeric: true),
        DataColumn(label: Text('Length (M)'), numeric: true),
      ],
      rows: res.optimalTopDrawdowns
          .map(
            (d) => DataRow(
              cells: [
                DataCell(Text(d.start)),
                DataCell(Text(d.trough)),
                DataCell(Text(d.recovery)),
                DataCell(
                  Text(
                    '${d.depthPct.toStringAsFixed(2)}%',
                    style: const TextStyle(
                      color: AppColors.negative,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                DataCell(Text('${d.lengthMonths}')),
              ],
            ),
          )
          .toList(),
    );
  }

  Widget _buildRollingReturnChart(PortfolioOptimizationResult res) {
    return ChartCard(
      title: 'Rolling 36M Annualized Return (%)',
      child: MultiSeriesLineChart(
        storageId: 'opt_rolling_36m',
        unitSuffix: '%',
        series: [
          OverlayLineSeries(
            label: 'Optimal',
            color: AppColors.positive,
            dates: res.rolling3YDates,
            values: res.rolling3YOpt,
          ),
          OverlayLineSeries(
            label: 'Provided',
            color: AppColors.accent,
            dates: res.rolling3YDates,
            values: res.rolling3YBase,
          ),
          OverlayLineSeries(
            label: res.benchmarkTicker,
            color: AppColors.warning,
            dates: res.rolling3YDates,
            values: res.rolling3YBench,
          ),
        ],
      ),
    );
  }

  Widget _buildDrawdownAndRollingSection(PortfolioOptimizationResult res) {
    return Column(
      children: [
        ChartCard(
          title: 'Historical Drawdowns (%)',
          child: MultiSeriesLineChart(
            storageId: 'opt_drawdown',
            unitSuffix: '%',
            series: [
              OverlayLineSeries(
                label: 'Optimal DD',
                color: AppColors.positive,
                dates: res.dates,
                values: res.optimalDrawdownPct,
              ),
              OverlayLineSeries(
                label: 'Provided DD',
                color: AppColors.negative,
                dates: res.dates,
                values: res.baselineDrawdownPct,
              ),
            ],
          ),
        ),
        if (res.optimalTopDrawdowns.isNotEmpty) ...[
          const SizedBox(height: 14),
          AnalyticsTableCard(
            title: 'Optimal Portfolio — Top Drawdown Periods',
            columns: const [
              DataColumn(label: Text('Start')),
              DataColumn(label: Text('Trough')),
              DataColumn(label: Text('Recovery')),
              DataColumn(label: Text('Depth'), numeric: true),
              DataColumn(label: Text('Length (M)'), numeric: true),
            ],
            rows: res.optimalTopDrawdowns
                .map(
                  (d) => DataRow(
                    cells: [
                      DataCell(Text(d.start)),
                      DataCell(Text(d.trough)),
                      DataCell(Text(d.recovery)),
                      DataCell(
                        Text(
                          '${d.depthPct.toStringAsFixed(2)}%',
                          style: const TextStyle(
                            color: AppColors.negative,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      DataCell(Text('${d.lengthMonths}')),
                    ],
                  ),
                )
                .toList(),
          ),
        ],
        if (res.rolling3YDates.length >= 2) ...[
          const SizedBox(height: 14),
          ChartCard(
            title: 'Rolling 36M Annualized Return (%)',
            child: MultiSeriesLineChart(
              storageId: 'opt_rolling_36m',
              unitSuffix: '%',
              series: [
                OverlayLineSeries(
                  label: 'Optimal',
                  color: AppColors.positive,
                  dates: res.rolling3YDates,
                  values: res.rolling3YOpt,
                ),
                OverlayLineSeries(
                  label: 'Provided',
                  color: AppColors.accent,
                  dates: res.rolling3YDates,
                  values: res.rolling3YBase,
                ),
                OverlayLineSeries(
                  label: res.benchmarkTicker,
                  color: AppColors.warning,
                  dates: res.rolling3YDates,
                  values: res.rolling3YBench,
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
