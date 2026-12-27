import 'package:material_ui/material_ui.dart';

import '../engine/black_litterman_engine.dart';
import '../engine/factor_engine.dart';
import '../services/factor_dataset_loader.dart';
import '../services/perf_timer.dart';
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
import '../models/tool_io_envelope.dart';
import '../services/market_snapshot_service.dart';
import '../widgets/ticker_import_dialog.dart';
import '../widgets/tool_json_io_dialog.dart';

part 'black_litterman_sidebar.dart';
part 'black_litterman_sections.dart';

class BlackLittermanScreen extends StatefulWidget {
  const BlackLittermanScreen({super.key});

  @override
  State<BlackLittermanScreen> createState() => _BlackLittermanScreenState();
}

class _BlackLittermanScreenState extends State<BlackLittermanScreen> {
  FactorDataset? _dataset;
  String? _loadError;

  bool _useWorkspacePrior = true;
  bool _calibrateDelta = true;
  double _targetMarketReturnPct = 11.0;
  double _riskAversion = 2.5;
  double _tau = 0.05;
  double _minWeightPct = 0.0;
  double _maxWeightPct = 100.0;
  int _rollingLookback = 36;
  int _viewsVersion = 0;
  BlAutoViewBasis _autoBasis = BlAutoViewBasis.sharpe;
  double _autoEmpiricalPct = 65.0;

  final List<BlInvestorView> _views = [];
  final List<BlFactorView> _factorViews = [];
  bool _viewsSeeded = false;

  String? _cachedKey;
  BlackLittermanResult? _cachedRes;
  List<BlSweepPoint> _cachedSweep = const [];
  List<BlSweepPoint> _cachedReturnSweep = const [];
  List<BlScenarioRow> _cachedScenarios = const [];
  List<BlAutoComparisonRow> _cachedAutoRows = const [];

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
      final ds = await PerfTimer.measureAsync(
        'BlackLitterman.FactorDataset.loadFromAssets',
        loadFactorDatasetFromAssets,
      );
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

    if (!_viewsSeeded && activeFunds.isNotEmpty) {
      _viewsSeeded = true;
      _views.add(
        BlInvestorView(
          type: BlViewType.absolute,
          assetA: activeFunds.first.ticker,
          expectedReturnPct: 14.0,
          confidencePct: 65.0,
        ),
      );
    }

    final priorWeights = [
      for (final f in activeFunds)
        _useWorkspacePrior
            ? ((_ws.weightsPct[f.ticker] ?? 0.0) / 100.0)
            : (1.0 / activeFunds.length),
    ];

    BlackLittermanResult? res;
    List<BlSweepPoint> sweepPoints = const [];
    List<BlSweepPoint> returnSweepPoints = const [];
    List<BlScenarioRow> scenarioRows = const [];
    List<BlAutoComparisonRow> autoRows = const [];
    String? blError;

    final cacheKey = [
      activeFunds.map((f) => f.ticker).join(','),
      priorWeights.map((w) => w.toStringAsFixed(4)).join(','),
      _calibrateDelta,
      _targetMarketReturnPct.toStringAsFixed(2),
      _riskAversion.toStringAsFixed(2),
      _tau.toStringAsFixed(3),
      _minWeightPct.toStringAsFixed(1),
      _maxWeightPct.toStringAsFixed(1),
      _rollingLookback,
      _autoEmpiricalPct.toStringAsFixed(0),
      _ws.riskFreeRateAnnual.toStringAsFixed(4),
      _ws.dateWindow.name,
      asOfYm ?? '',
      _views
          .map(
            (v) =>
                '${v.type.name}:${v.assetA}:${v.assetB}:${v.expectedReturnPct}:${v.confidencePct}',
          )
          .join('|'),
      _factorViews
          .map(
            (f) => '${f.factorKey}:${f.expectedPremiumPct}:${f.confidencePct}',
          )
          .join('|'),
    ].join('#');

    if (_cachedKey == cacheKey && _cachedRes != null) {
      res = _cachedRes;
      sweepPoints = _cachedSweep;
      returnSweepPoints = _cachedReturnSweep;
      scenarioRows = _cachedScenarios;
      autoRows = _cachedAutoRows;
    } else {
      try {
        final targetRet = _calibrateDelta
            ? (_targetMarketReturnPct / 100.0)
            : null;
        res = runBlackLitterman(
          funds: activeFunds,
          priorWeights: priorWeights,
          views: _views,
          factorViews: _factorViews,
          factorSeries: effFactorSeries,
          riskAversion: _riskAversion,
          targetBenchmarkReturn: targetRet,
          tau: _tau,
          minWeight: _minWeightPct / 100.0,
          maxWeight: _maxWeightPct / 100.0,
          annualRf: _ws.riskFreeRateAnnual,
          rollingLookbackMonths: _rollingLookback,
          maxMonths: _ws.dateWindow.months,
        );
        if (_views.isNotEmpty || _factorViews.isNotEmpty) {
          sweepPoints = runBlConfidenceSweep(
            funds: activeFunds,
            priorWeights: priorWeights,
            views: _views,
            factorViews: _factorViews,
            factorSeries: effFactorSeries,
            riskAversion: _riskAversion,
            targetBenchmarkReturn: targetRet,
            tau: _tau,
            minWeight: _minWeightPct / 100.0,
            maxWeight: _maxWeightPct / 100.0,
            annualRf: _ws.riskFreeRateAnnual,
            maxMonths: _ws.dateWindow.months,
          );
          returnSweepPoints = runBlReturnSweep(
            funds: activeFunds,
            priorWeights: priorWeights,
            views: _views,
            factorViews: _factorViews,
            factorSeries: effFactorSeries,
            riskAversion: _riskAversion,
            targetBenchmarkReturn: targetRet,
            tau: _tau,
            minWeight: _minWeightPct / 100.0,
            maxWeight: _maxWeightPct / 100.0,
            annualRf: _ws.riskFreeRateAnnual,
            maxMonths: _ws.dateWindow.months,
          );
          scenarioRows = runBlScenarioMatrix(
            funds: activeFunds,
            priorWeights: priorWeights,
            views: _views,
            factorViews: _factorViews,
            factorSeries: effFactorSeries,
            riskAversion: _riskAversion,
            targetBenchmarkReturn: targetRet,
            tau: _tau,
            minWeight: _minWeightPct / 100.0,
            maxWeight: _maxWeightPct / 100.0,
            annualRf: _ws.riskFreeRateAnnual,
            maxMonths: _ws.dateWindow.months,
          );
        }
        autoRows = runBlAutoComparison(
          funds: activeFunds,
          priorWeights: priorWeights,
          impliedReturns: [for (final a in res.assets) a.impliedReturn],
          empiricalWeight: _autoEmpiricalPct / 100.0,
          riskAversion: _riskAversion,
          targetBenchmarkReturn: targetRet,
          tau: _tau,
          minWeight: _minWeightPct / 100.0,
          maxWeight: _maxWeightPct / 100.0,
          annualRf: _ws.riskFreeRateAnnual,
          maxMonths: _ws.dateWindow.months,
        );
        _cachedKey = cacheKey;
        _cachedRes = res;
        _cachedSweep = sweepPoints;
        _cachedReturnSweep = returnSweepPoints;
        _cachedScenarios = scenarioRows;
        _cachedAutoRows = autoRows;
      } catch (e) {
        blError = e.toString();
      }
    }

    return StudioScaffold(
      captureKey: _pageCaptureKey,
      title: 'Black-Litterman & Rolling Optimization',
      subtitle:
          '${activeFunds.length} assets · δ: ${(res?.effectiveRiskAversion ?? _riskAversion).toStringAsFixed(2)} · τ: ${_tau.toStringAsFixed(2)} · ${_views.length + _factorViews.length} active view(s)',
      jsonIoButton: ToolJsonIoButton(
          toolId: 'black_litterman',
          buildExportEnvelope: () => ToolIoEnvelope.now(
            tool: 'black_litterman',
            dataSnapshotId: MarketSnapshotService.idForFactorFunds(
              activeFunds,
              asOfDate: asOfYm,
            ),
            asOfDate: asOfYm,
            provenance: buildFundsProvenanceSummary(
              activeFunds,
              asOfDate: asOfYm,
            ),
            inputs: {
              'riskAversion': _riskAversion,
              'tau': _tau,
              'minWeight': _minWeightPct / 100.0,
              'maxWeight': _maxWeightPct / 100.0,
            },
            outputs: res == null
                ? null
                : {
                    'sampleMonths': res.sampleMonths,
                    'effectiveRiskAversion': res.effectiveRiskAversion,
                    'trackingErrorVsPrior': res.trackingErrorVsPrior,
                    'informationRatioVsPrior': res.informationRatioVsPrior,
                    'assets': [
                      for (final a in res.assets)
                        {
                          'ticker': a.ticker,
                          'priorWeight': a.priorWeight,
                          'blWeight': a.blWeight,
                          'impliedReturn': a.impliedReturn,
                          'posteriorReturn': a.posteriorReturn,
                        },
                    ],
                  },
          ),
          onImportEnvelope: (env) {
            final inp = env.inputs;
            setState(() {
              if (inp['riskAversion'] is num) {
                _riskAversion = (inp['riskAversion'] as num).toDouble();
              }
              if (inp['tau'] is num) {
                _tau = (inp['tau'] as num).toDouble();
              }
              if (inp['minWeight'] is num) {
                _minWeightPct = (inp['minWeight'] as num).toDouble() * 100.0;
              }
              if (inp['maxWeight'] is num) {
                _maxWeightPct = (inp['maxWeight'] as num).toDouble() * 100.0;
              }
            });
          },
        ),
        marketDbButton: TickerImportButton(onImported: () => setState(() {})),
        exportButton: ExportMenuButton(
          buildPayload: res == null
              ? null
              : () => ExportPayload(
                  baseFileName: 'black_litterman_posterior',
                  pngBoundaryKey: _pageCaptureKey,
                  csvHeaders: const [
                    'Ticker',
                    'Prior_Weight_%',
                    'BL_Weight_%',
                    'Implied_Return_%',
                    'Posterior_Return_%',
                    'Volatility_%',
                  ],
                  csvRows: [
                    for (final a in res!.assets)
                      [
                        a.ticker,
                        (a.priorWeight * 100).toStringAsFixed(2),
                        (a.blWeight * 100).toStringAsFixed(2),
                        (a.impliedReturn * 100).toStringAsFixed(2),
                        (a.posteriorReturn * 100).toStringAsFixed(2),
                        (a.volatility * 100).toStringAsFixed(2),
                      ],
                  ],
                  jsonPayload: {
                    'riskAversion': _riskAversion,
                    'tau': _tau,
                    'posteriorReturn': res.posteriorPortfolio.expectedReturn,
                    'posteriorVolatility': res.posteriorPortfolio.volatility,
                    'posteriorSharpe': res.posteriorPortfolio.sharpeRatio,
                    'weights': {
                      for (final a in res.assets) a.ticker: a.blWeight,
                    },
                  },
                ),
        ),
        portfoliosButton: PortfolioPickerButton(
          label: 'Save / Load Optimal',
          currentHoldings: () {
            if (res == null) return const [];
            return [
              for (final a in res.assets)
                PortfolioHolding(
                  ticker: a.ticker,
                  weightPct: a.blWeight * 100.0,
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
      sidebar: _buildSidebar(allFunds, activeFunds),
      sections: [
        if (blError != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                blError,
                style: TextStyle(color: AppColors.negative),
              ),
            ),
          )
        else if (res != null) ...[
          _buildScorecards(res),
          CustomizableDashboardGrid(
            storageKey: 'black_litterman_main',
            items: [
              DashboardItem(
                id: 'bl_prior_donut',
                title: 'Equilibrium Prior Allocation',
                defaultSpan: 6,
                defaultRows: 9,
                preferredAspectRatio: 1.4,
                child: ChartCard(
                  title: 'Equilibrium Prior Allocation',
                  infoText: 'Starting market/benchmark weights before blending your views. Represents the neutral anchor.',
                  subtitle:
                      'Return: ${(res.priorPortfolio.expectedReturn * 100).toStringAsFixed(2)}% · Vol: ${(res.priorPortfolio.volatility * 100).toStringAsFixed(2)}%',
                  child: AllocationDonutChart(
                    slices: [
                      for (int i = 0; i < res.assets.length; i++)
                        if (res.assets[i].priorWeight >= 0.005)
                          DonutSlice(
                            label: res.assets[i].ticker,
                            valuePct: res.assets[i].priorWeight * 100.0,
                            color: paletteColor(i),
                          ),
                    ],
                  ),
                ),
              ),
              DashboardItem(
                id: 'bl_post_donut',
                title: 'Black-Litterman Posterior Allocation',
                defaultSpan: 6,
                defaultRows: 9,
                preferredAspectRatio: 1.4,
                child: ChartCard(
                  title: 'Black-Litterman Posterior Allocation',
                  infoText: 'Optimal weights after Bayesian blending of the equilibrium prior with your directional/relative views.',
                  subtitle:
                      'Return: ${(res.posteriorPortfolio.expectedReturn * 100).toStringAsFixed(2)}% · Vol: ${(res.posteriorPortfolio.volatility * 100).toStringAsFixed(2)}% · Sharpe: ${res.posteriorPortfolio.sharpeRatio.toStringAsFixed(2)}',
                  child: AllocationDonutChart(
                    slices: [
                      for (int i = 0; i < res.assets.length; i++)
                        if (res.assets[i].blWeight >= 0.005)
                          DonutSlice(
                            label: res.assets[i].ticker,
                            valuePct: res.assets[i].blWeight * 100.0,
                            color: paletteColor(i),
                          ),
                    ],
                  ),
                ),
              ),
              DashboardItem(
                id: 'bl_views_editor',
                title: 'Investor Views Editor',
                defaultFullWidth: true,
                defaultRows: 8,
                canAutoFit: true,
                child: _buildInlineViewsCard(activeFunds),
              ),
              if (autoRows.isNotEmpty)
                DashboardItem(
                  id: 'bl_auto_comparison',
                  title: 'Auto View Comparison',
                  defaultFullWidth: true,
                  defaultRows: 7,
                  canAutoFit: true,
                  child: _buildAutoComparisonCard(res, autoRows),
                ),
              DashboardItem(
                id: 'bl_posterior_table',
                title: 'Posterior Asset Table',
                defaultFullWidth: true,
                defaultRows: 7,
                canAutoFit: true,
                child: _buildPosteriorTable(res),
              ),
              if (sweepPoints.length >= 2)
                DashboardItem(
                  id: 'bl_conf_sweep',
                  title: 'View Confidence Sweep',
                  defaultSpan: 6,
                  defaultRows: 10,
                  preferredAspectRatio: 1.9,
                  child: _buildConfidenceSweepCard(res, sweepPoints),
                ),
              if (returnSweepPoints.length >= 2)
                DashboardItem(
                  id: 'bl_ret_sweep',
                  title: 'Return Assumption Sweep',
                  defaultSpan: 6,
                  defaultRows: 10,
                  preferredAspectRatio: 1.9,
                  child: _buildReturnSweepCard(res, returnSweepPoints),
                ),
              if (scenarioRows.isNotEmpty)
                DashboardItem(
                  id: 'bl_scenario_matrix',
                  title: 'Bear / Base / Bull Scenario Matrix',
                  defaultFullWidth: true,
                  defaultRows: 7,
                  canAutoFit: true,
                  child: _buildScenarioMatrixCard(res, scenarioRows),
                ),
              DashboardItem(
                id: 'bl_rolling_drift',
                title: 'Rolling Allocation Drift',
                defaultFullWidth: true,
                defaultRows: 10,
                preferredAspectRatio: 2.5,
                child: _buildRollingDriftCard(res),
              ),
            ],
          ),
        ],
      ],
    );
  }

  void _rebuild(VoidCallback fn) => setState(fn);
}
