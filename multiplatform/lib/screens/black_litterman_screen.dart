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
                style: const TextStyle(color: AppColors.negative),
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

  Widget _buildSidebar(
    List<FactorFund> allFunds,
    List<FactorFund> activeFunds,
  ) {
    final indexed = TickerUniverseStore.instance.indexedCount;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Black-Litterman Configuration',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const Text(
                  'Prior Weights',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(width: 5),
                const InfoBubbleIcon(
                  title: 'Equilibrium Prior Weights',
                  message: 'Equal Weight (1/N) starts neutral across assets; Workspace Weights uses your currently configured portfolio weights as the equilibrium anchor.',
                  size: 13,
                ),
              ],
            ),
            const SizedBox(height: 6),
            DropdownButtonFormField<bool>(
              isExpanded: true,
              initialValue: _useWorkspacePrior,
              dropdownColor: AppColors.surfaceElevated,
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
              ),
              items: const [
                DropdownMenuItem(
                  value: false,
                  child: Text('Equal Weight (1/N)'),
                ),
                DropdownMenuItem(
                  value: true,
                  child: Text('Current Workspace Weights'),
                ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _useWorkspacePrior = v);
              },
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                const Flexible(
                  child: Text(
                    'Calibrate δ from Target Return',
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
                  title: 'Risk Aversion Calibration',
                  message: 'Yes derives Risk Aversion (δ) automatically from your Target Market Return % and prior portfolio variance. No lets you set δ manually.',
                  size: 13,
                ),
              ],
            ),
            const SizedBox(height: 6),
            DropdownButtonFormField<bool>(
              isExpanded: true,
              initialValue: _calibrateDelta,
              dropdownColor: AppColors.surfaceElevated,
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
              ),
              items: const [
                DropdownMenuItem(
                  value: true,
                  child: Text('Yes (Target Market Return)'),
                ),
                DropdownMenuItem(value: false, child: Text('No (Manual δ)')),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _calibrateDelta = v);
              },
            ),
            const SizedBox(height: 14),
            ParameterSliderGroup(
              title: 'Bayesian Parameters',
              infoText: 'Risk Aversion (δ) scales implied equilibrium returns (Π = δΣw). Tau (τ) controls how much weight your views carry vs. the prior (higher τ = stronger tilt toward views).',
              items: [
                if (_calibrateDelta)
                  ParameterSliderItem(
                    id: 'targetRet',
                    label: 'Target Market Return',
                    value: _targetMarketReturnPct,
                    min: 6.0,
                    max: 40.0,
                    divisions: 34,
                    formatValue: (v) => '${v.toStringAsFixed(1)}%',
                  )
                else
                  ParameterSliderItem(
                    id: 'delta',
                    label: 'Risk Aversion (δ)',
                    value: _riskAversion,
                    min: 1.0,
                    max: 5.0,
                    divisions: 16,
                    formatValue: (v) => v.toStringAsFixed(2),
                  ),
                ParameterSliderItem(
                  id: 'tau',
                  label: 'Prior Uncertainty (τ)',
                  value: _tau,
                  min: 0.01,
                  max: 0.25,
                  divisions: 24,
                  formatValue: (v) => v.toStringAsFixed(2),
                ),
                ParameterSliderItem(
                  id: 'minW',
                  label: 'Min Weight %',
                  value: _minWeightPct,
                  min: 0,
                  max: 25,
                  divisions: 25,
                  formatValue: (v) => '${v.toStringAsFixed(0)}%',
                ),
                ParameterSliderItem(
                  id: 'maxW',
                  label: 'Max Weight %',
                  value: _maxWeightPct,
                  min: 20,
                  max: 100,
                  divisions: 16,
                  formatValue: (v) => '${v.toStringAsFixed(0)}%',
                ),
              ],
              onChanged: (id, val) => setState(() {
                if (id == 'targetRet') _targetMarketReturnPct = val;
                if (id == 'delta') _riskAversion = val;
                if (id == 'tau') _tau = val;
                if (id == 'minW') _minWeightPct = val;
                if (id == 'maxW') _maxWeightPct = val;
              }),
            ),
            const Divider(color: AppColors.border, height: 22),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      const Flexible(
                        child: Text(
                          'Investor Views',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      const InfoBubbleIcon(
                        title: 'Investor Views (P·μ = Q)',
                        message: 'Add Absolute views (e.g. "SMH returns 15%/yr") or Relative views (e.g. "DXJ beats XLE by +4%/yr") with a Confidence % (10%–95%).',
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Add Investor View',
                  onPressed: activeFunds.isEmpty
                      ? null
                      : () => _showAddViewDialog(activeFunds),
                  icon: const Icon(
                    Icons.add_circle_outline,
                    color: AppColors.accent,
                    size: 20,
                  ),
                ),
              ],
            ),
            if (_views.isEmpty && _factorViews.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  'No views active — using pure equilibrium prior.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              )
            else ...[
              for (int i = 0; i < _views.length; i++)
                _buildViewTile(i, _views[i]),
              for (int i = 0; i < _factorViews.length; i++)
                _buildFactorViewTile(i, _factorViews[i]),
            ],
            const SizedBox(height: 12),
            TickerUniverseBar(
              label: 'Asset Pool',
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

  Widget _buildViewTile(int index, BlInvestorView v) {
    final desc = v.type == BlViewType.absolute
        ? '${v.assetA}: ${v.expectedReturnPct.toStringAsFixed(1)}%/yr'
        : '${v.assetA} > ${v.assetB}: +${v.expectedReturnPct.toStringAsFixed(1)}%/yr';
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  desc,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  '${v.type.label} · Conf ${v.confidencePct.toStringAsFixed(0)}%',
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(
              Icons.close,
              size: 15,
              color: AppColors.textSecondary,
            ),
            onPressed: () => setState(() => _views.removeAt(index)),
          ),
        ],
      ),
    );
  }

  Widget _buildFactorViewTile(int index, BlFactorView fv) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.accent.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Factor ${fv.factorSymbol}: ${fv.expectedPremiumPct >= 0 ? '+' : ''}${fv.expectedPremiumPct.toStringAsFixed(1)}%/yr',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.accent,
                  ),
                ),
                Text(
                  'Factor-Implied View · Conf ${fv.confidencePct.toStringAsFixed(0)}%',
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(
              Icons.close,
              size: 15,
              color: AppColors.textSecondary,
            ),
            onPressed: () => setState(() => _factorViews.removeAt(index)),
          ),
        ],
      ),
    );
  }

  Future<void> _showAddFactorViewDialog() async {
    const factors = [
      (key: 'smb', sym: 'SMB (Size)'),
      (key: 'hml', sym: 'HML (Value)'),
      (key: 'rmw', sym: 'RMW (Profitability)'),
      (key: 'cma', sym: 'CMA (Investment)'),
      (key: 'mom', sym: 'MOM (Momentum)'),
    ];
    var selected = factors[1];
    double premPct = 3.0;
    double confPct = 60.0;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: const Text('Add Factor-Implied View'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: selected.key,
                  dropdownColor: AppColors.surfaceElevated,
                  decoration: const InputDecoration(
                    labelText: 'Fama-French Factor',
                  ),
                  items: factors
                      .map(
                        (f) =>
                            DropdownMenuItem(value: f.key, child: Text(f.sym)),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      setDlgState(() {
                        selected = factors.firstWhere((f) => f.key == v);
                      });
                    }
                  },
                ),
                const SizedBox(height: 12),
                Text(
                  'Expected Factor Premium: ${premPct >= 0 ? '+' : ''}${premPct.toStringAsFixed(1)}%/yr',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Slider(
                  value: premPct,
                  min: -8.0,
                  max: 10.0,
                  divisions: 36,
                  onChanged: (v) => setDlgState(() => premPct = v),
                ),
                Text(
                  'Confidence: ${confPct.toStringAsFixed(0)}%',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Slider(
                  value: confPct,
                  min: 10.0,
                  max: 95.0,
                  divisions: 17,
                  onChanged: (v) => setDlgState(() => confPct = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                setState(() {
                  _factorViews.add(
                    BlFactorView(
                      factorKey: selected.key,
                      factorSymbol: selected.sym.split(' ').first,
                      expectedPremiumPct: premPct,
                      confidencePct: confPct,
                    ),
                  );
                });
                Navigator.of(ctx).pop();
              },
              child: const Text('Add Factor View'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showAddViewDialog(List<FactorFund> activeFunds) async {
    var type = BlViewType.absolute;
    var assetA = activeFunds.first.ticker;
    var assetB = activeFunds.length > 1
        ? activeFunds[1].ticker
        : activeFunds.first.ticker;
    double retPct = 12.0;
    double confPct = 65.0;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: const Text('Add Investor View'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<BlViewType>(
                  initialValue: type,
                  dropdownColor: AppColors.surfaceElevated,
                  items: BlViewType.values
                      .map(
                        (t) => DropdownMenuItem(value: t, child: Text(t.label)),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      setDlgState(() {
                        type = v;
                        retPct = v == BlViewType.absolute ? 12.0 : 4.0;
                      });
                    }
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: assetA,
                  dropdownColor: AppColors.surfaceElevated,
                  decoration: InputDecoration(
                    labelText: type == BlViewType.absolute
                        ? 'Asset'
                        : 'Outperforming Asset (A)',
                  ),
                  items: activeFunds
                      .map(
                        (f) => DropdownMenuItem(
                          value: f.ticker,
                          child: Text(f.ticker),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setDlgState(() => assetA = v);
                  },
                ),
                if (type == BlViewType.relative) ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: assetB,
                    dropdownColor: AppColors.surfaceElevated,
                    decoration: const InputDecoration(
                      labelText: 'Underperforming Asset (B)',
                    ),
                    items: activeFunds
                        .map(
                          (f) => DropdownMenuItem(
                            value: f.ticker,
                            child: Text(f.ticker),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setDlgState(() => assetB = v);
                    },
                  ),
                ],
                const SizedBox(height: 12),
                Text(
                  type == BlViewType.absolute
                      ? 'Expected Return: ${retPct.toStringAsFixed(1)}%/yr'
                      : 'Expected Outperformance: +${retPct.toStringAsFixed(1)}%/yr',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Slider(
                  value: retPct,
                  min: type == BlViewType.absolute ? -5.0 : 0.5,
                  max: type == BlViewType.absolute ? 30.0 : 15.0,
                  divisions: 35,
                  onChanged: (v) => setDlgState(() => retPct = v),
                ),
                Text(
                  'View Confidence: ${confPct.toStringAsFixed(0)}%',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Slider(
                  value: confPct,
                  min: 10.0,
                  max: 95.0,
                  divisions: 17,
                  onChanged: (v) => setDlgState(() => confPct = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                setState(() {
                  _views.add(
                    BlInvestorView(
                      type: type,
                      assetA: assetA,
                      assetB: type == BlViewType.relative ? assetB : null,
                      expectedReturnPct: retPct,
                      confidencePct: confPct,
                    ),
                  );
                });
                Navigator.of(ctx).pop();
              },
              child: const Text('Add View'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildScorecards(BlackLittermanResult res) {
    final activeTilt =
        res.assets.fold<double>(0.0, (s, a) => s + a.weightDelta.abs()) *
        50.0; // one-way turnover %
    return ScorecardGrid(
      metrics: [
        ScorecardMetric(
          title: 'Posterior Return',
          value:
              '${(res.posteriorPortfolio.expectedReturn * 100).toStringAsFixed(2)}%',
          subtitle:
              'Prior: ${(res.priorPortfolio.expectedReturn * 100).toStringAsFixed(2)}%',
          valueColor: AppColors.positive,
          infoText: 'Expected annual return of the Black-Litterman optimal portfolio after blending prior and views.',
        ),
        ScorecardMetric(
          title: 'Posterior Volatility',
          value:
              '${(res.posteriorPortfolio.volatility * 100).toStringAsFixed(2)}%',
          subtitle:
              'Prior: ${(res.priorPortfolio.volatility * 100).toStringAsFixed(2)}%',
          valueColor: AppColors.accent,
        ),
        ScorecardMetric(
          title: 'Posterior Sharpe',
          value: res.posteriorPortfolio.sharpeRatio.toStringAsFixed(2),
          subtitle:
              'Prior: ${res.priorPortfolio.sharpeRatio.toStringAsFixed(2)}',
          valueColor: AppColors.warning,
        ),
        ScorecardMetric(
          title: 'Active Risk vs. Prior',
          value: '${(res.trackingErrorVsPrior * 100).toStringAsFixed(2)}%',
          subtitle:
              'Tilt: ${activeTilt.toStringAsFixed(1)}% · IR: ${res.informationRatioVsPrior.toStringAsFixed(2)}',
          infoText: 'Tracking Error and Information Ratio of the Black-Litterman portfolio relative to the Equilibrium Prior.',
        ),
      ],
    );
  }

  Widget _buildAutoComparisonCard(
    BlackLittermanResult res,
    List<BlAutoComparisonRow> rows,
  ) {
    return AnalyticsTableCard(
      title:
          'Auto-Generated Assumption Portfolios (Blend: ${_autoEmpiricalPct.toInt()}% Empirical)',
      infoText: 'Computes Sharpe Ratio, 12M Momentum, and Full CAGR views simultaneously so you can compare resulting portfolios side-by-side and load any view set with one click.',
      columns: [
        const DataColumn(label: Text('Assumption Basis')),
        const DataColumn(label: Text('Exp Ret'), numeric: true),
        const DataColumn(label: Text('Vol'), numeric: true),
        const DataColumn(label: Text('Sharpe'), numeric: true),
        const DataColumn(label: Text('Track Err'), numeric: true),
        for (final a in res.assets)
          DataColumn(label: Text(a.ticker), numeric: true),
        const DataColumn(label: Text('Action')),
      ],
      rows: rows.map((r) {
        return DataRow(
          cells: [
            DataCell(
              Text(
                r.basis.label,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            DataCell(Text('${(r.expectedReturn * 100).toStringAsFixed(2)}%')),
            DataCell(Text('${(r.volatility * 100).toStringAsFixed(2)}%')),
            DataCell(
              Text(
                r.sharpeRatio.toStringAsFixed(2),
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.accent,
                ),
              ),
            ),
            DataCell(Text('${(r.trackingError * 100).toStringAsFixed(2)}%')),
            for (int i = 0; i < res.assets.length; i++)
              DataCell(Text('${(r.weights[i] * 100).toStringAsFixed(1)}%')),
            DataCell(
              TextButton(
                onPressed: () {
                  setState(() {
                    _viewsVersion++;
                    _autoBasis = r.basis;
                    _views
                      ..clear()
                      ..addAll(r.views);
                  });
                },
                child: const Text('Use Views'),
              ),
            ),
          ],
        );
      }).toList(),
    );
  }

  Widget _buildPosteriorTable(BlackLittermanResult res) {
    return AnalyticsTableCard(
      title: 'Implied Prior (Π) vs. Posterior (μ_BL) & Weight Shifts',
      infoText: 'Compares market-implied equilibrium returns against Black-Litterman posterior returns, and shows how each weight shifts from Prior to Optimal.',
      trailing: Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          FilledButton.tonalIcon(
            onPressed: () {
              final nextWeights = {
                for (final a in res.assets) a.ticker: a.blWeight * 100.0,
              };
              _ws.setActiveTickers([
                for (final a in res.assets) a.ticker,
              ], weightsPct: nextWeights);
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  const SnackBar(
                    duration: Duration(seconds: 2),
                    content: Text(
                      'Applied Black-Litterman weights to Workspace.',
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
                for (final a in res.assets) a.ticker: a.blWeight * 100.0,
              };
              _ws.setActiveTickers([
                for (final a in res.assets) a.ticker,
              ], weightsPct: nextWeights);
              _ws.requestOpenTool('portfolio-backtest');
            },
            icon: const Icon(Icons.play_arrow, size: 16),
            label: const Text('Backtest Optimal'),
          ),
        ],
      ),
      columns: const [
        DataColumn(label: Text('Asset')),
        DataColumn(label: Text('Prior Wgt'), numeric: true),
        DataColumn(label: Text('BL Optimal'), numeric: true),
        DataColumn(label: Text('Wgt Shift'), numeric: true),
        DataColumn(label: Text('Implied Π'), numeric: true),
        DataColumn(label: Text('Posterior μ'), numeric: true),
      ],
      rows: res.assets.map((a) {
        final wShift = a.weightDelta * 100.0;
        return DataRow(
          cells: [
            DataCell(
              Text(
                a.ticker,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            DataCell(Text('${(a.priorWeight * 100).toStringAsFixed(1)}%')),
            DataCell(
              Text(
                '${(a.blWeight * 100).toStringAsFixed(1)}%',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.accent,
                ),
              ),
            ),
            DataCell(
              Text(
                '${wShift >= 0 ? '+' : ''}${wShift.toStringAsFixed(1)}%',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: wShift > 0.05
                      ? AppColors.positive
                      : (wShift < -0.05
                            ? AppColors.negative
                            : AppColors.textSecondary),
                ),
              ),
            ),
            DataCell(Text('${(a.impliedReturn * 100).toStringAsFixed(2)}%')),
            DataCell(
              Text(
                '${(a.posteriorReturn * 100).toStringAsFixed(2)}%',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: a.returnDelta >= 0
                      ? AppColors.positive
                      : AppColors.negative,
                ),
              ),
            ),
          ],
        );
      }).toList(),
    );
  }

  Widget _buildInlineViewsCard(List<FactorFund> activeFunds) {
    final tickers = [for (final f in activeFunds) f.ticker];
    const confOptions = [10.0, 20.0, 25.0, 40.0, 50.0, 65.0, 75.0, 90.0];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Flexible(
                      child: Text(
                        'Investor Views & Opinion-Based Adjustments',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    const InfoBubbleIcon(
                      title: 'Investor Views & Confidence',
                      message: 'Edit views inline: pick an asset, choose "will return" (absolute) or "will outperform" (relative spread), set the expected % and Confidence %. Higher confidence pulls posterior weights closer to your view.',
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: activeFunds.length < 2
                              ? null
                              : () {
                                  final auto = generateAutoBlViews(
                                    activeFunds,
                                    impliedReturns: [
                                      for (final a
                                          in _cachedRes?.assets ?? const [])
                                        a.impliedReturn,
                                    ],
                                    empiricalWeight: _autoEmpiricalPct / 100.0,
                                    basis: _autoBasis,
                                    maxMonths: _ws.dateWindow.months,
                                  );
                                  if (auto.isNotEmpty) {
                                    setState(() {
                                      _viewsVersion++;
                                      _views
                                        ..clear()
                                        ..addAll(auto);
                                    });
                                  }
                                },
                          icon: const Icon(Icons.auto_awesome, size: 16),
                          label: const Text('Auto-Generate Views'),
                        ),
                        const SizedBox(width: 4),
                        const InfoBubbleIcon(
                          title: 'How Auto-Generate Views Works',
                          message:
                              '1. Ranks your active assets by historical Sharpe ratio.\n\n'
                              '2. Blends the top asset\'s historical return 50/50 with its Implied Equilibrium Return (Π) so forecasts stay realistic (James-Stein shrinkage), creating an Absolute view at 60% confidence.\n\n'
                              '3. Adds a Relative spread view comparing the highest- vs. lowest-Sharpe asset (halved spread, 45% confidence).',
                        ),
                      ],
                    ),
                    FilledButton.tonalIcon(
                      onPressed: activeFunds.isEmpty
                          ? null
                          : _showAddFactorViewDialog,
                      icon: const Icon(Icons.auto_graph, size: 16),
                      label: const Text('Factor View'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: activeFunds.isEmpty
                          ? null
                          : () {
                              setState(() {
                                _views.add(
                                  BlInvestorView(
                                    type: BlViewType.absolute,
                                    assetA: tickers.first,
                                    expectedReturnPct: 12.0,
                                    confidencePct: 65.0,
                                  ),
                                );
                              });
                            },
                      icon: const Icon(Icons.add, size: 16),
                      label: const Text('Add View'),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 170,
                  child: DropdownButtonFormField<BlAutoViewBasis>(
                    isExpanded: true,
                    initialValue: _autoBasis,
                    dropdownColor: AppColors.surfaceElevated,
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: 'Auto-View Basis',
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 8,
                      ),
                    ),
                    items: BlAutoViewBasis.values
                        .map(
                          (b) =>
                              DropdownMenuItem(value: b, child: Text(b.label)),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _autoBasis = v);
                    },
                  ),
                ),
                SizedBox(
                  width: 260,
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          'Empirical Blend: ${_autoEmpiricalPct.toInt()}%',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Slider(
                          value: _autoEmpiricalPct,
                          min: 0,
                          max: 100,
                          divisions: 20,
                          onChanged: (v) =>
                              setState(() => _autoEmpiricalPct = v),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (_views.isEmpty)
              const Text(
                'No active views — using pure equilibrium prior.',
                style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
              )
            else
              for (int i = 0; i < _views.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 110,
                        child: DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: tickers.contains(_views[i].assetA)
                              ? _views[i].assetA
                              : tickers.first,
                          dropdownColor: AppColors.surfaceElevated,
                          decoration: const InputDecoration(
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                          ),
                          items: tickers
                              .map(
                                (t) =>
                                    DropdownMenuItem(value: t, child: Text(t)),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v == null) return;
                            setState(() {
                              final cur = _views[i];
                              _views[i] = BlInvestorView(
                                type: cur.type,
                                assetA: v,
                                assetB: cur.assetB,
                                expectedReturnPct: cur.expectedReturnPct,
                                confidencePct: cur.confidencePct,
                              );
                            });
                          },
                        ),
                      ),
                      SizedBox(
                        width: 165,
                        child: DropdownButtonFormField<BlViewType>(
                          isExpanded: true,
                          initialValue: _views[i].type,
                          dropdownColor: AppColors.surfaceElevated,
                          decoration: const InputDecoration(
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: BlViewType.absolute,
                              child: Text('will return'),
                            ),
                            DropdownMenuItem(
                              value: BlViewType.relative,
                              child: Text('will outperform'),
                            ),
                          ],
                          onChanged: (v) {
                            if (v == null) return;
                            setState(() {
                              final cur = _views[i];
                              _views[i] = BlInvestorView(
                                type: v,
                                assetA: cur.assetA,
                                assetB: v == BlViewType.relative
                                    ? (cur.assetB ??
                                          (tickers.length > 1
                                              ? tickers[1]
                                              : tickers.first))
                                    : null,
                                expectedReturnPct: v == BlViewType.relative
                                    ? 4.0
                                    : 12.0,
                                confidencePct: cur.confidencePct,
                              );
                            });
                          },
                        ),
                      ),
                      if (_views[i].type == BlViewType.relative)
                        SizedBox(
                          width: 110,
                          child: DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: tickers.contains(_views[i].assetB)
                                ? _views[i].assetB!
                                : (tickers.length > 1
                                      ? tickers[1]
                                      : tickers.first),
                            dropdownColor: AppColors.surfaceElevated,
                            decoration: const InputDecoration(
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 8,
                              ),
                            ),
                            items: tickers
                                .map(
                                  (t) => DropdownMenuItem(
                                    value: t,
                                    child: Text(t),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) {
                              if (v == null) return;
                              setState(() {
                                final cur = _views[i];
                                _views[i] = BlInvestorView(
                                  type: cur.type,
                                  assetA: cur.assetA,
                                  assetB: v,
                                  expectedReturnPct: cur.expectedReturnPct,
                                  confidencePct: cur.confidencePct,
                                );
                              });
                            },
                          ),
                        ),
                      SizedBox(
                        width: 105,
                        child: TextFormField(
                          key: ValueKey(
                            'bl_ret_${i}_${_views[i].type.name}_$_viewsVersion',
                          ),
                          initialValue: _views[i].expectedReturnPct
                              .toStringAsFixed(1),
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                            signed: true,
                          ),
                          decoration: const InputDecoration(
                            isDense: true,
                            suffixText: '%',
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                          ),
                          onChanged: (raw) {
                            final val = double.tryParse(raw.trim());
                            if (val != null) {
                              setState(() {
                                final cur = _views[i];
                                _views[i] = BlInvestorView(
                                  type: cur.type,
                                  assetA: cur.assetA,
                                  assetB: cur.assetB,
                                  expectedReturnPct: val.clamp(-30.0, 60.0),
                                  confidencePct: cur.confidencePct,
                                );
                              });
                            }
                          },
                        ),
                      ),
                      SizedBox(
                        width: 115,
                        child: DropdownButtonFormField<double>(
                          isExpanded: true,
                          initialValue:
                              confOptions.contains(_views[i].confidencePct)
                              ? _views[i].confidencePct
                              : confOptions.reduce(
                                  (a, b) =>
                                      (a - _views[i].confidencePct).abs() <
                                          (b - _views[i].confidencePct).abs()
                                      ? a
                                      : b,
                                ),
                          dropdownColor: AppColors.surfaceElevated,
                          decoration: const InputDecoration(
                            isDense: true,
                            labelText: 'Confidence',
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                          ),
                          items: confOptions
                              .map(
                                (c) => DropdownMenuItem(
                                  value: c,
                                  child: Text('${c.toInt()}%'),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v == null) return;
                            setState(() {
                              final cur = _views[i];
                              _views[i] = BlInvestorView(
                                type: cur.type,
                                assetA: cur.assetA,
                                assetB: cur.assetB,
                                expectedReturnPct: cur.expectedReturnPct,
                                confidencePct: v,
                              );
                            });
                          },
                        ),
                      ),
                      IconButton(
                        tooltip: 'Remove view',
                        icon: const Icon(
                          Icons.close,
                          size: 18,
                          color: AppColors.textSecondary,
                        ),
                        onPressed: () => setState(() => _views.removeAt(i)),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }

  Widget _buildConfidenceSweepCard(
    BlackLittermanResult res,
    List<BlSweepPoint> sweep,
  ) {
    final labels = [for (final s in sweep) s.label];
    return ChartCard(
      title: 'Weight Sensitivity Curve — View Confidence Sweep (10% → 95%)',
      infoText: 'Sweeps view confidence from 10% to 95% while holding views fixed. Smooth curves indicate robust allocations; steep jumps reveal fragile corner solutions.',
      child: MultiSeriesLineChart(
        unitSuffix: '%',
        sortDates: false,
        series: [
          for (int i = 0; i < res.assets.length; i++)
            OverlayLineSeries(
              label: res.assets[i].ticker,
              color: paletteColor(i),
              dates: labels,
              values: [for (final pt in sweep) pt.weights[i] * 100.0],
            ),
        ],
      ),
    );
  }

  Widget _buildReturnSweepCard(
    BlackLittermanResult res,
    List<BlSweepPoint> sweep,
  ) {
    final labels = [for (final s in sweep) s.label];
    return ChartCard(
      title: 'Weight Sensitivity Curve — Return Assumption Sweep (-10% → +15%)',
      infoText: 'Sweeps your expected return assumptions from -10% below to +15% above your current views. Shows exactly how bullish or bearish your return assumption must be to tilt each weight.',
      child: MultiSeriesLineChart(
        unitSuffix: '%',
        sortDates: false,
        series: [
          for (int i = 0; i < res.assets.length; i++)
            OverlayLineSeries(
              label: res.assets[i].ticker,
              color: paletteColor(i),
              dates: labels,
              values: [for (final pt in sweep) pt.weights[i] * 100.0],
            ),
        ],
      ),
    );
  }

  Widget _buildScenarioMatrixCard(
    BlackLittermanResult res,
    List<BlScenarioRow> scenarios,
  ) {
    return AnalyticsTableCard(
      title: 'Bear / Base / Bull Scenario Matrix',
      infoText: 'Compares Black-Litterman optimal portfolios across Bear (-6% view shock), Base, and Bull (+6% view shock) regimes to stress-test your conviction.',
      columns: [
        const DataColumn(label: Text('Scenario')),
        const DataColumn(label: Text('Exp Ret'), numeric: true),
        const DataColumn(label: Text('Vol'), numeric: true),
        const DataColumn(label: Text('Sharpe'), numeric: true),
        const DataColumn(label: Text('Track Err'), numeric: true),
        for (final a in res.assets)
          DataColumn(label: Text(a.ticker), numeric: true),
      ],
      rows: scenarios.map((sc) {
        return DataRow(
          cells: [
            DataCell(
              Text(
                sc.scenario,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            DataCell(Text('${(sc.expectedReturn * 100).toStringAsFixed(2)}%')),
            DataCell(Text('${(sc.volatility * 100).toStringAsFixed(2)}%')),
            DataCell(
              Text(
                sc.sharpeRatio.toStringAsFixed(2),
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.accent,
                ),
              ),
            ),
            DataCell(Text('${(sc.trackingError * 100).toStringAsFixed(2)}%')),
            for (int i = 0; i < res.assets.length; i++)
              DataCell(Text('${(sc.weights[i] * 100).toStringAsFixed(1)}%')),
          ],
        );
      }).toList(),
    );
  }

  Widget _buildRollingDriftCard(BlackLittermanResult res) {
    return ChartCard(
      title:
          'Rolling ${_rollingLookback}M Black-Litterman Allocation Drift (%)',
      infoText: 'Tracks how optimal Black-Litterman weights evolve as the trailing covariance matrix shifts through different market regimes.',
      trailing: Wrap(
        spacing: 6,
        children: [
          for (final m in [24, 36, 60])
            ChoiceChip(
              label: Text('${m}M'),
              selected: _rollingLookback == m,
              onSelected: (_) => setState(() => _rollingLookback = m),
            ),
        ],
      ),
      child: res.rollingWeights.length < 2
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Text(
                'Need at least ${_rollingLookback + 3} overlapping months to plot rolling allocation drift.',
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            )
          : MultiSeriesLineChart(
              unitSuffix: '%',
              series: [
                for (int i = 0; i < res.assets.length; i++)
                  OverlayLineSeries(
                    label: res.assets[i].ticker,
                    color: paletteColor(i),
                    dates: [for (final p in res.rollingWeights) p.date],
                    values: [
                      for (final p in res.rollingWeights) p.weights[i] * 100.0,
                    ],
                  ),
              ],
            ),
    );
  }
}
