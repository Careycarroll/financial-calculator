import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../engine/capm_engine.dart';
import '../engine/factor_engine.dart';
import '../services/factor_dataset_loader.dart';
import '../engine/manager_matching_engine.dart';
import '../engine/portfolio_backtest_engine.dart';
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

enum _ManagerMode { performance, factorMatching }

class ManagerPerformanceScreen extends StatefulWidget {
  const ManagerPerformanceScreen({super.key});

  @override
  State<ManagerPerformanceScreen> createState() =>
      _ManagerPerformanceScreenState();
}

class _ManagerPerformanceScreenState extends State<ManagerPerformanceScreen> {
  FactorDataset? _dataset;
  String? _loadError;
  _ManagerMode _mode = _ManagerMode.performance;
  int _rollingMonths = 36;

  // Target factor betas for Factor Style Matching (FF3: Mkt, SMB, HML)
  double _targetMkt = 1.0;
  double _targetSmb = 0.6;
  double _targetHml = 0.3;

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
      mktProxy,
      ...ds.preloadedFunds,
      ...TickerUniverseStore.instance.importedFunds.where(
        (imp) => !ds.preloadedFunds.any((p) => p.ticker == imp.ticker),
      ),
    ], asOfYm);
    final fundMap = {for (final f in allFunds) f.ticker: f};

    final focusFund = fundMap[_ws.focusTicker] ?? ds.preloadedFunds.first;
    final benchFund = fundMap[_ws.benchmarkTicker] ?? mktProxy;

    final managerRes = analyzeManagerPerformance(
      focusFund,
      benchFund,
      annualRf: _ws.riskFreeRateAnnual,
      rollingMonths: _rollingMonths,
      maxMonths: _ws.dateWindow.months,
    );
    final fundCapm = analyzeFundCapm(
      focusFund,
      benchFund,
      annualRf: _ws.riskFreeRateAnnual,
      maxMonths: _ws.dateWindow.months,
    );
    final benchCapm = analyzeFundCapm(
      benchFund,
      benchFund,
      annualRf: _ws.riskFreeRateAnnual,
      maxMonths: _ws.dateWindow.months,
    );

    // Factor matching across active funds
    final candidateFunds = _ws.activeTickers
        .map((t) => fundMap[t])
        .whereType<FactorFund>()
        .toList();
    MatchExposuresResult? matchRes;
    final candidateNames = <String>[];
    if (candidateFunds.isNotEmpty) {
      final mktLoadings = <double>[];
      final smbLoadings = <double>[];
      final hmlLoadings = <double>[];
      for (final f in candidateFunds) {
        var aligned = alignFundWithFactors(f.returns, effFactorSeries);
        final w = _ws.dateWindow.months;
        if (w != null && aligned.length > w) {
          aligned = aligned.sublist(aligned.length - w);
        }
        if (aligned.length > 6) {
          final reg = runMultivariateRegression(aligned, const [
            'mkt_rf',
            'smb',
            'hml',
          ]);
          candidateNames.add(f.ticker);
          mktLoadings.add(reg.loadings[0].beta);
          smbLoadings.add(reg.loadings[1].beta);
          hmlLoadings.add(reg.loadings[2].beta);
        }
      }
      if (candidateNames.isNotEmpty) {
        matchRes = solveMatchExposures(
          [_targetMkt, _targetSmb, _targetHml],
          [mktLoadings, smbLoadings, hmlLoadings],
        );
      }
    }

    final alignedPairs = alignFundAndBenchmark(
      focusFund.returns,
      benchFund.returns,
      maxMonths: _ws.dateWindow.months,
    );
    final fundTail = computeTailRiskMetrics([
      for (final p in alignedPairs) p.rFund,
    ], annualRf: _ws.riskFreeRateAnnual);
    final benchTail = computeTailRiskMetrics([
      for (final p in alignedPairs) p.rBench,
    ], annualRf: _ws.riskFreeRateAnnual);

    return StudioScaffold(
      captureKey: _pageCaptureKey,
      title: 'Manager Performance & Factor Matching',
      subtitle:
          'Active Manager: ${focusFund.ticker} vs. ${benchFund.ticker} · Window: ${_ws.dateWindow.label}',
      jsonIoButton: ToolJsonIoButton(
          toolId: 'manager_performance',
          buildExportEnvelope: () => ToolIoEnvelope.now(
            tool: 'manager_performance',
            dataSnapshotId: MarketSnapshotService.idForFactorFunds(
              [focusFund, benchFund],
              factorSeries: effFactorSeries,
              asOfDate: asOfYm,
            ),
            asOfDate: asOfYm,
            provenance: buildFundsProvenanceSummary(
              [focusFund, benchFund],
              factorSeries: effFactorSeries,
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
          buildPayload: managerRes.trailing.isEmpty
              ? null
              : () => ExportPayload(
                  baseFileName:
                      'manager_${focusFund.ticker}_vs_${benchFund.ticker}',
                  pngBoundaryKey: _pageCaptureKey,
                  csvHeaders: const [
                    'Period',
                    'Fund_CAGR_%',
                    'Bench_CAGR_%',
                    'Excess_%',
                    'TrackingError_%',
                    'InfoRatio',
                    'Alpha_%',
                    'Beta',
                  ],
                  csvRows: [
                    for (final r in managerRes.trailing)
                      [
                        r.label,
                        (r.fundReturn * 100).toStringAsFixed(2),
                        (r.benchReturn * 100).toStringAsFixed(2),
                        (r.excessReturn * 100).toStringAsFixed(2),
                        (r.trackingError * 100).toStringAsFixed(2),
                        r.informationRatio.toStringAsFixed(2),
                        (r.alpha * 100).toStringAsFixed(2),
                        r.beta.toStringAsFixed(2),
                      ],
                  ],
                  jsonPayload: {
                    'manager': focusFund.ticker,
                    'benchmark': benchFund.ticker,
                    'monthlyWinRate': managerRes.monthlyWinRate,
                    'trailing': [
                      for (final r in managerRes.trailing)
                        {
                          'period': r.label,
                          'fundReturn': r.fundReturn,
                          'benchReturn': r.benchReturn,
                          'excessReturn': r.excessReturn,
                          'trackingError': r.trackingError,
                          'informationRatio': r.informationRatio,
                        },
                    ],
                  },
                ),
        ),
        portfoliosButton: PortfolioPickerButton(
          currentHoldings: () {
            if (_mode == _ManagerMode.factorMatching &&
                matchRes != null &&
                candidateNames.isNotEmpty) {
              return [
                for (int i = 0; i < candidateNames.length; i++)
                  if (matchRes.weights[i] > 0.005)
                    PortfolioHolding(
                      ticker: candidateNames[i],
                      weightPct: matchRes.weights[i] * 100.0,
                    ),
              ];
            }
            final eq = _ws.activeTickers.isEmpty
                ? 100.0
                : 100.0 / _ws.activeTickers.length;
            return _ws.activeTickers
                .map((t) => PortfolioHolding(ticker: t, weightPct: eq))
                .toList();
          },
          currentBenchmark: () => _ws.benchmarkTicker,
          onLoadPortfolio: (pf) async {
            final res = await TickerUniverseStore.instance.resolveTickers([
              ...pf.holdings.map((h) => h.ticker),
              pf.benchmarkTicker,
            ], ds.preloadedFunds);
            if (!mounted) return;
            final loaded = pf.holdings
                .map((h) => h.ticker.toUpperCase())
                .where((t) => res.found.any((f) => f.ticker == t))
                .toList();
            if (loaded.isNotEmpty) {
              _ws.setActiveTickers(loaded, focus: loaded.first);
              _ws.setBenchmarkTicker(pf.benchmarkTicker);
            }
          },
        ),
      sidebar: _buildSidebar(allFunds, benchFund, ds, focusFund),
      sections: [
        Align(
          alignment: Alignment.centerLeft,
          child: SegmentedButton<_ManagerMode>(
            segments: const [
              ButtonSegment(
                value: _ManagerMode.performance,
                label: Text('Manager Perf'),
              ),
              ButtonSegment(
                value: _ManagerMode.factorMatching,
                label: Text('Factor Matching'),
              ),
            ],
            selected: {_mode},
            onSelectionChanged: (s) => setState(() => _mode = s.first),
          ),
        ),
        ...(_mode == _ManagerMode.performance
            ? _buildPerformanceSections(
                focusFund,
                benchFund,
                managerRes,
                fundCapm,
                benchCapm,
                fundTail,
                benchTail,
              )
            : _buildMatchingSections(candidateNames, matchRes)),
      ],
    );
  }

  Widget _buildSidebar(
    List<FactorFund> allFunds,
    FactorFund benchFund,
    FactorDataset ds,
    FactorFund focusFund,
  ) {
    final indexed = TickerUniverseStore.instance.indexedCount;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_mode == _ManagerMode.performance) ...[
              const Text(
                'Benchmark',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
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
              const SizedBox(height: 16),
            ] else ...[
              ParameterSliderGroup(
                title: 'Target FF3 Exposures',
                items: [
                  ParameterSliderItem(
                    id: 'mkt',
                    label: 'Market (MKT-RF)',
                    value: _targetMkt,
                    min: 0.0,
                    max: 1.5,
                    divisions: 30,
                    formatValue: (v) => v.toStringAsFixed(2),
                  ),
                  ParameterSliderItem(
                    id: 'smb',
                    label: 'Size (SMB)',
                    value: _targetSmb,
                    min: -0.5,
                    max: 1.2,
                    divisions: 34,
                    formatValue: (v) => v.toStringAsFixed(2),
                  ),
                  ParameterSliderItem(
                    id: 'hml',
                    label: 'Value (HML)',
                    value: _targetHml,
                    min: -0.5,
                    max: 1.2,
                    divisions: 34,
                    formatValue: (v) => v.toStringAsFixed(2),
                  ),
                ],
                onChanged: (id, val) {
                  setState(() {
                    if (id == 'mkt') _targetMkt = val;
                    if (id == 'smb') _targetSmb = val;
                    if (id == 'hml') _targetHml = val;
                  });
                },
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () {
                    final aligned = alignFundWithFactors(
                      focusFund.returns,
                      trimFactorSeriesAsOf(ds.factorSeries, _ws.asOfYm),
                    );
                    if (aligned.length > 6) {
                      final reg = runMultivariateRegression(aligned, const [
                        'mkt_rf',
                        'smb',
                        'hml',
                      ]);
                      setState(() {
                        _targetMkt = reg.loadings[0].beta.clamp(0.0, 1.5);
                        _targetSmb = reg.loadings[1].beta.clamp(-0.5, 1.2);
                        _targetHml = reg.loadings[2].beta.clamp(-0.5, 1.2);
                      });
                    }
                  },
                  child: Text('Copy from ${focusFund.ticker}'),
                ),
              ),
              const SizedBox(height: 12),
            ],
            TickerUniverseBar(
              label: _mode == _ManagerMode.performance
                  ? 'Select Manager Fund'
                  : 'Candidate Replication Pool',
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

  List<Widget> _buildPerformanceSections(
    FactorFund focusFund,
    FactorFund benchFund,
    ManagerAnalysisResult res,
    FundCapmAnalysis? fundCapm,
    FundCapmAnalysis? benchCapm,
    TailRiskMetrics fundTail,
    TailRiskMetrics benchTail,
  ) {
    if (res.trailing.isEmpty) {
      return const [
        Card(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Insufficient overlapping history between manager and benchmark.',
            ),
          ),
        ),
      ];
    }

    final full = res.trailing.last;
    final excessPct = (full.excessReturn * 100).toStringAsFixed(2);
    return [
      ScorecardGrid(
        metrics: [
          ScorecardMetric(
            title: 'Active Excess Return',
            value: '${full.excessReturn >= 0 ? '+' : ''}$excessPct%',
            subtitle: 'vs. ${benchFund.ticker} (${full.label})',
            valueColor: full.excessReturn >= 0
                ? AppColors.positive
                : AppColors.negative,
          ),
          ScorecardMetric(
            title: 'Tracking Error',
            value: '${(full.trackingError * 100).toStringAsFixed(2)}%',
            subtitle: 'Annualized active σ',
            valueColor: AppColors.accent,
          ),
          ScorecardMetric(
            title: 'Information Ratio',
            value: full.informationRatio.toStringAsFixed(2),
            subtitle: 'Excess Return / Tracking Error',
          ),
          ScorecardMetric(
            title: 'Monthly Win Rate',
            value: '${(res.monthlyWinRate * 100).toStringAsFixed(1)}%',
            subtitle: 'Months beating ${benchFund.ticker}',
          ),
        ],
      ),
      CustomizableDashboardGrid(
        storageKey: 'manager_performance_perf',
        items: [
          if (fundCapm != null && benchCapm != null) ...[
            DashboardItem(
              id: 'mgr_return_stats',
              title: 'Performance Summary',
              defaultSpan: 6,
              defaultRows: 10,
              canAutoFit: true,
              child: _buildReturnStatisticsTable(
                focusFund,
                benchFund,
                res,
                fundCapm,
                benchCapm,
              ),
            ),
            DashboardItem(
              id: 'mgr_risk_return',
              title: 'Risk & Return Metrics',
              defaultSpan: 6,
              defaultRows: 10,
              canAutoFit: true,
              child: _buildRiskAndReturnTable(
                focusFund,
                benchFund,
                fundCapm,
                benchCapm,
                fundTail,
                benchTail,
              ),
            ),
          ],
          DashboardItem(
            id: 'mgr_growth_card',
            title: 'Growth of \$10,000',
            defaultFullWidth: true,
            defaultRows: 10,
            preferredAspectRatio: 2.5,
            child: ChartCard(
              title:
                  '${focusFund.ticker} Growth of \$10,000 vs. ${benchFund.ticker}',
              infoText: 'Compares cumulative wealth of \$10,000 invested in the manager vs. the benchmark. Look for steady outperformance rather than a single lucky spike.',
              child: MultiSeriesLineChart(
                storageId: 'mgr_growth',
                unitSuffix: 'k',
                series: [
                  OverlayLineSeries(
                    label: focusFund.ticker,
                    color: AppColors.accent,
                    dates: [for (final p in res.series) p.date],
                    values: [for (final p in res.series) p.fundWealth / 1000.0],
                  ),
                  OverlayLineSeries(
                    label: benchFund.ticker,
                    color: AppColors.warning,
                    dates: [for (final p in res.series) p.date],
                    values: [
                      for (final p in res.series) p.benchWealth / 1000.0,
                    ],
                  ),
                ],
              ),
            ),
          ),
          DashboardItem(
            id: 'mgr_active_ret_card',
            title: 'Monthly Active Return',
            defaultSpan: 6,
            defaultRows: 9,
            preferredAspectRatio: 2.0,
            child: ChartCard(
              title:
                  '${focusFund.ticker} Monthly Active Return vs. ${benchFund.ticker}',
              infoText: 'Month-by-month active excess return (Fund − Benchmark). Clusters of positive or negative bars reveal regime-dependent skill.',
              child: ResidualsTimeSeriesChart(
                storageId: 'mgr_active_ret',
                dates: [for (final p in res.series) p.date],
                residuals: [for (final p in res.series) p.monthlyExcess],
              ),
            ),
          ),
          DashboardItem(
            id: 'mgr_drawdown_card',
            title: 'Underwater Drawdown (%)',
            defaultSpan: 6,
            defaultRows: 9,
            preferredAspectRatio: 2.0,
            child: ChartCard(
              title:
                  'Underwater Drawdown (%) — ${focusFund.ticker} vs. ${benchFund.ticker}',
              infoText: 'Percentage decline from prior peak. Shallower troughs and faster recoveries indicate stronger downside protection.',
              child: MultiSeriesLineChart(
                storageId: 'mgr_drawdown',
                unitSuffix: '%',
                series: [
                  OverlayLineSeries(
                    label: focusFund.ticker,
                    color: AppColors.negative,
                    dates: [for (final p in res.series) p.date],
                    values: [
                      for (final p in res.series) p.fundDrawdown * 100.0,
                    ],
                  ),
                  OverlayLineSeries(
                    label: benchFund.ticker,
                    color: AppColors.textSecondary,
                    dates: [for (final p in res.series) p.date],
                    values: [
                      for (final p in res.series) p.benchDrawdown * 100.0,
                    ],
                  ),
                ],
              ),
            ),
          ),
          DashboardItem(
            id: 'mgr_rolling_card',
            title: 'Rolling ${_rollingMonths}M Active Excess',
            defaultFullWidth: true,
            defaultRows: 10,
            preferredAspectRatio: 2.5,
            child: ChartCard(
              title:
                  '${focusFund.ticker} Rolling ${_rollingMonths}M Active Excess Return',
              infoText: 'Rolling annualized active return and tracking error. Consistent positive active return with stable tracking error signals repeatable manager skill.',
              trailing: Wrap(
                spacing: 6,
                children: [24, 36, 48, 60].map((w) {
                  return ChoiceChip(
                    label: Text('${w}M'),
                    selected: _rollingMonths == w,
                    onSelected: (_) => setState(() => _rollingMonths = w),
                  );
                }).toList(),
              ),
              child: MultiSeriesLineChart(
                storageId: 'mgr_rolling_excess',
                unitSuffix: '%',
                series: [
                  OverlayLineSeries(
                    label: 'Rolling Excess Return',
                    color: AppColors.accent,
                    dates: [for (final p in res.rolling) p.date],
                    values: [
                      for (final p in res.rolling) p.excessReturn * 100.0,
                    ],
                  ),
                  OverlayLineSeries(
                    label: 'Rolling Tracking Error',
                    color: AppColors.warning,
                    dates: [for (final p in res.rolling) p.date],
                    values: [
                      for (final p in res.rolling) p.trackingError * 100.0,
                    ],
                  ),
                ],
              ),
            ),
          ),
          DashboardItem(
            id: 'mgr_annual_chart',
            title: 'Annual Returns Chart',
            defaultFullWidth: true,
            defaultRows: 10,
            preferredAspectRatio: 2.5,
            child: ChartCard(
              title:
                  'Annual Returns — ${focusFund.ticker} vs. ${benchFund.ticker}',
              child: AnnualComparisonBarChart(
                storageId: 'mgr_annual',
                portfolioLabel: focusFund.ticker,
                benchmarkLabel: benchFund.ticker,
                rows: [
                  for (final r in res.annual)
                    BacktestAnnualRow(
                      year: r.year,
                      portfolioReturn: r.fundReturn,
                      benchmarkReturn: r.benchReturn,
                    ),
                ],
              ),
            ),
          ),
          DashboardItem(
            id: 'mgr_trailing_table',
            title: 'Trailing Performance',
            defaultSpan: 6,
            defaultRows: 7,
            canAutoFit: true,
            child: AnalyticsTableCard(
              title: 'Trailing Performance vs. ${benchFund.ticker}',
              columns: const [
                DataColumn(label: Text('Period')),
                DataColumn(label: Text('Fund CAGR'), numeric: true),
                DataColumn(label: Text('Bench CAGR'), numeric: true),
                DataColumn(label: Text('Excess'), numeric: true),
                DataColumn(label: Text('Track Err'), numeric: true),
                DataColumn(label: Text('Info Ratio'), numeric: true),
              ],
              rows: res.trailing.map((r) {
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
                        '${(r.fundReturn * 100).toStringAsFixed(2)}%',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: benchmarkCompareColor(
                            r.fundReturn,
                            r.benchReturn,
                          ),
                        ),
                      ),
                    ),
                    DataCell(
                      Text('${(r.benchReturn * 100).toStringAsFixed(2)}%'),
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
                      Text('${(r.trackingError * 100).toStringAsFixed(2)}%'),
                    ),
                    DataCell(Text(r.informationRatio.toStringAsFixed(2))),
                  ],
                );
              }).toList(),
            ),
          ),
          DashboardItem(
            id: 'mgr_annual_table',
            title: 'Annual Returns Table',
            defaultSpan: 6,
            defaultRows: 7,
            canAutoFit: true,
            child: AnalyticsTableCard(
              title: 'Annual Returns vs. ${benchFund.ticker}',
              columns: [
                const DataColumn(label: Text('Year')),
                DataColumn(label: Text(focusFund.ticker), numeric: true),
                DataColumn(label: Text(benchFund.ticker), numeric: true),
                const DataColumn(label: Text('Active Excess'), numeric: true),
              ],
              rows: res.annual.reversed.map((a) {
                return DataRow(
                  cells: [
                    DataCell(
                      Text(
                        a.year,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    DataCell(
                      Text('${(a.fundReturn * 100).toStringAsFixed(2)}%'),
                    ),
                    DataCell(
                      Text('${(a.benchReturn * 100).toStringAsFixed(2)}%'),
                    ),
                    DataCell(
                      Text(
                        '${a.excessReturn >= 0 ? '+' : ''}${(a.excessReturn * 100).toStringAsFixed(2)}%',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: a.excessReturn >= 0
                              ? AppColors.positive
                              : AppColors.negative,
                        ),
                      ),
                    ),
                  ],
                );
              }).toList(),
            ),
          ),
        ],
      ),
    ];
  }

  Widget _buildReturnStatisticsTable(
    FactorFund focusFund,
    FactorFund benchFund,
    ManagerAnalysisResult res,
    FundCapmAnalysis f,
    FundCapmAnalysis b,
  ) {
    final bestFundYr = res.annual.isEmpty
        ? 0.0
        : res.annual.map((a) => a.fundReturn).reduce(math.max);
    final bestBenchYr = res.annual.isEmpty
        ? 0.0
        : res.annual.map((a) => a.benchReturn).reduce(math.max);
    final worstFundYr = res.annual.isEmpty
        ? 0.0
        : res.annual.map((a) => a.fundReturn).reduce(math.min);
    final worstBenchYr = res.annual.isEmpty
        ? 0.0
        : res.annual.map((a) => a.benchReturn).reduce(math.min);

    String pct(double v) => '${(v * 100).toStringAsFixed(2)}%';
    String num2(double v) => v.toStringAsFixed(2);

    final rows = [
      (
        'CAGR',
        pct(f.risk.cagr),
        pct(b.risk.cagr),
        benchmarkCompareColor(f.risk.cagr, b.risk.cagr),
      ),
      (
        'Annualized Volatility',
        pct(f.risk.annualVolatility),
        pct(b.risk.annualVolatility),
        benchmarkCompareColor(
          f.risk.annualVolatility,
          b.risk.annualVolatility,
          higherIsBetter: false,
        ),
      ),
      (
        'Best Year',
        pct(bestFundYr),
        pct(bestBenchYr),
        benchmarkCompareColor(bestFundYr, bestBenchYr),
      ),
      (
        'Worst Year',
        pct(worstFundYr),
        pct(worstBenchYr),
        benchmarkCompareColor(worstFundYr, worstBenchYr),
      ),
      (
        'Max Drawdown',
        pct(f.risk.maxDrawdown),
        pct(b.risk.maxDrawdown),
        benchmarkCompareColor(f.risk.maxDrawdown, b.risk.maxDrawdown),
      ),
      (
        'Sharpe Ratio',
        num2(f.risk.sharpeRatio),
        num2(b.risk.sharpeRatio),
        benchmarkCompareColor(f.risk.sharpeRatio, b.risk.sharpeRatio),
      ),
      (
        'Sortino Ratio',
        num2(f.risk.sortinoRatio),
        num2(b.risk.sortinoRatio),
        benchmarkCompareColor(f.risk.sortinoRatio, b.risk.sortinoRatio),
      ),
      (
        'Beta (vs. ${benchFund.ticker})',
        num2(f.capm.beta),
        '1.00',
        AppColors.textPrimary,
      ),
      ('Correlation', num2(f.capm.correlation), '1.00', AppColors.textPrimary),
      (
        'Up Capture',
        '${f.capture.upCapture.toStringAsFixed(1)}%',
        '100.0%',
        benchmarkCompareColor(f.capture.upCapture, 100.0),
      ),
      (
        'Down Capture',
        '${f.capture.downCapture.toStringAsFixed(1)}%',
        '100.0%',
        benchmarkCompareColor(
          f.capture.downCapture,
          100.0,
          higherIsBetter: false,
        ),
      ),
    ];

    return AnalyticsTableCard(
      title:
          'Performance Summary (${focusFund.ticker} vs. ${benchFund.ticker})',
      columns: [
        const DataColumn(label: Text('Metric')),
        DataColumn(label: Text(focusFund.ticker), numeric: true),
        DataColumn(label: Text(benchFund.ticker), numeric: true),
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

  Widget _buildRiskAndReturnTable(
    FactorFund focusFund,
    FactorFund benchFund,
    FundCapmAnalysis f,
    FundCapmAnalysis b,
    TailRiskMetrics ft,
    TailRiskMetrics bt,
  ) {
    String pct(double v) => '${(v * 100).toStringAsFixed(2)}%';
    String num2(double v) => v.toStringAsFixed(2);

    final rows = [
      (
        'Arithmetic Mean (Annualized)',
        pct(ft.arithmeticMeanAnnual),
        pct(bt.arithmeticMeanAnnual),
        benchmarkCompareColor(ft.arithmeticMeanAnnual, bt.arithmeticMeanAnnual),
      ),
      (
        'Geometric Mean (CAGR)',
        pct(ft.geometricMeanAnnual),
        pct(bt.geometricMeanAnnual),
        benchmarkCompareColor(ft.geometricMeanAnnual, bt.geometricMeanAnnual),
      ),
      (
        'Volatility (Annualized)',
        pct(f.risk.annualVolatility),
        pct(b.risk.annualVolatility),
        benchmarkCompareColor(
          f.risk.annualVolatility,
          b.risk.annualVolatility,
          higherIsBetter: false,
        ),
      ),
      (
        'Downside Deviation (Annualized)',
        pct(ft.downsideDeviationAnnual),
        pct(bt.downsideDeviationAnnual),
        benchmarkCompareColor(
          ft.downsideDeviationAnnual,
          bt.downsideDeviationAnnual,
          higherIsBetter: false,
        ),
      ),
      ('Skewness', num2(ft.skewness), num2(bt.skewness), AppColors.textPrimary),
      (
        'Excess Kurtosis',
        num2(ft.excessKurtosis),
        num2(bt.excessKurtosis),
        AppColors.textPrimary,
      ),
      (
        'Historical VaR (5% Monthly)',
        pct(ft.historicalVar95Monthly),
        pct(bt.historicalVar95Monthly),
        benchmarkCompareColor(
          ft.historicalVar95Monthly,
          bt.historicalVar95Monthly,
        ),
      ),
      (
        'Conditional VaR / CVaR (5% Monthly)',
        pct(ft.cvar95Monthly),
        pct(bt.cvar95Monthly),
        benchmarkCompareColor(ft.cvar95Monthly, bt.cvar95Monthly),
      ),
      (
        'Treynor Ratio',
        num2(f.risk.treynorRatio),
        num2(b.risk.treynorRatio),
        benchmarkCompareColor(f.risk.treynorRatio, b.risk.treynorRatio),
      ),
      (
        'Calmar Ratio',
        num2(f.risk.calmarRatio),
        num2(b.risk.calmarRatio),
        benchmarkCompareColor(f.risk.calmarRatio, b.risk.calmarRatio),
      ),
      (
        'Positive Months',
        '${ft.positiveMonthsPct.toStringAsFixed(1)}%',
        '${bt.positiveMonthsPct.toStringAsFixed(1)}%',
        benchmarkCompareColor(ft.positiveMonthsPct, bt.positiveMonthsPct),
      ),
    ];

    return AnalyticsTableCard(
      title:
          'Risk & Return Metrics (${focusFund.ticker} vs. ${benchFund.ticker})',
      columns: [
        const DataColumn(label: Text('Metric')),
        DataColumn(label: Text(focusFund.ticker), numeric: true),
        DataColumn(label: Text(benchFund.ticker), numeric: true),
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

  List<Widget> _buildMatchingSections(
    List<String> candidateNames,
    MatchExposuresResult? matchRes,
  ) {
    if (matchRes == null || candidateNames.isEmpty) {
      return const [
        Card(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Text('Select at least one candidate fund in the pool.'),
          ),
        ),
      ];
    }

    final labels = ['MKT-RF', 'SMB', 'HML'];
    final targets = [_targetMkt, _targetSmb, _targetHml];

    return [
      ScorecardGrid(
        maxColumns: 3,
        metrics: [
          ScorecardMetric(
            title: 'Factor Match RMSE',
            value: matchRes.rmse.toStringAsFixed(4),
            subtitle: 'Lower = closer style replication',
            valueColor: AppColors.accent,
          ),
          ScorecardMetric(
            title: 'Active Candidates',
            value: '${candidateNames.length}',
            subtitle: 'Long-only simplex weights (sum = 100%)',
          ),
          ScorecardMetric(
            title: 'Matched SMB / HML',
            value:
                '${matchRes.matchedBetas[1].toStringAsFixed(2)} / ${matchRes.matchedBetas[2].toStringAsFixed(2)}',
            subtitle:
                'Target: ${_targetSmb.toStringAsFixed(2)} / ${_targetHml.toStringAsFixed(2)}',
            valueColor: AppColors.positive,
          ),
        ],
      ),
      CustomizableDashboardGrid(
        storageKey: 'manager_performance_match',
        items: [
          DashboardItem(
            id: 'match_weights',
            title: 'Optimal Replicating Portfolio Weights',
            defaultSpan: 6,
            defaultRows: 7,
            canAutoFit: true,
            child: AnalyticsTableCard(
              title: 'Optimal Replicating Portfolio Weights',
              infoText: 'Best-fit factor ETF blend that replicates the manager\'s historical returns. Compare the manager\'s fee and alpha against this low-cost factor clone.',
              columns: const [
                DataColumn(label: Text('Candidate Ticker')),
                DataColumn(label: Text('Optimal Weight'), numeric: true),
              ],
              rows: [
                for (int i = 0; i < candidateNames.length; i++)
                  DataRow(
                    cells: [
                      DataCell(
                        Text(
                          candidateNames[i],
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      DataCell(
                        Text('${(matchRes.weights[i] * 100).toStringAsFixed(1)}%'),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          DashboardItem(
            id: 'match_betas',
            title: 'Target vs. Matched Factor Exposures',
            defaultSpan: 6,
            defaultRows: 7,
            canAutoFit: true,
            child: AnalyticsTableCard(
              title: 'Target vs. Matched Factor Exposures',
              columns: const [
                DataColumn(label: Text('Factor')),
                DataColumn(label: Text('Target β'), numeric: true),
                DataColumn(label: Text('Matched β'), numeric: true),
                DataColumn(label: Text('Tracking Gap'), numeric: true),
              ],
              rows: [
                for (int k = 0; k < 3; k++)
                  DataRow(
                    cells: [
                      DataCell(
                        Text(
                          labels[k],
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      DataCell(Text(targets[k].toStringAsFixed(3))),
                      DataCell(Text(matchRes.matchedBetas[k].toStringAsFixed(3))),
                      DataCell(
                        Text(
                          (matchRes.matchedBetas[k] - targets[k])
                              .toStringAsFixed(3),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    ];
  }
}
