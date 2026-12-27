import 'package:material_ui/material_ui.dart';

import '../engine/capm_engine.dart';
import '../engine/factor_engine.dart';
import '../services/factor_dataset_loader.dart';
import '../engine/manager_matching_engine.dart';
import '../engine/portfolio_backtest_engine.dart';
import '../engine/synthetic_benchmark_engine.dart';
import '../engine/trading_friction_engine.dart';
import '../models/formula_trace.dart';
import '../models/market_hypothesis.dart';
import '../models/saved_portfolio.dart';
import '../models/series_provenance.dart';
import '../services/hypothesis_context_service.dart';
import '../services/market_snapshot_service.dart';
import '../services/synthetic_benchmark_store.dart';
import '../services/ticker_universe_store.dart';
import '../services/workspace_context.dart';
import '../theme/app_theme.dart';
import '../widgets/backtest_charts.dart';
import '../widgets/customizable_dashboard_grid.dart';
import '../widgets/export_menu_button.dart';
import '../widgets/factor_charts.dart';
import '../widgets/fx_decomposition_card.dart';
import '../widgets/portfolio_saver_dialog.dart';
import '../widgets/quick_log_hypothesis_dialog.dart';
import '../widgets/studio_templates.dart';
import '../widgets/synthetic_benchmark_dialog.dart';
import '../widgets/template_charts.dart';
import '../models/tool_io_envelope.dart';
import '../widgets/ticker_import_dialog.dart';
import '../widgets/tool_json_io_dialog.dart';

part 'portfolio_backtest_sidebar.dart';
part 'portfolio_backtest_tables.dart';
part 'portfolio_backtest_analysis.dart';

class PortfolioBacktestScreen extends StatefulWidget {
  const PortfolioBacktestScreen({super.key});

  @override
  State<PortfolioBacktestScreen> createState() =>
      _PortfolioBacktestScreenState();
}

class _PortfolioBacktestScreenState extends State<PortfolioBacktestScreen> {
  String? _cachedBtKey;
  PortfolioBacktestResult? _cachedBtRes;
  String? _cachedBtErr;
  RegressionResult? _cachedStyleReg;
  RegressionResult? _cachedFullFactorReg;
  String? _cachedFactorNote;
  FactorDataset? _dataset;
  String? _loadError;

  RebalanceFrequency _rebalance = RebalanceFrequency.annual;
  TimePeriodMode _timePeriod = TimePeriodMode.yearToYear;
  String? _startYear;
  String? _endYear;
  int _startMonth = 1;
  int _endMonth = 12;
  bool _includeYtd = true;

  double _initialBalance = 10000.0;
  CashflowMode _cashflowMode = CashflowMode.none;
  double _cashflowAmount = 500.0;
  double _cashflowPercent = 4.0;

  LeverageType _leverageType = LeverageType.none;
  double _leverageRatio = 1.5;
  double _fixedDebtAmount = 5000.0;
  double _borrowRatePct = 4.5;

  bool _reinvestDividends = true;
  double _estimatedYieldPct = 2.0;
  double _expenseRatioPct = 0.0;
  double _rebalanceCostBps = 0.0;
  bool _usePerTickerSpreads = false;
  final Map<String, LiquidityTier> _tickerTiers = {};
  final Map<String, double> _customHalfSpreadBps = {};
  int _spreadImportGen = 0;
  bool _displayIncome = true;
  bool _styleAnalysis = true;
  bool _factorRegression = true;
  RegimeMode _regimeMode = RegimeMode.volatility;

  int _sidebarTab = 0; // 0 = Settings, 1 = Portfolio Assets
  final TextEditingController _initialAmtCtrl = TextEditingController(
    text: '10000',
  );
  final TextEditingController _bulkController = TextEditingController();
  final GlobalKey _pageCaptureKey = GlobalKey();
  String _bulkStatus = '';
  List<String> _suggestions = const [];

  WorkspaceContext get _ws => WorkspaceContext.instance;

  @override
  void initState() {
    super.initState();
    _ws.addListener(_onWorkspaceChanged);
    SyntheticBenchmarkStore.instance.addListener(_onWorkspaceChanged);
    SyntheticBenchmarkStore.instance.ensureLoaded();
    _loadData();
  }

  void _onWorkspaceChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _ws.removeListener(_onWorkspaceChanged);
    SyntheticBenchmarkStore.instance.removeListener(_onWorkspaceChanged);
    _initialAmtCtrl.dispose();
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
            'Loaded ${res.found.length} holding(s)'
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
    final mktProxy = FactorFund(
      ticker: 'MKT',
      name: 'Broad Market (FF Mkt-RF + RF)',
      returns: [
        for (final pt in effFactorSeries)
          MonthlyReturnPoint(date: pt.date, ret: pt.mktRf + pt.rf),
      ],
    );

    final baseFunds = trimFactorFundsAsOf(<FactorFund>[
      mktProxy,
      ...ds.preloadedFunds,
      ...TickerUniverseStore.instance.importedFunds.where(
        (imp) => !ds.preloadedFunds.any((p) => p.ticker == imp.ticker),
      ),
    ], asOfYm);
    final syntheticFunds = <FactorFund>[];
    for (final spec in SyntheticBenchmarkStore.instance.specs) {
      try {
        final effectiveSpec =
            spec.kind == SyntheticBenchmarkKind.weightedBasket &&
                    spec.weightingScheme == BasketWeightingScheme.equalWeight &&
                    spec.tickers.isEmpty &&
                    spec.weights.isEmpty
                ? SyntheticBenchmarkSpec(
                    id: spec.id,
                    name: spec.name,
                    kind: spec.kind,
                    tickers: [
                      for (final f in baseFunds)
                        if (f.ticker != 'MKT') f.ticker,
                    ],
                    excludedTickers: spec.excludedTickers,
                    weightingScheme: spec.weightingScheme,
                    missingHistoryPolicy: spec.missingHistoryPolicy,
                    rebalance: spec.rebalance,
                    rebalanceCostBps: spec.rebalanceCostBps,
                    annualFeeBps: spec.annualFeeBps,
                  )
                : spec;
        final built = buildSyntheticBenchmark(
          spec: effectiveSpec,
          universeFunds: baseFunds,
          factorSeries: effFactorSeries,
          normalizeWeights: true,
        );
        syntheticFunds.add(built.fund);
      } catch (_) {
        // Skip specs lacking required constituents or external CPI series.
      }
    }
    final allFunds = <FactorFund>[...baseFunds, ...syntheticFunds];
    final fundMap = {for (final f in allFunds) f.ticker: f};

    final benchFund = fundMap[_ws.benchmarkTicker] ?? mktProxy;
    final activeHoldings = _ws.activeTickers
        .map((t) => fundMap[t])
        .whereType<FactorFund>()
        .toList();

    final weightsMap = <String, double>{
      for (final h in activeHoldings)
        h.ticker: _ws.weightsPct[h.ticker] ?? (100.0 / activeHoldings.length),
    };

    // Compute available overlapping years across active holdings & benchmark
    final availableYears = _computeAvailableYears(activeHoldings, benchFund);
    final effectiveStartYear =
        (_startYear != null && availableYears.contains(_startYear))
        ? _startYear!
        : (availableYears.isNotEmpty ? availableYears.first : '1985');
    final effectiveEndYear =
        (_endYear != null && availableYears.contains(_endYear))
        ? _endYear!
        : (availableYears.isNotEmpty ? availableYears.last : '2026');

    final startYm = _timePeriod == TimePeriodMode.monthToMonth
        ? '$effectiveStartYear-${_startMonth.toString().padLeft(2, '0')}'
        : '$effectiveStartYear-01';
    final endYm = _timePeriod == TimePeriodMode.monthToMonth
        ? '$effectiveEndYear-${_endMonth.toString().padLeft(2, '0')}'
        : '$effectiveEndYear-12';

    final perTickerSpreads = _effectivePerTickerHalfSpreadBps(activeHoldings);
    final spreadsKey = perTickerSpreads == null
        ? ''
        : perTickerSpreads.entries.map((e) => '${e.key}:${e.value}').join(',');

    final btKey =
        '${activeHoldings.map((h) => h.ticker).join(",")}|'
        '${activeHoldings.map((h) => weightsMap[h.ticker] ?? "").join(",")}|'
        '${benchFund.ticker}|${allFunds.length}|$_initialBalance|'
        '${_cashflowMode.name}|$_cashflowAmount|$_cashflowPercent|'
        '${_rebalance.name}|${_leverageType.name}|$_leverageRatio|'
        '$_fixedDebtAmount|$_borrowRatePct|$_reinvestDividends|'
        '$_estimatedYieldPct|$_expenseRatioPct|$_rebalanceCostBps|$spreadsKey|'
        '${_regimeMode.name}|${_ws.riskFreeRateAnnual}|'
        '${availableYears.isNotEmpty ? startYm : ""}|'
        '${availableYears.isNotEmpty ? endYm : ""}|$_includeYtd|'
        '$_startYear|$_endYear|${_ws.dateWindow.months}|${asOfYm ?? ""}|'
        '$_styleAnalysis|$_factorRegression';
    PortfolioBacktestResult? result;
    String? btError;
    RegressionResult? styleReg;
    RegressionResult? fullFactorReg;
    String? factorNote;
    if (_cachedBtKey == btKey) {
      result = _cachedBtRes;
      btError = _cachedBtErr;
      styleReg = _cachedStyleReg;
      fullFactorReg = _cachedFullFactorReg;
      factorNote = _cachedFactorNote;
    } else {
      try {
        result = runPortfolioBacktest(
          holdings: activeHoldings,
          weightsPct: weightsMap,
          benchmark: benchFund,
          initialBalance: _initialBalance,
          cashflowMode: _cashflowMode,
          cashflowAmount: _cashflowAmount,
          cashflowPercentAnnual: _cashflowPercent,
          rebalance: _rebalance,
          leverageType: _leverageType,
          leverageRatio: _leverageRatio,
          fixedDebtAmount: _fixedDebtAmount,
          borrowRateAnnual: _borrowRatePct / 100.0,
          reinvestDividends: _reinvestDividends,
          estimatedYieldAnnual: _estimatedYieldPct / 100.0,
          expenseRatioAnnual: _expenseRatioPct / 100.0,
          rebalanceCostBps: _rebalanceCostBps,
          perTickerHalfSpreadBps: perTickerSpreads,
          regimeMode: _regimeMode,
          annualRf: _ws.riskFreeRateAnnual,
          startYm: availableYears.isNotEmpty ? startYm : null,
          endYm: availableYears.isNotEmpty ? endYm : null,
          includeYtd: _includeYtd,
          maxMonths: _startYear == null && _endYear == null
              ? _ws.dateWindow.months
              : null,
        );
      } catch (e) {
        btError = e.toString();
      }

      if (result != null && (_styleAnalysis || _factorRegression)) {
        final aligned = alignFundWithFactors(
          result.portfolioMonthlySeries,
          effFactorSeries,
        );
        if (_styleAnalysis) {
          try {
            styleReg = runMultivariateRegression(aligned, const [
              'mkt_rf',
              'smb',
              'hml',
            ], definitions: ds.definitions);
          } catch (e) {
            factorNote = 'Style Analysis: $e';
          }
        }
        if (_factorRegression) {
          try {
            fullFactorReg = runMultivariateRegression(aligned, const [
              'mkt_rf',
              'smb',
              'hml',
              'rmw',
              'cma',
              'mom',
            ], definitions: ds.definitions);
          } catch (e) {
            factorNote ??= 'Factor Regression: $e';
          }
        }
      }
      _cachedBtKey = btKey;
      _cachedBtRes = result;
      _cachedBtErr = btError;
      _cachedStyleReg = styleReg;
      _cachedFullFactorReg = fullFactorReg;
      _cachedFactorNote = factorNote;
    }

    return StudioScaffold(
      captureKey: _pageCaptureKey,
      title: 'Portfolio Backtest Studio',
      subtitle:
          '${activeHoldings.length} holdings vs. ${benchFund.ticker} · Rebalance: ${_rebalance.label} · Window: ${_ws.dateWindow.label}',
      jsonIoButton: ToolJsonIoButton(
          toolId: 'portfolio_backtest',
          buildExportEnvelope: () => ToolIoEnvelope.now(
            tool: 'portfolio_backtest',
            dataSnapshotId: MarketSnapshotService.idForFactorFunds(
              [...activeHoldings, benchFund],
              factorSeries: (_styleAnalysis || _factorRegression)
                  ? effFactorSeries
                  : null,
              asOfDate: asOfYm,
            ),
            asOfDate: asOfYm,
            provenance: buildFundsProvenanceSummary(
              [...activeHoldings, benchFund],
              factorSeries: (_styleAnalysis || _factorRegression)
                  ? effFactorSeries
                  : null,
              asOfDate: asOfYm,
              effectiveAdjustmentOverride: _reinvestDividends
                  ? null
                  : PriceAdjustmentType.syntheticUnadjusted,
            ),
            inputs: {
              'initialBalance': _initialBalance,
              'rebalance': _rebalance.name,
              'reinvestDividends': _reinvestDividends,
              'expenseRatioAnnual': _expenseRatioPct / 100.0,
              'rebalanceCostBps': _rebalanceCostBps,
              if (perTickerSpreads != null && perTickerSpreads.isNotEmpty)
                'perTickerHalfSpreadBps': perTickerSpreads,
              'includeYtd': _includeYtd,
              'benchmarkTicker': benchFund.ticker,
            },
            outputs: result == null
                ? null
                : {
                    'months': result.months,
                    'cagr': result.portfolioStats.cagr,
                    'finalBalance': result.portfolioStats.finalBalance,
                    'annualVolatility': result.portfolioStats.annualVolatility,
                    'sharpeRatio': result.portfolioStats.sharpeRatio,
                    'sortinoRatio': result.portfolioStats.sortinoRatio,
                    'maxDrawdown': result.portfolioStats.maxDrawdown,
                    'benchmarkCagr': result.benchmarkStats.cagr,
                  },
          ),
          onImportEnvelope: (env) {
            final inp = env.inputs;
            setState(() {
              if (inp['initialBalance'] is num) {
                _initialBalance = (inp['initialBalance'] as num).toDouble();
              }
              if (inp['rebalance'] is String) {
                final name = inp['rebalance'] as String;
                _rebalance = RebalanceFrequency.values.firstWhere(
                  (r) => r.name == name,
                  orElse: () => _rebalance,
                );
              }
              if (inp['reinvestDividends'] is bool) {
                _reinvestDividends = inp['reinvestDividends'] as bool;
              }
              if (inp['expenseRatioAnnual'] is num) {
                _expenseRatioPct =
                    (inp['expenseRatioAnnual'] as num).toDouble() * 100.0;
              }
              if (inp['rebalanceCostBps'] is num) {
                _rebalanceCostBps =
                    (inp['rebalanceCostBps'] as num).toDouble();
              }
              final rawSpreads = inp['perTickerHalfSpreadBps'];
              if (rawSpreads is Map && rawSpreads.isNotEmpty) {
                _usePerTickerSpreads = true;
                _tickerTiers.clear();
                _customHalfSpreadBps.clear();
                for (final entry in rawSpreads.entries) {
                  final val = entry.value;
                  if (val is num && val.isFinite && val >= 0) {
                    final sym = entry.key.toString().trim().toUpperCase();
                    final bps = val.toDouble();
                    final matchingTier = LiquidityTier.values.firstWhere(
                      (t) =>
                          t != LiquidityTier.custom &&
                          (t.defaultHalfSpreadBps - bps).abs() < 1e-9,
                      orElse: () => LiquidityTier.custom,
                    );
                    _tickerTiers[sym] = matchingTier;
                    if (matchingTier == LiquidityTier.custom) {
                      _customHalfSpreadBps[sym] = bps;
                    }
                  }
                }
                _spreadImportGen++;
              } else if (inp.containsKey('perTickerHalfSpreadBps')) {
                _usePerTickerSpreads = false;
              }
              if (inp['includeYtd'] is bool) {
                _includeYtd = inp['includeYtd'] as bool;
              }
            });
          },
        ),
        marketDbButton: TickerImportButton(onImported: () => setState(() {})),
        headerActions: [
          IconButton(
            tooltip: 'Log thesis to Hypothesis Journal',
            icon: const Icon(Icons.menu_book_outlined, size: 18),
            onPressed: () => showQuickLogHypothesisDialog(
              context,
              initialTickers:
                  activeHoldings.map((h) => h.ticker).toList(growable: false),
              initialBenchmark: benchFund.ticker,
              initialCategory: HypothesisCategory.positionThesis,
              initialSummary:
                  'Backtest ${activeHoldings.map((h) => h.ticker).join(', ')} vs ${benchFund.ticker}',
            ),
          ),
        ],
        exportButton: ExportMenuButton(
          buildPayload: result == null
              ? null
              : () => ExportPayload(
                  baseFileName: 'backtest_vs_${benchFund.ticker}',
                  pngBoundaryKey: _pageCaptureKey,
                  csvHeaders: const [
                    'Date',
                    'Portfolio_Value',
                    'Benchmark_Value',
                    'Portfolio_Return_%',
                    'Benchmark_Return_%',
                    'Portfolio_DD_%',
                  ],
                  csvRows: [
                    for (final pt in result!.trajectory)
                      [
                        pt.date,
                        pt.portfolioValue.toStringAsFixed(2),
                        pt.benchmarkValue.toStringAsFixed(2),
                        (pt.portfolioReturn * 100).toStringAsFixed(3),
                        (pt.benchmarkReturn * 100).toStringAsFixed(3),
                        (pt.portfolioDrawdown * 100).toStringAsFixed(2),
                      ],
                  ],
                  jsonPayload: {
                    'benchmark': benchFund.ticker,
                    'rebalance': _rebalance.name,
                    'initialBalance': _initialBalance,
                    'cashflowMode': _cashflowMode.name,
                    'cashflowAmount': _cashflowAmount,
                    'leverageType': _leverageType.name,
                    'reinvestDividends': _reinvestDividends,
                    'weightsPct': weightsMap,
                    'portfolioCagr': result.portfolioStats.cagr,
                    'benchmarkCagr': result.benchmarkStats.cagr,
                    'maxDrawdown': result.portfolioStats.maxDrawdown,
                    'sharpe': result.portfolioStats.sharpeRatio,
                  },
                ),
        ),
        portfoliosButton: PortfolioPickerButton(
          currentHoldings: () => [
            for (final h in activeHoldings)
              PortfolioHolding(
                ticker: h.ticker,
                name: h.name,
                weightPct: weightsMap[h.ticker] ?? 0.0,
              ),
          ],
          currentBenchmark: () => _ws.benchmarkTicker,
          onLoadPortfolio: (pf) async {
            final res = await TickerUniverseStore.instance.resolveTickers([
              ...pf.holdings.map((h) => h.ticker),
              pf.benchmarkTicker,
            ], ds.preloadedFunds);
            if (!mounted) return;
            final loadedTickers = <String>[];
            final loadedWeights = <String, double>{};
            for (final h in pf.holdings) {
              final sym = h.ticker.toUpperCase();
              if (res.found.any((f) => f.ticker == sym)) {
                loadedTickers.add(sym);
                loadedWeights[sym] = h.weightPct;
              }
            }
            if (loadedTickers.isNotEmpty) {
              _ws.setActiveTickers(
                loadedTickers,
                focus: loadedTickers.first,
                weightsPct: loadedWeights,
              );
              _ws.setBenchmarkTicker(pf.benchmarkTicker);
            }
          },
        ),
      sidebar: _buildSidebar(
        allFunds,
        benchFund,
        activeHoldings,
        weightsMap,
        availableYears,
        effectiveStartYear,
        effectiveEndYear,
      ),
      sections: [
        if (btError != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                btError,
                style: TextStyle(color: AppColors.negative),
              ),
            ),
          )
        else if (result != null) ...[
          // 1. Highlights (BLUF)
          _buildHighlightsBluf(result, benchFund.ticker),
          CustomizableDashboardGrid(
            storageKey: 'portfolio_backtest_summary',
            items: [
              DashboardItem(
                id: 'bt_alloc_donut',
                title: 'Portfolio Allocation',
                defaultSpan: 4,
                defaultRows: 9,
                preferredAspectRatio: 1.3,
                child: ChartCard(
                  title: 'Portfolio Allocation',
                  infoText: 'Target sleeve weights normalized to 100%. Compare this against Risk Contribution below to see if one volatile asset dominates total risk.',
                  child: AllocationDonutChart(
                    slices: [
                      for (int i = 0; i < result.holdingContributions.length; i++)
                        DonutSlice(
                          label: result.holdingContributions[i].ticker,
                          valuePct: result.holdingContributions[i].weightPct,
                          color: paletteColor(i),
                        ),
                    ],
                  ),
                ),
              ),
              DashboardItem(
                id: 'bt_summary_table',
                title: 'Performance Summary',
                defaultSpan: 8,
                defaultRows: 9,
                canAutoFit: true,
                child: _buildSummaryTable(result, benchFund.ticker),
              ),
              DashboardItem(
                id: 'bt_growth_chart',
                title: 'Portfolio Growth (\$k)',
                defaultFullWidth: true,
                defaultRows: 10,
                preferredAspectRatio: 2.5,
                child: ChartCard(
                  title: 'Portfolio Growth (\$k) vs. ${benchFund.ticker}',
                  infoText: 'Cumulative dollar growth of your initial balance plus any cashflows. Look for consistent separation above the benchmark and how quickly the portfolio recovers after dips.',
                  child: MultiSeriesLineChart(
                    storageId: 'bt_growth',
                    unitSuffix: 'k',
                    series: [
                      OverlayLineSeries(
                        label: 'Portfolio',
                        color: AppColors.accent,
                        dates: [for (final p in result.trajectory) p.date],
                        values: [
                          for (final p in result.trajectory)
                            p.portfolioValue / 1000.0,
                        ],
                      ),
                      OverlayLineSeries(
                        label: benchFund.ticker,
                        color: AppColors.warning,
                        dates: [for (final p in result.trajectory) p.date],
                        values: [
                          for (final p in result.trajectory)
                            p.benchmarkValue / 1000.0,
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              DashboardItem(
                id: 'bt_annual_chart',
                title: 'Annual Returns vs. ${benchFund.ticker}',
                defaultFullWidth: true,
                defaultRows: 10,
                preferredAspectRatio: 2.5,
                child: ChartCard(
                  title: 'Annual Returns vs. ${benchFund.ticker}',
                  infoText: 'Calendar-year total returns side by side. Reveals whether outperformance is steady across years or driven by a single outlier year.',
                  child: AnnualComparisonBarChart(
                    storageId: 'bt_annual',
                    benchmarkLabel: benchFund.ticker,
                    rows: result.annualReturns,
                  ),
                ),
              ),
              DashboardItem(
                id: 'bt_trailing_table',
                title: 'Trailing Returns',
                defaultSpan: 6,
                defaultRows: 7,
                canAutoFit: true,
                child: _buildTrailingTable(
                  result.trailingReturns,
                  benchFund.ticker,
                ),
              ),
              DashboardItem(
                id: 'bt_holdings_table',
                title: 'Holdings Breakdown & Risk Contribution',
                defaultSpan: 6,
                defaultRows: 7,
                canAutoFit: true,
                child: _buildHoldingsContributionTable(
                  result.holdingContributions,
                ),
              ),
              if (result.holdingContributions.length >= 2)
                DashboardItem(
                  id: 'bt_risk_donut',
                  title: 'Risk Contribution Breakdown (%)',
                  defaultSpan: 4,
                  defaultRows: 9,
                  preferredAspectRatio: 1.3,
                  child: ChartCard(
                    title: 'Risk Contribution Breakdown (%)',
                    child: AllocationDonutChart(
                      slices: [
                        for (int i = 0; i < result.holdingContributions.length; i++)
                          DonutSlice(
                            label: result.holdingContributions[i].ticker,
                            valuePct: result
                                .holdingContributions[i]
                                .riskContributionPct
                                .clamp(0.0, 100.0),
                            color: paletteColor(i),
                          ),
                      ],
                    ),
                  ),
                ),
              DashboardItem(
                id: 'bt_drawdown_chart',
                title: 'Drawdowns — Underwater (%)',
                defaultSpan: result.holdingContributions.length >= 2 ? 8 : 12,
                defaultRows: 10,
                preferredAspectRatio: 2.5,
                child: ChartCard(
                  title: 'Drawdowns — Underwater (%) vs. ${benchFund.ticker}',
                  infoText: 'Percentage decline from each prior all-time peak. Smaller drops and shorter recovery periods mean lower sequence-of-returns risk.',
                  child: MultiSeriesLineChart(
                    storageId: 'bt_drawdown',
                    unitSuffix: '%',
                    series: [
                      OverlayLineSeries(
                        label: 'Portfolio DD',
                        color: AppColors.negative,
                        dates: [for (final p in result.trajectory) p.date],
                        values: [
                          for (final p in result.trajectory)
                            p.portfolioDrawdown * 100.0,
                        ],
                      ),
                      OverlayLineSeries(
                        label: '${benchFund.ticker} DD',
                        color: AppColors.textSecondary,
                        dates: [for (final p in result.trajectory) p.date],
                        values: [
                          for (final p in result.trajectory)
                            p.benchmarkDrawdown * 100.0,
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              DashboardItem(
                id: 'bt_histogram_chart',
                title: 'Monthly Return Distribution Histogram',
                defaultSpan: 6,
                defaultRows: 9,
                preferredAspectRatio: 1.9,
                child: ChartCard(
                  title: 'Monthly Return Distribution Histogram',
                  infoText: 'Frequency of monthly returns. Left-skewed tails indicate larger crash months; a tighter bell curve indicates steadier compounding.',
                  child: ReturnHistogramChart(
                    storageId: 'bt_histogram',
                    bins: result.histogramBins,
                  ),
                ),
              ),
              DashboardItem(
                id: 'bt_risk_table',
                title: 'Risk & Return Metrics',
                defaultSpan: 6,
                defaultRows: 9,
                canAutoFit: true,
                child: _buildRiskAndReturnTable(result, benchFund.ticker),
              ),
              if (result.rolling36M.length >= 2)
                DashboardItem(
                  id: 'bt_rolling_chart',
                  title: 'Rolling 36M Annualized Return',
                  defaultFullWidth: true,
                  defaultRows: 10,
                  preferredAspectRatio: 2.5,
                  child: ChartCard(
                    title: 'Rolling 36-Month Annualized Return (CAGR %)',
                    infoText: '3-year annualized return rolled month-by-month. Eliminates start/end date luck and shows how reliably the portfolio beats its benchmark over 3-year horizons.',
                    child: MultiSeriesLineChart(
                      storageId: 'bt_rolling_36m',
                      unitSuffix: '%',
                      series: [
                        OverlayLineSeries(
                          label: 'Portfolio 3Y CAGR',
                          color: AppColors.accent,
                          dates: [for (final r in result.rolling36M) r.date],
                          values: [
                            for (final r in result.rolling36M)
                              r.portfolioCagr * 100.0,
                          ],
                        ),
                        OverlayLineSeries(
                          label: '${benchFund.ticker} 3Y CAGR',
                          color: AppColors.warning,
                          dates: [for (final r in result.rolling36M) r.date],
                          values: [
                            for (final r in result.rolling36M)
                              r.benchmarkCagr * 100.0,
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              DashboardItem(
                id: 'bt_monthly_heatmap',
                title: 'Monthly Returns Calendar Heatmap',
                defaultFullWidth: true,
                defaultRows: 8,
                canAutoFit: true,
                child: _buildMonthlyHeatmapTable(
                  result.trajectory,
                  result.annualReturns,
                ),
              ),
              if (result.holdingTickers.length >= 2)
                DashboardItem(
                  id: 'bt_corr_matrix',
                  title: 'Asset Correlations Matrix',
                  defaultSpan: 6,
                  defaultRows: 8,
                  canAutoFit: true,
                  child: ChartCard(
                    title: 'Asset Correlations Matrix',
                    infoText: 'Pairwise return correlations (-1.0 to +1.0). Values near 0 or negative provide genuine diversification during market stress.',
                    child: CorrelationHeatmapGrid(
                      labels: result.holdingTickers,
                      matrix: result.correlationMatrix,
                    ),
                  ),
                ),
              if (_displayIncome && result.incomeRows.isNotEmpty) ...[
                DashboardItem(
                  id: 'bt_income_chart',
                  title: 'Estimated Annual Income (\$)',
                  defaultFullWidth: true,
                  defaultRows: 10,
                  preferredAspectRatio: 2.5,
                  child: _buildIncomeChartCard(
                    result.incomeRows,
                    benchFund.ticker,
                  ),
                ),
                DashboardItem(
                  id: 'bt_income_table',
                  title: 'Annual Income Breakdown',
                  defaultFullWidth: true,
                  defaultRows: 8,
                  canAutoFit: true,
                  child: _buildIncomeTableCard(
                    result.incomeRows,
                    benchFund.ticker,
                  ),
                ),
              ],
              if (_styleAnalysis && styleReg != null)
                DashboardItem(
                  id: 'bt_style_card',
                  title: 'Style Analysis (FF3)',
                  defaultSpan: 6,
                  defaultRows: 9,
                  preferredAspectRatio: 1.6,
                  child: _buildStyleAnalysisCard(styleReg),
                ),
              if (_factorRegression && fullFactorReg != null)
                DashboardItem(
                  id: 'bt_factor_table',
                  title: 'Portfolio Factor Regression (FF6)',
                  defaultSpan: 6,
                  defaultRows: 8,
                  canAutoFit: true,
                  child: _buildFactorRegressionCard(fullFactorReg),
                ),
              if ((_styleAnalysis || _factorRegression) && factorNote != null)
                DashboardItem(
                  id: 'bt_factor_note',
                  title: 'Factor Note',
                  defaultFullWidth: true,
                  defaultRows: 3,
                  canAutoFit: true,
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Text(
                        factorNote,
                        style: TextStyle(
                          color: AppColors.warning,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                ),
              if (_regimeMode != RegimeMode.none && result.regimeRows.isNotEmpty)
                DashboardItem(
                  id: 'bt_regime_table',
                  title: 'Regime Performance',
                  defaultSpan: 6,
                  defaultRows: 7,
                  canAutoFit: true,
                  child: _buildRegimeTable(result.regimeRows, benchFund.ticker),
                ),
              if (result.crisisRows.isNotEmpty)
                DashboardItem(
                  id: 'bt_crisis_table',
                  title: 'Historical Crisis Replay',
                  defaultSpan: 6,
                  defaultRows: 7,
                  canAutoFit: true,
                  child: _buildCrisisReplayTable(
                    result.crisisRows,
                    benchFund.ticker,
                  ),
                ),
              if (result.monteCarlo.length >= 2)
                DashboardItem(
                  id: 'bt_mc_card',
                  title: '10-Year Forward Monte Carlo',
                  defaultFullWidth: true,
                  defaultRows: 10,
                  preferredAspectRatio: 2.5,
                  child: _buildMonteCarloCard(result.monteCarlo),
                ),
              if (result.portfolioMonthlySeries.length >= 2)
                DashboardItem(
                  id: 'bt_fx_decomp',
                  title: 'Multi-Currency & FX-Hedged Decomposition',
                  defaultFullWidth: true,
                  defaultRows: 9,
                  canAutoFit: true,
                  child: FxDecompositionCard(
                    assetReturns: [
                      for (final pt in result.portfolioMonthlySeries)
                        (date: pt.date, ret: pt.ret),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  List<String> _computeAvailableYears(
    List<FactorFund> activeHoldings,
    FactorFund benchFund,
  ) {
    if (activeHoldings.isEmpty) return const [];
    final benchDates = {for (final r in benchFund.returns) r.date};
    final maps = [
      for (final h in activeHoldings) {for (final r in h.returns) r.date},
    ];
    final common = maps.first
        .where(
          (d) => benchDates.contains(d) && maps.every((m) => m.contains(d)),
        )
        .toList();
    final yrs = {
      for (final d in common)
        if (d.length >= 4) d.substring(0, 4),
    }.toList()..sort();
    return yrs;
  }

  void _rebuild(VoidCallback fn) => setState(fn);
}
