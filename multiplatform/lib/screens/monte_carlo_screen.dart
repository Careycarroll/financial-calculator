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
                            const Icon(
                              Icons.grid_on,
                              size: 18,
                              color: AppColors.accent,
                            ),
                            const SizedBox(width: 8),
                            const Expanded(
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

  Widget _buildSidebar(List<FactorFund> allFunds) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Monte Carlo Configuration',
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
                  child: _McTabBtn(
                    label: 'Settings',
                    selected: _sidebarTab == 0,
                    onTap: () => setState(() => _sidebarTab = 0),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _McTabBtn(
                    label: 'Goals & ALM',
                    selected: _sidebarTab == 1,
                    onTap: () => setState(() => _sidebarTab = 1),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _McTabBtn(
                    label: 'Holdings',
                    selected: _sidebarTab == 2,
                    onTap: () => setState(() => _sidebarTab = 2),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (_sidebarTab == 0)
              _buildSettingsTab()
            else if (_sidebarTab == 1)
              _buildGoalsTab()
            else
              _buildHoldingsTab(allFunds),
          ],
        ),
      ),
    );
  }

  Widget _buildHoldingsTab(List<FactorFund> allFunds) {
    final indexed = TickerUniverseStore.instance.indexedCount;
    return TickerUniverseBar(
      label: 'Holdings Universe',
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
      onRemoveTicker:
          _ws.activeTickers.length > 1 ? _ws.removeActiveTicker : null,
      bulkController: _bulkController,
      onLoadBulk: _applyBulkTickers,
      onBulkInputChanged: _onBulkInputChanged,
      suggestions: _suggestions,
      indexBadge: indexed > 0
          ? '$indexed local tickers indexed — type any ticker to search & load'
          : null,
      bulkStatus: _bulkStatus,
    );
  }

  Widget _buildSettingsTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ParameterSliderGroup(
          title: 'Capital & Horizon',
          items: [
            ParameterSliderItem(
              id: 'init',
              label: 'Initial Balance',
              value: _initialBalance,
              min: 500,
              max: 2000000,
              divisions: 199,
              formatValue: formatCompactDollar,
            ),
            ParameterSliderItem(
              id: 'horizon',
              label: 'Horizon (Years)',
              value: _horizonYears.toDouble(),
              min: 5,
              max: 50,
              divisions: 45,
              formatValue: (v) => '${v.toInt()} yrs',
            ),
            ParameterSliderItem(
              id: 'sims',
              label: 'Simulations',
              value: _numSims.toDouble(),
              min: 1000,
              max: 20000,
              divisions: 19,
              formatValue: (v) => '${(v / 1000).toStringAsFixed(0)}k',
            ),
          ],
          onChanged: (id, val) => setState(() {
            if (id == 'init') _initialBalance = val;
            if (id == 'horizon') _horizonYears = val.round();
            if (id == 'sims') _numSims = val.round();
          }),
        ),
        const SizedBox(height: 8),
        _mcDropdown<MonteCarloModel>(
          label: 'Simulation Model',
          infoText: 'Historical Bootstrap resamples annual returns from your active portfolio; 3Y Block Bootstrap preserves multi-year regimes; Parameterized Normal uses custom Mean & Volatility.',
          value: _model,
          items: MonteCarloModel.values
              .map((m) => DropdownMenuItem(value: m, child: Text(m.label)))
              .toList(),
          onChanged: (v) {
            if (v != null) setState(() => _model = v);
          },
        ),
        if (_model == MonteCarloModel.parameterized ||
            _model == MonteCarloModel.fatTailStudentT)
          ParameterSliderGroup(
            title: 'Parameterized Assumptions',
            items: [
              ParameterSliderItem(
                id: 'pRet',
                label: 'Expected Return',
                value: _paramReturnPct,
                min: 2.0,
                max: 20.0,
                divisions: 36,
                formatValue: (v) => '${v.toStringAsFixed(1)}%',
              ),
              ParameterSliderItem(
                id: 'pVol',
                label: 'Annual Volatility',
                value: _paramVolPct,
                min: 3.0,
                max: 35.0,
                divisions: 32,
                formatValue: (v) => '${v.toStringAsFixed(1)}%',
              ),
            ],
            onChanged: (id, val) => setState(() {
              if (id == 'pRet') _paramReturnPct = val;
              if (id == 'pVol') _paramVolPct = val;
            }),
          ),
        _mcDropdown<SequenceRiskStress>(
          label: 'Sequence-of-Returns Stress',
          infoText: 'Forces the worst 1, 3, or 5 return years to occur immediately at retirement start to stress-test sequence risk.',
          value: _sequenceStress,
          items: SequenceRiskStress.values
              .map((s) => DropdownMenuItem(value: s, child: Text(s.label)))
              .toList(),
          onChanged: (v) {
            if (v != null) setState(() => _sequenceStress = v);
          },
        ),
        _mcDropdown<WithdrawalRule>(
          label: 'Withdrawal Rule',
          infoText: 'Fixed keeps inflation-adjusted spending rigid. Guyton-Klinger Guardrails skips inflation raises in down years and trims/raises spending dynamically when withdrawal rate breaches guardrails.',
          value: _withdrawalRule,
          items: WithdrawalRule.values
              .map((w) => DropdownMenuItem(value: w, child: Text(w.label)))
              .toList(),
          onChanged: (v) {
            if (v != null) setState(() => _withdrawalRule = v);
          },
        ),
        if (_withdrawalRule == WithdrawalRule.guytonKlinger)
          ParameterSliderGroup(
            title: 'Guyton-Klinger Guardrails',
            items: [
              ParameterSliderItem(
                id: 'gkUp',
                label: 'Upper Trigger (+%)',
                value: _gkUpperTriggerPct,
                min: 10,
                max: 40,
                divisions: 6,
                formatValue: (v) => '+${v.toInt()}%',
              ),
              ParameterSliderItem(
                id: 'gkLo',
                label: 'Lower Trigger (-%)',
                value: _gkLowerTriggerPct,
                min: 10,
                max: 40,
                divisions: 6,
                formatValue: (v) => '-${v.toInt()}%',
              ),
              ParameterSliderItem(
                id: 'gkAdj',
                label: 'Spend Adjust (±%)',
                value: _gkAdjustPct,
                min: 5,
                max: 25,
                divisions: 4,
                formatValue: (v) => '±${v.toInt()}%',
              ),
            ],
            onChanged: (id, val) => setState(() {
              if (id == 'gkUp') _gkUpperTriggerPct = val;
              if (id == 'gkLo') _gkLowerTriggerPct = val;
              if (id == 'gkAdj') _gkAdjustPct = val;
            }),
          ),
        _mcDropdown<bool>(
          label: 'Multi-Stage Glide Path',
          infoText: 'Transitions your portfolio linearly from your current equity-heavy allocation to a defensive retirement allocation over the glide-path window.',
          value: _useGlidePath,
          items: const [
            DropdownMenuItem(value: false, child: Text('No (Single Stage)')),
            DropdownMenuItem(
              value: true,
              child: Text('Yes (Linear Glide Path)'),
            ),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _useGlidePath = v);
          },
        ),
        if (_useGlidePath)
          ParameterSliderGroup(
            title: 'Glide Path Schedule',
            items: [
              ParameterSliderItem(
                id: 'yRetire',
                label: 'Years to Retirement',
                value: _yearsToRetire.toDouble(),
                min: 1,
                max: _horizonYears.toDouble(),
                divisions: (_horizonYears - 1).clamp(1, 50),
                formatValue: (v) => 'Yr ${v.toInt()}',
              ),
              ParameterSliderItem(
                id: 'gYears',
                label: 'Transition Years',
                value: _glidePathYears.toDouble(),
                min: 1,
                max: 20,
                divisions: 19,
                formatValue: (v) => '${v.toInt()} yrs',
              ),
              ParameterSliderItem(
                id: 'endRet',
                label: 'Retirement Return',
                value: _endReturnPct,
                min: 2.0,
                max: 12.0,
                divisions: 20,
                formatValue: (v) => '${v.toStringAsFixed(1)}%',
              ),
            ],
            onChanged: (id, val) => setState(() {
              if (id == 'yRetire') _yearsToRetire = val.round();
              if (id == 'gYears') _glidePathYears = val.round();
              if (id == 'endRet') _endReturnPct = val;
            }),
          ),
        _mcDropdown<bool>(
          label: 'Inflation Model',
          infoText: 'Fixed % applies constant annual inflation; Historical US CPI resamples actual 1970–2025 US inflation shocks.',
          value: _useHistInflation,
          items: const [
            DropdownMenuItem(value: false, child: Text('Fixed Annual %')),
            DropdownMenuItem(
              value: true,
              child: Text('Historical US CPI (1970–2025)'),
            ),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _useHistInflation = v);
          },
        ),
        ParameterSliderGroup(
          title: 'Inflation & Tax Drag',
          items: [
            if (!_useHistInflation)
              ParameterSliderItem(
                id: 'infl',
                label: 'Inflation Rate',
                value: _inflationPct,
                min: 0.0,
                max: 7.0,
                divisions: 28,
                formatValue: (v) => '${v.toStringAsFixed(2)}%',
              ),
            ParameterSliderItem(
              id: 'tax',
              label: 'Tax Drag (on Gains)',
              value: _taxDragPct,
              min: 0.0,
              max: 35.0,
              divisions: 35,
              formatValue: (v) => '${v.toStringAsFixed(0)}%',
            ),
          ],
          onChanged: (id, val) => setState(() {
            if (id == 'infl') _inflationPct = val;
            if (id == 'tax') _taxDragPct = val;
          }),
        ),
      ],
    );
  }

  Widget _buildGoalsTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Cashflow Goals',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            IconButton(
              tooltip: 'Add Goal',
              icon: const Icon(
                Icons.add_circle_outline,
                color: AppColors.accent,
                size: 20,
              ),
              onPressed: _showAddGoalDialog,
            ),
          ],
        ),
        if (_goals.isEmpty)
          const Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: Text(
              'No cashflow goals active — tap + to add savings or retirement withdrawals.',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
          )
        else
          for (int i = 0; i < _goals.length; i++)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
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
                          _goals[i].name,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '${_goals[i].type == GoalCashflowType.contribution ? '+' : '-'}\$${_goals[i].annualAmount.toStringAsFixed(0)}/yr · Yrs ${_goals[i].startYear}–${_goals[i].endYear}',
                          style: TextStyle(
                            fontSize: 11,
                            color:
                                _goals[i].type == GoalCashflowType.contribution
                                ? AppColors.positive
                                : AppColors.warning,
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
                    onPressed: () => setState(() => _goals.removeAt(i)),
                  ),
                ],
              ),
            ),
        const Divider(color: AppColors.border, height: 22),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                const Text(
                  'ALM Liabilities',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(width: 6),
                const InfoBubbleIcon(
                  title: 'Asset-Liability Modeling (ALM)',
                  message: 'Add future liabilities (e.g., college tuition, pension obligation) to track your Funded Ratio % (Portfolio Assets / PV of Remaining Liabilities).',
                  size: 14,
                ),
              ],
            ),
            IconButton(
              tooltip: 'Add Liability',
              icon: const Icon(
                Icons.add_circle_outline,
                color: AppColors.accent,
                size: 20,
              ),
              onPressed: _showAddLiabilityDialog,
            ),
          ],
        ),
        if (_liabilities.isEmpty)
          const Text(
            'No liabilities added — Funded Ratio defaults to 100%.',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          )
        else
          for (int i = 0; i < _liabilities.length; i++)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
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
                          _liabilities[i].name,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '\$${_liabilities[i].annualAmount.toStringAsFixed(0)}/yr · Yrs ${_liabilities[i].startYear}–${_liabilities[i].endYear}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.negative,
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
                    onPressed: () => setState(() => _liabilities.removeAt(i)),
                  ),
                ],
              ),
            ),
      ],
    );
  }

  Future<void> _showAddGoalDialog() async {
    final nameCtrl = TextEditingController(text: 'Custom Goal');
    var type = GoalCashflowType.withdrawal;
    double amt = 24000;
    int startYr = 10;
    int endYr = 25;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: const Text('Add Cashflow Goal'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Goal Name'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<GoalCashflowType>(
                  initialValue: type,
                  dropdownColor: AppColors.surfaceElevated,
                  items: GoalCashflowType.values
                      .map(
                        (t) => DropdownMenuItem(value: t, child: Text(t.label)),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setDlg(() => type = v);
                  },
                ),
                const SizedBox(height: 10),
                Text('Annual Amount: \$${amt.toStringAsFixed(0)}/yr'),
                Slider(
                  value: amt,
                  min: 2000,
                  max: 120000,
                  divisions: 59,
                  onChanged: (v) => setDlg(() => amt = v),
                ),
                Text('Years: $startYr to $endYr'),
                RangeSlider(
                  values: RangeValues(startYr.toDouble(), endYr.toDouble()),
                  min: 1,
                  max: _horizonYears.toDouble(),
                  divisions: (_horizonYears - 1).clamp(1, 50),
                  onChanged: (r) => setDlg(() {
                    startYr = r.start.round();
                    endYr = r.end.round();
                  }),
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
                  _goals.add(
                    FinancialGoal(
                      name: nameCtrl.text.trim().isEmpty
                          ? 'Goal'
                          : nameCtrl.text.trim(),
                      type: type,
                      annualAmount: amt,
                      startYear: startYr,
                      endYear: endYr,
                    ),
                  );
                });
                Navigator.of(ctx).pop();
              },
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showAddLiabilityDialog() async {
    final nameCtrl = TextEditingController(text: 'College / Liability');
    double amt = 30000;
    int startYr = 5;
    int endYr = 9;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: const Text('Add ALM Liability'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Liability Name',
                  ),
                ),
                const SizedBox(height: 10),
                Text('Annual Obligation: \$${amt.toStringAsFixed(0)}/yr'),
                Slider(
                  value: amt,
                  min: 2000,
                  max: 150000,
                  divisions: 74,
                  onChanged: (v) => setDlg(() => amt = v),
                ),
                Text('Years: $startYr to $endYr'),
                RangeSlider(
                  values: RangeValues(startYr.toDouble(), endYr.toDouble()),
                  min: 1,
                  max: _horizonYears.toDouble(),
                  divisions: (_horizonYears - 1).clamp(1, 50),
                  onChanged: (r) => setDlg(() {
                    startYr = r.start.round();
                    endYr = r.end.round();
                  }),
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
                  _liabilities.add(
                    AlmLiability(
                      name: nameCtrl.text.trim().isEmpty
                          ? 'Liability'
                          : nameCtrl.text.trim(),
                      annualAmount: amt,
                      startYear: startYr,
                      endYear: endYr,
                    ),
                  );
                });
                Navigator.of(ctx).pop();
              },
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildScorecards(MonteCarloResult res) {
    final succColor = res.successRatePct >= 85
        ? AppColors.positive
        : (res.successRatePct >= 65 ? AppColors.warning : AppColors.negative);
    return ScorecardGrid(
      metrics: [
        ScorecardMetric(
          title: 'Probability of Success',
          value: '${res.successRatePct.toStringAsFixed(1)}%',
          subtitle: res.medianDepletionYear != null
              ? 'Failed paths median depletion: Yr ${res.medianDepletionYear!.toInt()}'
              : '${res.numSimulations} paths ending > \$0',
          valueColor: succColor,
          infoText: 'Percentage of simulated futures that fund all cashflow goals without running out of money.',
        ),
        ScorecardMetric(
          title: 'Median Ending Wealth',
          value: formatCompactDollar(res.medianFinalReal),
          subtitle:
              'Nominal: ${formatCompactDollar(res.medianFinalNominal)} · Purchasing power haircut: ${formatCompactDollar((res.medianFinalNominal - res.medianFinalReal).clamp(0.0, double.infinity))}',
          valueColor: AppColors.accent,
          traceBuilder: () => FormulaTrace(
            metric: 'medianFinalReal',
            label: 'Median Ending Wealth (Real)',
            value: formatCompactDollar(res.medianFinalReal),
            formula: 'median(V_T_nominal / (1 + inflation)^T)',
            terms: {
              'V_0': formatCompactDollar(_initialBalance),
              'horizon': '$_horizonYears yrs',
              'V_T_nom_p50': formatCompactDollar(res.medianFinalNominal),
              'p10_real': formatCompactDollar(res.p10FinalReal),
              'p90_real': formatCompactDollar(res.p90FinalReal),
            },
          ),
        ),
        ScorecardMetric(
          title: 'Max Sustainable Draw',
          value: '${(res.maxSwr95Pct * 100).toStringAsFixed(2)}% / yr',
          subtitle:
              '95% success (${formatCompactDollar(_initialBalance * res.maxSwr95Pct)}/yr) · 90%: ${(res.maxSwr90Pct * 100).toStringAsFixed(2)}%',
          valueColor: AppColors.positive,
          infoText:
              'Solved maximum initial inflation-adjusted withdrawal rate achieving 95% and 90% survival over $_horizonYears years.',
        ),
        ScorecardMetric(
          title: _liabilities.isNotEmpty
              ? 'ALM Funded Ratio'
              : '10th–90th Percentile',
          value: _liabilities.isNotEmpty
              ? '${res.finalFundedRatioP50.toStringAsFixed(0)}%'
              : '${formatCompactDollar(res.p10FinalReal)} – ${formatCompactDollar(res.p90FinalReal)}',
          subtitle:
              'Real CAGR: ${(res.medianCagr * 100).toStringAsFixed(2)}% · Max DD: ${(res.medianMaxDrawdown * 100).toStringAsFixed(1)}%',
          valueColor: AppColors.warning,
        ),
      ],
    );
  }

  Widget _buildFanChart(MonteCarloResult res) {
    final yrLabels = [for (final b in res.yearBands) 'Yr ${b.year}'];
    final maxVal = res.yearBands.isEmpty
        ? 0.0
        : (_showRealDollars
              ? res.yearBands.last.realP90
              : res.yearBands.last.p90);
    final useMillions = maxVal >= 2e6;
    final div = useMillions ? 1e6 : 1000.0;
    final unit = useMillions ? 'M' : 'k';
    return ChartCard(
      title:
          'Percentile Wealth Fan Chart (${_showRealDollars ? 'Real' : 'Nominal'} \$$unit)',
      infoText: 'P10 is a 1-in-10 bad market outcome, P50 is the median path, and P90 is a 1-in-10 strong market outcome.',
      trailing: Wrap(
        spacing: 6,
        children: [
          ChoiceChip(
            label: const Text('Real (CPI-Adj)'),
            selected: _showRealDollars,
            onSelected: (_) => setState(() => _showRealDollars = true),
          ),
          ChoiceChip(
            label: const Text('Nominal'),
            selected: !_showRealDollars,
            onSelected: (_) => setState(() => _showRealDollars = false),
          ),
        ],
      ),
      child: MultiSeriesLineChart(
        storageId: 'mc_fan_paths',
        unitSuffix: unit,
        sortDates: false,
        series: [
          OverlayLineSeries(
            label: 'P90 (Upside)',
            color: AppColors.positive,
            dates: yrLabels,
            values: [
              for (final b in res.yearBands)
                (_showRealDollars ? b.realP90 : b.p90) / div,
            ],
          ),
          OverlayLineSeries(
            label: 'P75',
            color: const Color(0xFF06B6D4),
            dates: yrLabels,
            values: [
              for (final b in res.yearBands)
                (_showRealDollars ? b.realP75 : b.p75) / div,
            ],
          ),
          OverlayLineSeries(
            label: 'P50 (Median)',
            color: AppColors.accent,
            dates: yrLabels,
            values: [
              for (final b in res.yearBands)
                (_showRealDollars ? b.realP50 : b.p50) / div,
            ],
          ),
          OverlayLineSeries(
            label: 'P25',
            color: AppColors.warning,
            dates: yrLabels,
            values: [
              for (final b in res.yearBands)
                (_showRealDollars ? b.realP25 : b.p25) / div,
            ],
          ),
          OverlayLineSeries(
            label: 'P10 (Downside)',
            color: AppColors.negative,
            dates: yrLabels,
            values: [
              for (final b in res.yearBands)
                (_showRealDollars ? b.realP10 : b.p10) / div,
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCashVsGrowthChart(MonteCarloResult res) {
    final yrLabels = [for (final b in res.yearBands) 'Yr ${b.year}'];
    final lastB = res.yearBands.last;
    final endTotal = _showRealDollars ? lastB.realP50 : lastB.p50;
    final endContrib = _showRealDollars
        ? lastB.contributedReal
        : lastB.contributedNominal;
    final endGrowth = endTotal - endContrib;

    final maxVal = endTotal;
    final useMillions = maxVal >= 2e6;
    final div = useMillions ? 1e6 : 1000.0;
    final unit = useMillions ? 'M' : 'k';

    return ChartCard(
      title:
          'Cash Added vs. Natural Compounded Growth (${_showRealDollars ? 'Real' : 'Nominal'} \$$unit)',
      subtitle:
          'Median Ending Wealth: ${formatCompactDollar(endTotal)} = Net Principal & Cash Added (${formatCompactDollar(endContrib)}) + Natural Growth (${formatCompactDollar(endGrowth)})',
      infoText: 'Separates how much of your ending median wealth came from your initial balance + net cash contributions versus market compounding.',
      child: MultiSeriesLineChart(
        storageId: 'mc_cash_vs_growth',
        unitSuffix: unit,
        sortDates: false,
        series: [
          OverlayLineSeries(
            label: 'Total Median Wealth (P50)',
            color: AppColors.accent,
            dates: yrLabels,
            values: [
              for (final b in res.yearBands)
                (_showRealDollars ? b.realP50 : b.p50) / div,
            ],
          ),
          OverlayLineSeries(
            label: 'Natural Growth (Gains)',
            color: AppColors.positive,
            dates: yrLabels,
            values: [
              for (final b in res.yearBands)
                ((_showRealDollars ? b.realP50 : b.p50) -
                        (_showRealDollars
                            ? b.contributedReal
                            : b.contributedNominal)) /
                    div,
            ],
          ),
          OverlayLineSeries(
            label: 'Net Principal + Cash Added',
            color: AppColors.warning,
            dates: yrLabels,
            values: [
              for (final b in res.yearBands)
                (_showRealDollars ? b.contributedReal : b.contributedNominal) /
                    div,
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPerformanceSummaryTable(MonteCarloResult res) {
    final sums = res.percentileSummaries;
    String pct(double v) => '${(v * 100).toStringAsFixed(2)}%';
    return AnalyticsTableCard(
      title: 'Performance Summary (10th–90th Percentiles)',
      infoText: 'Compares return, ending wealth, Safe Withdrawal Rate (annuity depletion over horizon), Perpetual Withdrawal Rate (preserving real principal), and Max Drawdown across market outcomes.',
      columns: [
        const DataColumn(label: Text('Metric')),
        for (final s in sums)
          DataColumn(label: Text('${s.percentile}th Pct'), numeric: true),
      ],
      rows: [
        DataRow(
          cells: [
            const DataCell(
              Text(
                'Annualized Return (Nominal)',
                style: TextStyle(fontWeight: FontWeight.w500),
              ),
            ),
            for (final s in sums) DataCell(Text(pct(s.nominalCagr))),
          ],
        ),
        DataRow(
          cells: [
            const DataCell(
              Text(
                'Annualized Return (Real)',
                style: TextStyle(fontWeight: FontWeight.w500),
              ),
            ),
            for (final s in sums) DataCell(Text(pct(s.realCagr))),
          ],
        ),
        DataRow(
          cells: [
            const DataCell(
              Text(
                'End Balance (Nominal)',
                style: TextStyle(fontWeight: FontWeight.w500),
              ),
            ),
            for (final s in sums)
              DataCell(Text(formatCompactDollar(s.endNominal))),
          ],
        ),
        DataRow(
          cells: [
            const DataCell(
              Text(
                'End Balance (Real)',
                style: TextStyle(fontWeight: FontWeight.w500),
              ),
            ),
            for (final s in sums)
              DataCell(
                Text(
                  formatCompactDollar(s.endReal),
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: AppColors.accent,
                  ),
                ),
              ),
          ],
        ),
        DataRow(
          cells: [
            const DataCell(
              Text(
                'Safe Withdrawal Rate (SWR)',
                style: TextStyle(fontWeight: FontWeight.w500),
              ),
            ),
            for (final s in sums)
              DataCell(
                Text(
                  pct(s.safeWithdrawalRate),
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: AppColors.positive,
                  ),
                ),
              ),
          ],
        ),
        DataRow(
          cells: [
            const DataCell(
              Text(
                'Perpetual Withdrawal Rate (PWR)',
                style: TextStyle(fontWeight: FontWeight.w500),
              ),
            ),
            for (final s in sums)
              DataCell(Text(pct(s.perpetualWithdrawalRate))),
          ],
        ),
        DataRow(
          cells: [
            const DataCell(
              Text(
                'Max Drawdown (Real)',
                style: TextStyle(fontWeight: FontWeight.w500),
              ),
            ),
            for (final s in sums)
              DataCell(
                Text(
                  pct(s.maxDrawdown),
                  style: const TextStyle(color: AppColors.negative),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildExpectedReturnHorizonTable(MonteCarloResult res) {
    String pct(double v) => '${(v * 100).toStringAsFixed(2)}%';
    return AnalyticsTableCard(
      title: 'Expected Annual Real Return by Horizon',
      infoText: 'Shows how annualized real return dispersion narrows over longer holding periods (1 Yr vs. 10–30 Yrs).',
      columns: const [
        DataColumn(label: Text('Horizon')),
        DataColumn(label: Text('10th Pct'), numeric: true),
        DataColumn(label: Text('25th Pct'), numeric: true),
        DataColumn(label: Text('50th (Median)'), numeric: true),
        DataColumn(label: Text('75th Pct'), numeric: true),
        DataColumn(label: Text('90th Pct'), numeric: true),
      ],
      rows: res.expectedReturnByHorizon.map((r) {
        return DataRow(
          cells: [
            DataCell(
              Text(
                '${r.year} ${r.year == 1 ? 'Year' : 'Years'}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            DataCell(
              Text(
                pct(r.p10),
                style: TextStyle(
                  color: r.p10 >= 0
                      ? AppColors.textPrimary
                      : AppColors.negative,
                ),
              ),
            ),
            DataCell(Text(pct(r.p25))),
            DataCell(
              Text(
                pct(r.p50),
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.accent,
                ),
              ),
            ),
            DataCell(Text(pct(r.p75))),
            DataCell(
              Text(
                pct(r.p90),
                style: const TextStyle(color: AppColors.positive),
              ),
            ),
          ],
        );
      }).toList(),
    );
  }

  Widget _buildSurvivalTable(MonteCarloResult res) {
    return AnalyticsTableCard(
      title: 'Portfolio Survival Probabilities',
      infoText: 'Percentage of simulated paths with a positive balance (> \$0) at each milestone year.',
      columns: const [
        DataColumn(label: Text('Milestone')),
        DataColumn(label: Text('Survival Probability'), numeric: true),
      ],
      rows: res.survivalByYear.map((s) {
        final col = s.survivalPct >= 85
            ? AppColors.positive
            : (s.survivalPct >= 65 ? AppColors.warning : AppColors.negative);
        return DataRow(
          cells: [
            DataCell(
              Text(
                'Year ${s.year}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            DataCell(
              Text(
                '${s.survivalPct.toStringAsFixed(1)}%',
                style: TextStyle(fontWeight: FontWeight.w700, color: col),
              ),
            ),
          ],
        );
      }).toList(),
    );
  }

  Widget _buildMilestoneTable(MonteCarloResult res) {
    final milestones = res.yearBands
        .where((b) => b.year == 0 || b.year % 5 == 0 || b.year == _horizonYears)
        .toList();
    String fmt(double v) => formatCompactDollar(v);
    return AnalyticsTableCard(
      title:
          'Milestone Percentile Balances (${_showRealDollars ? 'Real' : 'Nominal'})',
      columns: [
        const DataColumn(label: Text('Year')),
        const DataColumn(label: Text('P10'), numeric: true),
        const DataColumn(label: Text('P25'), numeric: true),
        const DataColumn(label: Text('P50 (Median)'), numeric: true),
        const DataColumn(label: Text('P75'), numeric: true),
        const DataColumn(label: Text('P90'), numeric: true),
        if (_liabilities.isNotEmpty)
          const DataColumn(label: Text('Funded %'), numeric: true),
      ],
      rows: milestones.map((b) {
        return DataRow(
          cells: [
            DataCell(
              Text(
                'Year ${b.year}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            DataCell(
              Text(
                fmt(_showRealDollars ? b.realP10 : b.p10),
                style: const TextStyle(color: AppColors.negative),
              ),
            ),
            DataCell(Text(fmt(_showRealDollars ? b.realP25 : b.p25))),
            DataCell(
              Text(
                fmt(_showRealDollars ? b.realP50 : b.p50),
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.accent,
                ),
              ),
            ),
            DataCell(Text(fmt(_showRealDollars ? b.realP75 : b.p75))),
            DataCell(
              Text(
                fmt(_showRealDollars ? b.realP90 : b.p90),
                style: const TextStyle(color: AppColors.positive),
              ),
            ),
            if (_liabilities.isNotEmpty)
              DataCell(Text('${b.fundedRatioP50.toStringAsFixed(0)}%')),
          ],
        );
      }).toList(),
    );
  }

  Widget _mcDropdown<T>({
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
}

class _McTabBtn extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _McTabBtn({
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
