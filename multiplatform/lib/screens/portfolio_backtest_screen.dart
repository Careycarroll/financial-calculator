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
import '../widgets/portfolio_saver_dialog.dart';
import '../widgets/quick_log_hypothesis_dialog.dart';
import '../widgets/studio_templates.dart';
import '../widgets/synthetic_benchmark_dialog.dart';
import '../widgets/template_charts.dart';
import '../models/tool_io_envelope.dart';
import '../widgets/ticker_import_dialog.dart';
import '../widgets/tool_json_io_dialog.dart';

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
                style: const TextStyle(color: AppColors.negative),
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
                        style: const TextStyle(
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

  Widget _buildSidebar(
    List<FactorFund> allFunds,
    FactorFund benchFund,
    List<FactorFund> activeHoldings,
    Map<String, double> weightsMap,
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
              'Portfolio Model Configuration',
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
                  child: _SidebarTabButton(
                    label: 'Settings',
                    selected: _sidebarTab == 0,
                    onTap: () => setState(() => _sidebarTab = 0),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _SidebarTabButton(
                    label: 'Portfolio Assets',
                    selected: _sidebarTab == 1,
                    onTap: () => setState(() => _sidebarTab = 1),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (_sidebarTab == 0)
              _buildSettingsTab(
                activeHoldings,
                availableYears,
                effectiveStartYear,
                effectiveEndYear,
              )
            else ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Benchmark',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                    onPressed: () async {
                      final pickedId = await showSyntheticBenchmarkDialog(
                        context: context,
                        availableTickers: [
                          for (final f in allFunds)
                            if (!f.ticker.startsWith('SYNTH_') &&
                                f.ticker != 'MKT')
                              f.ticker,
                        ],
                      );
                      if (pickedId != null && mounted) {
                        _ws.setBenchmarkTicker(pickedId);
                      }
                    },
                    icon: const Icon(Icons.tune, size: 13),
                    label: const Text(
                      'Synthetic...',
                      style: TextStyle(fontSize: 11),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: allFunds.any((f) => f.ticker == benchFund.ticker)
                    ? benchFund.ticker
                    : allFunds.first.ticker,
                dropdownColor: AppColors.surfaceElevated,
                items: allFunds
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
                onChanged: (val) {
                  if (val != null) _ws.setBenchmarkTicker(val);
                },
              ),
              const SizedBox(height: 14),
              WeightAllocationEditor(
                items: [
                  for (final h in activeHoldings)
                    WeightAllocationItem(
                      ticker: h.ticker,
                      name: h.name,
                      weightPct: weightsMap[h.ticker] ?? 0.0,
                    ),
                ],
                onWeightChanged: (ticker, val) {
                  final next = Map<String, double>.from(weightsMap)
                    ..[ticker] = val;
                  _ws.setActiveTickers(_ws.activeTickers, weightsPct: next);
                },
                onNormalize: () {
                  final total = weightsMap.values.fold<double>(
                    0.0,
                    (a, b) => a + b,
                  );
                  if (total <= 0) return;
                  final next = {
                    for (final e in weightsMap.entries)
                      e.key: (e.value / total) * 100.0,
                  };
                  _ws.setActiveTickers(_ws.activeTickers, weightsPct: next);
                },
              ),
              const SizedBox(height: 12),
              TickerUniverseBar(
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
                onRemoveTicker: _ws.activeTickers.length > 1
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
          ],
        ),
      ),
    );
  }

  Widget _buildSettingsTab(
    List<FactorFund> activeHoldings,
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
        _settingDropdown<TimePeriodMode>(
          label: 'Time Period',
          infoText: 'Choose Year-to-Year for full calendar years or Month-to-Month to slice exact start/end months.',
          value: _timePeriod,
          items: TimePeriodMode.values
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
          if (_timePeriod == TimePeriodMode.monthToMonth)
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
          if (_timePeriod == TimePeriodMode.monthToMonth)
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
          label: 'Include YTD',
          infoText: 'When No, excludes an incomplete current year so all performance metrics reflect full calendar years only.',
          value: _includeYtd,
          onChanged: (v) => setState(() => _includeYtd = v),
        ),
        Row(
          children: [
            const Flexible(
              child: Text(
                'Initial Amount (\$)',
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
              title: 'Initial Amount',
              message: 'Starting capital invested on day one. Scales dollar balances and cashflow impact.',
              size: 13,
            ),
          ],
        ),
        const SizedBox(height: 4),
        TextField(
          controller: _initialAmtCtrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            isDense: true,
            prefixText: '\$ ',
            suffixText: '.00',
            contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          ),
          onChanged: (raw) {
            final parsed = double.tryParse(raw.replaceAll(',', '').trim());
            if (parsed != null && parsed > 0) {
              setState(() => _initialBalance = parsed);
            }
          },
        ),
        const SizedBox(height: 10),
        _settingDropdown<CashflowMode>(
          label: 'Cashflows',
          infoText: 'Add fixed monthly contributions or model fixed-dollar / fixed-percentage withdrawals. Impacts final balance and sequence risk.',
          value: _cashflowMode,
          items: CashflowMode.values
              .map((m) => DropdownMenuItem(value: m, child: Text(m.label)))
              .toList(),
          onChanged: (v) {
            if (v != null) setState(() => _cashflowMode = v);
          },
        ),
        if (_cashflowMode == CashflowMode.contributeFixed ||
            _cashflowMode == CashflowMode.withdrawFixed)
          ParameterSliderGroup(
            title: _cashflowMode == CashflowMode.contributeFixed
                ? 'Monthly Contribution'
                : 'Monthly Withdrawal',
            items: [
              ParameterSliderItem(
                id: 'cfAmt',
                label: 'Amount',
                value: _cashflowAmount,
                min: 0,
                max: 5000,
                divisions: 100,
                formatValue: (v) => '\$${v.toStringAsFixed(0)}/mo',
              ),
            ],
            onChanged: (_, val) => setState(() => _cashflowAmount = val),
          ),
        if (_cashflowMode == CashflowMode.withdrawPercent)
          ParameterSliderGroup(
            title: 'Annual Withdrawal Rate',
            items: [
              ParameterSliderItem(
                id: 'cfPct',
                label: 'Annual %',
                value: _cashflowPercent,
                min: 0.5,
                max: 12.0,
                divisions: 23,
                formatValue: (v) => '${v.toStringAsFixed(1)}%/yr',
              ),
            ],
            onChanged: (_, val) => setState(() => _cashflowPercent = val),
          ),
        _settingDropdown<RebalanceFrequency>(
          label: 'Rebalancing',
          infoText: 'Controls how often drifted weights reset to target. Monthly/Bands (±5%) tighten risk control; Buy & Hold lets winners run.',
          value: _rebalance,
          items: RebalanceFrequency.values
              .map((r) => DropdownMenuItem(value: r, child: Text(r.label)))
              .toList(),
          onChanged: (v) {
            if (v != null) setState(() => _rebalance = v);
          },
        ),
        _settingDropdown<LeverageType>(
          label: 'Leverage Type',
          infoText: 'Apply Fixed Leverage Ratio (e.g. 1.5x) or Fixed Debt Amount minus monthly borrowing cost. Amplifies both returns and drawdowns.',
          value: _leverageType,
          items: LeverageType.values
              .map((l) => DropdownMenuItem(value: l, child: Text(l.label)))
              .toList(),
          onChanged: (v) {
            if (v != null) setState(() => _leverageType = v);
          },
        ),
        if (_leverageType == LeverageType.fixedRatio)
          ParameterSliderGroup(
            title: 'Leverage Parameters',
            items: [
              ParameterSliderItem(
                id: 'levRatio',
                label: 'Leverage Ratio',
                value: _leverageRatio,
                min: 1.0,
                max: 3.0,
                divisions: 20,
                formatValue: (v) => '${v.toStringAsFixed(2)}x',
              ),
              ParameterSliderItem(
                id: 'borrowRate',
                label: 'Borrow Cost (Annual)',
                value: _borrowRatePct,
                min: 0.0,
                max: 12.0,
                divisions: 24,
                formatValue: (v) => '${v.toStringAsFixed(1)}%',
              ),
            ],
            onChanged: (id, val) => setState(() {
              if (id == 'levRatio') _leverageRatio = val;
              if (id == 'borrowRate') _borrowRatePct = val;
            }),
          ),
        if (_leverageType == LeverageType.fixedDebt)
          ParameterSliderGroup(
            title: 'Debt Parameters',
            items: [
              ParameterSliderItem(
                id: 'debtAmt',
                label: 'Fixed Debt (\$)',
                value: _fixedDebtAmount,
                min: 1000,
                max: 100000,
                divisions: 99,
                formatValue: (v) => '\$${(v / 1000).toStringAsFixed(0)}k',
              ),
              ParameterSliderItem(
                id: 'borrowRate',
                label: 'Borrow Cost (Annual)',
                value: _borrowRatePct,
                min: 0.0,
                max: 12.0,
                divisions: 24,
                formatValue: (v) => '${v.toStringAsFixed(1)}%',
              ),
            ],
            onChanged: (id, val) => setState(() {
              if (id == 'debtAmt') _fixedDebtAmount = val;
              if (id == 'borrowRate') _borrowRatePct = val;
            }),
          ),
        _yesNoDropdown(
          label: 'Reinvest Dividends',
          infoText: 'Yes compounds total returns; No pays out estimated yield as cash instead of reinvesting into portfolio value.',
          value: _reinvestDividends,
          onChanged: (v) => setState(() => _reinvestDividends = v),
        ),
        if (!_reinvestDividends || _displayIncome)
          ParameterSliderGroup(
            title: 'Estimated Annual Yield',
            items: [
              ParameterSliderItem(
                id: 'yield',
                label: 'Yield (Annual %)',
                value: _estimatedYieldPct,
                min: 0.5,
                max: 8.0,
                divisions: 15,
                formatValue: (v) => '${v.toStringAsFixed(1)}%',
              ),
            ],
            onChanged: (_, val) => setState(() => _estimatedYieldPct = val),
          ),
        _yesNoDropdown(
          label: 'Display Income',
          infoText: 'Shows an annual estimated dividend/income table alongside ending portfolio value.',
          value: _displayIncome,
          onChanged: (v) => setState(() => _displayIncome = v),
        ),
        _yesNoDropdown(
          label: 'Style Analysis',
          infoText: 'Runs Fama-French 3-Factor attribution on your backtested portfolio to reveal Market, Size, and Value tilts.',
          value: _styleAnalysis,
          onChanged: (v) => setState(() => _styleAnalysis = v),
        ),
        _yesNoDropdown(
          label: 'Factor Regression',
          infoText: 'Displays the full 5-Factor OLS regression table (betas, t-stats, p-values, and annualized alpha) for your portfolio.',
          value: _factorRegression,
          onChanged: (v) => setState(() => _factorRegression = v),
        ),
        _settingDropdown<RegimeMode>(
          label: 'Show Regime Performance',
          infoText: 'Splits history into High/Low Volatility or Bull/Bear markets to show where your portfolio earns its excess return.',
          value: _regimeMode,
          items: RegimeMode.values
              .map((m) => DropdownMenuItem(value: m, child: Text(m.label)))
              .toList(),
          onChanged: (v) {
            if (v != null) setState(() => _regimeMode = v);
          },
        ),
        ParameterSliderGroup(
          title: 'Implementation Friction',
          items: [
            ParameterSliderItem(
              id: 'expRatio',
              label: 'Expense Ratio (Annual %)',
              value: _expenseRatioPct,
              min: 0.0,
              max: 2.0,
              divisions: 40,
              formatValue: (v) => '${v.toStringAsFixed(2)}%',
            ),
            ParameterSliderItem(
              id: 'txBps',
              label: 'Rebalance Cost (bps)',
              value: _rebalanceCostBps,
              min: 0.0,
              max: 50.0,
              divisions: 50,
              formatValue: (v) => '${v.toStringAsFixed(0)} bps',
            ),
          ],
          onChanged: (id, val) => setState(() {
            if (id == 'expRatio') _expenseRatioPct = val;
            if (id == 'txBps') _rebalanceCostBps = val;
          }),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(
            'Rebalance Cost is the flat round-trip fallback; per-ticker overrides set one-way half-spread bps per leg.',
            style: const TextStyle(
              fontSize: 10.5,
              color: AppColors.textMuted,
            ),
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text(
            'Use Per-Ticker Half-Spreads',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
          value: _usePerTickerSpreads,
          onChanged: (v) => setState(() => _usePerTickerSpreads = v),
        ),
        if (_usePerTickerSpreads)
          _buildPerTickerSpreadOverrides(activeHoldings),
      ],
    );
  }

  Map<String, double>? _effectivePerTickerHalfSpreadBps(
    List<FactorFund> activeHoldings,
  ) {
    if (!_usePerTickerSpreads || activeHoldings.isEmpty) return null;
    final out = <String, double>{};
    for (final h in activeHoldings) {
      final tier = _tickerTiers[h.ticker] ??
          HypothesisContextService.defaultTierFor(h.ticker);
      out[h.ticker] = tier == LiquidityTier.custom
          ? (_customHalfSpreadBps[h.ticker] ?? 0.5 * _rebalanceCostBps)
          : tier.defaultHalfSpreadBps;
    }
    return out;
  }

  Widget _buildPerTickerSpreadOverrides(List<FactorFund> activeHoldings) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        children: [
          for (final h in activeHoldings)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  SizedBox(
                    width: 48,
                    child: Text(
                      h.ticker,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: DropdownButton<LiquidityTier>(
                      isExpanded: true,
                      isDense: true,
                      value: _tickerTiers[h.ticker] ??
                          HypothesisContextService.defaultTierFor(h.ticker),
                      items: [
                        for (final t in LiquidityTier.values)
                          DropdownMenuItem(
                            value: t,
                            child: Text(
                              t == LiquidityTier.custom
                                  ? 'Custom bps'
                                  : '${t.label} (${t.defaultHalfSpreadBps.toStringAsFixed(0)} bps)',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 11),
                            ),
                          ),
                      ],
                      onChanged: (tier) {
                        if (tier == null) return;
                        setState(() {
                          _tickerTiers[h.ticker] = tier;
                          if (tier == LiquidityTier.custom) {
                            _customHalfSpreadBps.putIfAbsent(
                              h.ticker,
                              () => 0.5 * _rebalanceCostBps,
                            );
                            _spreadImportGen++;
                          }
                        });
                      },
                    ),
                  ),
                  if ((_tickerTiers[h.ticker] ??
                          HypothesisContextService.defaultTierFor(h.ticker)) ==
                      LiquidityTier.custom) ...[
                    const SizedBox(width: 6),
                    SizedBox(
                      width: 62,
                      child: TextFormField(
                        key: ValueKey('spread_${h.ticker}_$_spreadImportGen'),
                        initialValue: (_customHalfSpreadBps[h.ticker] ??
                                0.5 * _rebalanceCostBps)
                            .toStringAsFixed(1),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'bps',
                          isDense: true,
                        ),
                        style: const TextStyle(fontSize: 11),
                        onChanged: (raw) {
                          final val = double.tryParse(raw.trim());
                          if (val != null && val.isFinite && val >= 0) {
                            setState(() {
                              _customHalfSpreadBps[h.ticker] =
                                  val.clamp(0.0, 200.0).toDouble();
                            });
                          }
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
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

  Widget _buildHighlightsBluf(PortfolioBacktestResult res, String benchTicker) {
    final p = res.portfolioStats;
    final b = res.benchmarkStats;
    final cagrDelta = (p.cagr - b.cagr) * 100.0;
    final ddDelta = (p.maxDrawdown - b.maxDrawdown) * 100.0;
    final volDelta = (p.annualVolatility - b.annualVolatility) * 100.0;
    final sharpeDelta = p.sharpeRatio - b.sharpeRatio;
    final outperformed = p.cagr >= b.cagr;
    final lowerRisk = p.annualVolatility <= b.annualVolatility;
    final shallowerDd = p.maxDrawdown >= b.maxDrawdown;

    final startDate = res.trajectory.first.date;
    final endDate = res.trajectory.last.date;

    Widget insightRow({
      required IconData icon,
      required Color color,
      required String label,
      required String value,
      required String delta,
    }) {
      return Padding(
        padding: const EdgeInsets.only(top: 9),
        child: Row(
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 10),
            SizedBox(
              width: 100,
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 14,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
            Expanded(
              child: Text(
                value,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            Text(
              delta,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          outperformed
                              ? Icons.check_circle
                              : Icons.warning_amber_rounded,
                          size: 22,
                          color: outperformed
                              ? AppColors.positive
                              : AppColors.warning,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          outperformed
                              ? 'Outperformed $benchTicker by +${cagrDelta.toStringAsFixed(2)}%/yr'
                              : 'Trailed $benchTicker by ${cagrDelta.toStringAsFixed(2)}%/yr',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: outperformed
                                ? AppColors.positive
                                : AppColors.negative,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      '$startDate → $endDate (${res.months}M)',
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
                const Divider(color: AppColors.border, height: 22),
                insightRow(
                  icon: Icons.trending_up,
                  color: outperformed ? AppColors.positive : AppColors.negative,
                  label: 'Growth',
                  value:
                      '\$${(p.finalBalance / 1000).toStringAsFixed(1)}k vs. \$${(b.finalBalance / 1000).toStringAsFixed(1)}k',
                  delta:
                      '${p.finalBalance >= b.finalBalance ? '+' : ''}\$${((p.finalBalance - b.finalBalance) / 1000).toStringAsFixed(1)}k',
                ),
                insightRow(
                  icon: Icons.show_chart,
                  color: lowerRisk ? AppColors.positive : AppColors.warning,
                  label: 'Volatility',
                  value:
                      '${(p.annualVolatility * 100).toStringAsFixed(2)}% vs. ${(b.annualVolatility * 100).toStringAsFixed(2)}%',
                  delta:
                      '${volDelta >= 0 ? '+' : ''}${volDelta.toStringAsFixed(2)}%',
                ),
                insightRow(
                  icon: Icons.shield_outlined,
                  color: shallowerDd ? AppColors.positive : AppColors.negative,
                  label: 'Drawdown',
                  value:
                      '${(p.maxDrawdown * 100).toStringAsFixed(1)}% vs. ${(b.maxDrawdown * 100).toStringAsFixed(1)}%',
                  delta:
                      '${ddDelta >= 0 ? '+' : ''}${ddDelta.toStringAsFixed(1)}% ${shallowerDd ? 'shallower' : 'deeper'}',
                ),
                insightRow(
                  icon: Icons.speed,
                  color: sharpeDelta >= 0
                      ? AppColors.positive
                      : AppColors.negative,
                  label: 'Sharpe',
                  value:
                      '${p.sharpeRatio.toStringAsFixed(2)} vs. ${b.sharpeRatio.toStringAsFixed(2)}',
                  delta:
                      '${sharpeDelta >= 0 ? '+' : ''}${sharpeDelta.toStringAsFixed(2)}',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        ScorecardGrid(
          metrics: [
            ScorecardMetric(
              title: 'Final Portfolio Balance',
              value: '\$${(p.finalBalance / 1000).toStringAsFixed(1)}k',
              subtitle:
                  '$benchTicker: \$${(b.finalBalance / 1000).toStringAsFixed(1)}k',
              valueColor: AppColors.accent,
            ),
            ScorecardMetric(
              title: 'Portfolio CAGR',
              value: '${(p.cagr * 100).toStringAsFixed(2)}%',
              subtitle: '$benchTicker: ${(b.cagr * 100).toStringAsFixed(2)}%',
              valueColor: outperformed ? AppColors.positive : AppColors.warning,
              traceBuilder: () => FormulaCatalog.fromCatalog(
                metric: 'cagr',
                value: '${(p.cagr * 100).toStringAsFixed(2)}%',
                terms: {
                  'V_start': '\$${p.initialBalance.toStringAsFixed(0)}',
                  'V_end': '\$${p.finalBalance.toStringAsFixed(0)}',
                  'years': (res.months / 12.0).toStringAsFixed(2),
                },
              )!,
            ),
            ScorecardMetric(
              title: 'Sharpe / Sortino',
              value: p.sharpeRatio.toStringAsFixed(2),
              subtitle: 'Sortino: ${p.sortinoRatio.toStringAsFixed(2)}',
              traceBuilder: () => FormulaCatalog.fromCatalog(
                metric: 'sharpe',
                value: p.sharpeRatio.toStringAsFixed(2),
                terms: {
                  'R_p': '${(p.cagr * 100).toStringAsFixed(2)}%',
                  'sigma_p': '${(p.annualVolatility * 100).toStringAsFixed(2)}%',
                  'Sortino': p.sortinoRatio.toStringAsFixed(2),
                },
              )!,
            ),
            ScorecardMetric(
              title: 'Max Drawdown',
              value: '${(p.maxDrawdown * 100).toStringAsFixed(1)}%',
              subtitle:
                  '$benchTicker: ${(b.maxDrawdown * 100).toStringAsFixed(1)}%',
              valueColor: AppColors.negative,
              traceBuilder: () => FormulaCatalog.fromCatalog(
                metric: 'maxDrawdown',
                value: '${(p.maxDrawdown * 100).toStringAsFixed(1)}%',
                terms: {
                  'VaR_95_mo': '${(p.var95Monthly * 100).toStringAsFixed(2)}%',
                  'CVaR_95_mo': '${(p.cvar95Monthly * 100).toStringAsFixed(2)}%',
                },
              )!,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSummaryTable(PortfolioBacktestResult res, String benchTicker) {
    final p = res.portfolioStats;
    final b = res.benchmarkStats;
    String pct(double v) => '${(v * 100).toStringAsFixed(2)}%';
    String money(double v) => '\$${v.toStringAsFixed(0)}';

    final rows = [
      (
        'Initial Balance',
        money(p.initialBalance),
        money(b.initialBalance),
        AppColors.textPrimary,
      ),
      (
        'Total Contributed',
        money(p.totalContributed),
        money(b.totalContributed),
        AppColors.textPrimary,
      ),
      (
        'Final Balance',
        money(p.finalBalance),
        money(b.finalBalance),
        benchmarkCompareColor(p.finalBalance, b.finalBalance),
      ),
      ('CAGR', pct(p.cagr), pct(b.cagr), benchmarkCompareColor(p.cagr, b.cagr)),
      (
        'Volatility (Stdev)',
        pct(p.annualVolatility),
        pct(b.annualVolatility),
        benchmarkCompareColor(
          p.annualVolatility,
          b.annualVolatility,
          higherIsBetter: false,
        ),
      ),
      (
        'Best Year',
        '${p.bestYear.year}: ${pct(p.bestYear.ret)}',
        '${b.bestYear.year}: ${pct(b.bestYear.ret)}',
        benchmarkCompareColor(p.bestYear.ret, b.bestYear.ret),
      ),
      (
        'Worst Year',
        '${p.worstYear.year}: ${pct(p.worstYear.ret)}',
        '${b.worstYear.year}: ${pct(b.worstYear.ret)}',
        benchmarkCompareColor(p.worstYear.ret, b.worstYear.ret),
      ),
      (
        'Max Drawdown',
        pct(p.maxDrawdown),
        pct(b.maxDrawdown),
        benchmarkCompareColor(p.maxDrawdown, b.maxDrawdown),
      ),
      (
        'Sharpe Ratio',
        p.sharpeRatio.toStringAsFixed(2),
        b.sharpeRatio.toStringAsFixed(2),
        benchmarkCompareColor(p.sharpeRatio, b.sharpeRatio),
      ),
      (
        'Sortino Ratio',
        p.sortinoRatio.toStringAsFixed(2),
        b.sortinoRatio.toStringAsFixed(2),
        benchmarkCompareColor(p.sortinoRatio, b.sortinoRatio),
      ),
    ];

    return AnalyticsTableCard(
      title: 'Portfolio Performance Summary (${res.months}M)',
      columns: [
        const DataColumn(label: Text('Metric')),
        const DataColumn(label: Text('Portfolio'), numeric: true),
        DataColumn(label: Text(benchTicker), numeric: true),
      ],
      rows: rows
          .map(
            (r) => DataRow(
              cells: [
                DataCell(
                  Text(
                    r.$1,
                    style: const TextStyle(fontWeight: FontWeight.w500),
                  ),
                ),
                DataCell(
                  Text(
                    r.$2,
                    style: TextStyle(fontWeight: FontWeight.w600, color: r.$4),
                  ),
                ),
                DataCell(
                  Text(
                    r.$3,
                    style: const TextStyle(color: AppColors.textSecondary),
                  ),
                ),
              ],
            ),
          )
          .toList(),
    );
  }

  Widget _buildTrailingTable(
    List<BacktestTrailingRow> rows,
    String benchTicker,
  ) {
    String pct(double v) => '${(v * 100).toStringAsFixed(2)}%';
    return AnalyticsTableCard(
      title: 'Trailing Returns vs. $benchTicker',
      columns: [
        const DataColumn(label: Text('Period')),
        const DataColumn(label: Text('Portfolio'), numeric: true),
        DataColumn(label: Text(benchTicker), numeric: true),
        const DataColumn(label: Text('Excess'), numeric: true),
      ],
      rows: rows.map((r) {
        return DataRow(
          cells: [
            DataCell(
              Text(
                r.label,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            DataCell(
              Text(
                pct(r.portfolioCagr),
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: benchmarkCompareColor(
                    r.portfolioCagr,
                    r.benchmarkCagr,
                  ),
                ),
              ),
            ),
            DataCell(Text(pct(r.benchmarkCagr))),
            DataCell(
              Text(
                '${r.excess >= 0 ? '+' : ''}${pct(r.excess)}',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: r.excess >= 0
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

  Widget _buildHoldingsContributionTable(List<HoldingContributionRow> rows) {
    String pct(double v) => '${(v * 100).toStringAsFixed(2)}%';
    return AnalyticsTableCard(
      title: 'Portfolio Holdings Return & Risk Contribution',
      columns: const [
        DataColumn(label: Text('Ticker')),
        DataColumn(label: Text('Weight'), numeric: true),
        DataColumn(label: Text('CAGR'), numeric: true),
        DataColumn(label: Text('Volatility'), numeric: true),
        DataColumn(label: Text('Return Contrib'), numeric: true),
        DataColumn(label: Text('Risk Contrib'), numeric: true),
      ],
      rows: rows.map((r) {
        return DataRow(
          cells: [
            DataCell(
              Text(
                r.ticker,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            DataCell(Text('${r.weightPct.toStringAsFixed(1)}%')),
            DataCell(Text(pct(r.cagr))),
            DataCell(Text(pct(r.volatility))),
            DataCell(Text('${r.returnContributionPct.toStringAsFixed(1)}%')),
            DataCell(Text('${r.riskContributionPct.toStringAsFixed(1)}%')),
          ],
        );
      }).toList(),
    );
  }

  Widget _buildRiskAndReturnTable(
    PortfolioBacktestResult res,
    String benchTicker,
  ) {
    final pRets = [for (final t in res.trajectory) t.portfolioReturn];
    final bRets = [for (final t in res.trajectory) t.benchmarkReturn];
    final pairs = [
      for (final t in res.trajectory)
        AlignedReturnPair(
          date: t.date,
          rFund: t.portfolioReturn,
          rBench: t.benchmarkReturn,
        ),
    ];

    final pTail = computeTailRiskMetrics(
      pRets,
      annualRf: _ws.riskFreeRateAnnual,
    );
    final bTail = computeTailRiskMetrics(
      bRets,
      annualRf: _ws.riskFreeRateAnnual,
    );
    final capm = runCapmRegression(pairs, annualRf: _ws.riskFreeRateAnnual);
    final capture = computeDualBetaAndCapture(pairs);

    String pct(double v) => '${(v * 100).toStringAsFixed(2)}%';
    String num2(double v) => v.toStringAsFixed(2);

    final rows = [
      (
        'Arithmetic Mean (Annualized)',
        pct(pTail.arithmeticMeanAnnual),
        pct(bTail.arithmeticMeanAnnual),
        benchmarkCompareColor(
          pTail.arithmeticMeanAnnual,
          bTail.arithmeticMeanAnnual,
        ),
      ),
      (
        'Geometric Mean (CAGR)',
        pct(pTail.geometricMeanAnnual),
        pct(bTail.geometricMeanAnnual),
        benchmarkCompareColor(
          pTail.geometricMeanAnnual,
          bTail.geometricMeanAnnual,
        ),
      ),
      (
        'Downside Deviation (Annualized)',
        pct(pTail.downsideDeviationAnnual),
        pct(bTail.downsideDeviationAnnual),
        benchmarkCompareColor(
          pTail.downsideDeviationAnnual,
          bTail.downsideDeviationAnnual,
          higherIsBetter: false,
        ),
      ),
      (
        'Skewness',
        num2(pTail.skewness),
        num2(bTail.skewness),
        AppColors.textPrimary,
      ),
      (
        'Excess Kurtosis',
        num2(pTail.excessKurtosis),
        num2(bTail.excessKurtosis),
        AppColors.textPrimary,
      ),
      (
        'Historical VaR (5% Monthly)',
        pct(pTail.historicalVar95Monthly),
        pct(bTail.historicalVar95Monthly),
        benchmarkCompareColor(
          pTail.historicalVar95Monthly,
          bTail.historicalVar95Monthly,
        ),
      ),
      (
        'Conditional VaR / CVaR (5% Monthly)',
        pct(pTail.cvar95Monthly),
        pct(bTail.cvar95Monthly),
        benchmarkCompareColor(pTail.cvar95Monthly, bTail.cvar95Monthly),
      ),
      (
        'Beta (vs. $benchTicker)',
        num2(capm.beta),
        '1.00',
        AppColors.textPrimary,
      ),
      (
        'CAPM Alpha (Annualized)',
        pct(capm.annualizedAlpha),
        '0.00%',
        benchmarkCompareColor(capm.annualizedAlpha, 0.0),
      ),
      ('R²', pct(capm.rSquared), '100.00%', AppColors.textPrimary),
      (
        'Upside Capture',
        '${capture.upCapture.toStringAsFixed(1)}%',
        '100.0%',
        benchmarkCompareColor(capture.upCapture, 100.0),
      ),
      (
        'Downside Capture',
        '${capture.downCapture.toStringAsFixed(1)}%',
        '100.0%',
        benchmarkCompareColor(
          capture.downCapture,
          100.0,
          higherIsBetter: false,
        ),
      ),
      (
        'Positive Months',
        '${pTail.positiveMonthsPct.toStringAsFixed(1)}%',
        '${bTail.positiveMonthsPct.toStringAsFixed(1)}%',
        benchmarkCompareColor(pTail.positiveMonthsPct, bTail.positiveMonthsPct),
      ),
      (
        'Calmar Ratio (CAGR / |MaxDD|)',
        num2(res.portfolioStats.calmarRatio),
        num2(res.benchmarkStats.calmarRatio),
        benchmarkCompareColor(
          res.portfolioStats.calmarRatio,
          res.benchmarkStats.calmarRatio,
        ),
      ),
    ];

    return AnalyticsTableCard(
      title: 'Risk & Return Metrics (Portfolio vs. $benchTicker)',
      columns: [
        const DataColumn(label: Text('Metric')),
        const DataColumn(label: Text('Portfolio'), numeric: true),
        DataColumn(label: Text(benchTicker), numeric: true),
      ],
      rows: rows
          .map(
            (r) => DataRow(
              cells: [
                DataCell(
                  Text(
                    r.$1,
                    style: const TextStyle(fontWeight: FontWeight.w500),
                  ),
                ),
                DataCell(
                  Text(
                    r.$2,
                    style: TextStyle(fontWeight: FontWeight.w600, color: r.$4),
                  ),
                ),
                DataCell(
                  Text(
                    r.$3,
                    style: const TextStyle(color: AppColors.textSecondary),
                  ),
                ),
              ],
            ),
          )
          .toList(),
    );
  }

  Widget _buildMonthlyHeatmapTable(
    List<BacktestPoint> trajectory,
    List<BacktestAnnualRow> annuals,
  ) {
    final byYearMonth = <String, Map<int, double>>{};
    for (final pt in trajectory) {
      if (pt.date.length < 7) continue;
      final yr = pt.date.substring(0, 4);
      final mo = int.tryParse(pt.date.substring(5, 7)) ?? 0;
      if (mo >= 1 && mo <= 12) {
        byYearMonth.putIfAbsent(yr, () => {})[mo] = pt.portfolioReturn;
      }
    }
    final annMap = {for (final a in annuals) a.year: a.portfolioReturn};
    final years = byYearMonth.keys.toList()..sort((a, b) => b.compareTo(a));
    const months = [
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

    return AnalyticsTableCard(
      title: 'Monthly Returns Calendar (%)',
      columns: [
        const DataColumn(label: Text('Year')),
        for (final m in months) DataColumn(label: Text(m), numeric: true),
        const DataColumn(label: Text('Annual'), numeric: true),
      ],
      rows: years.map((yr) {
        final mMap = byYearMonth[yr]!;
        final ann = annMap[yr] ?? 0.0;
        return DataRow(
          cells: [
            DataCell(
              Text(yr, style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
            for (int m = 1; m <= 12; m++)
              DataCell(
                mMap.containsKey(m)
                    ? Text(
                        '${(mMap[m]! * 100).toStringAsFixed(1)}%',
                        style: TextStyle(
                          fontSize: 12,
                          color: mMap[m]! >= 0
                              ? AppColors.positive
                              : AppColors.negative,
                        ),
                      )
                    : const Text(
                        '—',
                        style: TextStyle(color: AppColors.textSecondary),
                      ),
              ),
            DataCell(
              Text(
                '${(ann * 100).toStringAsFixed(1)}%',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: ann >= 0 ? AppColors.positive : AppColors.negative,
                ),
              ),
            ),
          ],
        );
      }).toList(),
    );
  }

  Widget _buildIncomeChartCard(List<AnnualIncomeRow> rows, String benchTicker) {
    return ChartCard(
          title:
              'Estimated Annual Income (\$) vs. $benchTicker (${_estimatedYieldPct.toStringAsFixed(1)}% Yield)',
          infoText:
              'Estimated annual cash income generated by the portfolio vs. the benchmark based on your configured yield (${_reinvestDividends ? 'reinvested' : 'paid out'}).',
          child: MultiSeriesLineChart(
            storageId: 'bt_annual_income',
            unitSuffix: '',
            series: [
              OverlayLineSeries(
                label: 'Portfolio Income (\$)',
                color: AppColors.positive,
                dates: [for (final r in rows) r.year],
                values: [for (final r in rows) r.portfolioIncome],
              ),
              OverlayLineSeries(
                label: '$benchTicker Income (\$)',
                color: AppColors.warning,
                dates: [for (final r in rows) r.year],
                values: [for (final r in rows) r.benchmarkIncome],
              ),
            ],
          ),
        );
  }

  Widget _buildIncomeTableCard(List<AnnualIncomeRow> rows, String benchTicker) {
    return AnalyticsTableCard(
          title:
              'Annual Income Breakdown (${_reinvestDividends ? 'Reinvested' : 'Paid Out'})',
          columns: [
            const DataColumn(label: Text('Year')),
            const DataColumn(label: Text('Portfolio Income'), numeric: true),
            DataColumn(label: Text('$benchTicker Income'), numeric: true),
            const DataColumn(label: Text('Ending Value'), numeric: true),
          ],
          rows: rows.reversed
              .map(
                (r) => DataRow(
                  cells: [
                    DataCell(
                      Text(
                        r.year,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    DataCell(
                      Text(
                        '\$${r.portfolioIncome.toStringAsFixed(0)}',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: r.portfolioIncome >= r.benchmarkIncome
                              ? AppColors.positive
                              : AppColors.negative,
                        ),
                      ),
                    ),
                    DataCell(Text('\$${r.benchmarkIncome.toStringAsFixed(0)}')),
                    DataCell(Text('\$${r.endingValue.toStringAsFixed(0)}')),
                  ],
                ),
              )
              .toList(),
        );
  }

  Widget _buildStyleAnalysisCard(RegressionResult reg) {
    return ChartCard(
      title:
          'Style Analysis (FF 3-Factor · R² ${(reg.rSquared * 100).toStringAsFixed(1)}% · α ${(reg.alpha.annualized * 100).toStringAsFixed(2)}%/yr)',
      infoText: 'Decomposes your backtested portfolio into Market (MKT-RF), Size (SMB), and Value (HML) factor exposures.',
      child: FactorLoadingsChart(
        storageId: 'bt_style_loadings',
        loadings: reg.loadings,
      ),
    );
  }

  Widget _buildFactorRegressionCard(RegressionResult reg) {
    return AnalyticsTableCard(
      title:
          'Portfolio Factor Regression (FF 6-Factor · R² ${(reg.rSquared * 100).toStringAsFixed(1)}% · α ${(reg.alpha.annualized * 100).toStringAsFixed(2)}%/yr)',
      infoText: 'Full 6-Factor OLS regression (Market, Size, Value, Profitability, Investment, Momentum) on your backtested portfolio returns.',
      columns: const [
        DataColumn(label: Text('Factor')),
        DataColumn(label: Text('Beta'), numeric: true),
        DataColumn(label: Text('Std Err'), numeric: true),
        DataColumn(label: Text('t-Stat'), numeric: true),
        DataColumn(label: Text('p-Value'), numeric: true),
        DataColumn(label: Text('Sig')),
      ],
      rows: reg.loadings
          .map(
            (l) => DataRow(
              cells: [
                DataCell(
                  Text(
                    l.symbol,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                DataCell(Text(l.beta.toStringAsFixed(3))),
                DataCell(Text(l.stdError.toStringAsFixed(3))),
                DataCell(Text(l.tStat.toStringAsFixed(2))),
                DataCell(Text(l.pVal.toStringAsFixed(4))),
                DataCell(
                  Text(
                    l.stars,
                    style: const TextStyle(
                      color: AppColors.warning,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          )
          .toList(),
    );
  }

  Widget _buildRegimeTable(
    List<RegimePerformanceRow> rows,
    String benchTicker,
  ) {
    return AnalyticsTableCard(
      title: 'Regime Performance (${_regimeMode.label})',
      columns: [
        const DataColumn(label: Text('Regime')),
        const DataColumn(label: Text('Months'), numeric: true),
        const DataColumn(label: Text('Portfolio Ann. Ret'), numeric: true),
        DataColumn(label: Text('$benchTicker Ann. Ret'), numeric: true),
        const DataColumn(label: Text('Excess'), numeric: true),
        const DataColumn(label: Text('Portfolio Vol'), numeric: true),
      ],
      rows: rows
          .map(
            (r) => DataRow(
              cells: [
                DataCell(
                  Text(
                    r.regime,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                DataCell(Text('${r.months}')),
                DataCell(
                  Text(
                    '${(r.portfolioAnnReturn * 100).toStringAsFixed(2)}%',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: r.portfolioAnnReturn >= r.benchmarkAnnReturn
                          ? AppColors.positive
                          : AppColors.negative,
                    ),
                  ),
                ),
                DataCell(
                  Text('${(r.benchmarkAnnReturn * 100).toStringAsFixed(2)}%'),
                ),
                DataCell(
                  Text(
                    '${r.excessReturn >= 0 ? '+' : ''}${(r.excessReturn * 100).toStringAsFixed(2)}%',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: r.excessReturn >= 0
                          ? AppColors.positive
                          : AppColors.negative,
                    ),
                  ),
                ),
                DataCell(
                  Text('${(r.portfolioAnnVol * 100).toStringAsFixed(2)}%'),
                ),
              ],
            ),
          )
          .toList(),
    );
  }

  Widget _buildCrisisReplayTable(
    List<CrisisReplayRow> rows,
    String benchTicker,
  ) {
    return AnalyticsTableCard(
      title: 'Historical Crisis Replay (vs. $benchTicker)',
      columns: [
        const DataColumn(label: Text('Crisis Event')),
        const DataColumn(label: Text('Window')),
        const DataColumn(label: Text('Portfolio Ret'), numeric: true),
        DataColumn(label: Text('$benchTicker Ret'), numeric: true),
        const DataColumn(label: Text('Excess'), numeric: true),
        const DataColumn(label: Text('Max DD'), numeric: true),
      ],
      rows: rows.map((r) {
        return DataRow(
          cells: [
            DataCell(
              Text(r.name, style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
            DataCell(
              Text(
                r.period,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
            DataCell(
              Text(
                '${(r.portfolioReturn * 100).toStringAsFixed(1)}%',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: r.portfolioReturn >= r.benchmarkReturn
                      ? AppColors.positive
                      : AppColors.negative,
                ),
              ),
            ),
            DataCell(Text('${(r.benchmarkReturn * 100).toStringAsFixed(1)}%')),
            DataCell(
              Text(
                '${r.excessReturn >= 0 ? '+' : ''}${(r.excessReturn * 100).toStringAsFixed(1)}%',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: r.excessReturn >= 0
                      ? AppColors.positive
                      : AppColors.negative,
                ),
              ),
            ),
            DataCell(
              Text(
                '${(r.portfolioMaxDd * 100).toStringAsFixed(1)}%',
                style: const TextStyle(color: AppColors.negative),
              ),
            ),
          ],
        );
      }).toList(),
    );
  }

  Widget _buildMonteCarloCard(List<MonteCarloPoint> mc) {
    final yrLabels = [for (final p in mc) 'Yr ${p.year}'];
    return ChartCard(
      title: '10-Year Forward Monte Carlo Projection (\$k)',
      infoText: 'Simulates 200 forward paths by bootstrapping your portfolio\'s historical monthly returns plus active cashflows. P10 represents a 1-in-10 downside outcome; P50 is the median.',
      subtitle:
          '200 bootstrap paths from ending balance · Median (P50): \$${(mc.last.p50 / 1000).toStringAsFixed(1)}k · P10–P90 range: \$${(mc.last.p10 / 1000).toStringAsFixed(1)}k – \$${(mc.last.p90 / 1000).toStringAsFixed(1)}k',
      child: MultiSeriesLineChart(
        storageId: 'bt_mc_projection',
        unitSuffix: 'k',
        series: [
          OverlayLineSeries(
            label: 'P90 (Upside)',
            color: AppColors.positive,
            dates: yrLabels,
            values: [for (final p in mc) p.p90 / 1000.0],
          ),
          OverlayLineSeries(
            label: 'P50 (Median)',
            color: AppColors.accent,
            dates: yrLabels,
            values: [for (final p in mc) p.p50 / 1000.0],
          ),
          OverlayLineSeries(
            label: 'P10 (Downside)',
            color: AppColors.negative,
            dates: yrLabels,
            values: [for (final p in mc) p.p10 / 1000.0],
          ),
        ],
      ),
    );
  }
}

class _SidebarTabButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SidebarTabButton({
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
