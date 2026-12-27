import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../engine/factor_engine.dart';
import '../services/factor_dataset_loader.dart';
import '../engine/monte_carlo_engine.dart';
import '../models/formula_trace.dart';
import '../models/saved_portfolio.dart';
import '../models/sensitivity_grid.dart';
import '../models/tool_io_envelope.dart';
import '../services/compute_runner.dart';
import '../services/diagnostics_log.dart';
import '../services/market_snapshot_service.dart';
import '../services/perf_timer.dart';
import '../services/retirement_plan_store.dart';
import '../services/ticker_universe_store.dart';
import '../services/workspace_context.dart';
import '../theme/app_theme.dart';
import '../widgets/backtest_charts.dart';
import '../widgets/customizable_dashboard_grid.dart';
import '../widgets/export_menu_button.dart';
import '../widgets/factor_charts.dart';
import '../widgets/portfolio_saver_dialog.dart';
import '../widgets/sensitivity_heatmap_card.dart';
import '../widgets/studio_templates.dart';
import '../widgets/ticker_import_dialog.dart';
import '../widgets/tool_json_io_dialog.dart';

part 'monte_carlo_sidebar.dart';
part 'monte_carlo_results.dart';

class MonteCarloScreen extends StatefulWidget {
  const MonteCarloScreen({super.key});

  @override
  State<MonteCarloScreen> createState() => _MonteCarloScreenState();
}

class _MonteCarloScreenState extends State<MonteCarloScreen> {
  FactorDataset? _dataset;
  String? _loadError;

  int _sidebarTab = 0; // 0 = Settings, 1 = Goals & ALM, 2 = Holdings
  final TextEditingController _bulkController = TextEditingController();
  String _bulkStatus = '';
  List<String> _suggestions = const [];
  double _initialBalance = 100000.0;
  int _horizonYears = 30;
  int _numSims = 10000;
  MonteCarloModel _model = MonteCarloModel.blockBootstrap;

  String? _cachedKey;
  String? _inFlightKey;
  MonteCarloResult? _cachedRes;
  final LatestRequestToken _mcToken = LatestRequestToken();
  double _paramReturnPct = 9.0;
  double _paramVolPct = 15.0;

  bool _useGlidePath = false;
  int _yearsToRetire = 15;
  int _glidePathYears = 10;
  double _endReturnPct = 5.5;
  final double _endVolPct = 8.0;

  SequenceRiskStress _sequenceStress = SequenceRiskStress.none;
  WithdrawalRule _withdrawalRule = WithdrawalRule.fixed;
  double _gkUpperTriggerPct = 20.0;
  double _gkLowerTriggerPct = 20.0;
  double _gkAdjustPct = 10.0;
  bool _useHistInflation = false;
  double _inflationPct = 2.5;
  double _taxDragPct = 0.0;
  bool _showRealDollars = true;
  bool _showHeatmap = false;
  SensitivityGrid? _cachedHeatmap;
  String? _cachedHeatmapKey;

  final List<FinancialGoal> _goals = [];
  final List<AlmLiability> _liabilities = [];

  final GlobalKey _pageCaptureKey = GlobalKey();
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
    _mcToken.invalidate();
    _ws.removeListener(_onWorkspaceChanged);
    super.dispose();
  }

  Future<void> _loadData() async {
    try {
      final ds = await PerfTimer.measureAsync(
        'MonteCarlo.FactorDataset.loadFromAssets',
        loadFactorDatasetFromAssets,
      );
      if (!mounted) return;
      setState(() => _dataset = ds);
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadError = e.toString());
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

    final weightsMap = <String, double>{
      for (final h in activeFunds)
        h.ticker:
            _ws.weightsPct[h.ticker] ??
            (activeFunds.isNotEmpty ? 100.0 / activeFunds.length : 0.0),
    };

    final histAnnuals = computeBlendedAnnualReturns(activeFunds, weightsMap);
    final cacheKey = [
      activeFunds.map((f) => f.ticker).join(','),
      asOfYm ?? '',
      weightsMap.entries
          .map((e) => '${e.key}:${e.value.toStringAsFixed(2)}')
          .join(','),
      _initialBalance.toStringAsFixed(0),
      _horizonYears,
      _numSims,
      _model.name,
      _paramReturnPct.toStringAsFixed(1),
      _paramVolPct.toStringAsFixed(1),
      _useGlidePath,
      _yearsToRetire,
      _glidePathYears,
      _endReturnPct.toStringAsFixed(1),
      _endVolPct.toStringAsFixed(1),
      _sequenceStress.name,
      _withdrawalRule.name,
      _gkUpperTriggerPct.toStringAsFixed(0),
      _gkLowerTriggerPct.toStringAsFixed(0),
      _gkAdjustPct.toStringAsFixed(0),
      _useHistInflation,
      _inflationPct.toStringAsFixed(2),
      _taxDragPct.toStringAsFixed(1),
      _goals
          .map(
            (g) =>
                '${g.name}:${g.type.name}:${g.annualAmount}:${g.startYear}:${g.endYear}',
          )
          .join('|'),
      _liabilities
          .map((l) => '${l.name}:${l.annualAmount}:${l.startYear}:${l.endYear}')
          .join('|'),
    ].join('#');

    late final MonteCarloResult res;
    if (_cachedKey == cacheKey && _cachedRes != null) {
      res = _cachedRes!;
    } else if (_cachedRes != null && _numSims >= 2000) {
      // Keep the last rendered result visible while offloading heavy runs off
      // the UI isolate; stale tickets are discarded automatically (#285).
      res = _cachedRes!;
      if (_inFlightKey != cacheKey) {
        _inFlightKey = cacheKey;
        final ticket = _mcToken.next();
        final initBal = _initialBalance;
        final horizon = _horizonYears;
        final sims = _numSims;
        final model = _model;
        final histCopy = List<double>.of(histAnnuals);
        final expRet = _paramReturnPct / 100.0;
        final expVol = _paramVolPct / 100.0;
        final useGlide = _useGlidePath;
        final yrsRetire = _yearsToRetire;
        final glideYrs = _glidePathYears;
        final endRet = _endReturnPct / 100.0;
        final endVol = _endVolPct / 100.0;
        final seqStress = _sequenceStress;
        final wRule = _withdrawalRule;
        final gkUp = _gkUpperTriggerPct;
        final gkLow = _gkLowerTriggerPct;
        final gkAdj = _gkAdjustPct;
        final useHistInf = _useHistInflation;
        final infl = _inflationPct / 100.0;
        final taxRate = _taxDragPct / 100.0;
        final goalsCopy = List<FinancialGoal>.of(_goals);
        final liabCopy = List<AlmLiability>.of(_liabilities);

        Future<void>.microtask(() async {
          try {
            final computed = await PerfTimer.measureAsync(
              'MonteCarlo.isolate ($sims sims)',
              () => runOffMainThread(
                () => runMonteCarloSimulation(
                  initialBalance: initBal,
                  horizonYears: horizon,
                  numSimulations: sims,
                  model: model,
                  historicalAnnualReturns: histCopy,
                  expectedAnnualReturn: expRet,
                  annualVolatility: expVol,
                  useGlidePath: useGlide,
                  yearsToRetire: yrsRetire,
                  glidePathYears: glideYrs,
                  endStageReturn: endRet,
                  endStageVol: endVol,
                  sequenceStress: seqStress,
                  withdrawalRule: wRule,
                  gkUpperTriggerPct: gkUp,
                  gkLowerTriggerPct: gkLow,
                  gkAdjustPct: gkAdj,
                  useHistoricalInflation: useHistInf,
                  fixedInflationRate: infl,
                  taxDragRate: taxRate,
                  goals: goalsCopy,
                  liabilities: liabCopy,
                ),
              ),
            );
            if (!mounted || !_mcToken.isLatest(ticket)) return;
            setState(() {
              _cachedKey = cacheKey;
              _cachedRes = computed;
              _inFlightKey = null;
            });
          } catch (e) {
            DiagnosticsLog.reportRecoverable(
              'MonteCarlo',
              'Background isolate simulation failed',
              e,
            );
            if (mounted && _mcToken.isLatest(ticket)) {
              _inFlightKey = null;
            }
          }
        });
      }
    } else {
      res = runMonteCarloSimulation(
        initialBalance: _initialBalance,
        horizonYears: _horizonYears,
        numSimulations: _numSims,
        model: _model,
        historicalAnnualReturns: histAnnuals,
        expectedAnnualReturn: _paramReturnPct / 100.0,
        annualVolatility: _paramVolPct / 100.0,
        useGlidePath: _useGlidePath,
        yearsToRetire: _yearsToRetire,
        glidePathYears: _glidePathYears,
        endStageReturn: _endReturnPct / 100.0,
        endStageVol: _endVolPct / 100.0,
        sequenceStress: _sequenceStress,
        withdrawalRule: _withdrawalRule,
        gkUpperTriggerPct: _gkUpperTriggerPct,
        gkLowerTriggerPct: _gkLowerTriggerPct,
        gkAdjustPct: _gkAdjustPct,
        useHistoricalInflation: _useHistInflation,
        fixedInflationRate: _inflationPct / 100.0,
        taxDragRate: _taxDragPct / 100.0,
        goals: _goals,
        liabilities: _liabilities,
      );
      _cachedKey = cacheKey;
      _cachedRes = res;
      _inFlightKey = null;
    }

    return StudioScaffold(
      captureKey: _pageCaptureKey,
      title: 'Monte Carlo & Financial Goals',
      subtitle:
          '${activeFunds.length} workspace holdings · $_numSims trials · $_horizonYears-yr horizon · ${_model.label}${_goals.isEmpty ? ' · No cashflow goals (configure in Goals & ALM)' : ' · ${_goals.length} goal(s)'}',
      jsonIoButton: ToolJsonIoButton(
        toolId: 'monte_carlo',
        buildExportEnvelope: () => ToolIoEnvelope.now(
          tool: 'monte_carlo',
          dataSnapshotId: histAnnuals.isNotEmpty
              ? MarketSnapshotService.idForFactorFunds(
                  activeFunds,
                  asOfDate: asOfYm,
                )
              : null,
          asOfDate: histAnnuals.isNotEmpty ? asOfYm : null,
          provenance: histAnnuals.isNotEmpty
              ? buildFundsProvenanceSummary(activeFunds, asOfDate: asOfYm)
              : null,
          seed: 42,
          inputs: {
            'initialBalance': _initialBalance,
            'horizonYears': _horizonYears,
            'numSimulations': _numSims,
            'model': _model.name,
            'expectedAnnualReturn': _paramReturnPct / 100.0,
            'annualVolatility': _paramVolPct / 100.0,
            'fixedInflationRate': _inflationPct / 100.0,
            'useGlidePath': _useGlidePath,
            'useHistoricalInflation': _useHistInflation,
            if (histAnnuals.isNotEmpty)
              'historicalAnnualReturns': histAnnuals,
          },
          outputs: {
            'successRatePct': res.successRatePct,
            'medianFinalNominal': res.medianFinalNominal,
            'medianFinalReal': res.medianFinalReal,
            'p10FinalReal': res.p10FinalReal,
            'p90FinalReal': res.p90FinalReal,
            'medianCagr': res.medianCagr,
            'medianMaxDrawdown': res.medianMaxDrawdown,
            'finalFundedRatioP50': res.finalFundedRatioP50,
            if (res.medianDepletionYear != null)
              'medianDepletionYear': res.medianDepletionYear,
            'maxSwr90Pct': res.maxSwr90Pct,
            'maxSwr95Pct': res.maxSwr95Pct,
            'numSimulations': res.numSimulations,
          },
        ),
        onImportEnvelope: (env) {
          final inp = env.inputs;
          setState(() {
            if (inp['initialBalance'] is num) {
              _initialBalance = (inp['initialBalance'] as num).toDouble();
            }
            if (inp['horizonYears'] is num) {
              _horizonYears = (inp['horizonYears'] as num).toInt();
            }
            if (inp['numSimulations'] is num) {
              _numSims = (inp['numSimulations'] as num).toInt();
            }
            if (inp['model'] is String) {
              final name = inp['model'] as String;
              _model = MonteCarloModel.values.firstWhere(
                (m) => m.name == name,
                orElse: () => _model,
              );
            }
            if (inp['expectedAnnualReturn'] is num) {
              _paramReturnPct =
                  (inp['expectedAnnualReturn'] as num).toDouble() * 100.0;
            }
            if (inp['annualVolatility'] is num) {
              _paramVolPct =
                  (inp['annualVolatility'] as num).toDouble() * 100.0;
            }
            if (inp['fixedInflationRate'] is num) {
              _inflationPct =
                  (inp['fixedInflationRate'] as num).toDouble() * 100.0;
            }
            if (inp['useGlidePath'] is bool) {
              _useGlidePath = inp['useGlidePath'] as bool;
            }
            if (inp['useHistoricalInflation'] is bool) {
              _useHistInflation = inp['useHistoricalInflation'] as bool;
            }
            _cachedKey = null;
          });
        },
      ),
      marketDbButton: TickerImportButton(onImported: () => setState(() {})),
      exportButton: ExportMenuButton(
          buildPayload: () => ExportPayload(
            baseFileName: 'monte_carlo_${_horizonYears}yr',
            pngBoundaryKey: _pageCaptureKey,
            csvHeaders: const ['Year', 'P10', 'P25', 'P50', 'P75', 'P90'],
            csvRows: [
              for (final b in res.yearBands)
                [
                  '${b.year}',
                  (_showRealDollars ? b.realP10 : b.p10).toStringAsFixed(0),
                  (_showRealDollars ? b.realP25 : b.p25).toStringAsFixed(0),
                  (_showRealDollars ? b.realP50 : b.p50).toStringAsFixed(0),
                  (_showRealDollars ? b.realP75 : b.p75).toStringAsFixed(0),
                  (_showRealDollars ? b.realP90 : b.p90).toStringAsFixed(0),
                ],
            ],
            jsonPayload: {
              'initialBalance': _initialBalance,
              'horizonYears': _horizonYears,
              'numSimulations': _numSims,
              'successRatePct': res.successRatePct,
              'medianFinalReal': res.medianFinalReal,
              'p10FinalReal': res.p10FinalReal,
              'p90FinalReal': res.p90FinalReal,
            },
          ),
        ),
        portfoliosButton: PortfolioPickerButton(
          currentHoldings: () => [
            for (final h in activeFunds)
              PortfolioHolding(
                ticker: h.ticker,
                name: h.name,
                weightPct: weightsMap[h.ticker] ?? 0.0,
              ),
          ],
          currentBenchmark: () => _ws.benchmarkTicker,
          onLoadPortfolio: (pf) async {
            final resolved = await TickerUniverseStore.instance.resolveTickers(
              pf.holdings.map((h) => h.ticker).toList(),
              ds.preloadedFunds,
            );
            if (!mounted) return;
            final loaded = <String>[];
            final wMap = <String, double>{};
            for (final h in pf.holdings) {
              final sym = h.ticker.toUpperCase();
              if (resolved.found.any((f) => f.ticker == sym)) {
                loaded.add(sym);
                wMap[sym] = h.weightPct;
              }
            }
            if (loaded.isNotEmpty) {
              _ws.setActiveTickers(
                loaded,
                focus: loaded.first,
                weightsPct: wMap,
              );
            }
          },
        ),
      sidebar: _buildSidebar(allFunds),
      sections: [
        _buildScorecards(res),
        CustomizableDashboardGrid(
          storageKey: 'monte_carlo_main',
          items: [
            if (activeFunds.isNotEmpty)
              DashboardItem(
                id: 'mc_alloc_donut',
                title: 'Simulated Portfolio Allocation',
                defaultSpan: 4,
                defaultRows: 9,
                preferredAspectRatio: 1.3,
                child: ChartCard(
                  title: 'Simulated Portfolio Allocation',
                  infoText: 'Active Workspace weights used to generate historical bootstrap returns or blended parameters.',
                  child: AllocationDonutChart(
                    slices: [
                      for (int i = 0; i < activeFunds.length; i++)
                        if ((weightsMap[activeFunds[i].ticker] ?? 0.0) >= 0.5)
                          DonutSlice(
                            label: activeFunds[i].ticker,
                            valuePct: weightsMap[activeFunds[i].ticker] ?? 0.0,
                            color: paletteColor(i),
                          ),
                    ],
                  ),
                ),
              ),
            if (res.percentileSummaries.isNotEmpty)
              DashboardItem(
                id: 'mc_perf_summary',
                title: 'Performance Summary',
                defaultSpan: activeFunds.isNotEmpty ? 8 : 12,
                defaultRows: 9,
                canAutoFit: true,
                child: _buildPerformanceSummaryTable(res),
              ),
            DashboardItem(
              id: 'mc_fan_chart',
              title: 'Percentile Wealth Fan',
              defaultFullWidth: true,
              defaultRows: 10,
              preferredAspectRatio: 2.5,
              child: _buildFanChart(res),
            ),
            DashboardItem(
              id: 'mc_cash_growth',
              title: 'Cash Added vs. Growth',
              defaultFullWidth: true,
              defaultRows: 10,
              preferredAspectRatio: 2.5,
              child: _buildCashVsGrowthChart(res),
            ),
            DashboardItem(
              id: 'mc_terminal_hist_card',
              title: 'Terminal Real Wealth Distribution',
              defaultSpan: res.cagrBins.isNotEmpty ? 6 : 12,
              defaultRows: 9,
              preferredAspectRatio: 1.9,
              child: ChartCard(
                title: 'Terminal Real Wealth Distribution (\$k)',
                infoText:
                    'Distribution of inflation-adjusted ending balances across all $_numSims simulated paths (capped at P95 to keep the bulk readable).',
                child: ReturnHistogramChart(
                  storageId: 'mc_terminal_hist',
                  bins: res.terminalBins,
                ),
              ),
            ),
            if (res.cagrBins.isNotEmpty)
              DashboardItem(
                id: 'mc_cagr_hist_card',
                title: 'Annualized Real Return Distribution',
                defaultSpan: 6,
                defaultRows: 9,
                preferredAspectRatio: 1.9,
                child: ChartCard(
                  title: 'Annualized Real Return Distribution (CAGR %)',
                  infoText:
                      'Distribution of simulated compound annual real returns across all $_numSims trials. Shows the spread between lucky and unlucky market paths.',
                  child: ReturnHistogramChart(
                    storageId: 'mc_cagr_hist',
                    bins: res.cagrBins,
                  ),
                ),
              ),
            if (res.expectedReturnByHorizon.isNotEmpty)
              DashboardItem(
                id: 'mc_exp_ret_table',
                title: 'Expected Return by Horizon',
                defaultSpan: 6,
                defaultRows: 7,
                canAutoFit: true,
                child: _buildExpectedReturnHorizonTable(res),
              ),
            if (res.survivalByYear.isNotEmpty)
              DashboardItem(
                id: 'mc_survival_table',
                title: 'Survival Probability by Year',
                defaultSpan: 6,
                defaultRows: 7,
                canAutoFit: true,
                child: _buildSurvivalTable(res),
              ),
            DashboardItem(
              id: 'mc_milestone_table',
              title: 'Milestone Probabilities',
              defaultFullWidth: true,
              defaultRows: 7,
              canAutoFit: true,
              child: _buildMilestoneTable(res),
            ),
            DashboardItem(
              id: 'mc_heatmap',
              title: 'Sensitivity Heatmap',
              defaultFullWidth: true,
              defaultRows: _showHeatmap ? 9 : 3,
              canAutoFit: true,
              child: !_showHeatmap
                  ? Card(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.grid_on,
                              size: 18,
                              color: AppColors.accent,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Sensitivity Heatmap (5×5 Return × Inflation) — deferred on load for faster startup',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                            FilledButton.icon(
                              onPressed: () =>
                                  setState(() => _showHeatmap = true),
                              icon: const Icon(Icons.play_arrow, size: 15),
                              label: const Text('Compute Grid'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : () {
                      final key =
                          '$_initialBalance|$_horizonYears|$_paramReturnPct|$_paramVolPct|'
                          '$_inflationPct|$_useGlidePath|$_yearsToRetire|$_glidePathYears|'
                          '$_endReturnPct|$_endVolPct|${histAnnuals.length}';
                      if (_cachedHeatmap == null || _cachedHeatmapKey != key) {
                        _cachedHeatmapKey = key;
                        final nominalByRet = <double, double>{};
                        _cachedHeatmap = PerfTimer.measure(
                          'MonteCarlo.SensitivityHeatmap (5x5)',
                          () => SensitivityGrid.compute(
                            xLabel: 'Expected Return',
                            yLabel: 'Inflation',
                            metricLabel:
                                'Median Final Real ($_horizonYears-yr sensitivity)',
                            xValues: SensitivityGrid.axisRange(
                              center: _paramReturnPct / 100.0,
                              stepSize: 0.015,
                              steps: 5,
                              min: 0.01,
                              max: 0.25,
                            ),
                            yValues: SensitivityGrid.axisRange(
                              center: _inflationPct / 100.0,
                              stepSize: 0.01,
                              steps: 5,
                              min: 0.0,
                              max: 0.12,
                            ),
                            baselineX: _paramReturnPct / 100.0,
                            baselineY: _inflationPct / 100.0,
                            threshold: _initialBalance,
                            evaluate: (ret, inf) {
                              final deflator =
                                  math.pow(1.0 + inf, _horizonYears).toDouble();
                              final vol = _paramVolPct / 100.0;
                              // Closed-form lognormal median when glide path is off.
                              if (!_useGlidePath) {
                                final medianNom = _initialBalance *
                                    math.exp(
                                      (ret - 0.5 * vol * vol) * _horizonYears,
                                    );
                                return medianNom / deflator;
                              }
                              // Staged cache: simulate each return column ONCE with zero
                              // inflation and computeSwrTargets: false, then deflate.
                              final medianNom = nominalByRet.putIfAbsent(
                                ret,
                                () => runMonteCarloSimulation(
                                  initialBalance: _initialBalance,
                                  horizonYears: _horizonYears,
                                  numSimulations: 60,
                                  model: MonteCarloModel.parameterized,
                                  historicalAnnualReturns: histAnnuals,
                                  expectedAnnualReturn: ret,
                                  annualVolatility: vol,
                                  useGlidePath: _useGlidePath,
                                  yearsToRetire: _yearsToRetire,
                                  glidePathYears: _glidePathYears,
                                  endStageReturn: _endReturnPct / 100.0,
                                  endStageVol: _endVolPct / 100.0,
                                  useHistoricalInflation: false,
                                  fixedInflationRate: 0.0,
                                  computeSwrTargets: false,
                                  seed: 42,
                                ).medianFinalNominal,
                              );
                              return medianNom / deflator;
                            },
                          ),
                        );
                      }
                      return SensitivityHeatmapCard(
                        grid: _cachedHeatmap!,
                        formatX: (x) => '${(x * 100).toStringAsFixed(1)}%',
                        formatY: (y) => '${(y * 100).toStringAsFixed(1)}%',
                        formatValue: (v) => v.abs() >= 1000000
                            ? '\$${(v / 1000000).toStringAsFixed(2)}M'
                            : '\$${(v / 1000).toStringAsFixed(0)}k',
                      );
                    }(),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _applyBulkTickers(String raw) async {
    final tokens = raw
        .toUpperCase()
        .split(RegExp(r'[,\s]+'))
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toSet()
        .toList();
    if (tokens.isEmpty) return;
    final ds = _dataset;
    if (ds == null) return;
    setState(() => _bulkStatus = 'Loading ${tokens.join(', ')}...');
    final resolved = await TickerUniverseStore.instance.resolveTickers(
      tokens,
      ds.preloadedFunds,
    );
    if (!mounted) return;
    if (resolved.found.isNotEmpty) {
      final merged = <String>{
        ..._ws.activeTickers,
        ...resolved.found.map((f) => f.ticker),
      }.toList();
      _ws.setActiveTickers(merged);
    }
    setState(() {
      _bulkStatus = resolved.missing.isEmpty
          ? 'Loaded ${resolved.found.length} ticker(s).'
          : 'Loaded ${resolved.found.length}; missing: ${resolved.missing.join(', ')}';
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

  void _rebuild(VoidCallback fn) => setState(fn);
}
