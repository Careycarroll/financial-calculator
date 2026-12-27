import 'package:material_ui/material_ui.dart';

import '../engine/capm_engine.dart';
import '../engine/factor_engine.dart';
import '../services/factor_dataset_loader.dart';
import '../models/formula_trace.dart';
import '../models/saved_portfolio.dart';
import '../services/ticker_universe_store.dart';
import '../services/workspace_context.dart';
import '../theme/app_theme.dart';
import '../widgets/customizable_dashboard_grid.dart';
import '../widgets/export_menu_button.dart';
import '../widgets/portfolio_saver_dialog.dart';
import '../widgets/sml_chart.dart';
import '../widgets/studio_templates.dart';
import '../models/tool_io_envelope.dart';
import '../services/market_snapshot_service.dart';
import '../widgets/ticker_import_dialog.dart';
import '../widgets/tool_json_io_dialog.dart';

class CapmRegressionScreen extends StatefulWidget {
  const CapmRegressionScreen({super.key});

  @override
  State<CapmRegressionScreen> createState() => _CapmRegressionScreenState();
}

class _CapmRegressionScreenState extends State<CapmRegressionScreen> {
  FactorDataset? _dataset;
  String? _loadError;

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

    // Resolve benchmark (fallback to MKT proxy if workspace benchmark isn't loaded yet)
    final benchFund = fundMap[_ws.benchmarkTicker] ?? mktProxy;

    final activeFunds = _ws.activeTickers
        .map((t) => fundMap[t])
        .whereType<FactorFund>()
        .toList();
    if (!activeFunds.any((f) => f.ticker == benchFund.ticker)) {
      activeFunds.insert(0, benchFund);
    }

    final maxMonths = _ws.dateWindow.months;
    final rf = _ws.riskFreeRateAnnual;

    final analyses = <FundCapmAnalysis>[];
    for (final f in activeFunds) {
      final a = analyzeFundCapm(
        f,
        benchFund,
        annualRf: rf,
        maxMonths: maxMonths,
      );
      if (a != null) analyses.add(a);
    }

    final benchAnalysis = analyses
        .where((a) => a.fund.ticker == benchFund.ticker)
        .firstOrNull;
    final focusAnalysis =
        analyses.where((a) => a.fund.ticker == _ws.focusTicker).firstOrNull ??
        (analyses.isNotEmpty ? analyses.first : null);

    return StudioScaffold(
      captureKey: _pageCaptureKey,
      title: 'Fund Regression (CAPM & Security Market Line)',
      subtitle:
          'Benchmark: ${benchFund.ticker} · Rf: ${(rf * 100).toStringAsFixed(1)}% · Window: ${_ws.dateWindow.label}',
      jsonIoButton: ToolJsonIoButton(
          toolId: 'capm',
          buildExportEnvelope: () => ToolIoEnvelope.now(
            tool: 'capm',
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
              'benchmarkTicker': benchFund.ticker,
              'annualRf': rf,
            },
            outputs: {
              'analyses': [
                for (final a in analyses)
                  {
                    'ticker': a.fund.ticker,
                    'beta': a.capm.beta,
                    'annualizedAlpha': a.capm.annualizedAlpha,
                    'rSquared': a.capm.rSquared,
                    'correlation': a.capm.correlation,
                  },
              ],
            },
          ),
          onImportEnvelope: (_) {},
        ),
        marketDbButton: TickerImportButton(onImported: () => setState(() {})),
        exportButton: ExportMenuButton(
          buildPayload: analyses.isEmpty
              ? null
              : () => ExportPayload(
                  baseFileName: 'capm_${benchFund.ticker}_scorecard',
                  pngBoundaryKey: _pageCaptureKey,
                  csvHeaders: const [
                    'Ticker',
                    'CAGR_%',
                    'Vol_%',
                    'Beta',
                    'Alpha_%',
                    'R2_%',
                    'Sharpe',
                    'MaxDD_%',
                    'UpCapture_%',
                    'DownCapture_%',
                  ],
                  csvRows: [
                    for (final a in analyses)
                      [
                        a.fund.ticker,
                        (a.risk.cagr * 100).toStringAsFixed(2),
                        (a.risk.annualVolatility * 100).toStringAsFixed(2),
                        a.capm.beta.toStringAsFixed(3),
                        (a.capm.annualizedAlpha * 100).toStringAsFixed(2),
                        (a.capm.rSquared * 100).toStringAsFixed(1),
                        a.risk.sharpeRatio.toStringAsFixed(2),
                        (a.risk.maxDrawdown * 100).toStringAsFixed(2),
                        a.capture.upCapture.toStringAsFixed(1),
                        a.capture.downCapture.toStringAsFixed(1),
                      ],
                  ],
                  jsonPayload: {
                    'benchmark': benchFund.ticker,
                    'riskFreeRateAnnual': rf,
                    'window': _ws.dateWindow.label,
                    'funds': [
                      for (final a in analyses)
                        {
                          'ticker': a.fund.ticker,
                          'cagr': a.risk.cagr,
                          'volatility': a.risk.annualVolatility,
                          'beta': a.capm.beta,
                          'alphaAnnualized': a.capm.annualizedAlpha,
                          'rSquared': a.capm.rSquared,
                          'sharpe': a.risk.sharpeRatio,
                          'maxDrawdown': a.risk.maxDrawdown,
                        },
                    ],
                  },
                ),
        ),
        portfoliosButton: PortfolioPickerButton(
          currentHoldings: () {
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
      sidebar: _buildSidebar(allFunds, benchFund),
      sections: [
        if (focusAnalysis != null) _buildScorecards(focusAnalysis),
        CustomizableDashboardGrid(
          storageKey: 'capm_regression_main',
          items: [
            DashboardItem(
              id: 'capm_sml_chart',
              title: 'Security Market Line',
              defaultFullWidth: true,
              defaultRows: 11,
              preferredAspectRatio: 2.1,
              child: ChartCard(
                title: 'Security Market Line: Risk (β) vs. Annualized Return',
                infoText: 'Plots each fund\'s realized return against its Market Beta (β). Funds sitting above the dashed Security Market Line delivered positive CAPM alpha per unit of systematic risk.',
                subtitle:
                    'Funds above the dashed SML generated positive CAPM alpha vs. ${benchFund.ticker}',
                child: SmlScatterChart(
                  analyses: analyses,
                  benchmarkTicker: benchFund.ticker,
                  benchmarkCagr: benchAnalysis?.risk.cagr ?? 0.10,
                  annualRf: rf,
                  focusTicker: _ws.focusTicker,
                ),
              ),
            ),
            DashboardItem(
              id: 'capm_scorecard_table',
              title: 'CAPM Scorecard Table',
              defaultFullWidth: true,
              defaultRows: 7,
              canAutoFit: true,
              child: _buildScorecardTable(analyses, benchFund.ticker),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSidebar(List<FactorFund> allFunds, FactorFund benchFund) {
    final indexed = TickerUniverseStore.instance.indexedCount;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Reference Benchmark (MKT)',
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
            TickerUniverseBar(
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

  Widget _buildScorecards(FundCapmAnalysis a) {
    final alphaPct = (a.capm.annualizedAlpha * 100).toStringAsFixed(2);
    final alphaSign = a.capm.annualizedAlpha >= 0 ? '+' : '';
    final alphaColor = a.capm.annualizedAlpha >= 0
        ? AppColors.positive
        : AppColors.negative;

    return ScorecardGrid(
      metrics: [
        ScorecardMetric(
          title: '${a.fund.ticker} Annual Return (CAGR)',
          value: '${(a.risk.cagr * 100).toStringAsFixed(2)}%',
          subtitle:
              'Volatility: ${(a.risk.annualVolatility * 100).toStringAsFixed(2)}%',
          valueColor: AppColors.accent,
        ),
        ScorecardMetric(
          title: 'CAPM Alpha (α)',
          value: '$alphaSign$alphaPct%',
          subtitle:
              'Market Beta: ${a.capm.beta.toStringAsFixed(2)} (R²: ${(a.capm.rSquared * 100).toStringAsFixed(1)}%)',
          valueColor: alphaColor,
          traceBuilder: () => FormulaCatalog.fromCatalog(
            metric: 'alpha',
            value: '$alphaSign$alphaPct%',
            terms: {
              'beta': a.capm.beta.toStringAsFixed(3),
              'R^2': '${(a.capm.rSquared * 100).toStringAsFixed(1)}%',
              'alpha_mo': '${(a.capm.monthlyAlpha * 100).toStringAsFixed(3)}%',
            },
          )!,
        ),
        ScorecardMetric(
          title: 'Sharpe / Sortino',
          value: a.risk.sharpeRatio.toStringAsFixed(2),
          subtitle:
              'Sortino: ${a.risk.sortinoRatio.toStringAsFixed(2)} · Treynor: ${a.risk.treynorRatio.toStringAsFixed(2)}',
          traceBuilder: () => FormulaCatalog.fromCatalog(
            metric: 'sharpe',
            value: a.risk.sharpeRatio.toStringAsFixed(2),
            terms: {
              'R_p': '${(a.risk.cagr * 100).toStringAsFixed(2)}%',
              'sigma_p': '${(a.risk.annualVolatility * 100).toStringAsFixed(2)}%',
              'Treynor': a.risk.treynorRatio.toStringAsFixed(2),
            },
          )!,
        ),
        ScorecardMetric(
          title: 'Up / Down Capture',
          value:
              '${a.capture.upCapture.toStringAsFixed(0)}% / ${a.capture.downCapture.toStringAsFixed(0)}%',
          subtitle:
              'Max Drawdown: ${(a.risk.maxDrawdown * 100).toStringAsFixed(1)}%',
          valueColor: AppColors.warning,
        ),
      ],
    );
  }

  Widget _buildScorecardTable(
    List<FundCapmAnalysis> analyses,
    String benchTicker,
  ) {
    return AnalyticsTableCard(
      title: 'Executive Fund Scorecard (${analyses.length} funds)',
      infoText: 'Side-by-side CAPM diagnostics: Beta measures market sensitivity, Alpha measures risk-adjusted outperformance, and Up/Down Capture shows participation in rallies vs. selloffs.',
      columns: const [
        DataColumn(label: Text('Ticker')),
        DataColumn(label: Text('CAGR'), numeric: true),
        DataColumn(label: Text('Vol'), numeric: true),
        DataColumn(
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Beta'),
              SizedBox(width: 3),
              InfoBubbleIcon(
                title: 'CAPM Beta (β)',
                message:
                    'Slope of excess fund returns vs. excess benchmark returns. β = 1 moves 1-for-1 with the benchmark; < 1 is defensive.',
              ),
            ],
          ),
          numeric: true,
        ),
        DataColumn(
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Alpha'),
              SizedBox(width: 3),
              InfoBubbleIcon(
                title: 'Jensen’s Alpha (α)',
                message:
                    'Annualized excess return left over after adjusting for benchmark beta and the risk-free rate.',
              ),
            ],
          ),
          numeric: true,
        ),
        DataColumn(
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('R²'),
              SizedBox(width: 3),
              InfoBubbleIcon(
                title: 'R-Squared (R²)',
                message:
                    'Share of fund return variance explained by the benchmark. Low R² means beta is less informative.',
              ),
            ],
          ),
          numeric: true,
        ),
        DataColumn(label: Text('Sharpe'), numeric: true),
        DataColumn(label: Text('Max DD'), numeric: true),
      ],
      rows: analyses.map((a) {
        final isBench = a.fund.ticker == benchTicker;
        final alphaPct = (a.capm.annualizedAlpha * 100).toStringAsFixed(2);
        return DataRow(
          cells: [
            DataCell(
              Text(
                isBench ? '${a.fund.ticker} (Bench)' : a.fund.ticker,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: isBench
                      ? const Color(0xFFA855F7)
                      : AppColors.textPrimary,
                ),
              ),
            ),
            DataCell(Text('${(a.risk.cagr * 100).toStringAsFixed(2)}%')),
            DataCell(
              Text('${(a.risk.annualVolatility * 100).toStringAsFixed(2)}%'),
            ),
            DataCell(Text(a.capm.beta.toStringAsFixed(2))),
            DataCell(
              Text(
                '${a.capm.annualizedAlpha >= 0 ? '+' : ''}$alphaPct%',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: a.capm.annualizedAlpha >= 0
                      ? AppColors.positive
                      : AppColors.negative,
                ),
              ),
            ),
            DataCell(Text('${(a.capm.rSquared * 100).toStringAsFixed(1)}%')),
            DataCell(Text(a.risk.sharpeRatio.toStringAsFixed(2))),
            DataCell(
              Text(
                '${(a.risk.maxDrawdown * 100).toStringAsFixed(1)}%',
                style: const TextStyle(color: AppColors.negative),
              ),
            ),
          ],
        );
      }).toList(),
    );
  }
}
