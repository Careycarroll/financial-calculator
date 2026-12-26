import 'package:material_ui/material_ui.dart';

import '../engine/dca_engine.dart';
import '../engine/factor_engine.dart';
import '../services/factor_dataset_loader.dart';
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

class DcaComparatorScreen extends StatefulWidget {
  const DcaComparatorScreen({super.key});

  @override
  State<DcaComparatorScreen> createState() => _DcaComparatorScreenState();
}

class _DcaComparatorScreenState extends State<DcaComparatorScreen> {
  String? _cachedDcaKey;
  DcaComparisonResult? _cachedDcaRes;
  String? _cachedDcaErr;
  FactorDataset? _dataset;
  String? _loadError;

  double _totalCapital = 100000.0;
  int _dcaMonths = 12;
  bool _cashEarnsRf = true;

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

    final dcaKey =
        '${activeFunds.map((f) => f.ticker).join(",")}|'
        '${activeFunds.map((f) => _ws.weightsPct[f.ticker] ?? "").join(",")}|'
        '${allFunds.length}|$_totalCapital|$_dcaMonths|'
        '${_ws.riskFreeRateAnnual}|$_cashEarnsRf|${_ws.dateWindow.months}|${asOfYm ?? ""}';
    DcaComparisonResult? res;
    String? err;
    if (_cachedDcaKey == dcaKey) {
      res = _cachedDcaRes;
      err = _cachedDcaErr;
    } else {
      try {
        res = runDcaComparison(
          funds: activeFunds,
          weightsPct: _ws.weightsPct,
          totalCapital: _totalCapital,
          dcaMonths: _dcaMonths,
          annualRf: _ws.riskFreeRateAnnual,
          cashEarnsRf: _cashEarnsRf,
          maxMonths: _ws.dateWindow.months,
        );
      } catch (e) {
        err = e.toString();
      }
      _cachedDcaKey = dcaKey;
      _cachedDcaRes = res;
      _cachedDcaErr = err;
    }

    return StudioScaffold(
      captureKey: _pageCaptureKey,
      title: 'DCA vs. Lump Sum Comparator',
      subtitle: res == null
          ? 'Select at least 1 active ticker'
          : '\$${(_totalCapital / 1000).toStringAsFixed(0)}k deployed over ${_dcaMonths}M vs. Lump Sum · ${res.dates.length}M window',
      jsonIoButton: ToolJsonIoButton(
          toolId: 'dca',
          buildExportEnvelope: () => ToolIoEnvelope.now(
            tool: 'dca',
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
              'totalCapital': _totalCapital,
              'dcaMonths': _dcaMonths,
              'cashEarnsRf': _cashEarnsRf,
            },
            outputs: res == null
                ? null
                : {
                    'tickers': res.tickers,
                    'months': res.dates.length,
                    'lumpSumEnd': res.lumpSumEnd,
                    'dcaEnd': res.dcaEnd,
                    'lsAdvantageDollars': res.lsAdvantageDollars,
                    'lsAdvantagePct': res.lsAdvantagePct,
                    'lumpSumCagr': res.lumpSumCagr,
                    'dcaIrr': res.dcaIrr,
                    'lumpSumMaxDd': res.lumpSumMaxDd,
                    'dcaMaxDd': res.dcaMaxDd,
                    'cashInterestEarned': res.cashInterestEarned,
                  },
          ),
          onImportEnvelope: (env) {
            final inp = env.inputs;
            setState(() {
              if (inp['totalCapital'] is num) {
                _totalCapital = (inp['totalCapital'] as num).toDouble();
              }
              if (inp['dcaMonths'] is num) {
                _dcaMonths = (inp['dcaMonths'] as num).toInt();
              }
              if (inp['cashEarnsRf'] is bool) {
                _cashEarnsRf = inp['cashEarnsRf'] as bool;
              }
            });
          },
        ),
        marketDbButton: TickerImportButton(onImported: () => setState(() {})),
        exportButton: ExportMenuButton(
          buildPayload: res == null
              ? null
              : () => ExportPayload(
                  baseFileName: 'dca_vs_lumpsum_${_dcaMonths}m',
                  pngBoundaryKey: _pageCaptureKey,
                  csvHeaders: const [
                    'Date',
                    'LumpSum_Value',
                    'DCA_Total_Value',
                    'DCA_Invested',
                  ],
                  csvRows: [
                    for (int i = 0; i < res!.dates.length; i++)
                      [
                        res.dates[i],
                        res.lumpSumCurve[i].toStringAsFixed(2),
                        res.dcaTotalCurve[i].toStringAsFixed(2),
                        res.dcaInvestedCurve[i].toStringAsFixed(2),
                      ],
                  ],
                  jsonPayload: {
                    'lumpSumEnd': res.lumpSumEnd,
                    'dcaEnd': res.dcaEnd,
                    'lumpSumWinRatePct': res.rollingStats.lumpSumWinRatePct,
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
          CustomizableDashboardGrid(
            storageKey: 'dca_comparator_main',
            items: [
              DashboardItem(
                id: 'dca_value_chart',
                title: 'Lump Sum vs. DCA Value',
                defaultFullWidth: true,
                defaultRows: 10,
                preferredAspectRatio: 2.5,
                child: ChartCard(
                  title: 'Portfolio Value: Lump Sum vs. ${_dcaMonths}M DCA',
                  infoText:
                      'Lump Sum invests 100% on Day 1. DCA deploys equal monthly tranches over $_dcaMonths months while uninvested cash ${_cashEarnsRf ? "earns risk-free yield" : "sits idle at 0%"}.',
                  child: MultiSeriesLineChart(
                    unitSuffix: '',
                    series: [
                      OverlayLineSeries(
                        label: 'Lump Sum',
                        color: AppColors.positive,
                        dates: res.dates,
                        values: res.lumpSumCurve,
                      ),
                      OverlayLineSeries(
                        label: '${_dcaMonths}M DCA (Total)',
                        color: AppColors.accent,
                        dates: res.dates,
                        values: res.dcaTotalCurve,
                      ),
                      OverlayLineSeries(
                        label: 'DCA Invested Sleeve',
                        color: AppColors.warning,
                        dates: res.dates,
                        values: res.dcaInvestedCurve,
                      ),
                    ],
                  ),
                ),
              ),
              DashboardItem(
                id: 'dca_drawdown_chart',
                title: 'Drawdown Cushion (%)',
                defaultSpan: 6,
                defaultRows: 9,
                preferredAspectRatio: 1.9,
                child: ChartCard(
                  title: 'Drawdown Cushion: Lump Sum vs. DCA (%)',
                  child: MultiSeriesLineChart(
                    unitSuffix: '%',
                    series: [
                      OverlayLineSeries(
                        label: 'Lump Sum DD',
                        color: AppColors.negative,
                        dates: res.dates,
                        values: res.lumpSumDdPct,
                      ),
                      OverlayLineSeries(
                        label: 'DCA DD',
                        color: AppColors.positive,
                        dates: res.dates,
                        values: res.dcaDdPct,
                      ),
                    ],
                  ),
                ),
              ),
              DashboardItem(
                id: 'dca_per_fund_table',
                title: 'Per-Fund DCA Comparison',
                defaultSpan: 6,
                defaultRows: 8,
                canAutoFit: true,
                child: _buildPerFundTable(res),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildSidebar(List<FactorFund> allFunds) {
    final indexed = TickerUniverseStore.instance.indexedCount;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ParameterSliderGroup(
              title: 'Deployment Settings',
              items: [
                ParameterSliderItem(
                  id: 'cap',
                  label: 'Total Capital',
                  value: _totalCapital,
                  min: 10000,
                  max: 1000000,
                  divisions: 99,
                  formatValue: (v) => '\$${(v / 1000).toStringAsFixed(0)}k',
                ),
                ParameterSliderItem(
                  id: 'months',
                  label: 'DCA Deployment Period',
                  value: _dcaMonths.toDouble(),
                  min: 3,
                  max: 36,
                  divisions: 33,
                  formatValue: (v) => '${v.toInt()}M',
                ),
              ],
              onChanged: (id, val) => setState(() {
                if (id == 'cap') _totalCapital = val;
                if (id == 'months') _dcaMonths = val.round();
              }),
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text(
                'Uninvested Cash Earns RF',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
              value: _cashEarnsRf,
              onChanged: (v) => setState(() => _cashEarnsRf = v),
            ),
            const SizedBox(height: 10),
            TickerUniverseBar(
              label: 'Workspace Holdings',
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

  Widget _buildScorecards(DcaComparisonResult res) {
    final lsAhead = res.lsAdvantageDollars >= 0;
    return ScorecardGrid(
      metrics: [
        ScorecardMetric(
          title: 'Lump Sum Ending Value',
          value: '\$${(res.lumpSumEnd / 1000).toStringAsFixed(1)}k',
          subtitle:
              'CAGR: ${(res.lumpSumCagr * 100).toStringAsFixed(2)}% · Max DD: ${(res.lumpSumMaxDd * 100).toStringAsFixed(1)}%',
          valueColor: lsAhead ? AppColors.positive : AppColors.accent,
        ),
        ScorecardMetric(
          title: '${res.dcaMonths}M DCA Ending Value',
          value: '\$${(res.dcaEnd / 1000).toStringAsFixed(1)}k',
          subtitle:
              'IRR: ${(res.dcaIrr * 100).toStringAsFixed(2)}% · Cash int: \$${res.cashInterestEarned.toStringAsFixed(0)}',
          valueColor: !lsAhead ? AppColors.positive : AppColors.accent,
        ),
        ScorecardMetric(
          title: 'Lump Sum vs. DCA Edge',
          value:
              '${lsAhead ? '+' : ''}${res.lsAdvantagePct.toStringAsFixed(1)}%',
          subtitle:
              '${lsAhead ? '+' : ''}\$${(res.lsAdvantageDollars / 1000).toStringAsFixed(1)}k (${lsAhead ? 'LS wins' : 'DCA wins'})',
          valueColor: lsAhead ? AppColors.positive : AppColors.warning,
        ),
        ScorecardMetric(
          title: 'Rolling LS Win Rate',
          value: '${res.rollingStats.lumpSumWinRatePct.toStringAsFixed(0)}%',
          subtitle:
              'Across ${res.rollingStats.windowCount} rolling starts · Med: ${res.rollingStats.medianLsAdvantagePct.toStringAsFixed(1)}%',
          infoText:
              'Percentage of historical start dates where Lump Sum outperformed ${res.dcaMonths}M DCA over an equal evaluation horizon.',
        ),
      ],
    );
  }

  Widget _buildPerFundTable(DcaComparisonResult res) {
    return AnalyticsTableCard(
      title: 'Per-Holding Lump Sum vs. ${res.dcaMonths}M DCA Breakdown',
      columns: const [
        DataColumn(label: Text('Ticker')),
        DataColumn(label: Text('Lump Sum'), numeric: true),
        DataColumn(label: Text('DCA End'), numeric: true),
        DataColumn(
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('LS Edge'),
              SizedBox(width: 3),
              InfoBubbleIcon(
                title: 'Lump Sum Edge',
                message:
                    'Ending dollar advantage of investing 100% upfront minus phasing in evenly over the DCA window.',
              ),
            ],
          ),
          numeric: true,
        ),
        DataColumn(label: Text('LS CAGR'), numeric: true),
        DataColumn(
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('DCA IRR'),
              SizedBox(width: 3),
              InfoBubbleIcon(
                title: 'DCA Money-Weighted IRR',
                message:
                    'Annualized internal rate of return accounting for staged monthly cash inflows into the portfolio.',
              ),
            ],
          ),
          numeric: true,
        ),
        DataColumn(label: Text('LS MaxDD'), numeric: true),
        DataColumn(label: Text('DCA MaxDD'), numeric: true),
      ],
      rows: res.perFundRows.map((r) {
        final pos = r.advantagePct >= 0;
        return DataRow(
          cells: [
            DataCell(
              Text(
                r.ticker,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            DataCell(Text('\$${(r.lumpSumEnd / 1000).toStringAsFixed(1)}k')),
            DataCell(Text('\$${(r.dcaEnd / 1000).toStringAsFixed(1)}k')),
            DataCell(
              Text(
                '${pos ? '+' : ''}${r.advantagePct.toStringAsFixed(1)}%',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: pos ? AppColors.positive : AppColors.warning,
                ),
              ),
            ),
            DataCell(Text('${(r.lumpSumCagr * 100).toStringAsFixed(2)}%')),
            DataCell(Text('${(r.dcaIrr * 100).toStringAsFixed(2)}%')),
            DataCell(
              Text(
                '${(r.lumpSumMaxDd * 100).toStringAsFixed(1)}%',
                style: const TextStyle(color: AppColors.negative),
              ),
            ),
            DataCell(
              Text(
                '${(r.dcaMaxDd * 100).toStringAsFixed(1)}%',
                style: const TextStyle(color: AppColors.negative),
              ),
            ),
          ],
        );
      }).toList(),
    );
  }
}
