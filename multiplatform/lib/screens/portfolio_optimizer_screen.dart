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

part 'portfolio_optimizer_sidebar.dart';
part 'portfolio_optimizer_tables.dart';
part 'portfolio_optimizer_charts.dart';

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

  static List<Color> get _palette => [
    AppColors.accent,
    AppColors.positive,
    AppColors.warning,
    const Color(0xFFA855F7),
    const Color(0xFFF43F5E),
    const Color(0xFF06B6D4),
    const Color(0xFF84CC16),
    const Color(0xFFF97316),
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
                style: TextStyle(color: AppColors.negative),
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

  void _rebuild(VoidCallback fn) => setState(fn);
}
