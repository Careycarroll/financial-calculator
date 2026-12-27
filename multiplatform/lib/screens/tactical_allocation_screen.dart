import 'package:material_ui/material_ui.dart';

import '../engine/factor_engine.dart';
import '../services/factor_dataset_loader.dart';
import '../engine/tactical_engine.dart';
import '../services/ticker_universe_store.dart';
import '../services/workspace_context.dart';
import '../theme/app_theme.dart';
import '../widgets/customizable_dashboard_grid.dart';
import '../widgets/export_menu_button.dart';
import '../widgets/factor_charts.dart';
import '../models/saved_portfolio.dart';
import '../widgets/portfolio_saver_dialog.dart';
import '../widgets/studio_templates.dart';
import '../models/tool_io_envelope.dart';
import '../services/market_snapshot_service.dart';
import '../widgets/ticker_import_dialog.dart';
import '../widgets/tool_json_io_dialog.dart';
import '../widgets/walk_forward_validator_card.dart';

class TacticalAllocationScreen extends StatefulWidget {
  const TacticalAllocationScreen({super.key});

  @override
  State<TacticalAllocationScreen> createState() =>
      _TacticalAllocationScreenState();
}

class _TacticalAllocationScreenState extends State<TacticalAllocationScreen> {
  FactorDataset? _dataset;
  String? _loadError;

  TacticalModel _model = TacticalModel.dualMomentum;
  TacticalMaType _maType = TacticalMaType.sma;
  int _lookbackMonths = 12;
  int _topN = 2;
  double _targetVolPct = 10.0;
  double _costBps = 10.0;
  String _safeHavenTicker = 'CASH';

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
    final fundMap = {for (final f in allFunds) f.ticker: f};
    final activeFunds = _ws.activeTickers
        .map((t) => fundMap[t])
        .whereType<FactorFund>()
        .toList();
    final benchFund = fundMap[_ws.benchmarkTicker] ?? mktProxy;
    final safeFund = _safeHavenTicker == 'CASH'
        ? null
        : fundMap[_safeHavenTicker];

    TacticalBacktestResult? res;
    String? err;
    try {
      res = runTacticalBacktest(
        riskFunds: activeFunds,
        safeHavenFund: safeFund,
        benchmark: benchFund,
        model: _model,
        maType: _maType,
        lookbackMonths: _lookbackMonths,
        topN: _topN,
        targetVolPct: _targetVolPct,
        annualRf: _ws.riskFreeRateAnnual,
        transactionCostBps: _costBps,
        maxMonths: _ws.dateWindow.months,
      );
    } catch (e) {
      err = e.toString();
    }

    return StudioScaffold(
      captureKey: _pageCaptureKey,
      title: 'Tactical Asset Allocation',
      subtitle: res == null
          ? 'Select at least 1 active ticker'
          : '${res.tickers.length} risk assets · ${_model.label} (${_lookbackMonths}M) · Safe Haven: ${res.safeHavenLabel}',
      jsonIoButton: ToolJsonIoButton(
          toolId: 'tactical_allocation',
          buildExportEnvelope: () => ToolIoEnvelope.now(
            tool: 'tactical_allocation',
            dataSnapshotId: MarketSnapshotService.idForFactorFunds(
              [...activeFunds, benchFund],
              asOfDate: asOfYm,
            ),
            asOfDate: asOfYm,
            provenance: buildFundsProvenanceSummary(
              [...activeFunds, benchFund],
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
          buildPayload: res == null
              ? null
              : () => ExportPayload(
                  baseFileName: 'tactical_${_model.name}',
                  pngBoundaryKey: _pageCaptureKey,
                  csvHeaders: const [
                    'Date',
                    'Tactical_Value',
                    'BuyHold_Value',
                    'Risk_Wgt_%',
                  ],
                  csvRows: [
                    for (int i = 0; i < res!.dates.length; i++)
                      [
                        res.dates[i],
                        res.tacticalGrowth[i].toStringAsFixed(2),
                        res.buyHoldGrowth[i].toStringAsFixed(2),
                        res.riskWeightPctSeries[i].toStringAsFixed(1),
                      ],
                  ],
                  jsonPayload: {
                    'model': _model.name,
                    'tacticalCagr': res.tacticalCagr,
                    'tacticalSharpe': res.tacticalSharpe,
                    'buyHoldSharpe': res.buyHoldSharpe,
                  },
                ),
        ),
      portfoliosButton: PortfolioPickerButton(
        currentHoldings: () => [
          for (final t in _ws.activeTickers)
            PortfolioHolding(
              ticker: t,
              weightPct: _ws.weightsPct[t] ??
                  (_ws.activeTickers.isEmpty
                      ? 0.0
                      : 100.0 / _ws.activeTickers.length),
            ),
        ],
        currentBenchmark: () => _ws.benchmarkTicker,
        onLoadPortfolio: (pf) async {
          final res = await TickerUniverseStore.instance.resolveTickers(
            pf.holdings.map((h) => h.ticker).toList(),
            ds.preloadedFunds,
          );
          if (!mounted) return;
          final loaded = <String>[];
          final wMap = <String, double>{};
          for (final h in pf.holdings) {
            final sym = h.ticker.toUpperCase();
            if (res.found.any((f) => f.ticker == sym)) {
              loaded.add(sym);
              wMap[sym] = h.weightPct;
            }
          }
          if (loaded.isNotEmpty) {
            _ws.setActiveTickers(loaded, focus: loaded.first, weightsPct: wMap);
          }
        },
      ),
      sidebar: _buildSidebar(allFunds),
      sections: [
        if (err != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                err,
                style: const TextStyle(color: AppColors.negative),
              ),
            ),
          )
        else if (res != null) ...[
          _buildScorecards(res),
          _buildCurrentSignalBanner(res),
          CustomizableDashboardGrid(
            storageKey: 'tactical_allocation_main',
            items: [
              if (res.modelComparison.isNotEmpty)
                DashboardItem(
                  id: 'tac_model_comp',
                  title: 'Model Comparison',
                  defaultFullWidth: true,
                  defaultRows: 7,
                  canAutoFit: true,
                  child: _buildModelComparisonTable(res),
                ),
              DashboardItem(
                id: 'tac_growth_chart',
                title: 'Tactical vs. Buy-and-Hold Growth',
                defaultFullWidth: true,
                defaultRows: 10,
                preferredAspectRatio: 2.5,
                child: ChartCard(
                  title: 'Tactical vs. Buy-and-Hold Growth (\$10,000 Initial)',
                  infoText: 'Compares the dynamic tactical allocation against equal-weight Buy-and-Hold and the Workspace Benchmark.',
                  child: MultiSeriesLineChart(
                    unitSuffix: '',
                    series: [
                      OverlayLineSeries(
                        label: 'Tactical (${_model.label})',
                        color: AppColors.positive,
                        dates: res.dates,
                        values: res.tacticalGrowth,
                      ),
                      OverlayLineSeries(
                        label: 'Buy & Hold (1/N)',
                        color: AppColors.accent,
                        dates: res.dates,
                        values: res.buyHoldGrowth,
                      ),
                      OverlayLineSeries(
                        label: benchFund.ticker,
                        color: AppColors.warning,
                        dates: res.dates,
                        values: res.benchmarkGrowth,
                      ),
                    ],
                  ),
                ),
              ),
              DashboardItem(
                id: 'tac_drawdown_chart',
                title: 'Drawdown Comparison (%)',
                defaultSpan: 6,
                defaultRows: 9,
                preferredAspectRatio: 1.9,
                child: ChartCard(
                  title: 'Drawdown Comparison (%)',
                  child: MultiSeriesLineChart(
                    unitSuffix: '%',
                    series: [
                      OverlayLineSeries(
                        label: 'Tactical DD',
                        color: AppColors.positive,
                        dates: res.dates,
                        values: res.tacticalDrawdownPct,
                      ),
                      OverlayLineSeries(
                        label: 'Buy & Hold DD',
                        color: AppColors.negative,
                        dates: res.dates,
                        values: res.buyHoldDrawdownPct,
                      ),
                    ],
                  ),
                ),
              ),
              DashboardItem(
                id: 'tac_alloc_chart',
                title: 'Risk-On vs. Safe-Haven Allocation',
                defaultSpan: 6,
                defaultRows: 9,
                preferredAspectRatio: 1.9,
                child: ChartCard(
                  title: 'Risk-On vs. Safe-Haven Allocation (%)',
                  infoText:
                      'Tracks monthly shifts between Risk Assets and Safe Haven (${res.safeHavenLabel}).',
                  child: MultiSeriesLineChart(
                    unitSuffix: '%',
                    series: [
                      OverlayLineSeries(
                        label: 'Risk Assets %',
                        color: AppColors.accent,
                        dates: res.dates,
                        values: res.riskWeightPctSeries,
                      ),
                      OverlayLineSeries(
                        label: 'Safe Haven (${res.safeHavenLabel}) %',
                        color: AppColors.warning,
                        dates: res.dates,
                        values: res.safeWeightPctSeries,
                      ),
                    ],
                  ),
                ),
              ),
              DashboardItem(
                id: 'tac_signal_log',
                title: 'Signal Log',
                defaultFullWidth: true,
                defaultRows: 8,
                canAutoFit: true,
                child: _buildSignalLogTable(res),
              ),
              DashboardItem(
                id: 'tac_walk_forward',
                title: 'Out-of-Sample Walk-Forward Validator',
                defaultFullWidth: true,
                defaultRows: 16,
                canAutoFit: true,
                child: WalkForwardValidatorCard.tactical(
                  funds: activeFunds,
                  safeHavenFund: safeFund,
                  benchmark: benchFund,
                  annualRf: _ws.riskFreeRateAnnual,
                  asOfDate: asOfYm,
                  maType: _maType,
                  lookbackMonths: _lookbackMonths,
                  topN: _topN,
                  targetVolPct: _targetVolPct,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildSidebar(List<FactorFund> allFunds) {
    final indexed = TickerUniverseStore.instance.indexedCount;
    final safeOptions = ['CASH', ...allFunds.map((f) => f.ticker)];
    final safeVal = safeOptions.contains(_safeHavenTicker)
        ? _safeHavenTicker
        : 'CASH';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Timing Model',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 4),
            DropdownButtonFormField<TacticalModel>(
              isExpanded: true,
              initialValue: _model,
              dropdownColor: AppColors.surfaceElevated,
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
              ),
              items: TacticalModel.values
                  .map((m) => DropdownMenuItem(value: m, child: Text(m.label)))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _model = v);
              },
            ),
            const SizedBox(height: 10),
            const Text(
              'Safe Haven Asset',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 4),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: safeVal,
              dropdownColor: AppColors.surfaceElevated,
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
              ),
              items: [
                const DropdownMenuItem(
                  value: 'CASH',
                  child: Text('CASH (Risk-Free Rate)'),
                ),
                for (final f in allFunds)
                  DropdownMenuItem(
                    value: f.ticker,
                    child: Text(
                      '${f.ticker} — ${f.name}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _safeHavenTicker = v);
              },
            ),
            if (_model == TacticalModel.movingAverage) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: TacticalMaType.values.map((t) {
                  return ChoiceChip(
                    label: Text(t.label),
                    selected: _maType == t,
                    onSelected: (_) => setState(() => _maType = t),
                  );
                }).toList(),
              ),
            ],
            const SizedBox(height: 12),
            ParameterSliderGroup(
              title: 'Tactical Parameters',
              items: [
                ParameterSliderItem(
                  id: 'lookback',
                  label: 'Lookback Window (Months)',
                  value: _lookbackMonths.toDouble(),
                  min: 3,
                  max: 24,
                  divisions: 21,
                  formatValue: (v) => '${v.toInt()}M',
                ),
                if (_model == TacticalModel.momentumRotation ||
                    _model == TacticalModel.adaptiveAllocation)
                  ParameterSliderItem(
                    id: 'topN',
                    label: 'Top-N Holdings',
                    value: _topN.toDouble(),
                    min: 1,
                    max: 6,
                    divisions: 5,
                    formatValue: (v) => 'Top ${v.toInt()}',
                  ),
                if (_model == TacticalModel.targetVolatility)
                  ParameterSliderItem(
                    id: 'targetVol',
                    label: 'Target Volatility %',
                    value: _targetVolPct,
                    min: 4,
                    max: 25,
                    divisions: 21,
                    formatValue: (v) => '${v.toStringAsFixed(0)}%',
                  ),
                ParameterSliderItem(
                  id: 'cost',
                  label: 'Switch Cost (bps)',
                  value: _costBps,
                  min: 0,
                  max: 50,
                  divisions: 10,
                  formatValue: (v) => '${v.toStringAsFixed(0)} bps',
                ),
              ],
              onChanged: (id, val) => setState(() {
                if (id == 'lookback') _lookbackMonths = val.round();
                if (id == 'topN') _topN = val.round();
                if (id == 'targetVol') _targetVolPct = val;
                if (id == 'cost') _costBps = val;
              }),
            ),
            const SizedBox(height: 12),
            TickerUniverseBar(
              label: 'Risk Asset Basket',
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
        ),
      ),
    );
  }

  Widget _buildScorecards(TacticalBacktestResult res) {
    final ddSaved = (res.tacticalMaxDd - res.buyHoldMaxDd) * 100.0;
    return ScorecardGrid(
      metrics: [
        ScorecardMetric(
          title: 'Tactical CAGR',
          value: '${(res.tacticalCagr * 100).toStringAsFixed(2)}%',
          subtitle:
              'Buy & Hold: ${(res.buyHoldCagr * 100).toStringAsFixed(2)}%',
          valueColor: res.tacticalCagr >= res.buyHoldCagr
              ? AppColors.positive
              : AppColors.accent,
        ),
        ScorecardMetric(
          title: 'Tactical Sharpe',
          value: res.tacticalSharpe.toStringAsFixed(2),
          subtitle:
              'B&H: ${res.buyHoldSharpe.toStringAsFixed(2)} · Sortino: ${res.tacticalSortino.toStringAsFixed(2)}',
          valueColor: res.tacticalSharpe >= res.buyHoldSharpe
              ? AppColors.positive
              : AppColors.accent,
        ),
        ScorecardMetric(
          title: 'Max Drawdown',
          value: '${(res.tacticalMaxDd * 100).toStringAsFixed(1)}%',
          subtitle:
              'B&H: ${(res.buyHoldMaxDd * 100).toStringAsFixed(1)}% (${ddSaved >= 0 ? '+' : ''}${ddSaved.toStringAsFixed(1)}% saved)',
          valueColor: res.tacticalMaxDd >= res.buyHoldMaxDd
              ? AppColors.positive
              : AppColors.negative,
        ),
        ScorecardMetric(
          title: 'Defensive / Turnover',
          value: '${res.defensivePct.toStringAsFixed(0)}% def',
          subtitle:
              '${res.switchCount} switches · ${res.annualTurnoverPct.toStringAsFixed(0)}%/yr turn',
        ),
      ],
    );
  }

  Widget _buildCurrentSignalBanner(TacticalBacktestResult res) {
    final ev = res.latestSignal;
    final col = ev.isDefensive ? AppColors.warning : AppColors.positive;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Icon(
              ev.isDefensive ? Icons.shield_outlined : Icons.trending_up,
              color: col,
              size: 22,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Latest Signal (${ev.date}): ${ev.signalName}',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: col,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    ev.details,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildModelComparisonTable(TacticalBacktestResult res) {
    return AnalyticsTableCard(
      title: 'All-6 Tactical Models Comparison',
      infoText: 'Side-by-side backtest of all 6 tactical timing rules on the current basket.',
      columns: const [
        DataColumn(label: Text('Model')),
        DataColumn(label: Text('CAGR'), numeric: true),
        DataColumn(label: Text('Vol'), numeric: true),
        DataColumn(
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Sharpe'),
              SizedBox(width: 3),
              InfoBubbleIcon(
                title: 'Sharpe Ratio',
                message:
                    'Excess annualized return per unit of total volatility relative to the risk-free rate.',
              ),
            ],
          ),
          numeric: true,
        ),
        DataColumn(
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Max DD'),
              SizedBox(width: 3),
              InfoBubbleIcon(
                title: 'Max Drawdown',
                message:
                    'Worst historical peak-to-trough percentage decline — key measure of whipsaw & crash protection.',
              ),
            ],
          ),
          numeric: true,
        ),
        DataColumn(label: Text('Def %'), numeric: true),
        DataColumn(label: Text('Switches'), numeric: true),
        DataColumn(label: Text('Select')),
      ],
      rows: res.modelComparison.map((m) {
        final active = m.model == _model;
        return DataRow(
          cells: [
            DataCell(
              Text(
                m.model.label,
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
            DataCell(
              Text(
                '${(m.maxDrawdown * 100).toStringAsFixed(1)}%',
                style: const TextStyle(color: AppColors.negative),
              ),
            ),
            DataCell(Text('${m.defensivePct.toStringAsFixed(0)}%')),
            DataCell(Text('${m.switches}')),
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
                      onPressed: () => setState(() => _model = m.model),
                      child: const Text('Use'),
                    ),
            ),
          ],
        );
      }).toList(),
    );
  }

  Widget _buildSignalLogTable(TacticalBacktestResult res) {
    return AnalyticsTableCard(
      title: 'Recent Regime & Signal Transitions',
      columns: const [
        DataColumn(label: Text('Date')),
        DataColumn(label: Text('Signal')),
        DataColumn(label: Text('Details')),
      ],
      rows: res.recentEvents.map((e) {
        return DataRow(
          cells: [
            DataCell(Text(e.date)),
            DataCell(
              Text(
                e.signalName,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: e.isDefensive ? AppColors.warning : AppColors.positive,
                ),
              ),
            ),
            DataCell(Text(e.details)),
          ],
        );
      }).toList(),
    );
  }
}
